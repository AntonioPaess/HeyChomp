import Foundation
import Testing

/// Anfitrião que pede permissão e só termina o turno depois da resposta.
@MainActor private final class AskingHost: EngineChatHosting {
  let request: ActionRequest?
  private(set) var responses: [String] = []
  private(set) var choices: [ModelRef?] = []
  private var open: AsyncStream<EngineEvent>.Continuation?
  init(_ request: ActionRequest?) { self.request = request }

  func turn(
    _ text: String, agent: AgentRef, transcript: [TranscriptEntry], instructions: String,
    conversationID: String?, userChoice: ModelRef?
  ) async -> AsyncStream<EngineEvent> {
    choices.append(userChoice)
    let (stream, continuation) = AsyncStream<EngineEvent>.makeStream()
    if let request {
      open = continuation
      continuation.yield(.permission(request))
    } else {
      continuation.yield(.finished("Pronto", .done))
      continuation.finish()
    }
    return stream
  }

  func respond(_ key: String, allow: Bool, always: Bool) async {
    responses.append("\(key):\(allow):\(always)")
    open?.yield(.finished("Feito", .done))
    open?.finish()
  }
}

private func permission(_ key: String = "k1", kind: ActionKind = .shell) -> ActionRequest {
  ActionRequest(
    agent: AgentRef(role: .chomp, id: "sig", project: nil), tool: "shell", kind: kind, target: "ls",
    summary: "listar", idempotencyKey: key, userInitiated: false, background: false,
    requestedAt: Date(timeIntervalSince1970: 1_800_000_000))
}

@MainActor private func waitUntil(_ condition: () -> Bool) async {
  for _ in 0..<500 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
}

private let hello = [LocalChatMessage(role: .user, text: "oi")]

extension LogicTests {
  @Suite(.tags(.engine), .timeLimit(.minutes(1)))
  @MainActor struct EnginePermissionTests {
    @Test("G33.35 ask espera a resposta")
    func askWaits() async {
      let center = EnginePermissionCenter()
      let asking = Task { await center.ask(permission()) }
      await waitUntil { !center.pending.isEmpty }
      #expect(center.pending.map(\.idempotencyKey) == ["k1"])
      center.answer("k1", allow: true, always: true)
      let answer = await asking.value
      #expect(answer.allow && answer.always)
      #expect(center.pending.isEmpty)
    }

    @Test("G33.36 gerador repassa a resposta do cartão ao host", arguments: [false, true])
    func answerReachesHost(allow: Bool) async throws {
      let host = AskingHost(permission())
      let center = EnginePermissionCenter()
      let generator = EngineChatGenerator(host: host, center: center, instructions: { _ in "" })
      let reply = Task { try await generator.generate(history: hello, persona: .sig) { _ in } }
      await waitUntil { !center.pending.isEmpty }
      #expect(host.responses.isEmpty)
      center.answer("k1", allow: allow, always: false)
      #expect(try await reply.value == "Feito")
      #expect(host.responses == ["k1:\(allow):false"])
    }

    @Test("G33.36b parar o turno fecha o cartão")
    func stopClosesCard() async {
      let host = AskingHost(permission())
      let center = EnginePermissionCenter()
      let generator = EngineChatGenerator(host: host, center: center, instructions: { _ in "" })
      let reply = Task { try await generator.generate(history: hello, persona: .sig) { _ in } }
      await waitUntil { !center.pending.isEmpty }
      reply.cancel()
      _ = await reply.result
      #expect(center.pending.isEmpty)
      #expect(host.responses.isEmpty)
    }

    @Test("G33.37 gasto não oferece sempre")
    func spendNeverAlways() async {
      let titles = EnginePermissionCard.choices(for: .spend).map { $0.title(english: false) }
      #expect(titles == ["Permitir uma vez", "Negar"])
      let others = EnginePermissionCard.choices(for: .shell).map { $0.title(english: false) }
      #expect(others == ["Permitir uma vez", "Sempre para este bot", "Negar"])
      let center = EnginePermissionCenter()
      let asking = Task { await center.ask(permission(kind: .spend)) }
      await waitUntil { !center.pending.isEmpty }
      center.answer("k1", allow: true, always: true)
      let answer = await asking.value
      #expect(answer.allow && !answer.always)
    }

    @Test("G33.65 pedido longo só libera depois de lido; negar vale sempre")
    func longRequestNeedsReading() {
      for choice in [EnginePermissionCard.Choice.once, .always] {
        #expect(!EnginePermissionCard.canAnswer(choice, hasDetail: true, reachedEnd: false))
        #expect(EnginePermissionCard.canAnswer(choice, hasDetail: true, reachedEnd: true))
        #expect(EnginePermissionCard.canAnswer(choice, hasDetail: false, reachedEnd: false))
      }
      #expect(EnginePermissionCard.canAnswer(.deny, hasDetail: true, reachedEnd: false))
    }

    @Test("G33.67 ferramenta conhecida ganha nome comum; desconhecida aparece como veio")
    func toolNames() {
      #expect(EnginePermissionCard.toolTitle("codex.commandExecution", english: false) == "comandos no Terminal")
      #expect(EnginePermissionCard.toolTitle("nova.ferramenta", english: false) == "nova.ferramenta")
    }

    @Test("G33.66 cada provedor aparece com quem paga por ele")
    func providerCost() {
      #expect(ProviderCost.of(.codex) == .subscription && ProviderCost.of(.claudeCode) == .subscription)
      #expect(ProvidersViewModel.keyProviders.allSatisfy { ProviderCost.of($0) == .apiKey })
      #expect(ProviderCost.of(.ollama) == .onDevice && ProviderCost.of(.appleOnDevice) == .onDevice && ProviderCost.of(.applePCC) == .appleCloud)
    }

    @Test("G33.38 escolha de modelo vai como userChoice")
    func choicePerConversation() async throws {
      let host = AskingHost(nil)
      let model = LocalChatViewModel(
        generator: EngineChatGenerator(host: host, center: EnginePermissionCenter(), instructions: { _ in "" }),
        responseTimeout: nil)
      let first = try #require(await model.create(.sig))
      let qwen = ModelRef(provider: .ollama, model: "qwen3:8b", account: nil)
      model.chooseEngineModel(qwen, for: first)
      model.drafts[first] = "oi"
      model.send(to: first)
      await waitUntil { model.generatingID == nil }
      let second = try #require(await model.create(.sig))
      model.drafts[second] = "oi"
      model.send(to: second)
      await waitUntil { model.generatingID == nil }
      #expect(host.choices == [qwen, nil])
    }
  }
}
