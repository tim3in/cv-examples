import CoreML
import CoreVideo
import Foundation
import QuartzCore

/// Runs the RF-DETR Core ML package on BGRA frames.
///
/// The steps match RF-DETR's own Python pipeline:
/// 1. Bilinear resize with half-pixel centers and no antialiasing, then ImageNet normalization.
/// 2. One Core ML prediction that returns `dets` (cx, cy, w, h per query) and `labels` (class logits per query).
/// 3. A sigmoid per class, the top `num_select` query and class pairs, a confidence threshold,
///    and boxes scaled back to frame pixels.
///
/// The detector can work on a region of the frame, such as the square inspection area of a camera frame.
/// The class is not thread-safe. Call it from one queue at a time.
nonisolated final class RFDETRDetector {
    nonisolated struct Output {
        let detections: [Detection]
        let preprocessMs: Double
        let inferenceMs: Double
        let postprocessMs: Double
    }

    nonisolated enum DetectorError: LocalizedError {
        case modelNotFound(String)
        case unexpectedModel(String)

        var errorDescription: String? {
            switch self {
            case .modelNotFound(let name): return "\(name).mlmodelc is not in the app bundle"
            case .unexpectedModel(let detail): return detail
            }
        }
    }

    let inputWidth: Int
    let inputHeight: Int
    let classNames: [Int: String]
    let variant: String
    let precision: String
    /// The compiled model in the app bundle, also used to read the compute plan.
    let modelURL: URL
    let computeUnits: MLComputeUnits

    private let model: MLModel
    private let numSelect: Int
    private let mean: [Float]
    private let std: [Float]
    private let input: MLMultiArray

    init(modelName: String = "PCBDefectDetector", computeUnits: MLComputeUnits = .cpuAndGPU) throws {
        // Xcode compiles PCBDefectDetector.mlpackage into PCBDefectDetector.mlmodelc inside the app bundle.
        guard let url = Bundle.main.url(forResource: modelName, withExtension: "mlmodelc") else {
            throw DetectorError.modelNotFound(modelName)
        }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = computeUnits
        model = try MLModel(contentsOf: url, configuration: configuration)
        modelURL = url
        self.computeUnits = computeUnits

        guard let shape = model.modelDescription.inputDescriptionsByName["input"]?.multiArrayConstraint?.shape,
              shape.count == 4 else {
            throw DetectorError.unexpectedModel("The model needs a 1 x 3 x H x W input named \"input\"")
        }
        inputHeight = shape[2].intValue
        inputWidth = shape[3].intValue

        // Written into the package by prepare_for_xcode.py from the exporter's .rfdetr.json file.
        let metadata = model.modelDescription.metadata[.creatorDefinedKey] as? [String: String] ?? [:]
        classNames = Self.decodeClassNames(metadata["rfdetr.class_id_to_name"])
        mean = Self.decodeFloats(metadata["rfdetr.means"]) ?? [0.485, 0.456, 0.406]
        std = Self.decodeFloats(metadata["rfdetr.stds"]) ?? [0.229, 0.224, 0.225]
        numSelect = Int(metadata["rfdetr.num_select"] ?? "") ?? 300
        variant = metadata["rfdetr.variant"] ?? "rfdetr"
        precision = metadata["rfdetr.precision"] ?? ""

        input = try MLMultiArray(
            shape: [1, 3, NSNumber(value: inputHeight), NSNumber(value: inputWidth)],
            dataType: .float32)
    }

    /// One prediction on a blank input, so Core ML finishes loading before the first real frame.
    func warmUp() throws {
        input.withUnsafeMutableBufferPointer(ofType: Float.self) { tensor, _ in
            tensor.update(repeating: 0)
        }
        let features = try MLDictionaryFeatureProvider(dictionary: ["input": MLFeatureValue(multiArray: input)])
        _ = try model.prediction(from: features)
    }

    /// Detects defects in `region` of a BGRA frame. Boxes come back in the frame's own pixel coordinates.
    func detect(_ pixelBuffer: CVPixelBuffer, region: CGRect, threshold: Float) throws -> Output {
        let start = CACurrentMediaTime()
        let area = Self.pixelRegion(region, in: pixelBuffer)
        preprocess(pixelBuffer, region: area)
        let preprocessed = CACurrentMediaTime()

        let features = try MLDictionaryFeatureProvider(dictionary: ["input": MLFeatureValue(multiArray: input)])
        let prediction = try model.prediction(from: features)
        let predicted = CACurrentMediaTime()

        guard let boxes = prediction.featureValue(for: "dets")?.multiArrayValue,
              let logits = prediction.featureValue(for: "labels")?.multiArrayValue,
              boxes.dataType == .float32, logits.dataType == .float32 else {
            throw DetectorError.unexpectedModel("The model needs float32 outputs named \"dets\" and \"labels\"")
        }
        let detections = decode(boxes: boxes, logits: logits, region: area, threshold: threshold)
        let decoded = CACurrentMediaTime()

        return Output(
            detections: detections,
            preprocessMs: (preprocessed - start) * 1000,
            inferenceMs: (predicted - preprocessed) * 1000,
            postprocessMs: (decoded - predicted) * 1000)
    }

    /// The model input built for a frame, as a flat 1 x 3 x H x W array. Used by the CI self-test.
    func inputTensor(for pixelBuffer: CVPixelBuffer, region: CGRect) -> [Float] {
        preprocess(pixelBuffer, region: Self.pixelRegion(region, in: pixelBuffer))
        return input.withUnsafeBufferPointer(ofType: Float.self) { tensor in
            Array(tensor.prefix(3 * inputWidth * inputHeight))
        }
    }

    // MARK: - Preprocessing

    nonisolated struct PixelRegion {
        let x: Int
        let y: Int
        let width: Int
        let height: Int
    }

    private typealias Sample = (low: Int, high: Int, weight: Float)

    /// Whole pixels inside the frame.
    private static func pixelRegion(_ region: CGRect, in pixelBuffer: CVPixelBuffer) -> PixelRegion {
        let frameWidth = CVPixelBufferGetWidth(pixelBuffer), frameHeight = CVPixelBufferGetHeight(pixelBuffer)
        let x = min(max(Int(region.minX.rounded()), 0), frameWidth - 1)
        let y = min(max(Int(region.minY.rounded()), 0), frameHeight - 1)
        let width = min(max(Int(region.width.rounded()), 1), frameWidth - x)
        let height = min(max(Int(region.height.rounded()), 1), frameHeight - y)
        return PixelRegion(x: x, y: y, width: width, height: height)
    }

    /// Source pixels and blend weight for each output pixel, offset into the region.
    /// Same rule as PyTorch bilinear interpolation with `align_corners=False`.
    private static func samples(output: Int, input: Int, offset: Int) -> [Sample] {
        let scale = Float(input) / Float(output)
        return (0..<output).map { index in
            let position = max((Float(index) + 0.5) * scale - 0.5, 0)
            let low = min(Int(position), input - 1)
            let high = min(low + 1, input - 1)
            return (offset + low, offset + high, position - Float(low))
        }
    }

    /// Writes the region into `input` as a 1 x 3 x H x W float tensor.
    private func preprocess(_ pixelBuffer: CVPixelBuffer, region: PixelRegion) {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }

        let pixels = baseAddress.assumingMemoryBound(to: UInt8.self)
        let rowBytes = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let xs = Self.samples(output: inputWidth, input: region.width, offset: region.x)
        let ys = Self.samples(output: inputHeight, input: region.height, offset: region.y)

        // (value / 255 - mean) / std, folded into one multiply and one add per channel.
        let scaleR = 1 / (255 * std[0]), offsetR = -mean[0] / std[0]
        let scaleG = 1 / (255 * std[1]), offsetG = -mean[1] / std[1]
        let scaleB = 1 / (255 * std[2]), offsetB = -mean[2] / std[2]
        let width = inputWidth, height = inputHeight

        input.withUnsafeMutableBufferPointer(ofType: Float.self) { tensor, strides in
            let channelStride = strides[1], rowStride = strides[2]
            for y in 0..<height {
                let (y0, y1, wy) = ys[y]
                let top = pixels + y0 * rowBytes
                let bottom = pixels + y1 * rowBytes
                for x in 0..<width {
                    let (x0, x1, wx) = xs[x]
                    let a = top + 4 * x0, b = top + 4 * x1
                    let c = bottom + 4 * x0, d = bottom + 4 * x1

                    // BGRA byte order in memory: 0 blue, 1 green, 2 red.
                    func blend(_ channel: Int) -> Float {
                        let upper = (1 - wx) * Float(a[channel]) + wx * Float(b[channel])
                        let lower = (1 - wx) * Float(c[channel]) + wx * Float(d[channel])
                        return (1 - wy) * upper + wy * lower
                    }

                    let index = y * rowStride + x
                    tensor[index] = blend(2) * scaleR + offsetR
                    tensor[channelStride + index] = blend(1) * scaleG + offsetG
                    tensor[2 * channelStride + index] = blend(0) * scaleB + offsetB
                }
            }
        }
    }

    // MARK: - Decoding

    private func decode(boxes: MLMultiArray, logits: MLMultiArray, region: PixelRegion, threshold: Float) -> [Detection] {
        let queries = logits.shape[1].intValue
        let classes = logits.shape[2].intValue
        let logitQueryStride = logits.strides[1].intValue, logitClassStride = logits.strides[2].intValue
        let boxQueryStride = boxes.strides[1].intValue, boxValueStride = boxes.strides[2].intValue

        // 1. A sigmoid score for every query and class pair. Pairs above the threshold are kept.
        var pairs: [(score: Float, flatIndex: Int)] = []
        logits.withUnsafeBufferPointer(ofType: Float.self) { values in
            for query in 0..<queries {
                for classId in 0..<classes {
                    let logit = values[query * logitQueryStride + classId * logitClassStride]
                    let score = 1 / (1 + expf(-logit))
                    if score > threshold {
                        pairs.append((score, query * classes + classId))
                    }
                }
            }
        }

        // 2. Highest scores first and at most num_select pairs, the same ranking RF-DETR uses.
        pairs.sort { $0.score != $1.score ? $0.score > $1.score : $0.flatIndex < $1.flatIndex }
        if pairs.count > numSelect {
            pairs.removeSubrange(numSelect...)
        }

        // 3. Normalized (cx, cy, w, h) inside the region to corner coordinates in frame pixels.
        let width = Float(region.width), height = Float(region.height)
        let originX = CGFloat(region.x), originY = CGFloat(region.y)
        return boxes.withUnsafeBufferPointer(ofType: Float.self) { values in
            pairs.compactMap { pair -> Detection? in
                let query = pair.flatIndex / classes
                let classId = pair.flatIndex % classes
                // Class slots without a name (the dataset group name, the no-object slot) are dropped.
                let label = classNames.isEmpty ? "class \(classId)" : classNames[classId]
                guard let label else { return nil }

                let row = query * boxQueryStride
                let cx = values[row], cy = values[row + boxValueStride]
                let w = values[row + 2 * boxValueStride], h = values[row + 3 * boxValueStride]
                let x1 = min(max((cx - w / 2) * width, 0), width)
                let y1 = min(max((cy - h / 2) * height, 0), height)
                let x2 = min(max((cx + w / 2) * width, 0), width)
                let y2 = min(max((cy + h / 2) * height, 0), height)
                return Detection(
                    classId: classId,
                    label: label,
                    score: pair.score,
                    rect: CGRect(
                        x: originX + CGFloat(x1), y: originY + CGFloat(y1),
                        width: CGFloat(x2 - x1), height: CGFloat(y2 - y1)))
            }
        }
    }

    // MARK: - Metadata

    private static func decodeClassNames(_ json: String?) -> [Int: String] {
        guard let data = json?.data(using: .utf8),
              let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: String] else { return [:] }
        return Dictionary(uniqueKeysWithValues: raw.compactMap { key, name in Int(key).map { ($0, name) } })
    }

    private static func decodeFloats(_ json: String?) -> [Float]? {
        guard let data = json?.data(using: .utf8),
              let values = (try? JSONSerialization.jsonObject(with: data)) as? [Double],
              values.count == 3 else { return nil }
        return values.map { Float($0) }
    }
}
