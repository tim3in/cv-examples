import AVFoundation
import QuartzCore

/// Plays a video file in real time and hands its BGRA frames to the pipeline, like a camera.
///
/// Frames arrive on a private serial queue through `onFrame`, with their time in the video in seconds.
/// The handler blocks that queue while a frame is analyzed, and the frames that are late by then are
/// skipped, so the video keeps its real speed.
nonisolated final class VideoSource: @unchecked Sendable {
    var onFrame: (@Sendable (CVPixelBuffer, Double) -> Void)?
    var onError: (@Sendable (String) -> Void)?
    var onEnd: (@Sendable () -> Void)?

    let url: URL
    private let frameQueue = DispatchQueue(label: "video.frames", qos: .userInitiated)
    private let lock = NSLock()
    private var stopped = false
    private var paused = false

    init(url: URL) {
        self.url = url
    }

    /// A paused video holds its current frame on the screen.
    var isPaused: Bool {
        get { lock.withLock { paused } }
        set { lock.withLock { paused = newValue } }
    }

    private var isStopped: Bool {
        lock.withLock { stopped }
    }

    func start() {
        Task {
            let asset = AVURLAsset(url: url)
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let reader = try? AVAssetReader(asset: asset) else {
                onError?("\(url.lastPathComponent) has no video track that macOS can read.")
                return
            }
            frameQueue.async { self.play(reader, track: track) }
        }
    }

    func stop() {
        lock.withLock { stopped = true }
    }

    private func play(_ reader: AVAssetReader, track: AVAssetTrack) {
        // Decoded BGRA frames, the same pixel format the camera delivers.
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        reader.startReading()

        // The clock time of video time 0. A pause moves it forward by the length of the pause.
        var start = CACurrentMediaTime()
        while !isStopped, let sample = output.copyNextSampleBuffer() {
            if isPaused {
                let pausedAt = CACurrentMediaTime()
                while isPaused, !isStopped { Thread.sleep(forTimeInterval: 0.05) }
                start += CACurrentMediaTime() - pausedAt
            }
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            let wait = start + time - CACurrentMediaTime()
            if wait > 0 { Thread.sleep(forTimeInterval: wait) }
            // A frame that is more than 0.1 s late is skipped, as a camera drops late frames.
            if wait < -0.1 { continue }
            if let pixelBuffer = CMSampleBufferGetImageBuffer(sample) {
                onFrame?(pixelBuffer, time)
            }
        }
        reader.cancelReading()
        if !isStopped { onEnd?() }
    }
}
