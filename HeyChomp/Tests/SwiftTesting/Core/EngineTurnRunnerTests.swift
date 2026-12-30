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

    /// Driver que emite `prefix` e depois fica em silêncio, sem terminar o stream.
    final class StallingDriver: ProviderDriver, @unchecked Sendable {
      let provider: ProviderID
      private let prefix: [DriverEvent]
      private let lock = NSLock()
      private var _inputs: [DriverTurnInput] = []
      private var _open: [AsyncStream<DriverEvent>.Continuation] = []
      private var _terminations = 0

      init(_ provider: ProviderID, prefix: [DriverEvent] = []) {
        self.provider = provider
        self.prefix = prefix
      }

      var inputs: [DriverTurnInput] { lock.withLock { _inputs } }
      var terminations: Int { lock.withLock { _terminations } }

      func run(_ input: DriverTurnInput) -> AsyncStream<DriverEvent> {
        lock.withLock { _inputs.append(input) }
        return AsyncStream { continuation in
          for event in prefix { continuation.yield(event) }
          continuation.onTermination = { [weak self] _ in
            self?.lock.withLock { self?._terminations += 1 }
          }
          lock.withLock { _open.append(continuation) }
        }
      }

      func toolResult(_ key: String, allowed: Bool) async {}
    }

    /// Controla as esperas de inatividade (90 s): fechadas, ficam penduradas até serem
    /// canceladas (o evento chegou antes); cada permissão deixa uma passar na hora.
    final class IdleSwitch: @unchecked Sendable {
      private let lock = NSLock()
      private var permits: Int
      init(permits: Int = 0) { self.permits = permits }
      func open(_ count: Int = 1) { lock.withLock { permits += count } }
      func take() -> Bool {
        lock.withLock {
          guard permits > 0 else { return false }
          permits -= 1
          return true
        }
      }
    }

    static let idleTimeout: Duration = .seconds(90)

    private static func idleAwareSleep(
      _ duration: Duration, clock: ManualClock, idle: IdleSwitch
    ) async {
      guard duration == idleTimeout else {
        clock.sleep(duration)
        return
      }
      while !Task.isCancelled {
        if idle.take() {
          clock.sleep(duration)
          return
        }
        try? await Task.sleep(for: .milliseconds(1))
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
      _ drivers: [any ProviderDriver], judge: (any FinishJudge)? = nil, ledger: RestLedger = RestLedger(),
      clock: ManualClock? = nil, gate: ActionGate? = nil, idle: IdleSwitch = IdleSwitch(),
      usage: GatedUsage? = nil
    ) -> TurnRunner {
      let clock = clock ?? ManualClock(Self.t0)
      return TurnRunner(
        drivers: Dictionary(uniqueKeysWithValues: drivers.map { ($0.provider, $0) }),
        gate: gate ?? self.gate(), judge: judge, clock: { clock.now },
        sleep: { await Self.idleAwareSleep($0, clock: clock, idle: idle) }, ledger: ledger,
        idleTimeout: Self.idleTimeout, usage: usage, timeZone: TimeZone(identifier: "UTC")!)
    }

    /// Fonte de uso com leituras fixas por provedor; conta as leituras.
    final class FixedUsage: UsageSource, @unchecked Sendable {
      private let lock = NSLock()
      private let readings: [ProviderID: [UsageWindow]]
      private let error: (any Error)?
      private var _reads = 0
      init(_ readings: [ProviderID: [UsageWindow]], error: (any Error)? = nil) {
        self.readings = readings
        self.error = error
      }
      var reads: Int { lock.withLock { _reads } }
      func windows(for model: ModelRef) async throws -> [UsageWindow]? {
        lock.withLock { _reads += 1 }
        if let error { throw error }
        return readings[model.provider]
      }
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
      let codexDriver = ScriptedDriver(.codex, [[.text("Já anexei o "), .stepCompleted(step), .failed(usage)]])
      let claudeDriver = ScriptedDriver(.claudeCode, [[.finished("feito")]])
      let runner = makeRunner([codexDriver, claudeDriver])
      let transcript = [TranscriptEntry(id: "m1", role: "user", text: "manda o relatório", date: Self.t0)]
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: [claude]), transcript: transcript))
      let handoff = claudeDriver.inputs.first?.handoff ?? ""
      #expect(handoff.contains("k1") && handoff.contains("Já anexei o"))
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
      // Quem continua sabe o que foi pedido e o que já respondeu.
      #expect(driver.inputs.last?.history.map(\.text) == ["envie o relatório", "parte 1"])

      // Juiz que sempre pede para continuar: no máximo 2 continuações.
      let stubborn = SequenceJudge([#"{"verdict":"continue","missing":"mais"}"#])
      let looping = ScriptedDriver(.codex, [[.finished("de novo")]])
      let loopRunner = makeRunner([looping], judge: stubborn)
      let loopEvents = await collect(
        loopRunner.run(request(), plan: FallbackPlan(primary: codex, backups: []), transcript: []))
      #expect(looping.inputs.count == 3)
      #expect(loopEvents.last == .finished("de novo\n\n" + tr("Conferi, e ainda falta: mais", "I checked, and this is still missing: mais"), .continue))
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

    @Test("G32.02 driver sem eventos vira timeout")
    func silentDriverTimesOut() async {
      let codexDriver = StallingDriver(.codex)
      let clock = ManualClock(Self.t0)
      let runner = makeRunner([codexDriver], clock: clock, idle: IdleSwitch(permits: .max))
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: []), transcript: []))
      #expect(events.first == .started(codex))
      if case .failed = events.last {} else { Issue.record("esperava .failed, veio \(events)") }
      #expect(!events.contains { if case .text = $0 { return true } else { return false } })
      // Timeout, nova tentativa curta no mesmo modelo, timeout de novo.
      #expect(Array(clock.sleeps.prefix(3)) == [.seconds(90), .seconds(3), .seconds(90)])
      #expect(clock.sleeps.filter { $0 == .seconds(3) }.count == 1)
      #expect(codexDriver.inputs.count >= 2)
      // Descanso de timeout registrado para o modelo.
      #expect(
        await runner.ledger.restingUntil(codex, now: clock.now) == clock.now.addingTimeInterval(600))
      // Cada tentativa abandonada encerra o stream do driver.
      #expect(codexDriver.terminations == codexDriver.inputs.count)
    }

    @Test("G32.03 driver que emite texto e depois trava também vira timeout")
    func stallAfterTextTimesOut() async {
      let codexDriver = StallingDriver(.codex, prefix: [.text("oi")])
      let claudeDriver = ScriptedDriver(.claudeCode, [[.finished("feito")]])
      let clock = ManualClock(Self.t0)
      let idle = IdleSwitch()
      let runner = makeRunner([codexDriver, claudeDriver], clock: clock, idle: idle)
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: [claude]), transcript: [])
      ) { event in
        // Só depois de o texto chegar, o silêncio de 90 s acontece.
        if event == .text("oi") { idle.open() }
      }
      #expect(
        events == [
          .started(codex), .text("oi"), .switched(from: codex, to: claude, cause: .timeout),
          .started(claude), .finished("feito", .done),
        ])
      #expect(codexDriver.inputs.count == 1)
      #expect(clock.sleeps == [.seconds(90)])
      let input = claudeDriver.inputs.first
      #expect(input?.handoff?.contains("envie o relatório") == true)
      #expect(input?.agent == AgentRef(role: .bot, id: "bot1", project: nil))
      #expect(codexDriver.terminations == 1)
    }

    @Test("G32.21 troca preventiva começa no reserva")
    func preventiveSwitch() async {
      let codexDriver = ScriptedDriver(.codex, [[.finished("não devia")]])
      let claudeDriver = ScriptedDriver(.claudeCode, [[.finished("reserva")]])
      let source = FixedUsage([.codex: [UsageWindow(usedPercent: 90, windowMinutes: 300, resetsAt: nil)]])
      let usage = GatedUsage(source: source, clock: { Self.t0 })
      let runner = makeRunner([codexDriver, claudeDriver], usage: usage)
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: [claude]), transcript: []))
      #expect(events == [.started(claude), .finished("reserva", .done)])
      #expect(codexDriver.inputs.isEmpty)
    }

    @Test("G32.22 todos sem folga usa o registro de descanso")
    func allExhaustedUsesLedger() async {
      let codexDriver = ScriptedDriver(.codex, [[.finished("principal")]])
      let claudeDriver = ScriptedDriver(.claudeCode, [[.finished("não devia")]])
      let full = [UsageWindow(usedPercent: 99, windowMinutes: 300, resetsAt: nil)]
      let source = FixedUsage([.codex: full, .claudeCode: full])
      let usage = GatedUsage(source: source, clock: { Self.t0 })
      let runner = makeRunner([codexDriver, claudeDriver], usage: usage)
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: [claude]), transcript: []))
      #expect(events == [.started(codex), .finished("principal", .done)])
      #expect(!events.contains { if case .failed = $0 { return true } else { return false } })
    }

    @Test("G32.25 texto de espera nomeia modelo e hora")
    func waitingNamesModelAndTime() async {
      var ledger = RestLedger()
      // t0 é 08:00 UTC; o reset fica às 14:00 UTC.
      ledger.record(
        ProviderFailure(cause: .usageLimit, message: "limit", resetsAt: Self.t0.addingTimeInterval(6 * 3600)),
        for: codex, now: Self.t0)
      let codexDriver = ScriptedDriver(.codex, [[.finished("voltei")]])
      let runner = makeRunner([codexDriver], ledger: ledger)
      let events = await collect(
        runner.run(request(), plan: FallbackPlan(primary: codex, backups: []), transcript: []))
      guard case .waiting(let reason, _) = events.first else {
        Issue.record("esperava .waiting, veio \(events)")
        return
      }
      #expect(reason.contains("Codex"))
      #expect(reason.contains("14:00"))
      #expect(reason.hasPrefix("aguardando reset do "))
      #expect(events.last == .finished("voltei", .done))
    }
    /// Driver que, `beats` vezes, deixa passar `gap` no relógio manual e emite só
    /// `heartbeat` (ou nada); depois conclui.
    final class PacedDriver: ProviderDriver, @unchecked Sendable {
      let provider: ProviderID = .codex
      private let clock: ManualClock
      private let beats: Int
      private let gap: Duration
      private let heartbeat: Bool

      init(clock: ManualClock, beats: Int, gap: Duration, heartbeat: Bool) {
        self.clock = clock
        self.beats = beats
        self.gap = gap
        self.heartbeat = heartbeat
      }

      func run(_ input: DriverTurnInput) -> AsyncStream<DriverEvent> {
        AsyncStream { continuation in
          let task = Task { [clock, beats, gap, heartbeat] in
            for _ in 0..<beats {
              // Tempo real para o vigia do executor começar a contar antes do salto.
              try? await Task.sleep(for: .milliseconds(30))
              clock.sleep(gap)
              if heartbeat { continuation.yield(.activity) }
            }
            try? await Task.sleep(for: .milliseconds(30))
            continuation.yield(.finished("pronto"))
            continuation.finish()
          }
          continuation.onTermination = { _ in task.cancel() }
        }
      }

      func toolResult(_ key: String, allowed: Bool) async {}
    }

    /// Espera de silêncio que só termina quando o relógio manual andou `duration`
    /// desde o início da espera.
    private static func simulatedIdleSleep(_ duration: Duration, clock: ManualClock) async {
      guard duration == idleTimeout else { return }
      let start = clock.now
      let limit = Double(duration.components.seconds)
      while !Task.isCancelled {
        if clock.now.timeIntervalSince(start) >= limit { return }
        try? await Task.sleep(for: .milliseconds(1))
      }
    }

    @Test("G32.41 sinal de vida zera o prazo de silêncio e não chega à interface")
    func activityResetsIdle() async {
      for heartbeat in [true, false] {
        let clock = ManualClock(Self.t0)
        // 5 × 60 s = 300 s de turno, bem acima do prazo de 90 s.
        let driver = PacedDriver(clock: clock, beats: 5, gap: .seconds(60), heartbeat: heartbeat)
        let runner = TurnRunner(
          drivers: [.codex: driver], gate: gate(), judge: nil, clock: { clock.now },
          sleep: { await Self.simulatedIdleSleep($0, clock: clock) },
          idleTimeout: Self.idleTimeout, timeZone: TimeZone(identifier: "UTC")!)
        let events = await collect(
          runner.run(request(), plan: FallbackPlan(primary: codex, backups: []), transcript: []))
        if heartbeat {
          #expect(events == [.started(codex), .finished("pronto", .done)])
        } else {
          // Controle: o mesmo ritmo sem sinal de vida estoura o prazo.
          #expect(events.first == .started(codex))
          #expect(events.last != .finished("pronto", .done))
        }
      }
    }
  }
}
