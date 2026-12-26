import Foundation
import Testing

private func entry(_ id: String, _ role: String, _ text: String) -> TranscriptEntry {
  TranscriptEntry(id: id, role: role, text: text, date: Date(timeIntervalSince1970: 0))
}

private func json(_ value: AgentJSON) -> String {
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
  return String(decoding: try! encoder.encode(value), as: UTF8.self)
}

private func reply(_ packet: AgentJSON, _ result: AgentJSON) -> String {
  json(.object(["id": packet["id"], "result": result]))
}

private func notify(_ method: String, _ params: AgentJSON) -> String {
  json(.object(["method": .string(method), "params": params]))
}

private func completedTurn(_ thread: AgentJSON) -> String {
  notify(
    "turn/completed",
    .object(["threadId": thread, "turn": .object(["id": .string("u1"), "status": .string("completed")])]))
}

private func answerDelta(_ thread: AgentJSON) -> String {
  notify(
    "item/agentMessage/delta",
    .object(["threadId": thread, "turnId": .string("u1"), "itemId": .string("m1"), "delta": .string("resposta")]))
}

/// Cada `thread/start` devolve um id novo (t1, t2…); cada `turn/start` conclui sozinho.
private func threadScript() -> ScriptedCodexProcess.Script {
  let counter = ConversationCounter()
  return { packet in
    guard let method = packet["method"].string else { return [] }
    switch method {
    case "initialize": return [reply(packet, .object(["userAgent": .string("codex")]))]
    case "account/read":
      return [reply(packet, .object(["account": .object(["type": .string("chatgpt")])]))]
    case "thread/start":
      return [reply(packet, .object(["thread": .object(["id": .string("t\(counter.next())")])]))]
    case "turn/start":
      return [reply(packet, .object(["turn": .object(["id": .string("u1"), "status": .string("inProgress")])])), answerDelta(packet["params"]["threadId"]),
        completedTurn(packet["params"]["threadId"])]
    default: return []
    }
  }
}

private final class ConversationCounter: @unchecked Sendable {
  private let lock = NSLock()
  private var value = 0
  func next() -> Int { lock.withLock { value += 1; return value } }
}

private func codexInput(
  model: String = "gpt-5-codex", text: String = "oi", history: [TranscriptEntry] = [],
  conversation: String? = "c1"
) -> DriverTurnInput {
  DriverTurnInput(
    model: ModelRef(provider: .codex, model: model, account: nil),
    agent: AgentRef(role: .chomp, id: "chomp", project: nil),
    instructions: "Seja breve.", handoff: nil, userText: text, workingDirectory: "/tmp/projeto",
    history: history, conversationID: conversation)
}

private func sent(_ process: ScriptedCodexProcess, _ method: String) -> [AgentJSON] {
  (process.handles.first?.written ?? []).compactMap {
    try? JSONDecoder().decode(AgentJSON.self, from: Data($0.utf8))
  }.filter { $0["method"] == .string(method) }
}

private func drain(_ driver: CodexDriver, _ turn: DriverTurnInput) async {
  for await _ in driver.run(turn) {}
}

@MainActor private final class RecordingHost: EngineChatHosting {
  private(set) var calls: [(text: String, transcript: [TranscriptEntry], instructions: String, conversationID: String?)] = []
  func turn(
    _ text: String, agent: AgentRef, transcript: [TranscriptEntry], instructions: String,
    conversationID: String?, userChoice: ModelRef?
  ) async -> AsyncStream<EngineEvent> {
    calls.append((text, transcript, instructions, conversationID))
    return AsyncStream { continuation in
      continuation.yield(.finished("ok", .done))
      continuation.finish()
    }
  }
  func respond(_ key: String, allow: Bool, always: Bool) async {}
}

extension LogicTests {
  @Suite(.tags(.engine), .timeLimit(.minutes(1)))
  struct EngineConversationTests {
    @Test("G33.09c janela guarda as mais novas na ordem")
    func windowKeepsNewest() {
      let entries = [
        entry("1", "user", "aaaaaaaaaa"), entry("2", "assistant", "bbbbbbbbbb"),
        entry("3", "user", "cccccccccc"),
      ]
      #expect(ConversationWindow.recent(entries, limitChars: 25).map(\.id) == ["2", "3"])
      #expect(ConversationWindow.recent(entries, limitChars: 100).map(\.id) == ["1", "2", "3"])
      #expect(ConversationWindow.recent(entries, limitChars: 5).isEmpty)
    }

    @Test("G33.09d janela mascara segredos e o bloco rotula os papéis")
    func windowRedactsAndBlockLabels() {
      let key = "sk-" + String(repeating: "a", count: 24)
      let window = ConversationWindow.recent(
        [entry("1", "user", "minha chave \(key)"), entry("2", "assistant", "certo")], limitChars: 1_000)
      let block = ConversationWindow.block(window)
      #expect(!block.contains(key))
      #expect(block == "Conversa até agora:\nUsuário: \(window[0].text)\nAssistente: certo")
      #expect(ConversationWindow.block([]).isEmpty)
    }

    @Test("G33.09e limite usa o menor entre 24 mil e o orçamento do modelo")
    func limitFollowsModel() {
      #expect(ConversationWindow.limit(contextTokens: 1_000_000) == 24_000)
      #expect(ConversationWindow.limit(contextTokens: 8_000) == HandoffPack.budget(contextTokens: 8_000))
    }

    @Test("G33.10c driver OpenAI manda o histórico como mensagens")
    func openAIHistoryAsMessages() async throws {
      let http = FakeEngineHTTP(lines: ["data: [DONE]", ""])
      let driver = OpenAICompatibleDriver(
        provider: .openAI, baseURL: URL(string: "https://api.openai.com/v1")!, http: http,
        secrets: FakeSecrets())
      var turn = DriverTurnInput(
        model: ModelRef(provider: .openAI, model: "gpt-x", account: nil),
        agent: AgentRef(role: .chomp, id: "chomp", project: nil),
        instructions: "Seja breve.", handoff: nil, userText: "e agora?", workingDirectory: nil)
      turn.history = [entry("1", "user", "oi"), entry("2", "assistant", "olá")]
      for await _ in driver.run(turn) {}
      let body = try #require(http.requests.first?.httpBody)
      let messages = try #require(
        (try JSONSerialization.jsonObject(with: body) as? [String: Any])?["messages"] as? [[String: String]])
      #expect(messages.map { $0["role"] } == ["system", "user", "assistant", "user"])
      #expect(messages.map { $0["content"] } == ["Seja breve.", "oi", "olá", "e agora?"])
    }

    @Test("G33.11 Codex reaproveita a thread na mesma conversa")
    func codexReusesThread() async throws {
      let process = ScriptedCodexProcess(script: threadScript())
      let driver = CodexDriver(executable: "/usr/local/bin/codex", process: process)
      await drain(driver, codexInput(text: "primeiro"))
      await drain(
        driver,
        codexInput(text: "segundo", history: [entry("1", "user", "primeiro"), entry("2", "assistant", "resposta")]))
      #expect(sent(process, "thread/start").count == 1)
      let turns = sent(process, "turn/start")
      #expect(turns.count == 2)
      #expect(turns[1]["params"]["threadId"] == turns[0]["params"]["threadId"])
      let second = try #require(turns[1]["params"]["input"].array.first?["text"].string)
      #expect(second == "segundo")
    }

    @Test("G33.11b conversas diferentes ou sem id abrem threads separadas")
    func codexSeparatesConversations() async {
      let process = ScriptedCodexProcess(script: threadScript())
      let driver = CodexDriver(executable: "/usr/local/bin/codex", process: process)
      await drain(driver, codexInput(conversation: "c1"))
      await drain(driver, codexInput(conversation: "c2"))
      await drain(driver, codexInput(conversation: nil))
      await drain(driver, codexInput(conversation: nil))
      #expect(sent(process, "thread/start").count == 4)
    }

    @Test("G33.12 Codex abre thread nova quando o modelo muda")
    func codexNewThreadOnModelChange() async throws {
      let process = ScriptedCodexProcess(script: threadScript())
      let driver = CodexDriver(executable: "/usr/local/bin/codex", process: process)
      await drain(driver, codexInput(model: "gpt-5-codex", text: "primeiro"))
      let history = [entry("1", "user", "primeiro"), entry("2", "assistant", "resposta")]
      await drain(driver, codexInput(model: "gpt-5-mini", text: "segundo", history: history))
      #expect(sent(process, "thread/start").count == 2)
      let turns = sent(process, "turn/start")
      #expect(turns[1]["params"]["threadId"] != turns[0]["params"]["threadId"])
      let second = try #require(turns[1]["params"]["input"].array.first?["text"].string)
      #expect(second.contains("Conversa até agora:"))
      #expect(second.contains("Usuário: primeiro"))
      #expect(second.hasSuffix("segundo"))
    }

    @Test("G33.12c turno respondido por outro provedor no meio abre thread nova com a conversa")
    func codexNewThreadAfterOtherProvider() async throws {
      let process = ScriptedCodexProcess(script: threadScript())
      let driver = CodexDriver(executable: "/usr/local/bin/codex", process: process)
      await drain(driver, codexInput(text: "um"))
      // O segundo turno foi respondido pelo Claude Code; o Codex nunca o viu.
      let history = [
        entry("1", "user", "um"), entry("2", "assistant", "resposta"),
        entry("3", "user", "dois"), entry("4", "assistant", "resposta do outro"),
      ]
      await drain(driver, codexInput(text: "três", history: history))
      #expect(sent(process, "thread/start").count == 2)
      let turns = sent(process, "turn/start")
      #expect(turns[1]["params"]["threadId"] != turns[0]["params"]["threadId"])
      let text = try #require(turns[1]["params"]["input"].array.first?["text"].string)
      #expect(text.contains("Conversa até agora:"))
      #expect(text.contains("Assistente: resposta do outro"))
    }

    @Test("G33.12d sequência normal Codex para Codex segue reaproveitando a thread")
    func codexKeepsReusingInSequence() async {
      let process = ScriptedCodexProcess(script: threadScript())
      let driver = CodexDriver(executable: "/usr/local/bin/codex", process: process)
      var history: [TranscriptEntry] = []
      for (index, text) in ["um", "dois", "três"].enumerated() {
        await drain(driver, codexInput(text: text, history: history))
        history += [entry("u\(index)", "user", text), entry("a\(index)", "assistant", "resposta")]
      }
      #expect(sent(process, "thread/start").count == 1)
    }

    @Test("G33.12e histórico divergente (entrada removida ou trocada) abre thread nova")
    func codexNewThreadOnDivergedHistory() async {
      let process = ScriptedCodexProcess(script: threadScript())
      let driver = CodexDriver(executable: "/usr/local/bin/codex", process: process)
      await drain(driver, codexInput(text: "um"))
      let first = [entry("u0", "user", "um"), entry("a0", "assistant", "resposta")]
      await drain(driver, codexInput(text: "dois", history: first))
      #expect(sent(process, "thread/start").count == 1)
      // Removida: a resposta a0 sumiu da tela (turno refeito), então a thread viu algo que o chat não tem.
      let removed = [entry("u0", "user", "um"), entry("u1", "user", "dois"), entry("a1", "assistant", "resposta")]
      await drain(driver, codexInput(text: "três", history: removed))
      #expect(sent(process, "thread/start").count == 2)
      // Trocada: o pedido do histórico não é o que a thread recebeu.
      let replaced = [entry("u0", "user", "um"), entry("a0", "assistant", "resposta"),
                      entry("u1", "user", "outro texto"), entry("a1", "assistant", "resposta")]
      await drain(driver, codexInput(text: "dois", history: first))
      await drain(driver, codexInput(text: "quatro", history: replaced))
      #expect(sent(process, "thread/start").count == 4)
    }

    @Test("G33.12b Codex guarda no máximo 32 conversas e descarta a mais antiga")
    func codexKeepsThirtyTwo() async {
      let process = ScriptedCodexProcess(script: threadScript())
      let driver = CodexDriver(executable: "/usr/local/bin/codex", process: process)
      for index in 0..<33 { await drain(driver, codexInput(conversation: "c\(index)")) }
      #expect(await driver.knownConversations == 32)
      // A primeira foi descartada: abre thread nova; a última segue reaproveitada.
      let history = [entry("1", "user", "oi"), entry("2", "assistant", "resposta")]
      await drain(driver, codexInput(history: history, conversation: "c32"))
      #expect(sent(process, "thread/start").count == 33)
      await drain(driver, codexInput(history: history, conversation: "c0"))
      #expect(sent(process, "thread/start").count == 34)
    }

    @Test("G33.12f turno parado no meio esquece a thread")
    func codexForgetsCancelledThread() async {
      let normal = threadScript()
      let turns = ConversationCounter()
      let process = ScriptedCodexProcess(script: { packet in
        let output = normal(packet)
        // O primeiro turno começa a responder e nunca termina.
        guard packet["method"].string == "turn/start", turns.next() == 1 else { return output }
        return Array(output.dropLast())
      })
      let driver = CodexDriver(executable: "/usr/local/bin/codex", process: process)
      for await event in driver.run(codexInput(text: "um")) {
        if case .text = event { break }
      }
      for _ in 0..<500 {
        if await driver.knownConversations == 0 { break }
        try? await Task.sleep(for: .milliseconds(5))
      }
      #expect(await driver.knownConversations == 0)
      await drain(driver, codexInput(text: "um"))
      #expect(sent(process, "thread/start").count == 2)
    }

    @Test("G33.13 gerador manda a persona e o histórico")
    @MainActor func generatorSendsPersonaAndHistory() async throws {
      let host = RecordingHost()
      let generator = EngineChatGenerator(host: host, instructions: { persona in "instruções de \(persona.rawValue)" })
      let history = [
        LocalChatMessage(id: "m1", role: .user, text: "oi"),
        LocalChatMessage(id: "m2", role: .assistant, text: "olá"),
        LocalChatMessage(id: "m3", role: .user, text: "e agora?"),
      ]
      _ = try await generator.generate(history: history, persona: .rita, onSnapshot: { _ in })
      let call = try #require(host.calls.first)
      #expect(call.instructions == "instruções de rita")
      #expect(call.transcript.count == history.count - 1)
      #expect(call.conversationID == "m1")
      #expect(call.text == "e agora?")
    }
  }
}
