import Foundation

enum UpdatePolicy: String, CaseIterable, Identifiable {
    /// Nothing is contacted unless the user asks.
    case off
    /// Look at startup and say when something is new.
    case notify
    /// Look at startup and install.
    case automatic
    var id: String { rawValue }
}

/// UserDefaults keys, shared by the model and the `@AppStorage` settings views.
enum Pref {
    static let updatePolicy = "updatePolicy"
    static let welcomed = "welcomed2"
    static let tourSeen = "tourSeen"
    static let languageChosen = "languageChosen"
    static let edgeLines = "edgeLinesDefault"
    static let previewHeight = "pref.previewHeight"
    static let previewSeconds = "pref.previewSeconds"
    static let livePreview = "autoPreviewEnabled"
    static let effect = "effect"
    static let settings = "settings2"
    static let presets = "presets"
    static let inspector = "showInspector"
    static let exportDirectory = "lastOutputDirectory"
    static let exportKind = "export.kind", encoder = "encoder", quality = "quality", audio = "audioMode"
    static let scale = "pref.outputScale", fps = "pref.fps"

    /// Lines replaced colour as the edge style's default: applied once to what was saved before.
    static func adoptEdgeLines(_ settings: inout EffectSettings, _ defaults: UserDefaults) {
        guard !defaults.bool(forKey: edgeLines) else { return }
        defaults.set(true, forKey: edgeLines)
        if settings.edgeMode == .colormix { settings.edgeMode = .wires }
    }

    /// Reads the settings, taking over the single keys that 1.x wrote.
    static func loadSettings(_ defaults: UserDefaults) -> EffectSettings {
        if let data = defaults.data(forKey: settings),
           let value = try? JSONDecoder().decode(EffectSettings.self, from: data) { return value }
        var old: [String: Any] = [:]
        let keys = ["overlayOpacity", "blurSigma", "blurSteps", "decay", "accumulate", "heatmapPalette", "edgeMode",
                    "blendMode", "motionGain", "noiseFloor", "gamma", "contrast", "saturation", "tintHue", "denoise",
                    "edgeLow", "edgeHigh", "paletteInvert", "backgroundMix", "stabilize", "deshakeStrength"]
        for key in keys { old[key] = defaults.object(forKey: key) }
        old["frameShift"] = defaults.object(forKey: "frameShiftV2")
        for key in ["accumulate", "paletteInvert", "stabilize"] {
            if let n = old[key] as? NSNumber { old[key] = n.boolValue }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: old),
              let value = try? JSONDecoder().decode(EffectSettings.self, from: data) else { return .default }
        return value
    }
}
