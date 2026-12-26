import Foundation
import ObjectiveC

/// O idioma do app inteiro: telas, avisos, datas, fala e respostas. Uma escolha só, em Ajustes, Geral.
/// Sem escolha, vale o idioma do aparelho.
enum AppLanguage {
    static let key = "activation.voiceLanguage"

    /// Só para testes e prévias: fixa o idioma de um trecho, sem mexer na escolha guardada.
    @TaskLocal static var fixed: Bool?

    static var english: Bool {
        if let fixed { return fixed }
        guard let saved = UserDefaults.standard.string(forKey: key) else { return CompanionIntroductionLanguage.device() == .english }
        return saved.hasPrefix("en")
    }
    static var locale: Locale { Locale(identifier: english ? "en_US" : "pt_BR") }

    /// Textos do catálogo pedidos fora das telas seguem a escolha na hora, sem reabrir o app.
    static func followInBundle() {
        guard !(Bundle.main is ChosenLanguageBundle) else { return }
        object_setClass(Bundle.main, ChosenLanguageBundle.self)
        tellSystem()
    }

    /// Janelas do próprio macOS (abrir, salvar, menus) só trocam na próxima abertura.
    static func tellSystem() {
        let order = english ? ["en", "pt-BR"] : ["pt-BR", "en"]
        if UserDefaults.standard.stringArray(forKey: "AppleLanguages") != order { UserDefaults.standard.set(order, forKey: "AppleLanguages") }
    }
}

/// O texto no idioma do app.
func tr(_ portuguese: @autoclosure () -> String, _ english: @autoclosure () -> String) -> String {
    AppLanguage.english ? english() : portuguese()
}

private final class ChosenLanguageBundle: Bundle, @unchecked Sendable {
    private static let tables: [Bool: Bundle] = [true: "en", false: "pt-BR"].compactMapValues {
        Bundle.main.path(forResource: $0, ofType: "lproj").flatMap(Bundle.init(path:))
    }
    override func localizedString(forKey key: String, value: String?, table: String?) -> String {
        guard let chosen = Self.tables[AppLanguage.english] else { return super.localizedString(forKey: key, value: value, table: table) }
        return chosen.localizedString(forKey: key, value: value, table: table)
    }
}

// MARK: Datas e números

// `formatted` sem idioma dito segue o app, e não o sistema. Estas versões, mais específicas, ganham das do Foundation.
extension Date {
    func formatted(_ style: Date.FormatStyle) -> String {
        (style.locale == .autoupdatingCurrent ? style.locale(AppLanguage.locale) : style).format(self)
    }
    func formatted(date: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle) -> String {
        Date.FormatStyle(date: date, time: time, locale: AppLanguage.locale).format(self)
    }
    func formatted(_ style: Date.RelativeFormatStyle) -> String {
        var style = style
        if style.locale == .autoupdatingCurrent { style.locale = AppLanguage.locale }
        return style.format(self)
    }
}
extension Int {
    func formatted() -> String { IntegerFormatStyle<Int>(locale: AppLanguage.locale).format(self) }
    func formatted(_ style: IntegerFormatStyle<Int>) -> String {
        (style.locale == .autoupdatingCurrent ? style.locale(AppLanguage.locale) : style).format(self)
    }
}
extension Double {
    func formatted(_ style: FloatingPointFormatStyle<Double>) -> String {
        (style.locale == .autoupdatingCurrent ? style.locale(AppLanguage.locale) : style).format(self)
    }
    func formatted(_ style: FloatingPointFormatStyle<Double>.Percent) -> String {
        (style.locale == .autoupdatingCurrent ? style.locale(AppLanguage.locale) : style).format(self)
    }
    func formatted(_ style: FloatingPointFormatStyle<Double>.Currency) -> String {
        (style.locale == .autoupdatingCurrent ? style.locale(AppLanguage.locale) : style).format(self)
    }
}
