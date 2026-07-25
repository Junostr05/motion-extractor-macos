import SwiftUI
import Combine
import UniformTypeIdentifiers

/// App version info, read from the bundle's Info.plist (the single source of truth).
enum AppInfo {
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }
    static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
    }
}

struct ContentView: View {
    @ObservedObject var model: ProcessingViewModel
    @StateObject private var batch = BatchProcessor()
    @State private var dropTargeted = false
    @State private var pendingDropURLs: [URL] = []
    @State private var showDropChoice = false

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                SidebarView(model: model)
                    .frame(minWidth: 276, idealWidth: 312, maxWidth: 420)

                PreviewCanvasView(model: model)
                    .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                    .padding(12)
            }
            .frame(maxHeight: .infinity)

            Divider()
            ActionBar(model: model)
        }
        .frame(minWidth: 840, minHeight: 560)
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            handleDrop(providers)
        }
        .alert("Processing Error", isPresented: $model.showError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "Unknown error.")
        }
        .sheet(isPresented: $model.showBatch) {
            BatchView(model: model, batch: batch)
        }
        .confirmationDialog("A video is already loaded",
                            isPresented: $showDropChoice,
                            titleVisibility: .visible) {
            Button("Replace current video") { replaceWithDropped() }
            Button("Add both to batch") { addDroppedToBatch() }
            Button("Cancel", role: .cancel) { pendingDropURLs = [] }
        } message: {
            Text(dropChoiceMessage)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            model.cleanupOnQuit()
        }
        .navigationTitle("Motion Extractor")
        .navigationSubtitle("v\(AppInfo.version)")
    }

    /// Collects every dropped file URL, then routes them (see `route`).
    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []

        for provider in providers {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url { lock.lock(); urls.append(url); lock.unlock() }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            guard !urls.isEmpty else { return }
            route(urls.sorted { $0.lastPathComponent < $1.lastPathComponent })
        }
        return true
    }

    /// Loads a single drop straight away; otherwise asks what to do with it.
    @MainActor
    private func route(_ urls: [URL]) {
        if model.inputURL == nil && urls.count == 1 {
            model.acceptInput(urls[0])
            return
        }
        pendingDropURLs = urls
        showDropChoice = true
    }

    private var dropChoiceMessage: String {
        let dropped = pendingDropURLs.count == 1
            ? "\"\(pendingDropURLs[0].lastPathComponent)\""
            : "\(pendingDropURLs.count) videos"
        guard let current = model.inputURL else {
            return "Add \(dropped) to the batch queue?"
        }
        return "\"\(current.lastPathComponent)\" is currently loaded. What should happen with \(dropped)?"
    }

    @MainActor
    private func replaceWithDropped() {
        if let first = pendingDropURLs.first { model.acceptInput(first) }
        // More than one dropped: the extras go to the batch queue so nothing is lost.
        if pendingDropURLs.count > 1 { batch.add(Array(pendingDropURLs.dropFirst())) }
        pendingDropURLs = []
    }

    @MainActor
    private func addDroppedToBatch() {
        var all: [URL] = []
        if let current = model.inputURL { all.append(current) }
        all.append(contentsOf: pendingDropURLs)
        batch.add(all)
        pendingDropURLs = []
        model.showBatch = true
    }
}
