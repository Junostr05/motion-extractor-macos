import SwiftUI

/// The persistent bottom bar: auto-preview toggle, progress + ETA, and the primary actions.
struct ActionBar: View {
    @ObservedObject var model: ProcessingViewModel

    var body: some View {
        VStack(spacing: 8) {
            if model.isRunning || model.finished || model.progress > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    if model.isIndeterminate && model.isRunning {
                        ProgressView().progressViewStyle(.linear)
                    } else {
                        ProgressView(value: model.progress).progressViewStyle(.linear)
                    }
                    Text(model.statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 12) {
                Toggle(isOn: $model.autoPreviewEnabled) {
                    Text("Auto-preview")
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .help("Automatically render a short low-res preview when settings change")

                Spacer()

                Button {
                    model.showBatch = true
                } label: {
                    Label("Batch…", systemImage: "square.stack.3d.up")
                }
                .controlSize(.large)

                Button {
                    model.quickPreview()
                } label: {
                    Label("HQ Quick Preview", systemImage: "eye")
                }
                .controlSize(.large)
                .help("Full-resolution 5s preview from the scrubber position")
                .disabled(model.inputURL == nil || model.isRunning)

                if model.isRunning {
                    Button(role: .cancel) {
                        model.cancel()
                    } label: {
                        Label("Cancel", systemImage: "stop.fill")
                    }
                    .controlSize(.large)
                } else if model.finished {
                    Button {
                        model.revealOutputInFinder()
                    } label: {
                        Label("Reveal", systemImage: "folder")
                    }
                    .controlSize(.large)
                }

                Button {
                    model.process()
                } label: {
                    Label("Process Video", systemImage: "play.fill")
                }
                .keyboardShortcut(.return, modifiers: [.command])
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!model.canProcess)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}
