import Foundation

/// Uma conta de IA perto do limite, com a leitura real de uso.
struct LimitWarning: Equatable, Sendable {
  struct Reading: Sendable {
    var provider: ProviderID
    var used: Double
    /// `nil` quando a IA não informa a duração da janela.
    var minutes: Int?
    var resets: Date?
    var readAt: Date
  }

  var provider: ProviderID
  var used: Int
  var minutes: Int?
  var resets: Date?

  /// Leitura mais velha que isto não vale como aviso.
  static let freshness: TimeInterval = 1800
  /// Janela curta avisa em 80%; semanal, em 90%, porque 80% ainda são dias de uso.
  static func threshold(_ minutes: Int?) -> Double { (minutes ?? 0) > 1440 ? 90 : 80 }

  /// O aviso da IA em uso; sem saber qual é, o da mais perto de acabar.
  static func current(_ readings: [Reading], using provider: ProviderID?, now: Date) -> LimitWarning? {
    readings.filter { item in
      (provider == nil || item.provider == provider) && item.used.isFinite && item.used >= threshold(item.minutes)
        && now.timeIntervalSince(item.readAt) < freshness && (item.resets.map { $0 > now } ?? true)
    }
    .max { $0.used < $1.used }
    .map { LimitWarning(provider: $0.provider, used: Int(min(100, $0.used).rounded(.down)), minutes: $0.minutes, resets: $0.resets) }
  }

  /// A IA que responde nesta conversa: a escolhida ou a da última resposta.
  static func provider(choice: ModelRef?, answeredBy: String?) -> ProviderID? {
    if let choice { return choice.provider }
    guard let answeredBy else { return nil }
    return [ProviderID.claudeCode, .codex, .antigravity].first { answeredBy.hasPrefix(TurnRunner.providerName($0)) }
  }

  /// Fechar vale para esta janela; perto do fim (95%) avisa mais uma vez.
  func key(now: Date) -> String {
    let window = Int(((resets ?? now).timeIntervalSince1970 / (resets == nil ? 86_400 : 3600)).rounded(resets == nil ? .down : .toNearestOrAwayFromZero))
    return "\(provider.rawValue)|\(minutes ?? 0)|\(window)|\(used >= 95 ? 2 : 1)"
  }

  func title(_ en: Bool) -> String {
    let name = TurnRunner.providerName(provider)
    let limit: String = switch minutes {
    case 10080: en ? "weekly limit" : "limite da semana"
    case 1440: en ? "daily limit" : "limite do dia"
    case let value? where value >= 60 && value % 60 == 0: en ? "\(value / 60)-hour limit" : "limite de \(value / 60) horas"
    default: en ? "limit" : "limite"
    }
    if used >= 100 { return en ? "\(name): \(limit) reached" : "\(name): \(limit) esgotado" }
    return en ? "\(name): \(used)% of the \(limit)" : "\(name): \(used)% do \(limit)"
  }

  /// Para janela estreita.
  func short(_ en: Bool) -> String {
    let name = TurnRunner.providerName(provider)
    return used >= 100 ? (en ? "\(name): limit reached" : "\(name): limite esgotado") : "\(name): \(used)%"
  }

  func renewal(_ en: Bool, now: Date, calendar: Calendar = .current) -> String? {
    guard let resets else { return nil }
    let locale = Locale(identifier: en ? "en_US" : "pt_BR")
    let time = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).hour().minute()
    if calendar.isDate(resets, inSameDayAs: now) { return (en ? "Renews at " : "Renova às ") + resets.formatted(time) }
    return (en ? "Renews " : "Renova em ") + resets.formatted(time.day().month(.abbreviated))
  }
}
