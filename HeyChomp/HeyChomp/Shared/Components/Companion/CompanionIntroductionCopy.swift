import Foundation

enum CompanionIntroductionLanguage: String, CaseIterable, Identifiable {
    case english = "en", portuguese = "pt-BR"
    var id: String { rawValue }
    var name: String { self == .english ? "English" : "Português (Brasil)" }
    var voiceCode: String { self == .english ? "en_US" : "pt_BR" }
    /// Aparelho em português, do Brasil ou de Portugal: português do Brasil. Qualquer outro idioma: inglês.
    static func device(_ preferred: [String] = Locale.preferredLanguages) -> Self {
        let code = preferred.first?.lowercased().split(whereSeparator: { "-_".contains($0) }).first
        return code == "pt" ? .portuguese : .english
    }
}

