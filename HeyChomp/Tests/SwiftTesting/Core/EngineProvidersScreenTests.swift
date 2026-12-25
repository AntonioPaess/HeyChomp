import Foundation
import Testing

@MainActor private final class FakeControl: EngineHostControlling {
  var detected: [DetectedProvider]
  var settings = EngineSettings()
  private(set) var refreshes = 0
  init(_ detected: [DetectedProvider]) { self.detected = detected }
  func refresh() async { refreshes += 1 }
  func models() async -> [ProviderID: [String]] { [.ollama: ["qwen3:8b"], .codex: ["default"]] }
  var saves = true
  func update(_ settings: EngineSettings) async -> Bool { self.settings = settings; return saves }
  private(set) var changedKeys: [ProviderID] = []
  func keyChanged(_ provider: ProviderID) async { changedKeys.append(provider) }
  var signInWorks = true
  func signIn(_ provider: ProviderID) async -> Bool {
    if signInWorks, let index = detected.firstIndex(where: { $0.id == provider }) { detected[index].availability = .ready }
    return signInWorks
  }
  var guide = ModelGuide()
  var canResearch = true
  var researching = false
  var researchProblem: String?
  func research() async -> Bool {
    guide.picks = [.code: [
      .init(model: ModelRef(provider: .codex, model: "gpt-6.2-sol", account: nil), reason: "fora", source: nil),
      .init(model: ModelRef(provider: .claudeCode, model: "opus", account: nil), reason: "bom", source: "https://a.b/c"),
    ]]
    return true
  }
  var grants = ["rita": ["codex.commandExecution"]]
  func standingGrants() async -> [String: [String]] { grants }
  func revokeGrants(_ agentID: String) async -> Bool { grants[agentID] = nil; return saves }
}

private final class FakeKeys: EngineSecretsWriting, @unchecked Sendable {
  private let lock = NSLock()
  private var _keys: [ProviderID: String] = [:]
  private var _saves = 0
  var saves: Int { lock.withLock { _saves } }
  var keys: [ProviderID: String] { lock.withLock { _keys } }
  func hasKey(for provider: ProviderID) -> Bool { lock.withLock { _keys[provider] != nil } }
  func save(_ key: String, for provider: ProviderID) throws {
    lock.withLock { _keys[provider] = key; _saves += 1 }
  }
  func remove(for provider: ProviderID) throws { lock.withLock { _keys[provider] = nil } }
}

private func provider(_ id: ProviderID, _ availability: ProviderAvailability) -> DetectedProvider {
  DetectedProvider(
    id: id, availability: availability, executable: nil,
    capabilities: ProviderCapabilities(
      tools: true, streaming: true, vision: false, realtimeVoice: false,
      contextWindowTokens: 32_768, needsNetwork: false, needsLogin: false))
}

extension LogicTests {
  @Suite(.tags(.engine))
  @MainActor struct EngineProvidersScreenTests {
    private let host = FakeControl([
      provider(.ollama, .ready), provider(.openAI, .needsKey), provider(.codex, .notInstalled),
    ])
    private let keys = FakeKeys()
    private let defaults = UserDefaults(suiteName: FileManager.default.temporaryDirectory.path + "/HeyChompTests-engine-providers-\(UUID().uuidString)")!
    private var model: ProvidersViewModel {
      ProvidersViewModel(host: host, secrets: keys, defaults: defaults)
    }

    @Test("G33.39 linhas mostram o estado em português")
    func rowStates() async {
      let model = model
      await model.load()
      #expect(model.rows.map(\.state) == ["Pronto", "Falta a chave", "Não instalado"])
      #expect(model.rows.map(\.needsKey) == [false, true, false])
      // O padrão da CLI não vira opção de modelo.
      #expect(model.rows.map(\.models) == [["qwen3:8b"], [], []])
      await model.setEnabled(.ollama, false)
      #expect(host.settings.disabledProviders == [.ollama])
      #expect(model.rows.first?.enabled == false)
    }

    @Test("G33.102 a tela mostra o melhor modelo que pode responder agora")
    func guideRows() async {
      let host = FakeControl([provider(.claudeCode, .ready), provider(.codex, .needsLogin)])
      let model = ProvidersViewModel(host: host, secrets: keys, defaults: defaults)
      await model.load()
      #expect(model.guideRows.isEmpty)
      await model.research()
      #expect(!model.researching)
      #expect(model.guideRows.map(\.model) == ["Claude Code, Opus"])
      #expect(model.guideRows.first?.source?.host() == "a.b")
      await model.setEnabled(.claudeCode, false)
      #expect(model.guideRows.isEmpty)
    }

    @Test("G33.81 entrar na conta pela tela", arguments: [true, false])
    func signIn(works: Bool) async {
      let host = FakeControl([provider(.claudeCode, .needsLogin), provider(.gemini, .needsLogin)])
      host.signInWorks = works
      let model = ProvidersViewModel(host: host, secrets: keys, defaults: defaults)
      await model.load()
      // Só quem tem login pelo navegador ganha o botão.
      #expect(model.rows.map(\.canSignIn) == [true, false])
      await model.signIn(.claudeCode)
      #expect(model.signingIn == nil)
      #expect(model.rows.first?.state == (works ? "Pronto" : "Falta entrar na conta"))
      #expect(model.signInMessage[.claudeCode] == (works ? nil : ProvidersViewModel.signInFailed))
    }

    @Test("G33.40 chave vazia não é salva")
    func emptyKey() async {
      #expect(await model.saveKey(.openAI, "   ") == "A chave está vazia.")
      #expect(keys.saves == 0)
    }

    @Test("G33.41 salvar chave grava e atualiza")
    func saveKey() async {
      let model = model
      #expect(await model.saveKey(.openAI, " chave-de-teste \n") == nil)
      #expect(keys.keys[.openAI] == "chave-de-teste")
      #expect(host.changedKeys == [.openAI])
      #expect(model.rows.first { $0.id == .openAI }?.hasKey == true)
      await model.removeKey(.openAI)
      #expect(model.rows.first { $0.id == .openAI }?.hasKey == false)
    }

    @Test("G33.57 API com chave pede que o modelo seja escolhido")
    func apiNeedsModel() async {
      host.detected = [provider(.openAI, .ready)]
      let model = model
      await model.load()
      #expect(model.rows.first?.state == "Escolha um modelo")
      await model.setDefaultModel(.openAI, "gpt-5")
      #expect(model.rows.first?.state == "Pronto")
    }

    @Test("G33.58 permissões permanentes aparecem e podem ser revogadas")
    func revokeGrants() async {
      let model = model
      await model.load()
      #expect(model.grants["rita"] == ["codex.commandExecution"])
      host.saves = false
      await model.revokeGrants(.rita)
      #expect(model.grants.isEmpty && model.accessNotSaved, "Vale agora, mas a pessoa precisa saber que não gravou")
    }

    @Test("G33.42 nível de acesso vai para os ajustes")
    func accessLevel() async {
      let model = model
      #expect(model.access(.rita) == .askAlways)
      await model.setAccess(.rita, .readAllowed)
      #expect(host.settings.accessLevels["rita"] == .readAllowed)
      #expect(model.access(.rita) == .readAllowed)
      model.engineOn = true
      #expect(defaults.bool(forKey: CompanionPreferences.useAgentEngineKey))
    }
  }
}
