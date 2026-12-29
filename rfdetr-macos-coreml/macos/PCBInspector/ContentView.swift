import SwiftUI

struct ContentView: View {
    @ObservedObject var model: InspectionViewModel

    var body: some View {
        HStack(spacing: 0) {
            BoardView(model: model)
            Divider()
            InspectorPanel(model: model)
                .frame(width: 330)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    ForEach(model.cameras) { camera in
                        Button(camera.name) { model.selectCamera(camera) }
                    }
                    if model.cameras.isEmpty {
                        Text("No camera found")
                    }
                    Divider()
                    Button("Open Image Files…") { model.chooseImageFiles() }
                    Button("Open Image Folder…") { model.chooseFolder() }
                    Button("Open Video…") { model.chooseVideo() }
                    Divider()
                    Button("Refresh Cameras") { model.refreshCameras() }
                } label: {
                    Label(model.sourceTitle, systemImage: model.sourceIcon)
                }
                if model.isVideo {
                    Button {
                        model.togglePause()
                    } label: {
                        Label(model.videoState == .paused ? "Play" : "Pause",
                              systemImage: model.videoState == .paused ? "play.fill" : "pause.fill")
                    }
                    .disabled(model.videoState == .ended)
                }
                Button {
                    model.nextImage()
                } label: {
                    Label("Next Board", systemImage: "forward.frame")
                }
                .disabled(!model.hasNextImage)
                Button {
                    model.inspectNow()
                } label: {
                    Label("Inspect Board", systemImage: "checkmark.seal")
                }
                .disabled(!model.isStream)
            }
        }
        .task { model.start() }
    }
}

/// The board image with its defects, the verdict banner and a status bar.
struct BoardView: View {
    @ObservedObject var model: InspectionViewModel

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                ZStack {
                    Color(white: 0.11)
                    if let frame = model.frame {
                        let layout = FitLayout(
                            imageSize: CGSize(width: frame.width, height: frame.height),
                            viewSize: geometry.size)
                        Image(decorative: frame, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: geometry.size.width, height: geometry.size.height)
                        DetectionOverlay(detections: model.detections, region: model.region, layout: layout)
                    } else {
                        VStack(spacing: 10) {
                            if model.status.hasPrefix("Loading") { ProgressView() }
                            Text(model.status.isEmpty ? "Waiting for the first frame" : model.status)
                                .foregroundStyle(.secondary)
                        }
                        .environment(\.colorScheme, .dark)  // light text on the dark image area
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let verdict = model.verdict, model.frame != nil {
                        VerdictBanner(verdict: verdict, defects: model.detections.count)
                            .padding(14)
                    }
                }
            }
            Divider()
            StatusBar(model: model)
        }
    }
}

struct VerdictBanner: View {
    let verdict: Verdict
    let defects: Int

    var body: some View {
        HStack(spacing: 10) {
            Text(verdict.rawValue)
                .font(.system(size: 22, weight: .heavy, design: .rounded))
            Text(defects == 1 ? "1 defect" : "\(defects) defects")
                .font(.system(size: 14, weight: .semibold))
                .opacity(0.9)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Style.color(for: verdict), in: RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
    }
}

struct StatusBar: View {
    @ObservedObject var model: InspectionViewModel

    var body: some View {
        HStack(spacing: 14) {
            Label(model.sourceTitle, systemImage: model.sourceIcon)
            if !model.boardName.isEmpty {
                Text(model.boardName).foregroundStyle(.secondary)
            }
            if model.isImageList, !model.imageList.isEmpty {
                Text("Board \(model.imageIndex + 1) of \(model.imageList.count)").foregroundStyle(.secondary)
            }
            Spacer()
            if !model.status.isEmpty, model.frame != nil {
                Text(model.status).foregroundStyle(.orange).lineLimit(1)
            }
            if model.modelMs > 0 {
                Text(String(format: "Model %.1f ms", model.modelMs)).monospacedDigit()
            }
            if model.isStream, model.fps > 0 {
                Text(String(format: "%.1f frames/s", model.fps)).monospacedDigit()
            }
            Text(model.computeChoice.title).foregroundStyle(.secondary)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.bar)
    }
}
