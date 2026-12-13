import Foundation

/// False-colour palette for the Heatmap effect (ffmpeg `pseudocolor=preset=…`).
enum HeatmapPalette: String, CaseIterable, Identifiable, Codable {
    case turbo, viridis, magma, inferno, plasma
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var preset: String { rawValue }
}

/// Mode for the Edges effect (ffmpeg `edgedetect=mode=…`).
enum EdgeMode: String, CaseIterable, Identifiable, Codable {
    case colormix, wires, canny
    var id: String { rawValue }
    var title: String {
        switch self {
        case .colormix: return L("Colour")
        case .wires:    return L("Wires")
        case .canny:    return L("Canny")
        }
    }
    var mode: String { rawValue }
}

/// Blend modes offered by Custom Blend — the subset of ffmpeg's modes with distinct motion looks.
enum BlendMode: String, CaseIterable, Identifiable, Codable {
    case difference, addition, subtract, multiply, screen
    case lighten, darken, exclusion, negation
    case phoenix, grainextract, vividlight, hardmix

    var id: String { rawValue }
    var title: String {
        switch self {
        case .difference:   return L("Difference")
        case .addition:     return L("Addition")
        case .subtract:     return L("Subtract")
        case .multiply:     return L("Multiply")
        case .screen:       return L("Screen")
        case .lighten:      return L("Lighten")
        case .darken:       return L("Darken")
        case .exclusion:    return L("Exclusion")
        case .negation:     return L("Negation")
        case .phoenix:      return "Phoenix"
        case .grainextract: return L("Grain Extract")
        case .vividlight:   return L("Vivid Light")
        case .hardmix:      return L("Hard Mix")
        }
    }
    var mode: String { rawValue }
}

/// Everything that determines how the picture looks. One value type: persisted, stored in
/// presets and registered for Undo as a whole.
struct EffectSettings: Codable, Equatable {
    /// Distance between the compared frames (1 = neighbouring frames).
    var frameShift: Double = 2
    var overlayOpacity: Double = 1
    var blurSigma: Double = 5
    var blurSteps: Int = 6
    var decay: Double = 0.95
    /// Trails never fade (lagfun decay = 1).
    var accumulate: Bool = false
    var heatmapPalette: HeatmapPalette = .turbo
    var edgeMode: EdgeMode = .colormix
    var blendMode: BlendMode = .difference

    // Fine tuning. Defaults are no-ops, so the documented filter strings stay byte-identical.
    var motionGain: Double = 1
    var noiseFloor: Double = 0
    var gamma: Double = 1
    var contrast: Double = 1
    var saturation: Double = 1
    var tintHue: Double = 0
    var denoise: Double = 0
    var edgeLow: Double = 0.078
    var edgeHigh: Double = 0.196
    var paletteInvert: Bool = false
    var backgroundMix: Double = 0

    // Source
    var stabilize: Bool = false
    var deshakeStrength: Double = 16

    /// The tmix window handed to ffmpeg: shift + 1.
    var windowFrames: Int { max(1, min(59, Int(frameShift.rounded()))) + 1 }

    static let `default` = EffectSettings()
}

extension EffectSettings {
    /// Decodes leniently so that settings written by another version never get lost.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        let d = EffectSettings()
        frameShift = read(.frameShift, d.frameShift)
        overlayOpacity = read(.overlayOpacity, d.overlayOpacity)
        blurSigma = read(.blurSigma, d.blurSigma)
        blurSteps = read(.blurSteps, d.blurSteps)
        decay = read(.decay, d.decay)
        accumulate = read(.accumulate, d.accumulate)
        heatmapPalette = read(.heatmapPalette, d.heatmapPalette)
        edgeMode = read(.edgeMode, d.edgeMode)
        blendMode = read(.blendMode, d.blendMode)
        motionGain = read(.motionGain, d.motionGain)
        noiseFloor = read(.noiseFloor, d.noiseFloor)
        gamma = read(.gamma, d.gamma)
        contrast = read(.contrast, d.contrast)
        saturation = read(.saturation, d.saturation)
        tintHue = read(.tintHue, d.tintHue)
        denoise = read(.denoise, d.denoise)
        edgeLow = read(.edgeLow, d.edgeLow)
        edgeHigh = read(.edgeHigh, d.edgeHigh)
        paletteInvert = read(.paletteInvert, d.paletteInvert)
        backgroundMix = read(.backgroundMix, d.backgroundMix)
        stabilize = read(.stabilize, d.stabilize)
        deshakeStrength = read(.deshakeStrength, d.deshakeStrength)
    }
}

extension EffectMode {
    /// The complete filter graph for these settings, stabilisation and preview scaling included.
    func spec(_ settings: EffectSettings, outputScale: Double = 1, previewWidth: Int? = nil) -> FilterSpec {
        var spec = filterSpec(frames: settings.windowFrames, options: settings, outputScale: outputScale)
        if let previewWidth { spec = spec.scaled(width: previewWidth) }
        return spec.stabilized(settings.stabilize, strength: settings.deshakeStrength)
    }
}
