import Foundation

/// A moeda e as medidas que a pessoa escolheu em Ajustes › Geral. Só muda como o valor aparece:
/// o que está guardado continua na unidade de origem. Contas da Elinor ficam na moeda do banco.
enum DisplayCurrency: String, CaseIterable, Identifiable, Sendable {
    case brl = "BRL", usd = "USD", eur = "EUR", gbp = "GBP"
    var id: String { rawValue }
    var symbol: String { switch self { case .brl: "R$"; case .usd: "US$"; case .eur: "€"; case .gbp: "£" } }
    func title(_ en: Bool) -> String {
        switch self {
        case .brl: "Real (R$)"
        case .usd: en ? "US dollar (US$)" : "Dólar (US$)"
        case .eur: "Euro (€)"
        case .gbp: en ? "Pound sterling (£)" : "Libra esterlina (£)"
        }
    }
}

enum DisplayMeasure: String, CaseIterable, Identifiable, Sendable {
    case metric, imperial
    var id: String { rawValue }
    func title(_ en: Bool) -> String { self == .metric ? "kg, km, °C" : en ? "lb, oz, mi, °F" : "libra, onça, milha, °F" }
}

struct DisplayUnits {
    static let currencyKey = "units.currency", measureKey = "units.measure", ratesKey = "units.rates"
    var defaults: UserDefaults = .standard
    var locale: Locale = .current

    /// Sem escolha feita, vale a região do aparelho.
    var currency: DisplayCurrency {
        defaults.string(forKey: Self.currencyKey).flatMap(DisplayCurrency.init(rawValue:)) ?? locale.currency.flatMap { DisplayCurrency(rawValue: $0.identifier) } ?? .usd
    }
    var measure: DisplayMeasure {
        defaults.string(forKey: Self.measureKey).flatMap(DisplayMeasure.init(rawValue:)) ?? (locale.measurementSystem == .us ? .imperial : .metric)
    }

    // MARK: Dinheiro

    /// Quanto vale um dólar em cada moeda, na última cotação lida.
    func rate(_ currency: DisplayCurrency) -> Decimal? {
        if currency == .usd { return 1 }
        return (defaults.dictionary(forKey: Self.ratesKey)?[currency.rawValue] as? String).flatMap { Decimal(string: $0) }.flatMap { $0 > 0 ? $0 : nil }
    }
    func setRate(_ rate: Decimal?, _ currency: DisplayCurrency) {
        guard let rate, rate > 0, self.rate(currency) != rate else { return }
        var all = defaults.dictionary(forKey: Self.ratesKey) ?? [:]
        all[currency.rawValue] = "\(rate)"; defaults.set(all, forKey: Self.ratesKey)
    }
    /// A moeda em que um valor sai de verdade: sem cotação, ele fica na de origem em vez de inventar.
    func shown(from origin: DisplayCurrency) -> DisplayCurrency { currency == origin || (rate(origin) != nil && rate(currency) != nil) ? currency : origin }
    func convert(_ value: Decimal, from origin: DisplayCurrency) -> Decimal { convert(value, from: origin, to: shown(from: origin)) }
    func convert(_ value: Decimal, from origin: DisplayCurrency, to target: DisplayCurrency) -> Decimal {
        guard origin != target, let from = rate(origin), let to = rate(target) else { return value }
        return value / from * to
    }
    func money(_ value: Decimal, from origin: DisplayCurrency) -> String {
        let target = shown(from: origin), value = convert(value, from: origin), cent = Decimal(string: "0.01")!
        return value > 0 && value < cent ? "< " + Self.text(cent, target, english: english) : Self.text(value, target, english: english)
    }
    /// Um limite redondo aparece sem centavos.
    func round(_ value: Decimal, from origin: DisplayCurrency) -> String {
        let target = shown(from: origin), value = convert(value, from: origin)
        return Self.text(value, target, english: english, cents: value != Self.whole(value))
    }
    private var english: Bool { (defaults.string(forKey: "appearance.introductionLanguage").flatMap(CompanionIntroductionLanguage.init(rawValue:)) ?? .device()) == .english }
    private static func whole(_ value: Decimal) -> Decimal { var from = value, to = Decimal(); NSDecimalRound(&to, &from, 0, .plain); return to }
    static func text(_ value: Decimal, _ currency: DisplayCurrency, english: Bool, cents: Bool = true) -> String {
        currency.symbol + "\u{a0}" + value.formatted(.number.precision(.fractionLength(cents ? 2 : 0)).locale(Locale(identifier: english ? "en_US" : "pt_BR")))
    }

    // MARK: Medidas

    func degrees(_ celsius: Double) -> Int { Int((measure == .imperial ? celsius * 9 / 5 + 32 : celsius).rounded()) }
    var degreeSymbol: String { measure == .imperial ? "°F" : "°C" }
    var degreeName: String { measure == .imperial ? "Fahrenheit" : "Celsius" }

    func weight(_ kilograms: Double) -> (value: Double, unit: String) { measure == .imperial ? (kilograms * 2.204_622_6, "lb") : (kilograms, "kg") }
    func distance(_ kilometers: Double) -> (value: Double, unit: String) { measure == .imperial ? (kilometers / 1.609_344, "mi") : (kilometers, "km") }

    /// Vai nas instruções da equipe, para a resposta sair na unidade certa.
    var instruction: String {
        "\nUse \(measure == .metric ? "medidas métricas (kg, km, °C)" : "medidas imperiais (libra, onça, milha, °F)") e, ao estimar preços, \(currency.title(false)). Não converta valores de extratos nem os que a pessoa já deu em outra unidade."
    }
}
