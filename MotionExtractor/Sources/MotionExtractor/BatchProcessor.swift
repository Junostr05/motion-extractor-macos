import Foundation

/// One queued file in a batch job.
struct BatchItem: Identifiable {
    enum Status { case queued, processing, done, failed }
    let id = UUID()
    let url: URL
    var status: Status = .queued
    var output: URL?
}

/// Runs a queue of input files through the *current* effect/encoder/quality/audio settings,
/// one after another. Reuses the same `EffectMode.filterSpec` + `FFmpegRunner` pipeline as the
/// main single-file path.
@MainActor
final class BatchProcessor: ObservableObject {
    @Published var items: [BatchItem] = []
    @Published var outputDir: URL?
    @Published var isRunning = false
    @Published var currentIndex: Int?

    private var runner: FFmpegRunner?
    private var task: Task<Void, Never>?

    func add(_ urls: [URL]) {
        for url in urls where !items.contains(where: { $0.url == url }) {
            items.append(BatchItem(url: url))
        }
    }

    func remove(_ item: BatchItem) { items.removeAll { $0.id == item.id } }
    func clearAll() { guard !isRunning else { return }; items.removeAll() }

    var canStart: Bool { !isRunning && outputDir != nil && !items.isEmpty }

    func start(using model: ProcessingViewModel) {
        guard canStart, let dir = outputDir else { return }

        // Snapshot the current settings at start.
        var opts = model.effectOptions
        opts.outputScale = model.prefOutputScale
        let spec = model.effect.filterSpec(frames: model.framesCount, options: opts)
            .stabilized(model.stabilize, strength: model.deshakeStrength)
        let encoder = model.encoder
        let quality = model.quality
        let audio = model.audioMode
        let fps: Double? = model.prefFPS > 0 ? model.prefFPS : nil
        let token = model.effect.fileToken
        let ext = model.encoder.fileExtension

        isRunning = true
        for i in items.indices { items[i].status = .queued; items[i].output = nil }

        task = Task { [weak self] in
            guard let self else { return }
            for idx in self.items.indices {
                if Task.isCancelled { break }
                self.currentIndex = idx
                self.items[idx].status = .processing
                let input = self.items[idx].url
                let out = dir.appendingPathComponent(
                    "\(input.deletingPathExtension().lastPathComponent)-\(token).\(ext)")
                self.items[idx].output = out

                let runner = FFmpegRunner()
                self.runner = runner
                do {
                    try await runner.run(input: input, output: out, spec: spec,
                                         encoder: encoder, quality: quality, audio: audio,
                                         fps: fps, totalFrames: nil, onProgress: { _ in })
                    self.items[idx].status = .done
                } catch {
                    self.items[idx].status = .failed
                }
            }
            self.currentIndex = nil
            self.runner = nil
            self.isRunning = false
        }
    }

    func cancel() {
        runner?.cancel()
        task?.cancel()
        isRunning = false
        currentIndex = nil
    }
}
