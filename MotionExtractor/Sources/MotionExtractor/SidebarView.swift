import SwiftUI

/// The scrolling controls column (left pane): input/output, the effect gallery, contextual
/// effect parameters, frame shift, encoder, quality, trim, and the command preview.
struct SidebarView: View {
    @ObservedObject var model: ProcessingViewModel
    @State private var showCommand = false
    @State private var showSavePreset = false
    @State private var presetName = ""

    // Remembered collapse state per section.
    @AppStorage("sec.effect") private var secEffect = true
    @AppStorage("sec.frame")  private var secFrame = true
    @AppStorage("sec.output") private var secOutput = true
    @AppStorage("sec.trim")   private var secTrim = true
    @AppStorage("sec.adv")    private var secAdvanced = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Spacer()
                    SettingsLink {
                        Image(systemName: "gearshape")
                    }
                    .buttonStyle(.borderless)
                    .help("Settings (⌘,)")
                }
                files
                section("Effect", $secEffect) {
                    presetMenu
                    EffectGalleryView(model: model)
                    Text(model.effect.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if hasEffectControls { effectControls }
                }
                if model.supportsFrameShift {
                    section("Frame shift", $secFrame) { frameShiftControl }
                }
                Toggle(isOn: $model.stabilize) { Text("Stabilize input (deshake)").font(.callout) }
                    .toggleStyle(.switch).controlSize(.small).disabled(model.isRunning)
                    .help("Run ffmpeg's deshake on the source before applying the effect")
                section("Advanced", $secAdvanced) { advancedControls }
                section("Output", $secOutput) {
                    encoderPicker
                    qualityPicker
                    menuPicker("Audio", selection: $model.audioMode,
                               options: AudioMode.allCases) { $0.label }
                }
                if model.hasTrim {
                    section("Trim", $secTrim) { trimControl }
                }
                commandDisclosure
            }
            .padding(16)
        }
    }

    // MARK: - Section scaffold (collapsible, state persisted)

    private func section<Content: View>(_ title: String,
                                        _ expanded: Binding<Bool>,
                                        @ViewBuilder _ content: () -> Content) -> some View {
        let built = content()
        return DisclosureGroup(isExpanded: expanded) {
            VStack(alignment: .leading, spacing: 10) { built }
                .padding(.top, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Files

    private var files: some View {
        VStack(alignment: .leading, spacing: 10) {
            fileRow(title: "Input", url: model.inputURL,
                    placeholder: "No file — drag a video or choose",
                    buttonTitle: "Choose…", action: model.pickInput,
                    onClear: model.clearInput)
            fileRow(title: "Output", url: model.outputURL,
                    placeholder: "No destination",
                    buttonTitle: "Save As…", action: model.pickOutput)
        }
    }

    private func fileRow(title: String, url: URL?, placeholder: String,
                         buttonTitle: String, action: @escaping () -> Void,
                         onClear: (() -> Void)? = nil) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(url?.lastPathComponent ?? placeholder)
                    .font(.callout)
                    .foregroundStyle(url == nil ? .secondary : .primary)
                    .lineLimit(1).truncationMode(.middle)
                    .help(url?.path ?? placeholder)
            }
            Spacer()
            if let onClear, url != nil {
                Button(action: onClear) {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Clear input")
            }
            Button(buttonTitle, action: action).disabled(model.isRunning)
        }
    }

    // MARK: - Presets

    private var presetMenu: some View {
        HStack(spacing: 8) {
            Menu {
                if model.presets.isEmpty {
                    Text("No saved presets").disabled(true)
                } else {
                    ForEach(model.presets) { preset in
                        Button(preset.name) { model.applyPreset(preset) }
                    }
                    Divider()
                    Menu("Delete") {
                        ForEach(model.presets) { preset in
                            Button(preset.name, role: .destructive) { model.deletePreset(preset) }
                        }
                    }
                }
            } label: {
                Label("Presets", systemImage: "bookmark")
            }
            .menuStyle(.borderlessButton)
            .disabled(model.isRunning)

            Spacer()
            Button("Save…") { presetName = ""; showSavePreset = true }
                .controlSize(.small)
                .disabled(model.isRunning)
        }
        .alert("Save preset", isPresented: $showSavePreset) {
            TextField("Preset name", text: $presetName)
            Button("Save") { model.savePreset(named: presetName) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Save the current effect and its settings under a name.")
        }
    }

    // MARK: - Effect parameters

    private var hasEffectControls: Bool {
        model.supportsOpacity || model.supportsBlur || model.supportsDecay
            || model.effect.usesHeatmapPalette || model.effect.usesEdgeMode || model.effect.usesBlendMode
    }

    private var effectControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.supportsOpacity {
                labeledSlider("Effect strength", value: $model.overlayOpacity, range: 0.1...1,
                              display: String(format: "%.0f%%", model.overlayOpacity * 100))
            }
            if model.supportsBlur {
                labeledSlider("Glow blur (sigma)", value: $model.blurSigma, range: 1...30,
                              display: String(format: "%.0f", model.blurSigma))
                labeledSlider("Glow blur steps", value: $model.blurSteps, range: 1...6, step: 1,
                              display: "\(model.blurStepsInt)")
            }
            if model.supportsDecay {
                Toggle(isOn: $model.accumulate) {
                    Text("Accumulate (never fade)").font(.callout)
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(model.isRunning)
                .help("Trails build up permanently — nothing ever fades away")

                if model.accumulate {
                    Text("Trails stay on screen for the whole clip.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    labeledSlider("Trail persistence", value: $model.decay, range: 0.80...0.999,
                                  display: String(format: "%.3f", model.decay))
                }
            }
            if model.effect.usesHeatmapPalette {
                menuPicker("Palette", selection: $model.heatmapPalette,
                           options: HeatmapPalette.allCases) { $0.label }
            }
            if model.effect.usesEdgeMode {
                menuPicker("Edge mode", selection: $model.edgeMode,
                           options: EdgeMode.allCases) { $0.label }
            }
            if model.effect.usesBlendMode {
                menuPicker("Blend mode", selection: $model.blendMode,
                           options: BlendMode.allCases) { $0.label }
            }
        }
        .padding(.top, 2)
    }

    private func labeledSlider(_ title: String, value: Binding<Double>,
                               range: ClosedRange<Double>, step: Double? = nil,
                               display: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Text(display).font(.system(.callout, design: .monospaced)).foregroundStyle(.secondary)
            }
            if let step {
                Slider(value: value, in: range, step: step).disabled(model.isRunning)
            } else {
                Slider(value: value, in: range).disabled(model.isRunning)
            }
        }
    }

    private func menuPicker<T: Hashable & Identifiable>(
        _ title: String, selection: Binding<T>, options: [T], label: @escaping (T) -> String
    ) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.callout).foregroundStyle(.secondary)
                .fixedSize()
            Spacer(minLength: 4)
            Picker(title, selection: selection) {
                ForEach(options) { Text(label($0)).tag($0) }
            }
            .labelsHidden().pickerStyle(.menu).disabled(model.isRunning)
        }
    }

    // MARK: - Advanced composition tuners

    private var advancedControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            labeledSlider("Motion gain", value: $model.motionGain, range: 0.25...4,
                          display: String(format: "%.2f×", model.motionGain))
            if model.effect.supportsNoiseFloor {
                labeledSlider("Noise floor", value: $model.noiseFloor, range: 0...80,
                              display: String(format: "%.0f", model.noiseFloor))
            }
            if model.effect.supportsBackground {
                labeledSlider("Background ghost", value: $model.backgroundMix, range: 0...1,
                              display: model.backgroundMix < 0.005 ? "off" : String(format: "%.0f%%", model.backgroundMix * 100))
            }
            labeledSlider("Gamma", value: $model.gamma, range: 0.3...2.5,
                          display: String(format: "%.2f", model.gamma))
            labeledSlider("Contrast", value: $model.contrast, range: 0.3...2.5,
                          display: String(format: "%.2f", model.contrast))
            labeledSlider("Saturation", value: $model.saturation, range: 0...3,
                          display: String(format: "%.2f", model.saturation))
            labeledSlider("Tint (hue)", value: $model.tintHue, range: -180...180,
                          display: String(format: "%.0f°", model.tintHue))
            labeledSlider("Source denoise", value: $model.denoise, range: 0...12,
                          display: model.denoise < 0.1 ? "off" : String(format: "%.0f", model.denoise))
            if model.effect.supportsEdgeThresholds {
                labeledSlider("Edge low", value: $model.edgeLow, range: 0...0.6,
                              display: String(format: "%.3f", model.edgeLow))
                labeledSlider("Edge high", value: $model.edgeHigh, range: 0...1,
                              display: String(format: "%.3f", model.edgeHigh))
            }
            if model.effect.supportsPaletteInvert {
                Toggle(isOn: $model.paletteInvert) { Text("Invert palette").font(.callout) }
                    .toggleStyle(.switch).controlSize(.small).disabled(model.isRunning)
            }
            if model.stabilize {
                labeledSlider("Deshake strength", value: $model.deshakeStrength, range: 16...64, step: 16,
                              display: String(format: "%.0f", model.deshakeStrength))
            }
            HStack {
                Spacer()
                Button("Reset advanced") { model.resetComposition() }
                    .controlSize(.small).disabled(model.isRunning)
            }
        }
    }

    // MARK: - Frame shift

    private var frameShiftControl: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Slider(value: $model.frameShift, in: 1...59, step: 1).disabled(model.isRunning)
                Text(model.frameShiftInt == 1 ? "1 frame" : "\(model.frameShiftInt) frames")
                    .font(.system(.callout, design: .monospaced))
                    .frame(minWidth: 62, alignment: .trailing)
            }
            Text("Frames apart being compared. 1 = adjacent; larger = longer trails.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: - Encoder / Quality

    private var encoderPicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            menuPicker("Encoder", selection: $model.encoder,
                       options: Encoder.allCases) { $0.menuLabel }
            Text(model.encoder.summary).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var qualityPicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Quality").font(.callout).foregroundStyle(.secondary)
            if model.encoder == .proRes {
                // ProRes has a fixed profile — show a greyed-out "Lossless" instead of the presets.
                Picker("Quality", selection: .constant(0)) {
                    Text("Lossless").tag(0)
                }
                .labelsHidden().pickerStyle(.segmented).disabled(true)
                Text("ProRes uses a fixed lossless profile — the quality preset doesn't apply.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Picker("Quality", selection: $model.quality) {
                    ForEach(Quality.allCases) { Text($0.shortLabel).tag($0) }
                }
                .labelsHidden().pickerStyle(.segmented).disabled(model.isRunning)
                Text("Resolution & frame rate are always preserved.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Trim

    private var trimControl: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(timecode(model.trimStart)) – \(timecode(model.trimEnd))")
                    .font(.system(.callout, design: .monospaced)).foregroundStyle(.secondary)
                Spacer()
            }
            Slider(value: Binding(get: { model.trimStart },
                                  set: { model.trimStart = min($0, model.trimEnd) }),
                   in: 0...max(model.probedDuration, 0.1)).disabled(model.isRunning)
            Slider(value: Binding(get: { model.trimEnd },
                                  set: { model.trimEnd = max($0, model.trimStart) }),
                   in: 0...max(model.probedDuration, 0.1)).disabled(model.isRunning)
        }
    }

    // MARK: - Command preview

    private var commandDisclosure: some View {
        DisclosureGroup("FFmpeg command", isExpanded: $showCommand) {
            ScrollView(.horizontal) {
                Text(model.commandPreview)
                    .font(.system(.caption2, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .font(.caption)
    }

    private func timecode(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
