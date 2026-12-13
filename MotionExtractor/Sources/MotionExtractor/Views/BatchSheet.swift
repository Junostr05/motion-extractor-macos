import SwiftUI

/// Applies the current look to many videos.
struct BatchSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var selection: Set<BatchQueue.Item.ID> = []
    @State private var showFormat = false

    private var batch: BatchQueue { model.batch }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Batch Export").font(.title3.bold())
                Text("Every video gets the look “\(model.effect.title)” with the current settings.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            list

            HStack {
                Button("Add Videos…", action: addFiles)
                Button("Remove") { batch.remove(selection); selection = [] }
                    .disabled(selection.isEmpty || batch.isRunning)
                Button("Clear") { batch.clear() }
                    .disabled(batch.items.isEmpty || batch.isRunning)
                Spacer()
                Button("Format…") { showFormat.toggle() }
                    .help("Codec, quality, size and sound for every video in this batch")
                    .disabled(batch.isRunning)
                    .popover(isPresented: $showFormat) {
                        Form { FormatControls(options: $model.exportOptions) }
                            .formStyle(.grouped)
                            .frame(width: 480, height: 400)
                    }
            }

            LabeledContent("Save To") {
                HStack {
                    Text(batch.outputDirectory?.path(percentEncoded: false) ?? L("No folder chosen"))
                        .lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(.secondary)
                    Button("Choose Folder…", action: chooseFolder)
                        .disabled(batch.isRunning)
                }
            }
            .help("Existing files are never overwritten; a number is added instead")

            HStack {
                Text(status).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(batch.isRunning ? "Hide" : "Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .help("A running batch continues in the background")
                if batch.isRunning {
                    Button("Stop") { batch.cancel() }
                } else {
                    Button("Start") {
                        guard model.updates.confirmFFmpeg() else { dismiss(); model.showWelcome = true; return }
                        batch.start(effect: model.effect, settings: model.settings, options: model.exportOptions)
                    }
                        .keyboardShortcut(.defaultAction)
                        .disabled(batch.outputDirectory == nil || batch.pendingCount == 0 || !model.updates.isFFmpegReady)
                        .help("Needs at least one video and a folder")
                }
            }
        }
        .padding(20)
        .frame(width: 560, height: 480)
    }

    private var list: some View {
        List(selection: $selection) {
            ForEach(batch.items) { item in
                HStack(spacing: 10) {
                    icon(item.state)
                    Text(item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    switch item.state {
                    case .rendering(let fraction):
                        ProgressView(value: fraction).frame(width: 110)
                    case .done(let output):
                        Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([output]) }
                            .buttonStyle(.link)
                    case .failed(let message):
                        Text("Failed").foregroundStyle(.red).help(message)
                    case .waiting:
                        EmptyView()
                    }
                }
                .tag(item.id)
            }
        }
        .listStyle(.bordered)
        .overlay {
            if batch.items.isEmpty {
                ContentUnavailableView("Drop videos here", systemImage: "square.and.arrow.down.on.square")
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            batch.add(urls)
            return true
        }
        .onDeleteCommand { batch.remove(selection); selection = [] }
    }

    @ViewBuilder
    private func icon(_ state: BatchQueue.Item.State) -> some View {
        switch state {
        case .waiting:   Image(systemName: "clock").foregroundStyle(.secondary)
        case .rendering: Image(systemName: "gearshape.fill").foregroundStyle(.tint)
        case .done:      Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed:    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
        }
    }

    private var status: LocalizedStringKey {
        if batch.items.isEmpty { return "No videos yet" }
        if batch.failedCount > 0 { return "\(batch.doneCount) of \(batch.items.count) done, \(batch.failedCount) failed" }
        return "\(batch.doneCount) of \(batch.items.count) done"
    }

    private func addFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = VideoFile.contentTypes
        if panel.runModal() == .OK { batch.add(panel.urls) }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = L("Choose")
        if panel.runModal() == .OK { batch.outputDirectory = panel.url }
    }
}
