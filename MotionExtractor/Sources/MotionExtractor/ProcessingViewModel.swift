import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Owns all UI state and orchestrates probing + ffmpeg execution.
@MainActor
final class ProcessingViewModel: ObservableObject {
    // Inputs
    @Published var inputURL: URL?
    @Published var outputURL: URL?
    /// The literal temporal shift in frames (1 = adjacent frames). The `tmix` window passed
    /// to ffmpeg is `framesCount` = shift + 1.
    @Published var frameShift: Double = 2 { didSet { persist(); scheduleAutoPreview() } }
    @Published var effect: EffectMode = .neutralGrey { didSet { persist(); scheduleAutoPreview() } }
    @Published var quality: Quality = .standard { didSet { persist() } }
    @Published var encoder: Encoder = .softwareH264 { didSet { encoderChanged(); persist() } }
    @Published var audioMode: AudioMode = .aac { didSet { persist() } }
    @Published var stabilize: Bool = false { didSet { persist(); scheduleAutoPreview() } }

    // Effect parameters
    @Published var blurSigma: Double = 5 { didSet { persist(); scheduleAutoPreview() } }
    @Published var blurSteps: Double = 6 { didSet { persist(); scheduleAutoPreview() } }
    @Published var overlayOpacity: Double = 1 { didSet { persist(); scheduleAutoPreview() } }
    @Published var decay: Double = 0.95 { didSet { persist(); scheduleAutoPreview() } }
    @Published var accumulate: Bool = false { didSet { persist(); scheduleAutoPreview() } }
    @Published var heatmapPalette: HeatmapPalette = .turbo { didSet { persist(); scheduleAutoPreview() } }
    @Published var edgeMode: EdgeMode = .colormix { didSet { persist(); scheduleAutoPreview() } }
    @Published var blendMode: BlendMode = .difference { didSet { persist(); scheduleAutoPreview() } }

    // Composition tuners (Advanced)
    @Published var motionGain: Double = 1 { didSet { persist(); scheduleAutoPreview() } }
    @Published var noiseFloor: Double = 0 { didSet { persist(); scheduleAutoPreview() } }
    @Published var gamma: Double = 1 { didSet { persist(); scheduleAutoPreview() } }
    @Published var contrast: Double = 1 { didSet { persist(); scheduleAutoPreview() } }
    @Published var saturation: Double = 1 { didSet { persist(); scheduleAutoPreview() } }
    @Published var tintHue: Double = 0 { didSet { persist(); scheduleAutoPreview() } }
    @Published var denoise: Double = 0 { didSet { persist(); scheduleAutoPreview() } }
    @Published var edgeLow: Double = 0.078 { didSet { persist(); scheduleAutoPreview() } }
    @Published var edgeHigh: Double = 0.196 { didSet { persist(); scheduleAutoPreview() } }
    @Published var paletteInvert: Bool = false { didSet { persist(); scheduleAutoPreview() } }
    @Published var deshakeStrength: Double = 16 { didSet { persist(); scheduleAutoPreview() } }
    @Published var backgroundMix: Double = 0 { didSet { persist(); scheduleAutoPreview() } }

    // Trim (seconds). trimEnd == probedDuration means "to end".
    @Published var trimStart: Double = 0 { didSet { scheduleAutoPreview() } }
    @Published var trimEnd: Double = 0
    @Published private(set) var probedDuration: Double = 0
    private var probedFps: Double = 0

    /// Timestamp (seconds) the live preview and effect thumbnails sample from.
    @Published var previewTime: Double = 0 { didSet { scheduleThumbnails(); scheduleAutoPreview() } }

    // Saved presets (effect + parameters).
    @Published var presets: [Preset] = []

    // Run state
    @Published var isRunning = false
    @Published var isPreviewRun = false
    @Published var progress: Double = 0            // 0...1
    @Published var isIndeterminate = false
    @Published var statusText = ""
    @Published var finished = false

    // Result available to the embedded player (full render or any preview).
    @Published var resultURL: URL?
    /// True while the latest result is a low-res live preview (so the player can loop it).
    @Published var resultIsPreview = false

    // Live auto-preview
    @Published var autoPreviewEnabled = true {
        didSet { autoPreviewEnabled ? scheduleAutoPreview() : cancelAutoPreview() }
    }
    @Published var isPreviewing = false

    // Before/after compare (still-image wipe of the current preview frame).
    @Published var compareMode = false {
        didSet {
            if compareMode { cancelAutoPreview(); scheduleCompare() }
            else { compareBefore = nil; compareAfter = nil; compareTask?.cancel(); scheduleAutoPreview() }
        }
    }
    @Published var compareBefore: NSImage?
    @Published var compareAfter: NSImage?

    // Effect-gallery thumbnails (one low-res frame per effect for the current input).
    @Published var thumbnails: [EffectMode: NSImage] = [:]

    // Errors
    @Published var errorMessage: String?
    @Published var showError = false

    // Batch sheet presentation
    @Published var showBatch = false

    private var runner: FFmpegRunner?
    private var runTask: Task<Void, Never>?
    private var previewRunner: FFmpegRunner?
    private var previewTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private var thumbnailTask: Task<Void, Never>?
    private var thumbnailDebounce: Task<Void, Never>?
    private var compareTask: Task<Void, Never>?
    private var compareDebounce: Task<Void, Never>?
    private var lastAutoPreviewURL: URL?
    private var loading = false

    // App preferences (Settings window ⌘,), read live from UserDefaults.
    private var previewWidth: Int { let v = UserDefaults.standard.integer(forKey: "pref.previewWidth"); return v > 0 ? v : 480 }
    private var previewSeconds: Double { let v = UserDefaults.standard.double(forKey: "pref.previewSeconds"); return v > 0 ? v : 3 }
    private var debounceNanos: UInt64 { let ms = UserDefaults.standard.double(forKey: "pref.debounceMs"); return UInt64((ms > 0 ? ms : 700) * 1_000_000) }
    var prefOutputScale: Double { let v = UserDefaults.standard.double(forKey: "pref.outputScale"); return v > 0 ? v : 1 }
    var prefFPS: Double { UserDefaults.standard.double(forKey: "pref.fps") }  // 0 = keep source

    init() { loadSettings() }

    /// The displayed frame-shift value (1...59).
    var frameShiftInt: Int { max(1, min(59, Int(frameShift.rounded()))) }
    /// The tmix window size handed to ffmpeg (shift + 1, so a shift of 1 → frames=2).
    var framesCount: Int { frameShiftInt + 1 }
    var blurStepsInt: Int { max(1, min(6, Int(blurSteps.rounded()))) }  // gblur steps range: 1...6

    var canProcess: Bool { inputURL != nil && outputURL != nil && !isRunning }

    var hasTrim: Bool { probedDuration > 0 }
    var supportsOpacity: Bool { effect.hasBlendNode }
    var supportsBlur: Bool { effect.usesBlur }
    var supportsFrameShift: Bool { effect.usesFrameShift }
    var supportsDecay: Bool { effect.usesDecay }

    /// Resets all composition tuners to their neutral (no-op) defaults.
    func resetComposition() {
        motionGain = 1; noiseFloor = 0; gamma = 1; contrast = 1; saturation = 1
        tintHue = 0; denoise = 0; edgeLow = 0.078; edgeHigh = 0.196
        paletteInvert = false; deshakeStrength = 16; backgroundMix = 0
    }

    var effectOptions: EffectOptions {
        EffectOptions(blurSigma: blurSigma,
                      blurSteps: blurStepsInt,
                      overlayOpacity: overlayOpacity,
                      decay: decay,
                      accumulate: accumulate,
                      heatmapPalette: heatmapPalette,
                      edgeMode: edgeMode,
                      blendMode: blendMode,
                      motionGain: motionGain,
                      noiseFloor: noiseFloor,
                      gamma: gamma,
                      contrast: contrast,
                      saturation: saturation,
                      tintHue: tintHue,
                      denoise: denoise,
                      edgeLow: edgeLow,
                      edgeHigh: edgeHigh,
                      paletteInvert: paletteInvert,
                      deshakeStrength: deshakeStrength,
                      backgroundMix: backgroundMix)
    }

    /// Duration to encode, or nil when the full clip is selected.
    private var activeDuration: Double? {
        guard probedDuration > 0 else { return nil }
        let span = max(0, trimEnd - trimStart)
        // If the whole clip is selected, omit -t entirely.
        if trimStart <= 0.001, abs(trimEnd - probedDuration) < 0.05 { return nil }
        return span > 0 ? span : nil
    }

    /// Live preview of the exact ffmpeg command that will run.
    var commandPreview: String {
        guard let input = inputURL, let output = outputURL else {
            return "Select an input and output file to preview the ffmpeg command."
        }
        let spec = effect.filterSpec(frames: framesCount, options: effectOptions).stabilized(stabilize, strength: deshakeStrength)
        return FFmpegRunner.commandPreview(
            ffmpeg: FFmpegLocator.ffmpegURL,
            input: input,
            output: output,
            spec: spec,
            encoder: encoder,
            quality: quality,
            audio: audioMode,
            trimStart: trimStart,
            duration: activeDuration
        )
    }

    // MARK: - File selection

    func pickInput() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie, .video]
        panel.message = "Choose a video to process"
        if panel.runModal() == .OK, let url = panel.url {
            acceptInput(url)
        }
    }

    /// Validates and accepts an input URL (used by the picker and by drag-and-drop).
    @discardableResult
    func acceptInput(_ url: URL) -> Bool {
        guard isVideoFile(url) else { return false }
        inputURL = url
        finished = false
        resultURL = nil
        thumbnails = [:]
        if outputURL == nil || !FileManager.default.fileExists(atPath: outputURL!.deletingLastPathComponent().path) {
            outputURL = defaultOutputURL(for: url)
        }
        Task { await probeInput(url) }
        return true
    }

    private func isVideoFile(_ url: URL) -> Bool {
        if let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType {
            return type.conforms(to: .movie) || type.conforms(to: .video)
        }
        let ext = url.pathExtension.lowercased()
        return ["mp4", "mov", "m4v", "avi", "mkv", "webm", "mpg", "mpeg", "wmv", "flv"].contains(ext)
    }

    private func probeInput(_ url: URL) async {
        let info = await VideoProbe.probe(url)
        probedDuration = info.duration ?? 0
        probedFps = info.fps ?? 0
        trimStart = 0
        trimEnd = probedDuration
        previewTime = probedDuration > 0 ? probedDuration * 0.4 : 0
        generateThumbnails(for: url)
        scheduleAutoPreview()
    }

    // MARK: - Effect-gallery thumbnails

    /// Debounced thumbnail regeneration (used when the preview scrubber moves).
    private func scheduleThumbnails() {
        guard !loading, let url = inputURL else { return }
        thumbnailDebounce?.cancel()
        thumbnailDebounce = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            if Task.isCancelled { return }
            self?.generateThumbnails(for: url)
        }
    }

    private func generateThumbnails(for input: URL) {
        thumbnailTask?.cancel()
        let time = previewTime
        let fps = probedFps
        thumbnailTask = Task {
            await ThumbnailGenerator.generate(input: input, at: time, fps: fps, width: 160) { [weak self] effect, data in
                Task { @MainActor in
                    guard let self, self.inputURL == input else { return }
                    if let image = NSImage(data: data) { self.thumbnails[effect] = image }
                }
            }
        }
    }

    // MARK: - Presets

    func savePreset(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let preset = Preset(name: trimmed,
                            effect: effect.rawValue,
                            frameShift: frameShift,
                            overlayOpacity: overlayOpacity,
                            blurSigma: blurSigma,
                            blurSteps: blurSteps,
                            decay: decay,
                            heatmapPalette: heatmapPalette.rawValue,
                            edgeMode: edgeMode.rawValue,
                            blendMode: blendMode.rawValue,
                            motionGain: motionGain, noiseFloor: noiseFloor, gamma: gamma,
                            contrast: contrast, saturation: saturation, tintHue: tintHue,
                            denoise: denoise, paletteInvert: paletteInvert)
        // Replace an existing preset with the same name, else append.
        if let idx = presets.firstIndex(where: { $0.name == trimmed }) {
            presets[idx] = preset
        } else {
            presets.append(preset)
        }
        savePresets()
    }

    func applyPreset(_ preset: Preset) {
        if let e = EffectMode(rawValue: preset.effect) { effect = e }
        frameShift = preset.frameShift
        overlayOpacity = preset.overlayOpacity
        blurSigma = preset.blurSigma
        blurSteps = preset.blurSteps
        decay = preset.decay
        if let p = HeatmapPalette(rawValue: preset.heatmapPalette) { heatmapPalette = p }
        if let m = EdgeMode(rawValue: preset.edgeMode) { edgeMode = m }
        if let m = BlendMode(rawValue: preset.blendMode) { blendMode = m }
        if let v = preset.motionGain { motionGain = v }
        if let v = preset.noiseFloor { noiseFloor = v }
        if let v = preset.gamma { gamma = v }
        if let v = preset.contrast { contrast = v }
        if let v = preset.saturation { saturation = v }
        if let v = preset.tintHue { tintHue = v }
        if let v = preset.denoise { denoise = v }
        if let v = preset.paletteInvert { paletteInvert = v }
    }

    func deletePreset(_ preset: Preset) {
        presets.removeAll { $0.id == preset.id }
        savePresets()
    }

    private func loadPresets() {
        guard let data = UserDefaults.standard.data(forKey: Key.presets),
              let decoded = try? JSONDecoder().decode([Preset].self, from: data) else { return }
        presets = decoded
    }

    private func savePresets() {
        if let data = try? JSONEncoder().encode(presets) {
            UserDefaults.standard.set(data, forKey: Key.presets)
        }
    }

    // MARK: - Cleanup (called on app termination)

    func cleanupOnQuit() {
        cancel()
        cancelAutoPreview()
        thumbnailTask?.cancel()
        compareTask?.cancel()
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory
        if let items = try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) {
            for url in items where url.lastPathComponent.hasPrefix("motion-") {
                try? fm.removeItem(at: url)
            }
        }
    }

    // MARK: - Live auto-preview

    /// Debounced trigger — schedules a low-res preview render after a short idle period.
    func scheduleAutoPreview() {
        guard !loading, inputURL != nil, !isRunning else { return }
        if compareMode { scheduleCompare(); return }   // compare mode owns the canvas
        guard autoPreviewEnabled else { return }
        debounceTask?.cancel()
        let delay = debounceNanos
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            if Task.isCancelled { return }
            await self?.runAutoPreview()
        }
    }

    func cancelAutoPreview() {
        debounceTask?.cancel()
        previewTask?.cancel()
        previewRunner?.cancel()
        isPreviewing = false
    }

    // MARK: - Before/after compare

    private func scheduleCompare() {
        guard !loading, compareMode, let url = inputURL, !isRunning else { return }
        compareDebounce?.cancel()
        compareDebounce = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            if Task.isCancelled { return }
            await self?.generateCompareStills(url)
        }
    }

    private func generateCompareStills(_ input: URL) async {
        compareTask?.cancel()
        let t = previewTime
        let width = 640
        // "After" uses the effect (no deshake — pointless on a single frame); "before" is the raw frame.
        let spec = effect.filterSpec(frames: framesCount, options: effectOptions).scaled(width: width)
        let beforeTmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("motion-cmpB-\(UInt32.random(in: 1...9_999_999)).png")
        let afterTmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("motion-cmpA-\(UInt32.random(in: 1...9_999_999)).png")

        var beforeArgs = ["-hide_banner", "-loglevel", "error", "-nostdin", "-y"]
        if t > 0.05 { beforeArgs += ["-ss", ffmpegNumber(t)] }
        beforeArgs += ["-i", input.path, "-vf", "scale=\(width):-2", "-frames:v", "1", beforeTmp.path]

        // Warm up temporal effects with a run-up of frames so the frame isn't blank/black.
        let afterArgs = FFmpegRunner.stillArgs(input: input, output: afterTmp, spec: spec,
                                               time: t, fps: probedFps, framesLead: framesCount)

        compareTask = Task {
            try? await FFmpegRunner.runRaw(beforeArgs)
            try? await FFmpegRunner.runRaw(afterArgs)
            let bData = try? Data(contentsOf: beforeTmp)
            let aData = try? Data(contentsOf: afterTmp)
            try? FileManager.default.removeItem(at: beforeTmp)
            try? FileManager.default.removeItem(at: afterTmp)
            await MainActor.run { [weak self] in
                guard let self, self.inputURL == input, self.compareMode else { return }
                if let bData { self.compareBefore = NSImage(data: bData) }
                if let aData { self.compareAfter = NSImage(data: aData) }
            }
        }
    }

    private func runAutoPreview() async {
        guard let input = inputURL, autoPreviewEnabled, !isRunning else { return }
        previewRunner?.cancel()
        previewTask?.cancel()

        let spec = effect.filterSpec(frames: framesCount, options: effectOptions)
            .scaled(width: previewWidth).stabilized(stabilize, strength: deshakeStrength)
        let start = previewTime   // preview samples from the scrubber position
        let dur: Double
        if probedDuration > 0 {
            dur = max(0.2, min(previewSeconds, probedDuration - start))
        } else {
            dur = previewSeconds
        }

        let out = FileManager.default.temporaryDirectory
            .appendingPathComponent("motion-livepreview-\(UInt32.random(in: 1...9_999_999)).mp4")

        let runner = FFmpegRunner()
        previewRunner = runner
        isPreviewing = true

        previewTask = Task { [weak self] in
            do {
                try await runner.run(input: input, output: out, spec: spec,
                                     encoder: .softwareH264, quality: .small, audio: .none,
                                     trimStart: start, duration: dur,
                                     totalFrames: nil, onProgress: { _ in })
                await MainActor.run { self?.finishAutoPreview(out) }
            } catch {
                await MainActor.run { self?.isPreviewing = false }
            }
        }
    }

    private func finishAutoPreview(_ url: URL) {
        isPreviewing = false
        // Clean up the previous preview temp file.
        if let old = lastAutoPreviewURL, old != url { try? FileManager.default.removeItem(at: old) }
        lastAutoPreviewURL = url
        resultURL = url
        resultIsPreview = true
    }

    func pickOutput() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie]
        panel.canCreateDirectories = true
        panel.message = "Choose where to save the rendered video"
        if let suggested = outputURL ?? inputURL.map(defaultOutputURL(for:)) {
            panel.directoryURL = suggested.deletingLastPathComponent()
            panel.nameFieldStringValue = suggested.lastPathComponent
        } else {
            panel.nameFieldStringValue = "motion-output.\(encoder.fileExtension)"
        }
        if panel.runModal() == .OK, let url = panel.url {
            outputURL = url
            finished = false
            persist()
        }
    }

    private func defaultOutputURL(for input: URL) -> URL {
        let base = input.deletingPathExtension().lastPathComponent
        let dir = lastOutputDirectory ?? input.deletingLastPathComponent()
        let name = "\(base)-\(effect.fileToken).\(encoder.fileExtension)"
        return dir.appendingPathComponent(name)
    }

    /// When the encoder changes, keep the output extension consistent (mp4 vs mov).
    private func encoderChanged() {
        guard let url = outputURL else { return }
        let newExt = encoder.fileExtension
        if url.pathExtension.lowercased() != newExt {
            outputURL = url.deletingPathExtension().appendingPathExtension(newExt)
        }
    }

    func revealOutputInFinder() {
        guard let url = outputURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - Export (still frame / GIF)

    @Published var isExporting = false

    /// Exports a single processed frame (at the preview scrubber position) as a PNG.
    func exportFrame() {
        guard let input = inputURL, !isExporting else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "\(input.deletingPathExtension().lastPathComponent)-\(effect.fileToken).png"
        guard panel.runModal() == .OK, let out = panel.url else { return }

        let spec = effect.filterSpec(frames: framesCount, options: effectOptions).stabilized(stabilize, strength: deshakeStrength)
        let args = FFmpegRunner.stillArgs(input: input, output: out, spec: spec,
                                          time: previewTime, fps: probedFps, framesLead: framesCount)
        runExport(args, success: "Saved frame → \(out.lastPathComponent)", reveal: out)
    }

    /// Exports a short animated GIF of the effect (capped at 6s) using a two-pass palette.
    func exportGIF() {
        guard let input = inputURL, !isExporting else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.gif]
        panel.nameFieldStringValue = "\(input.deletingPathExtension().lastPathComponent)-\(effect.fileToken).gif"
        guard panel.runModal() == .OK, let out = panel.url else { return }

        let spec = effect.filterSpec(frames: framesCount, options: effectOptions).stabilized(stabilize, strength: deshakeStrength)
        let start = trimStart
        let dur = min(6.0, activeDuration ?? (probedDuration > 0 ? probedDuration : 6.0))
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("motion-gifsrc-\(UInt32.random(in: 1...9_999_999)).mp4")
        let mp4Args = FFmpegRunner.arguments(input: input, output: tmp, spec: spec,
                                             encoder: .softwareH264, quality: .standard, audio: .none,
                                             trimStart: start, duration: dur)
        let gifArgs = ["-hide_banner", "-loglevel", "error", "-y", "-i", tmp.path,
                       "-vf", "fps=15,scale=640:-1:flags=lanczos,split[a][b];[b]palettegen[p];[a][p]paletteuse",
                       out.path]

        isExporting = true
        statusText = "Exporting GIF…"
        Task { [weak self] in
            do {
                try await FFmpegRunner.runRaw(mp4Args)
                try await FFmpegRunner.runRaw(gifArgs)
                try? FileManager.default.removeItem(at: tmp)
                await MainActor.run {
                    self?.isExporting = false
                    self?.statusText = "Saved GIF → \(out.lastPathComponent)"
                    NSWorkspace.shared.activateFileViewerSelecting([out])
                }
            } catch {
                try? FileManager.default.removeItem(at: tmp)
                await MainActor.run { self?.exportFailed(error) }
            }
        }
    }

    private func runExport(_ args: [String], success: String, reveal: URL) {
        isExporting = true
        statusText = "Exporting…"
        Task { [weak self] in
            do {
                try await FFmpegRunner.runRaw(args)
                await MainActor.run {
                    self?.isExporting = false
                    self?.statusText = success
                    NSWorkspace.shared.activateFileViewerSelecting([reveal])
                }
            } catch {
                await MainActor.run { self?.exportFailed(error) }
            }
        }
    }

    private func exportFailed(_ error: Error) {
        isExporting = false
        statusText = "Export failed."
        errorMessage = error.localizedDescription
        showError = true
    }

    /// Unloads the current input and resets all input-derived state back to the empty drop-state.
    func clearInput() {
        // Stop any in-flight work first.
        cancelAutoPreview()
        cancel()
        thumbnailTask?.cancel()
        thumbnailDebounce?.cancel()
        compareTask?.cancel()
        compareDebounce?.cancel()
        compareMode = false
        compareBefore = nil
        compareAfter = nil

        if let old = lastAutoPreviewURL {
            try? FileManager.default.removeItem(at: old)
            lastAutoPreviewURL = nil
        }

        // Null the input before touching trim so the trimStart didSet's scheduleAutoPreview() bails.
        inputURL = nil
        outputURL = nil
        resultURL = nil
        resultIsPreview = false
        thumbnails = [:]
        probedDuration = 0
        probedFps = 0
        trimStart = 0
        trimEnd = 0
        previewTime = 0
        finished = false
        isRunning = false
        isPreviewing = false
        progress = 0
        isIndeterminate = false
        statusText = ""
    }

    // MARK: - Processing

    func process() {
        guard let output = outputURL else { return }
        startJob(output: output, previewSeconds: nil)
    }

    /// Renders only the first few seconds (from the trim start) to a temp file for fast iteration.
    func quickPreview() {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("motion-preview-\(UInt32.random(in: 1...999_999)).mp4")
        startJob(output: tmp, previewSeconds: 5)
    }

    private func startJob(output: URL, previewSeconds: Double?) {
        guard let input = inputURL, !isRunning else { return }
        cancelAutoPreview()   // an explicit render takes over the player

        let isPreview = previewSeconds != nil
        // Full renders apply the output-scale & fps prefs; quick previews stay source-rate/full-res.
        var opts = effectOptions
        if !isPreview { opts.outputScale = prefOutputScale }
        let spec = effect.filterSpec(frames: framesCount, options: opts).stabilized(stabilize, strength: deshakeStrength)
        let encoder = previewSeconds == nil ? self.encoder : Encoder.softwareH264 // preview: fast-start sw
        let quality = self.quality
        let audio: AudioMode = previewSeconds == nil ? self.audioMode : .none
        let fps: Double? = (!isPreview && prefFPS > 0) ? prefFPS : nil

        // Duration & start for this job. A preview starts at the scrubber position (like the live
        // preview); a full render uses the trim start.
        let start = isPreview ? previewTime : trimStart
        let duration: Double?
        if let secs = previewSeconds {
            duration = probedDuration > 0 ? max(0.2, min(secs, probedDuration - start)) : secs
        } else {
            duration = activeDuration
        }

        isRunning = true
        isPreviewRun = isPreview
        finished = false
        if !isPreview { resultURL = nil }
        progress = 0
        isIndeterminate = true
        statusText = isPreview ? "Rendering preview…" : "Analyzing video…"

        // Estimate total frames for a determinate bar.
        let effectiveDuration = duration ?? probedDuration
        let estTotal: Int? = (probedFps > 0 && effectiveDuration > 0)
            ? Int((probedFps * effectiveDuration).rounded()) : nil

        let runner = FFmpegRunner()
        self.runner = runner

        runTask = Task { [weak self] in
            guard let self else { return }

            var total = estTotal
            if total == nil {
                let info = await VideoProbe.probe(input)
                if let f = info.fps, let d = duration ?? info.duration, f > 0, d > 0 {
                    total = Int((f * d).rounded())
                } else {
                    total = info.totalFrames
                }
            }
            let totalFrames = total
            await MainActor.run {
                self.isIndeterminate = (totalFrames == nil)
                self.statusText = isPreview ? "Rendering preview…" : "Processing…"
            }

            do {
                try await runner.run(
                    input: input,
                    output: output,
                    spec: spec,
                    encoder: encoder,
                    quality: quality,
                    audio: audio,
                    trimStart: start,
                    duration: duration,
                    fps: fps,
                    totalFrames: totalFrames,
                    onProgress: { p in
                        Task { @MainActor [weak self] in
                            self?.applyProgress(p, total: totalFrames)
                        }
                    }
                )
                await MainActor.run { self.handleSuccess(output: output, isPreview: isPreview) }
            } catch {
                await MainActor.run { self.handleFailure(error) }
            }
        }
    }

    func cancel() {
        runner?.cancel()
        runTask?.cancel()
        statusText = "Cancelling…"
    }

    private func applyProgress(_ p: FFmpegRunner.Progress, total: Int?) {
        guard isRunning else { return }
        if let fraction = p.fraction {
            isIndeterminate = false
            progress = fraction
        }
        let prefix = isPreviewRun ? "Preview" : "Processing"
        var line: String
        if let total {
            line = "\(prefix)… \(p.frame) / \(total) frames"
            if let fps = p.fps, fps > 0 {
                let remaining = Double(max(0, total - p.frame)) / fps
                line += " · ~\(formatETA(remaining)) left"
            }
        } else {
            let t = p.outTimeSeconds.map { String(format: " · %.1fs encoded", $0) } ?? ""
            line = "\(prefix)… frame \(p.frame)\(t)"
        }
        if let speed = p.speed { line += " · \(speed)" }
        statusText = line
    }

    private func formatETA(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func handleSuccess(output: URL, isPreview: Bool) {
        isRunning = false
        progress = 1
        isIndeterminate = false
        resultURL = output
        resultIsPreview = false
        runner = nil
        runTask = nil
        if isPreview {
            isPreviewRun = false
            statusText = "HQ preview ready (\(Int(previewTime.rounded()))s, full-res) — playing above."
        } else {
            finished = true
            statusText = "Done — saved to \(output.lastPathComponent)"
        }
    }

    private func handleFailure(_ error: Error) {
        isRunning = false
        isPreviewRun = false
        isIndeterminate = false
        runner = nil
        runTask = nil

        if let runError = error as? FFmpegRunner.RunError, case .cancelled = runError {
            statusText = "Cancelled."
            progress = 0
            return
        }
        statusText = "Failed."
        errorMessage = error.localizedDescription
        showError = true
    }

    // MARK: - Persistence

    private enum Key {
        static let frameShift = "frameShiftV2"   // V2: stores literal shift, not tmix frames
        static let effect = "effect"
        static let quality = "quality"
        static let encoder = "encoder"
        static let blurSigma = "blurSigma"
        static let blurSteps = "blurSteps"
        static let opacity = "overlayOpacity"
        static let decay = "decay"
        static let accumulate = "accumulate"
        static let heatmapPalette = "heatmapPalette"
        static let edgeMode = "edgeMode"
        static let blendMode = "blendMode"
        static let autoPreview = "autoPreviewEnabled"
        static let audioMode = "audioMode"
        static let stabilize = "stabilize"
        static let motionGain = "motionGain"
        static let noiseFloor = "noiseFloor"
        static let gamma = "gamma"
        static let contrast = "contrast"
        static let saturation = "saturation"
        static let tintHue = "tintHue"
        static let denoise = "denoise"
        static let edgeLow = "edgeLow"
        static let edgeHigh = "edgeHigh"
        static let paletteInvert = "paletteInvert"
        static let deshakeStrength = "deshakeStrength"
        static let backgroundMix = "backgroundMix"
        static let presets = "presets"
        static let outDir = "lastOutputDirectory"
    }

    private var lastOutputDirectory: URL? {
        get { UserDefaults.standard.string(forKey: Key.outDir).map { URL(fileURLWithPath: $0) } }
        set { UserDefaults.standard.set(newValue?.path, forKey: Key.outDir) }
    }

    private func loadSettings() {
        loading = true
        let d = UserDefaults.standard
        if d.object(forKey: Key.frameShift) != nil { frameShift = d.double(forKey: Key.frameShift) }
        if let raw = d.string(forKey: Key.effect), let e = EffectMode(rawValue: raw) { effect = e }
        if let raw = d.string(forKey: Key.quality), let q = Quality(rawValue: raw) { quality = q }
        if let raw = d.string(forKey: Key.encoder), let e = Encoder(rawValue: raw) { encoder = e }
        if d.object(forKey: Key.blurSigma) != nil { blurSigma = d.double(forKey: Key.blurSigma) }
        if d.object(forKey: Key.blurSteps) != nil { blurSteps = d.double(forKey: Key.blurSteps) }
        if d.object(forKey: Key.opacity) != nil { overlayOpacity = d.double(forKey: Key.opacity) }
        if d.object(forKey: Key.decay) != nil { decay = d.double(forKey: Key.decay) }
        if d.object(forKey: Key.accumulate) != nil { accumulate = d.bool(forKey: Key.accumulate) }
        if let raw = d.string(forKey: Key.heatmapPalette), let p = HeatmapPalette(rawValue: raw) { heatmapPalette = p }
        if let raw = d.string(forKey: Key.edgeMode), let m = EdgeMode(rawValue: raw) { edgeMode = m }
        if let raw = d.string(forKey: Key.blendMode), let m = BlendMode(rawValue: raw) { blendMode = m }
        if d.object(forKey: Key.autoPreview) != nil { autoPreviewEnabled = d.bool(forKey: Key.autoPreview) }
        if let raw = d.string(forKey: Key.audioMode), let a = AudioMode(rawValue: raw) { audioMode = a }
        if d.object(forKey: Key.stabilize) != nil { stabilize = d.bool(forKey: Key.stabilize) }
        if d.object(forKey: Key.motionGain) != nil { motionGain = d.double(forKey: Key.motionGain) }
        if d.object(forKey: Key.noiseFloor) != nil { noiseFloor = d.double(forKey: Key.noiseFloor) }
        if d.object(forKey: Key.gamma) != nil { gamma = d.double(forKey: Key.gamma) }
        if d.object(forKey: Key.contrast) != nil { contrast = d.double(forKey: Key.contrast) }
        if d.object(forKey: Key.saturation) != nil { saturation = d.double(forKey: Key.saturation) }
        if d.object(forKey: Key.tintHue) != nil { tintHue = d.double(forKey: Key.tintHue) }
        if d.object(forKey: Key.denoise) != nil { denoise = d.double(forKey: Key.denoise) }
        if d.object(forKey: Key.edgeLow) != nil { edgeLow = d.double(forKey: Key.edgeLow) }
        if d.object(forKey: Key.edgeHigh) != nil { edgeHigh = d.double(forKey: Key.edgeHigh) }
        if d.object(forKey: Key.paletteInvert) != nil { paletteInvert = d.bool(forKey: Key.paletteInvert) }
        if d.object(forKey: Key.deshakeStrength) != nil { deshakeStrength = d.double(forKey: Key.deshakeStrength) }
        if d.object(forKey: Key.backgroundMix) != nil { backgroundMix = d.double(forKey: Key.backgroundMix) }
        loadPresets()
        loading = false
    }

    private func persist() {
        guard !loading else { return }
        let d = UserDefaults.standard
        d.set(frameShift, forKey: Key.frameShift)
        d.set(effect.rawValue, forKey: Key.effect)
        d.set(quality.rawValue, forKey: Key.quality)
        d.set(encoder.rawValue, forKey: Key.encoder)
        d.set(blurSigma, forKey: Key.blurSigma)
        d.set(blurSteps, forKey: Key.blurSteps)
        d.set(overlayOpacity, forKey: Key.opacity)
        d.set(decay, forKey: Key.decay)
        d.set(accumulate, forKey: Key.accumulate)
        d.set(heatmapPalette.rawValue, forKey: Key.heatmapPalette)
        d.set(edgeMode.rawValue, forKey: Key.edgeMode)
        d.set(blendMode.rawValue, forKey: Key.blendMode)
        d.set(autoPreviewEnabled, forKey: Key.autoPreview)
        d.set(audioMode.rawValue, forKey: Key.audioMode)
        d.set(stabilize, forKey: Key.stabilize)
        d.set(motionGain, forKey: Key.motionGain)
        d.set(noiseFloor, forKey: Key.noiseFloor)
        d.set(gamma, forKey: Key.gamma)
        d.set(contrast, forKey: Key.contrast)
        d.set(saturation, forKey: Key.saturation)
        d.set(tintHue, forKey: Key.tintHue)
        d.set(denoise, forKey: Key.denoise)
        d.set(edgeLow, forKey: Key.edgeLow)
        d.set(edgeHigh, forKey: Key.edgeHigh)
        d.set(paletteInvert, forKey: Key.paletteInvert)
        d.set(deshakeStrength, forKey: Key.deshakeStrength)
        d.set(backgroundMix, forKey: Key.backgroundMix)
        if let dir = outputURL?.deletingLastPathComponent() { lastOutputDirectory = dir }
    }
}
