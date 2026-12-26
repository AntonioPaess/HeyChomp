import Foundation

/// O dinheiro na tela e no que a pessoa digita, no idioma do app. A moeda continua sendo o real.
extension Money {
    static func shown(_ value: Decimal, cents: Bool = false) -> String {
        AppLanguage.english
            ? value.formatted(.currency(code: "BRL").locale(AppLanguage.locale).precision(.fractionLength(cents ? 2 : 0)))
            : text(value, cents: cents)
    }

    /// O número pronto para editar num campo.
    static func editable(_ value: Decimal) -> String {
        AppLanguage.english ? "\(value)" : "\(value)".replacingOccurrences(of: ".", with: ",")
    }

    /// Em inglês "1,234" é mil duzentos e trinta e quatro; em português é um vírgula alguma coisa.
    static func entered(_ text: String, english: Bool = AppLanguage.english) -> Decimal? {
        guard english, text.contains(".") || text.firstMatch(of: /,\d{3}(?!\d)/) != nil else { return parse(text) }
        return parse(text.replacingOccurrences(of: ",", with: ""))
    }
}

extension StatementError {
    var shown: String { AppLanguage.english ? englishMessage : message }
}

extension MoneyCategory {
    var shown: String { AppLanguage.english ? englishTitle : title }
}

extension MoneyAccount.Kind {
    var shown: String { AppLanguage.english ? englishTitle : title }
}
