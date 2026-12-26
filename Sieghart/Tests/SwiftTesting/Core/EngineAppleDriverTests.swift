import Foundation
import Testing

private struct FakeApple: AppleTextGenerating {
  var snapshots: [String] = []
  var failure: (any Error)?
  func stream(instructions: String, prompt: String) -> AsyncThrowingStream<String, Error> {
    let snapshots = snapshots
    let failure = failure
    return AsyncThrowingStream { continuation in
      for item in snapshots { continuation.yield(item) }
      continuation.finish(throwing: failure)
    }
  }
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

    @Test("G32.28 estouro de contexto vira outputLimit")
    func contextOverflow() async {
      let events = await collectApple(
        FakeApple(snapshots: ["a"], failure: AppleEngineError.contextWindowExceeded))
      guard case .failed(let failure)? = events.last else { Issue.record("sem falha"); return }
      #expect(failure.cause == .outputLimit)
    }
  }
}
