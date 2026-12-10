import CoreImage
import CoreVideo
import Foundation
import ImageIO
import QuartzCore

/// Everything the screen needs for one analyzed frame. CGImage is immutable, so sharing it is safe.
nonisolated struct FrameResult: @unchecked Sendable {
    let image: CGImage
    let detections: [Detection]
    let inferenceMs: Double
}

/// Loads RF-DETR and runs it on frames from a `FrameSource`, off the main thread.
/// Results and status messages are delivered on the main queue.
nonisolated final class DetectionPipeline: @unchecked Sendable {
    var onResult: (@MainActor (FrameResult) -> Void)?
    var onStatus: (@MainActor (String) -> Void)?

    private let queue = DispatchQueue(label: "rfdetr.pipeline", qos: .userInitiated)
    private let ciContext = CIContext()
    private let lock = NSLock()
    private var currentThreshold: Float = 0.5
    private var detector: RFDETRDetector?
    private var frameCount = 0

    /// Confidence threshold, read from the frame queue and written from the UI.
    var threshold: Float {
        get { lock.withLock { currentThreshold } }
        set { lock.withLock { currentThreshold = newValue } }
    }

    /// Loads the model, then connects and starts the frame source.
    func start(with source: FrameSource) {
        queue.async {
            guard self.loadDetector() else { return }
            source.onFrame = { [weak self] pixelBuffer in
                self?.process(pixelBuffer)
            }
            source.start()
        }
    }

    private func loadDetector() -> Bool {
        if detector != nil { return true }
        do {
            let started = CACurrentMediaTime()
            detector = try RFDETRDetector()
            log("RF-DETR loaded in \(Int((CACurrentMediaTime() - started) * 1000)) ms")
            post(status: "")
            return true
        } catch {
            log("RF-DETR failed to load: \(error.localizedDescription)")
            post(status: "Could not load RF-DETR. \(error.localizedDescription)")
            return false
        }
    }

    /// Runs on the frame source's queue, one frame at a time.
    private func process(_ pixelBuffer: CVPixelBuffer) {
        guard let detector,
              let output = try? detector.detect(pixelBuffer, threshold: threshold) else { return }
        let extent = CGRect(
            x: 0, y: 0,
            width: CVPixelBufferGetWidth(pixelBuffer),
            height: CVPixelBufferGetHeight(pixelBuffer))
        guard let image = ciContext.createCGImage(CIImage(cvPixelBuffer: pixelBuffer), from: extent) else { return }

        frameCount += 1
        if frameCount % 30 == 0 {
            log(String(
                format: "frame %d: preprocess %.1f ms, model %.1f ms, decode %.1f ms, %d objects",
                frameCount, output.preprocessMs, output.inferenceMs, output.postprocessMs, output.detections.count))
        }
        deliver(FrameResult(image: image, detections: output.detections, inferenceMs: output.inferenceMs))
    }

    // MARK: - Self-test

    /// Runs RF-DETR once on each bundled self-test image and writes the detections to
    /// Documents/selftest.json. CI compares that file with Python results for the same images.
    func runSelfTest(on images: [URL], threshold: Float) {
        queue.async {
            guard self.loadDetector(), let detector = self.detector else { return }
            var entries: [SelfTestImage] = []
            var firstResult: FrameResult?

            for url in images {
                guard let image = Self.loadImage(at: url),
                      let pixelBuffer = Self.makePixelBuffer(from: image),
                      let output = try? detector.detect(pixelBuffer, threshold: threshold) else {
                    self.log("self-test could not read \(url.lastPathComponent)")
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
                if firstResult == nil {
                    firstResult = FrameResult(image: image, detections: output.detections, inferenceMs: output.inferenceMs)
                }
            }

            self.write(SelfTestReport(
                model: "RFDETRNano",
                computeUnits: "cpuAndNeuralEngine",
                threshold: threshold,
                images: entries))
            if let firstResult { self.deliver(firstResult) }
            self.post(status: "")
        }
    }

    private func write(_ report: SelfTestReport) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(report),
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            log("self-test report could not be written")
            return
        }
        let url = documents.appendingPathComponent("selftest.json")
        do {
            try data.write(to: url, options: .atomic)
            log("self-test report written to \(url.path)")
        } catch {
            log("self-test report could not be written: \(error.localizedDescription)")
        }
    }

    private static func loadImage(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Draws a CGImage into a new BGRA pixel buffer, the same format the camera delivers.
    private static func makePixelBuffer(from image: CGImage) -> CVPixelBuffer? {
        let attributes = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
        ] as CFDictionary
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, image.width, image.height, kCVPixelFormatType_32BGRA, attributes, &buffer)
        guard let buffer else { return nil }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return buffer
    }

    // MARK: - Main queue delivery

    private func deliver(_ result: FrameResult) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.onResult?(result)
            }
        }
    }

    private func post(status: String) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.onStatus?(status)
            }
        }
    }

    private func log(_ message: String) {
        FileHandle.standardOutput.write(Data("[RFDETRLive] \(message)\n".utf8))
    }
}

// MARK: - Self-test report

nonisolated struct SelfTestDetection: Encodable {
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

nonisolated struct SelfTestImage: Encodable {
    let file: String
    let width: Int
    let height: Int
    let preprocessMs: Double
    let inferenceMs: Double
    let postprocessMs: Double
    let detections: [SelfTestDetection]
}

nonisolated struct SelfTestReport: Encodable {
    let model: String
    let computeUnits: String
    let threshold: Float
    let images: [SelfTestImage]
}
