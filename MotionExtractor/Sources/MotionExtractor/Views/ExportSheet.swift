import SwiftUI

struct ExportSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var showCommand = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Export As", selection: $model.exportOptions.kind) {
                        ForEach(ExportKind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .help("A video of the clip, a short looping animation or one frame")
                } footer: {
                    Text(summary).font(.caption).foregroundStyle(.secondary)
                }

                if model.exportOptions.kind == .video {
                    Section { FormatControls(options: $model.exportOptions, hasAudio: model.info?.hasAudio ?? true) }
                }

                Section("FFmpeg Command", isExpanded: $showCommand) {
                    Text(model.commandLine(for: model.exportOptions))
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(8)
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.commandLine(for: model.exportOptions), forType: .string)
                    }
                    .help("Copies the command so you can run it in Terminal")
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Choose Destination…") {
                    let options = model.exportOptions
                    dismiss()
                    // Let the sheet close before the save panel opens.
                    Task { model.chooseDestinationAndExport(options) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canExport)
            }
            .padding(16)
        }
        .frame(width: 520)
        .frame(minHeight: model.exportOptions.kind == .video ? 500 : 250)
    }

    private var summary: LocalizedStringKey {
        let length = model.trimEnd - model.trimStart
        switch model.exportOptions.kind {
        case .video:
            return model.isTrimmed ? "The trimmed part, \(timecode(length, precise: true))." : "The whole video, \(timecode(length, precise: true))."
        case .gif:
            return "A looping animation of up to 6 seconds, 640 pixels wide, starting at the trim start."
        case .image:
            return "A PNG of the frame at the playhead."
        }
    }
}
