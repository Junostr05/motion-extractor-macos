import SwiftUI

/// Several videos rendered one after another with the same settings.
@MainActor @Observable
final class BatchQueue {
    struct Item: Identifiable, Equatable {
        enum State: Equatable {
            case waiting
            case rendering(Double)
            case done(URL)
            case failed(String)
        }
        let id = UUID()
        let url: URL
        var state: State = .waiting
    }

    private(set) var items: [Item] = []
    var outputDirectory: URL?
    private(set) var isRunning = false
    private var task: Task<Void, Never>?

    var doneCount: Int { items.filter { if case .done = $0.state { true } else { false } }.count }
    var failedCount: Int { items.filter { if case .failed = $0.state { true } else { false } }.count }
    var pendingCount: Int { items.count - doneCount }

    func add(_ urls: [URL]) {
        for url in urls where VideoFile.accepts(url) && !items.contains(where: { $0.url == url }) {
            items.append(Item(url: url))
        }
    }

    func remove(_ ids: Set<Item.ID>) {
        guard !isRunning else { return }
        items.removeAll { ids.contains($0.id) }
    }

    func clear() {
        guard !isRunning else { return }
        items.removeAll()
    }

    /// Renders everything that is not done yet.
    func start(effect: EffectMode, settings: EffectSettings, options: ExportOptions) {
        guard !isRunning, let directory = outputDirectory else { return }
        var options = options
        options.kind = .video
        let spec = effect.spec(settings, outputScale: options.scale)
        for i in items.indices { if case .failed = items[i].state { items[i].state = .waiting } }
        isRunning = true

        task = Task {
            for id in items.map(\.id) {
                guard !Task.isCancelled, let item = items.first(where: { $0.id == id }), item.state == .waiting else { continue }
                set(id, .rendering(0))
                let output = Exporter.freeURL(in: directory, base: item.url.deletingPathExtension().lastPathComponent,
                                              token: effect.fileToken, ext: options.fileExtension)
                do {
                    let info = try await MediaInfo.probe(item.url)
                    var itemOptions = options
                    if !info.hasAudio { itemOptions.audio = .none }
                    var job = Exporter.Job(input: item.url, output: output, spec: spec, options: itemOptions)
                    if settings.stabilize { job.steady = info }
                    try await Exporter.run(job) { progress in
                        let fraction = info.duration > 0 ? min(1, progress.time / info.duration) : 0
                        Task { @MainActor in self.advance(id, fraction) }
                    }
                    set(id, .done(output))
                } catch is CancellationError {
                    set(id, .waiting)
                } catch {
                    set(id, .failed(error.localizedDescription))
                }
            }
            isRunning = false
        }
    }

    func cancel() { task?.cancel() }

    private func set(_ id: Item.ID, _ state: Item.State) {
        if let i = items.firstIndex(where: { $0.id == id }) { items[i].state = state }
    }

    private func advance(_ id: Item.ID, _ fraction: Double) {
        if let i = items.firstIndex(where: { $0.id == id }), case .rendering = items[i].state {
            items[i].state = .rendering(fraction)
        }
    }
}
