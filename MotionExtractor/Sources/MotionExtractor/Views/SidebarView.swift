import SwiftUI

/// The looks: all effects with a thumbnail of the loaded video, and the saved presets.
struct SidebarView: View {
    @Bindable var model: AppModel
    @State private var presetName = ""
    @State private var namingPreset = false
    @State private var showEffectGuide = false

    var body: some View {
        List(selection: Binding<EffectMode?>(get: { model.effect }, set: { if let value = $0 { model.effect = value } })) {
            Section {
                ForEach(EffectMode.allCases) { effect in
                    row(effect).tag(effect)
                }
            } header: {
                HStack(spacing: 6) {
                    Text("Effects")
                    Button { showEffectGuide = true } label: { Image(systemName: "info.circle") }
                        .buttonStyle(.borderless)
                        .help("What each effect does")
                        .accessibilityLabel(Text("What each effect does"))
                        .popover(isPresented: $showEffectGuide, arrowEdge: .trailing) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("The effects").font(.headline)
                                EffectGuide()
                            }
                            .padding(18)
                            .frame(width: 660)
                        }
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
                .coachMark(.presets, model, arrow: .trailing)
            }
        }
        // Popovers cannot hang on a list's section header, so this one gets its own anchor.
        .overlay(alignment: .topTrailing) {
            Color.clear.frame(width: 1, height: 1)
                .padding(.top, 90)
                .coachMark(.effectList, model, arrow: .trailing)
                .allowsHitTesting(false)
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
                .coachMark(.settingsButton, model, arrow: .bottom)

                Button { model.helpMode.toggle() } label: {
                    Image(systemName: model.helpMode ? "questionmark.circle.fill" : "questionmark.circle")
                        .font(.body)
                        .foregroundStyle(model.helpMode ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
                .buttonStyle(.borderless)
                .help("Explain on hover: point at anything to learn what it does")
                .accessibilityLabel(Text("Explain on hover"))
                .coachMark(.helpButton, model, arrow: .bottom)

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
        .helpCard(LocalizedStringKey(effect.title), effect.tourText, arrow: .trailing)
        .accessibilityHint(effect.summary)
    }
}
