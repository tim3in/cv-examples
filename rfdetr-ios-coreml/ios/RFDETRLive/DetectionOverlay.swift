import SwiftUI

/// Maps frame pixels to screen points for a frame drawn with aspect fill.
nonisolated struct FillLayout {
    let scale: CGFloat
    let offset: CGPoint
    let drawnSize: CGSize

    init(imageSize: CGSize, viewSize: CGSize) {
        scale = max(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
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

/// One bright color per class.
nonisolated enum Palette {
    static let colors: [Color] = [
        Color(red: 1.00, green: 0.45, blue: 0.20),
        Color(red: 0.20, green: 0.80, blue: 1.00),
        Color(red: 1.00, green: 0.82, blue: 0.15),
        Color(red: 0.62, green: 0.45, blue: 1.00),
        Color(red: 0.25, green: 0.88, blue: 0.50),
        Color(red: 1.00, green: 0.35, blue: 0.62),
        Color(red: 0.30, green: 0.60, blue: 1.00),
        Color(red: 0.70, green: 0.95, blue: 0.30),
    ]

    static func color(for classId: Int) -> Color {
        colors[classId % colors.count]
    }
}

/// Draws a box and a "label score%" tag for every detection.
struct DetectionOverlay: View {
    let detections: [Detection]
    let layout: FillLayout

    var body: some View {
        Canvas { context, size in
            for detection in detections {
                let box = layout.convert(detection.rect)
                // Aspect fill crops the frame edges, so boxes there can be off screen.
                guard box.intersects(CGRect(origin: .zero, size: size)) else { continue }
                let color = Palette.color(for: detection.classId)
                context.stroke(Path(roundedRect: box, cornerRadius: 3), with: .color(color), lineWidth: 2.5)

                let tagText = context.resolve(
                    Text("\(detection.label) \(Int((detection.score * 100).rounded()))%")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black))
                let textSize = tagText.measure(in: CGSize(width: 240, height: 40))
                let tagWidth = textSize.width + 10, tagHeight = textSize.height + 4
                // The tag sits above the box and never leaves the screen.
                let tag = CGRect(
                    x: min(max(box.minX - 1.25, 0), size.width - tagWidth),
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
