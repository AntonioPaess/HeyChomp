import Foundation

/// O idioma do app segue o do aparelho: português se for português, inglês em qualquer outro.
/// Compilado pelo iPhone, pelo Watch e pelos widgets.
nonisolated enum AppLanguage {
    static let english = isEnglish(Locale.preferredLanguages)
    /// Datas e números no idioma do app.
    static let locale = Locale(identifier: english ? "en_US" : "pt_BR")
    /// Fala: ouvir e ler em voz alta.
    static let speech = english ? "en-US" : "pt-BR"

    static func isEnglish(_ languages: [String]) -> Bool {
        !(languages.first ?? "en").lowercased().hasPrefix("pt")
    }
}

/// O mesmo texto nos dois idiomas, lado a lado.
nonisolated func tr(_ portuguese: @autoclosure () -> String, _ english: @autoclosure () -> String) -> String {
    AppLanguage.english ? english() : portuguese()
}
