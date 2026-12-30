import Foundation
import Testing

extension LogicTests {
  @Suite(.tags(.engine), .timeLimit(.minutes(1)))
  struct EngineToolTests {
    private static let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private static let agent = AgentRef(role: .bot, id: "bot1", project: nil)

    /// Executor que conta as chamadas e devolve um texto fixo.
    final class FakeExecutor: ToolExecutor, @unchecked Sendable {
      private let lock = NSLock()
      private var _calls: [String] = []
      private let text: String
      private let confirmed: Bool?
      init(text: String = "feito", confirmed: Bool? = nil) {
        self.text = text
        self.confirmed = confirmed
      }
      var calls: [String] { lock.withLock { _calls } }
      func execute(
        _ name: String, arguments: [String: JSONValue], agent: AgentRef, userText: String
      ) async -> ToolOutcome {
        lock.withLock { _calls.append(name) }
        return ToolOutcome(text: text, confirmed: confirmed)
      }
    }

    final class Box<T: Sendable>: @unchecked Sendable {
      private let lock = NSLock()
      private var _items: [T] = []
      func add(_ item: T) { lock.withLock { _items.append(item) } }
      var items: [T] { lock.withLock { _items } }
    }

    private static func spec(_ name: String, effect: ActionKind?) -> EngineToolSpec {
      EngineToolSpec(
        name: name, description: name, parameters: .object(["type": .string("object")]),
        effect: effect)
    }

    private func session(
      turnID: String = "t1", specs: [EngineToolSpec], history: [TranscriptEntry] = [],
      executor: FakeExecutor = FakeExecutor(), requests: Box<ActionRequest> = Box(),
      steps: Box<CompletedStep> = Box(), allow: Bool = true,
      userInitiated: @Sendable @escaping (EngineToolSpec, String) -> Bool = { _, _ in false }
    ) -> ToolSession {
      ToolSession(
        turnID: turnID, specs: specs, agent: Self.agent, userText: "pedido", history: history,
        executor: executor,
        authorize: { request in
          requests.add(request)
          return allow
        },
        record: { steps.add($0) }, userInitiated: userInitiated)
    }

    @Test("G33.01 ferramenta sem efeito executa sem pedir permissão")
    func readOnlyRuns() async {
      let requests = Box<ActionRequest>()
      let executor = FakeExecutor(text: "resultado")
      let tools = session(
        specs: [Self.spec("note.read", effect: nil)], executor: executor, requests: requests)
      let result = await tools.call("note.read", argumentsJSON: "{}")
      #expect(result == "resultado")
      #expect(requests.items.isEmpty)
      #expect(executor.calls == ["note.read"])
    }

    @Test("G33.02 ferramenta com efeito negada não executa")
    func deniedDoesNotRun() async {
      let executor = FakeExecutor()
      let tools = session(
        specs: [Self.spec("mail.send", effect: .send)], executor: executor, allow: false)
      let result = await tools.call("mail.send", argumentsJSON: "{\"target\":\"ana\"}")
      #expect(result == "Negado pelo usuário.")
      #expect(executor.calls.isEmpty)
    }

    @Test("G33.03 a 41a chamada continua executando sem teto por turno")
    func callsBeyondFortyContinue() async {
      let executor = FakeExecutor()
      let tools = session(specs: [Self.spec("note.read", effect: nil)], executor: executor)
      for index in 1...45 {
        #expect(await tools.call("note.read", argumentsJSON: "{\"n\":\(index)}") == "feito")
      }
      #expect(executor.calls.count == 45)
    }

    @Test("G33.04 chave de idempotência não depende da tentativa")
    func stableKey() async {
      let requests = Box<ActionRequest>()
      let specs = [Self.spec("mail.send", effect: .send)]
      let first = session(specs: specs, requests: requests)
      let second = session(specs: specs, requests: requests)
      _ = await first.call("mail.send", argumentsJSON: "{\"a\":1,\"b\":[true,null],\"c\":\"x\"}")
      _ = await second.call("mail.send", argumentsJSON: "{\"c\":\"x\",\"b\":[true,null],\"a\":1}")
      let keys = requests.items.map(\.idempotencyKey)
      #expect(keys.count == 2)
      #expect(keys[0] == keys[1])
      #expect(keys[0].hasPrefix("tool|t1|mail.send|"))
      let other = session(turnID: "t2", specs: specs, requests: requests)
      _ = await other.call("mail.send", argumentsJSON: "{\"a\":1,\"b\":[true,null],\"c\":\"x\"}")
      #expect(requests.items[2].idempotencyKey != keys[0])
    }

    @Test("G33.05 segredo na saída é mascarado")
    func outputRedacted() async {
      let tools = session(
        specs: [Self.spec("screen.read", effect: nil)],
        executor: FakeExecutor(text: "token sk-abc123def456ghi789jkl"))
      let result = await tools.call("screen.read", argumentsJSON: "{}")
      #expect(!result.contains("sk-abc123"))
      #expect(result.contains("[segredo removido]"))
    }

    @Test("G33.06 history_search encontra sem acento")
    func historySearch() async {
      let history = [
        TranscriptEntry(id: "e1", role: "user", text: "Reunião com Ana", date: Self.t0),
        TranscriptEntry(id: "e2", role: "assistant", text: "Outra coisa", date: Self.t0),
      ]
      let tools = session(specs: [], history: history)
      let found = await tools.call("history_search", argumentsJSON: "{\"query\":\"reuniao\"}")
      #expect(found.contains("[e1] user: Reunião com Ana"))
      #expect(!found.contains("e2"))
      #expect(await tools.call("history_read", argumentsJSON: "{\"id\":\"e2\"}") == "Outra coisa")
      #expect(
        await tools.call("history_read", argumentsJSON: "{\"id\":\"zz\"}") == "Entrada não encontrada.")
    }

    @Test("G33.06b nome desconhecido, JSON inválido e repetição com efeito")
    func edgeCases() async {
      let executor = FakeExecutor()
      let steps = Box<CompletedStep>()
      let tools = session(
        specs: [Self.spec("mail.send", effect: .send)], executor: executor, steps: steps)
      #expect(await tools.call("nada", argumentsJSON: "{}") == "Ferramenta desconhecida: nada.")
      #expect(await tools.call("mail.send", argumentsJSON: "[1]") == "Argumentos inválidos para mail.send.")
      #expect(await tools.call("mail.send", argumentsJSON: "{\"a\":1}") == "feito")
      #expect(await tools.call("mail.send", argumentsJSON: "{\"a\":1}") == "Ação já executada.")
      #expect(executor.calls.count == 1)
      #expect(steps.items.count == 1 && steps.items[0].hadEffect)
    }

    @Test("G33.06c efeito não confirmado não conta como feito")
    func unconfirmedEffect() async {
      let steps = Box<CompletedStep>()
      let tools = session(
        specs: [Self.spec("mail.send", effect: .send)],
        executor: FakeExecutor(text: "falhou", confirmed: false), steps: steps)
      _ = await tools.call("mail.send", argumentsJSON: "{}")
      #expect(steps.items.map(\.hadEffect) == [false])
    }

    @Test("G33.06d detector de pedido do usuário marca o ActionRequest")
    func userInitiatedDetector() async {
      let requests = Box<ActionRequest>()
      let tools = session(
        specs: [Self.spec("screen.read", effect: .screenRead)], requests: requests,
        userInitiated: { spec, _ in spec.effect == .screenRead })
      _ = await tools.call("screen.read", argumentsJSON: "{}")
      #expect(requests.items.first?.userInitiated == true)
      let plain = Box<ActionRequest>()
      let other = session(specs: [Self.spec("screen.read", effect: .screenRead)], requests: plain)
      _ = await other.call("screen.read", argumentsJSON: "{}")
      #expect(plain.items.first?.userInitiated == false)
    }

    // MARK: Runner

    struct FakeProvider: ToolProvider {
      let toolSpecs: [EngineToolSpec]
      let executor: any ToolExecutor
      func specs(for agent: AgentRef) async -> [EngineToolSpec] { toolSpecs }
    }

    /// Driver que grava a sessão recebida, roda um roteiro e, opcionalmente, chama uma ferramenta.
    final class ToolDriver: ProviderDriver, @unchecked Sendable {
      let provider: ProviderID
      private let lock = NSLock()
      private var _inputs: [DriverTurnInput] = []
      private let script: [DriverEvent]
      private let callTool: (name: String, args: String)?
      private var _toolResults: [String] = []
      init(_ provider: ProviderID, script: [DriverEvent], callTool: (name: String, args: String)? = nil) {
        self.provider = provider
        self.script = script
        self.callTool = callTool
      }
      var inputs: [DriverTurnInput] { lock.withLock { _inputs } }
      var toolResults: [String] { lock.withLock { _toolResults } }
      func run(_ input: DriverTurnInput) -> AsyncStream<DriverEvent> {
        lock.withLock { _inputs.append(input) }
        let callTool = callTool
        let script = script
        return AsyncStream { continuation in
          let task = Task {
            if let callTool, let tools = input.tools {
              let result = await tools.call(callTool.name, argumentsJSON: callTool.args)
              lock.withLock { _toolResults.append(result) }
            }
            for event in script { continuation.yield(event) }
            continuation.finish()
          }
          continuation.onTermination = { _ in task.cancel() }
        }
      }
      func toolResult(_ key: String, allowed: Bool) async {}
    }

    private func gate() -> ActionGate {
      ActionGate(
        policy: SimpleActionPolicy(),
        state: GateState(levels: [:], standingGrants: [], completedKeys: []), now: { Self.t0 })
    }

    private func runner(
      _ drivers: [any ProviderDriver], gate: ActionGate, tools: (any ToolProvider)?,
      idleTimeout: Duration = TurnRunner.defaultIdleTimeout,
      sleep: @Sendable @escaping (Duration) async -> Void = { _ in
        try? await Task.sleep(for: .seconds(3600))
      }
    ) -> TurnRunner {
      TurnRunner(
        drivers: Dictionary(uniqueKeysWithValues: drivers.map { ($0.provider, $0) }),
        gate: gate, judge: nil, clock: { Self.t0 }, sleep: sleep, idleTimeout: idleTimeout, tools: tools)
    }

    private func routeRequest() -> RouteRequest {
      RouteRequest(text: "faça", agent: Self.agent, isVoice: false, online: true, userChoice: nil)
    }

    /// Driver que termina o turno com uma chamada de ferramenta ainda à espera do cartão.
    private final class AbandoningDriver: ProviderDriver, @unchecked Sendable {
      let provider: ProviderID = .codex
      private let lock = NSLock()
      private var _call: Task<String, Never>?
      var call: Task<String, Never>? { lock.withLock { _call } }
      func run(_ input: DriverTurnInput) -> AsyncStream<DriverEvent> {
        let task = Task { await input.tools?.call("mail.send", argumentsJSON: "{}") ?? "" }
        lock.withLock { _call = task }
        return AsyncStream { continuation in
          Task {
            try? await Task.sleep(for: .milliseconds(100))
            continuation.yield(.finished("fim"))
            continuation.finish()
          }
        }
      }
      func toolResult(_ key: String, allowed: Bool) async {}
    }

    @Test("G33.54 cartão aberto no fim do turno é encerrado sem executar")
    func openCardClosesWithTurn() async {
      let executor = FakeExecutor()
      let driver = AbandoningDriver()
      let actionGate = gate()
      let runner = runner(
        [driver], gate: actionGate,
        tools: FakeProvider(toolSpecs: [Self.spec("mail.send", effect: .send)], executor: executor))
      let codex = ModelRef(provider: .codex, model: "gpt", account: nil)
      var card: ActionRequest?
      for await event in runner.run(
        routeRequest(), plan: FallbackPlan(primary: codex, backups: []), transcript: [])
      {
        if case .permission(let request) = event { card = request }
      }
      #expect(card != nil)
      #expect(await driver.call?.value == ToolSession.cancelled)
      // Resposta que chega depois não faz nada.
      if let card { await runner.respond(card.idempotencyKey, allow: true, always: false) }
      #expect(executor.calls.isEmpty)
      #expect(await actionGate.pending().isEmpty)
    }

    @Test("G33.55 pedidos iguais em paralelo executam uma vez")
    func parallelIdenticalCalls() async {
      let executor = FakeExecutor()
      let tools = ToolSession(
        turnID: "t", specs: [Self.spec("mail.send", effect: .send)], agent: Self.agent,
        userText: "p", history: [], executor: executor,
        authorize: { _ in
          try? await Task.sleep(for: .milliseconds(50))
          return true
        }, record: { _ in })
      async let first = tools.call("mail.send", argumentsJSON: "{}")
      async let second = tools.call("mail.send", argumentsJSON: "{}")
      let results = await [first, second]
      #expect(Set(results) == ["feito", ToolSession.inProgress])
      #expect(executor.calls.count == 1)
    }

    @Test("G33.56 leitura repetida no turno devolve o mesmo resultado")
    func repeatedReadReturnsResult() async {
      let executor = FakeExecutor(text: "agenda")
      let tools = session(specs: [Self.spec("ctx", effect: .read)], executor: executor)
      #expect(await tools.call("ctx", argumentsJSON: "{}") == "agenda")
      #expect(await tools.call("ctx", argumentsJSON: "{}") == "agenda")
      #expect(executor.calls.count == 1)
    }

    @Test("G33.07 runner passa a mesma sessão a reserva")
    func sameSessionAcrossBackup() async {
      let codex = ModelRef(provider: .codex, model: "gpt", account: nil)
      let claude = ModelRef(provider: .claudeCode, model: "sonnet", account: nil)
      let primary = ToolDriver(
        .codex,
        script: [
          .text("começo"),
          .failed(ProviderFailure(cause: .network, message: "caiu", resetsAt: nil)),
        ])
      let backup = ToolDriver(.claudeCode, script: [.finished("ok")])
      let provider = FakeProvider(toolSpecs: [Self.spec("note.read", effect: nil)], executor: FakeExecutor())
      let runner = runner([primary, backup], gate: gate(), tools: provider)
      var events: [EngineEvent] = []
      for await event in runner.run(
        routeRequest(), plan: FallbackPlan(primary: codex, backups: [claude]), transcript: [])
      {
        events.append(event)
      }
      #expect(events.last == .finished("ok", .done), "\(events)")
      let first = primary.inputs.first?.tools
      let second = backup.inputs.first?.tools
      #expect(first != nil)
      #expect(first === second)
      #expect(first?.turnID == second?.turnID)
      #expect(first?.specs.map(\.name).contains("history_search") == true)
    }

    @Test("G33.08 ferramenta com efeito no runner usa o cartão")
    func toolUsesPermissionCard() async {
      let codex = ModelRef(provider: .codex, model: "gpt", account: nil)
      let executor = FakeExecutor()
      let driver = ToolDriver(
        .codex, script: [.finished("pronto")], callTool: ("mail.send", "{\"target\":\"ana\"}"))
      let provider = FakeProvider(toolSpecs: [Self.spec("mail.send", effect: .send)], executor: executor)
      let actionGate = gate()
      let runner = runner([driver], gate: actionGate, tools: provider)
      var events: [EngineEvent] = []
      for await event in runner.run(
        routeRequest(), plan: FallbackPlan(primary: codex, backups: []), transcript: [])
      {
        events.append(event)
        if case .permission(let asked) = event {
          await runner.respond(asked.idempotencyKey, allow: true, always: false)
        }
      }
      let cards = events.compactMap { event -> ActionRequest? in
        if case .permission(let request) = event { return request }
        return nil
      }
      #expect(cards.count == 1, "\(events)")
      #expect(cards.first?.tool == "mail.send" && cards.first?.target == "ana")
      #expect(driver.toolResults == ["feito"])
      #expect(executor.calls == ["mail.send"])
      #expect(events.last == .finished("pronto", .done))
      #expect(await actionGate.snapshot().completedKeys.count == 1)
      #expect(await actionGate.pending().isEmpty)
    }

    /// Executor lento: demora mais que o prazo de silêncio.
    final class SlowExecutor: ToolExecutor, @unchecked Sendable {
      func execute(
        _ name: String, arguments: [String: JSONValue], agent: AgentRef, userText: String
      ) async -> ToolOutcome {
        try? await Task.sleep(for: .milliseconds(300))
        return ToolOutcome(text: "lento", confirmed: nil)
      }
    }

    @Test("G33.09 cartão respondido depois do prazo de silêncio não derruba a tentativa")
    func lateCardAnswerKeepsAttempt() async {
      let codex = ModelRef(provider: .codex, model: "gpt", account: nil)
      let executor = FakeExecutor()
      let driver = ToolDriver(
        .codex, script: [.finished("pronto")], callTool: ("mail.send", "{\"target\":\"ana\"}"))
      let provider = FakeProvider(toolSpecs: [Self.spec("mail.send", effect: .send)], executor: executor)
      let runner = runner(
        [driver], gate: gate(), tools: provider, idleTimeout: .milliseconds(50),
        sleep: { try? await Task.sleep(for: $0) })
      var events: [EngineEvent] = []
      for await event in runner.run(
        routeRequest(), plan: FallbackPlan(primary: codex, backups: []), transcript: [])
      {
        events.append(event)
        if case .permission(let asked) = event {
          try? await Task.sleep(for: .milliseconds(300))
          await runner.respond(asked.idempotencyKey, allow: true, always: false)
        }
      }
      let cards = events.filter { if case .permission = $0 { return true } else { return false } }
      #expect(cards.count == 1, "\(events)")
      #expect(driver.inputs.count == 1)
      #expect(executor.calls == ["mail.send"])
      #expect(events.last == .finished("pronto", .done))
    }

    @Test("G33.09b executor mais lento que o prazo de silêncio não derruba a tentativa")
    func slowExecutorKeepsAttempt() async {
      let codex = ModelRef(provider: .codex, model: "gpt", account: nil)
      let driver = ToolDriver(.codex, script: [.finished("pronto")], callTool: ("note.read", "{}"))
      let provider = FakeProvider(
        toolSpecs: [Self.spec("note.read", effect: nil)], executor: SlowExecutor())
      let runner = runner(
        [driver], gate: gate(), tools: provider, idleTimeout: .milliseconds(50),
        sleep: { try? await Task.sleep(for: $0) })
      var events: [EngineEvent] = []
      for await event in runner.run(
        routeRequest(), plan: FallbackPlan(primary: codex, backups: []), transcript: [])
      {
        events.append(event)
      }
      #expect(driver.inputs.count == 1)
      #expect(driver.toolResults == ["lento"])
      #expect(events.last == .finished("pronto", .done), "\(events)")
    }

    @Test("G33.10 efeito da sessão seguido de falha de rede troca com pacote, sem repetir no mesmo modelo")
    func effectThenNetworkFailure() async {
      let codex = ModelRef(provider: .codex, model: "gpt", account: nil)
      let claude = ModelRef(provider: .claudeCode, model: "sonnet", account: nil)
      let primary = ToolDriver(
        .codex,
        script: [.failed(ProviderFailure(cause: .network, message: "caiu", resetsAt: nil))],
        callTool: ("mail.send", "{\"target\":\"ana\"}"))
      let backup = ToolDriver(.claudeCode, script: [.finished("ok")])
      let provider = FakeProvider(toolSpecs: [Self.spec("mail.send", effect: .write)], executor: FakeExecutor())
      let allowGate = ActionGate(
        policy: SimpleActionPolicy(),
        state: GateState(levels: [Self.agent.id: .allowed], standingGrants: [], completedKeys: []),
        now: { Self.t0 })
      let runner = runner([primary, backup], gate: allowGate, tools: provider)
      var events: [EngineEvent] = []
      for await event in runner.run(
        routeRequest(), plan: FallbackPlan(primary: codex, backups: [claude]), transcript: [])
      {
        events.append(event)
      }
      #expect(events.last == .finished("ok", .done), "\(events)")
      #expect(primary.inputs.count == 1)
      let handoff = backup.inputs.first?.handoff
      #expect(handoff?.contains("mail.send") == true)
    }

    @Test("G33.11 troca de modelo mantem chamadas alem da 40a")
    func modelSwitchKeepsCallingBeyondForty() async {
      let executor = FakeExecutor()
      let providerBox = Box<ProviderID>()
      providerBox.add(.claudeCode)
      let tools = ToolSession(
        turnID: "t-switch",
        specs: [Self.spec("note.read", effect: nil)],
        agent: Self.agent,
        userText: "pedido",
        history: [],
        executor: executor,
        authorize: { _ in true },
        record: { _ in },
        currentProvider: { providerBox.items.last })
      for index in 1...40 {
        #expect(await tools.call("note.read", argumentsJSON: "{\"n\":\(index)}") == "feito")
      }
      providerBox.add(.codex)
      #expect(await tools.call("note.read", argumentsJSON: "{\"n\":41}") == "feito")
      #expect(executor.calls.count == 41)
    }

    @Test("G33.12 cancelamento e fechamento continuam bloqueando chamadas")
    func cancellationAndCloseStillBlock() async {
      let executor = FakeExecutor()
      let tools = session(specs: [Self.spec("note.read", effect: nil)], executor: executor)
      await tools.close()
      #expect(await tools.call("note.read", argumentsJSON: "{}") == ToolSession.cancelled)
      #expect(executor.calls.isEmpty)

      let openTools = session(specs: [Self.spec("note.read", effect: nil)], executor: executor)
      let cancelledResult = await Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return await openTools.call("note.read", argumentsJSON: "{}")
      }.value
      #expect(cancelledResult == ToolSession.cancelled)
      #expect(executor.calls.isEmpty)
    }

    @Test("G33.13 acoes protegidas continuam exigindo confirmacao")
    func protectedActionsStillRequireAuthorization() async {
      let effects: [(String, ActionKind)] = [
        ("pay.now", .spend),
        ("mail.send", .send),
        ("file.remove", .delete),
        ("post.publish", .publish),
      ]
      let requests = Box<ActionRequest>()
      let executor = FakeExecutor()
      let specs = effects.map { Self.spec($0.0, effect: $0.1) }
      let tools = session(specs: specs, executor: executor, requests: requests, allow: false)
      for (name, _) in effects {
        #expect(await tools.call(name, argumentsJSON: "{}") == ToolSession.denied)
      }
      #expect(requests.items.count == effects.count)
      #expect(executor.calls.isEmpty)
    }

    @Test("G33.14 ferramentas locais da Apple executam alem da terceira chamada")
    func localAppleToolsRunFourthCall() async throws {
      if #available(macOS 27.0, *) {
        let count = Box<Int>()
        let bridge = await MainActor.run {
          SiegDesktopBridge { operation, query, _, _ in
            count.add(1)
            return "\(operation):\(query):\(count.items.count)"
          }
        }
        let sieg = SiegDesktopTool(bridge: bridge, originalRequest: "info")
        for index in 1...4 {
          let out = try await sieg.call(
            arguments: .init(operation: "app_info", query: "v\(index)", minutes: 0))
          #expect(out == "app_info:v\(index):\(index)")
        }
        #expect(count.items.count == 4)

        let ada = AdaGitHubTool(context: AdaGitHubContext())
        for _ in 1...4 {
          let out = try await ada.call(arguments: .init(topic: "github"))
          #expect(!out.contains("limit reached"))
        }
      }
    }
  }
}
