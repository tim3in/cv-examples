import CoreGraphics
import CoreVideo
import Foundation
import QuartzCore
import VideoToolbox

/// Everything the screen needs for one analyzed frame. CGImage is immutable, so sharing it is safe.
nonisolated struct FrameResult: @unchecked Sendable {
    let image: CGImage
    let detections: [Detection]
    let inferenceMs: Double
    /// When the frame finished processing, used for the FPS readout.
    let processedAt: CFTimeInterval
}

/// Loads RF-DETR and runs it on frames from a `FrameSource`, off the main thread.
/// Results and status messages are delivered on the main queue.
nonisolated final class DetectionPipeline: @unchecked Sendable {
    var onResult: (@MainActor (FrameResult) -> Void)?
    var onStatus: (@MainActor (String) -> Void)?

    let queue = DispatchQueue(label: "rfdetr.pipeline", qos: .userInitiated)
    var detector: RFDETRDetector?

    private let lock = NSLock()
    private var currentThreshold: Float = 0.5
    private var frameCount = 0
    private var lastLogTime = CACurrentMediaTime()

    /// Confidence threshold, read on the frame queue and written from the UI.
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
            source.onError = { [weak self] message in
                self?.post(status: message)
            }
            source.start()
        }
    }

    func loadDetector() -> Bool {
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
        guard let detector else { return }
        let output: RFDETRDetector.Output
        do {
            output = try detector.detect(pixelBuffer, threshold: threshold)
        } catch {
            post(status: "RF-DETR could not analyze the frame. \(error.localizedDescription)")
            return
        }

        // The screen shows the exact frame the boxes belong to.
        var image: CGImage?
        VTCreateCGImageFromCVPixelBuffer(pixelBuffer, options: nil, imageOut: &image)
        guard let image else { return }

        frameCount += 1
        if frameCount % 30 == 0 {
            let now = CACurrentMediaTime()
            log(String(
                format: "frame %d: %.1f frames/s, preprocess %.1f ms, model %.1f ms, decode %.1f ms, detections %d",
                frameCount, 30 / (now - lastLogTime), output.preprocessMs, output.inferenceMs,
                output.postprocessMs, output.detections.count))
            lastLogTime = now
        }
        deliver(FrameResult(
            image: image, detections: output.detections, inferenceMs: output.inferenceMs,
            processedAt: CACurrentMediaTime()))
    }

    /// Hands a result to the main actor, where the view model lives.
    func deliver(_ result: FrameResult) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.onResult?(result)
            }
        }
    }

    func post(status: String) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.onStatus?(status)
            }
        }
    }

    func log(_ message: String) {
        FileHandle.standardOutput.write(Data("[RFDETRLive] \(message)\n".utf8))
    }
}
