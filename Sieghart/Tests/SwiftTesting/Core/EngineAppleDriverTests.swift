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

    @Test("G32.27 indisponível vira startFailure")
    func unavailable() async {
      let events = await collectApple(FakeApple(failure: AppleEngineError.unavailable("sem modelo")))
      guard case .failed(let failure)? = events.last else { Issue.record("sem falha"); return }
      #expect(failure.cause == .startFailure)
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

    @Test("G32.28 estouro de contexto vira outputLimit")
    func contextOverflow() async {
      let events = await collectApple(
        FakeApple(snapshots: ["a"], failure: AppleEngineError.contextWindowExceeded))
      guard case .failed(let failure)? = events.last else { Issue.record("sem falha"); return }
      #expect(failure.cause == .outputLimit)
    }
  }
}
