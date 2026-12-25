import Foundation

struct ProviderID: RawRepresentable, Hashable, Codable, Sendable {
  var rawValue: String
  init(rawValue: String) { self.rawValue = rawValue }
  init(from decoder: Decoder) throws {
    rawValue = try decoder.singleValueContainer().decode(String.self)
  }
  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }

  static let codex = ProviderID(rawValue: "codex")
  static let claudeCode = ProviderID(rawValue: "claudeCode")
  static let antigravity = ProviderID(rawValue: "antigravity")
  static let gemini = ProviderID(rawValue: "gemini")
  static let grok = ProviderID(rawValue: "grok")
  static let cursor = ProviderID(rawValue: "cursor")
  static let opencode = ProviderID(rawValue: "opencode")
  static let openAI = ProviderID(rawValue: "openAI")
  static let anthropic = ProviderID(rawValue: "anthropic")
  static let google = ProviderID(rawValue: "google")
  static let xai = ProviderID(rawValue: "xai")
  static let openRouter = ProviderID(rawValue: "openRouter")
  static let ollama = ProviderID(rawValue: "ollama")
  static let lmStudio = ProviderID(rawValue: "lmStudio")
  static let appleOnDevice = ProviderID(rawValue: "appleOnDevice")
  static let applePCC = ProviderID(rawValue: "applePCC")
}

struct ModelRef: Hashable, Codable, Sendable {
  var provider: ProviderID
  var model: String
  var account: String?
}

struct ProviderCapabilities: Codable, Sendable, Equatable {
  var tools: Bool
  var streaming: Bool
  var vision: Bool
  var realtimeVoice: Bool
  var contextWindowTokens: Int
  var needsNetwork: Bool
  var needsLogin: Bool
}

enum AgentRole: String, Codable, Sendable {
  case chomp, rita, ada, gantt, elinor, toni, bot
}

struct AgentRef: Hashable, Codable, Sendable {
  var role: AgentRole
  var id: String
  var project: String?
}
