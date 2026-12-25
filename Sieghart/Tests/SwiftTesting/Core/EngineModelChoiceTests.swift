import Foundation
import Testing

/// Ferramenta simulada: responde a cada pedido JSON ou, sem pedido, entrega as linhas e sai.
private final class ListingCLI: EngineProcess, EngineProcessHandle, @unchecked Sendable {
  let lines: AsyncStream<String>
  private let continuation: AsyncStream<String>.Continuation
  private let replies: [String: String]
  init(output: [String] = [], replies: [String: String] = [:]) {
    self.replies = replies
    (lines, continuation) = AsyncStream<String>.makeStream()
    for line in output { continuation.yield(line) }
    if replies.isEmpty { continuation.finish() }
  }
  func start(
    executable: String, arguments: [String], environment: [String: String], workingDirectory: String?
  ) throws -> any EngineProcessHandle { self }
  func write(_ line: String) async throws {
    let packet = try JSONDecoder().decode(AgentJSON.self, from: Data(line.utf8))
    if let method = packet["method"].string, let reply = replies[method] { continuation.yield(reply) }
  }
  func closeInput() async {}
  func terminate() async { continuation.finish() }
}

private func cli(_ id: ProviderID) -> DetectedProvider {
  DetectedProvider(
    id: id, availability: .ready, executable: "/bin/\(id.rawValue)",
    capabilities: ProviderCapabilities(
      tools: true, streaming: true, vision: false, realtimeVoice: false,
      contextWindowTokens: 32_768, needsNetwork: true, needsLogin: true))
}

private func title(_ provider: ProviderID, _ model: String) -> String {
  ModelName.title(ModelRef(provider: provider, model: model, account: nil))
}

extension LogicTests {
  @Suite(.tags(.engine), .timeLimit(.minutes(1)))
  struct EngineModelChoiceTests {
    @Test("G33.86 Codex lista os modelos da conta e esconde os marcados como ocultos")
    func codexModels() async {
      let process = ListingCLI(replies: [
        "initialize": #"{"id":1,"result":{}}"#,
        "model/list":
          #"{"id":2,"result":{"data":[{"model":"gpt-6.3-astra","hidden":false},{"model":"x","hidden":true},{"model":"gpt-6.2-sol"}]}}"#,
      ])
      let catalog = ModelCatalog(http: FakeEngineHTTPNone(), secrets: FakeSecrets(), process: process)
      #expect(await catalog.models(for: cli(.codex)) == ["default", "gpt-6.3-astra", "gpt-6.2-sol"])
      // Segunda consulta vem da memória: o processo simulado já terminou.
      #expect(await catalog.models(for: cli(.codex)).count == 3)
    }

    @Test("G33.87 Antigravity mostra cada modelo uma vez, no nível médio, sem orquestradores")
    func antigravityModels() async {
      let process = ListingCLI(output: [
        "gemini-4-neon-high\tNeon", "gemini-4-neon-medium\tNeon", "gemini-4-carbon-low\tCarbon",
        "gemini-pro-orchestrator\tOrchestrator", "aviso sem tabulação", "claude-opus-5-5-high\tOpus",
      ])
      let models = await CLIModelList(process: process).models(.antigravity, executable: "agy")
      #expect(models == ["gemini-4-neon-medium", "gemini-4-carbon-low", "claude-opus-5-5-high"])
    }

    @Test("G33.88 ferramenta sem resposta deixa só o padrão da conta")
    func silentTool() async {
      let catalog = ModelCatalog(http: FakeEngineHTTPNone(), secrets: FakeSecrets(), process: ListingCLI())
      #expect(await catalog.models(for: cli(.antigravity)) == ["default"])
      #expect(await catalog.models(for: cli(.claudeCode)) == ["default", "opus", "sonnet", "haiku"])
    }

    @Test("G33.89 nomes de modelo para gente")
    func names() {
      #expect(title(.codex, "gpt-6.2-sol") == "GPT-6.2 Sol")
      #expect(title(.codex, "gpt-6-luna") == "GPT-6 Luna")
      #expect(title(.claudeCode, "opus") == "Opus")
      #expect(title(.antigravity, "gemini-4-carbon-medium") == "Gemini 4 Carbon")
      #expect(title(.antigravity, "claude-opus-5-5-high") == "Claude Opus 5.5")
      #expect(title(.ollama, "qwen3:8b") == "qwen3:8b")
    }

    @Test("G33.92 a versão mais nova de cada família fica à vista, as outras em versões anteriores")
    func families() {
      let models = ["default", "gpt-6.3-astra", "gpt-6.2-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6.1-sol"]
        .map { ModelRef(provider: .codex, model: $0, account: nil) }
      let split = ModelName.newest(models)
      #expect(split.newest.map(\.model) == ["default", "gpt-6.3-astra", "gpt-6.2-sol", "gpt-6.1-terra"])
      #expect(split.older.map(\.model) == ["gpt-6.2-astra", "gpt-6.1-sol"])
      let opus = ModelName.parts(ModelRef(provider: .antigravity, model: "claude-opus-5-5-medium", account: nil))
      #expect(opus.name == "Opus" && opus.version == "Claude 5.5")
    }

    @Test("G33.90 modelo padrão escolhido em Ajustes vale para ferramenta com assinatura")
    func defaultForSubscription() async throws {
      var settings = EngineSettings()
      settings.defaultModel[.claudeCode] = "opus"
      let router = ModelRouter(
        table: .default, triage: KeywordTriage(), overrides: [:], settings: settings)
      let request = RouteRequest(
        text: "oi", agent: AgentRef(role: .chomp, id: "sig", project: nil), isVoice: false, online: true,
        userChoice: nil)
      let plan = try #require(await router.plan(for: request, available: [cli(.claudeCode)]))
      #expect(plan.primary.model == "opus")
    }

    @Test("G33.91 a escolha da conversa continua depois de reabrir o app")
    @MainActor func choicePersists() throws {
      let name = FileManager.default.temporaryDirectory.path + "/HeyChompTests-engine-choice-\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: name))
      defer { defaults.removePersistentDomain(forName: name) }
      let sol = ModelRef(provider: .codex, model: "gpt-6.2-sol", account: nil)
      let first = LocalChatViewModel(generator: UnavailableLocalChatEngine(), defaults: defaults)
      first.chooseEngineModel(sol, for: "c1")
      let second = LocalChatViewModel(generator: UnavailableLocalChatEngine(), defaults: defaults)
      #expect(second.engineChoice["c1"] == sol)
      second.chooseEngineModel(nil, for: "c1")
      let third = LocalChatViewModel(generator: UnavailableLocalChatEngine(), defaults: defaults)
      #expect(third.engineChoice["c1"] == nil)
    }
  }
}

private struct FakeEngineHTTPNone: EngineHTTP {
  func stream(_ request: URLRequest) async throws -> (
    status: Int, headers: [String: String], lines: AsyncThrowingStream<String, Error>
  ) { throw EngineIOError.startFailed }
}
