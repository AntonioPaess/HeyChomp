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
  func stream(instructions: String, prompt: String) -> AsyncThrowingStream<String, Error> {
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
  init(_ events: [EngineEvent]) { self.events = events }
  func turn(
    _ text: String, agent: AgentRef, transcript: [TranscriptEntry], userChoice: ModelRef?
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
      #expect(http.requests.count == 1)

      // Codex não está instalado: sem driver, a escolha dele não vira plano.
      let codex = ModelRef(provider: .codex, model: "gpt", account: nil)
      let denied = await run(host, choice: codex)
      #expect(denied == [.failed(EngineHost.noProviderMessage)])
      #expect(http.requests.count == 1)
    }

    @Test("G32.30 registro de descanso sobrevive a reiniciar o host")
    func ledgerSurvivesRestart() async {
      let directory = tempDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let environment = HostEnvironment(endpoints: [ollamaProbe], apple: true)
      let failing = FakeEngineHTTP(
        status: 429, headers: ["retry-after": "3600"], lines: ["usage limit reached"])
      let first = makeHost(environment, http: failing, directory: directory)
      let firstEvents = await run(first, choice: ollamaModel)
      let apple = ModelRef(provider: .appleOnDevice, model: "default", account: nil)
      #expect(firstEvents.contains(.started(apple)))
      #expect(firstEvents.last == .finished("Oi", .done))

      let healthy = FakeEngineHTTP(lines: sse("Olá"))
      let second = makeHost(environment, http: healthy, directory: directory)
      let secondEvents = await run(second, choice: ollamaModel)
      #expect(secondEvents.first == .started(apple))
      #expect(healthy.requests.isEmpty)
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
      let generator = EngineChatGenerator(host: host)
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
      let result = try await EngineChatGenerator(host: host).generate(
        history: [LocalChatMessage(role: .user, text: "oi")], persona: .sig) { _ in }
      let last = try #require(result.split(separator: "\n").last)
      #expect(last.contains("Claude"))
      #expect(result.hasPrefix("Pronto"))
    }

    @Test("G32.33 permissão é negada e explicada")
    func permissionDenied() async throws {
      let request = ActionRequest(
        agent: hostAgent, tool: "shell", kind: .shell, target: "ls", summary: "listar",
        idempotencyKey: "k1", userInitiated: true, background: false, requestedAt: hostNow)
      let host = ScriptedHost([.permission(request), .finished("Feito", .done)])
      let result = try await EngineChatGenerator(host: host).generate(
        history: [LocalChatMessage(role: .user, text: "oi")], persona: .sig) { _ in }
      #expect(host.responses == ["k1:false:false"])
      #expect(result.hasSuffix("Este pedido precisa de permissão (cartões chegam no próximo plano)."))
    }

    @Test("G32.33 falha vira erro com a mensagem")
    func failureThrows() async {
      let host = ScriptedHost([.failed("sem modelo")])
      await #expect(throws: LocalChatError.generationFailed("sem modelo")) {
        _ = try await EngineChatGenerator(host: host).generate(
          history: [LocalChatMessage(role: .user, text: "oi")], persona: .sig) { _ in }
      }
    }

    @Test("G32.34 preferência desligada mantém o gerador antigo")
    func preferenceOff() {
      let suite = "engine-host-\(UUID().uuidString)"
      let defaults = UserDefaults(suiteName: suite)!
      defer { defaults.removePersistentDomain(forName: suite) }
      let off = LocalChatViewModel.makeGenerator(github: nil, defaults: defaults) {
        EngineChatGenerator(host: ScriptedHost([]))
      }
      #expect(off is AppleLocalChatEngine)
      defaults.set(true, forKey: CompanionPreferences.useAgentEngineKey)
      let on = LocalChatViewModel.makeGenerator(github: nil, defaults: defaults) {
        EngineChatGenerator(host: ScriptedHost([]))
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
      #expect(LocalChatViewModel.responseTimeout(for: EngineChatGenerator(host: ScriptedHost([]))) == nil)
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
  }
}
