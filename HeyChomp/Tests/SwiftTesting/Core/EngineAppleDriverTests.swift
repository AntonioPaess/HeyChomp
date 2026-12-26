import Foundation
import Testing

private struct FakeApple: AppleTextGenerating {
  var snapshots: [String] = []
  var failure: (any Error)?
  var seen: SeenTools? = nil
  func stream(instructions: String, prompt: String, tools: ToolSession?)
    -> AsyncThrowingStream<String, Error>
  {
    seen?.record(tools)
    let snapshots = snapshots
    let failure = failure
    return AsyncThrowingStream { continuation in
      for item in snapshots { continuation.yield(item) }
      continuation.finish(throwing: failure)
    }
  }
}

private final class SeenTools: @unchecked Sendable {
  private let lock = NSLock()
  private var _tools: [ToolSession?] = []
  var tools: [ToolSession?] { lock.withLock { _tools } }
  func record(_ tools: ToolSession?) { lock.withLock { _tools.append(tools) } }
}

private final class ArgsExecutor: ToolExecutor, @unchecked Sendable {
  private let lock = NSLock()
  private var _calls: [(String, [String: JSONValue])] = []
  var calls: [(String, [String: JSONValue])] { lock.withLock { _calls } }
  func execute(
    _ name: String, arguments: [String: JSONValue], agent: AgentRef, userText: String
  ) async -> ToolOutcome {
    lock.withLock { _calls.append((name, arguments)) }
    return ToolOutcome(text: "ok", confirmed: nil)
  }
}

private let weatherSpec = EngineToolSpec(
  name: "weather", description: "Clima",
  parameters: .object([
    "type": .string("object"),
    "properties": .object(["query": .object(["type": .string("string")])]),
  ]), effect: nil)

private func appleSession(_ executor: ArgsExecutor = ArgsExecutor()) -> ToolSession {
  ToolSession(
    turnID: "t1", specs: [weatherSpec],
    agent: AgentRef(role: .chomp, id: "chomp", project: nil), userText: "oi", history: [],
    executor: executor, authorize: { _ in true }, record: { _ in })
}

private func appleInput() -> DriverTurnInput {
  DriverTurnInput(
    model: ModelRef(provider: .appleOnDevice, model: "system", account: nil),
    agent: AgentRef(role: .chomp, id: "chomp", project: nil),
    instructions: "Seja breve.", handoff: nil, userText: "oi", workingDirectory: nil)
}

private func collectApple(_ generator: FakeApple) async -> [DriverEvent] {
  var events: [DriverEvent] = []
  for await event in AppleEngineDriver(generator: generator).run(appleInput()) { events.append(event) }
  return events
}

extension LogicTests {
  @Suite(.tags(.engine)) struct EngineAppleDriverTests {
    @Test("G32.26 snapshots viram deltas")
    func deltas() async {
      let events = await collectApple(FakeApple(snapshots: ["Ol", "Olá"]))
      #expect(events == [.text("Ol"), .text("á"), .finished("Olá")])
    }

    @Test("G32.27 indisponível vira notReady")
    func unavailable() async {
      let events = await collectApple(FakeApple(failure: AppleEngineError.unavailable("sem modelo")))
      guard case .failed(let failure)? = events.last else { Issue.record("sem falha"); return }
      #expect(failure.cause == .notReady && failure.message == "sem modelo")
    }

    @Test("G33.21b driver passa a sessão ao gerador")
    func passesSession() async {
      let seen = SeenTools()
      let session = appleSession()
      var input = appleInput()
      input.tools = session
      for await _ in AppleEngineDriver(generator: FakeApple(snapshots: ["Oi"], seen: seen)).run(input) {}
      #expect(seen.tools.count == 1)
      #expect(seen.tools.first.flatMap { $0 } === session)
    }

    @Test("G33.22b describe lista nome e parâmetros")
    func describeLists() {
      #expect(
        AppleToolBridge.describe([weatherSpec]) == "- weather: Clima (parâmetros: query)")
    }

    @Test("G33.23b forward com input vazio manda {}")
    func forwardEmpty() async {
      let executor = ArgsExecutor()
      _ = await AppleToolBridge.forward(appleSession(executor), tool: "weather", input: "")
      #expect(executor.calls.count == 1)
      #expect(executor.calls.first?.0 == "weather")
      #expect(executor.calls.first?.1.isEmpty == true)
    }

    @Test("G32.28 estouro depois de sair texto vira contextLimit")
    func contextOverflow() async {
      let events = await collectApple(
        FakeApple(snapshots: ["a"], failure: AppleEngineError.contextWindowExceeded))
      guard case .failed(let failure)? = events.last else { Issue.record("sem falha"); return }
      #expect(failure.cause == .contextLimit)
    }

    /// Só responde quando o pedido cabe em `limit` caracteres.
    private final class TightApple: AppleTextGenerating, @unchecked Sendable {
      private let lock = NSLock()
      private var _prompts: [String] = []
      let limit: Int
      init(limit: Int) { self.limit = limit }
      var prompts: [String] { lock.withLock { _prompts } }
      func stream(instructions: String, prompt: String, tools: ToolSession?)
        -> AsyncThrowingStream<String, Error>
      {
        lock.withLock { _prompts.append(prompt) }
        let fits = prompt.count <= limit
        return AsyncThrowingStream { continuation in
          if fits { continuation.yield("ok") }
          continuation.finish(throwing: fits ? nil : AppleEngineError.contextWindowExceeded)
        }
      }
    }

    @Test("G33.49 estouro sem texto corta a conversa antes de desistir")
    func overflowTrimsHistory() async {
      let history = (0..<4).map {
        TranscriptEntry(id: "\($0)", role: "user", text: String(repeating: "x", count: 100), date: .distantPast)
      }
      let input = DriverTurnInput(
        model: ModelRef(provider: .appleOnDevice, model: "default", account: nil),
        agent: AgentRef(role: .chomp, id: "sig", project: nil), instructions: "", handoff: nil,
        userText: "oi", workingDirectory: nil, history: history)
      let roomy = TightApple(limit: 160)
      var last: DriverEvent?
      for await event in AppleEngineDriver(generator: roomy).run(input) { last = event }
      #expect(last == .finished("ok"))
      #expect(roomy.prompts.count == 3)
      let tiny = TightApple(limit: 0)
      for await event in AppleEngineDriver(generator: tiny).run(input) { last = event }
      guard case .failed(let failure)? = last else { Issue.record("sem falha"); return }
      #expect(failure.cause == .contextLimit && failure.cause.switchesModel)
      #expect(tiny.prompts.last == "oi")
      // Não é defeito do modelo: ele não descansa.
      var ledger = RestLedger()
      ledger.record(failure, for: input.model, now: .now)
      #expect(ledger.restingUntil(input.model, now: .now) == nil)
    }

    @Test("G33.70 limite do Private Cloud guarda a hora da volta e troca de modelo")
    func cloudLimit() async {
      let back = Date(timeIntervalSince1970: 1_800_000_000)
      let driver = AppleEngineDriver(
        generator: FakeApple(failure: AppleEngineError.usageLimit(resetsAt: back)), provider: .applePCC)
      #expect(driver.provider == .applePCC)
      var last: DriverEvent?
      for await event in driver.run(appleInput()) { last = event }
      guard case .failed(let failure)? = last else { Issue.record("sem falha"); return }
      #expect(failure.cause == .usageLimit && failure.resetsAt == back && failure.cause.switchesModel)
    }
  }
}
