import AppKit
import CoreML
import Foundation
import Metal
import QuartzCore
import SwiftUI

/// CI mode, started with the `-selftest` launch argument (and optionally `-computeUnits <choice>`).
///
/// 1. Runs RF-DETR on each bundled board-*.png and writes selftest.json, with the input tensor of the
///    first image, so CI can compare the Swift results with Python.
/// 2. Reads the Core ML compute plan for every compute unit choice and writes computeplan.json.
/// 3. Inspects the same images through the normal folder path, one at a time.
/// 4. Opens picked image files, one file and then two files.
/// 5. Opens a file that is not a video, then plays the test video (inspection-line.mp4) through VideoSource
///    and the camera path of the pipeline. It pauses on each board, logs it with Inspect Board, saves the
///    analyzed frame and writes video.json.
/// 6. Scrolls the sidebar to the Model and Inspection log sections.
/// 7. Checks the fixes from the review of the post (thresholds, the board on screen, the end of a list,
///    a source change, the CSV export, the log folder, the pass rate) and writes fix-checks.json.
/// 8. Checks InspectionRules at the edges of the two thresholds and writes rules-check.json.
///
/// With `-screenshots YES`, the app waits after each view until the CI script has taken a screenshot.
/// Files go to Documents/PCBInspector-selftest/ci, apart from the normal inspection log.
/// The CI script finds that folder in the app's stdout.
@MainActor
final class CIRunner {
    static let shared = CIRunner()

    static var isActive: Bool {
        ProcessInfo.processInfo.arguments.contains("-selftest")
    }

    private var folder: URL = FileManager.default.temporaryDirectory
    private var pending: CheckedContinuation<Void, Never>?
    private var pendingID = 0
    private var fallbackWindow: NSWindow?
    private var screenshots = false
    private var step = 0

    func run(with model: InspectionViewModel) {
        Task { await runAll(model) }
    }

    private func runAll(_ model: InspectionViewModel) async {
        folder = model.log.folder.appendingPathComponent("ci", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        say("ci-folder \(folder.path)")
        screenshots = Self.argument(after: "-screenshots") == "YES"

        // Load the model with the compute units CI asked for.
        let requested = Self.argument(after: "-computeUnits").flatMap(ComputeChoice.init(rawValue:)) ?? .cpuAndGPU
        if requested != model.computeChoice {
            model.computeChoice = requested  // didSet loads the model
        } else {
            model.loadModel()
        }
        guard let info = await waitForModel(model) else {
            say("model did not load: \(model.status)")
            write(["error": model.status], to: "done.json")
            NSApp.terminate(nil)
            return
        }

        let images = (Bundle.main.urls(forResourcesWithExtension: "png", subdirectory: nil) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("board-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        say("self-test images: \(images.map(\.lastPathComponent).joined(separator: ", "))")
        guard images.count >= 5 else {
            // The steps below use the first five boards. prepare_test_images.py copies eight.
            say("the self-test needs at least five board-*.png files, found \(images.count)")
            write(["error": "the self-test needs at least five board-*.png files, found \(images.count)"], to: "done.json")
            NSApp.terminate(nil)
            return
        }

        // 1. Detections and timing for the Swift vs Python comparison.
        let report = await withCheckedContinuation { continuation in
            model.pipeline.runSelfTest(
                images: images, threshold: Float(model.reviewThreshold), choice: requested, folder: folder
            ) { report in
                continuation.resume(returning: report)
            }
        }
        // The cameras the Mac can see, through the same call the window uses.
        model.refreshCameras()
        say("cameras: \(model.cameras.isEmpty ? "none" : model.cameras.map(\.name).joined(separator: ", "))")
        if var report {
            report.environment = Self.environment(info: info)
            report.environment["cameras"] = model.cameras.isEmpty ? "none" : model.cameras.map(\.name).joined(separator: ", ")
            writeEncodable(report, to: "selftest.json")
            say("selftest.json written for \(report.images.count) images")
            if let zero = report.thresholdZero {
                say("threshold 0 on \(zero.image): \(zero.scores.count) detections kept, num_select \(zero.numSelect)")
            }
        }

        // 2. Where Core ML plans to run the model for each choice of compute units.
        var plans: [ComputePlanSummary] = []
        for choice in ComputeChoice.allCases {
            do {
                if let plan = try await ComputePlanReader.summary(modelURL: info.modelURL, choice: choice) {
                    plans.append(plan)
                    say("compute plan \(choice.rawValue): \(plan.text)")
                }
            } catch {
                say("compute plan \(choice.rawValue) failed: \(error.localizedDescription)")
            }
        }
        writeEncodable(plans, to: "computeplan.json")

        // 3. The window, sized to fit the screen and in front.
        var waits = 0
        while !NSApp.windows.contains(where: { $0.isVisible }), waits < 75 {
            try? await Task.sleep(for: .milliseconds(200))
            waits += 1
        }
        say("windows: " + NSApp.windows.map { "\($0.windowNumber) visible=\($0.isVisible)" }.joined(separator: ", "))
        if !NSApp.windows.contains(where: { $0.isVisible }) {
            // SwiftUI opens the window at a normal launch. If it has not, host the same view in an AppKit window.
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1000, height: 660),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false)
            window.title = "PCB Inspector"
            window.contentView = NSHostingView(rootView: ContentView(model: model))
            window.makeKeyAndOrderFront(nil)
            fallbackWindow = window
            say("opened a fallback window")
        }
        guard let window = NSApp.windows.first(where: { $0.isVisible }) ?? NSApp.windows.first else {
            say("no window")
            write(["error": "no window"], to: "done.json")
            return
        }
        prepare(window)
        try? await Task.sleep(for: .seconds(1))

        // 4. The demo: the same images through the normal folder path, one board at a time.
        model.onFileInspected = { [weak self] _, _ in
            self?.pending?.resume()
            self?.pending = nil
        }
        for index in images.indices {
            await withCheckedContinuation { continuation in
                pending = continuation
                if index == 0 {
                    model.useFolder(Bundle.main.resourceURL ?? folder, images: images, title: "Sample boards")
                } else {
                    model.inspectImage(at: index)
                }
            }
            try? await Task.sleep(for: .milliseconds(900))  // let SwiftUI draw the new board
            await capture(window, ["board": images[index].lastPathComponent, "verdict": model.verdict?.rawValue ?? ""])
        }

        // 5. Picked image files, one file and then two files, as Open Image Files gives them.
        for files in [[images[1]], [images[4], images[2]]] {
            for index in files.indices {
                await withCheckedContinuation { continuation in
                    pending = continuation
                    if index == 0 {
                        model.useImageFiles(files)
                    } else {
                        model.nextImage()
                    }
                }
            }
            say("image files \(files.map(\.lastPathComponent).joined(separator: ", ")): input \(model.sourceTitle), "
                + "board \(model.imageIndex + 1) of \(model.imageList.count) \(model.boardName)")
        }
        // A folder with no images in it.
        let emptyFolder = folder.appendingPathComponent("empty-folder", isDirectory: true)
        try? FileManager.default.createDirectory(at: emptyFolder, withIntermediateDirectories: true)
        model.useFolder(emptyFolder)
        say("empty folder: \(model.status)")

        // 6. A file that is not a video, then a video of boards passing under a camera.
        model.useVideo(images[0])
        for _ in 0..<100 where model.videoState != .ended {
            try? await Task.sleep(for: .milliseconds(200))
        }
        say("not a video: \(model.status)")

        //    The video goes through VideoSource and the same path as camera frames. It pauses on each board,
        //    Inspect Board logs the board, and the analyzed frame is saved, so Python can check the same pixels.
        //    The third board runs with the square inspection area turned off, so the full-frame path runs too.
        if let videoURL = Bundle.main.url(forResource: "inspection-line", withExtension: "mp4"),
           let planURL = Bundle.main.url(forResource: "inspection-line", withExtension: "json"),
           let plan = try? JSONDecoder().decode(VideoPlan.self, from: Data(contentsOf: planURL)) {
            model.useVideo(videoURL)
            var records: [StreamFrameRecord] = []
            for (index, board) in plan.boards.enumerated() {
                model.squareArea = index < 2
                if index == 0 {
                    // One view of the window while the video plays.
                    await waitForVideo(model, at: board.still[0] + 0.5)
                    await capture(window, ["view": "Video playing", "time": model.boardName])
                }
                await waitForVideo(model, at: board.still[0] + 2)
                model.togglePause()
                try? await Task.sleep(for: .milliseconds(1500))  // the last frame finishes and SwiftUI draws it
                guard let result = model.lastResult, result.origin == .stream else {
                    model.togglePause()
                    continue
                }
                let file = String(format: "video-%02d.png", index + 1)
                ImageFiles.writePNG(result.image, to: folder.appendingPathComponent(file))
                let boardID = "VID-" + String(format: "%05d", model.streamBoards + 1)
                model.inspectNow()  // the Inspect Board command
                let region = result.region
                records.append(StreamFrameRecord(
                    file: file,
                    board: board.board,
                    boardID: boardID,
                    time: result.name,
                    still: board.still,
                    width: result.image.width,
                    height: result.image.height,
                    region: [Int(region.minX), Int(region.minY), Int(region.width), Int(region.height)],
                    threshold: Float(model.reviewThreshold),
                    verdict: model.verdict?.rawValue ?? "",
                    // The defects on screen and in the log: the ones above the review threshold.
                    detections: model.detections.map(SelfTestDetection.init)))
                say("video \(board.board) at \(result.name): region \(records.last!.region), "
                    + "\(model.detections.count) defects, \(model.verdict?.rawValue ?? ""), logged as \(boardID)")
                await capture(window, ["board": board.board, "video": boardID, "verdict": model.verdict?.rawValue ?? ""])
                if index == plan.boards.count - 1 {
                    // The Model and Inspection log sections of the sidebar, with this board still on screen,
                    // then the toolbar's source menu.
                    model.sidebarTarget = "model"
                    try? await Task.sleep(for: .milliseconds(900))
                    await capture(window, ["view": "Model and Inspection log sections"])
                    await captureSourceMenu(window)
                }
                model.togglePause()
            }
            for _ in 0..<300 where model.videoState != .ended {
                try? await Task.sleep(for: .milliseconds(200))
            }
            model.togglePause()  // does nothing once the video has ended
            say("video: \(model.videoState.rawValue), last frame \(model.boardName)")
            model.squareArea = true
            writeEncodable(StreamReport(source: videoURL.lastPathComponent, fps: plan.fps, frames: records), to: "video.json")
        } else {
            say("no test video in the app bundle")
        }

        // The device slots of the compute plan readout, for every device Core ML lists on this Mac.
        let slots = MLModel.availableComputeDevices.map { "\(Self.describe($0)): \(ComputePlanReader.slot(of: $0))" }
        say("compute device slots: \(slots.joined(separator: ", "))")

        // Without the test video, the Model and Inspection log sections of the sidebar after the boards.
        if model.sidebarTarget == nil {
            model.sidebarTarget = "model"
            try? await Task.sleep(for: .milliseconds(900))
            await capture(window, ["view": "Model and Inspection log sections"])
        }

        // 7. The fixes from the review of the post, with the same calls the window makes.
        let fixes = await checkFixes(
            model, images: images, videoURL: Bundle.main.url(forResource: "inspection-line", withExtension: "mp4"))
        writeEncodable(fixes, to: "fix-checks.json")
        say("fix checks: thresholds \(fixes.reviewOntoFail) and \(fixes.failOntoReview), "
            + "\(fixes.thresholdBoard) shows \(fixes.shownAtHighReview) then \(fixes.shownAfterLowering) defects "
            + "(\(fixes.verdictAtHighReview), \(fixes.verdictAfterLowering), \(fixes.verdictWithDefaultFail)), "
            + "model ran again: \(fixes.newModelRunWhileLowering), "
            + "last image \(fixes.lastImageIndexBefore) -> \(fixes.lastImageIndexAfter), "
            + "inspected \(fixes.inspectedBefore) -> \(fixes.inspectedAfter), "
            + "cleared after a source change: \(fixes.clearedAfterChange), "
            + "log lines \(fixes.logLinesBeforeExport) -> \(fixes.logLinesAfterExport), copy matches: \(fixes.exportCopyMatches), "
            + "log folder \(fixes.logFolder), rows in the normal log: \(fixes.normalLogRows), pass rate \(fixes.passRate)")

        // 8. The inspection rules at the edges of the two thresholds, with the app's own InspectionRules.
        let rules = model.rules
        let scores: [Float?] = [nil, 0.25, 0.30, 0.31, 0.49, 0.50, 0.89]
        let checks = scores.map { score -> [String: String] in
            let detections = score.map { [Detection(classId: 1, label: "missing_hole", score: $0, rect: .zero)] } ?? []
            return [
                "highestScore": score.map { String(format: "%.2f", $0) } ?? "no defect",
                "verdict": rules.verdict(for: detections).rawValue,
            ]
        }
        writeEncodable(checks, to: "rules-check.json")
        say("rules (fail \(rules.failThreshold), review \(rules.reviewThreshold)): "
            + checks.map { "\($0["highestScore"] ?? "") \($0["verdict"] ?? "")" }.joined(separator: ", "))

        write([
            "inspected": "\(model.inspected)",
            "passed": "\(model.passed)",
            "reviewed": "\(model.reviewed)",
            "failed": "\(model.failed)",
            "csv": model.log.csvURL.path,
        ], to: "summary.json")
        try? await Task.sleep(for: .seconds(1))
        write(["status": "done"], to: "done.json")
        say("done")
        try? await Task.sleep(for: .seconds(3))
        NSApp.terminate(nil)
    }

    // MARK: - Fixes from the review of the post

    /// Checks each fix with the calls the window makes. compare_selftest.py judges the values.
    private func checkFixes(_ model: InspectionViewModel, images: [URL], videoURL: URL?) async -> FixChecks {
        var checks = FixChecks()

        // 1. The two sliders keep 0.05 between them, whichever one moves onto the other.
        model.failThreshold = 0.5
        model.reviewThreshold = 0.5
        checks.reviewOntoFail = [model.reviewThreshold, model.failThreshold]
        model.failThreshold = 0.3
        checks.failOntoReview = [model.reviewThreshold, model.failThreshold]

        // 2. A board analyzed with the review threshold at 0.9 shows none of its defects. Lowering the
        //    threshold shows them at once, from what the decoder kept, without running the model again.
        model.failThreshold = 0.95
        model.reviewThreshold = 0.9
        await awaitFileResult { model.useImageFiles([images[0]]) }
        checks.thresholdBoard = images[0].lastPathComponent
        checks.decodedAtFloor = model.decoded.map(SelfTestDetection.init)
        checks.shownAtHighReview = model.detections.count
        checks.verdictAtHighReview = model.verdict?.rawValue ?? ""
        let analyzedAt = model.lastResult?.processedAt
        model.reviewThreshold = 0.3
        checks.shownAfterLowering = model.detections.count
        checks.verdictAfterLowering = model.verdict?.rawValue ?? ""
        model.failThreshold = 0.5
        checks.verdictWithDefaultFail = model.verdict?.rawValue ?? ""
        try? await Task.sleep(for: .milliseconds(500))
        checks.newModelRunWhileLowering = model.lastResult?.processedAt != analyzedAt

        // 3. Next Board on the last of two picked files changes nothing, also with Advance automatically on.
        await awaitFileResult { model.useImageFiles([images[1], images[2]]) }
        await awaitFileResult { model.nextImage() }
        checks.lastImageIndexBefore = model.imageIndex
        checks.inspectedBefore = model.inspected
        checks.nextBoardEnabledAtEnd = model.hasNextImage
        model.nextImage()
        model.autoAdvance = true
        try? await Task.sleep(for: .seconds(3))  // longer than the 1.5 s step of Advance automatically
        model.autoAdvance = false
        checks.lastImageIndexAfter = model.imageIndex
        checks.inspectedAfter = model.inspected

        // 4. A new source while the video plays: the board on screen clears, Inspect Board logs nothing,
        //    and frames of the video that are still on their way do not show up.
        if let videoURL {
            model.useVideo(videoURL)
            for _ in 0..<100 where model.lastResult?.origin != .stream {
                try? await Task.sleep(for: .milliseconds(100))
            }
            checks.streamFrameBeforeChange = model.lastResult?.origin == .stream
            let boardsBefore = model.streamBoards
            await awaitFileResult {
                model.useImageFiles([images[3]])
                checks.clearedAfterChange = model.lastResult == nil && model.frame == nil && model.verdict == nil
                model.inspectNow()
                checks.inspectBoardLoggedAfterChange = model.streamBoards != boardsBefore
            }
            checks.boardAfterChange = model.boardName
            var streamSeen = false
            for _ in 0..<20 {
                if model.lastResult?.origin == .stream { streamSeen = true }
                try? await Task.sleep(for: .milliseconds(100))
            }
            checks.streamResultAfterChange = streamSeen
        }

        // 5. Export CSV onto the log file itself keeps the log, and a new file gets an exact copy.
        let csv = model.log.csvURL
        try? await Task.sleep(for: .milliseconds(500))
        checks.logLinesBeforeExport = Self.lineCount(of: csv)
        do {
            try model.log.exportCopy(to: csv)
        } catch {
            checks.exportOntoItselfError = error.localizedDescription
        }
        checks.logLinesAfterExport = Self.lineCount(of: csv)
        let copy = folder.appendingPathComponent("export-copy.csv")
        try? model.log.exportCopy(to: copy)
        checks.exportCopyMatches = (try? Data(contentsOf: copy)) == (try? Data(contentsOf: csv))

        // 6. The self-test log has a folder of its own, so the normal log gets none of its rows.
        checks.logFolder = model.log.folder.lastPathComponent
        let normalLog = model.log.folder.deletingLastPathComponent()
            .appendingPathComponent("PCBInspector", isDirectory: true)
            .appendingPathComponent("inspection-log.csv")
        checks.normalLogRows = max(Self.lineCount(of: normalLog) - 1, 0)

        // 7. The pass rate of the sidebar.
        checks.passed = model.passed
        checks.inspected = model.inspected
        checks.passRate = model.passRate ?? -1
        return checks
    }

    /// Runs `start`, which opens or steps through image files, and waits until the image is shown and logged.
    /// Gives up after 30 seconds, so a dropped result cannot stop the self-test.
    private func awaitFileResult(_ start: () -> Void) async {
        pendingID += 1
        let id = pendingID
        await withCheckedContinuation { continuation in
            pending = continuation
            start()
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(30))
                guard let self, self.pendingID == id, let waiting = self.pending else { return }
                self.say("no image result after 30 seconds")
                self.pending = nil
                waiting.resume()
            }
        }
    }

    private static func lineCount(of url: URL) -> Int {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return 0 }
        return text.split(separator: "\n").count
    }

    // MARK: - Helpers

    /// Saves an AppKit snapshot of the window and, with `-screenshots YES`, waits for the CI script's screenshot.
    private func capture(_ window: NSWindow, _ info: [String: String]) async {
        step += 1
        let name = String(format: "step-%02d", step)
        if let snapshot = Self.snapshot(of: window) {
            ImageFiles.writePNG(snapshot, to: folder.appendingPathComponent("app-\(name).png"))
        }
        write(info, to: "\(name).ready")
        if screenshots {
            _ = await waitForFile(folder.appendingPathComponent("\(name).captured"), seconds: 20)
        }
    }

    /// Waits until the video frame on screen is at `seconds` or later. Frame names are video times, such as 0:07.4.
    private func waitForVideo(_ model: InspectionViewModel, at seconds: Double) async {
        for _ in 0..<1200 where model.videoState != .ended {
            if let result = model.lastResult, result.origin == .stream {
                let parts = result.name.split(separator: ":").compactMap { Double($0) }
                if parts.count == 2, parts[0] * 60 + parts[1] >= seconds { return }
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Opens the toolbar's source menu with a click on its pop-up button, for one screenshot of the screen.
    /// The menu is a separate window, so only the screenshot of the whole screen shows it. It closes when the
    /// CI script has taken that screenshot, or after 60 seconds.
    private func captureSourceMenu(_ window: NSWindow) async {
        guard screenshots else { return }
        func find(_ view: NSView) -> NSView? {
            if "\(type(of: view))" == "SwiftUIPopupButton" { return view }
            for child in view.subviews {
                if let found = find(child) { return found }
            }
            return nil
        }
        guard let itemView = window.toolbar?.items.first?.view, let button = find(itemView) else {
            say("source menu: no pop-up button in the toolbar")
            return
        }
        var classes: [String] = []
        var current: AnyClass? = type(of: button)
        while let cls = current {
            classes.append(NSStringFromClass(cls))
            current = class_getSuperclass(cls)
        }
        say("source menu button: " + classes.joined(separator: " < "))
        guard let control = button as? NSControl else {
            say("source menu: the pop-up button is not an NSControl")
            return
        }

        let box = MenuBox()
        let observer = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
        ) { note in
            box.menu = note.object as? NSMenu
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        step += 1
        let name = String(format: "step-%02d", step)
        write(["view": "Source menu"], to: "\(name).ready")
        let captured = folder.appendingPathComponent("\(name).captured")
        let deadline = Date().addingTimeInterval(60)
        let windowNumber = window.windowNumber
        // Fires during menu tracking too, because it runs in the common run loop modes.
        let timer = Timer(timeInterval: 0.25, repeats: true) { timer in
            guard FileManager.default.fileExists(atPath: captured.path) || Date() > deadline else { return }
            timer.invalidate()
            MainActor.assumeIsolated { Self.closeMenu(box, windowNumber: windowNumber) }
        }
        RunLoop.main.add(timer, forMode: .common)
        control.performClick(nil)
        // When the click returns while the menu is still open, wait here for the screenshot.
        while !FileManager.default.fileExists(atPath: captured.path), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(200))
        }
        timer.invalidate()
        Self.closeMenu(box, windowNumber: windowNumber)
        try? await Task.sleep(for: .milliseconds(500))
        say("source menu items: " + (box.menu.map { menu in
            menu.items.map { $0.isSeparatorItem ? "|" : $0.title }.joined(separator: ", ")
        } ?? "no menu was tracked"))
    }

    /// Closes the menu that is open, or sends Escape when no tracked menu is known.
    private static func closeMenu(_ box: MenuBox, windowNumber: Int) {
        if let menu = box.menu {
            menu.cancelTracking()
        } else if let escape = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false, keyCode: 53) {
            NSApp.postEvent(escape, atStart: true)
        }
    }

    private func waitForModel(_ model: InspectionViewModel) async -> ModelInfo? {
        for _ in 0..<1500 {
            if let info = model.modelInfo { return info }
            if model.status.hasPrefix("Could not") { return nil }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return nil
    }

    private func waitForFile(_ url: URL, seconds: Double) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if FileManager.default.fileExists(atPath: url.path) { return true }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return false
    }

    private func prepare(_ window: NSWindow) {
        let screen = window.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let width = min(1360, visible.width - 24), height = min(860, visible.height - 24)
        window.setFrame(
            NSRect(x: visible.midX - width / 2, y: visible.midY - height / 2, width: width, height: height),
            display: true)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        let frame = window.frame
        write([
            "windowNumber": "\(window.windowNumber)",
            "frame": "\(Int(frame.minX)) \(Int(frame.minY)) \(Int(frame.width)) \(Int(frame.height))",
            "screen": "\(Int(screen?.frame.width ?? 0)) \(Int(screen?.frame.height ?? 0))",
            "backingScale": "\(window.backingScaleFactor)",
        ], to: "window.json")
        say("window \(window.windowNumber) at \(Int(frame.width)) x \(Int(frame.height))")
    }

    /// The window's content drawn by AppKit, a fallback when the CI script cannot take a screenshot.
    private static func snapshot(of window: NSWindow) -> CGImage? {
        guard let view = window.contentView else { return nil }
        let bounds = view.bounds
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = bounds.size
        view.cacheDisplay(in: bounds, to: rep)
        return rep.cgImage
    }

    private static func environment(info: ModelInfo) -> [String: String] {
        var values = [
            "os": ProcessInfo.processInfo.operatingSystemVersionString,
            "model": "\(info.variant) \(info.precision)",
            "input": "\(info.inputWidth)x\(info.inputHeight)",
            "loadMs": String(format: "%.0f", info.loadMs),
        ]
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var machine = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &machine, &size, nil, 0)
        values["hardware"] = String(cString: machine)
        values["computeDevices"] = MLModel.availableComputeDevices.map(Self.describe).joined(separator: ", ")
        return values
    }

    private static func describe(_ device: MLComputeDevice) -> String {
        switch device {
        case .cpu: return "CPU"
        case .gpu(let gpu): return "GPU (\(gpu.metalDevice.name))"
        case .neuralEngine(let engine): return "Neural Engine (\(engine.totalCoreCount) cores)"
        @unknown default: return "unknown"
        }
    }

    private static func argument(after flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    private func write(_ values: [String: String], to name: String) {
        writeEncodable(values, to: name)
    }

    private func writeEncodable<T: Encodable>(_ value: T, to name: String) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: folder.appendingPathComponent(name), options: .atomic)
    }

    private func say(_ message: String) {
        FileHandle.standardOutput.write(Data("[PCBInspector] \(message)\n".utf8))
    }
}

// MARK: - Self-test on the pipeline queue

nonisolated struct SelfTestDetection: Codable, Sendable {
    let classId: Int
    let label: String
    let score: Float
    /// x1, y1, x2, y2 in image pixels.
    let box: [Double]

    init(_ detection: Detection) {
        classId = detection.classId
        label = detection.label
        score = detection.score
        box = [detection.rect.minX, detection.rect.minY, detection.rect.maxX, detection.rect.maxY].map { Double($0) }
    }
}

nonisolated struct SelfTestImage: Codable, Sendable {
    let file: String
    let width: Int
    let height: Int
    let preprocessMs: Double
    let inferenceMs: Double
    let postprocessMs: Double
    let detections: [SelfTestDetection]
}

nonisolated struct SelfTestTiming: Codable, Sendable {
    let image: String
    let runs: Int
    let medianPreprocessMs: Double
    let medianInferenceMs: Double
    let medianPostprocessMs: Double
}

nonisolated struct SelfTestTensor: Codable, Sendable {
    let image: String
    let file: String
    let shape: [Int]
}

/// Every pair scores above threshold 0, so the num_select cap alone decides how many detections are kept.
nonisolated struct SelfTestThresholdZero: Codable, Sendable {
    let image: String
    let numSelect: Int
    let scores: [Float]
}

nonisolated struct SelfTestReport: Codable, Sendable {
    let computeUnits: String
    let threshold: Float
    let images: [SelfTestImage]
    let timing: SelfTestTiming?
    let inputTensor: SelfTestTensor?
    let thresholdZero: SelfTestThresholdZero?
    var environment: [String: String] = [:]
}

/// The menu that AppKit tracks while the source menu is open.
nonisolated final class MenuBox: @unchecked Sendable {
    var menu: NSMenu?
}

/// The boards of the test video, from prepare_test_images.py: when each board stands still, in seconds.
nonisolated struct VideoPlan: Codable, Sendable {
    nonisolated struct Board: Codable, Sendable {
        let board: String
        let still: [Double]
    }
    let fps: Double
    let boards: [Board]
}

nonisolated struct StreamFrameRecord: Codable, Sendable {
    let file: String
    /// The board image the video shows, and when that board stands still in the video.
    let board: String
    let boardID: String
    /// The time of the analyzed frame in the video, such as 0:07.4.
    let time: String
    let still: [Double]
    let width: Int
    let height: Int
    /// x, y, width, height of the inspection area in frame pixels.
    let region: [Int]
    let threshold: Float
    let verdict: String
    let detections: [SelfTestDetection]
}

nonisolated struct StreamReport: Codable, Sendable {
    let source: String
    let fps: Double
    let frames: [StreamFrameRecord]
}

/// What the self-test saw for each fix from the review of the post. compare_selftest.py judges the values.
nonisolated struct FixChecks: Codable, Sendable {
    /// [review, fail] after the review slider moved onto the fail threshold, and the other way round.
    var reviewOntoFail: [Double] = []
    var failOntoReview: [Double] = []
    /// One board analyzed with the review threshold at 0.9, then the threshold lowered to 0.3.
    var thresholdBoard = ""
    var decodedAtFloor: [SelfTestDetection] = []
    var shownAtHighReview = -1
    var verdictAtHighReview = ""
    var shownAfterLowering = -1
    var verdictAfterLowering = ""
    var verdictWithDefaultFail = ""
    var newModelRunWhileLowering = true
    /// Next Board on the last of two picked files, with and without Advance automatically.
    var lastImageIndexBefore = -1
    var lastImageIndexAfter = -1
    var inspectedBefore = -1
    var inspectedAfter = -1
    var nextBoardEnabledAtEnd = true
    /// A source change while the video plays.
    var streamFrameBeforeChange = false
    var clearedAfterChange = false
    var inspectBoardLoggedAfterChange = true
    var boardAfterChange = ""
    var streamResultAfterChange = true
    /// Export CSV onto the log file itself, then to a new file.
    var exportOntoItselfError = ""
    var logLinesBeforeExport = -1
    var logLinesAfterExport = -1
    var exportCopyMatches = false
    /// The folder of the self-test log, and the rows of the normal log.
    var logFolder = ""
    var normalLogRows = -1
    /// passed / inspected, as the sidebar shows it.
    var passed = -1
    var inspected = -1
    var passRate = -1.0
}

nonisolated extension InspectionPipeline {
    /// Runs RF-DETR on each image, times repeated runs on the first one and saves its input tensor.
    func runSelfTest(
        images: [URL],
        threshold: Float,
        choice: ComputeChoice,
        folder: URL,
        completion: @escaping @MainActor (SelfTestReport?) -> Void
    ) {
        queue.async {
            guard let detector = self.detector else {
                DispatchQueue.main.async { MainActor.assumeIsolated { completion(nil) } }
                return
            }
            var entries: [SelfTestImage] = []
            var timing: SelfTestTiming?
            var tensor: SelfTestTensor?
            var zero: SelfTestThresholdZero?

            for (index, url) in images.enumerated() {
                guard let image = ImageFiles.loadImage(at: url),
                      let pixelBuffer = ImageFiles.makePixelBuffer(from: image) else {
                    self.log("self-test could not read \(url.lastPathComponent)")
                    continue
                }
                let region = CGRect(x: 0, y: 0, width: image.width, height: image.height)
                guard let output = try? detector.detect(pixelBuffer, region: region, threshold: threshold) else {
                    self.log("self-test prediction failed on \(url.lastPathComponent)")
                    continue
                }
                entries.append(SelfTestImage(
                    file: url.lastPathComponent,
                    width: image.width,
                    height: image.height,
                    preprocessMs: output.preprocessMs,
                    inferenceMs: output.inferenceMs,
                    postprocessMs: output.postprocessMs,
                    detections: output.detections.map(SelfTestDetection.init)))

                if index == 0 {
                    // The exact model input, for the comparison with rfdetr's own preprocessing.
                    let values = detector.inputTensor(for: pixelBuffer, region: region)
                    let file = "input-\(url.deletingPathExtension().lastPathComponent).f32"
                    let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
                    try? data.write(to: folder.appendingPathComponent(file))
                    tensor = SelfTestTensor(
                        image: url.lastPathComponent, file: file,
                        shape: [1, 3, detector.inputHeight, detector.inputWidth])

                    // Repeated runs on one image, after two warm-up runs.
                    var pre: [Double] = [], model: [Double] = [], post: [Double] = []
                    for run in 0..<12 {
                        guard let timed = try? detector.detect(pixelBuffer, region: region, threshold: threshold) else { break }
                        if run >= 2 {
                            pre.append(timed.preprocessMs)
                            model.append(timed.inferenceMs)
                            post.append(timed.postprocessMs)
                        }
                    }
                    if !model.isEmpty {
                        timing = SelfTestTiming(
                            image: url.lastPathComponent, runs: model.count,
                            medianPreprocessMs: Self.median(pre), medianInferenceMs: Self.median(model),
                            medianPostprocessMs: Self.median(post))
                    }

                    // Threshold 0 keeps every pair, so the decoder has to apply the num_select cap.
                    if let all = try? detector.detect(pixelBuffer, region: region, threshold: 0) {
                        zero = SelfTestThresholdZero(
                            image: url.lastPathComponent, numSelect: detector.numSelect,
                            scores: all.detections.map(\.score))
                    }
                }
            }

            let report = SelfTestReport(
                computeUnits: choice.rawValue, threshold: threshold, images: entries, timing: timing,
                inputTensor: tensor, thresholdZero: zero)
            DispatchQueue.main.async { MainActor.assumeIsolated { completion(report) } }
        }
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        return sorted.count % 2 == 1
            ? sorted[sorted.count / 2]
            : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
    }
}
