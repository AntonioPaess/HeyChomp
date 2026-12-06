import Foundation

/// Registro de descanso dos modelos. Guarda entradas em lista para que a codificação
/// funcione (`ModelRef` não pode ser chave de dicionário JSON).
struct RestLedger: Codable, Sendable {
  private struct Entry: Codable, Sendable {
    var model: ModelRef
    var until: Date?
    var streak: Int
  }

  private var entries: [Entry] = []

  /// 1, 5, 25 e 60 minutos; o resto fica em 60.
  private static let escalation: [TimeInterval] = [60, 300, 1500, 3600]

  init() {}

  private func index(_ model: ModelRef) -> Int? { entries.firstIndex { $0.model == model } }

  mutating func record(_ failure: ProviderFailure, for model: ModelRef, now: Date) {
    guard failure.cause.switchesModel else { return }
    let slot: Int
    if let found = index(model) {
      slot = found
    } else {
      entries.append(Entry(model: model, until: nil, streak: 0))
      slot = entries.count - 1
    }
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
