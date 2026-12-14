import SwiftUI

/// Everything the toolbar offers is also a menu command with a keyboard shortcut.
struct AppCommands: Commands {
    @Bindable var model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") {
                UserDefaults.standard.set("updates", forKey: "settingsTab")
                openSettings()
                Task { await model.updates.check() }
            }
        }

        CommandGroup(replacing: .newItem) {
            Button("Open…") { model.chooseInput() }
                .keyboardShortcut("o")
            Menu("Open Recent") {
                ForEach(NSDocumentController.shared.recentDocumentURLs, id: \.self) { url in
                    Button(url.lastPathComponent) { model.open(url) }
                }
                Divider()
                Button("Clear Menu") { NSDocumentController.shared.clearRecentDocuments(nil) }
            }
            Divider()
            Button("Close Video") { model.close() }
                .keyboardShortcut(.delete)
                .disabled(model.input == nil)
            Divider()
            Button("Export…") { model.showExportSheet = true }
                .keyboardShortcut("e")
                .disabled(!model.canExport)
            Button("Export Current Frame…") {
                var options = model.exportOptions
                options.kind = .image
                model.chooseDestinationAndExport(options)
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(!model.canExport)
            Button("Batch Export…") { model.showBatch = true }
                .keyboardShortcut("b")
        }

        SidebarCommands()

        CommandGroup(replacing: .help) {
            Button("Motion Extractor Tour") { model.startTour() }
            Toggle("Explain on Hover", isOn: $model.helpMode)
        }

        CommandGroup(after: .sidebar) {
            Button(model.showInspector ? "Hide Inspector" : "Show Inspector") { model.showInspector.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
            Divider()
            Picker("Preview Shows", selection: $model.viewMode) {
                Text("Effect").tag(AppModel.ViewMode.effect).keyboardShortcut("1")
                Text("Original").tag(AppModel.ViewMode.original).keyboardShortcut("2")
                Text("Compare").tag(AppModel.ViewMode.compare).keyboardShortcut("3")
            }
            .pickerStyle(.inline)
            Toggle("Live Preview", isOn: $model.livePreview)
            Button("Render Full-Quality Preview") {
                model.viewMode = .effect
                model.refresh(fullQuality: true)
            }
            .keyboardShortcut("r")
            .disabled(model.input == nil)
            Divider()
        }

        CommandMenu("Effect") {
            Picker("Effect", selection: $model.effect) {
                ForEach(Array(EffectMode.allCases.enumerated()), id: \.element) { index, effect in
                    Text(effect.title).tag(effect)
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .control)
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Reset Adjustments") { model.resetAdjustments() }
                .disabled(model.settings == .default)
        }
    }
}
