import CoreGraphics
import Foundation

/// One object found by RF-DETR. `rect` is in pixels of the analyzed frame.
nonisolated struct Detection: Identifiable {
    let id = UUID()
    let classId: Int
    let label: String
    let score: Float
    let rect: CGRect
}
