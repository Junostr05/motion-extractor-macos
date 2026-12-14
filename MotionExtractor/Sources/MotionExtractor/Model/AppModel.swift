import SwiftUI
import AVFoundation

/// State of the main window: the loaded video, the look, the preview and the running export.
@MainActor @Observable
final class AppModel {
    enum ViewMode: String, CaseIterable, Identifiable {
        case effect, original, compare
        var id: String { rawValue }
    }

    enum PreviewState: Equatable {
        case none
        case rendering
        case ready
        case failed(String)
    }

    struct ExportProgress: Equatable {
        enum Phase: Equatable {
            case running
            case done
            case failed(String)
        }
        var name: String
        var output: URL
        var fraction: Double = 0
        var secondsLeft: Double?
        var phase: Phase = .running
    }

    // MARK: Video

    private(set) var input: URL?
    private(set) var info: MediaInfo?
    private(set) var isLoading = false
    var trimStart: Double = 0
    var trimEnd: Double = 0
    /// The moment previews, thumbnails and still images are taken from.
    var playhead: Double = 0 {
        didSet { if playhead != oldValue { refresh(); refreshThumbnails() } }
    }
    private(set) var filmstrip: [NSImage] = []
    private(set) var thumbnails: [EffectMode: NSImage] = [:]

    // MARK: Look

    var effect: EffectMode = .neutralGrey {
        didSet {
            guard effect != oldValue else { return }
            registerUndo(effect: oldValue, settings: settings, name: L("Effect"))
            defaults.set(effect.rawValue, forKey: Pref.effect)
            lookChanged()
        }
    }
    var settings = EffectSettings() {
        didSet {
            guard settings != oldValue else { return }
            registerUndo(effect: effect, settings: oldValue, name: L("Adjustment"))
            if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Pref.settings) }
            lookChanged()
        }
    }
    var exportOptions = ExportOptions() {
        didSet { persistExport() }
    }
    private(set) var presets: [Preset] = []

    // MARK: Preview

    var viewMode: ViewMode = .effect {
        didSet { if viewMode != oldValue { refresh() } }
    }
    private(set) var previewState: PreviewState = .none
    private(set) var previewURL: URL?
    /// True while the shown preview is the full-resolution one.
    private(set) var previewIsFullQuality = false
    private(set) var originalStill: NSImage?
    private(set) var compareBefore: NSImage?
    private(set) var compareAfter: NSImage?
    private(set) var originalPlayable = false

    // MARK: Export and sheets

    private(set) var export: ExportProgress?
    var showExportSheet = false
    var showBatch = false
    var showWelcome = false
    /// Where the guided tour is; nil while it is not running.
    private(set) var tourStep: TourStep?
    @ObservationIgnored private var tourTask: Task<Void, Never>?
    /// While on, pointing at a control explains it.
    var helpMode = false {
        didSet {
            if helpMode { showInspector = true } else { hoverTask?.cancel(); helpCard = nil }
        }
    }
    private(set) var helpCard: UUID?
    @ObservationIgnored private var hoverTask: Task<Void, Never>?
    var showLanguage = false
    @ObservationIgnored private var restarting = false
    var showInspector = true {
        didSet { defaults.set(showInspector, forKey: Pref.inspector) }
    }
    var alertMessage: String?

    let updates = UpdateCenter()
    let batch = BatchQueue()

    @ObservationIgnored weak var undoManager: UndoManager?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var lastUndo = Date.distantPast
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var thumbnailTask: Task<Void, Never>?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var exportTask: Task<Void, Never>?
    @ObservationIgnored private var steadyCache: (key: String, path: Stabilizer.Path)?
    @ObservationIgnored private var gpuFailed = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        effect = defaults.string(forKey: Pref.effect).flatMap(EffectMode.init) ?? .neutralGrey
        var loaded = Pref.loadSettings(defaults)
        Pref.adoptEdgeLines(&loaded, defaults)
        settings = loaded
        if let data = try? JSONEncoder().encode(loaded) { defaults.set(data, forKey: Pref.settings) }
        var options = ExportOptions()
        options.kind = defaults.string(forKey: Pref.exportKind).flatMap(ExportKind.init) ?? options.kind
        options.encoder = defaults.string(forKey: Pref.encoder).flatMap(Encoder.init) ?? options.encoder
        options.quality = defaults.string(forKey: Pref.quality).flatMap(Quality.init) ?? options.quality
        options.audio = defaults.string(forKey: Pref.audio).flatMap(AudioMode.init) ?? options.audio
        let scale = defaults.double(forKey: Pref.scale)
        options.scale = scale > 0 ? scale : 1
        options.fps = defaults.double(forKey: Pref.fps)
        exportOptions = options
        if let data = defaults.data(forKey: Pref.presets),
           let stored = try? JSONDecoder().decode([Preset].self, from: data) { presets = stored }
        showInspector = defaults.object(forKey: Pref.inspector) as? Bool ?? true
        // Language first; setup and tour follow once it is chosen.
        showLanguage = !defaults.bool(forKey: Pref.languageChosen)
        showWelcome = !showLanguage && needsSetup
    }

    var livePreview: Bool {
        get { access(keyPath: \.livePreview); return defaults.object(forKey: Pref.livePreview) as? Bool ?? true }
        set {
            withMutation(keyPath: \.livePreview) { defaults.set(newValue, forKey: Pref.livePreview) }
            refresh()
        }
    }

    var duration: Double { info?.duration ?? 0 }
    var isTrimmed: Bool { trimStart > 0.01 || (duration > 0 && trimEnd < duration - 0.05) }
    var isExporting: Bool { export?.phase == .running }
    var canExport: Bool { input != nil && info != nil && !isExporting }

    // MARK: - First start

    private var needsSetup: Bool {
        !defaults.bool(forKey: Pref.welcomed) || !updates.isFFmpegReady
            || defaults.integer(forKey: Pref.previewHeight) == 0
    }

    func chooseLanguage(_ language: AppLanguage) {
        language.store(in: defaults)
        defaults.set(true, forKey: Pref.languageChosen)
        restarting = language != AppLanguage.current
        showLanguage = false
        guard restarting else { return }
        Task {
            // The sheet has to be gone before the app can quit.
            try? await Task.sleep(for: .milliseconds(600))
            AppUpdate.relaunch()
        }
    }

    /// Runs when the language sheet has closed.
    func continueFirstStart() {
        guard !restarting else { return }
        if needsSetup { showWelcome = true } else { offerTour() }
    }

    // MARK: - Tour

    /// The bundled clip shown during the tour when no video is open, so there is something to point at.
    private static var sampleClip: URL? { Bundle.main.url(forResource: "sample", withExtension: "mp4") }

    var showTourPages: Bool {
        get { tourStep?.isPage == true }
        set { if !newValue, tourStep?.isPage == true { finishTour() } }
    }

    /// Shows the tour once: after installing, or after the first start following an update.
    func offerTour() {
        if !showWelcome, !showLanguage, !restarting, tourStep == nil,
           defaults.integer(forKey: Pref.tourSeen) < TourStep.version {
            startTour()
        }
    }

    /// The pointer entered or left something that can explain itself.
    func hoverHelp(_ id: UUID, inside: Bool) {
        guard helpMode, tourStep == nil else { return }
        hoverTask?.cancel()
        hoverTask = Task {
            if inside {
                // A short rest before opening, and time for the previous bubble to close.
                if helpCard != id { helpCard = nil }
                try? await Task.sleep(for: .milliseconds(250))
                if !Task.isCancelled { helpCard = id }
            } else {
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled, helpCard == id { helpCard = nil }
            }
        }
    }

    func dismissHelp(_ id: UUID) {
        if helpCard == id { helpCard = nil }
    }

    func startTour() {
        helpMode = false
        tourStep = .intro
    }

    /// Moves to another step; a short pause lets the previous bubble close first.
    func goToTourStep(_ step: TourStep) {
        guard let current = tourStep else { return }
        if current.isPage && step.isPage { tourStep = step; return }
        if !step.isPage { prepareForBubbles() }
        tourStep = nil
        tourTask?.cancel()
        tourTask = Task {
            try? await Task.sleep(for: .milliseconds(current.isPage ? 500 : 250))
            if !Task.isCancelled { tourStep = step }
        }
    }

    /// Makes sure everything the bubbles point at is on screen.
    private func prepareForBubbles() {
        showInspector = true
        viewMode = .effect
        if input == nil, !isLoading, updates.isFFmpegReady, let sample = Self.sampleClip { open(sample, remember: false) }
    }

    func finishTour() {
        tourTask?.cancel()
        defaults.set(TourStep.version, forKey: Pref.tourSeen)
        tourStep = nil
        if input != nil, input == Self.sampleClip { close() }
    }

    // MARK: - Loading

    func chooseInput() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = VideoFile.contentTypes
        panel.message = L("Choose a video")
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    /// Files dropped on the window or opened from Finder: one replaces the video, several go to the batch.
    func receive(_ urls: [URL]) {
        let videos = urls.filter(VideoFile.accepts).sorted { $0.lastPathComponent < $1.lastPathComponent }
        if videos.isEmpty {
            if !urls.isEmpty { alertMessage = L("That is not a video file.") }
        } else if videos.count == 1 && !showBatch {
            open(videos[0])
        } else {
            batch.add(videos)
            showBatch = true
        }
    }

    /// Offers to download FFmpeg whenever it is needed and missing.
    func requireFFmpeg() -> Bool {
        if updates.confirmFFmpeg() { return true }
        showWelcome = true
        return false
    }

    func open(_ url: URL, remember: Bool = true) {
        guard requireFFmpeg() else { return }
        loadTask?.cancel()
        isLoading = true
        loadTask = Task {
            do {
                let info = try await MediaInfo.probe(url)
                let playable = (try? await AVURLAsset(url: url).load(.isPlayable)) ?? false
                try Task.checkCancellation()
                reset()
                input = url
                self.info = info
                originalPlayable = playable
                trimEnd = info.duration
                playhead = info.duration * 0.25
                isLoading = false
                if remember { NSDocumentController.shared.noteNewRecentDocumentURL(url) }
                refresh()
                refreshThumbnails()
                await loadFilmstrip(url, info: info)
            } catch is CancellationError {
            } catch {
                isLoading = false
                alertMessage = error.localizedDescription
            }
        }
    }

    func close() {
        loadTask?.cancel()
        isLoading = false
        reset()
    }

    private func reset() {
        previewTask?.cancel()
        thumbnailTask?.cancel()
        Scratch.remove(previewURL)
        input = nil
        info = nil
        steadyCache = nil
        gpuFailed = false
        previewURL = nil
        previewState = .none
        thumbnails = [:]
        filmstrip = []
        originalStill = nil
        compareBefore = nil
        compareAfter = nil
        trimStart = 0
        trimEnd = 0
        playhead = 0
        if export?.phase != .running { export = nil }
    }

    private func loadFilmstrip(_ url: URL, info: MediaInfo) async {
        let count = 12
        for i in 0..<count {
            let time = info.duration * (Double(i) + 0.5) / Double(count)
            guard let image = await Stills.source(url, time: time, width: 160), input == url else { return }
            filmstrip.append(image)
        }
    }

    // MARK: - Preview and thumbnails

    private func lookChanged() {
        previewIsFullQuality = false
        refresh()
    }

    /// Re-renders what the canvas shows, after a short pause so dragging a slider stays smooth.
    func refresh(fullQuality: Bool = false) {
        previewTask?.cancel()
        guard let input, let info else { return }
        let mode = viewMode
        if !fullQuality, mode == .effect, !livePreview {
            previewState = previewURL == nil ? .none : .ready
            return
        }
        let effect = effect, settings = settings, time = playhead
        let width = fullQuality ? nil : PreviewQuality.width(shortSide: previewHeight,
                                                            sourceWidth: info.width, sourceHeight: info.height)
        let seconds = fullQuality ? 5 : previewSeconds

        previewTask = Task {
            try? await Task.sleep(for: .milliseconds(fullQuality ? 0 : 350))
            if Task.isCancelled { return }
            previewState = .rendering
            switch mode {
            case .original:
                if !originalPlayable {
                    let image = await Stills.source(input, time: time, width: min(info.width, 1280))
                    if Task.isCancelled { return }
                    originalStill = image
                }
                previewState = .ready
            case .compare:
                let still = settings
                let size = min(info.width, 1280)
                async let before = Stills.source(input, time: time, width: size)
                async let after = Stills.effect(input, spec: effect.spec(still, previewWidth: size), time: time,
                                                fps: info.fps, lead: still.windowFrames)
                let images = await (before, after)
                if Task.isCancelled { return }
                compareBefore = images.0
                compareAfter = images.1
                previewState = images.1 == nil ? .failed(L("The comparison could not be rendered.")) : .ready
            case .effect:
                await renderPreview(input, info: info, effect: effect, settings: settings, width: width,
                                    start: time, seconds: seconds, fullQuality: fullQuality)
            }
        }
    }

    private func renderPreview(_ input: URL, info: MediaInfo, effect: EffectMode, settings: EffectSettings,
                               width: Int?, start: Double, seconds: Double, fullQuality: Bool) async {
        let output = Scratch.file("mp4")
        let commands = Scratch.file("cmd")
        defer { Scratch.remove(commands) }
        var options = ExportOptions()
        options.quality = fullQuality ? .standard : .small
        options.encoder = .hardwareH264   // Apple's Media Engine: the fastest way to write the preview
        options.audio = .none
        // A playhead at the very end still previews the last seconds.
        let begin = info.duration > 0 ? min(start, max(0, info.duration - min(seconds, info.duration))) : start
        let size = width.map { (width: $0, height: max(2, info.height * $0 / max(info.width, 1) / 2 * 2)) }
        do {
            var prefix = ""
            if settings.stabilize {
                let path = try await steadyPath(input, start: begin, duration: seconds, info: info)
                prefix = try Stabilizer.filter(path, width: size?.width ?? info.width,
                                               height: size?.height ?? info.height, commandFile: commands)
            }
            func render(_ spec: EffectMode.FilterSpec, _ decoding: Arguments.Decoding) async throws {
                try await FFmpeg.run(Arguments.video(input: input, output: output, spec: spec, options: options,
                                                     start: begin, duration: seconds, decoding: decoding))
            }
            var done = false
            // Fastest: the Media Engine decodes and the GPU shrinks the picture.
            if let size, info.isPlain, updates.ffmpeg?.scalesOnGPU == true, !gpuFailed {
                let spec = effect.spec(settings, prefix: prefix)
                    .prefixed("scale_vt=w=\(size.width):h=\(size.height),hwdownload,format=nv12,")
                do {
                    try await render(spec, .gpu)
                    done = true
                } catch is FFmpeg.Failure {
                    gpuFailed = true
                }
            }
            if !done {
                // FFmpeg falls back to decoding in software for formats the Media Engine lacks.
                try await render(effect.spec(settings, previewWidth: size?.width, prefix: prefix), .hardware)
            }
            try Task.checkCancellation()
            let old = previewURL
            previewURL = output
            previewIsFullQuality = fullQuality
            previewState = .ready
            Scratch.remove(old)
        } catch is CancellationError {
            Scratch.remove(output)
        } catch {
            Scratch.remove(output)
            previewState = .failed(error.localizedDescription)
        }
    }

    /// Following the camera takes a moment, so the last segment's result is kept.
    private func steadyPath(_ input: URL, start: Double, duration: Double, info: MediaInfo) async throws -> Stabilizer.Path {
        let key = "\(input.path)|\(start)|\(duration)"
        if let cache = steadyCache, cache.key == key { return cache.path }
        let path = try await Stabilizer.analyse(input, start: start, duration: duration, info: info)
        steadyCache = (key, path)
        return path
    }

    var previewHeight: Int {
        let v = defaults.integer(forKey: Pref.previewHeight)
        return v > 0 ? v : PreviewQuality.recommended
    }
    var previewSeconds: Double {
        let v = defaults.double(forKey: Pref.previewSeconds)
        return v > 0 ? v : 3
    }

    private func refreshThumbnails() {
        thumbnailTask?.cancel()
        guard let input, let info else { return }
        let time = playhead
        thumbnailTask = Task {
            try? await Task.sleep(for: .milliseconds(450))
            // The preview comes first; thumbnails must not slow it down.
            while previewState == .rendering, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
            if Task.isCancelled { return }
            await withTaskGroup(of: (EffectMode, NSImage?).self) { group in
                for effect in EffectMode.allCases {
                    group.addTask {
                        // Exaggerated so that movement is still readable at thumbnail size.
                        var settings = EffectSettings.default
                        settings.frameShift = 6
                        settings.motionGain = 2
                        let spec = effect.spec(settings, previewWidth: 192)
                        return (effect, await Stills.effect(input, spec: spec, time: time, fps: info.fps, lead: settings.windowFrames))
                    }
                }
                for await (effect, image) in group where !Task.isCancelled {
                    if let image { thumbnails[effect] = image }
                }
            }
        }
    }

    // MARK: - Trim

    func setTrimStart(_ value: Double) {
        trimStart = max(0, min(value, trimEnd - minimumTrim))
        playhead = trimStart
    }

    func setTrimEnd(_ value: Double) {
        trimEnd = min(duration, max(value, trimStart + minimumTrim))
    }

    func resetTrim() {
        trimStart = 0
        trimEnd = duration
    }

    private var minimumTrim: Double { min(0.2, duration) }

    // MARK: - Export

    func suggestedName(_ kind: ExportKind) -> String {
        guard let input else { return "" }
        var options = exportOptions
        options.kind = kind
        return "\(input.deletingPathExtension().lastPathComponent)-\(effect.fileToken).\(options.fileExtension)"
    }

    /// Asks where to save, then renders.
    func chooseDestinationAndExport(_ options: ExportOptions) {
        guard canExport, requireFFmpeg() else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName(options.kind)
        // Start where the last export went, otherwise next to the source video.
        panel.directoryURL = defaults.string(forKey: Pref.exportDirectory)
            .flatMap { FileManager.default.fileExists(atPath: $0) ? URL(fileURLWithPath: $0) : nil }
            ?? input?.deletingLastPathComponent()
        if let type = UTType(filenameExtension: options.fileExtension) { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        defaults.set(url.deletingLastPathComponent().path, forKey: Pref.exportDirectory)
        start(options, to: url)
    }

    func start(_ options: ExportOptions, to output: URL) {
        guard let input, let info, !isExporting else { return }
        var options = options
        if !info.hasAudio { options.audio = .none }
        // ffmpeg cannot copy every audio format into mp4; ProRes .mov takes them all.
        let kind = options.kind
        let spec = effect.spec(settings, outputScale: options.scale)
        let length = isTrimmed ? trimEnd - trimStart : info.duration
        let total = kind == .gif ? min(6, length) : length
        let job = Exporter.Job(input: input, output: output, spec: spec, options: options,
                               start: trimStart, duration: isTrimmed ? length : nil,
                               time: playhead, sourceFPS: info.fps, windowFrames: settings.windowFrames,
                               steady: settings.stabilize ? info : nil)

        previewTask?.cancel()
        if previewState == .rendering { previewState = previewURL == nil ? .none : .ready }
        export = ExportProgress(name: output.lastPathComponent, output: output)
        let began = Date.now
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
                                                             reason: "Exporting video")
        exportTask = Task { [weak self] in
            guard let self else { return }
            defer { ProcessInfo.processInfo.endActivity(activity) }
            do {
                try await Exporter.run(job) { progress in
                    guard total > 0, kind != .image else { return }
                    let fraction = min(1, progress.time / total)
                    let elapsed = Date.now.timeIntervalSince(began)
                    let left = fraction > 0.03 ? elapsed / fraction * (1 - fraction) : nil
                    Task { @MainActor in
                        guard self.export?.phase == .running else { return }
                        self.export?.fraction = fraction
                        self.export?.secondsLeft = left
                    }
                }
                export?.fraction = 1
                export?.phase = .done
                NSApplication.shared.requestUserAttention(.informationalRequest)
            } catch is CancellationError {
                export = nil
            } catch {
                export?.phase = .failed(error.localizedDescription)
            }
        }
    }

    func cancelExport() { exportTask?.cancel() }
    func dismissExport() { if !isExporting { export = nil } }

    func commandLine(for options: ExportOptions) -> String {
        guard let input, let info else { return "" }
        var options = options
        if !info.hasAudio { options.audio = .none }
        let output = input.deletingLastPathComponent().appending(path: suggestedName(options.kind))
        let job = Exporter.Job(input: input, output: output, spec: effect.spec(settings, outputScale: options.scale),
                               options: options, start: trimStart, duration: isTrimmed ? trimEnd - trimStart : nil,
                               time: playhead, sourceFPS: info.fps, windowFrames: settings.windowFrames)
        return Arguments.commandLine(FFmpegTool.executableURL, Exporter.arguments(job, output: output))
    }

    // MARK: - Presets and reset

    func savePreset(named name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let preset = Preset(name: name, effect: effect.rawValue, settings: settings)
        if let i = presets.firstIndex(where: { $0.name == name }) { presets[i] = preset } else { presets.append(preset) }
        persistPresets()
    }

    func apply(_ preset: Preset) {
        undoManager?.beginUndoGrouping()
        lastUndo = .distantPast
        if let mode = EffectMode(rawValue: preset.effect) { effect = mode }
        lastUndo = .distantPast
        settings = preset.settings
        undoManager?.endUndoGrouping()
        undoManager?.setActionName(L("Preset"))
    }

    func isActive(_ preset: Preset) -> Bool { preset.effect == effect.rawValue && preset.settings == settings }

    func delete(_ preset: Preset) {
        presets.removeAll { $0.id == preset.id }
        persistPresets()
    }

    func resetAdjustments() { settings = .default }

    private func persistPresets() {
        if let data = try? JSONEncoder().encode(presets) { defaults.set(data, forKey: Pref.presets) }
    }

    private func persistExport() {
        let o = exportOptions
        defaults.set(o.kind.rawValue, forKey: Pref.exportKind)
        defaults.set(o.encoder.rawValue, forKey: Pref.encoder)
        defaults.set(o.quality.rawValue, forKey: Pref.quality)
        defaults.set(o.audio.rawValue, forKey: Pref.audio)
        defaults.set(o.scale, forKey: Pref.scale)
        defaults.set(o.fps, forKey: Pref.fps)
    }

    /// One undo step per gesture: changes in quick succession belong together.
    private func registerUndo(effect oldEffect: EffectMode, settings oldSettings: EffectSettings, name: String) {
        guard let undoManager else { return }
        let replaying = undoManager.isUndoing || undoManager.isRedoing
        if !replaying, Date.now.timeIntervalSince(lastUndo) < 0.6 { lastUndo = .now; return }
        lastUndo = replaying ? .distantPast : .now
        undoManager.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                model.effect = oldEffect
                model.settings = oldSettings
            }
        }
        undoManager.setActionName(name)
    }

    func quit() {
        previewTask?.cancel()
        thumbnailTask?.cancel()
        exportTask?.cancel()
        batch.cancel()
        Scratch.removeAll()
    }
}
