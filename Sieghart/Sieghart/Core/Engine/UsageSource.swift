import Foundation

/// Leitura de uso por provedor. `nil` = não há leitura para esse provedor.
protocol UsageSource: Sendable {
  func windows(for model: ModelRef) async throws -> [UsageWindow]?
}

/// Leitura de uso com o ritmo do `UsageReadGate` por conta: devolve a última leitura boa
/// enquanto o portão segura e registra falha quando a fonte lança erro.
actor GatedUsage {
  private let source: any UsageSource
  private let clock: @Sendable () -> Date
  private var gate = UsageReadGate()
  /// Última leitura boa por conta.
  private var cache: [String: [UsageWindow]] = [:]

  init(source: any UsageSource, clock: @Sendable @escaping () -> Date) {
    self.source = source
    self.clock = clock
  }

  static func account(_ model: ModelRef) -> String {
    model.provider.rawValue + (model.account ?? "")
  }

  func snapshot(for models: [ModelRef]) async -> [ModelRef: [UsageWindow]] {
    var result: [ModelRef: [UsageWindow]] = [:]
    for model in models {
      let account = Self.account(model)
      guard gate.mayRead(account: account, now: clock()) else {
        if let cached = cache[account] { result[model] = cached }
        continue
      }
      do {
        let windows = try await source.windows(for: model)
        gate.recordSuccess(account: account, now: clock())
        cache[account] = windows
        if let windows { result[model] = windows }
      } catch {
        gate.recordFailure(account: account, now: clock())
      }
    }
    return result
  }
}
