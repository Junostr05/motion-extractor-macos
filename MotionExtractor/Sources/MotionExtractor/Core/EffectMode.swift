import Foundation

/// Formats a Double for an ffmpeg argument without trailing zeros (5.0 -> "5", 0.5 -> "0.5").
func ffmpegNumber(_ value: Double) -> String {
    if value == value.rounded() {
        return String(Int(value))
    }
    return String(format: "%g", value)
}

/// The four motion-extraction processing modes described in Posy's article.
///
/// Each mode maps the user's chosen Frame-Shift Amount `N` to an FFmpeg filter string.
/// The filtergraph is always wrapped `format=gbrp ... format=yuv420p` so that the
/// intermediate temporal mixing happens in a signed-friendly planar RGB space while the
/// final output is H.264-compatible.
enum EffectMode: String, CaseIterable, Identifiable {
    case rawBlack      = "Raw Black Subtraction"
    case neutralGrey   = "Neutral Grey (Posy)"
    case glowingMotion = "Glowing Motion"
    case lightTrails   = "Long-Exposure Light Trails"
    case decayTrails   = "Decay Motion Trails"
    case motionHeatmap = "Motion Heatmap"
    case edgeDetect    = "Edge Detection"
    case customBlend   = "Custom Blend"

    var id: String { rawValue }

    /// Localised display name (the raw value stays the persisted identifier).
    var title: String {
        switch self {
        case .rawBlack:      return L("Difference")
        case .neutralGrey:   return L("Neutral Grey")
        case .glowingMotion: return L("Glow")
        case .lightTrails:   return L("Light Trails")
        case .decayTrails:   return L("Fading Trails")
        case .motionHeatmap: return L("Heatmap")
        case .edgeDetect:    return L("Edges")
        case .customBlend:   return L("Custom Blend")
        }
    }

    /// Short one-line explanation shown in the UI.
    var summary: String {
        switch self {
        case .rawBlack:      return L("Movement lights up on black")
        case .neutralGrey:   return L("Still areas turn grey, movement shows its direction")
        case .glowingMotion: return L("Movement glows on top of itself")
        case .lightTrails:   return L("Bright objects leave long-exposure streaks")
        case .decayTrails:   return L("Movement leaves comet tails that fade")
        case .motionHeatmap: return L("Colour shows how much is moving")
        case .edgeDetect:    return L("Line drawing of outlines, not of motion")
        case .customBlend:   return L("Compare frames with any blend mode")
        }
    }

    /// A short, filesystem-safe token used when building default output filenames.
    var fileToken: String {
        switch self {
        case .rawBlack:      return "black"
        case .neutralGrey:   return "grey"
        case .glowingMotion: return "glow"
        case .lightTrails:   return "trails"
        case .decayTrails:   return "decay"
        case .motionHeatmap: return "heat"
        case .edgeDetect:    return "edge"
        case .customBlend:   return "blend"
        }
    }

    // MARK: - Capability flags (drive contextual UI + arg building)

    /// Whether the Frame-Shift control applies (effects that compare frames N apart).
    var usesFrameShift: Bool {
        switch self {
        case .lightTrails, .edgeDetect: return false
        default: return true
        }
    }

    /// Whether the graph contains a `blend` node → the overlay-opacity control applies.
    var hasBlendNode: Bool {
        switch self {
        case .rawBlack, .neutralGrey, .glowingMotion,
             .decayTrails, .motionHeatmap, .customBlend:
            return true
        case .lightTrails, .edgeDetect:
            return false
        }
    }

    var usesDecay: Bool { self == .lightTrails || self == .decayTrails }
    var usesBlur: Bool { self == .glowingMotion }
    var usesHeatmapPalette: Bool { self == .motionHeatmap }
    var usesEdgeMode: Bool { self == .edgeDetect }
    var usesBlendMode: Bool { self == .customBlend }

    // MARK: - Weight helpers

    /// `weightsCore(N)` = "-1" followed by (N-2) zeros and a trailing "1".
    ///
    /// Reproduces the document's example strings exactly:
    ///   N=3 -> "-1 0 1",  N=5 -> "-1 0 0 0 1".
    ///
    /// Note: the article's prose says "(N-1) zeros", but both of its worked example
    /// filter strings use (N-2) zeros with `frames=N`. We follow the concrete examples
    /// so that N=3 / N=5 produce the documented output verbatim.
    static func weightsCore(_ n: Int) -> String {
        let zeros = max(0, n - 2)
        var parts = ["-1"]
        parts.append(contentsOf: Array(repeating: "0", count: zeros))
        parts.append("1")
        return parts.joined(separator: " ")
    }

    /// `weightsDelay(N)` = "1" followed by (N-1) zeros.
    ///
    /// In `tmix` the first weight applies to the *oldest* frame in the window, so this
    /// selects the frame from N-1 steps ago — an N-1 frame delay used for raw subtraction.
    static func weightsDelay(_ n: Int) -> String {
        let zeros = max(0, n - 1)
        var parts = ["1"]
        parts.append(contentsOf: Array(repeating: "0", count: zeros))
        return parts.joined(separator: " ")
    }

    // MARK: - FFmpeg filter generation

    /// The complete FFmpeg filtergraph plus the flag it should be passed with.
    ///
    /// `usesFilterComplex == true`  -> pass via `-filter_complex` and `-map "[out]"`.
    /// `usesFilterComplex == false` -> pass via `-vf` (single linear chain, no map).
    struct FilterSpec {
        let graph: String
        let usesFilterComplex: Bool

        /// A copy with a `scale=<width>:-2,` stage prepended — used for fast low-res preview and
        /// thumbnail renders. All graphs begin with `format=gbrp`, so scaling applies first.
        func scaled(width: Int) -> FilterSpec {
            FilterSpec(graph: "scale=\(width):-2,\(graph)", usesFilterComplex: usesFilterComplex)
        }

        /// A copy with a `deshake` stabilization stage prepended (runs on the raw input, before
        /// scaling/effect). No-op when `on` is false. `strength` sets the deshake search range.
        func stabilized(_ on: Bool, strength: Double = 16) -> FilterSpec {
            guard on else { return self }
            // ffmpeg's deshake requires rx/ry to be a multiple of 16 — snap to the nearest (min 16).
            let s = max(16, Int((strength / 16).rounded()) * 16)
            return FilterSpec(graph: "deshake=rx=\(s):ry=\(s),\(graph)", usesFilterComplex: usesFilterComplex)
        }
    }

    /// SF Symbol shown until the thumbnail of the loaded video has rendered.
    var symbolName: String {
        switch self {
        case .rawBlack:      return "circle.righthalf.filled"
        case .neutralGrey:   return "circle.lefthalf.filled"
        case .glowingMotion: return "sparkles"
        case .lightTrails:   return "wind"
        case .decayTrails:   return "waveform.path"
        case .motionHeatmap: return "flame"
        case .edgeDetect:    return "square.dashed"
        case .customBlend:   return "square.on.square.intersection.dashed"
        }
    }

    // MARK: - Effect families (drive gain semantics + which composition tuners apply)

    /// Effects whose motion gain adjusts the `tmix` scale (default 2).
    var usesScaleGain: Bool { self == .neutralGrey || self == .glowingMotion }

    /// Effects built from a frame difference (support a noise floor + a ghost background).
    var isDifferenceFamily: Bool {
        switch self {
        case .rawBlack, .decayTrails, .motionHeatmap, .customBlend: return true
        default: return false
        }
    }

    var supportsNoiseFloor: Bool { isDifferenceFamily }
    var supportsPaletteInvert: Bool { self == .motionHeatmap }
    var supportsEdgeThresholds: Bool { self == .edgeDetect }
    var supportsBackground: Bool { self == .rawBlack || self == .decayTrails || self == .customBlend }

    /// `n` is the `tmix` window size (frames). The compared frames are `n − 1` apart.
    func filterSpec(frames n: Int, options o: EffectSettings = .default, outputScale: Double = 1) -> FilterSpec {
        let core = EffectMode.weightsCore(n)
        let opacity = EffectMode.blendOpacitySuffix(o.overlayOpacity)
        let pre = EffectMode.compositionPre(o)               // e.g. "hqdn3d=…," (source denoise)
        let post = EffectMode.compositionPost(self, o, outputScale) // e.g. "eq=…,hue=…," (grade/tint)
        let floor = EffectMode.floorStage(self, o)           // e.g. "lutyuv=…," (noise floor)
        let scaleVal = ffmpegNumber(2 * o.motionGain)        // scale-family gain

        let bg = o.backgroundMix
        switch self {
        case .rawBlack:
            let delay = EffectMode.weightsDelay(n)
            if bg > 0.001 {
                let graph = pre + EffectMode.diffWithBackground(
                    n: n, delay: delay, motionBlend: "difference", opacity: opacity,
                    floor: floor, motionExtra: "", post: post, bg: bg)
                return FilterSpec(graph: graph, usesFilterComplex: true)
            }
            let graph = pre + "format=gbrp,split[v1][v2];"
                + "[v2]tmix=frames=\(n):weights=\(delay)[d];"
                + "[v1][d]blend=all_mode=difference\(opacity),\(floor)\(post)format=yuv420p[out]"
            return FilterSpec(graph: graph, usesFilterComplex: true)

        case .neutralGrey:
            let graph = pre + "format=gbrp,split[v1][v2];"
                + "[v1]tmix=frames=\(n):weights=\(core):scale=\(scaleVal)[ov1];"
                + "[v2][ov1]blend=all_mode=multiply128\(opacity),\(post)format=yuv420p[out]"
            return FilterSpec(graph: graph, usesFilterComplex: true)

        case .glowingMotion:
            let sigma = ffmpegNumber(o.blurSigma)
            let graph = pre + "format=gbrp,split[v1][v2];"
                + "[v1]tmix=frames=\(n):weights=\(core):scale=\(scaleVal)[ov1];"
                + "[ov1]gblur=steps=\(o.blurSteps):sigma=\(sigma)[ov2];"
                + "[v2][ov2]blend=all_mode=addition\(opacity),\(post)format=yuv420p[out]"
            return FilterSpec(graph: graph, usesFilterComplex: true)

        case .lightTrails:
            let decay = EffectMode.decayValue(o)
            let graph = pre + "format=gbrp,lagfun=decay=\(decay),\(post)format=yuv420p"
            return FilterSpec(graph: graph, usesFilterComplex: false)

        case .decayTrails:
            let delay = EffectMode.weightsDelay(n)
            let decay = EffectMode.decayValue(o)
            if bg > 0.001 {
                let graph = pre + EffectMode.diffWithBackground(
                    n: n, delay: delay, motionBlend: "difference", opacity: opacity,
                    floor: floor, motionExtra: "lagfun=decay=\(decay),", post: post, bg: bg)
                return FilterSpec(graph: graph, usesFilterComplex: true)
            }
            let graph = pre + "format=gbrp,split[v1][v2];"
                + "[v2]tmix=frames=\(n):weights=\(delay)[d];"
                + "[v1][d]blend=all_mode=difference\(opacity)[m];"
                + "[m]\(floor)lagfun=decay=\(decay),\(post)format=yuv420p[out]"
            return FilterSpec(graph: graph, usesFilterComplex: true)

        case .motionHeatmap:
            let delay = EffectMode.weightsDelay(n)
            let invert = o.paletteInvert ? "negate," : ""
            // pseudocolor needs a luma plane to emit color, so convert to yuv420p first; the noise
            // floor + invert apply to the intensity BEFORE the color map, grading after.
            let graph = pre + "format=gbrp,split[v1][v2];"
                + "[v2]tmix=frames=\(n):weights=\(delay)[d];"
                + "[v1][d]blend=all_mode=difference\(opacity),format=yuv420p,"
                + "\(floor)\(invert)pseudocolor=preset=\(o.heatmapPalette.preset),\(post)format=yuv420p[out]"
            return FilterSpec(graph: graph, usesFilterComplex: true)

        case .edgeDetect:
            let graph = pre + "format=gbrp,edgedetect=mode=\(o.edgeMode.mode)\(EffectMode.edgeThresholds(o)),"
                + "\(post)format=yuv420p"
            return FilterSpec(graph: graph, usesFilterComplex: false)

        case .customBlend:
            let delay = EffectMode.weightsDelay(n)
            if bg > 0.001 {
                let graph = pre + EffectMode.diffWithBackground(
                    n: n, delay: delay, motionBlend: o.blendMode.mode, opacity: opacity,
                    floor: floor, motionExtra: "", post: post, bg: bg)
                return FilterSpec(graph: graph, usesFilterComplex: true)
            }
            let graph = pre + "format=gbrp,split[v1][v2];"
                + "[v2]tmix=frames=\(n):weights=\(delay)[d];"
                + "[v1][d]blend=all_mode=\(o.blendMode.mode)\(opacity),\(floor)\(post)format=yuv420p[out]"
            return FilterSpec(graph: graph, usesFilterComplex: true)
        }
    }

    /// Builds a difference-family graph that composites the motion over a dimmed ghost of the
    /// original (background mix). `bg` in 0…1 sets the original's brightness behind the motion.
    private static func diffWithBackground(n: Int, delay: String, motionBlend: String,
                                           opacity: String, floor: String, motionExtra: String,
                                           post: String, bg: Double) -> String {
        let b = ffmpegNumber(bg)
        return "format=gbrp,split=3[v1][v2][v3];"
            + "[v2]tmix=frames=\(n):weights=\(delay)[d];"
            + "[v1][d]blend=all_mode=\(motionBlend)\(opacity),\(floor)\(motionExtra)format=gbrp[mo];"
            + "[v3]colorchannelmixer=rr=\(b):gg=\(b):bb=\(b)[bgd];"
            + "[bgd][mo]blend=all_mode=addition,\(post)format=yuv420p[out]"
    }

    // MARK: - Composition-stage builders

    /// Source pre-processing (before the effect): denoise. Empty when unused.
    private static func compositionPre(_ o: EffectSettings) -> String {
        guard o.denoise > 0.1 else { return "" }
        let s = ffmpegNumber(o.denoise)
        let t = ffmpegNumber(o.denoise * 1.5)
        return "hqdn3d=\(s):\(s):\(t):\(t),"
    }

    /// Post grading: gamma/contrast/saturation + hue tint. Non-scale-gain effects fold their
    /// motion gain into the contrast. Empty (no-op) at defaults.
    private static func compositionPost(_ effect: EffectMode, _ o: EffectSettings, _ outputScale: Double) -> String {
        var parts: [String] = []
        let contrast = o.contrast * (effect.usesScaleGain ? 1.0 : o.motionGain)
        if abs(o.gamma - 1) > 0.001 || abs(contrast - 1) > 0.001 || abs(o.saturation - 1) > 0.001 {
            parts.append("eq=gamma=\(ffmpegNumber(o.gamma)):contrast=\(ffmpegNumber(contrast)):saturation=\(ffmpegNumber(o.saturation))")
        }
        if abs(o.tintHue) > 0.5 { parts.append("hue=h=\(ffmpegNumber(o.tintHue))") }
        if outputScale < 0.999, outputScale > 0.05 {
            parts.append("scale=trunc(iw*\(ffmpegNumber(outputScale))/2)*2:-2")
        }
        return parts.isEmpty ? "" : parts.joined(separator: ",") + ","
    }

    /// Noise floor: zero out motion whose luma is below the threshold (difference family only).
    private static func floorStage(_ effect: EffectMode, _ o: EffectSettings) -> String {
        guard effect.isDifferenceFamily, o.noiseFloor > 0.5 else { return "" }
        return "lutyuv=y=gte(val\\,\(ffmpegNumber(o.noiseFloor)))*val,"
    }

    /// Edge thresholds appended only when they differ from ffmpeg's defaults.
    private static func edgeThresholds(_ o: EffectSettings) -> String {
        guard abs(o.edgeLow - 0.078) > 0.001 || abs(o.edgeHigh - 0.196) > 0.001 else { return "" }
        return ":low=\(ffmpegNumber(o.edgeLow)):high=\(ffmpegNumber(o.edgeHigh))"
    }

    /// The `lagfun` decay to use: 1 (never fade — permanent accumulation) when the
    /// accumulate option is on, otherwise the user's persistence value.
    private static func decayValue(_ options: EffectSettings) -> String {
        options.accumulate ? "1" : ffmpegNumber(options.decay)
    }

    /// Returns ":all_opacity=<v>" for reduced strength, or "" at full strength (1.0).
    private static func blendOpacitySuffix(_ opacity: Double) -> String {
        if opacity >= 0.999 { return "" }
        return ":all_opacity=\(ffmpegNumber(max(0, opacity)))"
    }
}
