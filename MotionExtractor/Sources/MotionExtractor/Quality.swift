import Foundation

/// Output quality presets. The motion-extraction filters create new pixels, so the video
/// must be re-encoded — these presets control the libx264 quality/size trade-off (CRF +
/// encoder preset). Resolution and frame rate are always preserved.
enum Quality: String, CaseIterable, Identifiable {
    case high     = "High Quality"
    case standard = "Standard"
    case small    = "Smaller File"
    case lossless = "Lossless"

    var id: String { rawValue }

    /// Compact label for the segmented control (keeps it from overflowing a narrow sidebar).
    var shortLabel: String {
        switch self {
        case .high:     return "High"
        case .standard: return "Standard"
        case .small:    return "Small"
        case .lossless: return "Lossless"
        }
    }

    /// libx264 Constant Rate Factor (lower = better quality / larger file).
    var crf: Int {
        switch self {
        case .high:     return 16
        case .standard: return 18
        case .small:    return 23
        case .lossless: return 0
        }
    }

    /// VideoToolbox constant-quality value (`-q:v`, roughly 0–100, higher = better).
    /// Used by the hardware encoders, which have no CRF. Lossless maps to "near-lossless"
    /// since VideoToolbox does not offer a truly lossless mode.
    var videotoolboxQ: Int {
        switch self {
        case .high:     return 70
        case .standard: return 58
        case .small:    return 45
        case .lossless: return 100
        }
    }

    /// libx264 speed/efficiency preset.
    var preset: String {
        switch self {
        case .high:     return "slow"
        case .standard: return "medium"
        case .small:    return "medium"
        case .lossless: return "medium"
        }
    }

    var summary: String {
        switch self {
        case .high:     return "CRF 16, slow preset — visually near-lossless, larger files."
        case .standard: return "CRF 18, medium preset — high quality, balanced size (default)."
        case .small:    return "CRF 23, medium preset — smaller files, slightly softer."
        case .lossless: return "CRF 0 — lossless H.264, very large files."
        }
    }
}
