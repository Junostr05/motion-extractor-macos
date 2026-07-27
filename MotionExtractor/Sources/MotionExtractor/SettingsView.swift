import SwiftUI

/// The global Settings window (⌘,). App/encoding defaults live here via @AppStorage; per-render
/// composition tuning lives in the sidebar's Advanced section.
struct SettingsView: View {
    @ObservedObject var model: ProcessingViewModel

    var body: some View {
        TabView {
            PreviewSettingsTab().tabItem { Label("Preview", systemImage: "eye") }
            EncodingSettingsTab().tabItem { Label("Encoding", systemImage: "film") }
            CompositionSettingsTab(model: model).tabItem { Label("Composition", systemImage: "slider.horizontal.3") }
            GeneralSettingsTab().tabItem { Label("General", systemImage: "gearshape") }
        }
        .frame(width: 480, height: 340)
    }
}

private struct PreviewSettingsTab: View {
    @AppStorage("pref.previewWidth") private var previewWidth = 480
    @AppStorage("pref.previewSeconds") private var previewSeconds = 3.0
    @AppStorage("pref.debounceMs") private var debounceMs = 700.0

    var body: some View {
        Form {
            Picker("Live-preview quality", selection: $previewWidth) {
                Text("Low (360p)").tag(360)
                Text("Medium (480p)").tag(480)
                Text("High (720p)").tag(720)
            }
            Picker("Live-preview length", selection: $previewSeconds) {
                Text("2 seconds").tag(2.0)
                Text("3 seconds").tag(3.0)
                Text("5 seconds").tag(5.0)
            }
            Picker("Update delay", selection: $debounceMs) {
                Text("Fast (0.4 s)").tag(400.0)
                Text("Balanced (0.7 s)").tag(700.0)
                Text("Relaxed (1.2 s)").tag(1200.0)
            }
            Text("Higher quality / longer previews use more CPU while you adjust settings.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped).padding()
    }
}

private struct EncodingSettingsTab: View {
    @AppStorage("pref.outputScale") private var outputScale = 1.0
    @AppStorage("pref.fps") private var fps = 0.0

    var body: some View {
        Form {
            Picker("Output resolution", selection: $outputScale) {
                Text("Full (100%)").tag(1.0)
                Text("75%").tag(0.75)
                Text("Half (50%)").tag(0.5)
            }
            Picker("Frame rate", selection: $fps) {
                Text("Keep source").tag(0.0)
                Text("24 fps").tag(24.0)
                Text("30 fps").tag(30.0)
                Text("60 fps").tag(60.0)
            }
            Text("These apply to the final Process / Batch render, not the live preview.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped).padding()
    }
}

private struct CompositionSettingsTab: View {
    @ObservedObject var model: ProcessingViewModel

    var body: some View {
        Form {
            Text("Composition tuners in the sidebar's Advanced section (motion gain, noise floor, "
                 + "gamma, background ghost, …) are remembered between clips and launches — the "
                 + "current values are your defaults.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Reset composition tuners to neutral") { model.resetComposition() }
        }
        .formStyle(.grouped).padding()
    }
}

private struct GeneralSettingsTab: View {
    var body: some View {
        Form {
            LabeledContent("Version", value: "v\(AppInfo.version) (\(AppInfo.build))")
            Button("Reset all settings to defaults", role: .destructive) {
                if let bundleID = Bundle.main.bundleIdentifier {
                    UserDefaults.standard.removePersistentDomain(forName: bundleID)
                }
            }
            Text("Resets preferences, remembered controls, and presets. Restart to see all changes.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped).padding()
    }
}
