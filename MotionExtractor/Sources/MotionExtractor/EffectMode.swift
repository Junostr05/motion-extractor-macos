import Foundation

/// Tunable parameters for the effects. Defaults reproduce the document's example filter
/// strings verbatim (sigma 5, steps 6, opacity 1.0 ⇒ no `all_opacity` suffix).
struct EffectOptions {
    var blurSigma: Double = 5      // Glowing: Gaussian blur strength
    var blurSteps: Int = 6         // Glowing: blur quality/iterations
    var overlayOpacity: Double = 1 // blend effect strength via blend all_opacity
    var decay: Double = 0.95       // Light/Decay trails: lagfun persistence (0…1)
    /// Light/Decay trails: never fade — trails build up permanently (lagfun decay = 1,
    /// i.e. a running maximum, so anything that ever lit up stays lit).
    var accumulate: Bool = false
    var heatmapPalette: HeatmapPalette = .turbo
    var edgeMode: EdgeMode = .colormix
    var blendMode: BlendMode = .difference

    static let `default` = EffectOptions()
}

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

    /// Short one-line explanation shown in the UI.
    var summary: String {
        switch self {
        case .rawBlack:
            return "Absolute frame difference — movement appears over a black background."
        case .neutralGrey:
            return "Static pixels shift to neutral grey; movement reveals direction (Posy style)."
        case .glowingMotion:
            return "Extracted motion is blurred and added back to create a glowing trail."
        case .lightTrails:
            return "Long-exposure look — bright moving objects leave persistent light streaks."
        case .decayTrails:
            return "Motion leaves glowing comet trails that fade over time (phosphor/echo)."
        case .motionHeatmap:
            return "Motion intensity mapped to false color — hot = lots of movement."
        case .edgeDetect:
            return "Line-art / sketch rendering of structure and outlines (not motion)."
        case .customBlend:
            return "Frame difference through any blend mode — experiment with creative looks."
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
        /// scaling/effect). No-op when `on` is false.
        func stabilized(_ on: Bool) -> FilterSpec {
            on ? FilterSpec(graph: "deshake,\(graph)", usesFilterComplex: usesFilterComplex) : self
        }
    }

    /// SF Symbol used as the effect's gallery-tile fallback (before a thumbnail renders).
    var symbolName: String {
        switch self {
        case .rawBlack:      return "circle.righthalf.filled"
        case .neutralGrey:   return "circle.lefthalf.filled"
        case .glowingMotion: return "sparkles"
        case .lightTrails:   return "wind"
        case .decayTrails:   return "waveform.path"
        case .motionHeatmap: return "flame"
        case .edgeDetect:    return "square.dashed"
        case .customBlend:   return "slider.horizontal.3"
        }
    }

    /// Compact tile label for the effect gallery.
    var shortName: String {
        switch self {
        case .rawBlack:      return "Black"
        case .neutralGrey:   return "Grey"
        case .glowingMotion: return "Glow"
        case .lightTrails:   return "Light trails"
        case .decayTrails:   return "Decay"
        case .motionHeatmap: return "Heatmap"
        case .edgeDetect:    return "Edge"
        case .customBlend:   return "Blend"
        }
    }

    /// `n` is the `tmix` window size (frames). The compared frames are `n − 1` apart.
    func filterSpec(frames n: Int, options: EffectOptions = .default) -> FilterSpec {
        let core = EffectMode.weightsCore(n)
        // Opacity only alters the graph when it differs from full strength, so default
        // settings keep the documented strings byte-identical.
        let opacity = EffectMode.blendOpacitySuffix(options.overlayOpacity)
        switch self {
        case .rawBlack:
            let delay = EffectMode.weightsDelay(n)
            let graph = "format=gbrp,split[v1][v2];"
                + "[v2]tmix=frames=\(n):weights=\(delay)[d];"
                + "[v1][d]blend=all_mode=difference\(opacity),format=yuv420p[out]"
            return FilterSpec(graph: graph, usesFilterComplex: true)

        case .neutralGrey:
            let graph = "format=gbrp,split[v1][v2];"
                + "[v1]tmix=frames=\(n):weights=\(core):scale=2[ov1];"
                + "[v2][ov1]blend=all_mode=multiply128\(opacity),format=yuv420p[out]"
            return FilterSpec(graph: graph, usesFilterComplex: true)

        case .glowingMotion:
            let sigma = ffmpegNumber(options.blurSigma)
            let graph = "format=gbrp,split[v1][v2];"
                + "[v1]tmix=frames=\(n):weights=\(core):scale=2[ov1];"
                + "[ov1]gblur=steps=\(options.blurSteps):sigma=\(sigma)[ov2];"
                + "[v2][ov2]blend=all_mode=addition\(opacity),format=yuv420p[out]"
            return FilterSpec(graph: graph, usesFilterComplex: true)

        case .lightTrails:
            // lagfun keeps bright pixels → long-exposure light streaks. No tmix/blend.
            let decay = EffectMode.decayValue(options)
            let graph = "format=gbrp,lagfun=decay=\(decay),format=yuv420p"
            return FilterSpec(graph: graph, usesFilterComplex: false)

        case .decayTrails:
            let delay = EffectMode.weightsDelay(n)
            let decay = EffectMode.decayValue(options)
            let graph = "format=gbrp,split[v1][v2];"
                + "[v2]tmix=frames=\(n):weights=\(delay)[d];"
                + "[v1][d]blend=all_mode=difference\(opacity)[m];"
                + "[m]lagfun=decay=\(decay),format=yuv420p[out]"
            return FilterSpec(graph: graph, usesFilterComplex: true)

        case .motionHeatmap:
            let delay = EffectMode.weightsDelay(n)
            // pseudocolor must read a luma plane to emit color — feeding it `format=gray`
            // yields a grey result (it can't write chroma into a single-plane gray format),
            // so convert to yuv420p first and let the Y channel (motion intensity) drive the map.
            let graph = "format=gbrp,split[v1][v2];"
                + "[v2]tmix=frames=\(n):weights=\(delay)[d];"
                + "[v1][d]blend=all_mode=difference\(opacity),format=yuv420p,"
                + "pseudocolor=preset=\(options.heatmapPalette.preset),format=yuv420p[out]"
            return FilterSpec(graph: graph, usesFilterComplex: true)

        case .edgeDetect:
            let graph = "format=gbrp,edgedetect=mode=\(options.edgeMode.mode),format=yuv420p"
            return FilterSpec(graph: graph, usesFilterComplex: false)

        case .customBlend:
            let delay = EffectMode.weightsDelay(n)
            let graph = "format=gbrp,split[v1][v2];"
                + "[v2]tmix=frames=\(n):weights=\(delay)[d];"
                + "[v1][d]blend=all_mode=\(options.blendMode.mode)\(opacity),format=yuv420p[out]"
            return FilterSpec(graph: graph, usesFilterComplex: true)
        }
    }

    /// The `lagfun` decay to use: 1 (never fade — permanent accumulation) when the
    /// accumulate option is on, otherwise the user's persistence value.
    private static func decayValue(_ options: EffectOptions) -> String {
        options.accumulate ? "1" : ffmpegNumber(options.decay)
    }

    /// Returns ":all_opacity=<v>" for reduced strength, or "" at full strength (1.0).
    private static func blendOpacitySuffix(_ opacity: Double) -> String {
        if opacity >= 0.999 { return "" }
        return ":all_opacity=\(ffmpegNumber(max(0, opacity)))"
    }
}
