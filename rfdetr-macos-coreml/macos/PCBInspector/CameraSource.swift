import AVFoundation

/// A camera the Mac can see: the built-in camera or a USB (UVC) camera.
nonisolated struct CameraInfo: Identifiable, Hashable, Sendable {
    let id: String
    let name: String

    static func available() -> [CameraInfo] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external],
            mediaType: .video,
            position: .unspecified
        ).devices.map { CameraInfo(id: $0.uniqueID, name: $0.localizedName) }
    }
}

/// Reads BGRA frames from one camera with AVCaptureSession.
///
/// Frames arrive on a private serial queue through `onFrame`. The handler blocks that queue while a frame
/// is analyzed, and `alwaysDiscardsLateVideoFrames` drops the frames that arrive in the meantime.
nonisolated final class CameraSource: NSObject, @unchecked Sendable, AVCaptureVideoDataOutputSampleBufferDelegate {
    var onFrame: (@Sendable (CVPixelBuffer) -> Void)?
    var onError: (@Sendable (String) -> Void)?

    private let deviceID: String
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "camera.session")
    private let frameQueue = DispatchQueue(label: "camera.frames", qos: .userInitiated)
    private var isConfigured = false

    init(deviceID: String) {
        self.deviceID = deviceID
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                if granted {
                    self?.startSession()
                } else {
                    self?.onError?("Camera access was not allowed. Turn it on in System Settings, Privacy and Security, Camera.")
                }
            }
        default:
            onError?("Camera access is off. Turn it on in System Settings, Privacy and Security, Camera.")
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            self?.session.stopRunning()
        }
    }

    private func startSession() {
        sessionQueue.async {
            if !self.isConfigured { self.configure() }
            if self.isConfigured { self.session.startRunning() }
        }
    }

    private func configure() {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
        }

        guard let camera = AVCaptureDevice(uniqueID: deviceID),
              let cameraInput = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(cameraInput) else {
            onError?("The camera could not be opened.")
            return
        }
        session.addInput(cameraInput)

        let videoOutput = AVCaptureVideoDataOutput()
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        // Drop frames that arrive while the previous one is still being analyzed.
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: frameQueue)
        guard session.canAddOutput(videoOutput) else {
            onError?("The camera output could not be added.")
            return
        }
        session.addOutput(videoOutput)
        isConfigured = true
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        deliver(sampleBuffer)
    }

    /// Hands the frame in a sample buffer to `onFrame`. CI mode calls this with simulated frames,
    /// because the test Mac has no camera.
    func deliver(_ sampleBuffer: CMSampleBuffer) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        onFrame?(pixelBuffer)
    }
}
