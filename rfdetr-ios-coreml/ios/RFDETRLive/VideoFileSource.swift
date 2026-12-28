import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import QuartzCore

/// Holds the track that the AVFoundation completion handler hands back.
nonisolated private final class TrackBox: @unchecked Sendable {
    var track: AVAssetTrack?
}

/// Plays a bundled video in a loop and hands every frame to `onFrame`. It stands in for the camera
/// in the iOS Simulator. Playback follows the video's own frame rate, and when the detector is slower
/// than the video, playback slows down instead of skipping frames, so every frame is analyzed.
nonisolated final class VideoFileSource: FrameSource, @unchecked Sendable {
    private let url: URL
    private let queue = DispatchQueue(label: "video.frames")
    private let lock = NSLock()
    private var running = false

    private var isRunning: Bool {
        lock.withLock { running }
    }

    init(url: URL) {
        self.url = url
    }

    override func start() {
        lock.withLock { running = true }
        queue.async { [weak self] in
            self?.playLoop()
        }
    }

    override func stop() {
        lock.withLock { running = false }
    }

    private func playLoop() {
        let asset = AVURLAsset(url: url)
        guard let track = Self.firstVideoTrack(of: asset) else {
            onError?("The sample video could not be read.")
            return
        }
        let settings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]

        while isRunning {
            guard let reader = try? AVAssetReader(asset: asset) else { return }
            let trackOutput = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
            trackOutput.alwaysCopiesSampleData = false
            reader.add(trackOutput)
            reader.startReading()

            var clockStart = CACurrentMediaTime()
            var firstTimestamp: Double?
            while isRunning, let sample = trackOutput.copyNextSampleBuffer() {
                let timestamp = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                let videoTime = timestamp - (firstTimestamp ?? timestamp)
                if firstTimestamp == nil { firstTimestamp = timestamp }

                let delay = clockStart + videoTime - CACurrentMediaTime()
                if delay > 0 {
                    Thread.sleep(forTimeInterval: delay)
                } else {
                    clockStart -= delay  // Running behind, so shift the clock instead of skipping.
                }

                if let pixelBuffer = CMSampleBufferGetImageBuffer(sample) {
                    onFrame?(pixelBuffer)
                }
            }
            reader.cancelReading()
        }
    }

    /// Loads the video track with the async AVFoundation API and waits for it on this background queue.
    private static func firstVideoTrack(of asset: AVURLAsset) -> AVAssetTrack? {
        let box = TrackBox()
        let done = DispatchSemaphore(value: 0)
        asset.loadTracks(withMediaType: .video) { tracks, _ in
            box.track = tracks?.first
            done.signal()
        }
        done.wait()
        return box.track
    }
}
