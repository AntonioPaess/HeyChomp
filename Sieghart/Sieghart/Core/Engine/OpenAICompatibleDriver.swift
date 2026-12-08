import Foundation

/// Fornece a chave de API de um provedor. A implementação real (Keychain) vem à parte.
protocol EngineSecrets: Sendable {
  func apiKey(for provider: ProviderID) async -> String?
}

/// Driver para qualquer endpoint compatível com a API Chat Completions da OpenAI
/// (OpenAI, xAI, OpenRouter, Ollama, LM Studio). Ferramentas ficam para outro plano.
struct OpenAICompatibleDriver: ProviderDriver {
  let provider: ProviderID
  private let baseURL: URL
  private let http: any EngineHTTP
  private let secrets: any EngineSecrets
  private let clock: @Sendable () -> Date

  init(
    provider: ProviderID, baseURL: URL, http: any EngineHTTP, secrets: any EngineSecrets,
    clock: @Sendable @escaping () -> Date = Date.init
  ) {
    self.provider = provider
    self.baseURL = baseURL
    self.http = http
    self.secrets = secrets
    self.clock = clock
  }

  static func baseURL(for provider: ProviderID) -> URL? {
    switch provider {
    case .openAI: return URL(string: "https://api.openai.com/v1")
    case .xai: return URL(string: "https://api.x.ai/v1")
    case .openRouter: return URL(string: "https://openrouter.ai/api/v1")
    case .ollama: return URL(string: "http://127.0.0.1:11434/v1")
    case .lmStudio: return URL(string: "http://127.0.0.1:1234/v1")
    default: return nil
    }
  }

  func toolResult(_ key: String, allowed: Bool) async {}

  func run(_ input: DriverTurnInput) -> AsyncStream<DriverEvent> {
    let (stream, continuation) = AsyncStream<DriverEvent>.makeStream(bufferingPolicy: .unbounded)
    let task = Task {
      let terminal = await self.execute(input) { continuation.yield($0) }
      continuation.yield(terminal)
      continuation.finish()
    }
    continuation.onTermination = { _ in task.cancel() }
    return stream
  }

  /// Emite os eventos de texto por `emit` e devolve o único evento terminal.
  private func execute(_ input: DriverTurnInput, emit: @Sendable (DriverEvent) -> Void) async -> DriverEvent {
    let key = await secrets.apiKey(for: provider).flatMap { $0.isEmpty ? nil : $0 }
    let request = makeRequest(input, key: key)
    let response: (status: Int, headers: [String: String], lines: AsyncThrowingStream<String, Error>)
    do {
      response = try await http.stream(request)
    } catch {
      return .failed(transportFailure(error))
    }

    guard (200..<300).contains(response.status) else {
      return .failed(await httpFailure(response, key: key))
    }

    var full = ""
    do {
      for try await line in response.lines {
        if Task.isCancelled { return .failed(Self.failure("Cancelado.", status: nil)) }
        guard line.hasPrefix("data:") else {
          // Comentário de keep-alive (": …") ou outro campo do SSE: o provedor está vivo.
          // A linha vazia só separa eventos.
          if !line.isEmpty { emit(.activity) }
          continue
        }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" { return .finished(full) }
        guard let data = payload.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
          emit(.activity)
          continue
        }
        if let error = json["error"] {
          return .failed(Self.failure(Self.redact(Self.errorText(error), key: key), status: nil))
        }
        let choices = json["choices"] as? [[String: Any]]
        let delta = choices?.first?["delta"] as? [String: Any]
        if let text = delta?["content"] as? String, !text.isEmpty {
          full += text
          emit(.text(text))
        } else {
          // Delta de raciocínio, papel ou uso: sem texto, mas o turno segue vivo.
          emit(.activity)
        }
      }
    } catch {
      return .failed(transportFailure(error))
    }
    // Terminou sem [DONE]: com texto, vale como concluído; sem texto, é falha.
    if !full.isEmpty { return .finished(full) }
    return .failed(Self.failure("Resposta vazia do provedor.", status: nil))
  }

  private func makeRequest(_ input: DriverTurnInput, key: String?) -> URLRequest {
    var request = URLRequest(url: baseURL.appendingPathComponent("chat/completions"))
    request.httpMethod = "POST"
    request.timeoutInterval = 120
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
    if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
    var system = input.instructions
    if let handoff = input.handoff, !handoff.isEmpty { system += "\n\n" + handoff }
    var messages: [[String: String]] = [["role": "system", "content": system]]
    for entry in input.history {
      messages.append(["role": entry.role == "user" ? "user" : "assistant", "content": entry.text])
    }
    messages.append(["role": "user", "content": input.userText])
    let body: [String: Any] = ["model": input.model.model, "stream": true, "messages": messages]
    request.httpBody = try? JSONSerialization.data(withJSONObject: body)
    return request
  }

  private func httpFailure(
    _ response: (status: Int, headers: [String: String], lines: AsyncThrowingStream<String, Error>),
    key: String?
  ) async -> ProviderFailure {
    var body = ""
    do {
      for try await line in response.lines {
        body += line + "\n"
        if body.utf8.count >= 4096 { break }
      }
    } catch {}
    // Tira os segredos antes de cortar: uma chave cortada ao meio não seria reconhecida.
    let redacted = Self.redact(body, key: key)
    let message = String(decoding: Array(redacted.utf8.prefix(4096)), as: UTF8.self)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    var resetsAt: Date?
    if let value = response.headers.first(where: { $0.key.lowercased() == "retry-after" })?.value,
      let seconds = Double(value.trimmingCharacters(in: .whitespaces)), seconds >= 0
    {
      resetsAt = clock().addingTimeInterval(seconds)
    }
    return FailureClassifier.classify(
      statusCode: response.status, message: message.isEmpty ? "HTTP \(response.status)" : message,
      resetsAt: resetsAt)
  }

  private func transportFailure(_ error: Error) -> ProviderFailure {
    if let urlError = error as? URLError, urlError.code == .timedOut {
      return Self.failure("Tempo esgotado ao falar com o provedor.", status: nil)
    }
    return Self.failure("Falha de rede ao falar com o provedor.", status: nil)
  }

  private static func failure(_ message: String, status: Int?) -> ProviderFailure {
    FailureClassifier.classify(statusCode: status, message: message, resetsAt: nil)
  }

  private static func errorText(_ error: Any) -> String {
    if let dict = error as? [String: Any], let message = dict["message"] as? String { return message }
    if let text = error as? String { return text }
    return "Erro do provedor."
  }

  private static func redact(_ text: String, key: String?) -> String {
    var result = text
    if let key, !key.isEmpty { result = result.replacingOccurrences(of: key, with: "[redacted]") }
    return SecretRedactor.redact(result)
  }
}
