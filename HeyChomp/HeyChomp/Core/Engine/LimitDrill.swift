import Foundation

/// Ensaio do limite de uso: a próxima tentativa falha como se o modelo tivesse chegado ao limite.
/// Só a falha é simulada; a troca, o descanso e a resposta do outro modelo são os de verdade.
final class LimitDrill: @unchecked Sendable {
  /// Descanso curto: o modelo ensaiado volta logo.
  static let rest: TimeInterval = 60
  private let lock = NSLock()
  private var armed = false

  var isArmed: Bool { lock.withLock { armed } }
  func arm(_ on: Bool = true) { lock.withLock { armed = on } }

  /// Vale uma vez.
  func take(now: Date) -> ProviderFailure? {
    lock.withLock {
      guard armed else { return nil }
      armed = false
      return ProviderFailure(
        cause: .usageLimit, message: tr("Limite de uso simulado.", "Simulated usage limit."), resetsAt: now.addingTimeInterval(Self.rest))
    }
  }
}
