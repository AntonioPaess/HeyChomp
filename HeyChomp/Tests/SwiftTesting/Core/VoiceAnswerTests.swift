import Foundation
import Testing

@MainActor private final class TeamHost: EngineChatHosting {
  var ready: Bool
  let events: [EngineEvent]
  private(set) var turns = 0
  init(ready: Bool, _ events: [EngineEvent]) { self.ready = ready; self.events = events }
  var hasReadyProvider: Bool { ready }
  func turn(
    _ text: String, agent: AgentRef, transcript: [TranscriptEntry], instructions: String,
    conversationID: String?, userChoice: ModelRef?
  ) async -> AsyncStream<EngineEvent> {
    turns += 1
    return AsyncStream { c in for event in events { c.yield(event) }; c.finish() }
  }
  func respond(_ key: String, allow: Bool, always: Bool) async {}
}

@MainActor private final class LocalVoice: LocalChatGenerating {
  var readiness: LocalChatReadiness { .available }
  func generate(history: [LocalChatMessage], persona: LocalChatPersona, onSnapshot: @escaping @MainActor (String) -> Void) async throws -> String { "local" }
}

extension LogicTests {
  @Suite(.timeLimit(.minutes(1))) @MainActor struct VoiceAnswerTests {
    private func engine(_ host: TeamHost, local: Bool, on: Bool = true) -> VoiceAnswerEngine {
      VoiceAnswerEngine(
        apple: AppleLocalChatEngine(forVoice: true), local: LocalVoice(), localReady: { local },
        team: EngineChatGenerator(host: host) { _ in "" }, teamOn: { on })
    }
    private let ask = [LocalChatMessage(role: .user, text: "O que a equipe faz?")]

    @Test("G33.122 sem o modelo da Apple a voz é respondida pela IA conectada, e só o texto final é falado")
    func team() async throws {
      let host = TeamHost(ready: true, [.waiting(reason: "Aguarde", until: .now), .text("A equ"), .finished("A equipe ajuda.", .done)])
      var spoken: [String] = []
      let reply = try await engine(host, local: false).generateVoice(history: ask, language: "pt-BR") { spoken.append($0) }
      #expect(reply == "A equipe ajuda." && spoken == [reply] && host.turns == 1)
    }

    @Test("G33.123 com uma IA conectada, ela responde a voz mesmo com o modelo da Apple pronto; sem ela, o modelo do Mac")
    func local() async throws {
      let host = TeamHost(ready: true, [.finished("equipe", .done)]), nobody = TeamHost(ready: false, [])
      #expect(try await engine(host, local: true).generateVoice(history: ask, language: "pt-BR") { _ in } == "equipe")
      #expect(try await engine(nobody, local: true).generateVoice(history: ask, language: "pt-BR") { _ in } == "local")
      #expect(host.turns == 1 && nobody.turns == 0)
    }

    @Test("G33.124 sem nenhuma IA, ou com o motor desligado, diz o que falta e nada é enviado", arguments: [true, false])
    func nobody(_ on: Bool) async {
      let host = TeamHost(ready: !on, [.finished("não", .done)])
      await #expect(throws: VoiceAnswerEngine.NoAI.self) {
        _ = try await engine(host, local: false, on: on).generateVoice(history: ask, language: "en-US") { _ in }
      }
      #expect(host.turns == 0)
    }

    @Test("G33.125 português do Brasil ou de Portugal abre em português; qualquer outro idioma, em inglês", arguments: [
      ("pt-BR", true), ("pt-PT", true), ("pt", true), ("pt_AO", true), ("es-ES", false), ("fr-FR", false), ("en-BR", false),
    ])
    func language(_ code: String, _ portuguese: Bool) {
      #expect(CompanionIntroductionLanguage.device([code, "pt-BR"]) == (portuguese ? .portuguese : .english))
      #expect(CompanionIntroductionLanguage.device([]) == .english)
    }

    @Test("G33.126 a apresentação usa o idioma já escolhido no app antes do idioma do aparelho")
    func saved() throws {
      let store = try TestDefaults(); defer { store.cleanup() }
      for (code, language) in [("pt_BR", CompanionIntroductionLanguage.portuguese), ("en_US", .english)] {
        store.value.set(code, forKey: "activation.voiceLanguage")
        #expect(CompanionPreferences(defaults: store.value).introductionLanguage == language)
      }
    }
  }
}
