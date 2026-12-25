import Foundation

/// Lista os modelos que cada provedor oferece agora. Locais: o que está instalado
/// (Ollama, LM Studio). APIs: `GET <base>/models` com a chave. CLIs e Apple: `["default"]`
/// (o padrão da própria ferramenta). Falha de rede ou de leitura: `[]`.
struct ModelCatalog: Sendable {
  static let fetchTimeout: TimeInterval = 5

  private let http: any EngineHTTP
  private let secrets: any EngineSecrets

  init(http: any EngineHTTP, secrets: any EngineSecrets) {
    self.http = http
    self.secrets = secrets
  }

  func models(for provider: DetectedProvider) async -> [String] {
    switch provider.id {
    case .codex, .claudeCode, .antigravity, .appleOnDevice, .applePCC:
      return ["default"]
    case .ollama:
      guard let url = URL(string: "http://127.0.0.1:11434/api/tags") else { return [] }
      return await fetch(url, key: nil, list: "models", field: "name")
    case .lmStudio:
      guard let url = URL(string: "http://127.0.0.1:1234/v1/models") else { return [] }
      return await fetch(url, key: nil, list: "data", field: "id")
    case .openAI, .xai, .openRouter:
      guard let base = OpenAICompatibleDriver.baseURL(for: provider.id),
        let key = await secrets.apiKey(for: provider.id), !key.isEmpty
      else { return [] }
      return await fetch(base.appendingPathComponent("models"), key: key, list: "data", field: "id")
    default:
      return []
    }
  }

  private func fetch(_ url: URL, key: String?, list: String, field: String) async -> [String] {
    var request = URLRequest(url: url, timeoutInterval: Self.fetchTimeout)
    request.httpMethod = "GET"
    if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
    guard let (status, _, lines) = try? await http.stream(request), (200..<300).contains(status)
    else { return [] }
    var text = ""
    do {
      for try await line in lines { text += line + "\n" }
    } catch {
      return []
    }
    return Self.parse(Data(text.utf8), list: list, field: field)
  }

  /// Modelos que não conversam (vetores, voz, imagem, moderação) ficam fora da lista.
  private static func isOtherKind(_ name: String) -> Bool {
    let lowered = name.lowercased()
    return [
      "embed", "whisper", "tts", "transcribe", "dall-e", "moderation", "realtime", "image", "audio",
      "sora",
    ].contains { lowered.contains($0) }
  }

  /// `{"<list>":[{"<field>":"…"}, …]}` → nomes, na ordem, sem repetidos nem vazios.
  static func parse(_ data: Data, list: String, field: String) -> [String] {
    guard case .object(let root)? = try? JSONDecoder().decode(JSONValue.self, from: data),
      case .array(let items)? = root[list]
    else { return [] }
    var seen = Set<String>()
    return items.compactMap { item -> String? in
      guard case .object(let object) = item, case .string(let name)? = object[field],
        !name.isEmpty, !isOtherKind(name), seen.insert(name).inserted
      else { return nil }
      return name
    }
  }
}
