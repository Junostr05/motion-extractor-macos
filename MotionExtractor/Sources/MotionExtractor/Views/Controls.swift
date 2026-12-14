import SwiftUI

/// A labelled slider with its current value and, once changed, a button back to the default.
struct ValueSlider: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double?
    let fallback: Double
    let format: (Double) -> String
    let help: LocalizedStringKey
    /// A sentence that stays visible, for settings whose name alone does not explain them.
    var caption: LocalizedStringKey?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(title)
                Spacer()
                if abs(value - fallback) > 0.0005 {
                    Button { value = fallback } label: { Image(systemName: "arrow.counterclockwise") }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                        .help("Restore the default value")
                        .accessibilityLabel(Text("Restore the default value"))
                }
                Text(format(value)).monospacedDigit().foregroundStyle(.secondary)
            }
            // Snapping happens in the binding so the track stays free of tick marks.
            Slider(value: Binding(get: { value }, set: { new in
                value = step.map { (new / $0).rounded() * $0 } ?? new
            }), in: range) { Text(title) }
            .labelsHidden()
            if let caption { Caption(caption) }
        }
        .help(help)
        .helpCard(title, help)
        .accessibilityElement(children: .contain)
    }
}

/// A pull-down list. Unlike a pop-up button it always opens below itself, so no entry is
/// ever pushed off the top of the screen.
struct PullDown<Value: Hashable & Identifiable>: View {
    let title: LocalizedStringKey
    @Binding var selection: Value
    let options: [Value]
    let name: (Value) -> String
    let help: LocalizedStringKey

    var body: some View {
        LabeledContent(title) {
            Menu(name(selection)) {
                Picker(title, selection: $selection) {
                    ForEach(options) { Text(name($0)).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            .menuStyle(.button)
            .fixedSize()
        }
        .help(help)
        .helpCard(title, help)
    }
}

/// Output format options, shared by the Export and Batch sheets.
struct FormatControls: View {
    @Binding var options: ExportOptions
    var hasAudio = true

    var body: some View {
        Picker("Codec", selection: $options.encoder) {
            ForEach(Encoder.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.radioGroup)
        .help("Decides where the file plays and how large it gets")

        if options.encoder == .proRes {
            LabeledContent("Quality") { Text("Fixed by ProRes 422").foregroundStyle(.secondary) }
                .help("ProRes has one fixed, visually lossless quality")
        } else {
            Picker("Quality", selection: $options.quality) {
                ForEach(Quality.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .help("Higher means larger files. Lossless is exact only with H.264 — plays everywhere")
        }

        Picker("Size", selection: $options.scale) {
            Text(verbatim: "100 %").tag(1.0)
            Text(verbatim: "75 %").tag(0.75)
            Text(verbatim: "50 %").tag(0.5)
        }
        .pickerStyle(.segmented)
        .help("Scales the exported picture. The preview is not affected")

        Picker("Frame Rate", selection: $options.fps) {
            Text("Source").tag(0.0)
            Text(verbatim: "24").tag(24.0)
            Text(verbatim: "30").tag(30.0)
            Text(verbatim: "60").tag(60.0)
        }
        .pickerStyle(.segmented)
        .help("Frames per second of the export. The preview always uses the source rate")

        if hasAudio {
            Picker("Audio", selection: $options.audio) {
                ForEach(AudioMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .help("AAC re-encodes, Original copies the track as is, Off removes it")
        } else {
            LabeledContent("Audio") { Text("This video has no sound").foregroundStyle(.secondary) }
        }
    }
}

struct Caption: View {
    private let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
