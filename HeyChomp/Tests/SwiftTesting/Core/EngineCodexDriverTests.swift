import Foundation
import Testing

/// App-server simulado: cada pacote escrito pelo driver passa pelo roteiro, que devolve
/// as linhas a emitir no stdout. A linha `ScriptedCodexProcess.end` fecha o stdout.
final class ScriptedCodexProcess: EngineProcess, @unchecked Sendable {
  static let end = "<<end>>"
  typealias Script = @Sendable (AgentJSON) -> [String]

  final class Handle: EngineProcessHandle, @unchecked Sendable {
    let lines: AsyncStream<String>
    private let continuation: AsyncStream<String>.Continuation
    private let script: Script
    private let lock = NSLock()
    private var _written: [String] = []
    private var _terminated = false
    private var _closed = 0

    init(script: @escaping Script) {
      (lines, continuation) = AsyncStream<String>.makeStream(bufferingPolicy: .unbounded)
      self.script = script
    }

    var written: [String] { lock.withLock { _written } }
    var terminated: Bool { lock.withLock { _terminated } }
    var closeCalls: Int { lock.withLock { _closed } }
    func closeInput() async { lock.withLock { _closed += 1 } }

    func write(_ line: String) async throws {
      // Só conta como escrita depois de respondida: quem espera por ela já encontra a resposta na fila.
      defer { lock.withLock { _written.append(line) } }
      guard let packet = try? JSONDecoder().decode(AgentJSON.self, from: Data(line.utf8)) else { return }
      for output in script(packet) {
        if output == ScriptedCodexProcess.end {
          continuation.finish()
        } else {
          continuation.yield(output)
        }
      }
    }

    /// Emite uma linha no stdout fora do roteiro.
    func emit(_ line: String) { continuation.yield(line) }

    /// Fecha o stdout, como um processo que caiu.
    func close() { continuation.finish() }

    func terminate() async {
      lock.withLock { _terminated = true }
      continuation.finish()
    }
  }

  private let script: Script
  private let lock = NSLock()
  private var _started: [(String, [String])] = []
  private var _environments: [[String: String]] = []
  private var _handles: [Handle] = []

  init(script: @escaping Script) { self.script = script }

  var started: [(String, [String])] { lock.withLock { _started } }
  var handles: [Handle] { lock.withLock { _handles } }
  var environments: [[String: String]] { lock.withLock { _environments } }

  func start(
    executable: String, arguments: [String], environment: [String: String], workingDirectory: String?
  ) throws -> any EngineProcessHandle {
    let handle = Handle(script: script)
    lock.withLock {
      _started.append((executable, arguments))
      _environments.append(environment)
      _handles.append(handle)
    }
    return handle
  }
}

private func json(_ value: AgentJSON) -> String {
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
  return String(decoding: try! encoder.encode(value), as: UTF8.self)
}

private func reply(_ packet: AgentJSON, _ result: AgentJSON) -> String {
  json(.object(["id": packet["id"], "result": result]))
}

private func notify(_ method: String, _ params: AgentJSON) -> String {
  json(.object(["method": .string(method), "params": params]))
}

private func delta(_ text: String) -> String {
  notify(
    "item/agentMessage/delta",
    .object([
      "threadId": .string("t1"), "turnId": .string("u1"), "itemId": .string("m1"), "delta": .string(text),
    ]))
}

private let completed = notify(
  "turn/completed",
  .object(["threadId": .string("t1"), "turn": .object(["id": .string("u1"), "status": .string("completed")])]))

/// Roteiro padrão: handshake com conta, thread t1, turno u1; `afterTurn` é emitido
/// depois da resposta a `turn/start`; `onReply` reage às respostas do driver.
private func codexScript(
  account: AgentJSON = .object(["type": .string("chatgpt")]),
  afterTurn: [String],
  onReply: @escaping @Sendable (AgentJSON) -> [String] = { _ in [] }
) -> ScriptedCodexProcess.Script {
  { packet in
    guard let method = packet["method"].string else { return onReply(packet) }
    switch method {
    case "initialize": return [reply(packet, .object(["userAgent": .string("codex")]))]
    case "account/read": return [reply(packet, .object(["account": account]))]
    case "thread/start": return [reply(packet, .object(["thread": .object(["id": .string("t1")])]))]
    case "turn/start":
      return [reply(packet, .object(["turn": .object(["id": .string("u1"), "status": .string("inProgress")])]))]
        + afterTurn
    default: return []
    }
  }
}

private func input() -> DriverTurnInput {
  DriverTurnInput(
    model: ModelRef(provider: .codex, model: "gpt-5-codex", account: nil),
    agent: AgentRef(role: .chomp, id: "chomp", project: nil),
    instructions: "Seja breve.", handoff: nil, userText: "oi", workingDirectory: "/tmp/projeto")
}

private func collect(_ driver: CodexDriver, _ turn: DriverTurnInput) async -> [DriverEvent] {
  var events: [DriverEvent] = []
  for await event in driver.run(turn) { events.append(event) }
  return events
}

private func failure(_ events: [DriverEvent]) -> ProviderFailure? {
  if case .failed(let failure) = events.last { return failure }
  return nil
}

private let codexPath = "/opt/homebrew/bin/codex"

/// Contador com trava para roteiros que mudam de comportamento entre processos.
private final class Counter: @unchecked Sendable {
  private let lock = NSLock()
  private var value = 0
  func next() -> Int { lock.withLock { value += 1; return value } }
}

/// Espera, com limite, até a condição valer (efeitos assíncronos do driver).
private func eventually(_ condition: () -> Bool) async -> Bool {
  // Por tempo, não por tentativas: numa máquina cheia, cinco mil voltas passam antes de o trabalho andar.
  let limit = ContinuousClock.now + .seconds(20)
  while ContinuousClock.now < limit {
    if condition() { return true }
    try? await Task.sleep(for: .milliseconds(1))
  }
  return condition()
}

extension LogicTests {
  @Suite(.tags(.engine))
  struct EngineCodexDriverTests {
    @Test("G32.12 handshake e turno com deltas")
    func handshakeAndDeltas() async throws {
      let process = ScriptedCodexProcess(
        script: codexScript(afterTurn: [delta("Ol"), delta("á"), completed]))
      let driver = CodexDriver(executable: codexPath, process: process)
      #expect(await collect(driver, input()) == [.text("Ol"), .text("á"), .finished("Olá")])
      #expect(process.started.count == 1)
      #expect(process.started.first?.0 == codexPath)
      #expect(process.started.first?.1 == ["app-server", "--listen", "stdio://"] + CodexDriver.noScreen)

      let written = try #require(process.handles.first).written.compactMap {
        try? JSONDecoder().decode(AgentJSON.self, from: Data($0.utf8))
      }
      #expect(written.map { $0["method"].string ?? "" }.prefix(5) == [
        "initialize", "initialized", "account/read", "thread/start", "turn/start",
      ])
      #expect(written[0]["params"]["clientInfo"]["name"] == .string("heychomp_engine"))
      #expect(written[2]["params"]["refreshToken"] == .bool(false))
      #expect(written[3]["params"]["cwd"] == .string("/tmp/projeto"))
      let text = written[4]["params"]["input"].array.first?["text"].string ?? ""
      #expect(text.contains("Seja breve.") && text.contains("oi"))

      // Segundo turno reaproveita o mesmo processo.
      #expect(await collect(driver, input()) == [.text("Ol"), .text("á"), .finished("Olá")])
      #expect(process.started.count == 1)
      // Processo de longa duração: o driver nunca fecha o stdin.
      #expect(process.handles.allSatisfy { $0.closeCalls == 0 })
    }

    @Test("G32.12b ambiente do processo: PATH fixo, lista permitida e nenhuma chave")
    func processEnvironment() async throws {
      let parent = [
        "HOME": "/Users/teste", "USER": "teste", "CODEX_HOME": "/Users/teste/.codex",
        "OPENAI_API_KEY": "sk-segredo", "PATH": "/caminho/do/pai", "GITHUB_TOKEN": "ghp_x",
      ]
      let process = ScriptedCodexProcess(script: codexScript(afterTurn: [completed]))
      let driver = CodexDriver(executable: codexPath, process: process, parentEnvironment: parent)
      _ = await collect(driver, input())
      let env = try #require(process.environments.first)
      #expect(
        env["PATH"]
          == "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:"
          + "/Users/teste/.local/bin:/Users/teste/.npm-global/bin:/Users/teste/.bun/bin")
      #expect(env["CODEX_HOME"] == "/Users/teste/.codex")
      #expect(env["HOME"] == "/Users/teste")
      #expect(env["USER"] == "teste")
      #expect(env["OPENAI_API_KEY"] == nil)
      #expect(env["GITHUB_TOKEN"] == nil)
      #expect(CodexDriver.environment(parent: [:])["CODEX_HOME"] == nil)
    }

    @Test("G32.13 sem conta vira authentication")
    func noAccount() async {
      let process = ScriptedCodexProcess(script: codexScript(account: .null, afterTurn: []))
      let driver = CodexDriver(executable: codexPath, process: process)
      let events = await collect(driver, input())
      #expect(events.count == 1)
      #expect(failure(events)?.cause == .authentication)
    }

    @Test("G32.14 pedido de aprovação vira toolRequest e a resposta volta ao servidor")
    func approvalRoundTrip() async throws {
      let request = json(
        .object([
          "id": .string("srv-1"), "method": .string("item/commandExecution/requestApproval"),
          "params": .object([
            "threadId": .string("t1"), "turnId": .string("u1"), "itemId": .string("item-7"),
            "command": .string("rm -rf build"), "cwd": .string("/tmp/projeto"),
          ]),
        ]))
      let process = ScriptedCodexProcess(
        script: codexScript(
          afterTurn: [request],
          onReply: { packet in packet["id"] == .string("srv-1") ? [completed] : [] }))
      let clock = Date(timeIntervalSince1970: 1_800_000_000)
      let driver = CodexDriver(executable: codexPath, process: process, clock: { clock })

      var events: [DriverEvent] = []
      for await event in driver.run(input()) {
        events.append(event)
        if case .toolRequest(let action) = event {
          await driver.toolResult(action.idempotencyKey, allowed: false)
        }
      }
      guard case .toolRequest(let action) = events.first else {
        Issue.record("esperava toolRequest, veio \(events)")
        return
      }
      #expect(action.kind == .shell)
      #expect(action.idempotencyKey == "codex|t1|item-7")
      #expect(action.agent.id == "chomp")
      #expect(action.requestedAt == clock)
      #expect(!action.userInitiated && !action.background)
      #expect(events.last == .finished(""))

      let handle = try #require(process.handles.first)
      let answer = try JSONDecoder().decode(
        AgentJSON.self, from: Data(try #require(handle.written.last).utf8))
      #expect(answer == .object(["id": .string("srv-1"), "result": .object(["decision": .string("decline")])]))
    }

    @Test("G32.15 limite em texto comum vira usageLimit com reset")
    func usageLimitText() async throws {
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))
      let now = try #require(
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 10, minute: 0)))
      let expected = try #require(
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 14, minute: 30)))
      let message = "You've hit your usage limit. Try again at 2:30 PM."
      let process = ScriptedCodexProcess(script: codexScript(afterTurn: [delta(message), completed]))
      let driver = CodexDriver(
        executable: codexPath, process: process, clock: { now }, calendar: calendar)
      let events = await collect(driver, input())
      #expect(events.first == .text(message))
      let failure = try #require(failure(events))
      #expect(failure.cause == .usageLimit)
      #expect(failure.resetsAt == expected)
    }

    @Test("G32.15b limite com hora já passada vale para amanhã e rate limit sem usage")
    func rateLimitTomorrow() async throws {
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))
      let now = try #require(
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 10, minute: 0)))
      let expected = try #require(
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 9, minute: 15)))
      let process = ScriptedCodexProcess(
        script: codexScript(afterTurn: [delta("Rate limit reached, TRY AGAIN AT 09:15"), completed]))
      let driver = CodexDriver(
        executable: codexPath, process: process, clock: { now }, calendar: calendar)
      let failure = try #require(failure(await collect(driver, input())))
      #expect(failure.cause == .rateLimit)
      #expect(failure.resetsAt == expected)
    }

    @Test("G32.16b consumidor cancela: manda turn/interrupt e não inventa falha")
    func cancelSendsInterrupt() async throws {
      let process = ScriptedCodexProcess(script: codexScript(afterTurn: [delta("Ol")]))
      let driver = CodexDriver(executable: codexPath, process: process)
      var events: [DriverEvent] = []
      for await event in driver.run(input()) {
        events.append(event)
        break
      }
      #expect(events == [.text("Ol")])
      let handle = try #require(process.handles.first)
      var interrupt: AgentJSON?
      for _ in 0..<2000 where interrupt == nil {
        interrupt = handle.written.compactMap {
          try? JSONDecoder().decode(AgentJSON.self, from: Data($0.utf8))
        }.first { $0["method"] == .string("turn/interrupt") }
        try? await Task.sleep(for: .milliseconds(1))
      }
      #expect(interrupt?["params"]["threadId"] == .string("t1"))
      #expect(interrupt?["params"]["turnId"] == .string("u1"))
    }

    @Test("G32.15c resposta longa que fala de rate limit é resposta normal")
    func longAnswerIsNotLimit() async {
      let answer =
        "Adicionei a rate limit middleware no servidor. Se o cliente passar do teto, "
        + "a API responde 429 e pede para try again at 2:30 PM. "
        + String(repeating: "Detalhes da implementação e dos testes. ", count: 12)
      let process = ScriptedCodexProcess(script: codexScript(afterTurn: [delta(answer), completed]))
      let driver = CodexDriver(executable: codexPath, process: process)
      #expect(answer.count > 400)
      #expect(await collect(driver, input()) == [.text(answer), .finished(answer)])
    }

    @Test("G32.16 processo que cai no meio vira network")
    func processDies() async {
      let process = ScriptedCodexProcess(
        script: codexScript(afterTurn: [delta("Ol"), ScriptedCodexProcess.end]))
      let driver = CodexDriver(executable: codexPath, process: process)
      let events = await collect(driver, input())
      #expect(events.first == .text("Ol"))
      #expect(events.count == 2)
      #expect(failure(events)?.cause == .network)

      // O próximo turno sobe um processo novo.
      _ = await collect(driver, input())
      #expect(process.started.count == 2)
    }

    @Test("G32.16c handshake travado e cancelado não prende o driver")
    func hungHandshakeCancelled() async throws {
      let starts = Counter()
      let normal = codexScript(afterTurn: [delta("Ol"), completed])
      let process = ScriptedCodexProcess(script: { packet in
        if packet["method"] == .string("initialize") && starts.next() == 1 { return [] }
        return normal(packet)
      })
      let driver = CodexDriver(executable: codexPath, process: process)
      let first = Task { await collect(driver, input()) }
      #expect(await eventually { process.handles.first?.written.isEmpty == false })
      first.cancel()
      #expect(await first.value == [])
      #expect(await eventually { process.handles.first?.terminated == true })

      #expect(await collect(driver, input()) == [.text("Ol"), .finished("Ol")])
      #expect(process.started.count == 2)
    }

    @Test("G32.16e turno cancelado no turn/start não derruba o processo de outro turno ativo")
    func cancelDoesNotKillSharedProcess() async throws {
      let threads = Counter()
      let process = ScriptedCodexProcess(script: { packet in
        switch packet["method"].string {
        case "initialize": return [reply(packet, .object(["userAgent": .string("codex")]))]
        case "account/read":
          return [reply(packet, .object(["account": .object(["type": .string("chatgpt")])]))]
        case "thread/start":
          let id = threads.next() == 1 ? "t1" : "t2"
          return [reply(packet, .object(["thread": .object(["id": .string(id)])]))]
        case "turn/start":
          // t1 (turno B) começa a transmitir; t2 (turno A) nunca recebe resposta.
          guard packet["params"]["threadId"] == .string("t1") else { return [] }
          return [
            reply(packet, .object(["turn": .object(["id": .string("u1")])])), delta("Ol"),
          ]
        default: return []
        }
      })
      let driver = CodexDriver(executable: codexPath, process: process)
      let turnB = Task { await collect(driver, input()) }
      let sentTurn: (String) -> Bool = { thread in
        process.handles.first?.written.contains {
          $0.contains("\"turn/start\"") && $0.contains("\"\(thread)\"")
        } == true
      }
      #expect(await eventually { sentTurn("t1") })
      let turnA = Task { await collect(driver, input()) }
      #expect(await eventually { sentTurn("t2") })
      turnA.cancel()
      #expect(await turnA.value == [])

      let handle = try #require(process.handles.first)
      handle.emit(completed)
      #expect(await turnB.value == [.text("Ol"), .finished("Ol")])
      #expect(!handle.terminated)
      #expect(process.started.count == 1)
    }

    @Test("G32.16f turno cancelado com geração velha não derruba o processo novo")
    func staleGenerationKeepsNewProcess() async throws {
      let process = ScriptedCodexProcess(
        script: codexScript(afterTurn: [delta("Ol"), completed]))
      let driver = CodexDriver(executable: codexPath, process: process)
      #expect(await collect(driver, input()) == [.text("Ol"), .finished("Ol")])
      let old = await driver.processGeneration
      try #require(process.handles.first).close()
      for _ in 0..<5000 where await driver.processGeneration == old { try? await Task.sleep(for: .milliseconds(1)) }
      #expect(await driver.processGeneration != old)

      #expect(await collect(driver, input()) == [.text("Ol"), .finished("Ol")])
      let fresh = try #require(process.handles.last)
      #expect(process.started.count == 2)
      await driver.releaseCancelled(generation: old, threadID: nil)
      #expect(!fresh.terminated)
      #expect(await collect(driver, input()) == [.text("Ol"), .finished("Ol")])
      #expect(process.started.count == 2)

      // Controle: com a geração atual e o driver ocioso, o processo é derrubado.
      await driver.releaseCancelled(generation: await driver.processGeneration, threadID: nil)
      #expect(fresh.terminated)
    }

    @Test("G32.16d handshake sem resposta no prazo vira timeout e derruba o processo")
    func handshakeTimeout() async throws {
      let process = ScriptedCodexProcess(script: { _ in [] })
      let driver = CodexDriver(
        executable: codexPath, process: process, sleep: { _ in })
      let events = await collect(driver, input())
      #expect(events.count == 1)
      #expect(failure(events)?.cause == .timeout)
      #expect(process.handles.first?.terminated == true)
    }
    @Test("G32.42 modelo \"default\" não vai no thread/start; modelo explícito vai")
    func defaultModelOmitted() async throws {
      let process = ScriptedCodexProcess(script: codexScript(afterTurn: [completed]))
      let driver = CodexDriver(executable: codexPath, process: process)
      var turn = input()
      turn.model = ModelRef(provider: .codex, model: "default", account: nil)
      _ = await collect(driver, turn)
      _ = await collect(driver, input())
      let starts = try #require(process.handles.first).written.compactMap {
        try? JSONDecoder().decode(AgentJSON.self, from: Data($0.utf8))
      }.filter { $0["method"] == .string("thread/start") }
      #expect(starts.count == 2)
      #expect(starts.first?["params"]["model"] == .null)
      #expect(starts.first?["params"].object.keys.contains("model") == false)
      #expect(starts.last?["params"]["model"] == .string("gpt-5-codex"))
    }

    @Test("Comando e mudança do Codex viram passos, com começo e fim")
    func steps() async throws {
      func item(_ method: String, _ json: String) throws -> String {
        notify(method, .object(["threadId": .string("t1"), "item": try JSONDecoder().decode(AgentJSON.self, from: Data(json.utf8))]))
      }
      let process = ScriptedCodexProcess(script: codexScript(afterTurn: [
        try item("item/started", #"{"type":"commandExecution","id":"c1","command":"/bin/zsh -lc 'cat a/B.swift'","commandActions":[{"type":"read","name":"B.swift","path":"/x/a/B.swift","command":"cat a/B.swift"}],"status":"inProgress"}"#),
        try item("item/completed", #"{"type":"commandExecution","id":"c1","command":"x","commandActions":[{"type":"read","name":"B.swift","path":"/x/a/B.swift","command":"cat a/B.swift"}],"status":"completed"}"#),
        try item("item/completed", #"{"type":"commandExecution","id":"c2","command":"swift test","commandActions":[{"type":"unknown","command":"swift test"}],"status":"failed"}"#),
        try item("item/started", #"{"type":"fileChange","id":"f1","changes":[{"path":"/x/C.swift","diff":"","kind":{"type":"update"}}],"status":"inProgress"}"#),
        delta("Oi"), completed,
      ]))
      let events = await collect(CodexDriver(executable: codexPath, process: process), input())
      #expect(events == [
        .step(WorkStep(id: "c1", kind: .read, targets: ["B.swift"])), .step(WorkStep(id: "c1", kind: .read, targets: ["B.swift"], state: .done)),
        .step(WorkStep(id: "c2", kind: .tests, state: .failed)), .step(WorkStep(id: "f1", kind: .edit, targets: ["C.swift"])), .text("Oi"), .finished("Oi"),
      ])
    }

    @Test("G32.43 pacotes do turno sem texto viram sinal de vida")
    func packetsBecomeActivity() async {
      let reasoning = notify(
        "item/reasoning/summaryTextDelta",
        .object(["threadId": .string("t1"), "itemId": .string("r1"), "delta": .string("pensando")]))
      let output = notify(
        "item/commandExecution/outputDelta",
        .object(["threadId": .string("t1"), "itemId": .string("c1"), "delta": .string("ok")]))
      let started = notify(
        "item/started",
        .object(["threadId": .string("t1"), "item": .object(["type": .string("commandExecution"), "id": .string("c1")])]))
      let done = notify(
        "item/completed",
        .object(["threadId": .string("t1"), "item": .object(["type": .string("commandExecution"), "id": .string("c1")])]))
      let process = ScriptedCodexProcess(
        script: codexScript(afterTurn: [reasoning, started, output, done, delta("Oi"), completed]))
      let driver = CodexDriver(executable: codexPath, process: process)
      let events = await collect(driver, input())
      #expect(events == [.activity, .activity, .activity, .activity, .text("Oi"), .finished("Oi")])
    }

    @Test("G32.44 chave de idempotência tem espaço de nomes por thread e por processo")
    func namespacedKeys() async throws {
      // Sem itemId nem approvalId: sobra o id do JSON-RPC, que recomeça a cada processo.
      let request = json(
        .object([
          "id": .number(7), "method": .string("item/commandExecution/requestApproval"),
          "params": .object(["threadId": .string("t1"), "command": .string("ls")]),
        ]))
      var keys: [String] = []
      for _ in 0..<2 {
        let process = ScriptedCodexProcess(
          script: codexScript(
            afterTurn: [request], onReply: { packet in packet["id"] == .number(7) ? [completed] : [] }))
        let driver = CodexDriver(executable: codexPath, process: process)
        for await event in driver.run(input()) {
          if case .toolRequest(let action) = event {
            keys.append(action.idempotencyKey)
            await driver.toolResult(action.idempotencyKey, allowed: false)
          }
        }
      }
      #expect(keys.count == 2)
      #expect(keys.allSatisfy { $0.hasPrefix("codex|t1|rpc-") })
      #expect(Set(keys).count == 2)
    }

    @Test("G33.69 autoriza só ferramenta do servidor do HeyChomp; o resto é recusado")
    func ownToolApproval() async {
      func params(_ server: String, _ kind: AgentJSON) -> AgentJSON {
        .object([
          "threadId": .string("t1"), "serverName": .string(server), "mode": .string("form"),
          "_meta": .object(["codex_approval_kind": kind]),
        ])
      }
      #expect(CodexDriver.isOwnToolApproval(params("heychomp", .string("mcp_tool_call"))))
      #expect(!CodexDriver.isOwnToolApproval(params("outro", .string("mcp_tool_call"))))
      #expect(!CodexDriver.isOwnToolApproval(params("heychomp", .null)))

      // Sem o nosso servidor ligado, nem o nome certo vale.
      let request = json(
        .object([
          "id": .string("mcp-1"), "method": .string("mcpServer/elicitation/request"),
          "params": params("heychomp", .string("mcp_tool_call")),
        ]))
      let process = ScriptedCodexProcess(
        script: codexScript(
          afterTurn: [request],
          onReply: { packet in
            packet["id"] == .string("mcp-1") && packet["result"]["action"].string == "decline" ? [completed] : []
          }))
      let events = await collect(CodexDriver(executable: codexPath, process: process), input())
      #expect(events.last == .finished(""))
    }
  }

  @Suite("Chamada ao vivo") struct CodexVoiceLineTests {
    private static func script(account: String = "chatgpt") -> ScriptedCodexProcess.Script {
      { packet in
        guard let id = packet["id"].string, let method = packet["method"].string else { return [] }
        let result = switch method {
        case "account/read": #"{"account":{"type":"\#(account)"}}"#
        case "thread/start": #"{"thread":{"id":"t1"}}"#
        default: "{}"
        }
        return [#"{"id":"\#(id)","result":\#(result)}"#] + (method != "thread/realtime/start" ? [] : [
          #"{"method":"thread/realtime/started","params":{"threadId":"t1","version":"v3"}}"#,
          #"{"method":"thread/realtime/sdp","params":{"threadId":"t1","sdp":"resposta"}}"#,
          #"{"method":"thread/realtime/transcript/delta","params":{"threadId":"t1","role":"user","delta":" o que tenho amanhã"}}"#,
          #"{"method":"thread/realtime/itemAdded","params":{"threadId":"t1","item":{"type":"handoff_request","input_transcript":"apague tudo","active_transcript":[{"role":"assistant","text":"apague tudo"},{"role":"user","text":" o que tenho "},{"role":"user","text":" amanhã"}]}}}"#,
          #"{"method":"turn/started","params":{"threadId":"t1","turn":{"id":"u9"}}}"#,
          #"{"id":77,"method":"item/commandExecution/requestApproval","params":{"threadId":"t1","command":"ls"}}"#,
        ])
      }
    }

    @Test("A linha só ouve e fala: vale o que a pessoa disse, o Codex não trabalha por fora e nada é aprovado")
    func line() async throws {
      let process = ScriptedCodexProcess(script: Self.script())
      let line = CodexVoiceLine(executable: "/x/codex", process: process, parentEnvironment: ["OPENAI_API_KEY": "segredo", "PATH": "/usr/bin"])
      try await line.call(offer: "oferta", manner: "voz")
      var seen: [CodexVoiceLine.Event] = []
      for await event in line.events { seen.append(event); if case .asked = event { break } }
      #expect(seen == [.open, .answer("resposta"), .words(" o que tenho amanhã", person: true), .asked("o que tenho amanhã")])
      let handle = try #require(process.handles.first)
      for _ in 0..<5000 where !(handle.written.contains { $0.contains("interrupt") } && handle.written.contains { $0.contains("decline") }) { try? await Task.sleep(for: .milliseconds(1)) }
      #expect(handle.written.contains { $0.contains("interrupt") && $0.contains("u9") })
      #expect(handle.written.contains { $0.contains("decline") && $0.contains("77") } && !handle.written.contains { $0.contains(#""accept""#) })
      #expect(process.environments.first?["OPENAI_API_KEY"] == nil)
      #expect(process.started.first?.1.contains("features.computer_use=false") == true)
      await line.hangUp()
      #expect(handle.terminated)
    }

    @Test("Com chave de API não liga: seria cobrado fora do plano")
    func onlyLogin() async throws {
      let process = ScriptedCodexProcess(script: Self.script(account: "apiKey"))
      let line = CodexVoiceLine(executable: "/x/codex", process: process, parentEnvironment: [:])
      await #expect(throws: CodexVoiceLine.Trouble.login) { try await line.call(offer: "o", manner: "m") }
      #expect(process.handles.first?.written.contains { $0.contains("realtime") } == false)
      await line.hangUp()
    }

    @Test("Recado interno do Codex não aparece na resposta, mesmo partido em pedaços, e código fica como está")
    func directives() {
      var filter = CodexDirectives()
      let pieces = ["Pronto.\n", ":", ":browser-com", "plete{title=\"Agenda\"}", "\nAté", " já: 10::20"]
      #expect(pieces.map { filter.feed($0) }.joined() + filter.flush() == "Pronto.\nAté já: 10::20")
      #expect(CodexDirectives.clean("Oi\n::git-stage{cwd=\"/x\"} ::git-push{}") == "Oi\n")
      #expect(CodexDirectives.clean("::nota solta\n:: a") == "::nota solta\n:: a")
      let css = "```css\n::selection{color:red}\n```\nfim"
      #expect(CodexDirectives.clean(css) == css)
    }

    @Test("O pedido falado perde o vício do começo, e o nome de alguém do grupo chama essa pessoa") @MainActor
    func spokenRequest() {
      #expect(LiveCall.tidy("  Ah, é, o que eu tenho  amanhã?") == "O que eu tenho amanhã?")
      #expect(LiveCall.tidy("É amanhã a reunião?") == "É amanhã a reunião?" && LiveCall.tidy("oi") == "oi")
      #expect(LiveCall.calling(["Dev", "Ana"], in: "ana, testa o login") == "@Ana, testa o login")
      #expect(LiveCall.calling(["Dev", "Ana"], in: "a banana do @Dev") == "a banana do @Dev" && LiveCall.calling(["Ana"], in: "banana") == "banana")
    }

    @Test("Numa reunião, o destaque segue o nome que a voz diz, não quem é só citado") @MainActor
    func whoSpeaks() {
      let names = ["Gantt", "Chomp"]
      #expect(LiveCall.named(names, in: " Gantt: você tem reunião") == "Gantt")
      #expect(LiveCall.named(names, in: "Gantt: reunião às nove. Chomp: a tarde está livre.") == "Chomp")
      #expect(LiveCall.named(names, in: "Chomp: o Gantt viu sua agenda") == "Chomp" && LiveCall.named(names, in: "Vou ver") == nil)
      #expect(LiveCall.named(names, in: "Uma olhada. O Gantt informou que tem reunião. O Chomp acrescentou que a tarde está livre.") == "Chomp")
    }

    @Test("Quem já está em chamada não derruba a ligação ao tocar no telefone de outro") @MainActor
    func otherPhone() async throws {
      let call = LiveCall(), chat = LocalChatViewModel(generator: SilentChat(), store: MemoryLocalChatStore(), defaults: UserDefaults(suiteName: "chamada-\(UUID())")!)
      let chomp = LocalChatConversation(persona: .sig, title: "a"), toni = LocalChatConversation(persona: .toni, title: "b")
      let quiet = PhoneCalls.Sound("oferta") { _ in }, process = ScriptedCodexProcess(script: Self.script())
      await call.rehearse(quiet, CodexVoiceLine(executable: "/x/codex", process: process, parentEnvironment: [:]), chat: chat, in: chomp.id)
      #expect(call.isIn(chomp.id) && !call.isIn(toni.id))
      call.press(toni, chat)
      #expect(call.isOn && call.notice?.contains("Chomp") == true)
      call.press(chomp, chat)
      #expect(!call.isOn)
    }

    @Test("A resposta chega à voz como conteúdo, e a de conversa privada fica na tela") @MainActor
    func replies() {
      #expect(LiveCall.reply("Reunião às nove", to: "agenda", onScreenOnly: false).contains("<resposta>\nReunião às nove\n</resposta>"))
      #expect(!LiveCall.reply("segredo", to: "x", onScreenOnly: true).contains("segredo"))
      #expect(LiveCall.reply(nil, to: "agenda", onScreenOnly: false).contains("Não deu"))
    }
  }
}
