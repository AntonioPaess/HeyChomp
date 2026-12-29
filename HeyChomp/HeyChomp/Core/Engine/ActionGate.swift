import Foundation

enum ActionKind: String, Codable, Sendable {
  case read, screenRead, write, send, delete, publish, spend, shell, screenControl
}

struct ActionRequest: Codable, Sendable, Equatable {
  var agent: AgentRef
  var tool: String
  var kind: ActionKind
  var target: String
  var summary: String
  var idempotencyKey: String
  var userInitiated: Bool
  var background: Bool
  var requestedAt: Date
  /// Texto completo (sem segredos) quando `summary` foi cortado.
  var detail: String? = nil
  /// Por que ele precisa disto, nas palavras de quem pediu.
  var reason: String? = nil
  /// Só para a cena do cartão: quando começa e quanto dura o que ele quer criar.
  var start: Date? = nil
  var minutes: Int? = nil
  var scene: PermitScene { PermitScene(tool: tool, kind: kind.rawValue, target: tool == "mail" && target.contains("@") ? String(target.prefix { $0 != "@" }) : target, start: start, minutes: minutes) }

  static let maxDetail = 16_000

  /// Resumo curto e, se ele não couber inteiro, o texto completo para o cartão.
  static func describe(_ text: String, limit: Int) -> (summary: String, detail: String?) {
    guard text.count > limit else { return (text, nil) }
    var detail = String(text.prefix(maxDetail))
    if text.count > maxDetail { detail += "\n[Cortado aqui: o pedido tem \(text.count) caracteres.]" }
    return (String(text.prefix(limit)), detail)
  }
}

enum ActionDecision: Codable, Sendable, Equatable {
  case allow, ask, deny(String)
}

enum AccessLevel: String, Codable, Sendable {
  case askAlways, readAllowed, allowed
}

struct GateState: Codable, Sendable, Equatable {
  var levels: [String: AccessLevel]
  var standingGrants: Set<String>
  var completedKeys: Set<String>
  /// Ordem de chegada das chaves concluídas, para guardar só as mais recentes
  /// (ausente em estados antigos).
  var completedOrder: [String]?
  /// O que a pessoa escolheu no Cofre, por agente e tipo de dado (`TeamReach.key`).
  var reach: [String: TeamReach]?
}

/// Ponto de extensão: a tese de segurança (Aegis) entra como outra política.
protocol ActionPolicy: Sendable {
  func decide(_ request: ActionRequest, state: GateState) -> ActionDecision
}

struct SimpleActionPolicy: ActionPolicy {
  /// O comando que o cartão mostraria. O pedido do Codex traz "Executar: " na frente; ampliar o alcance dele sempre pergunta.
  static func isRoutine(_ request: ActionRequest) -> Bool {
    guard request.kind == .shell, request.tool != "codex.permissions" else { return false }
    let shown = request.detail ?? request.summary, command = shown.hasPrefix("Executar: ") ? String(shown.dropFirst(10)) : shown
    // Cortado no meio: não dá para saber o que vem depois.
    return shown.count <= ActionRequest.maxDetail && !CommandGuard.asks(command)
  }

  func decide(_ request: ActionRequest, state: GateState) -> ActionDecision {
    if state.completedKeys.contains(request.idempotencyKey) {
      return .deny(tr("Ação já executada (chave \(request.idempotencyKey)).", "Action already done (key \(request.idempotencyKey))."))
    }
    if request.kind == .spend { return .ask }
    let data = TeamData.of(request.tool, target: request.target)
    let reach = data.flatMap { state.reach?[TeamReach.key(request.agent.id, $0)] ?? TeamReach.standard(request.agent.id, $0) }
    if reach == .no, let data {
      return .deny(tr("A pessoa não liberou \(data.title(false)) para você. Diga isso e aponte a página Cofre, em Quem alcança o quê.", "The person hasn't given you access to \(data.title(true)). Say so and point to the Vault page, under Who reaches what."))
    }
    if request.kind == .screenRead && request.userInitiated { return .allow }
    // A escolha do Cofre vale só para ler. Mudar alguma coisa segue a regra de sempre.
    if let reach, request.kind == .read || request.kind == .screenRead { return reach == .yes ? .allow : .ask }
    if state.standingGrants.contains(Self.grantKey(request.agent.id, request.tool)) {
      return .allow
    }
    switch state.levels[request.agent.id] ?? .askAlways {
    case .allowed:
      // Sem volta: "Liberado" não basta para enviar, apagar ou publicar (decisão do usuário).
      switch request.kind {
      case .send, .delete, .publish, .spend: return .ask
      case .shell: return Self.isRoutine(request) ? .allow : .ask
      case .read, .screenRead, .write, .screenControl: return .allow
      }
    case .readAllowed:
      return request.kind == .read || request.kind == .screenRead ? .allow : .ask
    case .askAlways:
      return .ask
    }
  }

  static func grantKey(_ agentID: String, _ tool: String) -> String { "\(agentID)|\(tool)" }
}

actor ActionGate {
  /// Meio dia: a pessoa sai, vê o pedido no iPhone e responde de lá.
  static let backgroundTimeout: TimeInterval = 43_200
  /// Chaves concluídas guardadas (as mais antigas saem).
  static let maxCompletedKeys = 500

  private let policy: any ActionPolicy
  private var state: GateState
  private let now: @Sendable () -> Date
  private let onAnswer: (@Sendable (ActionRequest, AccessEntry.Answer) -> Void)?
  private var queue: [ActionRequest] = []
  /// Bots de projeto cujo nível vem do projeto (`setLevel`), não dos ajustes gerais (`setLevels`).
  private var projectAgents: Set<String> = []

  init(policy: any ActionPolicy, state: GateState, now: @Sendable @escaping () -> Date, onAnswer: (@Sendable (ActionRequest, AccessEntry.Answer) -> Void)? = nil) {
    self.onAnswer = onAnswer
    self.policy = policy
    self.state = state
    self.now = now
  }

  func check(_ request: ActionRequest) -> ActionDecision {
    var decision = policy.decide(request, state: state)
    // Defesa em profundidade: nenhuma política libera gasto sozinha.
    if request.kind == .spend && decision == .allow { decision = .ask }
    if decision == .ask,
      !queue.contains(where: { $0.idempotencyKey == request.idempotencyKey })
    {
      queue.append(request)
    }
    if decision == .allow { onAnswer?(request, .standing) }
    return decision
  }

  func answer(_ request: ActionRequest, allow: Bool, always: Bool) {
    guard let index = queue.firstIndex(where: { $0.idempotencyKey == request.idempotencyKey })
    else { return }
    let stored = queue.remove(at: index)
    onAnswer?(stored, allow ? .person : .denied)
    if allow && always && stored.kind != .spend {
      state.standingGrants.insert(SimpleActionPolicy.grantKey(stored.agent.id, stored.tool))
    }
  }

  func markCompleted(_ key: String) {
    guard state.completedKeys.insert(key).inserted else { return }
    // Estado antigo sem ordem: as chaves que já havia contam como as mais antigas.
    var order = state.completedOrder ?? state.completedKeys.subtracting([key]).sorted()
    order.append(key)
    if order.count > Self.maxCompletedKeys {
      let dropped = order.prefix(order.count - Self.maxCompletedKeys)
      state.completedKeys.subtract(dropped)
      order.removeFirst(dropped.count)
    }
    state.completedOrder = order
  }

  func expireStale() -> [ActionRequest] {
    let limit = now().addingTimeInterval(-Self.backgroundTimeout)
    let expired = queue.filter { $0.background && $0.requestedAt < limit }
    queue.removeAll { $0.background && $0.requestedAt < limit }
    return expired
  }

  func pending() -> [ActionRequest] { queue }

  /// Troca os níveis de acesso por agente (vêm dos ajustes do motor).
  /// Voltar para "Só perguntar" também retira as permissões permanentes do agente.
  func setReach(_ reach: [String: TeamReach]?) { state.reach = reach }

  func setLevels(_ levels: [String: AccessLevel]) {
    var next = levels
    for agent in projectAgents where next[agent] == nil {
      if let existing = state.levels[agent] { next[agent] = existing }
    }
    for (agent, old) in state.levels where old != .askAlways && (next[agent] ?? .askAlways) == .askAlways {
      revokeGrants(agent)
    }
    state.levels = next
  }

  /// Nível de um bot de projeto, que vem do projeto e não dos ajustes.
  func setLevel(_ level: AccessLevel, for agent: String) {
    projectAgents.insert(agent)
    if level == .askAlways, (state.levels[agent] ?? .askAlways) != .askAlways { revokeGrants(agent) }
    state.levels[agent] = level
  }

  /// Ferramentas com "Sempre para este bot", por agente.
  func standingGrants() -> [String: [String]] {
    var result: [String: [String]] = [:]
    for grant in state.standingGrants.sorted() {
      let parts = grant.split(separator: "|", maxSplits: 1).map(String.init)
      if parts.count == 2 { result[parts[0], default: []].append(parts[1]) }
    }
    return result
  }

  func revokeGrants(_ agentID: String) {
    let prefix = SimpleActionPolicy.grantKey(agentID, "")
    state.standingGrants = state.standingGrants.filter { !$0.hasPrefix(prefix) }
  }

  func snapshot() -> GateState { state }
}
