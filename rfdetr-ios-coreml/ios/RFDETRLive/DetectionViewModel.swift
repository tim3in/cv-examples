import Combine
import CoreGraphics
import Foundation
import QuartzCore

/// Number of objects of one class in the current frame.
nonisolated struct ClassCount: Identifiable {
    let classId: Int
    let label: String
    let count: Int
    var id: Int { classId }
}

/// Screen state: the latest analyzed frame, its detections and a few speed numbers.
@MainActor
final class DetectionViewModel: ObservableObject {
    @Published private(set) var frame: CGImage?
    @Published private(set) var detections: [Detection] = []
    @Published private(set) var status = "Loading RF-DETR"
    @Published private(set) var isLoading = true
    @Published private(set) var fps: Double = 0
    @Published private(set) var inferenceMs: Double = 0
    @Published var threshold: Double = 0.5 {
        didSet { pipeline.threshold = Float(threshold) }
    }

    @Published private(set) var sourceName: String
    /// The Simulator runs on the Mac, so its speed says nothing about an iPhone.
    let showsSpeed: Bool
    private let source: FrameSource
    private let pipeline = DetectionPipeline()
    private var lastResultTime: CFTimeInterval?
    private var started = false

    init() {
        #if targetEnvironment(simulator)
        // The Simulator has no camera, so a bundled video stands in for it.
        if let url = Bundle.main.url(forResource: "demo", withExtension: "mp4") {
            source = VideoFileSource(url: url)
            sourceName = "Sample video in the Simulator"
        } else {
            source = FrameSource()
            sourceName = "No sample video in the app"
        }
        showsSpeed = false
        #else
        source = CameraSource()
        sourceName = "Back camera"
        showsSpeed = true
        #endif

        pipeline.onResult = { [weak self] result in self?.show(result) }
        pipeline.onStatus = { [weak self] text in
            self?.status = text
            self?.isLoading = false
        }
    }

    func start() {
        guard !started else { return }
        started = true
        if ProcessInfo.processInfo.arguments.contains("-selftest") {
            sourceName = "Self-test images"
            status = "Running the self-test"
            let images = (Bundle.main.urls(forResourcesWithExtension: "png", subdirectory: nil) ?? [])
                .filter { $0.lastPathComponent.hasPrefix("selftest") }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            pipeline.runSelfTest(on: images, threshold: Float(threshold))
        } else {
            pipeline.start(with: source)
        }
    }

    func stop() {
        source.stop()
    }

    /// Objects per class in the current frame, most frequent first.
    var counts: [ClassCount] {
        Dictionary(grouping: detections, by: \.classId)
            .compactMap { classId, items in
                items.first.map { ClassCount(classId: classId, label: $0.label, count: items.count) }
            }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.label < $1.label }
    }

    private func show(_ result: FrameResult) {
        // FPS uses the processing timestamps, so main-thread delays do not distort it.
        if let lastResultTime, result.processedAt > lastResultTime {
            let current = 1 / (result.processedAt - lastResultTime)
            fps = fps == 0 ? current : 0.9 * fps + 0.1 * current
        }
        lastResultTime = result.processedAt
        inferenceMs = inferenceMs == 0 ? result.inferenceMs : 0.9 * inferenceMs + 0.1 * result.inferenceMs
        frame = result.image
        detections = result.detections
    }
}
