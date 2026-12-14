import Foundation
import Testing
@testable import MotionExtractor

private func variants() -> [String: EffectSettings] {
    var basic = EffectSettings()
    basic.overlayOpacity = 0.5; basic.decay = 0.9; basic.blurSigma = 8.5; basic.blurSteps = 3
    var tuned = EffectSettings()
    tuned.motionGain = 2; tuned.noiseFloor = 20; tuned.gamma = 1.2; tuned.contrast = 1.3; tuned.saturation = 0.5
    tuned.tintHue = 40; tuned.denoise = 4; tuned.edgeLow = 0.1; tuned.edgeHigh = 0.4; tuned.paletteInvert = true
    var bg = EffectSettings()
    bg.backgroundMix = 0.4; bg.accumulate = true; bg.heatmapPalette = .magma; bg.edgeMode = .canny; bg.blendMode = .screen
    // 1.3 defaulted to the colour edge style; these three must say so explicitly to compare.
    var standard = EffectSettings.default
    standard.edgeMode = .colormix
    basic.edgeMode = .colormix
    tuned.edgeMode = .colormix
    return ["default": standard, "basic": basic, "tuned": tuned, "bg": bg]
}

/// The redesign must not change a single pixel: every filter graph equals what 1.3 produced.
@Test func filterGraphsMatchVersion13() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/filtergraphs-1.3.txt")
    let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
    #expect(lines.count == 128)
    let settings = variants()
    for line in lines {
        let f = line.split(separator: "|", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
        let effect = try #require(EffectMode.allCases.first { $0.fileToken == f[0] })
        let spec = effect.filterSpec(frames: Int(f[1])!, options: try #require(settings[f[2]]))
        #expect(spec.graph == f[4], "\(f[0]) \(f[1]) \(f[2])")
        #expect(spec.usesFilterComplex == (f[3] == "true"))
    }
}

@Test func versionsCompareNumerically() {
    #expect(AppUpdate.isNewer("1.10", than: "1.9"))
    #expect(AppUpdate.isNewer("2.0.1", than: "2.0"))
    #expect(!AppUpdate.isNewer("2.0", than: "2"))
    #expect(!AppUpdate.isNewer("1.3", than: "2.0"))
}

@Test func readsGitHubRelease() throws {
    let json = #"{"tag_name":"v2.1","body":"notes","html_url":"https://github.com/x/y/releases/tag/v2.1","assets":[{"name":"MotionExtractor.dmg","browser_download_url":"https://github.com/x/y/releases/download/v2.1/MotionExtractor.dmg","digest":"sha256:abc"}]}"#
    let release = try AppUpdate.parse(Data(json.utf8))
    #expect(release.version == "2.1")
    #expect(release.sha256 == "abc")
}

@Test func readsFFmpegVersions() {
    #expect(FFmpegTool.version(inPath: "/download/macos/arm64/1795207104_9.1/ffmpeg.zip") == "9.1")
    #expect(FFmpegTool.parseVersion("ffmpeg version 9.0.2-https://www.martin-riedl.de Copyright") == "9.0.2")
}

@Test func recognisesWhereFFmpegComesFrom() throws {
    #expect(FFmpegTool.source(of: FFmpegTool.managedURL) == .managed)
    #expect(FFmpegTool.source(of: URL(fileURLWithPath: "/opt/homebrew/Cellar/ffmpeg/9.0.2_1/bin/ffmpeg")) == .homebrew(formula: "ffmpeg", keg: "9.0.2_1"))
    #expect(FFmpegTool.source(of: URL(fileURLWithPath: "/opt/local/bin/ffmpeg")) == .other)
    #expect(FFmpegTool.inspect(URL(fileURLWithPath: "/bin/echo")) == nil)
    let formula = try FFmpegTool.parseFormula(Data(#"{"versions":{"stable":"9.1"},"revision":1}"#.utf8))
    #expect(formula.version == "9.1_1")
    #expect(AppUpdate.isNewer("9.1_1", than: "9.0.2_1"))
    #expect(!AppUpdate.isNewer("9.0.2_1", than: "9.0.2_1"))
    #expect(AppUpdate.isNewer("9.0.2_1", than: "9.0.2"))
}

@Test func cleansUpWhatHomebrewUpgraded() {
    let log = ["==> Upgrading 1 requested outdated package:", "ffmpeg 9.0.2_1 -> 9.1", "==> Upgrading 1 dependency:",
               "dav1d 1.5.4 -> 1.5.5", "  openimageio 3.2.2.0 -> 3.2.3.0 (4.9MB)", "==> Pouring ffmpeg--9.1.arm64.bottle.tar.gz"]
    #expect(FFmpegTool.upgradedFormulae(in: log, requested: "ffmpeg") == ["dav1d", "ffmpeg", "openimageio"])
}

@Test func readsMediaInfo() throws {
    let log = """
    Input #0, mov,mp4,m4a,3gp,3g2,mj2, from 'a.mov':
      Duration: 00:01:02.50, start: 0.000000, bitrate: 1000 kb/s
      Stream #0:0[0x1](und): Video: hevc (Main) (hvc1 / 0x31637668), yuv420p(tv), 1920x1080, 9000 kb/s, 29.97 fps, 29.97 tbr (default)
          Side data:
            displaymatrix: rotation of -90.00 degrees
      Stream #0:1[0x2](und): Audio: aac (LC), 48000 Hz, stereo
    """
    let info = try #require(MediaInfo.parse(log))
    #expect(info == MediaInfo(duration: 62.5, width: 1080, height: 1920, fps: 29.97, hasAudio: true, isPlain: false))
    #expect(MediaInfo.parse("Stream #0:0: Audio: mp3, 44100 Hz") == nil)
}

@Test func presetsFrom13StillLoad() throws {
    let old = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Old","effect":"Motion Heatmap","frameShift":7,"overlayOpacity":0.5,"blurSigma":5,"blurSteps":6,"decay":0.9,"heatmapPalette":"magma","edgeMode":"wires","blendMode":"screen"}]"#
    let preset = try #require(try JSONDecoder().decode([Preset].self, from: Data(old.utf8)).first)
    #expect(preset.settings.frameShift == 7)
    #expect(preset.settings.heatmapPalette == .magma)
    #expect(preset.settings.gamma == 1)
    let again = try JSONDecoder().decode(Preset.self, from: JSONEncoder().encode(preset))
    #expect(again == preset)
}

@Test func settingsFrom13AreTakenOver() throws {
    let defaults = try #require(UserDefaults(suiteName: "test.\(UUID().uuidString)"))
    defaults.set(9.0, forKey: "frameShiftV2")
    defaults.set(21.4, forKey: "blurSigma")
    defaults.set("wires", forKey: "edgeMode")
    defaults.set(true, forKey: "stabilize")
    let settings = Pref.loadSettings(defaults)
    #expect(settings.frameShift == 9)
    #expect(settings.blurSigma == 21.4)
    #expect(settings.edgeMode == .wires)
    #expect(settings.stabilize)
}

@Test func previewRecommendationFollowsTheChip() {
    #expect(PreviewQuality.recommended(for: "Apple M1") == 480)
    #expect(PreviewQuality.recommended(for: "Apple M2 Pro") == 720)
    #expect(PreviewQuality.recommended(for: "Apple M4") == 720)
    #expect(PreviewQuality.recommended(for: "Apple M5 Pro") == 720)
    #expect(PreviewQuality.recommended(for: "Apple M3 Max") == 1080)
    #expect(PreviewQuality.recommended(for: "something else") == 480)
    #expect(PreviewQuality.width(shortSide: 720, sourceWidth: 3840, sourceHeight: 2160) == 1280)
    #expect(PreviewQuality.width(shortSide: 720, sourceWidth: 1080, sourceHeight: 1920) == 720)
    #expect(PreviewQuality.width(shortSide: 1080, sourceWidth: 640, sourceHeight: 360) == 640)
    #expect(!PreviewQuality.chip.isEmpty)
}

@Test @MainActor func linesBecomeTheEdgeStyleOnce() throws {
    let defaults = try #require(UserDefaults(suiteName: "test.\(UUID().uuidString)"))
    defaults.set("colormix", forKey: "edgeMode")
    #expect(AppModel(defaults: defaults).settings.edgeMode == .wires)
    let model = AppModel(defaults: defaults)
    model.settings.edgeMode = .colormix
    #expect(AppModel(defaults: defaults).settings.edgeMode == .colormix, "a later choice stays")
}

@Test @MainActor func languageComesFirst() throws {
    let defaults = try #require(UserDefaults(suiteName: "test.\(UUID().uuidString)"))
    let fresh = AppModel(defaults: defaults)
    #expect(fresh.showLanguage && !fresh.showWelcome && fresh.tourStep == nil)
    fresh.chooseLanguage(AppLanguage.current)
    #expect(!fresh.showLanguage && defaults.stringArray(forKey: "AppleLanguages") == [AppLanguage.current.rawValue])
    fresh.continueFirstStart()
    #expect(fresh.showWelcome, "setup follows the language")
    #expect(!AppModel(defaults: defaults).showLanguage, "asked only once")
}

@Test @MainActor func tourWalksThroughEveryStepAndIsSeenOnce() async throws {
    let defaults = try #require(UserDefaults(suiteName: "test.\(UUID().uuidString)"))
    let model = AppModel(defaults: defaults)
    model.startTour()
    #expect(model.tourStep == .intro && model.showTourPages)
    var step = TourStep.intro
    while let next = step.next {
        model.goToTourStep(next)
        for _ in 0..<100 where model.tourStep != next { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.tourStep == next)
        step = next
    }
    model.finishTour()
    #expect(model.tourStep == nil && defaults.integer(forKey: Pref.tourSeen) == TourStep.version)
}

@Test @MainActor func helpBubblesFollowThePointerOnlyInHelpMode() async throws {
    let model = AppModel(defaults: try #require(UserDefaults(suiteName: "test.\(UUID().uuidString)")))
    let first = UUID(), second = UUID()
    model.hoverHelp(first, inside: true)
    try await Task.sleep(for: .milliseconds(500))
    #expect(model.helpCard == nil)
    model.helpMode = true
    model.hoverHelp(first, inside: true)
    try await Task.sleep(for: .milliseconds(500))
    #expect(model.helpCard == first)
    model.hoverHelp(second, inside: true)
    try await Task.sleep(for: .milliseconds(500))
    #expect(model.helpCard == second)
    model.hoverHelp(second, inside: false)
    try await Task.sleep(for: .milliseconds(700))
    #expect(model.helpCard == nil)
}

@Test func parsesProgress() {
    var progress = FFmpeg.Progress()
    #expect(!FFmpeg.parse("frame=12", into: &progress))
    #expect(!FFmpeg.parse("out_time_us=1500000", into: &progress))
    #expect(FFmpeg.parse("progress=continue", into: &progress))
    #expect(progress.frame == 12 && progress.time == 1.5)
}

@Test func resultNeverReplacesTheSource() async {
    let url = URL(fileURLWithPath: "/tmp/same.mp4")
    let job = Exporter.Job(input: url, output: url, spec: EffectMode.neutralGrey.spec(.default), options: ExportOptions())
    await #expect(throws: Exporter.SameFile.self) { try await Exporter.run(job) { _ in } }
}

/// Every string the code shows has a German translation with matching placeholders.
@Test func germanIsComplete() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let table = try #require(NSDictionary(contentsOf: root.appending(path: "Resources/de.lproj/Localizable.strings")) as? [String: String])
    for (key, value) in table {
        func specifiers(_ s: String) -> [String] {
            s.matches(of: /%(?:\d\$)?(@|lld|d)/).map { String($0.1) }.sorted()
        }
        #expect(specifiers(key) == specifiers(value), "\(key)")
    }
    // Titles that are built in code rather than written as literals in a view.
    for key in EffectMode.allCases.map(\.title) + EffectMode.allCases.map(\.summary) where table.values.contains(key) == false {
        #expect(table[key] != nil, "\(key)")
    }
}

// MARK: - With a real FFmpeg (set MOTION_FFMPEG)

private let hasFFmpeg = ProcessInfo.processInfo.environment["MOTION_FFMPEG"] != nil

private func makeClip() async throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "clip \(UUID().uuidString).mp4")
    // Odd half size at 75 % on purpose: the encoder needs even dimensions.
    try await FFmpeg.run(["-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc2=size=334x250:rate=30",
                          "-f", "lavfi", "-i", "sine=frequency=440", "-t", "2", "-pix_fmt", "yuv420p",
                          "-c:v", "libx264", "-c:a", "aac", "-shortest", "-y", url.path])
    return url
}

@Suite(.enabled(if: hasFFmpeg), .serialized)
struct RealRenders {
    @Test func everyEffectRendersEveryKind() async throws {
        let clip = try await makeClip()
        defer { try? FileManager.default.removeItem(at: clip) }
        let info = try await MediaInfo.probe(clip)
        #expect(info.width == 334 && info.hasAudio && info.duration > 1.9)
        for (name, settings) in variants() {
            for effect in EffectMode.allCases {
                for kind in ExportKind.allCases {
                    var options = ExportOptions()
                    options.kind = kind
                    options.scale = 0.75
                    let out = clip.deletingLastPathComponent().appending(path: "\(UUID().uuidString).\(options.fileExtension)")
                    defer { try? FileManager.default.removeItem(at: out) }
                    let job = Exporter.Job(input: clip, output: out, spec: effect.spec(settings, outputScale: 0.75),
                                           options: options, time: 1, sourceFPS: info.fps,
                                           windowFrames: settings.windowFrames)
                    do { try await Exporter.run(job) { _ in } }
                    catch { Issue.record("\(effect.fileToken) \(name) \(kind): \(error)") }
                    let size = (try? FileManager.default.attributesOfItem(atPath: out.path)[.size] as? Int) ?? 0
                    #expect(size > 0, "\(effect.fileToken) \(name) \(kind)")
                }
            }
        }
    }

    @Test func everyFormatAndBlendModeRenders() async throws {
        let clip = try await makeClip()
        defer { try? FileManager.default.removeItem(at: clip) }
        func render(_ options: ExportOptions, _ spec: EffectMode.FilterSpec, _ label: String) async {
            let out = clip.deletingLastPathComponent().appending(path: "\(UUID().uuidString).\(options.fileExtension)")
            defer { try? FileManager.default.removeItem(at: out) }
            do { try await Exporter.run(.init(input: clip, output: out, spec: spec, options: options, start: 0.5, duration: 0.5)) { _ in } }
            catch { Issue.record("\(label): \(error)") }
        }
        for encoder in Encoder.allCases {
            for quality in Quality.allCases {
                for audio in AudioMode.allCases {
                    var o = ExportOptions()
                    o.encoder = encoder; o.quality = quality; o.audio = audio; o.fps = 24
                    await render(o, EffectMode.neutralGrey.spec(.default), "\(encoder) \(quality) \(audio)")
                    await render(o, EffectMode.lightTrails.spec(.default), "vf \(encoder) \(quality) \(audio)")
                }
            }
        }
        var s = EffectSettings()
        for mode in BlendMode.allCases { s.blendMode = mode; await render(ExportOptions(), EffectMode.customBlend.spec(s), "\(mode)") }
        for palette in HeatmapPalette.allCases { s.heatmapPalette = palette; await render(ExportOptions(), EffectMode.motionHeatmap.spec(s), "\(palette)") }
        for mode in EdgeMode.allCases { s.edgeMode = mode; await render(ExportOptions(), EffectMode.edgeDetect.spec(s), "\(mode)") }
    }

    /// Export reads through the Media Engine; formats it lacks must still work.
    @Test(arguments: [("hevc_videotoolbox", "p010le", "mp4"), ("ffv1", "yuv420p", "mkv"), ("libvpx-vp9", "yuv420p", "webm")])
    func exportsFromOtherSources(codec: String, pixels: String, ext: String) async throws {
        let fm = FileManager.default
        let clip = fm.temporaryDirectory.appending(path: "\(UUID().uuidString).\(ext)")
        let out = fm.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        defer {
            try? fm.removeItem(at: clip)
            try? fm.removeItem(at: out)
        }
        try await FFmpeg.run(["-v", "error", "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=30", "-t", "1",
                              "-c:v", codec, "-pix_fmt", pixels, "-y", clip.path])
        var options = ExportOptions()
        options.encoder = .proRes
        options.audio = .none
        try await Exporter.run(.init(input: clip, output: out, spec: EffectMode.neutralGrey.spec(.default), options: options)) { _ in }
        let info = try await MediaInfo.probe(out)
        #expect(info.width == 640 && info.duration > 0.9, "\(info)")
    }

    @Test func cancellingStopsTheProcessAndLeavesNoFile() async throws {
        let out = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        let source = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: source) }
        try await FFmpeg.run(["-f", "lavfi", "-i", "testsrc2=size=1920x1080:rate=60", "-t", "8", "-c:v", "libx264",
                              "-preset", "ultrafast", "-y", source.path])
        let task = Task {
            var o = ExportOptions(); o.quality = .high
            try await Exporter.run(.init(input: source, output: out, spec: EffectMode.glowingMotion.spec(.default), options: o)) { _ in }
        }
        try await Task.sleep(for: .seconds(1))
        let began = Date.now
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(Date.now.timeIntervalSince(began) < 5)
        #expect(!FileManager.default.fileExists(atPath: out.path))
    }
}

/// The app's own flows, driven through the model the views use.
@Suite(.enabled(if: hasFFmpeg), .serialized) @MainActor
struct Flows {
    private func model() throws -> (AppModel, UserDefaults) {
        let defaults = try #require(UserDefaults(suiteName: "test.\(UUID().uuidString)"))
        return (AppModel(defaults: defaults), defaults)
    }

    private func wait(_ what: String, _ condition: () -> Bool) async throws {
        for _ in 0..<300 where !condition() { try await Task.sleep(for: .milliseconds(100)) }
        #expect(condition(), "timed out: \(what)")
    }

    @Test func openPreviewCompareExport() async throws {
        Scratch.prepare()
        let clip = try await makeClip()
        defer { try? FileManager.default.removeItem(at: clip) }
        let (model, _) = try model()
        model.open(clip)
        try await wait("preview") { model.previewState == .ready && model.previewURL != nil }
        try await wait("thumbnails") { model.thumbnails.count == EffectMode.allCases.count }
        try await wait("filmstrip") { model.filmstrip.count == 12 }

        let first = model.previewURL
        model.effect = .motionHeatmap
        try await wait("new preview") { model.previewState == .ready && model.previewURL != first }
        #expect(!FileManager.default.fileExists(atPath: first!.path), "old preview files are deleted")

        model.viewMode = .compare
        try await wait("compare") { model.previewState == .ready && model.compareAfter != nil && model.compareBefore != nil }

        model.setTrimStart(0.5); model.setTrimEnd(1.5)
        #expect(model.isTrimmed)
        let out = clip.deletingPathExtension().appendingPathExtension("result.mp4")
        defer { try? FileManager.default.removeItem(at: out) }
        model.start(ExportOptions(), to: out)
        try await wait("export") { model.export?.phase != .running }
        #expect(model.export?.phase == .done)
        let info = try await MediaInfo.probe(out)
        #expect(abs(info.duration - 1) < 0.15, "trim is respected: \(info.duration)")

        model.close()
        #expect(model.input == nil && model.previewURL == nil && model.thumbnails.isEmpty)
        model.close()   // not quit(): that would delete the temporary folder other tests are using
    }

    @Test func undoPresetsAndPersistence() async throws {
        let (model, defaults) = try model()
        let undo = UndoManager()
        model.undoManager = undo
        model.settings.frameShift = 12
        model.savePreset(named: "Slow")
        model.effect = .lightTrails
        model.settings = .default
        let preset = try #require(model.presets.first)
        model.apply(preset)
        #expect(model.effect == .neutralGrey && model.settings.frameShift == 12 && model.isActive(preset))
        let reloaded = AppModel(defaults: defaults)
        #expect(reloaded.presets == model.presets && reloaded.settings == model.settings && reloaded.effect == model.effect)
        #expect(undo.canUndo)
        model.delete(preset)
        #expect(model.presets.isEmpty)
    }

    @Test func batchRendersEveryFileAndKeepsGoingAfterAFailure() async throws {
        let clip = try await makeClip()
        let folder = FileManager.default.temporaryDirectory.appending(path: "batch \(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let broken = folder.appending(path: "broken.mp4")
        try Data("nonsense".utf8).write(to: broken)
        defer {
            try? FileManager.default.removeItem(at: clip)
            try? FileManager.default.removeItem(at: folder)
        }
        let queue = BatchQueue()
        queue.add([broken, clip, clip, folder.appending(path: "notes.txt")])
        #expect(queue.items.count == 2)
        queue.outputDirectory = folder
        queue.start(effect: .neutralGrey, settings: .default, options: ExportOptions())
        try await wait("batch") { !queue.isRunning }
        #expect(queue.doneCount == 1 && queue.failedCount == 1)
        #expect(Exporter.freeURL(in: folder, base: clip.deletingPathExtension().lastPathComponent, token: "grey", ext: "mp4")
            .lastPathComponent.hasSuffix("-grey 2.mp4"))
    }
}

/// Self-update against a real disk image: swapped only when checksum and identity are right.
@Test func updateReplacesTheAppOnlyWhenVerified() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appending(path: "selfupdate-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? fm.removeItem(at: root) }
    func bundle(_ url: URL, version: String) throws {
        try fm.createDirectory(at: url.appending(path: "Contents"), withIntermediateDirectories: true)
        let plist: NSDictionary = ["CFBundleIdentifier": "test.app", "CFBundleShortVersionString": version]
        try plist.write(to: url.appending(path: "Contents/Info.plist"))
    }
    let installed = root.appending(path: "Applications/MotionExtractor.app")
    try bundle(installed, version: "1.0")
    try bundle(root.appending(path: "stage/MotionExtractor.app"), version: "9.9")
    let dmg = root.appending(path: "new.dmg")
    let made = try await FFmpegTool.capture(URL(fileURLWithPath: "/usr/bin/hdiutil"),
                                            ["create", "-srcfolder", root.appending(path: "stage").path, "-format", "UDZO", dmg.path])
    #expect(made.status == 0)
    func version() -> String? {
        NSDictionary(contentsOf: installed.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
    }
    var release = AppUpdate.Release(version: "9.9", notes: "", page: dmg, dmg: dmg, sha256: String(repeating: "0", count: 64))
    await #expect(throws: AppUpdate.InstallError.self) {
        try await AppUpdate.install(release, over: installed, identifier: "test.app") { _ in }
    }
    #expect(version() == "1.0")
    release = AppUpdate.Release(version: "9.9", notes: "", page: dmg, dmg: dmg, sha256: try FFmpegTool.sha256(of: dmg))
    await #expect(throws: AppUpdate.InstallError.self) {
        try await AppUpdate.install(release, over: installed, identifier: "someone.else") { _ in }
    }
    #expect(version() == "1.0")
    try await AppUpdate.install(release, over: installed, identifier: "test.app") { _ in }
    #expect(version() == "9.9")
}

// MARK: - Shake reduction

/// A textured still scene with a moving block, filmed calmly or with a shaking camera.
private func scene(_ shake: String) async throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "scene \(UUID().uuidString).mp4")
    let graph = "[0]noise=alls=6:allf=t,format=yuv420p[b];[b][1]overlay=x='100+mod(t*300,1000)':y=300,"
        + "crop=1232:676:\(shake),scale=1280:720[out]"
    try await FFmpeg.run(["-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i",
                          "mandelbrot=size=1280x720:rate=30:start_scale=1.5:end_scale=1.5", "-f", "lavfi", "-i",
                          "color=c=white:s=120x120:r=30", "-filter_complex", graph, "-map", "[out]", "-t", "3",
                          "-c:v", "libx264", "-crf", "16", "-y", url.path])
    return url
}

/// Mean brightness of the frame difference in a strip the block never crosses: the leftover motion.
private func flicker(_ url: URL, prefix: String) async throws -> Double {
    let graph = prefix + "format=gbrp,split[a][b];[b]tmix=frames=3:weights=1 0 0[d];[a][d]blend=all_mode=difference,"
        + "format=gray,crop=1100:240:90:20,signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=-"
    let result = try await FFmpegTool.capture(try #require(FFmpegTool.executableURL),
                                              ["-v", "error", "-nostdin", "-i", url.path, "-filter_complex", graph, "-f", "null", "-"])
    let values = result.text.split(separator: "\n").compactMap { $0.split(separator: "=").last.flatMap { Double($0) } }
    let used = values.dropFirst(5)
    #expect(used.count > 60, "\(result.text.prefix(300))")
    return used.reduce(0, +) / Double(max(used.count, 1))
}

@Suite(.enabled(if: hasFFmpeg), .serialized)
struct ShakeReduction {
    private func compare(_ shake: String) async throws -> (off: Double, on: Double) {
        let clip = try await scene(shake)
        let commands = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).cmd")
        defer {
            try? FileManager.default.removeItem(at: clip)
            try? FileManager.default.removeItem(at: commands)
        }
        let info = try await MediaInfo.probe(clip)
        let path = try await Stabilizer.analyse(clip, start: 0, duration: nil, info: info)
        let prefix = try Stabilizer.filter(path, width: info.width, height: info.height, commandFile: commands)
        return (try await flicker(clip, prefix: ""), try await flicker(clip, prefix: prefix))
    }

    @Test func calmSceneDoesNotGetWorse() async throws {
        let result = try await compare("x=24:y=22")
        #expect(result.on <= result.off + 0.2, "\(result)")
    }

    @Test func barelyMovingCameraDoesNotGetWorse() async throws {
        let result = try await compare("x='24+2*sin(n*0.21)':y='22+2*sin(n*0.17)'")
        #expect(result.on <= result.off + 0.3, "\(result)")
    }

    @Test func shakingIsRemoved() async throws {
        let result = try await compare("x='24+11*sin(n*1.7)+4*sin(n*0.9)':y='22+9*sin(n*2.3)'")
        #expect(result.on < result.off * 0.5, "\(result)")
    }

    @Test func slowWobbleIsRemoved() async throws {
        let result = try await compare("x='24+14*sin(n*0.11)+5*sin(n*0.37)':y='22+12*sin(n*0.09)'")
        #expect(result.on < result.off * 0.7, "\(result)")
    }
}

/// The previews must render on every kind of source, with and without the GPU path.
@Suite(.enabled(if: hasFFmpeg), .serialized) @MainActor
struct PreviewPaths {
    @Test(arguments: [("libx264", "yuv420p", "mp4", false), ("hevc_videotoolbox", "p010le", "mp4", false),
                      ("libx264", "yuv420p", "mp4", true), ("ffv1", "yuv420p", "mkv", false),
                      ("libvpx-vp9", "yuv420p", "webm", false)])
    func renders(codec: String, pixels: String, ext: String, rotated: Bool) async throws {
        Scratch.prepare()
        let fm = FileManager.default
        var clip = fm.temporaryDirectory.appending(path: "\(UUID().uuidString).\(ext)")
        try await FFmpeg.run(["-v", "error", "-f", "lavfi", "-i", "testsrc2=size=1920x1080:rate=30", "-t", "2",
                              "-c:v", codec, "-pix_fmt", pixels, "-y", clip.path])
        if rotated {
            let turned = fm.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
            try await FFmpeg.run(["-v", "error", "-display_rotation", "90", "-i", clip.path, "-c", "copy", "-y", turned.path])
            try? fm.removeItem(at: clip)
            clip = turned
        }
        defer { try? fm.removeItem(at: clip) }
        let defaults = try #require(UserDefaults(suiteName: "test.\(UUID().uuidString)"))
        let model = AppModel(defaults: defaults)
        model.settings.stabilize = true
        model.open(clip)
        for _ in 0..<300 where model.previewState != .ready { try await Task.sleep(for: .milliseconds(100)) }
        #expect(model.previewState == .ready, "\(model.previewState)")
        let preview = try await MediaInfo.probe(try #require(model.previewURL))
        #expect(rotated ? preview.height > preview.width : preview.width > preview.height, "\(preview)")
        #expect(min(preview.width, preview.height) == min(1080, PreviewQuality.recommended))
        model.close()   // not quit(): that would delete the temporary folder other tests are using
    }
}
