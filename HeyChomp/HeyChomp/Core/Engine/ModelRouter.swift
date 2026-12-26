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
        // APIs e modelos locais ficam no fim: só entram com chave ou servidor pronto.
        .chat: route([
          .appleOnDevice, .applePCC, .claudeCode, .codex, .antigravity, .ollama, .lmStudio, .openAI, .xai,
          .openRouter,
        ]),
        .code: route([.codex, .claudeCode, .antigravity, .gemini]),
        .script: route([.gemini, .claudeCode, .openAI]),
        .research: route([.claudeCode, .antigravity, .gemini, .codex]),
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
  /// Tipo de trabalho dito por quem passou o pedido; `nil` deixa o texto decidir.
  var work: WorkKind? = nil
  var attached = TurnAttachments.none
  /// A conversa de onde o pedido veio, para o registro sumir junto com ela.
  var conversation: String? = nil
}

struct ModelRouter: Sendable {
  var table: RoutingTable
  var triage: any TaskTriage
  var overrides: [AgentRole: [ModelRef]]
  /// Ajustes do usuário: provedores desligados, modelo padrão e modelo por agente.
  var settings: EngineSettings
  /// Modelos conhecidos de cada provedor (`ModelCatalog`), para resolver `"default"`.
  var models: [ProviderID: [String]]
  /// Melhor modelo por trabalho, pela última pesquisa e pelo uso.
  var guide = ModelGuide()

  /// Provedores cujo `"default"` precisa virar um modelo de verdade.
  static let needsConcreteModel: Set<ProviderID> = [.openAI, .xai, .openRouter, .ollama, .lmStudio]

  /// APIs pagas: só entram com um modelo escolhido pelo usuário (a ordem da lista delas não
  /// diz nada sobre preço nem sobre o tipo do modelo).
  static let needsChosenModel: Set<ProviderID> = [.openAI, .xai, .openRouter]

  /// Modelos que mantêm o pedido no Mac ou na nuvem privada da Apple. Escolhidos à mão, não
  /// trocam sozinhos por outro: quem escolheu privacidade não pode ser mandado para fora.
  static let privateProviders: Set<ProviderID> = [.applePCC, .appleOnDevice, .ollama, .lmStudio]

  init(
    table: RoutingTable, triage: any TaskTriage, overrides: [AgentRole: [ModelRef]],
    settings: EngineSettings = EngineSettings(), models: [ProviderID: [String]] = [:]
  ) {
    self.table = table
    self.triage = triage
    self.overrides = overrides
    self.settings = settings
    self.models = models
  }

  func plan(for request: RouteRequest, available: [DetectedProvider]) async -> FallbackPlan? {
    let kind = request.isVoice ? TaskKind.voice : await triage.classify(request.text)
    var candidates: [ModelRef] = []
    if let choice = request.userChoice ?? settings.agentModel[request.agent.id] {
      candidates.append(choice)
    }
    candidates += guide.order(for: request.work ?? WorkKind(kind))
    candidates += overrides[request.agent.role] ?? table.routes[kind] ?? []
    // A rota geral fecha a lista: um tipo especial nunca fica sem resposta com algum provedor pronto.
    candidates += table.routes[.chat] ?? []

    let usable = Dictionary(
      available.filter {
        $0.availability == .ready && (request.online || !$0.capabilities.needsNetwork)
          && !settings.disabledProviders.contains($0.id)
      }
      .map { ($0.id, $0) },
      uniquingKeysWith: { first, _ in first })
    if let choice = request.userChoice, Self.privateProviders.contains(choice.provider) {
      guard usable[choice.provider] != nil, let model = resolve(choice) else { return nil }
      return FallbackPlan(primary: model, backups: [], exclusive: true)
    }
    var seen = Set<ModelRef>()
    let ordered = candidates.compactMap(resolve).filter {
      usable[$0.provider] != nil && seen.insert($0).inserted
    }
    guard let primary = ordered.first else { return nil }
    var backups = Array(ordered.dropFirst())
    // O reserva que a pessoa escolheu para quando esta conta acabar vem antes dos outros.
    if let next = settings.afterLimit?[primary.provider].flatMap(resolve), next.provider != primary.provider,
      usable[next.provider] != nil
    {
      backups.removeAll { $0 == next }
      backups.insert(next, at: 0)
    }
    return FallbackPlan(primary: primary, backups: backups)
  }

  /// `"default"` de API paga só vale com modelo padrão escolhido; o de modelo local vira o modelo padrão do usuário ou o primeiro da
  /// lista; com a lista consultada e vazia, o candidato sai. Lista não consultada (`nil`)
  /// mantém `"default"`. CLIs e Apple seguem com `"default"` se não houver modelo escolhido.
  private func resolve(_ ref: ModelRef) -> ModelRef? {
    guard ref.model == "default" else { return ref }
    if let chosen = settings.defaultModel[ref.provider] {
      var resolved = ref
      resolved.model = chosen
      return resolved
    }
    guard Self.needsConcreteModel.contains(ref.provider) else { return ref }
    guard !Self.needsChosenModel.contains(ref.provider) else { return nil }
    guard let known = models[ref.provider] else { return ref }
    guard let model = known.first else { return nil }
    var resolved = ref
    resolved.model = model
    return resolved
  }
}
