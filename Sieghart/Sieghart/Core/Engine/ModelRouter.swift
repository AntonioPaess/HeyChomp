import Foundation

enum TaskKind: String, Codable, Sendable, CaseIterable, CodingKeyRepresentable {
  case triage, chat, code, script, research, summary, screen, voice
}

protocol TaskTriage: Sendable {
  func classify(_ request: String) async -> TaskKind
}

/// Regra simples, sem modelo: palavras (PT/EN, sem acento) levam ao tipo da tarefa.
/// Nunca devolve `.triage` nem `.voice`; voz vem de `RouteRequest.isVoice`.
struct KeywordTriage: TaskTriage {
  private static let rules: [(TaskKind, [String])] = [
    (.screen, ["tela", "screen", "screenshot", "janela", "window"]),
    (.code, ["codigo", "code", "bug", "swift", "python", "funcao", "function", "compil",
             "refator", "debug", "programa", "typescript", "javascript"]),
    (.script, ["roteiro", "script"]),
    (.summary, ["resum", "summar", "tldr"]),
    (.research, ["pesquis", "research", "investig", "compar"]),
  ]

  func classify(_ request: String) async -> TaskKind {
    let folded = request.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
      .lowercased()
    let words = folded.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    for (kind, stems) in Self.rules
    where words.contains(where: { word in stems.contains { word.hasPrefix($0) } }) {
      return kind
    }
    return .chat
  }
}

struct RoutingTable: Codable, Sendable, Equatable {
  var version: Int
  var routes: [TaskKind: [ModelRef]]

  /// Tabela inicial. Fica embutida (o pbxproj só registra recursos fixos); o JSON abaixo é o
  /// formato de disco (`{"version":1,"routes":{"chat":[{"provider":…,"model":"default"}]}}`).
  static let `default`: RoutingTable = {
    func route(_ ids: [ProviderID]) -> [ModelRef] {
      ids.map { ModelRef(provider: $0, model: "default", account: nil) }
    }
    return RoutingTable(
      version: 1,
      routes: [
        .triage: route([.appleOnDevice, .ollama]),
        .chat: route([.appleOnDevice, .applePCC, .claudeCode, .codex]),
        .code: route([.codex, .claudeCode, .gemini]),
        .script: route([.gemini, .claudeCode, .openAI]),
        .research: route([.claudeCode, .gemini, .codex]),
        .summary: route([.appleOnDevice, .applePCC, .ollama]),
        .screen: route([.appleOnDevice, .claudeCode, .openAI]),
        .voice: route([.appleOnDevice, .openAI, .claudeCode]),
      ])
  }()
}

struct RouteRequest: Sendable {
  var text: String
  var agent: AgentRef
  var isVoice: Bool
  var online: Bool
  var userChoice: ModelRef?
}

struct ModelRouter: Sendable {
  var table: RoutingTable
  var triage: any TaskTriage
  var overrides: [AgentRole: [ModelRef]]

  init(table: RoutingTable, triage: any TaskTriage, overrides: [AgentRole: [ModelRef]]) {
    self.table = table
    self.triage = triage
    self.overrides = overrides
  }

  func plan(for request: RouteRequest, available: [DetectedProvider]) async -> FallbackPlan? {
    let kind = request.isVoice ? TaskKind.voice : await triage.classify(request.text)
    var candidates: [ModelRef] = []
    if let choice = request.userChoice { candidates.append(choice) }
    candidates += overrides[request.agent.role] ?? table.routes[kind] ?? []

    let usable = Dictionary(
      available.filter { $0.availability == .ready && (request.online || !$0.capabilities.needsNetwork) }
        .map { ($0.id, $0) },
      uniquingKeysWith: { first, _ in first })
    var seen = Set<ModelRef>()
    let ordered = candidates.filter { usable[$0.provider] != nil && seen.insert($0).inserted }
    guard let primary = ordered.first else { return nil }
    return FallbackPlan(primary: primary, backups: Array(ordered.dropFirst()))
  }
}
