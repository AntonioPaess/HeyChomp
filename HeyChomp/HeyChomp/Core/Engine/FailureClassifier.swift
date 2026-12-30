import Foundation

enum FailureCause: String, Codable, Sendable, CaseIterable {
  case usageLimit, noCredit, rateLimit, overloaded, authentication, network, timeout
  case startFailure, refusal, outputLimit, unknown
  /// O pedido não coube na janela do modelo: outro modelo pode servir, e este não descansa.
  case contextLimit
  /// O modelo existe, mas o sistema ainda não consegue usá-lo (por exemplo, falta um arquivo da Apple).
  case notReady

  /// Recusa e limite de saída não melhoram trocando de modelo.
  var switchesModel: Bool { self != .refusal && self != .outputLimit }
}

struct ProviderFailure: Codable, Sendable, Equatable {
  var cause: FailureCause
  var message: String
  var resetsAt: Date?
}

enum FailureClassifier {
  static func classify(statusCode: Int?, message: String, resetsAt: Date?) -> ProviderFailure {
    ProviderFailure(
      cause: cause(statusCode: statusCode, message: message.lowercased()),
      message: message, resetsAt: resetsAt)
  }

  private static func has(_ text: String, _ keys: [String]) -> Bool {
    keys.contains { text.contains($0) }
  }

  private static func cause(statusCode: Int?, message m: String) -> FailureCause {
    switch statusCode {
    case 402: return .noCredit
    case 401, 403: return .authentication
    case 408, 504: return .timeout
    case 529, 503: return .overloaded
    case 429:
      if has(m, usageKeys) { return .usageLimit }
      if has(m, creditKeys) { return .noCredit }
      return .rateLimit
    default: break
    }
    if has(m, usageKeys) { return .usageLimit }
    if has(m, creditKeys) { return .noCredit }
    if has(m, ["rate limit", "rate_limit", "too many requests", "limite de taxa"]) { return .rateLimit }
    if has(m, ["overloaded", "sobrecarreg"]) { return .overloaded }
    if has(m, ["invalid x-api-key", "unauthorized", "invalid api key", "authentication",
               "credentials", "not logged in", "login required", "não autenticado", "autenticação"]) {
      return .authentication
    }
    if has(m, ["timed out", "timeout", "tempo esgotado"]) { return .timeout }
    if has(m, ["could not connect", "connection", "network", "offline", "unreachable",
               "sem conexão", "erro de rede", "falha de rede", "falha na rede"]) {
      return .network
    }
    if has(m, ["failed to start", "failed to launch", "falha ao iniciar", "no such file"]) {
      return .startFailure
    }
    if has(m, ["max_tokens", "max tokens", "output limit", "maximum output",
               "limite de saída"]) {
      return .outputLimit
    }
    if has(m, ["can't help", "cannot help", "can’t help", "i'm unable to", "refus",
               "não posso ajudar", "recus"]) {
      return .refusal
    }
    return .unknown
  }

  private static let usageKeys = [
    "usage limit", "limite de uso", "session limit", "weekly limit", "hit your limit", "limit for this week", "spend limit", "quota exceeded", "quota reached", "quota exhausted", "resource_exhausted", "exhausted your capacity",
  ]
  private static let creditKeys = [
    "credit balance", "insufficient credit", "insufficient_quota", "out of credit",
    "billing", "sem crédito", "sem credito",
  ]
}
