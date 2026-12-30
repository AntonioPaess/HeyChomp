import Foundation

/// O que a pessoa decide por agente no Cofre. Senhas e documentos não estão aqui: ninguém da equipe os lê.
enum TeamData: String, Codable, Sendable, CaseIterable {
  case money, health, calendar, github, screen

  /// De quem são os dados que esta ferramenta alcança.
  static func of(_ tool: String, target: String) -> TeamData? {
    if CalendarTools.names.contains(tool) { return .calendar }
    if GitHubTools.names.contains(tool) { return .github }
    switch tool {
    case "read_screen", "screen_controls", "screen_action": return .screen
    case "specialist_context":
      switch target.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
      case "elinor": return .money
      case "rita": return .health
      case "gantt": return .calendar
      default: return nil
      }
    default: return nil
    }
  }

  func title(_ en: Bool) -> String {
    switch self {
    case .money: en ? "Finances" : "Finanças"
    case .health: en ? "Health and focus" : "Saúde e foco"
    case .calendar: en ? "Calendar" : "Agenda"
    case .github: "GitHub"
    case .screen: en ? "Screen" : "Tela"
    }
  }
}

enum TeamReach: String, Codable, Sendable, CaseIterable {
  case yes, asks, no

  static func key(_ agent: String, _ data: TeamData) -> String { agent + "|" + data.rawValue }

  /// Sem escolha da pessoa, a saúde é só da Rita, e do Chomp, que pergunta a ela.
  static func standard(_ agent: String, _ data: TeamData) -> TeamReach? {
    data == .health && !["rita", "sig"].contains(agent) ? .no : nil
  }

  /// O que vale hoje para este agente. Sem escolha no Cofre, vale o nível de acesso dele.
  static func current(_ agent: String, _ data: TeamData, _ settings: EngineSettings) -> TeamReach {
    if let chosen = settings.reach?[key(agent, data)] { return chosen }
    if let standard = standard(agent, data) { return standard }
    if data == .github, agent != AgentRole.ada.rawValue { return .no }
    return settings.accessLevels[agent] ?? .askAlways == .askAlways ? .asks : .yes
  }
}
