import SwiftUI

/// The very first question, asked before setup and tour so both appear in the right language.
/// It is written in both languages on purpose.
struct LanguageSheet: View {
    let model: AppModel
    @State private var language = AppLanguage.current

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "globe")
                .font(.system(size: 34))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(verbatim: "Sprache · Language").font(.title2.bold())
            Picker(selection: $language) {
                ForEach(AppLanguage.allCases) { Text(verbatim: $0.title).tag($0) }
            } label: {
                Text(verbatim: "Sprache · Language")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 240)
            Text(verbatim: language == .german
                 ? "Du kannst das später in den Einstellungen ändern."
                 : "You can change this later in Settings.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Button {
                model.chooseLanguage(language)
            } label: {
                Text(verbatim: language == .german ? "Weiter" : "Continue")
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(28)
        .frame(width: 380)
        .interactiveDismissDisabled()
    }
}
