import Foundation

/// Fornece a chave de API de um provedor. A implementação real (Keychain) vem à parte.
protocol EngineSecrets: Sendable {
  func apiKey(for provider: ProviderID) async -> String?
}

/// Driver para qualquer endpoint compatível com a API Chat Completions da OpenAI
/// (OpenAI, xAI, OpenRouter, Ollama, LM Studio), com function calling quando há sessão de ferramentas.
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

  /// Rodadas de ferramenta por turno. A seguinte vai sem `tools` e força a resposta final.
  static let maxToolRounds = 8

  private struct PendingCall {
    var id = ""
    var name = ""
    var arguments = ""
  }

  private enum RoundEnd {
    case finished
    case toolCalls([PendingCall])
    case failed(ProviderFailure)
  }

  /// Emite os eventos de texto por `emit` e devolve o único evento terminal.
  private func execute(_ input: DriverTurnInput, emit: @Sendable (DriverEvent) -> Void) async -> DriverEvent {
    let key = await secrets.apiKey(for: provider).flatMap { $0.isEmpty ? nil : $0 }
    var messages = Self.initialMessages(input)
    var full = ""
    var round = 0
    while true {
      let session = round < Self.maxToolRounds ? input.tools : nil
      let request = makeRequest(input, messages: messages, tools: session?.specs, key: key)
      if Task.isCancelled { return .failed(Self.failure("Cancelado.", status: nil)) }
      var roundText = ""
      let end = await streamRound(request, key: key, emit: emit) { text in
        // O separador só entra quando a rodada nova produz texto de fato.
        if roundText.isEmpty && !full.isEmpty {
          full += "\n\n"
          emit(.text("\n\n"))
        }
        roundText += text
        full += text
      }
      switch end {
      case .failed(let failure):
        return .failed(failure)
      case .finished:
        // Terminou sem [DONE]: com texto, vale como concluído; sem texto, é falha.
        if !full.isEmpty { return .finished(full) }
        return .failed(Self.failure(tr("Resposta vazia do provedor.", "Empty response from the provider."), status: nil))
      case .toolCalls(let calls):
        guard let session else {
          if !full.isEmpty { return .finished(full) }
          return .failed(Self.failure(tr("Resposta vazia do provedor.", "Empty response from the provider."), status: nil))
        }
        let calls = calls.enumerated().map { index, call -> PendingCall in
          var call = call
          if call.id.isEmpty { call.id = "call_\(round)_\(index)" }
          return call
        }
        var assistant: [String: Any] = [
          "role": "assistant",
          "tool_calls": calls.map { call -> [String: Any] in
            [
              "id": call.id, "type": "function",
              "function": ["name": call.name, "arguments": call.arguments],
            ]
          },
        ]
        assistant["content"] = roundText.isEmpty ? NSNull() : roundText as Any
        messages.append(assistant)
        for call in calls {
          if Task.isCancelled { return .failed(Self.failure("Cancelado.", status: nil)) }
          emit(.activity)
          let result = await session.call(call.name, argumentsJSON: call.arguments)
          emit(.activity)
          messages.append(["role": "tool", "tool_call_id": call.id, "content": result])
        }
        round += 1
      }
    }
  }

  /// Lê uma resposta SSE. Os pedaços de `tool_calls` são juntados por índice.
  private func streamRound(
    _ request: URLRequest, key: String?, emit: @Sendable (DriverEvent) -> Void,
    onText: (String) -> Void
  ) async -> RoundEnd {
    let response: (status: Int, headers: [String: String], lines: AsyncThrowingStream<String, Error>)
    do {
      response = try await http.stream(request)
    } catch {
      return .failed(transportFailure(error))
    }
    guard (200..<300).contains(response.status) else {
      return .failed(await httpFailure(response, key: key))
    }

    var pending: [Int: PendingCall] = [:]
    func result() -> RoundEnd {
      let calls = pending.keys.sorted().compactMap { pending[$0] }.filter { !$0.name.isEmpty }
      return calls.isEmpty ? .finished : .toolCalls(calls)
    }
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
        if payload == "[DONE]" { return result() }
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
        if let pieces = delta?["tool_calls"] as? [[String: Any]] {
          for (position, piece) in pieces.enumerated() {
            let index = piece["index"] as? Int ?? position
            var call = pending[index] ?? PendingCall()
            if let id = piece["id"] as? String, !id.isEmpty { call.id = id }
            let function = piece["function"] as? [String: Any]
            if let name = function?["name"] as? String { call.name += name }
            if let arguments = function?["arguments"] as? String { call.arguments += arguments }
            pending[index] = call
          }
        }
        if let text = delta?["content"] as? String, !text.isEmpty {
          onText(text)
          emit(.text(text))
        } else {
          // Delta de raciocínio, papel, uso ou ferramenta: sem texto, mas o turno segue vivo.
          emit(.activity)
        }
      }
    } catch {
      return .failed(transportFailure(error))
    }
    return result()
  }

  private static func initialMessages(_ input: DriverTurnInput) -> [[String: Any]] {
    var system = input.instructions
    if let handoff = input.handoff, !handoff.isEmpty { system += "\n\n" + handoff }
    var messages: [[String: Any]] = [["role": "system", "content": system]]
    for entry in input.history {
      messages.append(["role": entry.role == "user" ? "user" : "assistant", "content": entry.text])
    }
    let images = input.attached.images.compactMap { image in
      image.base64.map { ["type": "image_url", "image_url": ["url": "data:\(image.mime);base64,\($0)"]] as [String: Any] }
    }
    messages.append([
      "role": "user",
      "content": images.isEmpty ? input.fullText as Any : images + [["type": "text", "text": input.fullText]] as Any,
    ])
    return messages
  }

  private func makeRequest(
    _ input: DriverTurnInput, messages: [[String: Any]], tools: [EngineToolSpec]?, key: String?
  ) -> URLRequest {
    var request = URLRequest(url: baseURL.appendingPathComponent("chat/completions"))
    request.httpMethod = "POST"
    request.timeoutInterval = 120
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
    if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
    var body: [String: Any] = ["model": input.model.model, "stream": true, "messages": messages]
    if let tools, !tools.isEmpty {
      body["tools"] = tools.map { spec -> [String: Any] in
        [
          "type": "function",
          "function": [
            "name": spec.name, "description": spec.description,
            "parameters": Self.jsonObject(spec.parameters),
          ] as [String: Any],
        ]
      }
    }
    request.httpBody = try? JSONSerialization.data(withJSONObject: body)
    return request
  }

  private static func jsonObject(_ value: JSONValue) -> Any {
    switch value {
    case .string(let text): return text
    case .number(let number): return number
    case .bool(let flag): return flag
    case .object(let object): return object.mapValues { jsonObject($0) }
    case .array(let items): return items.map { jsonObject($0) }
    case .null: return NSNull()
    }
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
      return Self.failure(tr("Tempo esgotado ao falar com o provedor.", "Timed out talking to the provider."), status: nil)
    }
    return Self.failure(tr("Falha de rede ao falar com o provedor.", "Network error talking to the provider."), status: nil)
  }

  private static func failure(_ message: String, status: Int?) -> ProviderFailure {
    FailureClassifier.classify(statusCode: status, message: message, resetsAt: nil)
  }

  private static func errorText(_ error: Any) -> String {
    if let dict = error as? [String: Any], let message = dict["message"] as? String { return message }
    if let text = error as? String { return text }
    return tr("Erro do provedor.", "Provider error.")
  }

  private static func redact(_ text: String, key: String?) -> String {
    var result = text
    if let key, !key.isEmpty { result = result.replacingOccurrences(of: key, with: "[redacted]") }
    return SecretRedactor.redact(result)
  }
}
