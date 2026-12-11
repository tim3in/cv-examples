import SwiftUI

/// Maps frame pixels to view points for a frame drawn with aspect fit, so the whole board stays visible.
nonisolated struct FitLayout {
    let scale: CGFloat
    let offset: CGPoint
    let drawnSize: CGSize

    init(imageSize: CGSize, viewSize: CGSize) {
        scale = min(viewSize.width / max(imageSize.width, 1), viewSize.height / max(imageSize.height, 1))
        drawnSize = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        offset = CGPoint(x: (viewSize.width - drawnSize.width) / 2, y: (viewSize.height - drawnSize.height) / 2)
    }

    func convert(_ rect: CGRect) -> CGRect {
        CGRect(
            x: rect.minX * scale + offset.x,
            y: rect.minY * scale + offset.y,
            width: rect.width * scale,
            height: rect.height * scale)
    }
}

/// Colors for the defect classes and the verdicts.
nonisolated enum Style {
    /// The class colors of the PCB Defect Detection project on Roboflow.
    static let classColors: [String: Color] = [
        "missing_hole": Color(red: 0.78, green: 0.99, blue: 0.00),
        "mouse_bite": Color(red: 0.53, green: 0.13, blue: 1.00),
        "open_circuit": Color(red: 1.00, green: 0.00, blue: 0.34),
    ]

    static let fallbackColors: [Color] = [
        Color(red: 0.00, green: 0.72, blue: 0.92),
        Color(red: 1.00, green: 0.50, blue: 0.00),
        Color(red: 0.00, green: 0.85, blue: 0.64),
    ]

    static func color(for label: String, classId: Int) -> Color {
        classColors[label] ?? fallbackColors[classId % fallbackColors.count]
    }

    /// Light label text on the purple class, dark text on the bright ones.
    static func textColor(for label: String) -> Color {
        label == "mouse_bite" ? .white : .black
    }

    static func color(for verdict: Verdict) -> Color {
        switch verdict {
        case .pass: return Color(red: 0.13, green: 0.70, blue: 0.33)
        case .review: return Color(red: 0.98, green: 0.65, blue: 0.05)
        case .fail: return Color(red: 0.90, green: 0.12, blue: 0.20)
        }
    }

    /// "missing_hole" becomes "missing hole".
    static func displayName(_ label: String) -> String {
        label.replacingOccurrences(of: "_", with: " ")
    }
}

/// Draws the inspection area and a box with a "label score%" tag for every defect.
struct DetectionOverlay: View {
    let detections: [Detection]
    let region: CGRect?
    let layout: FitLayout
    var lineWidth: CGFloat = 2.5
    var fontSize: CGFloat = 11

    var body: some View {
        Canvas { context, size in
            if let region {
                let area = layout.convert(region)
                context.stroke(
                    Path(area),
                    with: .color(.white.opacity(0.85)),
                    style: StrokeStyle(lineWidth: 1.5, dash: [8, 6]))
            }
            for detection in detections {
                let box = layout.convert(detection.rect)
                let color = Style.color(for: detection.label, classId: detection.classId)
                context.stroke(Path(roundedRect: box, cornerRadius: 2), with: .color(color), lineWidth: lineWidth)

                let tagText = context.resolve(
                    Text("\(Style.displayName(detection.label)) \(Int((detection.score * 100).rounded()))%")
                        .font(.system(size: fontSize, weight: .semibold))
                        .foregroundStyle(Style.textColor(for: detection.label)))
                let textSize = tagText.measure(in: CGSize(width: 400, height: 60))
                let tagWidth = textSize.width + 10, tagHeight = textSize.height + 4
                // The tag sits above the box and never leaves the view.
                let tag = CGRect(
                    x: min(max(box.minX - lineWidth / 2, 0), size.width - tagWidth),
                    y: min(max(box.minY - tagHeight, 0), size.height - tagHeight),
                    width: tagWidth,
                    height: tagHeight)
                context.fill(Path(roundedRect: tag, cornerRadius: 3), with: .color(color))
                context.draw(tagText, at: CGPoint(x: tag.midX, y: tag.midY))
            }
        }
        .allowsHitTesting(false)
    }
}

/// A board image with its defects drawn on top, at the image's own pixel size.
/// Rendered with ImageRenderer to save evidence images for boards that do not pass.
struct EvidenceView: View {
    let image: CGImage
    let detections: [Detection]
    let region: CGRect?
    let verdict: Verdict
    let title: String

    var body: some View {
        let size = CGSize(width: image.width, height: image.height)
        let layout = FitLayout(imageSize: size, viewSize: size)
        let scale = max(size.width, size.height) / 640
        ZStack(alignment: .topLeading) {
            Image(decorative: image, scale: 1)
                .resizable()
                .frame(width: size.width, height: size.height)
            DetectionOverlay(
                detections: detections, region: region, layout: layout,
                lineWidth: 2.5 * scale, fontSize: 11 * scale)
            Text("\(verdict.rawValue)  \(title)")
                .font(.system(size: 13 * scale, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8 * scale)
                .padding(.vertical, 4 * scale)
                .background(Style.color(for: verdict), in: RoundedRectangle(cornerRadius: 4 * scale))
                .padding(8 * scale)
        }
        .frame(width: size.width, height: size.height)
    }
}
