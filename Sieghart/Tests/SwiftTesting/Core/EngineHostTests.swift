import Foundation
import Testing

private struct HostEnvironment: EngineEnvironment {
  var endpoints: Set<String> = []
  var apple = false
  var homeDirectory = "/nonexistent-home"
  var searchPath: [String] = []
  var macOSSupportsFoundationModels: Bool { apple }
  var pccEntitled = false
  func isExecutable(_ path: String) -> Bool { false }
  func fileExists(_ path: String) -> Bool { false }
  func localEndpointResponds(_ url: URL) async -> Bool { endpoints.contains(url.absoluteString) }
  func hasStoredAPIKey(_ provider: ProviderID) -> Bool { false }
}

/// Sem processo real: qualquer início de CLI falha.
private struct NoProcess: EngineProcess {
  func start(
    executable: String, arguments: [String], environment: [String: String], workingDirectory: String?
  ) throws -> any EngineProcessHandle { throw EngineIOError.startFailed }
}

private struct FakeAppleText: AppleTextGenerating {
  var snapshots: [String] = ["Oi"]
  func stream(instructions: String, prompt: String, tools: ToolSession?)
    -> AsyncThrowingStream<String, Error>
  {
    let snapshots = snapshots
    return AsyncThrowingStream { continuation in
      for item in snapshots { continuation.yield(item) }
      continuation.finish()
    }
  }
}

private let ollamaProbe = "http://127.0.0.1:11434/api/tags"
private let ollamaModel = ModelRef(provider: .ollama, model: "llama", account: nil)
private let hostAgent = AgentRef(role: .chomp, id: "chomp", project: nil)
private let hostNow = Date(timeIntervalSince1970: 1_800_000_000)

private func tempDirectory() -> URL {
  FileManager.default.temporaryDirectory.appendingPathComponent("engine-host-\(UUID().uuidString)")
}

@MainActor private func makeHost(
  _ environment: HostEnvironment, http: FakeEngineHTTP, directory: URL,
  usage: (any UsageSource)? = nil
) -> EngineHost {
  EngineHost(
    environment: environment, process: NoProcess(), http: http,
    secrets: KeychainEngineSecrets(store: HostMemoryKeychain()), apple: FakeAppleText(),
    usage: usage, stateDirectory: directory, clock: { hostNow }, sleep: { try? await Task.sleep(for: $0) })
}

/// Pedidos de conversa (sem contar a leitura da lista de modelos do Ollama).
private func chatRequests(_ http: FakeEngineHTTP) -> Int {
  http.requests.filter { $0.url?.path.hasSuffix("/chat/completions") == true }.count
}

private final class HostMemoryKeychain: KeychainStore, @unchecked Sendable {
  func read(service: String, account: String) -> Data? { nil }
  func write(_ data: Data, service: String, account: String) throws {}
  func delete(service: String, account: String) throws {}
}

@MainActor private func run(
  _ host: EngineHost, choice: ModelRef?, text: String = "oi"
) async -> [EngineEvent] {
  await host.refresh()
  var events: [EngineEvent] = []
  for await event in host.send(text, agent: hostAgent, transcript: [], userChoice: choice) {
    events.append(event)
  }
  return events
}

private func sse(_ text: String) -> [String] {
  ["data: {\"choices\":[{\"delta\":{\"content\":\"\(text)\"}}]}", "data: [DONE]"]
}

/// Anfitrião simulado: entrega eventos fixos e grava as respostas de permissão.
@MainActor private final class ScriptedHost: EngineChatHosting {
  var events: [EngineEvent]
  private(set) var responses: [String] = []
  private(set) var requests: [(String, [TranscriptEntry])] = []
  var hasReadyProvider = true
  init(_ events: [EngineEvent]) { self.events = events }
  func turn(
    _ text: String, agent: AgentRef, transcript: [TranscriptEntry], instructions: String,
    conversationID: String?, userChoice: ModelRef?
  ) async -> AsyncStream<EngineEvent> {
    requests.append((text, transcript))
    let events = events
    return AsyncStream { continuation in
      for event in events { continuation.yield(event) }
      continuation.finish()
    }
  }
  func respond(_ key: String, allow: Bool, always: Bool) async {
    responses.append("\(key):\(allow):\(always)")
  }
}

@MainActor private final class ScriptedChat: LocalChatGenerating {
  var readiness: LocalChatReadiness { .available }
  func generate(
    history: [LocalChatMessage], persona: LocalChatPersona,
    onSnapshot: @escaping @MainActor (String) -> Void
  ) async throws -> String { "" }
}

private struct HangingUsage: UsageSource {
  func windows(for model: ModelRef) async throws -> [UsageWindow]? {
    try await Task.sleep(for: .seconds(60))
    return nil
  }
}

/// Gerador lento: espera `delay` e responde (simula esperas de reset ou CLI demorada).
@MainActor private final class SlowChatGenerator: LocalChatGenerating {
  var readiness: LocalChatReadiness { .available }
  let delay: Duration
  init(delay: Duration) { self.delay = delay }
  func generate(
    history: [LocalChatMessage], persona: LocalChatPersona,
    onSnapshot: @escaping @MainActor (String) -> Void
  ) async throws -> String {
    onSnapshot("aguardando reset do Codex")
    try await Task.sleep(for: delay)
    return "Pronto"
  }
}

@MainActor private func slowReply(timeout: Duration?, delay: Duration) async -> (CodingAgentState, String?) {
  let model = LocalChatViewModel(generator: SlowChatGenerator(delay: delay), responseTimeout: timeout)
  let id = await model.create(.sig)!
  model.drafts[id] = "oi"
  model.send(to: id)
  while model.generatingID != nil { try? await Task.sleep(for: .milliseconds(20)) }
  return (model.states[id] ?? .ready, model.conversations.first?.messages.last?.text)
}

/// Ambiente que muda entre detecções: Codex instalado ou não, Ollama no ar ou não.
private final class MutableHostEnvironment: EngineEnvironment, @unchecked Sendable {
  private let lock = NSLock()
  private var _codex = false
  private var _probes = 0
  /// Quantas detecções olharam o Ollama.
  var probes: Int { lock.withLock { _probes } }
  private var _ollama = false
  var codex: Bool {
    get { lock.withLock { _codex } }
    set { lock.withLock { _codex = newValue } }
  }
  var ollama: Bool {
    get { lock.withLock { _ollama } }
    set { lock.withLock { _ollama = newValue } }
  }
  var homeDirectory: String { "/home-teste" }
  var searchPath: [String] { ["/bin-teste"] }
  var macOSSupportsFoundationModels: Bool { false }
  var pccEntitled: Bool { false }
  func isExecutable(_ path: String) -> Bool { codex && path == "/bin-teste/codex" }
  func fileExists(_ path: String) -> Bool { path == "/home-teste/.codex/auth.json" }
  func localEndpointResponds(_ url: URL) async -> Bool {
    guard url.absoluteString == ollamaProbe else { return false }
    return lock.withLock { _probes += 1; return _ollama }
  }
  func hasStoredAPIKey(_ provider: ProviderID) -> Bool { false }
}

/// Relógio do host que o teste avança.
private final class HostClock: @unchecked Sendable {
  private let lock = NSLock()
  private var current = hostNow
  var now: Date { lock.withLock { current } }
  func advance(_ seconds: TimeInterval) { lock.withLock { current += seconds } }
}

private func hostJSON(_ value: AgentJSON) -> String {
  String(decoding: try! JSONEncoder().encode(value), as: UTF8.self)
}

/// App-server mínimo: handshake com conta, uma thread por turno e resposta "Oi".
private func hostCodexScript() -> ScriptedCodexProcess.Script {
  let threads = HostCounter()
  return { packet in
    guard let method = packet["method"].string else { return [] }
    func reply(_ result: AgentJSON) -> String {
      hostJSON(.object(["id": packet["id"], "result": result]))
    }
    switch method {
    case "initialize": return [reply(.object([:]))]
    case "account/read": return [reply(.object(["account": .object(["type": .string("chatgpt")])]))]
    case "thread/start":
      return [reply(.object(["thread": .object(["id": .string("t\(threads.next())")])]))]
    case "turn/start":
      let thread = packet["params"]["threadId"]
      return [
        reply(.object(["turn": .object(["id": .string("u1")])])),
        hostJSON(.object([
          "method": .string("item/agentMessage/delta"),
          "params": .object(["threadId": thread, "itemId": .string("m1"), "delta": .string("Oi")]),
        ])),
        hostJSON(.object([
          "method": .string("turn/completed"),
          "params": .object([
            "threadId": thread, "turn": .object(["id": .string("u1"), "status": .string("completed")]),
          ]),
        ])),
      ]
    default: return []
    }
  }
}

private final class HostCounter: @unchecked Sendable {
  private let lock = NSLock()
  private var value = 0
  func next() -> Int { lock.withLock { value += 1; return value } }
}

/// Primeira leitura sem chave, as seguintes com chave.
private final class CountingReads: @unchecked Sendable {
  private let lock = NSLock()
  private var _count = 0
  var count: Int { lock.withLock { _count } }
  func next() -> Bool { lock.withLock { _count += 1; return _count > 1 } }
}

@MainActor private func turnEvents(_ host: EngineHost, choice: ModelRef?) async -> [EngineEvent] {
  var events: [EngineEvent] = []
  for await event in await host.turn("oi", agent: hostAgent, transcript: [], instructions: "", conversationID: nil, userChoice: choice) {
    events.append(event)
  }
  return events
}

extension LogicTests {
  @Suite(.tags(.engine), .timeLimit(.minutes(1)))
  @MainActor struct EngineHostTests {
    @Test("G32.29 host monta drivers só dos provedores prontos")
    func onlyReadyProviders() async {
      let directory = tempDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let http = FakeEngineHTTP(lines: sse("Olá"))
      let host = makeHost(HostEnvironment(endpoints: [ollamaProbe]), http: http, directory: directory)
      let events = await run(host, choice: ollamaModel)
      #expect(events.first == .started(ollamaModel))
      #expect(events.last == .finished("Olá", .done))
      #expect(chatRequests(http) == 1)

      // Codex não está instalado: sem driver, a escolha dele não vira plano.
      let codex = ModelRef(provider: .codex, model: "gpt", account: nil)
      let denied = await run(host, choice: codex)
      #expect(denied == [.failed(EngineHost.noProviderMessage)])
      #expect(chatRequests(http) == 1)
    }

    @Test("G32.30 registro de descanso sobrevive a reiniciar o host")
    func ledgerSurvivesRestart() async {
      let directory = tempDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let environment = HostEnvironment(endpoints: [ollamaProbe], apple: true)
      let failing = FakeEngineHTTP(
        status: 429, headers: ["retry-after": "3600"], lines: ["usage limit reached"])
      let first = makeHost(environment, http: failing, directory: directory)
      _ = await run(first, choice: ollamaModel)
      let apple = ModelRef(provider: .appleOnDevice, model: "default", account: nil)
      let rest = await first.currentLedger.restingUntil(ollamaModel, now: hostNow)
      #expect(rest != nil)

      let healthy = FakeEngineHTTP(lines: sse("Olá"))
      let second = makeHost(environment, http: healthy, directory: directory)
      let secondEvents = await run(second, choice: nil)
      #expect(await second.currentLedger.restingUntil(ollamaModel, now: hostNow) == rest)
      #expect(secondEvents.first == .started(apple))
      #expect(chatRequests(healthy) == 0)
    }

    @Test("G32.31 arquivos de estado com permissão 0600")
    func statePermissions() async throws {
      let directory = tempDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let host = makeHost(
        HostEnvironment(endpoints: [ollamaProbe]), http: FakeEngineHTTP(lines: sse("Olá")),
        directory: directory)
      _ = await run(host, choice: ollamaModel)
      for name in [EngineHost.ledgerFile, EngineHost.gateFile] {
        let attributes = try FileManager.default.attributesOfItem(
          atPath: directory.appendingPathComponent(name).path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
      }
      let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path)
      #expect(leftovers.filter { $0.hasSuffix(".tmp") }.isEmpty)
    }

    @Test("G32.32 gerador de chat entrega snapshots acumulados e o texto final")
    func accumulatedSnapshots() async throws {
      let host = ScriptedHost([.text("Ol"), .text("á"), .finished("Olá", .done)])
      let generator = EngineChatGenerator(host: host, instructions: { _ in "" })
      var snapshots: [String] = []
      let history = [
        LocalChatMessage(role: .user, text: "antes"),
        LocalChatMessage(role: .assistant, text: "resposta"),
        LocalChatMessage(role: .user, text: "agora"),
      ]
      let result = try await generator.generate(history: history, persona: .sig) { snapshots.append($0) }
      #expect(snapshots == ["Ol", "Olá"])
      #expect(result == "Olá")
      #expect(host.requests.first?.0 == "agora")
      #expect(host.requests.first?.1.map(\.text) == ["antes", "resposta"])
    }

    @Test("G32.33 troca aparece como linha discreta")
    func switchLine() async throws {
      let codex = ModelRef(provider: .codex, model: "gpt", account: nil)
      let claude = ModelRef(provider: .claudeCode, model: "sonnet", account: nil)
      let host = ScriptedHost([
        .started(codex), .switched(from: codex, to: claude, cause: .usageLimit), .started(claude),
        .text("Pronto"), .finished("Pronto", .done),
      ])
      let result = try await EngineChatGenerator(host: host, instructions: { _ in "" }).generate(
        history: [LocalChatMessage(role: .user, text: "oi")], persona: .sig) { _ in }
      let last = try #require(result.split(separator: "\n").last)
      #expect(last.contains("Claude"))
      #expect(result.hasPrefix("Pronto"))
    }

    @Test("G32.33b cartão que expira vira linha discreta e some")
    func permissionExpired() async throws {
      let request = ActionRequest(
        agent: hostAgent, tool: "shell", kind: .shell, target: "ls", summary: "listar",
        idempotencyKey: "k1", userInitiated: true, background: false, requestedAt: hostNow)
      let host = ScriptedHost([
        .permission(request), .denied(request, reason: "expirou"), .finished("Feito", .done),
      ])
      let center = EnginePermissionCenter()
      let result = try await EngineChatGenerator(host: host, center: center, instructions: { _ in "" })
        .generate(history: [LocalChatMessage(role: .user, text: "oi")], persona: .sig) { _ in }
      #expect(result == "Feito\n\nPedido expirou sem resposta.")
      #expect(center.pending.isEmpty)
    }

    @Test("G32.33c falha vira erro com a mensagem")
    func failureThrows() async {
      let host = ScriptedHost([.failed("sem modelo")])
      await #expect(throws: LocalChatError.generationFailed("sem modelo")) {
        _ = try await EngineChatGenerator(host: host, instructions: { _ in "" }).generate(
          history: [LocalChatMessage(role: .user, text: "oi")], persona: .sig) { _ in }
      }
    }

    @Test("G32.34 preferência desligada mantém o gerador antigo")
    func preferenceOff() {
      let suite = FileManager.default.temporaryDirectory.path + "/HeyChompTests-engine-host-\(UUID().uuidString)"
      let defaults = UserDefaults(suiteName: suite)!
      defer { defaults.removePersistentDomain(forName: suite) }
      let off = LocalChatViewModel.makeGenerator(github: nil, defaults: defaults) {
        EngineChatGenerator(host: ScriptedHost([]), instructions: { _ in "" })
      }
      #expect(off is AppleLocalChatEngine)
      defaults.set(true, forKey: CompanionPreferences.useAgentEngineKey)
      let on = LocalChatViewModel.makeGenerator(github: nil, defaults: defaults) {
        EngineChatGenerator(host: ScriptedHost([]), instructions: { _ in "" })
      }
      #expect(on is EngineChatGenerator)
      let fresh = UserDefaults(suiteName: suite + "x")!
      defer { fresh.removePersistentDomain(forName: suite + "x") }
      #expect(CompanionPreferences(defaults: fresh).useAgentEngine == false)
    }

    @Test("G32.35 turno cancelado não espera a leitura de uso")
    func cancelledTurnSkipsUsageWait() async {
      let usage = GatedUsage(source: HangingUsage(), clock: { hostNow })
      let runner = TurnRunner(
        drivers: [:], gate: ActionGate(
          policy: SimpleActionPolicy(),
          state: GateState(levels: [:], standingGrants: [], completedKeys: []), now: { hostNow }),
        judge: nil, clock: { hostNow }, sleep: { try? await Task.sleep(for: $0) }, usage: usage)
      let started = ContinuousClock.now
      let reading = Task { await runner.readUsage([ollamaModel]) }
      try? await Task.sleep(for: .milliseconds(100))
      reading.cancel()
      let result = await reading.value
      #expect(result == nil)
      #expect(ContinuousClock.now - started < .seconds(10))
    }

    @Test("G32.36 prazo de 45 s só vale fora do motor")
    func deadlinePolicy() {
      #expect(LocalChatViewModel.responseTimeout(for: ScriptedChat()) == .seconds(45))
      #expect(LocalChatViewModel.responseTimeout(for: EngineChatGenerator(host: ScriptedHost([]), instructions: { _ in "" })) == nil)
    }

    @Test("G32.37 sem prazo, espera longa do motor não é abortada; com prazo, é")
    func longWaitNotAborted() async {
      let withDeadline = await slowReply(timeout: .milliseconds(80), delay: .milliseconds(400))
      #expect(withDeadline.0 == .failed)
      let withoutDeadline = await slowReply(timeout: nil, delay: .milliseconds(400))
      #expect(withoutDeadline.0 == .completed)
      #expect(withoutDeadline.1 == "Pronto")
    }

    @Test("G32.38 sem prazo, o usuário ainda cancela")
    func userCanStop() async {
      let model = LocalChatViewModel(generator: SlowChatGenerator(delay: .seconds(30)), responseTimeout: nil)
      let id = await model.create(.sig)!
      model.drafts[id] = "oi"
      model.send(to: id)
      try? await Task.sleep(for: .milliseconds(100))
      #expect(model.generatingID == id)
      model.stop()
      #expect(model.generatingID == nil)
      #expect(model.states[id] == .interrupted)
    }
    @Test("G32.39 turnos seguidos reaproveitam o app-server do Codex; provedor que sai é encerrado")
    func codexDriverReused() async throws {
      let directory = tempDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let environment = MutableHostEnvironment()
      environment.codex = true
      let process = ScriptedCodexProcess(script: hostCodexScript())
      let host = EngineHost(
        environment: environment, process: process, http: FakeEngineHTTP(),
        secrets: KeychainEngineSecrets(store: HostMemoryKeychain()), apple: FakeAppleText(),
        usage: nil, stateDirectory: directory, clock: { hostNow },
        sleep: { try? await Task.sleep(for: $0) })
      let codex = ModelRef(provider: .codex, model: "default", account: nil)
      let first = await turnEvents(host, choice: codex)
      let second = await turnEvents(host, choice: codex)
      #expect(first.last == .finished("Oi", .done))
      #expect(second.last == .finished("Oi", .done))
      // Dois turnos, um processo só.
      #expect(process.started.count == 1)
      let handle = try #require(process.handles.first)
      #expect(!handle.terminated)

      // O Codex some da detecção: o driver antigo é encerrado.
      environment.codex = false
      await host.refresh()
      #expect(handle.terminated)

      // Volta: driver novo; fechar o app encerra tudo.
      environment.codex = true
      _ = await turnEvents(host, choice: codex)
      #expect(process.started.count == 2)
      let again = try #require(process.handles.last)
      #expect(!again.terminated)
      await host.shutdown()
      #expect(again.terminated)
    }

    @Test("G33.43 um único host é compartilhado")
    func sharedHost() {
      let first = EngineChatGenerator.production(), second = EngineChatGenerator.production()
      #expect(first.host === EngineHost.shared)
      #expect(first.host === second.host)
    }

    @Test("G33.44 prontidão indisponível sem provedor")
    func readiness() async {
      let scripted = ScriptedHost([])
      let generator = EngineChatGenerator(host: scripted, instructions: { _ in "" })
      #expect(generator.readiness == .available)
      scripted.hasReadyProvider = false
      #expect(generator.readiness == .unavailable("Nenhum provedor pronto. Abra Provedores."))

      let directory = tempDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let host = makeHost(
        HostEnvironment(endpoints: [ollamaProbe]), http: FakeEngineHTTP(), directory: directory)
      await host.refresh()
      #expect(host.hasReadyProvider)
      await host.update(EngineSettings(disabledProviders: [.ollama]))
      #expect(!host.hasReadyProvider)
    }

    @Test("G33.45 ligar a preferência troca o gerador sem reabrir")
    func livePreference() async throws {
      let suite = FileManager.default.temporaryDirectory.path + "/HeyChompTests-engine-live-\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      let engine = ScriptedHost([.finished("do motor", .done)])
      let model = LocalChatViewModel(
        generator: SlowChatGenerator(delay: .milliseconds(200)), defaults: defaults, responseTimeout: nil,
        makeGenerator: {
          defaults.bool(forKey: CompanionPreferences.useAgentEngineKey)
            ? EngineChatGenerator(host: engine, instructions: { _ in "" }) as any LocalChatGenerating
            : SlowChatGenerator(delay: .milliseconds(200))
        })
      let id = try #require(await model.create(.sig))
      func reply(_ during: () -> Void = {}) async -> String? {
        model.drafts[id] = "oi"
        model.send(to: id)
        during()
        while model.generatingID != nil { try? await Task.sleep(for: .milliseconds(10)) }
        return model.conversations.first?.messages.last?.text
      }
      // Ligada no meio do turno: ele termina no gerador antigo.
      #expect(await reply { defaults.set(true, forKey: CompanionPreferences.useAgentEngineKey) } == "Pronto")
      #expect(engine.requests.isEmpty)
      #expect(await reply() == "do motor")
      #expect(model.usesEngine)
      defaults.set(false, forKey: CompanionPreferences.useAgentEngineKey)
      #expect(await reply() == "Pronto")
    }

    @Test("G33.47 refresh automático respeita o cache de 30 s")
    func refreshCache() async {
      let directory = tempDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let environment = MutableHostEnvironment()
      environment.ollama = true
      let clock = HostClock()
      let host = EngineHost(
        environment: environment, process: NoProcess(), http: FakeEngineHTTP(lines: sse("Olá")),
        secrets: KeychainEngineSecrets(store: HostMemoryKeychain()), apple: FakeAppleText(),
        usage: nil, stateDirectory: directory, clock: { clock.now },
        sleep: { try? await Task.sleep(for: $0) })
      _ = await turnEvents(host, choice: ollamaModel)
      _ = await turnEvents(host, choice: ollamaModel)
      #expect(environment.probes == 1)
      await host.update(EngineSettings())
      #expect(environment.probes == 2)
      clock.advance(EngineHost.refreshCacheDuration + 1)
      _ = await turnEvents(host, choice: ollamaModel)
      #expect(environment.probes == 3)
    }

    @Test("G33.61 detecções simultâneas não se cruzam: um driver só, e vale o estado mais novo")
    func concurrentRefresh() async {
      let directory = tempDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let environment = MutableHostEnvironment()
      let host = EngineHost(
        environment: environment, process: NoProcess(), http: FakeEngineHTTP(),
        secrets: KeychainEngineSecrets(store: HostMemoryKeychain()), apple: FakeAppleText(),
        usage: nil, stateDirectory: directory, sleep: { try? await Task.sleep(for: $0) })
      let first = Task { await host.refresh() }
      let second = Task { await host.refresh() }
      environment.ollama = true
      let third = Task { await host.refresh() }
      for task in [first, second, third] { await task.value }
      // Três pedidos ao mesmo tempo: no máximo a rodada em andamento e mais uma.
      #expect(environment.probes <= 2)
      #expect(host.hasReadyProvider)
      let ollama = host.detected.first { $0.id == .ollama }
      #expect(ollama?.availability == .ready)
    }

    @Test("G33.62 chave trocada libera o descanso por chave recusada na hora")
    func newKeyReleasesRest() async {
      let directory = tempDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let environment = MutableHostEnvironment()
      environment.ollama = true
      let clock = HostClock()
      let host = EngineHost(
        environment: environment, process: NoProcess(),
        http: FakeEngineHTTP(status: 401, lines: ["invalid api key"]),
        secrets: KeychainEngineSecrets(store: HostMemoryKeychain()), apple: FakeAppleText(),
        usage: nil, stateDirectory: directory, clock: { clock.now },
        sleep: { try? await Task.sleep(for: $0) })
      _ = await turnEvents(host, choice: ollamaModel)
      await host.refresh()
      #expect(await host.currentLedger.restingUntil(ollamaModel, now: clock.now) != nil)
      await host.keyChanged(.ollama)
      #expect(await host.currentLedger.restingUntil(ollamaModel, now: clock.now) == nil)
    }

    @Test("G33.63 resposta longa é cortada com aviso em vez de sumir")
    func longAnswerIsCut() async throws {
      let long = String(repeating: "ção ", count: 5_000)
      let generator = EngineChatGenerator(
        host: ScriptedHost([.finished(long, .done)]), instructions: { _ in "" })
      let answer = try await generator.generate(
        history: [LocalChatMessage(role: .user, text: "oi")], persona: .sig) { _ in }
      #expect(answer.utf8.count <= 16_384)
      #expect(answer.hasPrefix("ção ção") && answer.hasSuffix(EngineChatGenerator.cutNotice))
    }

    @Test("G33.47b a presença da chave só é relida depois de invalidar")
    func keyPresenceCached() {
      let store = CountingReads()
      let presence = EngineKeyPresence { _ in store.next() }
      #expect(!presence.hasKey(.openAI))
      #expect(!presence.hasKey(.openAI))
      presence.invalidate()
      #expect(presence.hasKey(.openAI))
      #expect(store.count == 2)
    }

    @Test("G32.40 descanso de autenticação sai com login refeito e não atravessa reinício")
    func authenticationRestReleased() async throws {
      let directory = tempDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let environment = MutableHostEnvironment()
      environment.ollama = true
      let clock = HostClock()
      func host() -> EngineHost {
        EngineHost(
          environment: environment, process: NoProcess(),
          http: FakeEngineHTTP(status: 401, lines: ["invalid api key"]),
          secrets: KeychainEngineSecrets(store: HostMemoryKeychain()), apple: FakeAppleText(),
          usage: nil, stateDirectory: directory, clock: { clock.now },
          sleep: { try? await Task.sleep(for: $0) })
      }
      let first = host()
      _ = await turnEvents(first, choice: ollamaModel)
      #expect(await first.currentLedger.restingUntil(ollamaModel, now: clock.now) != nil)

      // Seguiu pronto e pouco tempo passou: continua de fora.
      await first.refresh()
      #expect(await first.currentLedger.restingUntil(ollamaModel, now: clock.now) != nil)
      // Seguiu pronto por mais de 10 min: nova chance.
      clock.advance(EngineHost.authenticationRetry + 1)
      await first.refresh()
      #expect(await first.currentLedger.restingUntil(ollamaModel, now: clock.now) == nil)

      // Falha de novo; some e volta (login refeito): liberado na hora.
      _ = await turnEvents(first, choice: ollamaModel)
      #expect(await first.currentLedger.restingUntil(ollamaModel, now: clock.now) != nil)
      environment.ollama = false
      await first.refresh()
      environment.ollama = true
      await first.refresh()
      #expect(await first.currentLedger.restingUntil(ollamaModel, now: clock.now) == nil)

      // O arquivo guardou o descanso sem fim do último turno; o host novo o descarta.
      _ = await turnEvents(first, choice: ollamaModel)
      let saved = try JSONDecoder().decode(
        RestLedger.self,
        from: Data(contentsOf: directory.appendingPathComponent(EngineHost.ledgerFile)))
      #expect(saved.restingUntil(ollamaModel, now: clock.now) == .distantFuture)
      let restarted = host()
      #expect(await restarted.currentLedger.restingUntil(ollamaModel, now: clock.now) == nil)
    }

    @Test("G33.17d aviso de tela vista por modelo de fora some depois do prazo")
    func screenNoticeExpires() async {
      let host = EngineHost(
        environment: HostEnvironment(), process: NoProcess(), http: FakeEngineHTTP(),
        secrets: KeychainEngineSecrets(store: HostMemoryKeychain()), apple: FakeAppleText(),
        usage: nil, stateDirectory: tempDirectory(), clock: { hostNow }, sleep: { _ in })
      #expect(host.screenSharedWith == nil)
      host.noteScreenShared(.claudeCode)
      #expect(host.screenSharedWith == .claudeCode)
      for _ in 0..<200 where host.screenSharedWith != nil { await Task.yield() }
      #expect(host.screenSharedWith == nil)
    }
  }
}
