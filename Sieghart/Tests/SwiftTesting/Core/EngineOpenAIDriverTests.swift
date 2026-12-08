import Foundation
import Testing

/// HTTP simulado: devolve status, cabeçalhos e linhas fixos; grava o pedido recebido.
final class FakeEngineHTTP: EngineHTTP, @unchecked Sendable {
  private let status: Int
  private let headers: [String: String]
  private let output: [String]
  private let failure: (any Error)?
  private let failAtStart: Bool
  private let lock = NSLock()
  private var _requests: [URLRequest] = []

  /// `failure` com `failAtStart` falha o pedido; sem ele, o stream de linhas falha depois de `lines`.
  init(
    status: Int = 200, headers: [String: String] = [:], lines: [String] = [],
    failure: (any Error)? = nil, failAtStart: Bool = false
  ) {
    self.status = status
    self.headers = headers
    output = lines
    self.failure = failure
    self.failAtStart = failAtStart
  }

  var requests: [URLRequest] { lock.withLock { _requests } }

  func stream(_ request: URLRequest) async throws -> (
    status: Int, headers: [String: String], lines: AsyncThrowingStream<String, Error>
  ) {
    lock.withLock { _requests.append(request) }
    if failAtStart, let failure { throw failure }
    let lines = output
    let failure = failure
    let stream = AsyncThrowingStream<String, Error> { continuation in
      for line in lines { continuation.yield(line) }
      continuation.finish(throwing: failure)
    }
    return (status, headers, stream)
  }
}

struct FakeSecrets: EngineSecrets {
  var keys: [ProviderID: String] = [:]
  func apiKey(for provider: ProviderID) async -> String? { keys[provider] }
}

private struct Boom: Error {}

private func input(model: String = "gpt-x", provider: ProviderID = .openAI, handoff: String? = nil)
  -> DriverTurnInput
{
  DriverTurnInput(
    model: ModelRef(provider: provider, model: model, account: nil),
    agent: AgentRef(role: .chomp, id: "chomp", project: nil),
    instructions: "Seja breve.", handoff: handoff, userText: "oi", workingDirectory: nil)
}

private func collect(_ driver: OpenAICompatibleDriver, _ turn: DriverTurnInput) async -> [DriverEvent] {
  var events: [DriverEvent] = []
  for await event in driver.run(turn) { events.append(event) }
  return events
}

private func chunk(_ text: String) -> String {
  "data: {\"choices\":[{\"delta\":{\"content\":\"\(text)\"}}]}"
}

private let base = URL(string: "https://api.openai.com/v1")!

extension LogicTests {
  @Suite(.tags(.engine))
  struct EngineOpenAIDriverTests {
    @Test("G32.04 SSE vira texto incremental e finished com o texto completo")
    func streamsText() async {
      let http = FakeEngineHTTP(lines: [chunk("Ol"), "", chunk("á"), "data: [DONE]"])
      let driver = OpenAICompatibleDriver(provider: .openAI, baseURL: base, http: http, secrets: FakeSecrets())
      #expect(await collect(driver, input()) == [.text("Ol"), .text("á"), .finished("Olá")])
    }

    @Test("G32.05 pedido leva modelo, system com handoff e Bearer só com chave")
    func requestShape() async throws {
      let http = FakeEngineHTTP(lines: ["data: [DONE]"])
      let driver = OpenAICompatibleDriver(
        provider: .openAI, baseURL: base, http: http, secrets: FakeSecrets(keys: [.openAI: "k-123"]))
      _ = await collect(driver, input(handoff: "HANDOFF-XYZ"))
      let request = try #require(http.requests.first)
      #expect(request.url?.absoluteString.hasSuffix("/chat/completions") == true)
      #expect(request.httpMethod == "POST")
      #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer k-123")
      let bodyData = try #require(request.httpBody)
      let json = try #require(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
      #expect(json["model"] as? String == "gpt-x")
      #expect(json["stream"] as? Bool == true)
      let messages = try #require(json["messages"] as? [[String: Any]])
      let system = try #require(messages.first { $0["role"] as? String == "system" })
      #expect((system["content"] as? String)?.contains("HANDOFF-XYZ") == true)
      #expect((system["content"] as? String)?.contains("Seja breve.") == true)
      #expect(messages.last?["role"] as? String == "user")
      #expect(messages.last?["content"] as? String == "oi")

      let local = FakeEngineHTTP(lines: ["data: [DONE]"])
      let ollama = OpenAICompatibleDriver(
        provider: .ollama, baseURL: URL(string: "http://127.0.0.1:11434/v1")!, http: local,
        secrets: FakeSecrets())
      _ = await collect(ollama, input(provider: .ollama))
      let localRequest = try #require(local.requests.first)
      #expect(localRequest.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test("G32.06 429 vira rateLimit e retry-after vira resetsAt")
    func rateLimit() async {
      let now = Date(timeIntervalSince1970: 1_000_000)
      for header in ["retry-after", "Retry-After"] {
        let http = FakeEngineHTTP(
          status: 429, headers: [header: "30"], lines: ["{\"error\":{\"message\":\"slow down\"}}"])
        let driver = OpenAICompatibleDriver(
          provider: .openAI, baseURL: base, http: http, secrets: FakeSecrets(), clock: { now })
        let events = await collect(driver, input())
        guard case .failed(let failure) = events.last, events.count == 1 else {
          Issue.record("esperava um único .failed, veio \(events)")
          continue
        }
        #expect(failure.cause == .rateLimit)
        #expect(failure.resetsAt == now.addingTimeInterval(30))
      }
    }

    @Test("G32.07 erro que ecoa a chave sai redigido")
    func redactsKey() async {
      let leaked = "sk-proj-ABCDEFGHIJKLMNOPQRSTUV"
      let http = FakeEngineHTTP(
        status: 401, lines: ["{\"error\":{\"message\":\"Incorrect API key provided: \(leaked)\"}}"])
      let driver = OpenAICompatibleDriver(
        provider: .openAI, baseURL: base, http: http, secrets: FakeSecrets(keys: [.openAI: leaked]))
      let events = await collect(driver, input())
      guard case .failed(let failure) = events.last, events.count == 1 else {
        Issue.record("esperava um único .failed, veio \(events)")
        return
      }
      #expect(failure.cause == .authentication)
      #expect(!failure.message.contains(leaked))
      #expect(!"\(events)".contains(leaked))
    }

    @Test("G32.07b chave fora dos padrões conhecidos também some da mensagem")
    func redactsPlainKey() async {
      let http = FakeEngineHTTP(status: 401, lines: ["bad key k-123-secret"])
      let driver = OpenAICompatibleDriver(
        provider: .openAI, baseURL: base, http: http, secrets: FakeSecrets(keys: [.openAI: "k-123-secret"]))
      let events = await collect(driver, input())
      #expect(!"\(events)".contains("k-123-secret"))
    }

    @Test("G32.08 baseURL por provedor")
    func baseURLs() {
      #expect(OpenAICompatibleDriver.baseURL(for: .openAI)?.absoluteString == "https://api.openai.com/v1")
      #expect(OpenAICompatibleDriver.baseURL(for: .xai)?.absoluteString == "https://api.x.ai/v1")
      #expect(OpenAICompatibleDriver.baseURL(for: .openRouter)?.absoluteString == "https://openrouter.ai/api/v1")
      #expect(OpenAICompatibleDriver.baseURL(for: .ollama)?.absoluteString == "http://127.0.0.1:11434/v1")
      #expect(OpenAICompatibleDriver.baseURL(for: .lmStudio)?.absoluteString == "http://127.0.0.1:1234/v1")
      #expect(OpenAICompatibleDriver.baseURL(for: .codex) == nil)
    }

    @Test("G32.09 erro de transporte antes da resposta vira failed network")
    func transportErrorAtStart() async {
      let http = FakeEngineHTTP(failure: Boom(), failAtStart: true)
      let driver = OpenAICompatibleDriver(provider: .openAI, baseURL: base, http: http, secrets: FakeSecrets())
      let events = await collect(driver, input())
      guard case .failed(let failure) = events.last, events.count == 1 else {
        Issue.record("esperava um único .failed, veio \(events)")
        return
      }
      #expect(failure.cause == .network)
    }

    @Test("G32.10 stream que falha no meio termina em failed network, uma vez só")
    func streamThrowsMidway() async {
      let http = FakeEngineHTTP(lines: [chunk("Ol")], failure: Boom())
      let driver = OpenAICompatibleDriver(provider: .openAI, baseURL: base, http: http, secrets: FakeSecrets())
      let events = await collect(driver, input())
      #expect(events.first == .text("Ol"))
      #expect(events.count == 2)
      guard case .failed(let failure) = events.last else {
        Issue.record("esperava .failed no fim, veio \(events)")
        return
      }
      #expect(failure.cause == .network)
    }

    @Test("G32.11 sem [DONE]: com texto vira finished, sem texto vira failed unknown")
    func endsWithoutDone() async {
      let withText = OpenAICompatibleDriver(
        provider: .openAI, baseURL: base, http: FakeEngineHTTP(lines: [chunk("Oi")]), secrets: FakeSecrets())
      #expect(await collect(withText, input()) == [.text("Oi"), .finished("Oi")])

      let empty = OpenAICompatibleDriver(
        provider: .openAI, baseURL: base, http: FakeEngineHTTP(lines: []), secrets: FakeSecrets())
      let events = await collect(empty, input())
      guard case .failed(let failure) = events.last, events.count == 1 else {
        Issue.record("esperava um único .failed, veio \(events)")
        return
      }
      #expect(failure.cause == .unknown)
    }

    @Test("G32.12 a chave nunca vai para eventos de texto nem para o corpo do pedido")
    func keyOnlyInHeader() async throws {
      let http = FakeEngineHTTP(lines: [chunk("ok"), "data: [DONE]"])
      let driver = OpenAICompatibleDriver(
        provider: .openAI, baseURL: base, http: http, secrets: FakeSecrets(keys: [.openAI: "k-123"]))
      let events = await collect(driver, input())
      #expect(!"\(events)".contains("k-123"))
      let bodyData = try #require(http.requests.first?.httpBody)
      let body = String(decoding: bodyData, as: UTF8.self)
      #expect(!body.contains("k-123"))
    }
    @Test("G32.46 keep-alive e delta de raciocínio viram sinal de vida")
    func keepAliveIsActivity() async {
      let http = FakeEngineHTTP(lines: [
        ": OPENROUTER PROCESSING", "",
        #"data: {"choices":[{"delta":{"reasoning":"pensando"}}]}"#, "",
        chunk("Oi"), "", "data: [DONE]",
      ])
      let driver = OpenAICompatibleDriver(provider: .openRouter, baseURL: base, http: http, secrets: FakeSecrets())
      #expect(await collect(driver, input()) == [.activity, .activity, .text("Oi"), .finished("Oi")])
    }

    @Test("G32.47 chave que cruza o corte de 4 KiB sai redigida por inteiro")
    func redactsBeforeClipping() async {
      let key = "zz-PLAINSECRET-0123456789"
      // A chave começa 10 bytes antes do corte de 4096.
      let line = String(repeating: "a", count: 4086) + key + " fim"
      let http = FakeEngineHTTP(status: 401, lines: [line])
      let driver = OpenAICompatibleDriver(
        provider: .openAI, baseURL: base, http: http, secrets: FakeSecrets(keys: [.openAI: key]))
      let events = await collect(driver, input())
      guard case .failed(let failure) = events.last else {
        Issue.record("esperava .failed, veio \(events)")
        return
      }
      #expect(!failure.message.contains("zz-PLAIN"))
      #expect(failure.message.utf8.count <= 4096)
    }
  }
}
