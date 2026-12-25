import Foundation
import Testing

extension LogicTests {
  @Suite(.tags(.engine), .timeLimit(.minutes(1)))
  struct EngineUsageSourceTests {
    typealias Runner = EngineTurnRunnerTests
    private static let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let codex = ModelRef(provider: .codex, model: "gpt", account: nil)
    private let claude = ModelRef(provider: .claudeCode, model: "sonnet", account: nil)

    struct ReadFailed: Error {}

    @Test("G32.23 portão segura leituras repetidas")
    func gateHoldsRepeatedReads() async {
      let reading = [UsageWindow(usedPercent: 40, windowMinutes: 300, resetsAt: nil)]
      let source = Runner.FixedUsage([.codex: reading])
      let clock = Runner.ManualClock(Self.t0)
      let usage = GatedUsage(source: source, clock: { clock.now })
      let first = await usage.snapshot(for: [codex])
      clock.sleep(.seconds(60))
      let second = await usage.snapshot(for: [codex])
      #expect(source.reads == 1)
      #expect(first == [codex: reading])
      #expect(second == first)
      // Passados os 4 min, lê de novo.
      clock.sleep(.seconds(240))
      _ = await usage.snapshot(for: [codex])
      #expect(source.reads == 2)
    }

    @Test("G32.24 falha da fonte registra no portão e não derruba o turno")
    func sourceFailureKeepsTurn() async {
      let source = Runner.FixedUsage([:], error: ReadFailed())
      let clock = Runner.ManualClock(Self.t0)
      let usage = GatedUsage(source: source, clock: { clock.now })
      #expect(await usage.snapshot(for: [codex]).isEmpty)
      // A falha espaça a próxima leitura (5 min): aos 4 min o portão ainda segura.
      clock.sleep(.seconds(240))
      #expect(await usage.snapshot(for: [codex]).isEmpty)
      #expect(source.reads == 1)
      clock.sleep(.seconds(60))
      _ = await usage.snapshot(for: [codex])
      #expect(source.reads == 2)

      let codexDriver = Runner.ScriptedDriver(.codex, [[.finished("principal")]])
      let claudeDriver = Runner.ScriptedDriver(.claudeCode, [[.finished("não devia")]])
      let runner = TurnRunner(
        drivers: [.codex: codexDriver, .claudeCode: claudeDriver],
        gate: ActionGate(
          policy: SimpleActionPolicy(),
          state: GateState(levels: [:], standingGrants: [], completedKeys: []), now: { Self.t0 }),
        judge: nil, clock: { Self.t0 }, sleep: { try? await Task.sleep(for: $0) },
        usage: GatedUsage(source: Runner.FixedUsage([:], error: ReadFailed()), clock: { Self.t0 }))
      var events: [EngineEvent] = []
      let request = RouteRequest(
        text: "oi", agent: AgentRef(role: .bot, id: "bot1", project: nil), isVoice: false,
        online: true, userChoice: nil)
      for await event in runner.run(
        request, plan: FallbackPlan(primary: codex, backups: [claude]), transcript: [])
      {
        events.append(event)
      }
      #expect(events == [.started(codex), .finished("principal", .done)])
    }

    @Test("G32.26 leitura do Codex vira janelas de uso; outros provedores não têm leitura")
    func codexConversion() async throws {
      let response = CodexUsageResponse(
        rateLimits: nil,
        rateLimitsByLimitId: [
          "codex": CodexQuotaBucket(
            limitId: "codex",
            primary: CodexQuotaWindow(usedPercent: 42, windowDurationMins: 300, resetsAt: 1_800_003_600),
            secondary: CodexQuotaWindow(usedPercent: 7, windowDurationMins: 10_080, resetsAt: nil))
        ])
      #expect(
        CodexEngineUsage.windows(from: response) == [
          UsageWindow(
            usedPercent: 42, windowMinutes: 300, resetsAt: Date(timeIntervalSince1970: 1_800_003_600)),
          UsageWindow(usedPercent: 7, windowMinutes: 10_080, resetsAt: nil),
        ])
      let empty = CodexUsageResponse(
        rateLimits: CodexQuotaBucket(
          limitId: "codex", primary: CodexQuotaWindow(usedPercent: nil, windowDurationMins: 300, resetsAt: nil),
          secondary: nil),
        rateLimitsByLimitId: nil)
      #expect(CodexEngineUsage.windows(from: empty).isEmpty)
      #expect(try await CodexEngineUsage().windows(for: claude) == nil)
    }
  }
}
