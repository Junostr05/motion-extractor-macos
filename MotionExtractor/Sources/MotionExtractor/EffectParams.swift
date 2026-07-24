import Foundation

/// False-color palette for the Motion Heatmap effect (maps to ffmpeg `pseudocolor=preset=…`).
enum HeatmapPalette: String, CaseIterable, Identifiable {
    case turbo, viridis, magma, inferno, plasma
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    /// The ffmpeg pseudocolor preset token.
    var preset: String { rawValue }
}

/// Mode for the Edge Detection effect (maps to ffmpeg `edgedetect=mode=…`).
enum EdgeMode: String, CaseIterable, Identifiable {
    case colormix
    case wires
    case canny

    var id: String { rawValue }
    var label: String {
        switch self {
        case .colormix: return "Color mix"
        case .wires:    return "Wires"
        case .canny:    return "Canny"
        }
    }
    var mode: String { rawValue }
}

/// Blend mode for the Custom Blend explorer (maps to ffmpeg `blend=all_mode=…`).
/// A curated subset of ffmpeg's ~30 modes that produce visibly distinct motion looks.
enum BlendMode: String, CaseIterable, Identifiable {
    case difference, addition, subtract, multiply, screen
    case lighten, darken, exclusion, negation
    case phoenix, grainextract, vividlight, hardmix

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    /// The ffmpeg blend all_mode token.
    var mode: String { rawValue }
}
