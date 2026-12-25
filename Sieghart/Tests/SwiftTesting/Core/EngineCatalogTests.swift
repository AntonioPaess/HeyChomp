import Foundation
import Testing

private struct FakeEnvironment: EngineEnvironment {
  var executables: Set<String> = []
  var files: Set<String> = []
  var endpoints: Set<String> = []
  var keys: Set<ProviderID> = []
  var homeDirectory: String = "/Users/t"
  var searchPath: [String] = ["/opt/homebrew/bin", "/usr/local/bin"]
  var macOSSupportsFoundationModels = true
  var pccEntitled = false
  var appleModelProblem: String?
  var pccProblem: String?

  var logins: [ProviderID: Bool] = [:]
  func confirmsLogin(_ provider: ProviderID, executable: String) async -> Bool? { logins[provider] }
  func isExecutable(_ path: String) -> Bool { executables.contains(path) }
  func fileExists(_ path: String) -> Bool { files.contains(path) }
  func localEndpointResponds(_ url: URL) async -> Bool { endpoints.contains(url.absoluteString) }
  func hasStoredAPIKey(_ provider: ProviderID) -> Bool { keys.contains(provider) }
}

private func find(_ id: ProviderID, in list: [DetectedProvider]) -> DetectedProvider? {
  list.first { $0.id == id }
}

extension LogicTests {
  @Suite(.tags(.engine))
  struct EngineCatalogTests {
    @Test("G31.04 detecta CLIs instaladas e logadas")
    func detectsCLIs() async {
      var env = FakeEnvironment()
      env.executables = [
        "/opt/homebrew/bin/codex", "/usr/local/bin/claude", "/opt/homebrew/bin/gemini",
      ]
      env.files = ["/Users/t/.codex/auth.json", "/Users/t/.claude.json"]
      let list = await ProviderCatalog(environment: env).detect()
      #expect(find(.codex, in: list)?.availability == .ready)
      #expect(find(.codex, in: list)?.executable == "/opt/homebrew/bin/codex")
      #expect(find(.claudeCode, in: list)?.availability == .ready)
      #expect(find(.gemini, in: list)?.availability == .needsLogin)
      #expect(find(.grok, in: list)?.availability == .notInstalled)
      #expect(find(.grok, in: list)?.executable == nil)
      let merged = SystemEngineEnvironment.mergedSearchPath(
        environmentPATH: "/usr/bin:/bin:/opt/homebrew/bin", home: "/Users/t")
      #expect(merged.first == "/usr/bin")
      #expect(merged.filter { $0 == "/opt/homebrew/bin" }.count == 1)
      #expect(merged.contains("/Users/t/.local/bin"))
      #expect(merged.contains("/Users/t/.bun/bin"))
      #expect(merged.contains("/Users/t/.npm-global/bin"))
      #expect(merged.contains("/Applications/Codex.app/Contents/Resources"))
      #expect(merged.last == "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS")
      #expect(find(.codex, in: list)?.capabilities.contextWindowTokens == 272_000)
      #expect(find(.claudeCode, in: list)?.capabilities.contextWindowTokens == 200_000)
      #expect(find(.gemini, in: list)?.capabilities.contextWindowTokens == 1_000_000)
    }

    @Test("G33.80 a resposta da CLI vale mais que o arquivo, e o Claude do app é achado")
    func cliLoginWins() async throws {
      var env = FakeEnvironment()
      env.executables = ["/usr/local/bin/claude"]
      env.files = ["/Users/t/.claude.json"]
      env.logins = [.claudeCode: false]
      var list = await ProviderCatalog(environment: env).detect()
      #expect(find(.claudeCode, in: list)?.availability == .needsLogin)
      env.files = []
      env.logins = [.claudeCode: true]
      list = await ProviderCatalog(environment: env).detect()
      #expect(find(.claudeCode, in: list)?.availability == .ready)

      let home = FileManager.default.temporaryDirectory.appendingPathComponent("claude-\(UUID().uuidString)")
      defer { try? FileManager.default.removeItem(at: home) }
      let root = home.path + "/Library/Application Support/Claude/claude-code/"
      for version in ["2.1.9", "2.1.10"] {
        let directory = root + version + "/abc/claude.app/Contents/MacOS"
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        #expect(FileManager.default.createFile(atPath: directory + "/claude", contents: Data(), attributes: [.posixPermissions: 0o755]))
      }
      let found = SystemEngineEnvironment.bundledClaude(home: home.path)
      #expect(found.map { $0.contains("2.1.10") } == [true, false])
    }

    @Test("G31.05 detecta Ollama e LM Studio pelos endpoints locais")
    func detectsLocal() async {
      var env = FakeEnvironment()
      env.endpoints = ["http://127.0.0.1:11434/api/tags"]
      let list = await ProviderCatalog(environment: env).detect()
      let ollama = find(.ollama, in: list)
      #expect(ollama?.availability == .ready)
      #expect(ollama?.capabilities.needsNetwork == false)
      #expect(ollama?.capabilities.contextWindowTokens == 32_768)
      #expect(find(.lmStudio, in: list)?.availability == .notInstalled)
    }

    @Test("G31.06 APIs exigem chave e Apple depende do sistema")
    func apisAndApple() async {
      var env = FakeEnvironment()
      var list = await ProviderCatalog(environment: env).detect()
      #expect(find(.openAI, in: list)?.availability == .needsKey)
      #expect(find(.openAI, in: list)?.capabilities.contextWindowTokens == 128_000)

      env.keys = [.openAI]
      env.macOSSupportsFoundationModels = false
      env.pccEntitled = false
      list = await ProviderCatalog(environment: env).detect()
      #expect(find(.openAI, in: list)?.availability == .ready)
      if case .unavailable(let reason)? = find(.appleOnDevice, in: list)?.availability {
        #expect(!reason.isEmpty)
      } else {
        Issue.record("appleOnDevice deveria estar indisponível")
      }
      if case .unavailable = find(.applePCC, in: list)?.availability {
      } else {
        Issue.record("applePCC deveria estar indisponível")
      }

      env.macOSSupportsFoundationModels = true
      env.pccEntitled = true
      list = await ProviderCatalog(environment: env).detect()
      #expect(find(.appleOnDevice, in: list)?.availability == .ready)
      #expect(find(.appleOnDevice, in: list)?.capabilities.contextWindowTokens == 4_096)
      #expect(find(.applePCC, in: list)?.availability == .ready)
      #expect(find(.applePCC, in: list)?.capabilities.needsNetwork == true)
    }

    @Test("G33.68 modelo da Apple que ainda não está pronto não entra na rota")
    func appleNotReady() async {
      var env = FakeEnvironment()
      env.appleModelProblem = "Preparando."
      env.pccEntitled = true
      env.pccProblem = "Sem rede."
      let list = await ProviderCatalog(environment: env).detect()
      #expect(find(.appleOnDevice, in: list)?.availability == .unavailable("Preparando."))
      #expect(find(.applePCC, in: list)?.availability == .unavailable("Sem rede."))
    }
  }
}
