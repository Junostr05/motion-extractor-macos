import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// The batch-processing sheet: queue multiple videos and render them all with the current settings.
struct BatchView: View {
    @ObservedObject var model: ProcessingViewModel
    @ObservedObject var batch: BatchProcessor
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Batch process").font(.headline)
                Spacer()
                Text("Effect: \(model.effect.shortName) · \(model.encoder.rawValue)")
                    .font(.caption).foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Button { addFiles() } label: { Label("Add videos…", systemImage: "plus") }
                Button { batch.clearAll() } label: { Label("Clear", systemImage: "trash") }
                    .disabled(batch.items.isEmpty || batch.isRunning)
                Spacer()
                Button { pickOutputDir() } label: {
                    Label(batch.outputDir?.lastPathComponent ?? "Output folder…", systemImage: "folder")
                }
            }

            list

            HStack {
                Text(statusSummary).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Close") { dismiss() }
                if batch.isRunning {
                    Button(role: .cancel) { batch.cancel() } label: { Text("Stop") }
                } else {
                    Button("Start") { batch.start(using: model) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!batch.canStart)
                }
            }
        }
        .padding(20)
        .frame(width: 520, height: 420)
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(batch.items.enumerated()), id: \.element.id) { index, item in
                    HStack(spacing: 10) {
                        statusIcon(item.status)
                        Text(item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if !batch.isRunning {
                            Button { batch.remove(item) } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.borderless).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6).padding(.horizontal, 8)
                    .background(batch.currentIndex == index ? Color.accentColor.opacity(0.12) : .clear)
                    Divider()
                }
                if batch.items.isEmpty {
                    Text("No videos queued — click Add videos…")
                        .font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 40)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func statusIcon(_ status: BatchItem.Status) -> some View {
        let name: String
        let color: Color
        switch status {
        case .queued:     name = "circle";                       color = .secondary
        case .processing: name = "gearshape.fill";               color = .blue
        case .done:       name = "checkmark.circle.fill";        color = .green
        case .failed:     name = "exclamationmark.triangle.fill"; color = .red
        }
        return Image(systemName: name).foregroundStyle(color)
    }

    private var statusSummary: String {
        let done = batch.items.filter { $0.status == .done }.count
        let failed = batch.items.filter { $0.status == .failed }.count
        if batch.isRunning { return "Processing… \(done)/\(batch.items.count) done" }
        if done + failed > 0 { return "\(done) done\(failed > 0 ? ", \(failed) failed" : "")" }
        return "\(batch.items.count) queued"
    }

    private func addFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie, .video]
        if panel.runModal() == .OK { batch.add(panel.urls) }
    }

    private func pickOutputDir() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        if panel.runModal() == .OK { batch.outputDir = panel.url }
    }
}
