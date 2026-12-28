import Foundation
import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var model = DetectionViewModel()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // The analyzed frame fills the screen, and the boxes are drawn on top with the same mapping.
            GeometryReader { geometry in
                if let frame = model.frame {
                    let layout = FillLayout(
                        imageSize: CGSize(width: frame.width, height: frame.height),
                        viewSize: geometry.size)
                    // Overlays get the screen size and are centered on it, like aspect fill.
                    Color.clear
                        .overlay {
                            Image(decorative: frame, scale: 1)
                                .resizable()
                                .frame(width: layout.drawnSize.width, height: layout.drawnSize.height)
                        }
                        .overlay {
                            DetectionOverlay(detections: model.detections, layout: layout)
                        }
                        .clipped()
                }
            }
            .ignoresSafeArea()

            VStack(spacing: 12) {
                header
                Spacer()
                if model.frame != nil {
                    footer
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 6)

            if !model.status.isEmpty {
                VStack(spacing: 12) {
                    if model.isLoading {
                        ProgressView()
                            .tint(.white)
                    }
                    Text(model.status)
                        .font(.callout)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            // Keep the screen on while the camera is running.
            UIApplication.shared.isIdleTimerDisabled = true
            model.start()
        }
        .onDisappear { model.stop() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("RF-DETR Nano · Core ML")
                    .font(.headline)
                Text(model.sourceName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if model.showsSpeed {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(model.fps > 0 ? String(format: "%.0f FPS", model.fps) : "– FPS")
                        .font(.headline.monospacedDigit())
                    Text(model.inferenceMs > 0 ? String(format: "%.0f ms model", model.inferenceMs) : " ")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.detections.count == 1 ? "1 object" : "\(model.detections.count) objects")
                    .font(.headline)
                Spacer()
                Text("Confidence \(Int((model.threshold * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if !model.counts.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.counts.prefix(6)) { item in
                            Text("\(item.label) \(item.count)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Palette.color(for: item.classId), in: Capsule())
                        }
                    }
                }
            }
            Slider(value: $model.threshold, in: 0.2...0.9, step: 0.05)
                .tint(.white)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
