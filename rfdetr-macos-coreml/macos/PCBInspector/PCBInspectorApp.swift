import AppKit
import SwiftUI

@main
struct PCBInspectorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = InspectionViewModel.shared

    var body: some Scene {
        Window("PCB Inspector", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 900, minHeight: 560)
        }
        .defaultSize(width: 1360, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Inspection") {
                Button("Inspect Board") { model.inspectNow() }
                    .keyboardShortcut("i", modifiers: [.command])
                    .disabled(!model.isStream)
                Button("Next Board") { model.nextImage() }
                    .keyboardShortcut(.rightArrow, modifiers: [.command])
                    .disabled(!model.hasNextImage)
                Button(model.videoState == .paused ? "Play Video" : "Pause Video") { model.togglePause() }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                    .disabled(!model.isVideo || model.videoState == .ended)
                Divider()
                Button("Open Image Files…") { model.chooseImageFiles() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                Button("Open Image Folder…") { model.chooseFolder() }
                    .keyboardShortcut("o", modifiers: [.command])
                Button("Open Video…") { model.chooseVideo() }
                    .keyboardShortcut("o", modifiers: [.command, .option])
                Button("Export Inspection Log…") { model.exportLog() }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                Button("Show Inspection Log in Finder") { model.revealLog() }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // CI mode starts here as well as from the window, so it runs even if the window appears late.
        if CIRunner.isActive {
            FileHandle.standardOutput.write(Data("[PCBInspector] launched, \(NSApp.windows.count) windows\n".utf8))
            InspectionViewModel.shared.start()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
