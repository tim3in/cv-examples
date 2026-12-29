import AppKit
import Foundation
import SwiftUI

/// One inspected board, as written to the CSV log.
nonisolated struct InspectionRecord: Identifiable, Sendable {
    let id = UUID()
    let time: Date
    let boardID: String
    let source: String
    let verdict: Verdict
    let counts: [Int: Int]
    let maxScore: Float
    let modelMs: Double
    let evidenceFile: String?

    var defects: Int { counts.values.reduce(0, +) }
}

/// Appends every logged board to a CSV file and saves an evidence image for each board that does not pass.
///
/// Files live in the app's Documents folder. With the App Sandbox on, that is
/// ~/Library/Containers/com.roboflow.examples.PCBInspector/Data/Documents/PCBInspector.
/// The self-test uses PCBInspector-selftest next to it.
@MainActor
final class InspectionLog {
    let folder: URL
    let csvURL: URL
    let evidenceFolder: URL

    private var classes: [(id: Int, name: String)] = []
    private let io = DispatchQueue(label: "pcb.log", qos: .utility)
    private let timestamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = .current
        return formatter
    }()

    init(folderName: String) {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        folder = documents.appendingPathComponent(folderName, isDirectory: true)
        csvURL = folder.appendingPathComponent("inspection-log.csv")
        evidenceFolder = folder.appendingPathComponent("evidence", isDirectory: true)
        try? FileManager.default.createDirectory(at: evidenceFolder, withIntermediateDirectories: true)
    }

    /// Sets the class columns and writes the header when the file is new.
    func configure(classNames: [Int: String]) {
        classes = classNames.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        guard !FileManager.default.fileExists(atPath: csvURL.path) else { return }
        let header = ["timestamp", "board_id", "source", "verdict", "defects"]
            + classes.map(\.name)
            + ["max_score", "model_ms", "evidence_image"]
        write(header.joined(separator: ",") + "\n", append: false)
    }

    /// Logs one board. `evidence` is rendered on the main actor, then written in the background.
    func append(_ record: InspectionRecord, evidence: CGImage?) {
        var fields = [
            timestamp.string(from: record.time),
            Self.escape(record.boardID),
            Self.escape(record.source),
            record.verdict.rawValue,
            String(record.defects),
        ]
        fields += classes.map { String(record.counts[$0.id] ?? 0) }
        fields += [
            String(format: "%.3f", record.maxScore),
            String(format: "%.1f", record.modelMs),
            record.evidenceFile.map { "evidence/\($0)" } ?? "",
        ]
        write(fields.joined(separator: ",") + "\n", append: true)

        if let evidence, let file = record.evidenceFile {
            let url = evidenceFolder.appendingPathComponent(file)
            io.async { ImageFiles.writeJPEG(evidence, to: url) }
        }
    }

    /// Renders a board with its defects and the verdict, at the image's own size.
    func renderEvidence(_ result: FrameResult, detections: [Detection], verdict: Verdict, title: String) -> CGImage? {
        let renderer = ImageRenderer(content: EvidenceView(
            image: result.image,
            detections: detections,
            region: result.origin == .stream ? result.region : nil,
            verdict: verdict,
            title: title))
        renderer.scale = 1
        return renderer.cgImage
    }

    /// A file name that is safe on every file system.
    static func evidenceName(time: Date, boardID: String, verdict: Verdict) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stem = boardID.replacingOccurrences(of: "[^A-Za-z0-9_-]+", with: "-", options: .regularExpression)
        return "\(formatter.string(from: time))-\(stem)-\(verdict.rawValue.lowercased()).jpg"
    }

    /// Copies the log to `url`. When `url` is the log file itself, the file stays as it is.
    func exportCopy(to url: URL) throws {
        io.sync {}  // let pending writes finish
        if Self.isSameFile(url, csvURL) { return }
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        try FileManager.default.copyItem(at: csvURL, to: url)
    }

    /// Compares file identities, so a path with other letter case or a symbolic link counts as the same file.
    static func isSameFile(_ first: URL, _ second: URL) -> Bool {
        let key: Set<URLResourceKey> = [.fileResourceIdentifierKey]
        guard let a = try? first.resourceValues(forKeys: key).fileResourceIdentifier,
              let b = try? second.resourceValues(forKeys: key).fileResourceIdentifier else { return false }
        return a.isEqual(b)
    }

    func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([csvURL])
    }

    private func write(_ text: String, append: Bool) {
        let url = csvURL
        io.async {
            let data = Data(text.utf8)
            if append, let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
