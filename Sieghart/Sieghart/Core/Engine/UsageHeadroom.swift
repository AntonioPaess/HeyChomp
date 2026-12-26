import Foundation

struct UsageWindow: Codable, Sendable, Equatable {
  var usedPercent: Double
  var windowMinutes: Int?
  var resetsAt: Date?
}

enum UsageHeadroom {
  /// Folga preventiva: 15% em janelas de até 24 h (ou sem duração), 5% nas maiores.
  static func isUsable(_ windows: [UsageWindow], now: Date) -> Bool {
    windows.allSatisfy { window in
      if let reset = window.resetsAt, reset <= now { return true }
      let margin: Double = (window.windowMinutes ?? 0) > 1440 ? 5 : 15
      return window.usedPercent < 100 - margin
    }
  }
}

extension FallbackPlan {
  /// Primeiro modelo fora de descanso e com folga de uso; sem leitura de uso conta como usável.
  func modelForNewTurn(ledger: RestLedger, usage: [ModelRef: [UsageWindow]], now: Date) -> ModelRef? {
    order.first { model in
      ledger.restingUntil(model, now: now) == nil
        && (usage[model].map { UsageHeadroom.isUsable($0, now: now) } ?? true)
    }
  }
}

/// Ritmo das leituras de uso por conta: uma a cada 4 min; após falha, 5, 10, 20, 40 e 60 min.
struct UsageReadGate: Sendable {
  private struct State: Sendable {
    var last: Date
    var failures: Int
  }

  private var states: [String: State] = [:]
  private static let spacing: TimeInterval = 240
  private static let backoff: [TimeInterval] = [300, 600, 1200, 2400, 3600]

  init() {}

  /// Registra a tentativa quando liberada, para espaçar leituras sem resultado registrado.
  mutating func mayRead(account: String, now: Date) -> Bool {
    guard let state = states[account] else {
      states[account] = State(last: now, failures: 0)
      return true
    }
    let wait = state.failures == 0
      ? Self.spacing : Self.backoff[min(state.failures, Self.backoff.count) - 1]
    guard now.timeIntervalSince(state.last) >= wait || now < state.last else { return false }
    states[account]?.last = now
    return true
  }

  mutating func recordFailure(account: String, now: Date) {
    let failures = (states[account]?.failures ?? 0) + 1
    states[account] = State(last: now, failures: failures)
  }

  mutating func recordSuccess(account: String, now: Date) {
    states[account] = State(last: now, failures: 0)
  }
}
