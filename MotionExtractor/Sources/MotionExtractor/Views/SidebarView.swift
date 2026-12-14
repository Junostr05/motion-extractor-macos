import SwiftUI

/// The looks: all effects with a thumbnail of the loaded video, and the saved presets.
struct SidebarView: View {
    @Bindable var model: AppModel
    @State private var presetName = ""
    @State private var namingPreset = false

    var body: some View {
        List(selection: Binding<EffectMode?>(get: { model.effect }, set: { if let value = $0 { model.effect = value } })) {
            Section("Effects") {
                ForEach(EffectMode.allCases) { effect in
                    row(effect).tag(effect)
                }
            }
            Section("Presets") {
                ForEach(model.presets) { preset in
                    Button { model.apply(preset) } label: {
                        Label(preset.name, systemImage: model.isActive(preset) ? "checkmark" : "bookmark")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Apply this saved look. Right-click to delete it")
                    .contextMenu {
                        Button("Delete", role: .destructive) { model.delete(preset) }
                    }
                }
                Button {
                    presetName = model.effect.title
                    namingPreset = true
                } label: {
                    Label("Save Current Look…", systemImage: "plus")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Keep the effect and all its settings under a name")
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 8) {
                SettingsLink {
                    Label("Settings…", systemImage: "gearshape")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Preview, updates and FFmpeg (⌘,)")

                Text(verbatim: "v\(model.updates.appVersion)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .help("Installed version of Motion Extractor")
                    .accessibilityLabel(Text("Version \(model.updates.appVersion)"))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .alert("Save Preset", isPresented: $namingPreset) {
            TextField("Name", text: $presetName)
            Button("Save") { model.savePreset(named: presetName) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("A preset with the same name is replaced.")
        }
    }

    private func row(_ effect: EffectMode) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Rectangle().fill(.quaternary)
                if let image = model.thumbnails[effect] {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: effect.symbolName).foregroundStyle(.secondary)
                }
            }
            .frame(width: 56, height: 36)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .accessibilityHidden(true)

            Text(effect.title).lineLimit(1)
        }
        .padding(.vertical, 2)
        .help(effect.summary)
        .accessibilityHint(effect.summary)
    }
}
