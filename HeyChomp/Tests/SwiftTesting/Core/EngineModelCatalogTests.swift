import Foundation
import Testing

/// HTTP simulado que responde por caminho: `/api/tags` com a lista do Ollama, o resto com SSE.
private final class RoutedHTTP: EngineHTTP, @unchecked Sendable {
  private let routes: [String: [String]]
  private let fallback: [String]
  private let lock = NSLock()
  private var _paths: [String] = []

  init(routes: [String: [String]], fallback: [String]) {
    self.routes = routes
    self.fallback = fallback
  }

  var paths: [String] { lock.withLock { _paths } }

  func stream(_ request: URLRequest) async throws -> (
    status: Int, headers: [String: String], lines: AsyncThrowingStream<String, Error>
  ) {
    let path = request.url?.path ?? ""
    lock.withLock { _paths.append(path) }
    let lines = routes[path] ?? fallback
    return (
      200, [:],
      AsyncThrowingStream { continuation in
        for line in lines { continuation.yield(line) }
        continuation.finish()
      }
    )
  }
}

private struct CatalogEnvironment: EngineEnvironment {
  var endpoints: Set<String> = ["http://127.0.0.1:11434/api/tags"]
  var homeDirectory = "/nonexistent-home"
  var searchPath: [String] = []
  var macOSSupportsFoundationModels: Bool { false }
  var pccEntitled = false
  func isExecutable(_ path: String) -> Bool { false }
  func fileExists(_ path: String) -> Bool { false }
  func localEndpointResponds(_ url: URL) async -> Bool { endpoints.contains(url.absoluteString) }
  func hasStoredAPIKey(_ provider: ProviderID) -> Bool { false }
}

private struct CatalogNoProcess: EngineProcess {
  func start(
    executable: String, arguments: [String], environment: [String: String], workingDirectory: String?
  ) throws -> any EngineProcessHandle { throw EngineIOError.startFailed }
}

private struct CatalogApple: AppleTextGenerating {
  func stream(instructions: String, prompt: String, tools: ToolSession?)
    -> AsyncThrowingStream<String, Error>
  {
    AsyncThrowingStream { $0.finish() }
  }
}

private final class CatalogKeychain: KeychainStore, @unchecked Sendable {
  func read(service: String, account: String) -> Data? { nil }
  func write(_ data: Data, service: String, account: String) throws {}
  func delete(service: String, account: String) throws {}
}

private let tagsJSON = #"{"models":[{"name":"qwen3:8b"},{"name":"llama3"}]}"#
private let catalogAgent = AgentRef(role: .chomp, id: "rita", project: nil)

private func ready(_ id: ProviderID) -> DetectedProvider {
  DetectedProvider(
    id: id, availability: .ready, executable: nil,
    capabilities: ProviderCapabilities(
      tools: true, streaming: true, vision: false, realtimeVoice: false,
      contextWindowTokens: 32_768, needsNetwork: false, needsLogin: false))
}

private func catalogDirectory() -> URL {
  FileManager.default.temporaryDirectory.appendingPathComponent("engine-settings-\(UUID().uuidString)")
}

@MainActor private func catalogHost(_ http: any EngineHTTP, directory: URL) -> EngineHost {
  EngineHost(
    environment: CatalogEnvironment(), process: CatalogNoProcess(), http: http,
    secrets: KeychainEngineSecrets(store: CatalogKeychain()), apple: CatalogApple(), usage: nil,
    stateDirectory: directory, sleep: { try? await Task.sleep(for: $0) })
}

extension LogicTests {
  @Suite(.tags(.engine), .timeLimit(.minutes(1)))
  struct EngineModelCatalogTests {
    @Test("G33.30 Ollama lista os modelos instalados")
    func ollamaModels() async {
      let http = RoutedHTTP(routes: ["/api/tags": [tagsJSON]], fallback: [])
      let catalog = ModelCatalog(http: http, secrets: FakeSecrets())
      #expect(await catalog.models(for: ready(.ollama)) == ["qwen3:8b", "llama3"])
      #expect(await catalog.models(for: ready(.codex)) == ["default"])
      // Sem chave, a API nem é consultada.
      #expect(await catalog.models(for: ready(.openAI)) == [])
      #expect(http.paths == ["/api/tags"])
    }

    @Test("G33.31 rota com default usa o primeiro modelo do Ollama")
    func defaultResolvesToFirstOllamaModel() async throws {
      let router = ModelRouter(
        table: .default, triage: KeywordTriage(), overrides: [:],
        models: [.ollama: ["qwen3:8b", "llama3"]])
      let request = RouteRequest(
        text: "oi", agent: catalogAgent, isVoice: false, online: true, userChoice: nil)
      let plan = try #require(await router.plan(for: request, available: [ready(.ollama)]))
      #expect(plan.primary == ModelRef(provider: .ollama, model: "qwen3:8b", account: nil))

      // Lista consultada e vazia, sem modelo padrão: o provedor sai do plano.
      let empty = ModelRouter(
        table: .default, triage: KeywordTriage(), overrides: [:], models: [.ollama: []])
      #expect(await empty.plan(for: request, available: [ready(.ollama)]) == nil)

      // O modelo padrão do usuário vale mais que o primeiro da lista.
      var settings = EngineSettings()
      settings.defaultModel[.ollama] = "llama3"
      let chosen = ModelRouter(
        table: .default, triage: KeywordTriage(), overrides: [:], settings: settings,
        models: [.ollama: ["qwen3:8b", "llama3"]])
      #expect(await chosen.plan(for: request, available: [ready(.ollama)])?.primary.model == "llama3")
    }

    @Test("G33.32 provedor desligado sai do plano")
    func disabledProviderLeavesPlan() async {
      var settings = EngineSettings()
      settings.disabledProviders = [.ollama]
      let router = ModelRouter(
        table: .default, triage: KeywordTriage(), overrides: [:], settings: settings,
        models: [.ollama: ["qwen3:8b"]])
      let choice = ModelRef(provider: .ollama, model: "qwen3:8b", account: nil)
      let request = RouteRequest(
        text: "oi", agent: catalogAgent, isVoice: false, online: true, userChoice: choice)
      #expect(await router.plan(for: request, available: [ready(.ollama)]) == nil)
    }

    @Test("G33.33 escolha por agente vale sem escolha no pedido")
    func agentChoiceWithoutRequestChoice() async throws {
      var settings = EngineSettings()
      let llama = ModelRef(provider: .ollama, model: "llama3", account: nil)
      settings.agentModel["rita"] = llama
      let router = ModelRouter(
        table: .default, triage: KeywordTriage(), overrides: [:], settings: settings,
        models: [.ollama: ["qwen3:8b", "llama3"]])
      let request = RouteRequest(
        text: "oi", agent: catalogAgent, isVoice: false, online: true, userChoice: nil)
      let plan = try #require(await router.plan(for: request, available: [ready(.ollama)]))
      #expect(plan.primary == llama)

      // A escolha do pedido vale mais que a do agente.
      let qwen = ModelRef(provider: .ollama, model: "qwen3:8b", account: nil)
      var explicit = request
      explicit.userChoice = qwen
      #expect(await router.plan(for: explicit, available: [ready(.ollama)])?.primary == qwen)
    }

    @Test("G33.34 ajustes sobrevivem a reiniciar o host e têm 0600")
    @MainActor func settingsSurviveRestart() async throws {
      let directory = catalogDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let http = RoutedHTTP(routes: ["/api/tags": [tagsJSON]], fallback: [])
      let first = catalogHost(http, directory: directory)
      var settings = EngineSettings()
      settings.disabledProviders = [.openAI]
      settings.defaultModel[.ollama] = "llama3"
      settings.accessLevels["rita"] = .readAllowed
      await first.update(settings)

      let file = directory.appendingPathComponent(EngineSettings.fileName)
      let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
      #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)

      let second = catalogHost(http, directory: directory)
      #expect(second.settings == settings)
      await second.refresh()
      #expect(await second.models()[.ollama] == ["qwen3:8b", "llama3"])
    }
  }
}
