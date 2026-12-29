import AppKit
import QuartzCore
import SwiftUI
import UniformTypeIdentifiers

/// Window state: the board on screen, its defects and verdict, the settings and the inspection log.
@MainActor
final class InspectionViewModel: ObservableObject {
    /// One window, one model. The app delegate uses it to start CI mode.
    static let shared = InspectionViewModel()

    nonisolated enum Source: Equatable {
        case none
        case camera(CameraInfo)
        case video(URL)
        case folder(URL)
        case files([URL])
    }

    nonisolated enum VideoState: String {
        case playing = "Playing"
        case paused = "Paused"
        case ended = "Ended"
    }

    // The board on screen.
    @Published private(set) var frame: CGImage?
    @Published private(set) var detections: [Detection] = []
    @Published private(set) var region: CGRect?
    @Published private(set) var boardName = ""
    @Published private(set) var verdict: Verdict?
    @Published private(set) var status = "Loading RF-DETR"

    // Speed.
    @Published private(set) var fps: Double = 0
    @Published private(set) var modelMs: Double = 0

    // Model.
    @Published private(set) var modelInfo: ModelInfo?
    @Published private(set) var computePlan: ComputePlanSummary?
    @Published var computeChoice: ComputeChoice = .cpuAndGPU {
        didSet { if computeChoice != oldValue { loadModel() } }
    }

    // Inspection rules. The sliders start at the defaults of InspectionRules
    // and always stay at least `thresholdGap` apart, so the review band never closes.
    static let thresholdGap = 0.05
    @Published var failThreshold = Double(InspectionRules().failThreshold) {
        didSet {
            if reviewThreshold > failThreshold - Self.thresholdGap + 1e-9 {
                reviewThreshold = Self.rounded(failThreshold - Self.thresholdGap)
            }
            updateVerdict()
        }
    }
    @Published var reviewThreshold = Double(InspectionRules().reviewThreshold) {
        didSet {
            if failThreshold < reviewThreshold + Self.thresholdGap - 1e-9 {
                failThreshold = Self.rounded(reviewThreshold + Self.thresholdGap)
            }
            applyReviewThreshold()
        }
    }

    // Sources.
    @Published private(set) var source: Source = .none
    @Published private(set) var cameras: [CameraInfo] = []
    @Published var squareArea = true {
        didSet { pipeline.useSquareRegion = squareArea }
    }
    @Published private(set) var videoState = VideoState.playing
    /// The image files of a folder or of a pick, inspected one at a time.
    @Published private(set) var imageList: [URL] = []
    @Published private(set) var imageIndex = 0
    @Published private(set) var folderTitle: String?
    @Published var autoAdvance = false {
        didSet { if autoAdvance, isImageList, let lastFileResult { scheduleNext(after: lastFileResult) } }
    }

    // Inspection log.
    @Published private(set) var recent: [InspectionRecord] = []
    @Published private(set) var inspected = 0
    @Published private(set) var passed = 0
    @Published private(set) var reviewed = 0
    @Published private(set) var failed = 0
    /// Camera and video boards logged with Inspect Board in this session, for their IDs
    /// (CAM-00001, CAM-00002, ... for a camera and VID-00001, VID-00002, ... for a video).
    @Published private(set) var streamBoards = 0

    /// A sidebar row to scroll to. CI mode uses it for its screenshot of the Model and Inspection log sections.
    @Published var sidebarTarget: String?

    let pipeline = InspectionPipeline()
    /// The self-test writes its own log, so its boards never mix with a real inspection log.
    let log = InspectionLog(folderName: CIRunner.isActive ? "PCBInspector-selftest" : "PCBInspector")
    private var camera: CameraSource?
    private var video: VideoSource?
    /// Goes up with every source change. Each frame carries the value of its source.
    private(set) var sourceGeneration = 0
    private(set) var lastResult: FrameResult?
    /// Every defect of the board on screen above the detection floor, before the review threshold.
    private(set) var decoded: [Detection] = []
    private var lastFileResult: FrameResult?
    private var lastResultTime: CFTimeInterval?
    private var advanceTask: Task<Void, Never>?
    private var started = false
    /// Called after a file result is shown and logged. Used by the CI runner.
    var onFileInspected: ((FrameResult, Verdict) -> Void)?

    init() {
        pipeline.useSquareRegion = squareArea
        pipeline.onResult = { [weak self] result in self?.show(result) }
        pipeline.onStatus = { [weak self] text in self?.status = text }
    }

    var rules: InspectionRules {
        InspectionRules(failThreshold: Float(failThreshold), reviewThreshold: Float(reviewThreshold))
    }

    var classCounts: [ClassCount] {
        let names = modelInfo?.classNames ?? [:]
        let grouped = Dictionary(grouping: detections, by: \.classId)
        return names.keys.sorted().map { classId in
            ClassCount(classId: classId, label: names[classId] ?? "class \(classId)", count: grouped[classId]?.count ?? 0)
        }
    }

    var sourceTitle: String {
        switch source {
        case .none: return "No source"
        case .camera(let info): return info.name
        case .video(let url): return url.lastPathComponent
        case .folder(let url): return folderTitle ?? url.lastPathComponent
        case .files(let urls): return urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) image files"
        }
    }

    var sourceIcon: String {
        switch source {
        case .camera: return "camera"
        case .video: return "film"
        case .files: return "photo.on.rectangle"
        case .none, .folder: return "folder"
        }
    }

    /// Camera and video frames are analyzed as a stream: in the inspection area, logged with Inspect Board.
    var isStream: Bool {
        switch source {
        case .camera, .video: return true
        case .none, .folder, .files: return false
        }
    }

    var isVideo: Bool {
        if case .video = source { return true }
        return false
    }

    /// Image files from a folder or a pick, logged as soon as each one is inspected.
    var isImageList: Bool {
        switch source {
        case .folder, .files: return true
        case .none, .camera, .video: return false
        }
    }

    // MARK: - Start and model

    func start() {
        guard !started else { return }
        started = true
        if CIRunner.isActive {
            CIRunner.shared.run(with: self)
            return
        }
        refreshCameras()
        loadModel { [weak self] in
            guard let self, let first = self.cameras.first else {
                self?.status = "Open a folder of board images or connect a camera"
                return
            }
            self.selectCamera(first)
        }
    }

    func loadModel(then next: (() -> Void)? = nil) {
        status = "Loading RF-DETR"
        computePlan = nil
        let choice = computeChoice
        pipeline.load(choice) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let info):
                self.modelInfo = info
                self.log.configure(classNames: info.classNames)
                self.status = ""
                Task { await self.readComputePlan(info: info, choice: choice) }
                next?()
            case .failure(let error):
                self.status = "Could not load RF-DETR. \(error.localizedDescription)"
            }
        }
    }

    private func readComputePlan(info: ModelInfo, choice: ComputeChoice) async {
        let summary = try? await ComputePlanReader.summary(modelURL: info.modelURL, choice: choice)
        if choice == computeChoice { computePlan = summary }
    }

    // MARK: - Sources

    func refreshCameras() {
        cameras = CameraInfo.available()
    }

    func selectCamera(_ info: CameraInfo) {
        stopSources()
        let source = CameraSource(deviceID: info.id)
        let generation = sourceGeneration
        source.onFrame = { [pipeline] pixelBuffer in
            pipeline.processStreamFrame(pixelBuffer, name: "Camera", generation: generation)
        }
        source.onError = { [weak self] message in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.status = message } }
        }
        camera = source
        self.source = .camera(info)
        status = ""
        source.start()
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose a folder of board images"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        useFolder(url)
    }

    func chooseImageFiles() {
        let panel = NSOpenPanel()
        panel.title = "Choose board images"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        useImageFiles(panel.urls)
    }

    func chooseVideo() {
        let panel = NSOpenPanel()
        panel.title = "Choose a video of boards"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.movie]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        useVideo(url)
    }

    /// Plays a video file and sends its frames down the same path as camera frames.
    func useVideo(_ url: URL) {
        stopSources()
        let source = VideoSource(url: url)
        let generation = sourceGeneration
        source.onFrame = { [pipeline] pixelBuffer, seconds in
            // The frame's time in the video, such as 0:07.4, names the frame.
            let time = String(format: "%d:%04.1f", Int(seconds) / 60, seconds.truncatingRemainder(dividingBy: 60))
            pipeline.processStreamFrame(pixelBuffer, name: time, generation: generation)
        }
        source.onError = { [weak self] message in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.status = message
                    self?.videoState = .ended
                }
            }
        }
        source.onEnd = { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.videoState = .ended } }
        }
        video = source
        videoState = .playing
        self.source = .video(url)
        status = ""
        source.start()
    }

    /// Pauses or plays the video. A paused video keeps its frame on the screen for Inspect Board.
    func togglePause() {
        guard let video, videoState != .ended else { return }
        video.isPaused.toggle()
        videoState = video.isPaused ? .paused : .playing
    }

    func useFolder(_ url: URL, images: [URL]? = nil, title: String? = nil) {
        folderTitle = title
        useImages(images ?? ImageFiles.images(in: url), from: .folder(url))
    }

    /// Picked image files are inspected one after another, like the images of a folder.
    func useImageFiles(_ urls: [URL]) {
        let images = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        useImages(images, from: .files(images))
    }

    private func useImages(_ images: [URL], from source: Source) {
        stopSources()
        imageList = images
        imageIndex = 0
        self.source = source
        guard !images.isEmpty else {
            status = "No images in \(sourceTitle)"
            return
        }
        status = ""
        inspectImage(at: 0)
    }

    /// True while the folder or the picked files have an image after the one on screen.
    var hasNextImage: Bool {
        isImageList && imageIndex + 1 < imageList.count
    }

    /// Inspects the next image. The list stops at its last image, so no board is logged twice.
    func nextImage() {
        guard hasNextImage else { return }
        inspectImage(at: imageIndex + 1)
    }

    func inspectImage(at index: Int) {
        guard imageList.indices.contains(index) else { return }
        imageIndex = index
        pipeline.processImage(at: imageList[index], generation: sourceGeneration)
    }

    /// Stops the camera or the video and clears the board on screen before a new source starts.
    /// Frames of the old source that are still on their way carry the old generation, and show(_:) drops them.
    private func stopSources() {
        advanceTask?.cancel()
        camera?.stop()
        camera = nil
        video?.stop()
        video = nil
        sourceGeneration += 1
        lastResult = nil
        lastFileResult = nil
        lastResultTime = nil
        decoded = []
        detections = []
        frame = nil
        region = nil
        boardName = ""
        verdict = nil
        fps = 0
    }

    // MARK: - Results

    private func show(_ result: FrameResult) {
        guard result.generation == sourceGeneration else { return }  // a frame of a closed source
        // The frame rate uses the processing timestamps, so main-thread delays do not distort it.
        if let lastResultTime, result.processedAt > lastResultTime, result.origin == .stream {
            let current = 1 / (result.processedAt - lastResultTime)
            fps = fps == 0 ? current : 0.9 * fps + 0.1 * current
        }
        lastResultTime = result.processedAt
        modelMs = modelMs == 0 ? result.inferenceMs : 0.9 * modelMs + 0.1 * result.inferenceMs
        lastResult = result
        frame = result.image
        decoded = result.detections
        region = result.origin == .stream ? result.region : nil
        boardName = result.name
        applyReviewThreshold()

        // Every image file is one board, so it is logged as soon as it is inspected.
        if result.origin == .file, let verdict {
            lastFileResult = result
            record(result, verdict: verdict, boardID: result.name)
            onFileInspected?(result, verdict)
            scheduleNext(after: result)
        }
    }

    /// The window shows, counts and logs only the defects above the review threshold.
    private func applyReviewThreshold() {
        detections = decoded.filter { $0.score > Float(reviewThreshold) }
        updateVerdict()
    }

    private func updateVerdict() {
        guard lastResult != nil else { return }
        verdict = rules.verdict(for: detections)
    }

    /// Logs the camera or video frame on screen as one inspected board.
    func inspectNow() {
        guard let result = lastResult, result.origin == .stream, let verdict else { return }
        streamBoards += 1
        let prefix = isVideo ? "VID" : "CAM"
        record(result, verdict: verdict, boardID: "\(prefix)-" + String(format: "%05d", streamBoards))
    }

    private func record(_ result: FrameResult, verdict: Verdict, boardID: String) {
        let time = Date()
        let evidenceFile = verdict == .pass ? nil
            : InspectionLog.evidenceName(time: time, boardID: boardID, verdict: verdict)
        let record = InspectionRecord(
            time: time,
            boardID: boardID,
            // A video board also records where it is in the video, such as "line.mp4 at 0:07.4".
            source: isVideo ? "\(sourceTitle) at \(result.name)" : sourceTitle,
            verdict: verdict,
            counts: Dictionary(grouping: detections, by: \.classId).mapValues(\.count),
            maxScore: detections.map(\.score).max() ?? 0,
            modelMs: result.inferenceMs,
            evidenceFile: evidenceFile)
        let evidence = evidenceFile == nil ? nil
            : log.renderEvidence(result, detections: detections, verdict: verdict, title: boardID)
        log.append(record, evidence: evidence)

        inspected += 1
        switch verdict {
        case .pass: passed += 1
        case .review: reviewed += 1
        case .fail: failed += 1
        }
        recent.insert(record, at: 0)
        if recent.count > 6 { recent.removeLast() }
    }

    private func scheduleNext(after result: FrameResult) {
        guard autoAdvance, hasNextImage else { return }
        advanceTask?.cancel()
        advanceTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self, self.autoAdvance else { return }
            self.nextImage()
        }
    }

    // MARK: - Log files

    func exportLog() {
        let panel = NSSavePanel()
        panel.title = "Export the inspection log"
        panel.nameFieldStringValue = "inspection-log.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try log.exportCopy(to: url)
        } catch {
            status = "Could not export the log. \(error.localizedDescription)"
        }
    }

    func revealLog() {
        log.revealInFinder()
    }

    /// Share of the logged inspections that passed. A board inspected twice counts twice.
    var passRate: Double? {
        inspected == 0 ? nil : Double(passed) / Double(inspected)
    }

    private static func rounded(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }
}
