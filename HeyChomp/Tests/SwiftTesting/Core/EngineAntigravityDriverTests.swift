import Foundation
import Testing

/// `agy acp` simulado: responde a cada pedido conforme o método e grava o que recebeu.
private final class FakeACP: EngineProcess, EngineProcessHandle, @unchecked Sendable {
  let lines: AsyncStream<String>
  private let continuation: AsyncStream<String>.Continuation
  private let reply: @Sendable (String, Double) -> [String]
  private let lock = NSLock()
  private var _sent: [AgentJSON] = []
  private var _arguments: [String] = []
  private var _terminated = false

  init(_ reply: @escaping @Sendable (String, Double) -> [String]) {
    self.reply = reply
    (lines, continuation) = AsyncStream<String>.makeStream(bufferingPolicy: .unbounded)
  }

  var sent: [AgentJSON] { lock.withLock { _sent } }
  var arguments: [String] { lock.withLock { _arguments } }
  var terminated: Bool { lock.withLock { _terminated } }

  func start(
    executable: String, arguments: [String], environment: [String: String], workingDirectory: String?
  ) throws -> any EngineProcessHandle {
    lock.withLock { _arguments = [executable] + arguments }
    return self
  }
  func write(_ line: String) async throws {
    let packet = try JSONDecoder().decode(AgentJSON.self, from: Data(line.utf8))
    lock.withLock { _sent.append(packet) }
    guard let method = packet["method"].string, let id = packet["id"].number else { return }
    for line in reply(method, id) { continuation.yield(line) }
  }
  func closeInput() async {}
  func terminate() async {
    lock.withLock { _terminated = true }
    continuation.finish()
  }
}

private func result(_ id: Double, _ body: String) -> String { #"{"jsonrpc":"2.0","id":\#(Int(id)),"result":\#(body)}"# }
private func chunk(_ text: String, _ message: String) -> String {
  #"{"jsonrpc":"2.0","method":"session/update","params":{"update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"\#(text)"},"messageId":"\#(message)"}}}"#
}
private func ask(_ id: String, _ name: String, _ server: String) -> String {
  #"{"jsonrpc":"2.0","method":"session/request_permission","id":"\#(id)","params":{"toolCall":{"name":"\#(name)","rawInput":{"ServerName":"\#(server)"}},"options":[{"optionId":"allow","kind":"allow_once"},{"optionId":"deny","kind":"reject_once"}]}}"#
}
private let opened =
  #"{"sessionId":"s1","modes":{"currentModeId":"auto"},"models":{"currentModelId":"neon-high","availableModels":[{"modelId":"neon-high"},{"modelId":"neon-low"}]}}"#

private func input() -> DriverTurnInput {
  DriverTurnInput(
    model: ModelRef(provider: .antigravity, model: "default", account: nil),
    agent: AgentRef(role: .chomp, id: "sig", project: nil), instructions: "Seja breve.",
    handoff: nil, userText: "oi", workingDirectory: nil)
}

private func collect(_ process: FakeACP, mcp: MCPLink? = nil) async -> [DriverEvent] {
  var events: [DriverEvent] = []
  for await event in AntigravityDriver(executable: "/bin/agy", process: process, mcp: mcp).run(input()) {
    events.append(event)
  }
  return events
}

extension LogicTests {
  @Suite(.tags(.engine), .timeLimit(.minutes(1)))
  struct EngineAntigravityDriverTests {
    @Test("G33.83 conversa: modo que pergunta, modelo rápido e só ferramentas do app")
    func conversation() async throws {
      let process = FakeACP { method, id in
        switch method {
        case "session/new": [result(id, opened)]
        case "session/prompt":
          [
            ask("a", "call_mcp_tool", "heychomp"), ask("b", "run_command", ""),
            ask("c", "call_mcp_tool", "outro"), chunk("Oi", "1"), chunk("!", "1"), chunk("Fim", "2"),
            result(id, #"{"stopReason":"end_turn"}"#),
          ]
        default: [result(id, "{}")]
        }
      }
      let link = MCPLink(
        url: URL(string: "http://127.0.0.1:1/mcp")!, token: "segredo", endpoint: MCPToolEndpoint())
      let events = await collect(process, mcp: link)
      #expect(events.filter { $0 != .activity }
        == [.model("neon-low"), .text("Oi"), .text("!"), .text("\n\n"), .text("Fim"), .finished("Oi!\n\nFim")])
      #expect(process.terminated)

      let sent = process.sent
      func params(_ method: String) -> AgentJSON { sent.first { $0["method"].string == method }?["params"] ?? .null }
      #expect(params("session/set_mode")["modeId"].string == "default")
      #expect(params("session/set_model")["modelId"].string == "neon-low")
      #expect(params("session/new")["mcpServers"].array.first?["name"].string == "heychomp")
      let answers = sent.filter { $0["method"] == .null }.map { $0["result"]["outcome"]["optionId"].string }
      #expect(answers == ["allow", "deny", "deny"])

      // Cerca do macOS sempre; o token nunca vai para os argumentos.
      #expect(process.arguments.first == "/usr/bin/sandbox-exec" && process.arguments.last == "acp")
      #expect(process.arguments.contains { $0.contains("(deny file-read-data") })
      #expect(!process.arguments.contains { $0.contains("segredo") })
    }

    @Test("G33.84 sem login, sem resposta e processo encerrado viram falha")
    func failures() async {
      func cause(_ events: [DriverEvent]) -> FailureCause? {
        if case .failed(let failure)? = events.last { failure.cause } else { nil }
      }
      let login = FakeACP { method, id in
        method == "session/new"
          ? [#"{"id":\#(Int(id)),"error":{"code":-32000,"message":"Authentication required"}}"#] : [result(id, "{}")]
      }
      #expect(cause(await collect(login)) == .authentication)
      let silent = FakeACP { method, id in
        [result(id, method == "session/new" ? opened : #"{"stopReason":"end_turn"}"#)]
      }
      #expect(cause(await collect(silent)) == .unknown)
      let dead = FakeACP { _, _ in [] }
      let task = Task { await collect(dead) }
      for _ in 0..<500 where dead.sent.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
      await dead.terminate()
      #expect(cause(await task.value) == .startFailure)
    }

    @Test("G33.159 o consumo do turno chega com o modelo, com o cache dentro ou fora da entrada")
    func usage() async throws {
      let process = FakeACP { method, id in
        [result(id, method == "session/new" ? opened : method == "session/prompt" ? #"{"stopReason":"refusal","usage":{"inputTokens":100,"outputTokens":20,"cachedReadTokens":60,"totalTokens":120}}"# : "{}")]
      }
      #expect(await collect(process).contains(.spent(TurnSpend(model: "neon-low", input: 100, cached: 60, output: 20))))
      func spend(_ json: String) throws -> TurnSpend? { TurnSpend.antigravity(try JSONDecoder().decode(AgentJSON.self, from: Data(json.utf8)), model: nil) }
      #expect(try spend(#"{"inputTokens":40,"outputTokens":20,"cachedReadTokens":60,"totalTokens":120}"#)?.input == 100)
      #expect(try spend(#"{"inputTokens":40,"outputTokens":20,"cachedReadTokens":60}"#)?.input == 100)
      #expect(try spend("{}") == nil)
    }

    @Test("G33.240 cota acabada chega como texto e vira falha com a hora da volta, nunca resposta")
    func quotaAsText() async throws {
      func run(_ chunks: [String]) async -> [DriverEvent] {
        await collect(FakeACP { method, id in
          switch method {
          case "session/new": [result(id, opened)]
          case "session/prompt": chunks + [result(id, #"{"stopReason":"end_turn"}"#)]
          default: [result(id, "{}")]
          }
        })
      }
      let notice = "⚠ Individual quota reached. Please upgrade your subscription to increase your limits. Resets in 2h18m17s."
      // O programa manda uma quebra de linha antes e outra depois (visto em 30/12), e pode partir o texto.
      let raw = "\\n\(notice)\\n"
      for pieces in [[raw], [notice], ["\\n", "⚠", " Individual quota", String(notice.dropFirst(18)), "\\n"]] {
        let start = Date()
        let events = await run(pieces.map { chunk($0, "1") })
        guard case .failed(let failure) = events.last else { Issue.record("virou resposta: \(events)"); continue }
        #expect(failure.cause == .usageLimit && failure.message == String(notice.dropFirst(2)))
        #expect(abs(try #require(failure.resetsAt).timeIntervalSince(start) - 8297) < 5)
        // O aviso não aparece na conversa como fala do bot.
        #expect(!events.contains { if case .text = $0 { true } else { false } })
      }
      // No meio do trabalho, na mesma mensagem ou em outra: o que ele já escreveu fica, e o turno falha.
      for id in ["1", "2"] {
        let half = await run([chunk("Comecei pela tela.", "1"), chunk("\\n⚠ third-party quota reached\\n", id)])
        guard case .failed(let failure) = half.last else { Issue.record("virou resposta: \(half)"); return }
        #expect(failure.cause == .usageLimit && failure.resetsAt == nil && half.contains(.text("Comecei pela tela.")))
      }
      // Fala de verdade com o mesmo sinal, ou sobre cota, continua sendo resposta.
      #expect(await run([chunk("⚠ Falta testar no iPhone.", "1")]).last == .finished("⚠ Falta testar no iPhone."))
      #expect(await run([chunk("O Dev parou com Individual quota reached.", "1")]).last == .finished("O Dev parou com Individual quota reached."))
      // Uma lista com o sinal no meio de uma resposta sai inteira.
      #expect(await run([chunk("Faltou:", "1"), chunk("\\n⚠ quota reached no Dev\\n", "1"), chunk("⚠ o iPhone", "1")]).last == .finished("Faltou:\n⚠ quota reached no Dev\n⚠ o iPhone"))
      #expect(await run([chunk("⚠ quota reached", "1"), chunk("Segui e terminei.", "2")]).last == .finished("⚠ quota reached\n\nSegui e terminei."))
    }

    @Test("G33.85 login do Antigravity pede a página e termina com a resposta")
    func signIn() async {
      let process = FakeACP { _, id in [result(id, "{}")] }
      await ProviderSignIn(process: process).run(.antigravity, executable: "/bin/agy")
      #expect(process.sent.map { $0["method"].string } == ["initialize", "authenticate"])
      #expect(process.terminated)
    }
  }
}
