import AppKit
import CoreMedia
import CoreML
import Foundation
import Metal
import QuartzCore
import SwiftUI

/// CI mode, started with the `-selftest` launch argument (and optionally `-computeUnits <choice>`).
///
/// 1. Runs RF-DETR on each bundled board-*.png and writes selftest.json, with the input tensor of the
///    first image, so CI can compare the Swift results with Python.
/// 2. Reads the Core ML compute plan for every compute unit choice and writes computeplan.json.
/// 3. Inspects the same images through the normal folder path, one at a time.
/// 4. Sends the simulated camera frames (camera-*.png) through CameraSource and the camera path of the
///    pipeline, logs each one with Inspect Board, and writes camera.json. The test Mac has no camera.
/// 5. Scrolls the sidebar to the Model and Inspection log sections.
/// 6. Checks InspectionRules at the edges of the two thresholds and writes rules-check.json.
///
/// With `-screenshots YES`, the app waits after each view until the CI script has taken a screenshot.
/// Files go to Documents/PCBInspector/ci. The CI script finds that folder in the app's stdout.
@MainActor
final class CIRunner {
    static let shared = CIRunner()

    static var isActive: Bool {
        ProcessInfo.processInfo.arguments.contains("-selftest")
    }

    private var folder: URL = FileManager.default.temporaryDirectory
    private var pending: CheckedContinuation<Void, Never>?
    private var fallbackWindow: NSWindow?
    private var screenshots = false
    private var step = 0
    private let cameraQueue = DispatchQueue(label: "ci.simulated-camera", qos: .userInitiated)

    func run(with model: InspectionViewModel) {
        Task { await runAll(model) }
    }

    private func runAll(_ model: InspectionViewModel) async {
        folder = model.log.folder.appendingPathComponent("ci", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        say("ci-folder \(folder.path)")
        screenshots = Self.argument(after: "-screenshots") == "YES"

        // Load the model with the compute units CI asked for.
        let requested = Self.argument(after: "-computeUnits").flatMap(ComputeChoice.init(rawValue:)) ?? .cpuAndGPU
        if requested != model.computeChoice {
            model.computeChoice = requested  // didSet loads the model
        } else {
            model.loadModel()
        }
        guard let info = await waitForModel(model) else {
            say("model did not load: \(model.status)")
            write(["error": model.status], to: "done.json")
            NSApp.terminate(nil)
            return
        }

        let images = (Bundle.main.urls(forResourcesWithExtension: "png", subdirectory: nil) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("board-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        say("self-test images: \(images.map(\.lastPathComponent).joined(separator: ", "))")

        // 1. Detections and timing for the Swift vs Python comparison.
        let report = await withCheckedContinuation { continuation in
            model.pipeline.runSelfTest(
                images: images, threshold: Float(model.reviewThreshold), choice: requested, folder: folder
            ) { report in
                continuation.resume(returning: report)
            }
        }
        // The cameras the Mac can see, through the same call the window uses.
        model.refreshCameras()
        say("cameras: \(model.cameras.isEmpty ? "none" : model.cameras.map(\.name).joined(separator: ", "))")
        if var report {
            report.environment = Self.environment(info: info)
            report.environment["cameras"] = model.cameras.isEmpty ? "none" : model.cameras.map(\.name).joined(separator: ", ")
            writeEncodable(report, to: "selftest.json")
            say("selftest.json written for \(report.images.count) images")
            if let zero = report.thresholdZero {
                say("threshold 0 on \(zero.image): \(zero.scores.count) detections kept, num_select \(zero.numSelect)")
            }
        }

        // 2. Where Core ML plans to run the model for each choice of compute units.
        var plans: [ComputePlanSummary] = []
        for choice in ComputeChoice.allCases {
            do {
                if let plan = try await ComputePlanReader.summary(modelURL: info.modelURL, choice: choice) {
                    plans.append(plan)
                    say("compute plan \(choice.rawValue): \(plan.text)")
                }
            } catch {
                say("compute plan \(choice.rawValue) failed: \(error.localizedDescription)")
            }
        }
        writeEncodable(plans, to: "computeplan.json")

        // 3. The window, sized to fit the screen and in front.
        var waits = 0
        while !NSApp.windows.contains(where: { $0.isVisible }), waits < 75 {
            try? await Task.sleep(for: .milliseconds(200))
            waits += 1
        }
        say("windows: " + NSApp.windows.map { "\($0.windowNumber) visible=\($0.isVisible)" }.joined(separator: ", "))
        if !NSApp.windows.contains(where: { $0.isVisible }) {
            // SwiftUI opens the window at a normal launch. If it has not, host the same view in an AppKit window.
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1000, height: 660),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false)
            window.title = "PCB Inspector"
            window.contentView = NSHostingView(rootView: ContentView(model: model))
            window.makeKeyAndOrderFront(nil)
            fallbackWindow = window
            say("opened a fallback window")
        }
        guard let window = NSApp.windows.first(where: { $0.isVisible }) ?? NSApp.windows.first else {
            say("no window")
            write(["error": "no window"], to: "done.json")
            return
        }
        prepare(window)
        try? await Task.sleep(for: .seconds(1))

        // 4. The demo: the same images through the normal folder path, one board at a time.
        model.onFileInspected = { [weak self] _, _ in
            self?.pending?.resume()
            self?.pending = nil
        }
        for index in images.indices {
            await withCheckedContinuation { continuation in
                pending = continuation
                if index == 0 {
                    model.useFolder(Bundle.main.resourceURL ?? folder, images: images, title: "Sample boards")
                } else {
                    model.inspectFolderImage(at: index)
                }
            }
            try? await Task.sleep(for: .milliseconds(900))  // let SwiftUI draw the new board
            await capture(window, ["board": images[index].lastPathComponent, "verdict": model.verdict?.rawValue ?? ""])
        }

        // 5. Simulated camera frames through CameraSource and the camera path of the pipeline.
        let frames = (Bundle.main.urls(forResourcesWithExtension: "png", subdirectory: nil) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("camera-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        if !frames.isEmpty {
            let camera = CameraSource(deviceID: "simulated-camera")
            model.connect(camera, info: CameraInfo(id: "simulated-camera", name: "Simulated camera"))
            var records: [CameraFrameRecord] = []
            for (index, url) in frames.enumerated() {
                // The third frame runs with the square inspection area turned off, so the full-frame path runs too.
                model.squareArea = index < 2
                guard let image = ImageFiles.loadImage(at: url),
                      let pixelBuffer = ImageFiles.makePixelBuffer(from: image),
                      let sample = Self.sampleBuffer(from: pixelBuffer) else {
                    say("could not make a camera frame from \(url.lastPathComponent)")
                    continue
                }
                let before = model.lastResult?.processedAt ?? 0
                nonisolated(unsafe) let frame = sample
                cameraQueue.async { camera.deliver(frame) }
                guard let result = await waitForCameraResult(model, after: before) else {
                    say("no result for the camera frame \(url.lastPathComponent)")
                    continue
                }
                try? await Task.sleep(for: .milliseconds(900))  // let SwiftUI draw the frame
                let boardID = String(format: "CAM-%05d", model.cameraBoards + 1)
                model.inspectNow()  // the Inspect Board command
                let region = result.region
                records.append(CameraFrameRecord(
                    file: url.lastPathComponent,
                    boardID: boardID,
                    width: image.width,
                    height: image.height,
                    region: [Int(region.minX), Int(region.minY), Int(region.width), Int(region.height)],
                    threshold: Float(model.reviewThreshold),
                    verdict: model.verdict?.rawValue ?? "",
                    detections: result.detections.map(SelfTestDetection.init)))
                say("camera frame \(url.lastPathComponent): region \(records.last!.region), "
                    + "\(result.detections.count) defects, \(model.verdict?.rawValue ?? ""), logged as \(boardID)")
                await capture(window, ["board": url.lastPathComponent, "camera": boardID, "verdict": model.verdict?.rawValue ?? ""])
            }
            model.squareArea = true
            writeEncodable(CameraReport(source: "simulated", frames: records), to: "camera.json")
        }

        // The device slots of the compute plan readout, for every device Core ML lists on this Mac.
        let slots = MLModel.availableComputeDevices.map { "\(Self.describe($0)): \(ComputePlanReader.slot(of: $0))" }
        say("compute device slots: \(slots.joined(separator: ", "))")

        // 6. The Model and Inspection log sections of the sidebar.
        model.sidebarTarget = "model"
        try? await Task.sleep(for: .milliseconds(900))
        await capture(window, ["view": "Model and Inspection log sections"])

        // 7. The inspection rules at the edges of the two thresholds, with the app's own InspectionRules.
        let rules = model.rules
        let scores: [Float?] = [nil, 0.25, 0.30, 0.31, 0.49, 0.50, 0.89]
        let checks = scores.map { score -> [String: String] in
            let detections = score.map { [Detection(classId: 1, label: "missing_hole", score: $0, rect: .zero)] } ?? []
            return [
                "highestScore": score.map { String(format: "%.2f", $0) } ?? "no defect",
                "verdict": rules.verdict(for: detections).rawValue,
            ]
        }
        writeEncodable(checks, to: "rules-check.json")
        say("rules (fail \(rules.failThreshold), review \(rules.reviewThreshold)): "
            + checks.map { "\($0["highestScore"] ?? "") \($0["verdict"] ?? "")" }.joined(separator: ", "))

        write([
            "inspected": "\(model.inspected)",
            "passed": "\(model.passed)",
            "reviewed": "\(model.reviewed)",
            "failed": "\(model.failed)",
            "csv": model.log.csvURL.path,
        ], to: "summary.json")
        try? await Task.sleep(for: .seconds(1))
        write(["status": "done"], to: "done.json")
        say("done")
        try? await Task.sleep(for: .seconds(3))
        NSApp.terminate(nil)
    }

    // MARK: - Helpers

    /// Saves an AppKit snapshot of the window and, with `-screenshots YES`, waits for the CI script's screenshot.
    private func capture(_ window: NSWindow, _ info: [String: String]) async {
        step += 1
        let name = String(format: "step-%02d", step)
        if let snapshot = Self.snapshot(of: window) {
            ImageFiles.writePNG(snapshot, to: folder.appendingPathComponent("app-\(name).png"))
        }
        write(info, to: "\(name).ready")
        if screenshots {
            _ = await waitForFile(folder.appendingPathComponent("\(name).captured"), seconds: 20)
        }
    }

    private func waitForCameraResult(_ model: InspectionViewModel, after time: CFTimeInterval) async -> FrameResult? {
        for _ in 0..<150 {
            if let result = model.lastResult, result.origin == .camera, result.processedAt > time { return result }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return nil
    }

    /// A sample buffer around a pixel buffer, as AVCaptureVideoDataOutput delivers it.
    private static func sampleBuffer(from pixelBuffer: CVPixelBuffer) -> CMSampleBuffer? {
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer, formatDescriptionOut: &format)
        guard let format else { return nil }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer, formatDescription: format,
            sampleTiming: &timing, sampleBufferOut: &sample)
        return sample
    }

    private func waitForModel(_ model: InspectionViewModel) async -> ModelInfo? {
        for _ in 0..<1500 {
            if let info = model.modelInfo { return info }
            if model.status.hasPrefix("Could not") { return nil }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return nil
    }

    private func waitForFile(_ url: URL, seconds: Double) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if FileManager.default.fileExists(atPath: url.path) { return true }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return false
    }

    private func prepare(_ window: NSWindow) {
        let screen = window.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let width = min(1360, visible.width - 24), height = min(860, visible.height - 24)
        window.setFrame(
            NSRect(x: visible.midX - width / 2, y: visible.midY - height / 2, width: width, height: height),
            display: true)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        let frame = window.frame
        write([
            "windowNumber": "\(window.windowNumber)",
            "frame": "\(Int(frame.minX)) \(Int(frame.minY)) \(Int(frame.width)) \(Int(frame.height))",
            "screen": "\(Int(screen?.frame.width ?? 0)) \(Int(screen?.frame.height ?? 0))",
            "backingScale": "\(window.backingScaleFactor)",
        ], to: "window.json")
        say("window \(window.windowNumber) at \(Int(frame.width)) x \(Int(frame.height))")
    }

    /// The window's content drawn by AppKit, a fallback when the CI script cannot take a screenshot.
    private static func snapshot(of window: NSWindow) -> CGImage? {
        guard let view = window.contentView else { return nil }
        let bounds = view.bounds
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = bounds.size
        view.cacheDisplay(in: bounds, to: rep)
        return rep.cgImage
    }

    private static func environment(info: ModelInfo) -> [String: String] {
        var values = [
            "os": ProcessInfo.processInfo.operatingSystemVersionString,
            "model": "\(info.variant) \(info.precision)",
            "input": "\(info.inputWidth)x\(info.inputHeight)",
            "loadMs": String(format: "%.0f", info.loadMs),
        ]
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var machine = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &machine, &size, nil, 0)
        values["hardware"] = String(cString: machine)
        values["computeDevices"] = MLModel.availableComputeDevices.map(Self.describe).joined(separator: ", ")
        return values
    }

    private static func describe(_ device: MLComputeDevice) -> String {
        switch device {
        case .cpu: return "CPU"
        case .gpu(let gpu): return "GPU (\(gpu.metalDevice.name))"
        case .neuralEngine(let engine): return "Neural Engine (\(engine.totalCoreCount) cores)"
        @unknown default: return "unknown"
        }
    }

    private static func argument(after flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    private func write(_ values: [String: String], to name: String) {
        writeEncodable(values, to: name)
    }

    private func writeEncodable<T: Encodable>(_ value: T, to name: String) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: folder.appendingPathComponent(name), options: .atomic)
    }

    private func say(_ message: String) {
        FileHandle.standardOutput.write(Data("[PCBInspector] \(message)\n".utf8))
    }
}

// MARK: - Self-test on the pipeline queue

nonisolated struct SelfTestDetection: Codable, Sendable {
    let classId: Int
    let label: String
    let score: Float
    /// x1, y1, x2, y2 in image pixels.
    let box: [Double]

    init(_ detection: Detection) {
        classId = detection.classId
        label = detection.label
        score = detection.score
        box = [detection.rect.minX, detection.rect.minY, detection.rect.maxX, detection.rect.maxY].map { Double($0) }
    }
}

nonisolated struct SelfTestImage: Codable, Sendable {
    let file: String
    let width: Int
    let height: Int
    let preprocessMs: Double
    let inferenceMs: Double
    let postprocessMs: Double
    let detections: [SelfTestDetection]
}

nonisolated struct SelfTestTiming: Codable, Sendable {
    let image: String
    let runs: Int
    let medianPreprocessMs: Double
    let medianInferenceMs: Double
    let medianPostprocessMs: Double
}

nonisolated struct SelfTestTensor: Codable, Sendable {
    let image: String
    let file: String
    let shape: [Int]
}

/// Every pair scores above threshold 0, so the num_select cap alone decides how many detections are kept.
nonisolated struct SelfTestThresholdZero: Codable, Sendable {
    let image: String
    let numSelect: Int
    let scores: [Float]
}

nonisolated struct SelfTestReport: Codable, Sendable {
    let computeUnits: String
    let threshold: Float
    let images: [SelfTestImage]
    let timing: SelfTestTiming?
    let inputTensor: SelfTestTensor?
    let thresholdZero: SelfTestThresholdZero?
    var environment: [String: String] = [:]
}

nonisolated struct CameraFrameRecord: Codable, Sendable {
    let file: String
    let boardID: String
    let width: Int
    let height: Int
    /// x, y, width, height of the inspection area in frame pixels.
    let region: [Int]
    let threshold: Float
    let verdict: String
    let detections: [SelfTestDetection]
}

nonisolated struct CameraReport: Codable, Sendable {
    let source: String
    let frames: [CameraFrameRecord]
}

nonisolated extension InspectionPipeline {
    /// Runs RF-DETR on each image, times repeated runs on the first one and saves its input tensor.
    func runSelfTest(
        images: [URL],
        threshold: Float,
        choice: ComputeChoice,
        folder: URL,
        completion: @escaping @MainActor (SelfTestReport?) -> Void
    ) {
        queue.async {
            guard let detector = self.detector else {
                DispatchQueue.main.async { MainActor.assumeIsolated { completion(nil) } }
                return
            }
            var entries: [SelfTestImage] = []
            var timing: SelfTestTiming?
            var tensor: SelfTestTensor?
            var zero: SelfTestThresholdZero?

            for (index, url) in images.enumerated() {
                guard let image = ImageFiles.loadImage(at: url),
                      let pixelBuffer = ImageFiles.makePixelBuffer(from: image) else {
                    self.log("self-test could not read \(url.lastPathComponent)")
                    continue
                }
                let region = CGRect(x: 0, y: 0, width: image.width, height: image.height)
                guard let output = try? detector.detect(pixelBuffer, region: region, threshold: threshold) else {
                    self.log("self-test prediction failed on \(url.lastPathComponent)")
                    continue
                }
                entries.append(SelfTestImage(
                    file: url.lastPathComponent,
                    width: image.width,
                    height: image.height,
                    preprocessMs: output.preprocessMs,
                    inferenceMs: output.inferenceMs,
                    postprocessMs: output.postprocessMs,
                    detections: output.detections.map(SelfTestDetection.init)))

                if index == 0 {
                    // The exact model input, for the comparison with rfdetr's own preprocessing.
                    let values = detector.inputTensor(for: pixelBuffer, region: region)
                    let file = "input-\(url.deletingPathExtension().lastPathComponent).f32"
                    let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
                    try? data.write(to: folder.appendingPathComponent(file))
                    tensor = SelfTestTensor(
                        image: url.lastPathComponent, file: file,
                        shape: [1, 3, detector.inputHeight, detector.inputWidth])

                    // Repeated runs on one image, after two warm-up runs.
                    var pre: [Double] = [], model: [Double] = [], post: [Double] = []
                    for run in 0..<12 {
                        guard let timed = try? detector.detect(pixelBuffer, region: region, threshold: threshold) else { break }
                        if run >= 2 {
                            pre.append(timed.preprocessMs)
                            model.append(timed.inferenceMs)
                            post.append(timed.postprocessMs)
                        }
                    }
                    if !model.isEmpty {
                        timing = SelfTestTiming(
                            image: url.lastPathComponent, runs: model.count,
                            medianPreprocessMs: Self.median(pre), medianInferenceMs: Self.median(model),
                            medianPostprocessMs: Self.median(post))
                    }

                    // Threshold 0 keeps every pair, so the decoder has to apply the num_select cap.
                    if let all = try? detector.detect(pixelBuffer, region: region, threshold: 0) {
                        zero = SelfTestThresholdZero(
                            image: url.lastPathComponent, numSelect: detector.numSelect,
                            scores: all.detections.map(\.score))
                    }
                }
            }

            let report = SelfTestReport(
                computeUnits: choice.rawValue, threshold: threshold, images: entries, timing: timing,
                inputTensor: tensor, thresholdZero: zero)
            DispatchQueue.main.async { MainActor.assumeIsolated { completion(report) } }
        }
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        return sorted.count % 2 == 1
            ? sorted[sorted.count / 2]
            : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
    }
}
