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
}

/// Ponto de extensão: a tese de segurança (Aegis) entra como outra política.
protocol ActionPolicy: Sendable {
  func decide(_ request: ActionRequest, state: GateState) -> ActionDecision
}

struct SimpleActionPolicy: ActionPolicy {
  func decide(_ request: ActionRequest, state: GateState) -> ActionDecision {
    if state.completedKeys.contains(request.idempotencyKey) {
      return .deny("Ação já executada (chave \(request.idempotencyKey)).")
    }
    if request.kind == .spend { return .ask }
    if request.kind == .screenRead && request.userInitiated { return .allow }
    if state.standingGrants.contains(Self.grantKey(request.agent.id, request.tool)) {
      return .allow
    }
    switch state.levels[request.agent.id] ?? .askAlways {
    case .allowed:
      return .allow
    case .readAllowed:
      return request.kind == .read || request.kind == .screenRead ? .allow : .ask
    case .askAlways:
      return .ask
    }
  }

  static func grantKey(_ agentID: String, _ tool: String) -> String { "\(agentID)|\(tool)" }
}

actor ActionGate {
  static let backgroundTimeout: TimeInterval = 1800
  /// Chaves concluídas guardadas (as mais antigas saem).
  static let maxCompletedKeys = 500

  private let policy: any ActionPolicy
  private var state: GateState
  private let now: @Sendable () -> Date
  private var queue: [ActionRequest] = []

  init(policy: any ActionPolicy, state: GateState, now: @Sendable @escaping () -> Date) {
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
    return decision
  }

  func answer(_ request: ActionRequest, allow: Bool, always: Bool) {
    guard let index = queue.firstIndex(where: { $0.idempotencyKey == request.idempotencyKey })
    else { return }
    let stored = queue.remove(at: index)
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
  func setLevels(_ levels: [String: AccessLevel]) { state.levels = levels }

  func snapshot() -> GateState { state }
}
