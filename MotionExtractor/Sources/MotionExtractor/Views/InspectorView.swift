import SwiftUI

/// Settings of the selected effect. Only what applies to it is shown.
struct InspectorView: View {
    @Bindable var model: AppModel
    @AppStorage("sec.adjust") private var showAdjust = false

    private var effect: EffectMode { model.effect }

    var body: some View {
        Form {
            Section {
                effectControls
            } header: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(effect.title).font(.headline)
                    Text(effect.summary).font(.caption).foregroundStyle(.secondary)
                }
                .coachMark(.effectSettings, model, arrow: .leading, anchor: .point(.leading))
            }

            Section(isExpanded: $showAdjust) {
                adjustControls
            } header: {
                Text("Fine Tuning")
                    .coachMark(.fineTuning, model, arrow: .leading, anchor: .point(.leading))
            }

            Section {
                VStack(alignment: .leading, spacing: 3) {
                    Toggle("Reduce Camera Shake", isOn: $model.settings.stabilize)
                    Caption("Holds the background still. For hand-held videos")
                }
                .help("Locks the camera before the effect; not shown in Compare")
                    .helpCard("Reduce Camera Shake", "Locks the camera before the effect; not shown in Compare")
                ValueSlider(title: "Smooth Image Noise", value: $model.settings.denoise, range: 0...12, step: 1,
                            fallback: 0, format: { $0 < 0.5 ? L("Off") : "\(Int($0))" },
                            help: "Removes grain before the effect. Higher values also soften detail",
                            caption: "Against flicker in dark or grainy videos")
            } header: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Clean Up Original")
                    Text("Applied before the effect, in preview and export").font(.caption).foregroundStyle(.secondary)
                }
                .coachMark(.cleanUp, model, arrow: .leading, anchor: .point(.leading))
            }

            Section {
                Button("Reset All Adjustments") { model.resetAdjustments() }
                    .disabled(model.settings == .default)
                    .frame(maxWidth: .infinity)
                    .help("Puts every setting of every effect back to its default")
                    .helpCard("Reset All Adjustments", "Puts every setting of every effect back to its default")
            }
        }
        .formStyle(.grouped)
    }

    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded())) %" }
    private func two(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(2))) }
    private func three(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(3))) }

    @ViewBuilder
    private var effectControls: some View {
        if effect.usesFrameShift {
            ValueSlider(title: "Frame Distance", value: $model.settings.frameShift, range: 1...59, step: 1,
                        fallback: 2, format: { "\(Int($0))" },
                        help: "How many frames apart are compared. Raise it for slow movement")
        }
        if effect.hasBlendNode {
            ValueSlider(title: "Strength", value: $model.settings.overlayOpacity, range: 0.1...1,
                        fallback: 1, format: percent,
                        help: "How much of the effect is applied. Below 100 % the picture shows through")
        }
        if effect.usesBlur {
            ValueSlider(title: "Glow Size", value: $model.settings.blurSigma, range: 1...30, step: 1,
                        fallback: 5, format: { "\(Int($0))" },
                        help: "Width of the glow. Larger values suit large or fast objects")
            ValueSlider(title: "Glow Smoothness",
                        value: Binding(get: { Double(model.settings.blurSteps) },
                                       set: { model.settings.blurSteps = Int($0) }),
                        range: 1...6, step: 1, fallback: 6, format: { "\(Int($0))" },
                        help: "Blur passes. Lower values render faster but look blockier")
        }
        if effect.usesDecay {
            Toggle("Never Fade", isOn: $model.settings.accumulate)
                .help("Trails stay until the end of the clip instead of fading")
                    .helpCard("Never Fade", "Trails stay until the end of the clip instead of fading")
            if !model.settings.accumulate {
                ValueSlider(title: "Trail Length", value: $model.settings.decay, range: 0.80...0.999,
                            fallback: 0.95, format: three,
                            help: "How slowly trails fade. Near 0.999 they last for many seconds")
            }
        }
        if effect.usesHeatmapPalette {
            PullDown(title: "Palette", selection: $model.settings.heatmapPalette, options: HeatmapPalette.allCases,
                     name: \.title, help: "Colours used from no movement to strong movement")
        }
        if effect.supportsPaletteInvert {
            Toggle("Invert Colours", isOn: $model.settings.paletteInvert)
                .help("Swaps which end of the palette means strong movement")
                    .helpCard("Invert Colours", "Swaps which end of the palette means strong movement")
        }
        if effect.usesEdgeMode {
            Picker("Style", selection: $model.settings.edgeMode) {
                ForEach(EdgeMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .help("Colour keeps the hues, Wires draws white lines, Canny thin outlines")
                    .helpCard("Style", "Colour keeps the hues, Wires draws white lines, Canny thin outlines")
        }
        if effect.supportsEdgeThresholds {
            ValueSlider(title: "Fine Edges", value: $model.settings.edgeLow, range: 0...0.6, fallback: 0.078,
                        format: three, help: "Lower values keep more faint lines. Edges effect only")
            ValueSlider(title: "Strong Edges", value: $model.settings.edgeHigh, range: 0...1, fallback: 0.196,
                        format: three, help: "Lines above this strength are always drawn. Edges effect only")
        }
        if effect.usesBlendMode {
            PullDown(title: "Blend Mode", selection: $model.settings.blendMode, options: BlendMode.allCases,
                     name: \.title, help: "How the older frame is combined with the current one")
        }
        if effect.supportsBackground {
            ValueSlider(title: "Show Original", value: $model.settings.backgroundMix, range: 0...1,
                        fallback: 0, format: { $0 < 0.005 ? L("Off") : percent($0) },
                        help: "Lays the dimmed video behind the movement so you can see where it happens")
        }
    }

    @ViewBuilder
    private var adjustControls: some View {
        ValueSlider(title: "Motion Boost", value: $model.settings.motionGain, range: 0.25...4, fallback: 1,
                    format: { two($0) + " ×" }, help: "Amplifies the result. Use it when movement is barely visible")
        if effect.supportsNoiseFloor {
            ValueSlider(title: "Ignore Below", value: $model.settings.noiseFloor, range: 0...80, step: 1, fallback: 0,
                        format: { "\(Int($0))" },
                        help: "Hides changes darker than this. Removes flicker in still areas")
        }
        ValueSlider(title: "Gamma", value: $model.settings.gamma, range: 0.3...2.5, fallback: 1, format: two,
                    help: "Brightens or darkens mid-tones, after the effect")
        ValueSlider(title: "Contrast", value: $model.settings.contrast, range: 0.3...2.5, fallback: 1, format: two,
                    help: "Makes faint results stand out, after the effect")
        ValueSlider(title: "Saturation", value: $model.settings.saturation, range: 0...3, fallback: 1, format: two,
                    help: "Colour intensity after the effect; 0 is black and white")
        ValueSlider(title: "Hue", value: $model.settings.tintHue, range: -180...180, step: 1, fallback: 0,
                    format: { "\(Int($0))°" }, help: "Shifts all colours after the effect, to tint the motion")
    }
}
