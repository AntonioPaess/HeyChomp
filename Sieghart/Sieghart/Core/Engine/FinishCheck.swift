import Foundation

enum FinishVerdict: String, Codable, Sendable {
  case done
  case `continue`
  case needsUser
  case blocked
}

struct FinishResult: Codable, Sendable, Equatable {
  var verdict: FinishVerdict
  var missing: String?
}

/// Implementations should honor cancellation; `FinishCheck.run` enforces its deadline even if they do not.
protocol FinishJudge: Sendable {
  func judge(prompt: String) async throws -> String
}

enum FinishCheck {
  static let maxRequest = 2_000
  static let maxAnswer = 4_000
  static let maxSteps = 40
  static let maxStepLine = 160

  private static func clip(_ text: String, _ limit: Int) -> String {
    String(text.prefix(limit))
  }

  static func prompt(request: String, answer: String, steps: [CompletedStep]) -> String {
    let lines = steps.prefix(maxSteps).map { step in
      clip("- \(step.tool): \(step.summary.replacingOccurrences(of: "\n", with: " "))", maxStepLine)
    }
    let stepsText = lines.isEmpty ? "(nenhum)" : lines.joined(separator: "\n")
    return """
      Você confere se um assistente terminou o pedido do usuário.
      Responda somente com JSON estrito, sem texto em volta: {"verdict": "done|continue|needsUser|blocked", "missing": "o que falta, ou vazio"}
      - done: o pedido foi atendido.
      - continue: falta algo que o assistente ainda pode fazer sozinho.
      - needsUser: falta uma decisão ou informação do usuário.
      - blocked: não dá para continuar.
      Em caso de dúvida, responda done.

      Pedido:
      \(clip(request, maxRequest))

      Resposta do assistente:
      \(clip(answer, maxAnswer))

      Passos executados:
      \(stepsText)
      """
  }

  private struct Wire: Decodable {
    var verdict: String?
    var missing: String?
  }

  static func parse(_ raw: String) -> FinishResult {
    let fallback = FinishResult(verdict: .done, missing: nil)
    guard let start = raw.firstIndex(of: "{") else { return fallback }
    var depth = 0
    var inString = false
    var escaped = false
    var end: String.Index?
    var index = start
    while index < raw.endIndex {
      let ch = raw[index]
      if inString {
        if escaped { escaped = false } else if ch == "\\" { escaped = true } else if ch == "\"" { inString = false }
      } else if ch == "\"" {
        inString = true
      } else if ch == "{" {
        depth += 1
      } else if ch == "}" {
        depth -= 1
        if depth == 0 {
          end = index
          break
        }
      }
      index = raw.index(after: index)
    }
    guard let end, let data = String(raw[start...end]).data(using: .utf8),
      let wire = try? JSONDecoder().decode(Wire.self, from: data),
      let name = wire.verdict
    else { return fallback }
    let verdict: FinishVerdict
    switch name {
    case "done": verdict = .done
    case "continue": verdict = .continue
    case "needsUser", "needs_user": verdict = .needsUser
    case "blocked": verdict = .blocked
    default: return fallback
    }
    let missing = wire.missing?.trimmingCharacters(in: .whitespacesAndNewlines)
    return FinishResult(verdict: verdict, missing: (missing?.isEmpty ?? true) ? nil : missing)
  }

  static func run(
    request: String, answer: String, steps: [CompletedStep], judge: any FinishJudge,
    timeout: Duration = .seconds(30)
  ) async -> FinishResult {
    let text = prompt(request: request, answer: answer, steps: steps)
    let race = FinishRace()
    return await withTaskCancellationHandler {
      await withCheckedContinuation { (continuation: CheckedContinuation<FinishResult, Never>) in
      race.install(continuation)
      let judgeTask = Task {
        let result = (try? await judge.judge(prompt: text)).map { parse($0) }
        race.finish(result ?? FinishResult(verdict: .done, missing: nil))
      }
      let timer = Task {
        try? await Task.sleep(for: timeout)
        if !Task.isCancelled { race.finish(FinishResult(verdict: .done, missing: nil)) }
      }
      race.onFinish { judgeTask.cancel(); timer.cancel() }
      }
    } onCancel: {
      race.finish(FinishResult(verdict: .done, missing: nil))
    }
  }
}

/// Resume a continuation exactly once, with whichever side finishes first.
private final class FinishRace: @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<FinishResult, Never>?
  private var cleanup: (() -> Void)?
  private var result: FinishResult?
  private var done = false

  func install(_ continuation: CheckedContinuation<FinishResult, Never>) {
    lock.lock()
    if done {
      let value = result ?? FinishResult(verdict: .done, missing: nil)
      lock.unlock()
      continuation.resume(returning: value)
    } else {
      self.continuation = continuation
      lock.unlock()
    }
  }

  func onFinish(_ cleanup: @escaping () -> Void) {
    lock.lock()
    if done { lock.unlock(); cleanup() } else { self.cleanup = cleanup; lock.unlock() }
  }

  func finish(_ value: FinishResult) {
    lock.lock()
    if done { lock.unlock(); return }
    done = true
    result = value
    let continuation = self.continuation
    let cleanup = self.cleanup
    self.continuation = nil
    self.cleanup = nil
    lock.unlock()
    cleanup?()
    continuation?.resume(returning: value)
  }
}
