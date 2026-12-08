import Foundation

protocol EngineEnvironment: Sendable {
  func isExecutable(_ path: String) -> Bool
  func fileExists(_ path: String) -> Bool
  var homeDirectory: String { get }
  var searchPath: [String] { get }
  func localEndpointResponds(_ url: URL) async -> Bool
  func hasStoredAPIKey(_ provider: ProviderID) -> Bool
  var macOSSupportsFoundationModels: Bool { get }
  var pccEntitled: Bool { get }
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

    for spec in Self.cliSpecs {
      let executable = locate(spec.binary)
      let availability: ProviderAvailability
      if executable == nil {
        availability = .notInstalled
      } else if spec.loginFiles.contains(where: { environment.fileExists(home($0)) }) {
        availability = .ready
      } else {
        availability = .needsLogin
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
          ? .ready : .unavailable("Requer um macOS com Apple Intelligence (Foundation Models)."),
        executable: nil,
        capabilities: ProviderCapabilities(
          tools: true, streaming: true, vision: false, realtimeVoice: false,
          contextWindowTokens: 4_096, needsNetwork: false, needsLogin: false)))
    result.append(
      DetectedProvider(
        id: .applePCC,
        availability: environment.pccEntitled
          ? .ready : .unavailable("Acesso ao Private Cloud Compute não concedido a este app."),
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

/// Ambiente real. Só sonda 127.0.0.1, com prazo de 0,5 s; nunca contata a rede externa.
struct SystemEngineEnvironment: EngineEnvironment {
  private let hasKey: @Sendable (ProviderID) -> Bool

  init(hasKey: @Sendable @escaping (ProviderID) -> Bool = { _ in false }) {
    self.hasKey = hasKey
  }

  var homeDirectory: String { NSHomeDirectory() }

  /// O app é aberto pelo LaunchServices, que entrega um PATH mínimo; por isso as
  /// pastas usuais de CLIs entram depois das do ambiente.
  var searchPath: [String] {
    Self.mergedSearchPath(
      environmentPATH: ProcessInfo.processInfo.environment["PATH"] ?? "",
      home: homeDirectory)
  }

  static func mergedSearchPath(environmentPATH: String, home: String) -> [String] {
    let extras = [
      "/opt/homebrew/bin", "/usr/local/bin", home + "/.local/bin",
      home + "/.bun/bin", home + "/.npm-global/bin", "/Applications/Codex.app/Contents/Resources",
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

  var pccEntitled: Bool { false }
}
