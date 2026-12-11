import CoreGraphics
import Foundation

/// One defect found by RF-DETR. `rect` is in pixels of the analyzed frame, origin at the top left.
nonisolated struct Detection: Identifiable, Sendable {
    let id = UUID()
    let classId: Int
    let label: String
    let score: Float
    let rect: CGRect
}

/// The result of one inspection.
nonisolated enum Verdict: String, Codable, Sendable {
    case pass = "PASS"
    case review = "REVIEW"
    case fail = "FAIL"
}

/// Turns detections into a verdict with two thresholds.
///
/// The detector keeps every defect that scores above the review threshold.
/// A board fails when any defect scores at or above the fail threshold.
/// A board goes to review when its highest score sits between the two thresholds.
nonisolated struct InspectionRules: Sendable {
    var failThreshold: Float = 0.5
    var reviewThreshold: Float = 0.3

    func verdict(for detections: [Detection]) -> Verdict {
        let highest = detections.map(\.score).max() ?? 0
        if highest >= failThreshold { return .fail }
        if highest > reviewThreshold { return .review }
        return .pass
    }
}

/// Number of defects of one class on the current board.
nonisolated struct ClassCount: Identifiable, Sendable {
    let classId: Int
    let label: String
    let count: Int
    var id: Int { classId }
}
