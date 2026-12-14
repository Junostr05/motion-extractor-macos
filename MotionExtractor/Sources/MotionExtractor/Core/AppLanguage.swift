import Foundation

/// The languages the app ships with. A choice is stored the way macOS stores a per-app
/// language, so it also applies to menus and file dialogs after a restart.
enum AppLanguage: String, CaseIterable, Identifiable {
    case german = "de", english = "en"

    var id: String { rawValue }
    /// Each language is named in itself.
    var title: String { self == .german ? "Deutsch" : "English" }

    /// The language the app is showing right now.
    static var current: AppLanguage {
        Bundle.main.preferredLocalizations.first?.hasPrefix("de") == true ? .german : .english
    }

    func store(in defaults: UserDefaults) {
        defaults.set([rawValue], forKey: "AppleLanguages")
    }
}
