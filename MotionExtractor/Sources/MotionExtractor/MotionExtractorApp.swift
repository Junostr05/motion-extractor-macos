import SwiftUI

@main
struct MotionExtractorApp: App {
    @StateObject private var model = ProcessingViewModel()

    var body: some Scene {
        WindowGroup("Motion Extractor") {
            ContentView(model: model)
                .frame(minWidth: 840, minHeight: 560)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1040, height: 680)
        .commands { AppCommands(model: model) }

        Settings {
            SettingsView(model: model)
        }
    }
}

/// Menu-bar commands and keyboard shortcuts wired to the shared view model.
struct AppCommands: Commands {
    @ObservedObject var model: ProcessingViewModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open…") { model.pickInput() }
                .keyboardShortcut("o", modifiers: .command)
            Button("Batch…") { model.showBatch = true }
                .keyboardShortcut("b", modifiers: .command)
            Divider()
            Button("Clear Input") { model.clearInput() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(model.inputURL == nil)
        }
        CommandMenu("Process") {
            Button("Process Video") { model.process() }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!model.canProcess)
            Button("HQ Quick Preview") { model.quickPreview() }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(model.inputURL == nil || model.isRunning)
            Divider()
            Button("Export Frame (PNG)…") { model.exportFrame() }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(model.inputURL == nil || model.isExporting)
            Button("Export GIF…") { model.exportGIF() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(model.inputURL == nil || model.isExporting)
        }
    }
}
