import Foundation
import Testing

extension LogicTests {
  @Suite(.tags(.engine), .timeLimit(.minutes(1)))
  struct EngineTurnRunnerTests {
    private static let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let codex = ModelRef(provider: .codex, model: "gpt", account: nil)
    private let claude = ModelRef(provider: .claudeCode, model: "sonnet", account: nil)

    /// Driver que devolve uma lista fixa de eventos por chamada e grava o que recebeu.
    final class ScriptedDriver: ProviderDriver, @unchecked Sendable {
      let provider: ProviderID
      private let scripts: [[DriverEvent]]
      private let lock = NSLock()
      private var _inputs: [DriverTurnInput] = []
      private var _results: [String] = []

      init(_ provider: ProviderID, _ scripts: [[DriverEvent]]) {
        self.provider = provider
        self.scripts = scripts
      }

      var inputs: [DriverTurnInput] { lock.withLock { _inputs } }
      var results: [String] { lock.withLock { _results } }

      func run(_ input: DriverTurnInput) -> AsyncStream<DriverEvent> {
        let script = lock.withLock { () -> [DriverEvent] in
          _inputs.append(input)
          return scripts[min(_inputs.count - 1, scripts.count - 1)]
        }
        return AsyncStream { continuation in
          for event in script { continuation.yield(event) }
          continuation.finish()
        }
      }

      func toolResult(_ key: String, allowed: Bool) async {
        lock.withLock { _results.append("\(key):\(allowed)") }
      }
    }

    /// Relógio manual: `sleep` avança o relógio e conta as chamadas.
    final class ManualClock: @unchecked Sendable {
      private let lock = NSLock()
      private var current: Date
      private var _sleeps: [Duration] = []
      init(_ start: Date) { current = start }
      var now: Date { lock.withLock { current } }
      var sleeps: [Duration] { lock.withLock { _sleeps } }
      func sleep(_ duration: Duration) {
        lock.withLock {
          _sleeps.append(duration)
          let parts = duration.components
          current = current.addingTimeInterval(
            Double(parts.seconds) + Double(parts.attoseconds) / 1e18)
        }
      }
    }

    actor SequenceJudge: FinishJudge {
      private var answers: [String]
      private(set) var calls = 0
      init(_ answers: [String]) { self.answers = answers }
      func judge(prompt: String) async throws -> String {
        calls += 1
        return answers.count > 1 ? answers.removeFirst() : answers[0]
      }
    }

    private func gate() -> ActionGate {
      ActionGate(
        policy: SimpleActionPolicy(),
        state: GateState(levels: [:], standingGrants: [], completedKeys: []),
        now: { Self.t0 })
    }

    private func makeRunner(
      _ drivers: [ScriptedDriver], judge: (any FinishJudge)? = nil, ledger: RestLedger = RestLedger(),
      clock: ManualClock? = nil, gate: ActionGate? = nil
    ) -> TurnRunner {
      let clock = clock ?? ManualClock(Self.t0)
      return TurnRunner(
        drivers: Dictionary(uniqueKeysWithValues: drivers.map { ($0.provider, $0 as any ProviderDriver) }),
        gate: gate ?? self.gate(), judge: judge, clock: { clock.now },
        sleep: { clock.sleep($0) }, ledger: ledger)
    }

    private func request(_ text: String = "envie o relatório") -> RouteRequest {
      RouteRequest(
        text: text, agent: AgentRef(role: .bot, id: "bot1", project: nil), isVoice: false,
        online: true, userChoice: nil)
    }

    private func collect(
      _ stream: AsyncStream<EngineEvent>, onEvent: (EngineEvent) async -> Void = { _ in }
    ) async -> [EngineEvent] {
      var events: [EngineEvent] = []
      for await event in stream {
        events.append(event)
        await onEvent(event)
      }
      return events
    }

    private func sendRequest(_ key: String) -> ActionRequest {
      ActionRequest(
        agent: AgentRef(role: .bot, id: "bot1", project: nil), tool: "mail.send", kind: .send,
        target: "ana@example.com", summary: "envia o relatório", idempotencyKey: key,
        userInitiated: false, background: false, requestedAt: Self.t0)
    }

    private static func isTerminal(_ event: EngineEvent) -> Bool {
      switch event {
      case .finished, .failed: return true
      default: return false
      }
    }

    @Test("G31.31 falha antes de agir troca de modelo em silêncio para o usuário, com aviso discreto")
    func switchBeforeActing() async {
      let rate = ProviderFailure(cause: .rateLimit, message: "429", resetsAt: nil)
      let codexDriver = ScriptedDriver(.codex, [[.failed(rate)]])
      let claudeDriver = ScriptedDriver(.claudeCode, [[.text("ok"), .finished("ok")]])
      let runner = makeRunner([codexDriver, claudeDriver])
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: [claude]), transcript: []))
      #expect(
        events == [
          .started(codex), .switched(from: codex, to: claude, cause: .rateLimit), .started(claude),
          .text("ok"), .finished("ok", .done),
        ])
      #expect(await runner.ledger.restingUntil(codex, now: Self.t0) == Self.t0.addingTimeInterval(60))
      #expect(await runner.ledger.restingUntil(claude, now: Self.t0) == nil)
      #expect(claudeDriver.inputs.first?.handoff == nil)
      #expect(claudeDriver.inputs.first?.userText == "envie o relatório")
    }

    @Test("G31.31b falha de rede tenta de novo no mesmo modelo antes de trocar")
    func shortRetryOnNetwork() async {
      let network = ProviderFailure(cause: .network, message: "offline", resetsAt: nil)
      let codexDriver = ScriptedDriver(.codex, [[.failed(network)], [.text("ok"), .finished("ok")]])
      let claudeDriver = ScriptedDriver(.claudeCode, [[.finished("não devia")]])
      let clock = ManualClock(Self.t0)
      let runner = makeRunner([codexDriver, claudeDriver], clock: clock)
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: [claude]), transcript: []))
      #expect(events == [.started(codex), .text("ok"), .finished("ok", .done)])
      #expect(codexDriver.inputs.count == 2)
      #expect(claudeDriver.inputs.isEmpty)
      #expect(clock.sleeps == [.seconds(3)])
      #expect(await runner.ledger.restingUntil(codex, now: clock.now) == nil)
    }

    @Test("G31.32 falha no meio do turno passa o pacote com os passos feitos")
    func handoffMidTurn() async {
      let step = CompletedStep(
        tool: "mail.send", summary: "enviou o rascunho", idempotencyKey: "k1", hadEffect: true)
      let usage = ProviderFailure(cause: .usageLimit, message: "usage limit", resetsAt: nil)
      let codexDriver = ScriptedDriver(.codex, [[.stepCompleted(step), .failed(usage)]])
      let claudeDriver = ScriptedDriver(.claudeCode, [[.finished("feito")]])
      let runner = makeRunner([codexDriver, claudeDriver])
      let transcript = [TranscriptEntry(id: "m1", role: "user", text: "manda o relatório", date: Self.t0)]
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: [claude]), transcript: transcript))
      let handoff = claudeDriver.inputs.first?.handoff ?? ""
      #expect(handoff.contains("k1"))
      #expect(handoff.contains("Não repita passos com efeito"))
      #expect(events.last == .finished("feito", .done))
      #expect(events.contains(.switched(from: codex, to: claude, cause: .usageLimit)))
    }

    @Test("G31.33 todos em descanso avisa e espera em vez de travar")
    func waitsWhenAllResting() async {
      var ledger = RestLedger()
      ledger.record(
        ProviderFailure(cause: .network, message: "offline", resetsAt: nil), for: codex, now: Self.t0)
      let clock = ManualClock(Self.t0)
      let codexDriver = ScriptedDriver(.codex, [[.finished("voltei")]])
      let runner = makeRunner([codexDriver], ledger: ledger, clock: clock)
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: []), transcript: []))
      guard case .waiting(_, let until) = events.first else {
        Issue.record("esperava .waiting, veio \(events)")
        return
      }
      #expect(until == Self.t0.addingTimeInterval(600))
      #expect(clock.sleeps == [.seconds(600)])
      #expect(Array(events.dropFirst()) == [.started(codex), .finished("voltei", .done)])

      // Só descanso de autenticação: avisa para entrar de novo, sem esperar para sempre.
      var authLedger = RestLedger()
      authLedger.record(
        ProviderFailure(cause: .authentication, message: "401", resetsAt: nil), for: codex, now: Self.t0)
      let authClock = ManualClock(Self.t0)
      let authRunner = makeRunner([codexDriver], ledger: authLedger, clock: authClock)
      let authEvents = await collect(
        authRunner.run(request(), plan: FallbackPlan(primary: codex, backups: []), transcript: []))
      #expect(authEvents.count == 1)
      if case .failed(let message) = authEvents.first {
        #expect(message.contains("login"))
      } else {
        Issue.record("esperava .failed, veio \(authEvents)")
      }
      #expect(authClock.sleeps.isEmpty)
      #expect(Self.isTerminal(events.last!) && Self.isTerminal(authEvents.last!))
    }

    @Test("G31.33b liberar o modelo depois de novo login encerra o descanso de autenticação")
    func releaseEndsAuthRest() async {
      let auth = ProviderFailure(cause: .authentication, message: "401", resetsAt: nil)
      let codexDriver = ScriptedDriver(.codex, [[.failed(auth)], [.finished("de volta")]])
      let claudeDriver = ScriptedDriver(.claudeCode, [[.finished("reserva")]])
      let runner = makeRunner([codexDriver, claudeDriver])
      let plan = FallbackPlan(primary: codex, backups: [claude])
      let first = await collect(runner.run(request(), plan: plan, transcript: []))
      #expect(first.contains(.switched(from: codex, to: claude, cause: .authentication)))
      let resting = await collect(runner.run(request(), plan: plan, transcript: []))
      #expect(resting.first == .started(claude))
      await runner.release(codex)
      let back = await collect(runner.run(request(), plan: plan, transcript: []))
      #expect(back == [.started(codex), .finished("de volta", .done)])
    }

    @Test("G31.34 ação com efeito passa pela tomada e repetição é negada")
    func gateAndIdempotency() async {
      let step = CompletedStep(
        tool: "mail.send", summary: "enviou", idempotencyKey: "k2", hadEffect: true)
      let driver = ScriptedDriver(
        .codex,
        [[.toolRequest(sendRequest("k2")), .stepCompleted(step), .toolRequest(sendRequest("k2")),
          .finished("enviado")]])
      let actionGate = gate()
      let runner = makeRunner([driver], gate: actionGate)
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: []), transcript: [])
      ) { event in
        if case .permission(let asked) = event {
          await runner.respond(asked.idempotencyKey, allow: true, always: false)
        }
      }
      let cards = events.filter { if case .permission = $0 { return true } else { return false } }
      #expect(cards == [.permission(sendRequest("k2"))])
      #expect(driver.results == ["k2:true", "k2:false"])
      #expect(events.last == .finished("enviado", .done))
      #expect(await actionGate.pending().isEmpty)
      #expect(await actionGate.snapshot().completedKeys == ["k2"])
    }

    @Test("G31.34b ferramenta liberada sem confirmação não se repete depois da troca")
    func unconfirmedToolAfterSwitch() async {
      let usage = ProviderFailure(cause: .usageLimit, message: "usage limit", resetsAt: nil)
      let codexDriver = ScriptedDriver(.codex, [[.toolRequest(sendRequest("k")), .failed(usage)]])
      let claudeDriver = ScriptedDriver(
        .claudeCode, [[.toolRequest(sendRequest("k")), .finished("ok")]])
      let actionGate = gate()
      let runner = makeRunner([codexDriver, claudeDriver], gate: actionGate)
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: [claude]), transcript: [])
      ) { event in
        if case .permission(let asked) = event {
          await runner.respond(asked.idempotencyKey, allow: true, always: false)
        }
      }
      let cards = events.filter { if case .permission = $0 { return true } else { return false } }
      #expect(cards.count == 1)
      #expect(codexDriver.results == ["k:true"])
      #expect(claudeDriver.results == ["k:false"])
      let handoff = claudeDriver.inputs.first?.handoff ?? ""
      #expect(handoff.contains("[chave: k]"))
      #expect(handoff.contains("pode ter sido executado"))
      #expect(events.last == .finished("ok", .done))
      #expect(await actionGate.pending().isEmpty)
    }

    @Test("G31.34c cartão de pedido em segundo plano expira e vira negado")
    func backgroundCardExpires() async {
      var background = sendRequest("kb")
      background.background = true
      let driver = ScriptedDriver(.codex, [[.toolRequest(background), .finished("sem envio")]])
      let clock = ManualClock(Self.t0)
      let actionGate = gate()
      let runner = makeRunner([driver], clock: clock, gate: actionGate)
      // Ninguém responde ao cartão.
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: []), transcript: []))
      #expect(events.contains(.permission(background)))
      let denials = events.compactMap { event -> String? in
        if case .denied(let denied, let reason) = event, denied == background { return reason }
        return nil
      }
      #expect(denials.count == 1)
      #expect(denials.first?.contains("expirou") == true)
      #expect(driver.results == ["kb:false"])
      #expect(clock.sleeps == [.seconds(ActionGate.backgroundTimeout)])
      #expect(await actionGate.pending().isEmpty)
      #expect(events.last == .finished("sem envio", .done))
    }

    @Test("G31.35 recusa do modelo não troca de modelo")
    func refusalDoesNotSwitch() async {
      let refusal = ProviderFailure(cause: .refusal, message: "I can't help with that", resetsAt: nil)
      let codexDriver = ScriptedDriver(.codex, [[.failed(refusal)]])
      let claudeDriver = ScriptedDriver(.claudeCode, [[.finished("não devia")]])
      let runner = makeRunner([codexDriver, claudeDriver])
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: [claude]), transcript: []))
      #expect(events.count == 2)
      #expect(events.first == .started(codex))
      if case .failed = events.last {} else { Issue.record("esperava .failed, veio \(events)") }
      #expect(!events.contains { if case .switched = $0 { return true } else { return false } })
      #expect(claudeDriver.inputs.isEmpty)
      #expect(await runner.ledger.restingUntil(codex, now: Self.t0) == nil)
    }

    @Test("G31.36 verificação de conclusão faz o agente continuar uma vez")
    func finishCheckContinues() async {
      let judge = SequenceJudge([
        #"{"verdict":"continue","missing":"anexar o PDF"}"#, #"{"verdict":"done"}"#,
      ])
      let driver = ScriptedDriver(.codex, [[.finished("parte 1")], [.finished("parte 2")]])
      let runner = makeRunner([driver], judge: judge)
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: []), transcript: []))
      #expect(driver.inputs.map(\.userText) == ["envie o relatório", "Continue: anexar o PDF"])
      #expect(events.last == .finished("parte 2", .done))
      #expect(await judge.calls == 2)

      // Juiz que sempre pede para continuar: no máximo 2 continuações.
      let stubborn = SequenceJudge([#"{"verdict":"continue","missing":"mais"}"#])
      let looping = ScriptedDriver(.codex, [[.finished("de novo")]])
      let loopRunner = makeRunner([looping], judge: stubborn)
      let loopEvents = await collect(
        loopRunner.run(request(), plan: FallbackPlan(primary: codex, backups: []), transcript: []))
      #expect(looping.inputs.count == 3)
      #expect(loopEvents.last == .finished("de novo", .continue))
    }

    @Test("G31.36c ferramenta liberada sem confirmação não se repete na continuação")
    func unconfirmedToolAcrossContinuation() async {
      let judge = SequenceJudge([
        #"{"verdict":"continue","missing":"confirmar o envio"}"#, #"{"verdict":"done"}"#,
      ])
      let driver = ScriptedDriver(
        .codex,
        [[.toolRequest(sendRequest("k")), .finished("parte 1")],
         [.toolRequest(sendRequest("k")), .finished("parte 2")]])
      let actionGate = gate()
      let runner = makeRunner([driver], judge: judge, gate: actionGate)
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: []), transcript: [])
      ) { event in
        if case .permission(let asked) = event {
          await runner.respond(asked.idempotencyKey, allow: true, always: false)
        }
      }
      let cards = events.filter { if case .permission = $0 { return true } else { return false } }
      #expect(cards.count == 1)
      #expect(driver.results == ["k:true", "k:false"])
      #expect(await actionGate.snapshot().completedKeys.contains("k"))
      #expect(events.last == .finished("parte 2", .done))
    }

    @Test("G31.36b troca durante a continuação leva o pedido original no pacote")
    func switchDuringContinuation() async {
      let judge = SequenceJudge([
        #"{"verdict":"continue","missing":"anexar o PDF"}"#, #"{"verdict":"done"}"#,
      ])
      let rate = ProviderFailure(cause: .rateLimit, message: "429", resetsAt: nil)
      let codexDriver = ScriptedDriver(.codex, [[.finished("parte 1")], [.failed(rate)]])
      let claudeDriver = ScriptedDriver(.claudeCode, [[.finished("parte 2")]])
      let runner = makeRunner([codexDriver, claudeDriver], judge: judge)
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: [claude]), transcript: []))
      let input = claudeDriver.inputs.first
      #expect(input?.userText == "Continue: anexar o PDF")
      #expect(input?.handoff?.contains("envie o relatório") == true)
      #expect(input?.handoff?.contains("parte 1") == true)
      #expect(events.last == .finished("parte 2", .done))
    }
  }
}
