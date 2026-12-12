import SwiftUI

/// The sidebar: result, source, rules, model and inspection log.
struct InspectorPanel: View {
    @ObservedObject var model: InspectionViewModel

    var body: some View {
        ScrollViewReader { proxy in
            form
                .onChange(of: model.sidebarTarget) { _, target in
                    guard let target else { return }
                    proxy.scrollTo(target, anchor: UnitPoint(x: 0.5, y: 0.1))
                }
        }
    }

    private var form: some View {
        Form {
            Section("Result") {
                HStack {
                    Text(model.verdict?.rawValue ?? "Waiting")
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .foregroundStyle(model.verdict.map { Style.color(for: $0) } ?? Color.secondary)
                    Spacer()
                    if !model.boardName.isEmpty {
                        Text(model.boardName).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                ForEach(model.classCounts) { item in
                    HStack {
                        Circle()
                            .fill(Style.color(for: item.label, classId: item.classId))
                            .frame(width: 10, height: 10)
                        Text(Style.displayName(item.label))
                        Spacer()
                        Text("\(item.count)").monospacedDigit()
                            .foregroundStyle(item.count > 0 ? Color.primary : Color.secondary)
                    }
                }
                if let highest = model.detections.map(\.score).max() {
                    LabeledContent("Highest score", value: String(format: "%.2f", highest))
                }
            }

            Section("Source") {
                LabeledContent("Input", value: model.sourceTitle)
                if model.isStream {
                    Toggle("Square inspection area", isOn: $model.squareArea)
                }
                if model.isVideo {
                    LabeledContent("Video", value: model.videoState.rawValue)
                }
                if model.isImageList {
                    LabeledContent("Board", value: "\(model.imageIndex + 1) of \(model.imageList.count)")
                    Toggle("Advance automatically", isOn: $model.autoAdvance)
                }
            }

            Section {
                Slider(value: $model.failThreshold, in: 0.2...0.95, step: 0.05) {
                    Text("Fail at \(model.failThreshold, specifier: "%.2f")").monospacedDigit()
                }
                Slider(value: $model.reviewThreshold, in: 0.1...0.9, step: 0.05) {
                    Text("Review at \(model.reviewThreshold, specifier: "%.2f")").monospacedDigit()
                }
            } header: {
                Text("Rules")
            } footer: {
                Text("A board fails when a defect scores at or above the fail threshold. "
                     + "A defect between the two thresholds sends the board to review.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Model") {
                if let info = model.modelInfo {
                    LabeledContent("Model", value: "\(variantTitle(info.variant)), \(info.precision)")
                        .id("model")
                    LabeledContent("Input size", value: "\(info.inputWidth) x \(info.inputHeight)")
                }
                Picker("Compute units", selection: $model.computeChoice) {
                    ForEach(ComputeChoice.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                if let plan = model.computePlan {
                    LabeledContent("Compute plan", value: plan.text)
                }
                if model.modelMs > 0 {
                    LabeledContent("Model time", value: String(format: "%.1f ms", model.modelMs))
                }
            }

            Section("Inspection log") {
                LabeledContent("Boards inspected", value: "\(model.inspected)")
                LabeledContent("Pass, review, fail", value: "\(model.passed), \(model.reviewed), \(model.failed)")
                if let yield = model.firstPassYield {
                    LabeledContent("First-pass yield", value: String(format: "%.0f%%", yield * 100))
                }
                ForEach(model.recent) { record in
                    HStack(spacing: 8) {
                        Text(record.verdict.rawValue)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Style.color(for: record.verdict), in: Capsule())
                        Text(record.boardID).lineLimit(1)
                        Spacer()
                        Text(record.defects == 1 ? "1 defect" : "\(record.defects) defects")
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Button("Export CSV…") { model.exportLog() }
                    Button("Show in Finder") { model.revealLog() }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func variantTitle(_ variant: String) -> String {
        // "rfdetr-small" becomes "RF-DETR Small".
        let size = variant.replacingOccurrences(of: "rfdetr-", with: "")
        return "RF-DETR " + size.prefix(1).uppercased() + size.dropFirst()
    }
}
