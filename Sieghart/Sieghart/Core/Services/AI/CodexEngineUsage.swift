import Foundation

/// Uso do Codex para o motor, lido do app-server local (só leitura, sem turnos).
struct CodexEngineUsage: UsageSource {
  var executable: URL? = nil
  var timeout: TimeInterval = 12

  func windows(for model: ModelRef) async throws -> [UsageWindow]? {
    guard model.provider == .codex else { return nil }
    let executable = executable
    let timeout = timeout
    // `fetch` é síncrono e abre um processo: fica fora da main actor.
    let response = try await Task.detached(priority: .utility) {
      try LocalCodexUsage.fetch(executable: executable, timeout: timeout)
    }.value
    return Self.windows(from: response)
  }

  static func windows(from response: CodexUsageResponse) -> [UsageWindow] {
    guard let bucket = response.codex else { return [] }
    return [bucket.primary, bucket.secondary].compactMap { window in
      guard let window, let used = window.usedPercent, used.isFinite else { return nil }
      return UsageWindow(usedPercent: used, windowMinutes: window.windowDurationMins, resetsAt: window.resetDate)
    }
  }
}
