import Foundation

/// A named effect with its settings.
struct Preset: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var effect: String
    var settings: EffectSettings

    init(id: UUID = UUID(), name: String, effect: String, settings: EffectSettings) {
        self.id = id
        self.name = name
        self.effect = effect
        self.settings = settings
    }

    /// Presets saved by 1.x stored every setting next to the name instead of nested.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        effect = try c.decode(String.self, forKey: .effect)
        settings = try c.decodeIfPresent(EffectSettings.self, forKey: .settings)
            ?? EffectSettings(from: decoder)
    }

    private enum CodingKeys: String, CodingKey { case id, name, effect, settings }
}
