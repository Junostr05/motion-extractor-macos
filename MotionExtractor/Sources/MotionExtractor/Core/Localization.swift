import Foundation

/// Looks a user-facing string up in the app bundle's Localizable.strings (English text is the key).
func L(_ key: String.LocalizationValue) -> String {
    String(localized: key)
}
