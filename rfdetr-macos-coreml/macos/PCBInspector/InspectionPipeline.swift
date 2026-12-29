import CoreML
import CoreVideo
import Foundation
import QuartzCore
import VideoToolbox

/// Everything the window needs for one analyzed frame. CGImage is immutable, so sharing it is safe.
nonisolated struct FrameResult: @unchecked Sendable {
    nonisolated enum Origin: Sendable {
        /// A camera or video frame, analyzed in the inspection area and logged with Inspect Board.
        case stream
        /// An image file, analyzed whole and logged right away.
        case file
    }

    let image: CGImage
    let name: String
    let origin: Origin
    /// The source the frame came from. The window drops a result whose source it has already closed.
    let generation: Int
    /// Every defect above the detection floor. The window shows the ones above the review threshold.
    let detections: [Detection]
    /// The part of the frame the model analyzed, in frame pixels.
    let region: CGRect
    let preprocessMs: Double
    let inferenceMs: Double
    let postprocessMs: Double
    /// When the frame finished processing, used for the frame rate readout.
    let processedAt: CFTimeInterval
}

/// Facts about the loaded model, shown in the window.
nonisolated struct ModelInfo: Sendable {
    let variant: String
    let precision: String
    let inputWidth: Int
    let inputHeight: Int
    let classNames: [Int: String]
    let modelURL: URL
    let loadMs: Double
}

/// Loads RF-DETR and runs it on camera frames, video frames and image files, off the main thread.
/// Every call into the detector happens on `queue`. Results and messages are delivered on the main queue.
nonisolated final class InspectionPipeline: @unchecked Sendable {
    var onResult: (@MainActor (FrameResult) -> Void)?
    var onStatus: (@MainActor (String) -> Void)?

    let queue = DispatchQueue(label: "pcb.pipeline", qos: .userInitiated)
    private(set) var detector: RFDETRDetector?

    /// The lowest score the decoder keeps, the lowest value of the review threshold slider.
    /// The window filters these defects with the current review threshold, so a slider change
    /// applies to the board on the screen without running the model again.
    static let detectionFloor: Float = 0.1

    private let lock = NSLock()
    private var currentSquareRegion = true
    private var frameCount = 0
    private var lastLogTime = CACurrentMediaTime()

    /// Camera and video frames are analyzed in the centered square of the frame when this is on.
    var useSquareRegion: Bool {
        get { lock.withLock { currentSquareRegion } }
        set { lock.withLock { currentSquareRegion = newValue } }
    }

    /// Loads the model with the chosen compute units and runs one warm-up prediction.
    func load(_ choice: ComputeChoice, completion: @escaping @MainActor (Result<ModelInfo, Error>) -> Void) {
        queue.async {
            let result: Result<ModelInfo, Error>
            do {
                self.detector = nil
                let started = CACurrentMediaTime()
                let detector = try RFDETRDetector(computeUnits: choice.computeUnits)
                try detector.warmUp()
                let loadMs = (CACurrentMediaTime() - started) * 1000
                self.detector = detector
                self.log(String(format: "RF-DETR loaded with %@ in %.0f ms", choice.rawValue, loadMs))
                result = .success(ModelInfo(
                    variant: detector.variant,
                    precision: detector.precision,
                    inputWidth: detector.inputWidth,
                    inputHeight: detector.inputHeight,
                    classNames: detector.classNames,
                    modelURL: detector.modelURL,
                    loadMs: loadMs))
            } catch {
                self.log("RF-DETR failed to load: \(error.localizedDescription)")
                result = .failure(error)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { completion(result) }
            }
        }
    }

    /// Camera and video frames arrive on their source's own queue. This blocks that queue while the frame
    /// is analyzed, so the source drops the frames that arrive in the meantime.
    func processStreamFrame(_ pixelBuffer: CVPixelBuffer, name: String, generation: Int) {
        queue.sync {
            let width = CVPixelBufferGetWidth(pixelBuffer), height = CVPixelBufferGetHeight(pixelBuffer)
            let region = useSquareRegion
                ? Self.squareRegion(width: width, height: height)
                : CGRect(x: 0, y: 0, width: width, height: height)
            var image: CGImage?
            VTCreateCGImageFromCVPixelBuffer(pixelBuffer, options: nil, imageOut: &image)
            guard let image else { return }
            analyze(pixelBuffer, image: image, name: name, origin: .stream, region: region, generation: generation)
        }
    }

    /// Decodes and analyzes one image file. The whole image is analyzed.
    func processImage(at url: URL, generation: Int) {
        queue.async {
            guard let image = ImageFiles.loadImage(at: url),
                  let pixelBuffer = ImageFiles.makePixelBuffer(from: image) else {
                self.post(status: "Could not read \(url.lastPathComponent)")
                return
            }
            let region = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            self.analyze(
                pixelBuffer, image: image, name: url.lastPathComponent, origin: .file, region: region,
                generation: generation)
        }
    }

    /// The centered square of a frame, the inspection area for camera and video frames.
    static func squareRegion(width: Int, height: Int) -> CGRect {
        let side = min(width, height)
        return CGRect(x: (width - side) / 2, y: (height - side) / 2, width: side, height: side)
    }

    /// Runs on `queue`, one frame at a time.
    private func analyze(
        _ pixelBuffer: CVPixelBuffer, image: CGImage, name: String, origin: FrameResult.Origin, region: CGRect,
        generation: Int
    ) {
        guard let detector else { return }
        let output: RFDETRDetector.Output
        do {
            output = try detector.detect(pixelBuffer, region: region, threshold: Self.detectionFloor)
        } catch {
            log("prediction failed: \(error.localizedDescription)")
            post(status: "Prediction failed. \(error.localizedDescription)")
            return
        }

        frameCount += 1
        if origin == .file || frameCount % 30 == 0 {
            let now = CACurrentMediaTime()
            log(String(
                format: "%@: preprocess %.1f ms, model %.1f ms, decode %.1f ms, defects %d",
                name, output.preprocessMs, output.inferenceMs, output.postprocessMs, output.detections.count))
            lastLogTime = now
        }
        deliver(FrameResult(
            image: image, name: name, origin: origin, generation: generation, detections: output.detections,
            region: region,
            preprocessMs: output.preprocessMs, inferenceMs: output.inferenceMs, postprocessMs: output.postprocessMs,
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
        FileHandle.standardOutput.write(Data("[PCBInspector] \(message)\n".utf8))
    }
}
