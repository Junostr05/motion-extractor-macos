import Foundation

/// A saved combination of effect + all its parameters, recallable by name.
struct Preset: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String

    var effect: String
    var frameShift: Double
    var overlayOpacity: Double
    var blurSigma: Double
    var blurSteps: Double
    var decay: Double
    var heatmapPalette: String
    var edgeMode: String
    var blendMode: String

    // Composition tuners (optional so presets saved before v1.3 still decode).
    var motionGain: Double? = nil
    var noiseFloor: Double? = nil
    var gamma: Double? = nil
    var contrast: Double? = nil
    var saturation: Double? = nil
    var tintHue: Double? = nil
    var denoise: Double? = nil
    var paletteInvert: Bool? = nil
}
