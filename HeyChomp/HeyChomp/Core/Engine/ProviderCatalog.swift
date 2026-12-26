import Foundation

protocol EngineEnvironment: Sendable {
  func isExecutable(_ path: String) -> Bool
  func fileExists(_ path: String) -> Bool
  /// Pergunta à própria CLI se há login; `nil` quando ela não sabe dizer (vale o arquivo).
  func confirmsLogin(_ provider: ProviderID, executable: String) async -> Bool?
  /// Esquece a resposta guardada (a pessoa acabou de entrar na conta).
  func forgetLogin(executable: String)
  var homeDirectory: String { get }
  var searchPath: [String] { get }
  func localEndpointResponds(_ url: URL) async -> Bool
  func hasStoredAPIKey(_ provider: ProviderID) -> Bool
  var macOSSupportsFoundationModels: Bool { get }
  var pccEntitled: Bool { get }
  /// Por que o modelo do aparelho não responde agora; `nil` quando está pronto.
  var appleModelProblem: String? { get }
  /// O mesmo para o Private Cloud Compute.
  var pccProblem: String? { get }
}

extension EngineEnvironment {
  func confirmsLogin(_ provider: ProviderID, executable: String) async -> Bool? { nil }
  func forgetLogin(executable: String) {}
  var appleModelProblem: String? { nil }
  var pccProblem: String? { nil }
}

enum ProviderAvailability: Codable, Sendable, Equatable {
  case ready
  case needsLogin
  case needsKey
  case notInstalled
  case unavailable(String)
}

struct DetectedProvider: Codable, Sendable, Equatable {
  var id: ProviderID
  var availability: ProviderAvailability
  var executable: String?
  var capabilities: ProviderCapabilities
}

struct ProviderCatalog: Sendable {
  private let environment: any EngineEnvironment

  init(environment: any EngineEnvironment) {
    self.environment = environment
  }

  private struct CLISpec {
    var id: ProviderID
    var binary: String
    /// Caminhos relativos ao diretório pessoal; qualquer um presente conta como login.
    var loginFiles: [String]
    var contextWindowTokens: Int
    var vision: Bool
  }

  private static let cliSpecs: [CLISpec] = [
    CLISpec(
      id: .codex, binary: "codex", loginFiles: [".codex/auth.json"],
      contextWindowTokens: 272_000, vision: true),
    CLISpec(
      id: .claudeCode, binary: "claude",
      loginFiles: [".claude/.credentials.json", ".claude.json"],
      contextWindowTokens: 200_000, vision: true),
    // Sem arquivo que prove o login: vale só a resposta da própria ferramenta.
    CLISpec(
      id: .antigravity, binary: "agy", loginFiles: [], contextWindowTokens: 1_000_000, vision: true),
    CLISpec(
      id: .gemini, binary: "gemini", loginFiles: [".gemini/oauth_creds.json"],
      contextWindowTokens: 1_000_000, vision: true),
    CLISpec(
      id: .grok, binary: "grok", loginFiles: [".grok/auth.json"],
      contextWindowTokens: 128_000, vision: false),
    CLISpec(
      id: .cursor, binary: "cursor-agent", loginFiles: [".cursor/cli-config.json"],
      contextWindowTokens: 128_000, vision: false),
    CLISpec(
      id: .opencode, binary: "opencode", loginFiles: [".local/share/opencode/auth.json"],
      contextWindowTokens: 128_000, vision: false),
  ]

  private struct APISpec {
    var id: ProviderID
    var vision: Bool
  }

  private static let apiSpecs: [APISpec] = [
    APISpec(id: .openAI, vision: true),
    APISpec(id: .anthropic, vision: true),
    APISpec(id: .google, vision: true),
    APISpec(id: .xai, vision: false),
    APISpec(id: .openRouter, vision: false),
  ]

  private struct LocalSpec {
    var id: ProviderID
    var endpoint: String
  }

  private static let localSpecs: [LocalSpec] = [
    LocalSpec(id: .ollama, endpoint: "http://127.0.0.1:11434/api/tags"),
    LocalSpec(id: .lmStudio, endpoint: "http://127.0.0.1:1234/v1/models"),
  ]

  func detect() async -> [DetectedProvider] {
    var result: [DetectedProvider] = []

    // Perguntar o login leva segundos: todas ao mesmo tempo.
    var confirmed: [ProviderID: Bool] = [:]
    await withTaskGroup(of: (ProviderID, Bool?).self) { [environment] group in
      for spec in Self.cliSpecs {
        guard let executable = locate(spec.binary) else { continue }
        group.addTask { (spec.id, await environment.confirmsLogin(spec.id, executable: executable)) }
      }
      for await (id, logged) in group { if let logged { confirmed[id] = logged } }
    }

    for spec in Self.cliSpecs {
      let executable = locate(spec.binary)
      let availability: ProviderAvailability
      if executable != nil {
        let logged =
          confirmed[spec.id] ?? spec.loginFiles.contains(where: { environment.fileExists(home($0)) })
        availability = logged ? .ready : .needsLogin
      } else {
        availability = .notInstalled
      }
      result.append(
        DetectedProvider(
          id: spec.id, availability: availability, executable: executable,
          capabilities: ProviderCapabilities(
            tools: true, streaming: true, vision: spec.vision, realtimeVoice: false,
            contextWindowTokens: spec.contextWindowTokens, needsNetwork: true,
            needsLogin: true)))
    }

    for spec in Self.apiSpecs {
      result.append(
        DetectedProvider(
          id: spec.id,
          availability: environment.hasStoredAPIKey(spec.id) ? .ready : .needsKey,
          executable: nil,
          capabilities: ProviderCapabilities(
            tools: true, streaming: true, vision: spec.vision, realtimeVoice: false,
            contextWindowTokens: 128_000, needsNetwork: true, needsLogin: false)))
    }

    for spec in Self.localSpecs {
      let responds: Bool
      if let url = URL(string: spec.endpoint) {
        responds = await environment.localEndpointResponds(url)
      } else {
        responds = false
      }
      result.append(
        DetectedProvider(
          id: spec.id, availability: responds ? .ready : .notInstalled, executable: nil,
          capabilities: ProviderCapabilities(
            tools: true, streaming: true, vision: false, realtimeVoice: false,
            contextWindowTokens: 32_768, needsNetwork: false, needsLogin: false)))
    }

    result.append(
      DetectedProvider(
        id: .appleOnDevice,
        availability: environment.macOSSupportsFoundationModels
          ? environment.appleModelProblem.map(ProviderAvailability.unavailable) ?? .ready
          : .unavailable(tr("Requer um macOS com Apple Intelligence (Foundation Models).", "Needs a macOS with Apple Intelligence (Foundation Models).")),
        executable: nil,
        capabilities: ProviderCapabilities(
          tools: true, streaming: true, vision: false, realtimeVoice: false,
          contextWindowTokens: 4_096, needsNetwork: false, needsLogin: false)))
    result.append(
      DetectedProvider(
        id: .applePCC,
        availability: environment.pccEntitled
          ? environment.pccProblem.map(ProviderAvailability.unavailable) ?? .ready
          : .unavailable(tr("Acesso ao Private Cloud Compute não concedido a este app.", "This app has no access to Private Cloud Compute.")),
        executable: nil,
        capabilities: ProviderCapabilities(
          tools: true, streaming: true, vision: false, realtimeVoice: false,
          contextWindowTokens: 32_768, needsNetwork: true, needsLogin: false)))

    return result
  }

  private func home(_ relative: String) -> String {
    environment.homeDirectory + "/" + relative
  }

  private func locate(_ binary: String) -> String? {
    for directory in environment.searchPath {
      let path = directory + "/" + binary
      if environment.isExecutable(path) { return path }
    }
    return nil
  }
}

/// Perguntas sobre os modelos da Apple, respondidas pelo app: este arquivo só usa Foundation.
struct AppleModelProbe: Sendable {
  var pccEntitled: @Sendable () -> Bool = { false }
  var modelProblem: @Sendable () -> String? = { nil }
  var pccProblem: @Sendable () -> String? = { nil }
}

/// Ambiente real. Só sonda 127.0.0.1, com prazo de 0,5 s; nunca contata a rede externa.
struct SystemEngineEnvironment: EngineEnvironment {
  private let hasKey: @Sendable (ProviderID) -> Bool
  private let apple: AppleModelProbe
  private let process: any EngineProcess
  private let clock: @Sendable () -> Date
  private let logins = LoginMemory()
  static let loginTimeout: Duration = .seconds(10)

  private final class Expired: @unchecked Sendable {
    private let lock = NSLock()
    private var marked = false
    func mark() { lock.withLock { marked = true } }
    var value: Bool { lock.withLock { marked } }
  }

  /// A pergunta leva segundos e a detecção roda antes dos turnos: a resposta fica guardada.
  /// "Sem login" vale pouco, para o app perceber logo quando a pessoa entra. Quem sai da
  /// conta por fora é percebido no turno (falha de autenticação) ou em "Procurar de novo".
  private final class LoginMemory: @unchecked Sendable {
    private let lock = NSLock()
    private var known: [String: (logged: Bool, at: Date)] = [:]
    func value(_ key: String, now: Date) -> Bool? {
      lock.withLock {
        guard let entry = known[key] else { return nil }
        return now.timeIntervalSince(entry.at) < (entry.logged ? 43_200 : 60) ? entry.logged : nil
      }
    }
    func set(_ key: String, _ logged: Bool, now: Date) { lock.withLock { known[key] = (logged, now) } }
    func forget(_ key: String) { lock.withLock { known[key] = nil } }
  }

  init(
    hasKey: @Sendable @escaping (ProviderID) -> Bool = { _ in false },
    apple: AppleModelProbe = AppleModelProbe(), process: any EngineProcess = SystemEngineProcess(),
    clock: @Sendable @escaping () -> Date = Date.init
  ) {
    self.hasKey = hasKey
    self.apple = apple
    self.process = process
    self.clock = clock
  }

  func forgetLogin(executable: String) { logins.forget(executable) }

  /// `~/.claude.json` continua lá depois de sair da conta: só `claude auth status` sabe.
  /// No Antigravity, `agy models` só lista modelos com a conta aberta.
  func confirmsLogin(_ provider: ProviderID, executable: String) async -> Bool? {
    guard provider == .claudeCode || provider == .antigravity else { return nil }
    if let known = logins.value(executable, now: clock()) { return known }
    guard
      let handle = try? process.start(
        executable: executable, arguments: provider == .claudeCode ? ["auth", "status"] : ["models"],
        environment: ClaudeCodeDriver.environment(parent: ProcessInfo.processInfo.environment),
        workingDirectory: nil)
    else { return nil }
    await handle.closeInput()
    let expired = Expired()
    let timer = Task {
      try? await Task.sleep(for: Self.loginTimeout)
      guard !Task.isCancelled else { return }
      expired.mark()
      await handle.terminate()
    }
    var lines: [String] = []
    for await line in handle.lines { lines.append(line) }
    timer.cancel()
    await handle.terminate()
    // Sem rede ou sem tempo não é "sem login": não guarda a resposta.
    let logged =
      provider == .claudeCode
      ? ClaudeCodeDriver.loggedIn(status: lines)
      : (expired.value ? nil : lines.contains { $0.contains("\t") })
    if let logged { logins.set(executable, logged, now: clock()) }
    return logged
  }

  var homeDirectory: String { NSHomeDirectory() }

  /// O app é aberto pelo LaunchServices, que entrega um PATH mínimo; por isso as
  /// pastas usuais de CLIs entram depois das do ambiente.
  var searchPath: [String] {
    Self.mergedSearchPath(
      environmentPATH: ProcessInfo.processInfo.environment["PATH"] ?? "",
      home: homeDirectory) + Self.bundledClaude(home: homeDirectory)
  }

  /// O app Claude traz o Claude Code em `claude-code/<versão>/<hash>/claude.app`. Vale só se
  /// não houver um instalado à parte; a versão mais nova vem primeiro.
  static func bundledClaude(home: String) -> [String] {
    let root = home + "/Library/Application Support/Claude/claude-code"
    let manager = FileManager.default
    let versions = ((try? manager.contentsOfDirectory(atPath: root)) ?? [])
      .filter { $0.first?.isNumber == true }
      .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
    return versions.flatMap { version in
      ((try? manager.contentsOfDirectory(atPath: "\(root)/\(version)")) ?? []).sorted()
        .map { "\(root)/\(version)/\($0)/claude.app/Contents/MacOS" }
        .filter { manager.isExecutableFile(atPath: $0 + "/claude") }
    }
  }

  static func mergedSearchPath(environmentPATH: String, home: String) -> [String] {
    let extras = [
      "/opt/homebrew/bin", "/usr/local/bin", home + "/.local/bin",
      home + "/.bun/bin", home + "/.npm-global/bin", "/Applications/Codex.app/Contents/Resources",
      // O Codex também vem dentro do app do ChatGPT.
      "/Applications/Codex.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS",
      "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS",
    ]
    var result: [String] = []
    for entry in environmentPATH.split(separator: ":").map(String.init) + extras
    where !entry.isEmpty && !result.contains(entry) {
      result.append(entry)
    }
    return result
  }

  func isExecutable(_ path: String) -> Bool {
    FileManager.default.isExecutableFile(atPath: path)
  }

  func fileExists(_ path: String) -> Bool {
    FileManager.default.fileExists(atPath: path)
  }

  func localEndpointResponds(_ url: URL) async -> Bool {
    guard url.host == "127.0.0.1" else { return false }
    var request = URLRequest(url: url)
    request.timeoutInterval = 0.5
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 0.5
    configuration.timeoutIntervalForResource = 0.5
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }
    guard let (_, response) = try? await session.data(for: request),
      let http = response as? HTTPURLResponse
    else { return false }
    return (200..<300).contains(http.statusCode)
  }

  func hasStoredAPIKey(_ provider: ProviderID) -> Bool {
    hasKey(provider)
  }

  var macOSSupportsFoundationModels: Bool {
    // O app só usa FoundationModels a partir do macOS 27. A disponibilidade do Apple
    // Intelligence em si é checada depois, pelo driver da Apple.
    if #available(macOS 27.0, *) { return true }
    return false
  }

  var pccEntitled: Bool { apple.pccEntitled() }
  var appleModelProblem: String? { apple.modelProblem() }
  var pccProblem: String? { apple.pccProblem() }
}
