import SwiftUI

/// Progress of the running export and, afterwards, where the result is.
struct ExportStatusBar: View {
    let model: AppModel

    var body: some View {
        if let export = model.export {
            HStack(spacing: 12) {
                switch export.phase {
                case .running:
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Exporting \(export.name)").lineLimit(1).truncationMode(.middle)
                            Spacer()
                            if let left = export.secondsLeft {
                                Text("\(timecode(left)) left").foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                        if export.fraction > 0 {
                            ProgressView(value: export.fraction)
                        } else {
                            ProgressView().progressViewStyle(.linear)
                        }
                    }
                    Button("Cancel") { model.cancelExport() }
                case .done:
                    Label("Saved \(export.name)", systemImage: "checkmark.circle.fill")
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([export.output]) }
                    Button("Open") { NSWorkspace.shared.open(export.output) }
                    dismissButton
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .lineLimit(5)
                        .textSelection(.enabled)
                    Spacer()
                    dismissButton
                }
            }
            .font(.callout)
            .padding(12)
            .glassEffect(in: .rect(cornerRadius: 14))
            .padding(8)
        }
    }

    private var dismissButton: some View {
        Button { model.dismissExport() } label: { Image(systemName: "xmark") }
            .buttonStyle(.borderless)
            .help("Hide this message")
            .accessibilityLabel(Text("Hide this message"))
    }
}
