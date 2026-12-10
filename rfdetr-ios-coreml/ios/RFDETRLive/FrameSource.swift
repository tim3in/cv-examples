import CoreVideo
import Foundation

/// Delivers BGRA frames on a background queue through `onFrame`.
///
/// On an iPhone the frames come from the camera (`CameraSource`). The iOS Simulator has no camera,
/// so there the frames come from a bundled video file (`VideoFileSource`).
/// Each subclass calls `onFrame` from one serial queue, so `@unchecked Sendable` is safe here.
nonisolated class FrameSource: NSObject, @unchecked Sendable {
    var onFrame: ((CVPixelBuffer) -> Void)?

    func start() {}
    func stop() {}
}
