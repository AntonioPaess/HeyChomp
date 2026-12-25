import Foundation

/// Registro de descanso dos modelos. Guarda entradas em lista para que a codificação
/// funcione (`ModelRef` não pode ser chave de dicionário JSON).
struct RestLedger: Codable, Sendable {
  private struct Entry: Codable, Sendable {
    var model: ModelRef
    var until: Date?
    var streak: Int
    /// Causa do último descanso (ausente em registros antigos).
    var cause: FailureCause?
    /// Início do último descanso (ausente em registros antigos).
    var since: Date?

    /// Descanso sem fim (autenticação): só termina com login refeito.
    var isIndefinite: Bool {
      cause == .authentication || (until.map { $0 >= RestLedger.indefinite } ?? false)
    }
  }

  /// A partir daqui o descanso conta como "até o login voltar".
  fileprivate static let indefinite = Date.distantFuture.addingTimeInterval(-86_400)

  private var entries: [Entry] = []

  /// 1, 5, 25 e 60 minutos; o resto fica em 60.
  private static let escalation: [TimeInterval] = [60, 300, 1500, 3600]

  init() {}

  private func index(_ model: ModelRef) -> Int? { entries.firstIndex { $0.model == model } }

  mutating func record(_ failure: ProviderFailure, for model: ModelRef, now: Date) {
    guard failure.cause.switchesModel, failure.cause != .contextLimit else { return }
    let slot: Int
    if let found = index(model) {
      slot = found
    } else {
      entries.append(Entry(model: model, until: nil, streak: 0, cause: nil, since: nil))
      slot = entries.count - 1
    }
    entries[slot].cause = failure.cause
    entries[slot].since = now
    switch failure.cause {
    case .rateLimit, .overloaded:
      let step = min(entries[slot].streak, Self.escalation.count - 1)
      entries[slot].until = now.addingTimeInterval(Self.escalation[step])
      entries[slot].streak += 1
    case .usageLimit:
      if let reset = failure.resetsAt, reset > now {
        entries[slot].until = reset
      } else {
        entries[slot].until = now.addingTimeInterval(3600)
      }
    case .noCredit:
      entries[slot].until = now.addingTimeInterval(21600)
    case .authentication:
      entries[slot].until = .distantFuture
    default:
      entries[slot].until = now.addingTimeInterval(600)
    }
  }

  mutating func recordSuccess(_ model: ModelRef) {
    entries.removeAll { $0.model == model }
  }

  /// Fim do descanso manual (autenticação refeita).
  mutating func release(_ model: ModelRef) {
    guard let slot = index(model) else { return }
    entries[slot].until = nil
  }

  /// Login refeito: libera os descansos de autenticação dos modelos do provedor
  /// (com `startedBefore`, só os que começaram antes dessa hora). Descansos com horário
  /// real (limite de uso etc.) continuam.
  mutating func releaseAuthentication(for provider: ProviderID, startedBefore cutoff: Date? = nil) {
    for slot in entries.indices
    where entries[slot].model.provider == provider && entries[slot].isIndefinite {
      if let cutoff, let since = entries[slot].since, since > cutoff { continue }
      entries[slot].until = nil
      entries[slot].cause = nil
    }
  }

  /// Ao carregar do disco: descansos sem fim não atravessam um reinício do app (a
  /// detecção de login refeita só existe enquanto o app roda).
  mutating func dropIndefiniteRests() {
    entries.removeAll { $0.isIndefinite }
  }

  func restingUntil(_ model: ModelRef, now: Date) -> Date? {
    guard let slot = index(model), let until = entries[slot].until, until > now else { return nil }
    return until
  }

  func firstReady(in order: [ModelRef], now: Date) -> ModelRef? {
    order.first { restingUntil($0, now: now) == nil }
  }

  func earliestReturn(in order: [ModelRef], now: Date) -> Date? {
    order.compactMap { restingUntil($0, now: now) }.min()
  }
}

struct FallbackPlan: Codable, Sendable, Equatable {
  var primary: ModelRef
  var backups: [ModelRef]
  /// Só o principal responde: falhou, o turno para e diz por quê. Nada segue para outro modelo.
  var exclusive = false

  var order: [ModelRef] { [primary] + backups }

  /// Volta ao principal assim que ele está disponível (só na fronteira do turno).
  func modelForNewTurn(ledger: RestLedger, now: Date) -> ModelRef? {
    ledger.firstReady(in: order, now: now)
  }

  /// Próximo disponível depois de `current`, dando a volta e nunca devolvendo `current`.
  func modelAfterFailure(of current: ModelRef, ledger: RestLedger, now: Date) -> ModelRef? {
    let models = order
    guard let start = models.firstIndex(of: current) else {
      return ledger.firstReady(in: models.filter { $0 != current }, now: now)
    }
    for offset in 1..<max(models.count, 1) {
      let candidate = models[(start + offset) % models.count]
      if candidate != current, ledger.restingUntil(candidate, now: now) == nil { return candidate }
    }
    return nil
  }
}
