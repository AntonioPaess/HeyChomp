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
    /// A cota dentro da conta, quando há mais de uma ("Gemini", "Claude and GPT").
    var group: String? = nil
  }

  var provider: ProviderID
  var used: Int
  var minutes: Int?
  var resets: Date?
  var group: String? = nil

  /// Leitura mais velha que isto não vale como aviso.
  static let freshness: TimeInterval = 1800
  /// Janela curta avisa em 80%; semanal, em 90%, porque 80% ainda são dias de uso.
  static func threshold(_ minutes: Int?) -> Double { (minutes ?? 0) > 1440 ? 90 : 80 }

  /// O aviso da IA em uso; sem saber qual é, o da mais perto de acabar.
  static func current(_ readings: [Reading], using provider: ProviderID?, model: String? = nil, now: Date) -> LimitWarning? {
    readings.filter { item in
      (provider == nil || item.provider == provider) && covers(item.group, model) && item.used.isFinite && item.used >= threshold(item.minutes)
        && now.timeIntervalSince(item.readAt) < freshness && (item.resets.map { $0 > now } ?? true)
    }
    .max { $0.used < $1.used }
    .map { LimitWarning(provider: $0.provider, used: Int(min(100, $0.used).rounded(.down)), minutes: $0.minutes, resets: $0.resets, group: $0.group) }
  }

  /// A cota que vale para o modelo em uso. Sem saber o modelo, qualquer uma avisa, com o nome dela.
  static func covers(_ group: String?, _ model: String?) -> Bool {
    guard let group = group?.lowercased(), let model = model?.lowercased() else { return true }
    guard let family = ["gemini", "claude", "gpt"].first(where: model.contains) else { return true }
    return group.contains(family)
  }

  /// O modelo que responde nesta conversa, pelo nome que o app conhece.
  static func model(choice: ModelRef?, answeredBy: String?) -> String? {
    if let choice, choice.model != "default" { return choice.model }
    // Só o nome entre parênteses de quem respondeu; "com …" são os especialistas.
    let main = answeredBy?.components(separatedBy: ", com ").first
    guard let main, choice == nil || main.hasPrefix(TurnRunner.providerName(choice!.provider)), main.contains("(") else { return nil }
    return main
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
    return "\(provider.rawValue)\(group.map { "/" + $0 } ?? "")|\(minutes ?? 0)|\(window)|\(used >= 95 ? 2 : 1)"
  }

  private var name: String { TurnRunner.providerName(provider) + (group.map { " (\($0))" } ?? "") }

  func title(_ en: Bool) -> String {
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
