import Foundation
import Testing

private struct ReplyDriver: ProviderDriver {
  let provider: ProviderID
  let event: DriverEvent
  func toolResult(_ key: String, allowed: Bool) async {}
  func run(_ input: DriverTurnInput) -> AsyncStream<DriverEvent> {
    AsyncStream { continuation in
      continuation.yield(event)
      continuation.finish()
    }
  }
}

@MainActor private final class EventHost: EngineChatHosting {
  let events: [EngineEvent]
  init(_ events: [EngineEvent]) { self.events = events }
  func turn(
    _ text: String, agent: AgentRef, transcript: [TranscriptEntry], instructions: String,
    conversationID: String?, userChoice: ModelRef?
  ) async -> AsyncStream<EngineEvent> {
    AsyncStream { continuation in
      for event in events { continuation.yield(event) }
      continuation.finish()
    }
  }
  func respond(_ key: String, allow: Bool, always: Bool) async {}
}

private let cloud = ModelRef(provider: .applePCC, model: "default", account: nil)
private let codex = ModelRef(provider: .codex, model: "default", account: nil)

extension LogicTests {
  @Suite(.tags(.engine), .timeLimit(.minutes(1)))
  @MainActor struct PrivateChoiceTests {
    @Test("G33.75 Private Cloud escolhido e com falha: o turno para, diz o motivo e o Codex não recebe nada")
    func exclusiveStops() async {
      let failure = ProviderFailure(cause: .notReady, message: "Motivo real.", resetsAt: nil)
      let runner = TurnRunner(
        drivers: [
          .applePCC: ReplyDriver(provider: .applePCC, event: .failed(failure)),
          .codex: ReplyDriver(provider: .codex, event: .finished("não devia")),
        ],
        gate: ActionGate(
          policy: SimpleActionPolicy(),
          state: GateState(levels: [:], standingGrants: [], completedKeys: []), now: { Date() }),
        judge: nil, clock: { Date() }, sleep: { try? await Task.sleep(for: $0) }, ledger: RestLedger())
      let request = RouteRequest(
        text: "oi", agent: AgentRef(role: .chomp, id: "sig", project: nil), isVoice: false, online: true,
        userChoice: cloud)
      // Duas vezes: em descanso, a escolha continua tentando em vez de esperar calada.
      for _ in 0..<2 {
        var events: [EngineEvent] = []
        for await event in await runner.run(
          request, plan: FallbackPlan(primary: cloud, backups: [], exclusive: true), transcript: []) { events.append(event) }
        #expect(events == [
          .started(cloud),
          .failed("Apple Private Cloud não respondeu. Motivo real. O pedido não foi para outro modelo."),
        ])
      }
    }

    @Test("G33.76 filtro de segurança da Apple parado vira um motivo claro; erro sem explicação guarda o código")
    func appleErrors() {
      let filter = NSError(domain: "com.apple.SensitiveContentAnalysisML", code: 15)
      let outer = NSError(
        domain: "FoundationModels.LanguageModelError", code: -1,
        userInfo: [NSMultipleUnderlyingErrorsKey: [filter]])
      guard case .unavailable(let message) = AppleEngineError.from(outer) else {
        Issue.record("esperava indisponível"); return
      }
      #expect(message.contains("filtro de segurança"))
      #expect(AppleEngineError.from(NSError(domain: "x", code: 7)) == .other("x 7"))
    }

    @Test("G33.77 a resposta diz quem escreveu e explica a troca")
    func answeredBy() async throws {
      let host = EventHost([
        // Duas trocas no mesmo pedido: a conversa mostra uma linha só.
        .started(cloud), .switched(from: cloud, to: ModelRef(provider: .claudeCode, model: "opus", account: nil), cause: .notReady),
        .switched(from: ModelRef(provider: .claudeCode, model: "opus", account: nil), to: codex, cause: .usageLimit), .started(codex),
        .finished("Oi", .done),
      ])
      let chat = LocalChatViewModel(
        generator: EngineChatGenerator(host: host, center: EnginePermissionCenter(), instructions: { _ in "" }))
      let id = try #require(await chat.create())
      chat.drafts[id] = "oi"
      chat.send(to: id)
      for _ in 0..<400 where chat.generatingID != nil { try? await Task.sleep(for: .milliseconds(5)) }
      let reply = try #require(chat.selected?.messages.last)
      #expect(reply.answeredBy == "Codex")
      #expect(reply.text == "Oi\n\nApple Private Cloud não respondeu (ainda não está pronto neste Mac). Quem respondeu foi Codex.")
    }
  }
}
