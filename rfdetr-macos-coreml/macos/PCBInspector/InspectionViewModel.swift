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
        case folder(URL)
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

    // Inspection rules. The sliders start at the defaults of InspectionRules.
    @Published var failThreshold = Double(InspectionRules().failThreshold) {
        didSet {
            if reviewThreshold > failThreshold { reviewThreshold = failThreshold }
            updateVerdict()
        }
    }
    @Published var reviewThreshold = Double(InspectionRules().reviewThreshold) {
        didSet {
            if reviewThreshold > failThreshold { failThreshold = reviewThreshold }
            pipeline.threshold = Float(reviewThreshold)
            updateVerdict()
        }
    }

    // Sources.
    @Published private(set) var source: Source = .none
    @Published private(set) var cameras: [CameraInfo] = []
    @Published var squareArea = true {
        didSet { pipeline.useSquareRegion = squareArea }
    }
    @Published private(set) var folderImages: [URL] = []
    @Published private(set) var folderTitle: String?
    @Published private(set) var folderIndex = 0
    @Published var autoAdvance = false {
        didSet { if autoAdvance, case .folder = source, let lastFileResult { scheduleNext(after: lastFileResult) } }
    }

    // Inspection log.
    @Published private(set) var recent: [InspectionRecord] = []
    @Published private(set) var inspected = 0
    @Published private(set) var passed = 0
    @Published private(set) var reviewed = 0
    @Published private(set) var failed = 0
    /// Camera boards logged with Inspect Board in this session, for their IDs (CAM-00001, CAM-00002, ...).
    @Published private(set) var cameraBoards = 0

    /// A sidebar row to scroll to. CI mode uses it for its screenshot of the Model and Inspection log sections.
    @Published var sidebarTarget: String?

    let pipeline = InspectionPipeline()
    let log = InspectionLog()
    private var camera: CameraSource?
    private(set) var lastResult: FrameResult?
    private var lastFileResult: FrameResult?
    private var lastResultTime: CFTimeInterval?
    private var advanceTask: Task<Void, Never>?
    private var started = false
    /// Called after a file result is shown and logged. Used by the CI runner.
    var onFileInspected: ((FrameResult, Verdict) -> Void)?

    init() {
        pipeline.threshold = Float(reviewThreshold)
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
        case .folder(let url): return folderTitle ?? url.lastPathComponent
        }
    }

    var isCamera: Bool {
        if case .camera = source { return true }
        return false
    }

    var isFolder: Bool {
        if case .folder = source { return true }
        return false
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
        let source = CameraSource(deviceID: info.id)
        connect(source, info: info)
        source.start()
    }

    /// Sends the frames of a camera source to the pipeline and makes it the current source.
    func connect(_ source: CameraSource, info: CameraInfo) {
        stopSources()
        source.onFrame = { [pipeline] pixelBuffer in pipeline.processCameraFrame(pixelBuffer) }
        source.onError = { [weak self] message in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.status = message } }
        }
        camera = source
        self.source = .camera(info)
        status = ""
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

    func useFolder(_ url: URL, images: [URL]? = nil, title: String? = nil) {
        stopSources()
        folderImages = images ?? ImageFiles.images(in: url)
        folderTitle = title
        folderIndex = 0
        source = .folder(url)
        guard !folderImages.isEmpty else {
            status = "No images in \(url.lastPathComponent)"
            return
        }
        status = ""
        inspectFolderImage(at: 0)
    }

    func nextImage() {
        guard isFolder, !folderImages.isEmpty else { return }
        inspectFolderImage(at: (folderIndex + 1) % folderImages.count)
    }

    func inspectFolderImage(at index: Int) {
        guard folderImages.indices.contains(index) else { return }
        folderIndex = index
        pipeline.processImage(at: folderImages[index])
    }

    private func stopSources() {
        advanceTask?.cancel()
        camera?.stop()
        camera = nil
    }

    // MARK: - Results

    private func show(_ result: FrameResult) {
        // The frame rate uses the processing timestamps, so main-thread delays do not distort it.
        if let lastResultTime, result.processedAt > lastResultTime, result.origin == .camera {
            let current = 1 / (result.processedAt - lastResultTime)
            fps = fps == 0 ? current : 0.9 * fps + 0.1 * current
        }
        lastResultTime = result.processedAt
        modelMs = modelMs == 0 ? result.inferenceMs : 0.9 * modelMs + 0.1 * result.inferenceMs
        lastResult = result
        frame = result.image
        detections = result.detections
        region = result.origin == .camera ? result.region : nil
        boardName = result.name
        updateVerdict()

        // Every image file is one board, so it is logged as soon as it is inspected.
        if result.origin == .file, let verdict {
            lastFileResult = result
            record(result, verdict: verdict, boardID: result.name)
            onFileInspected?(result, verdict)
            scheduleNext(after: result)
        }
    }

    private func updateVerdict() {
        guard lastResult != nil else { return }
        verdict = rules.verdict(for: detections)
    }

    /// Logs the camera frame on screen as one inspected board.
    func inspectNow() {
        guard let result = lastResult, result.origin == .camera, let verdict else { return }
        cameraBoards += 1
        record(result, verdict: verdict, boardID: String(format: "CAM-%05d", cameraBoards))
    }

    private func record(_ result: FrameResult, verdict: Verdict, boardID: String) {
        let time = Date()
        let evidenceFile = verdict == .pass ? nil
            : InspectionLog.evidenceName(time: time, boardID: boardID, verdict: verdict)
        let record = InspectionRecord(
            time: time,
            boardID: boardID,
            source: sourceTitle,
            verdict: verdict,
            counts: Dictionary(grouping: result.detections, by: \.classId).mapValues(\.count),
            maxScore: result.detections.map(\.score).max() ?? 0,
            modelMs: result.inferenceMs,
            evidenceFile: evidenceFile)
        let evidence = evidenceFile == nil ? nil : log.renderEvidence(result, verdict: verdict, title: boardID)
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
        guard autoAdvance, isFolder, folderImages.count > 1 else { return }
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

    var firstPassYield: Double? {
        inspected == 0 ? nil : Double(passed) / Double(inspected)
    }
}
