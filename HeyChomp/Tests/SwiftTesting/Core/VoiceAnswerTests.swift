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

private final class FakeOnlineSpeech: NeuralSpeechProviding, @unchecked Sendable {
  private let lock = NSLock()
  private var _requests: [(text: String, language: String, speaker: LocalChatPersona)] = []
  var requests: [(text: String, language: String, speaker: LocalChatPersona)] {
    lock.withLock { _requests }
  }
  private func record(_ text: String, _ language: String, _ speaker: LocalChatPersona) {
    lock.withLock { _requests.append((text, language, speaker)) }
  }
  func audio(for text: String, language: String, rate: Int) async throws -> Data {
    try await audio(for: text, language: language, rate: rate, speaker: .sig)
  }
  func audio(for text: String, language: String, rate: Int, speaker: LocalChatPersona) async throws -> Data {
    record(text, language, speaker)
    return Data([1, 2, 3])
  }
}

@MainActor private final class SilentSpeechPlayer: NeuralSpeechPlaying {
  func play(_ audio: Data, volume: Float, onFinished: @escaping @MainActor () -> Void) throws { onFinished() }
  func stop() {}
}

@MainActor private final class VoiceGroupRunner: GroupTurnRunning {
  var reply = ""
  var usedModel: ModelRef?
  func confirm(_ request: ActionRequest) async -> Bool { true }
  func groupTurn(_ turn: GroupTurn, watch: @escaping @MainActor (GroupStep) -> Void) async throws -> String {
    if let usedModel { watch(.used(GroupUse(model: usedModel))) }
    return reply
  }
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
        #expect(CompanionPreferences(defaults: store.value).language == language)
      }
    }

    private func makeOnlineReadAloud() -> (aloud: ReadAloud, online: FakeOnlineSpeech, synth: SigVoiceSynthesizer) {
      let online = FakeOnlineSpeech()
      let synth = SigVoiceSynthesizer(configuration: .chomp, playsHardwareAudio: true, neuralService: online, neuralPlayer: SilentSpeechPlayer())
      return (ReadAloud(voice: { synth }), online, synth)
    }

    @Test("200B caso 2 — resposta privada do grupo continua com zero envios após trocar o modelo ou remover o bot")
    func groupPrivateBlocksAfterModelChangeOrRemoval() async throws {
      let dir = FileManager.default.temporaryDirectory.appendingPathComponent("group-voice-\(UUID())")
      defer { try? FileManager.default.removeItem(at: dir) }
      let projects = ProjectsViewModel(url: dir.appendingPathComponent("projects.json"))
      var bot = ProjectBot(name: "Privado", model: ModelRef(provider: .ollama, model: "llama3", account: nil))
      var project = Project(name: "Projeto", bots: [bot])
      projects.save(project)

      let unmarkedPrivate = GroupMessage(author: .bot(bot.id), text: "Nota privada antiga do bot.", date: .now)
      let byPrivate = GroupMessage(author: .bot(bot.id), text: "Nota com Ollama.", date: .now, stays: false, by: "Ollama (llama3)")
      projects.receive(unmarkedPrivate, in: project.id)
      projects.receive(byPrivate, in: project.id)

      // Troca o modelo do bot para um provedor externo (Codex).
      bot.model = ModelRef(provider: .codex, model: "gpt-5", account: nil)
      projects.save(bot, in: project.id, entry: nil)
      #expect(projects.project(project.id)?.bots.first?.model?.provider == .codex)

      let env = makeOnlineReadAloud(); defer { env.aloud.stop(); env.synth.stop() }
      for message in [unmarkedPrivate, byPrivate] {
        let reader = GroupConversation.reader(for: message, in: project.id, model: projects)
        #expect(reader == nil)
        if let reader { env.aloud.toggle(message.id, message.text, by: reader, en: false) }
      }

      // Remove o bot mantendo o histórico do grupo.
      projects.delete(bot, in: project.id)
      #expect(projects.project(project.id)?.bots.isEmpty == true)
      let removedReader = GroupConversation.reader(for: unmarkedPrivate, in: project.id, model: projects)
      #expect(removedReader == nil)
      if let removedReader { env.aloud.toggle(unmarkedPrivate.id, unmarkedPrivate.text, by: removedReader, en: false) }

      try? await Task.sleep(for: .milliseconds(80))
      #expect(env.online.requests.isEmpty)
    }

    @Test("200B caso 3 — saúde marcada ou antiga sem classificação segura nunca chega ao serviço online")
    func healthMarkedOrLegacyNeverGoesOnline() async throws {
      let dir = FileManager.default.temporaryDirectory.appendingPathComponent("health-voice-\(UUID())")
      defer { try? FileManager.default.removeItem(at: dir) }
      let projects = ProjectsViewModel(url: dir.appendingPathComponent("projects.json"))
      let chat = LocalChatViewModel(generator: UnavailableLocalChatEngine(), store: MemoryLocalChatStore())
      defer { chat.shutdown() }

      var markedHealth = LocalChatMessage(role: .assistant, text: "Sono de 5 horas.", date: .now)
      markedHealth.stays = true
      markedHealth.answeredBy = "Codex"
      var legacyHealth = LocalChatMessage(role: .assistant, text: "Treino antigo sem marcação.", date: .distantPast)
      legacyHealth.answeredBy = "Codex"
      let ritaChat = LocalChatConversation(persona: .rita, title: "Rita", messages: [markedHealth, legacyHealth])

      let groupMarked = GroupMessage(author: .team(.rita), text: "Saúde marcada na Diretoria.", date: .now, stays: true, by: "Codex")
      let groupLegacy = GroupMessage(author: .team(.rita), text: "Saúde antiga na Diretoria.", date: .distantPast, by: "Codex")

      let env = makeOnlineReadAloud(); defer { env.aloud.stop(); env.synth.stop() }
      for message in [markedHealth, legacyHealth] {
        let reader = LocalChatPrompt.reader(for: message, in: ritaChat, chat: chat)
        #expect(reader == nil)
        if let reader { env.aloud.toggle(message.id, message.text, by: reader, en: false) }
      }
      for message in [groupMarked, groupLegacy] {
        let reader = GroupConversation.reader(for: message, in: ProjectBook.board, model: projects)
        #expect(reader == nil)
        if let reader { env.aloud.toggle(message.id, message.text, by: reader, en: false) }
      }
      try? await Task.sleep(for: .milliseconds(80))
      #expect(env.online.requests.isEmpty)
    }

    @Test("200B caso 4 — histórico de origem incerta não gera chamada online")
    func uncertainHistoryBlocksOnline() async throws {
      let dir = FileManager.default.temporaryDirectory.appendingPathComponent("uncertain-voice-\(UUID())")
      defer { try? FileManager.default.removeItem(at: dir) }
      let projects = ProjectsViewModel(url: dir.appendingPathComponent("projects.json"))
      let chat = LocalChatViewModel(generator: UnavailableLocalChatEngine(), store: MemoryLocalChatStore())
      defer { chat.shutdown() }

      let unknownSource = LocalChatMessage(role: .assistant, text: "Resposta sem origem.", date: .now)
      var customSource = LocalChatMessage(role: .assistant, text: "Resposta de origem desconhecida.", date: .now)
      customSource.stays = false
      customSource.answeredBy = "Modelo Desconhecido"
      let conversation = LocalChatConversation(persona: .ada, title: "Ada", messages: [unknownSource, customSource])

      let groupUnknown = GroupMessage(author: .team(.ada), text: "Fala antiga da equipe.", date: .now)

      let env = makeOnlineReadAloud(); defer { env.aloud.stop(); env.synth.stop() }
      for message in [unknownSource, customSource] {
        let reader = LocalChatPrompt.reader(for: message, in: conversation, chat: chat)
        #expect(reader == nil)
        if let reader { env.aloud.toggle(message.id, message.text, by: reader, en: false) }
      }
      let groupReader = GroupConversation.reader(for: groupUnknown, in: ProjectBook.board, model: projects)
      #expect(groupReader == nil)
      if let groupReader { env.aloud.toggle(groupUnknown.id, groupUnknown.text, by: groupReader, en: false) }

      try? await Task.sleep(for: .milliseconds(80))
      #expect(env.online.requests.isEmpty)
    }

    @Test("200B caso 5 — resposta comum comprovadamente liberada com voz online chega uma vez ao serviço simulado")
    func verifiedPublicReplySpeaksOnceOnline() async throws {
      let dir = FileManager.default.temporaryDirectory.appendingPathComponent("public-voice-\(UUID())")
      defer { try? FileManager.default.removeItem(at: dir) }
      let projects = ProjectsViewModel(url: dir.appendingPathComponent("projects.json"))
      let bot = ProjectBot(name: "Dev", model: ModelRef(provider: .codex, model: "gpt-5", account: nil))
      let project = Project(name: "Projeto", bots: [bot])
      projects.save(project)

      let chat = LocalChatViewModel(generator: UnavailableLocalChatEngine(), store: MemoryLocalChatStore())
      defer { chat.shutdown() }

      var publicChatReply = LocalChatMessage(role: .assistant, text: "Resumo público do projeto.", date: .now)
      publicChatReply.stays = false
      publicChatReply.answeredBy = "Codex (GPT-5)"
      let conversation = LocalChatConversation(persona: .ada, title: "Ada", messages: [publicChatReply])

      let env1 = makeOnlineReadAloud(); defer { env1.aloud.stop(); env1.synth.stop() }
      // Chamada direta sem liberação explícita não sai para voz online.
      env1.aloud.toggle("bloqueada", "Texto sem liberação.", by: .ada, en: false)
      try? await Task.sleep(for: .milliseconds(50))
      #expect(env1.online.requests.isEmpty)

      let chatReader = LocalChatPrompt.reader(for: publicChatReply, in: conversation, chat: chat)
      #expect(chatReader == .ada)
      if let chatReader { env1.aloud.toggle(publicChatReply.id, publicChatReply.text, by: chatReader, en: false, allowsOnline: true) }
      for _ in 0..<40 where env1.online.requests.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
      #expect(env1.online.requests.count == 1)
      #expect(env1.online.requests.first?.text == "Resumo público do projeto.")

      let url = dir.appendingPathComponent("projects.json")
      let runner = VoiceGroupRunner()
      let worker = GroupWorker(
        model: projects, runner: runner, team: { $0.rawValue },
        ledger: WorkLedger(url: dir.appendingPathComponent("tasks.json")),
        desks: dir.appendingPathComponent("mesas"))
      projects.engine = worker

      let codex = ModelRef(provider: .codex, model: "gpt-5", account: nil)
      runner.reply = "Alteração pública concluída."
      runner.usedModel = codex
      #expect(projects.send("@Dev resuma o status", in: project.id))
      await worker.finish(project.id)

      let reopened = ProjectsViewModel(url: url)
      let messages = reopened.messages(project.id)
      let question = try #require(messages.first { $0.author == .you })
      let publicGroupReply = try #require(messages.last { $0.author == .bot(bot.id) })
      #expect(publicGroupReply.questionID == question.id)
      #expect(publicGroupReply.stays == false)
      #expect(publicGroupReply.by == TurnRunner.name(codex))

      let env2 = makeOnlineReadAloud(); defer { env2.aloud.stop(); env2.synth.stop() }
      let groupReader = GroupConversation.reader(for: publicGroupReply, in: project.id, model: reopened)
      #expect(groupReader == .sig)
      if let groupReader { env2.aloud.toggle(publicGroupReply.id, publicGroupReply.text, by: groupReader, en: false, allowsOnline: true) }
      for _ in 0..<40 where env2.online.requests.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
      #expect(env2.online.requests.count == 1)
      #expect(env2.online.requests.first?.text == "Alteração pública concluída.")

      // Sem modelo efetivo informado pelo motor, não infere pelo modelo atual do bot (Codex).
      runner.reply = "Resposta sem origem informada."
      runner.usedModel = nil
      #expect(projects.send("@Dev outra pergunta", in: project.id))
      await worker.finish(project.id)
      let uncertainReply = try #require(projects.messages(project.id).last { $0.author == .bot(bot.id) })
      #expect(uncertainReply.by == nil && uncertainReply.stays == nil)
      #expect(GroupConversation.reader(for: uncertainReply, in: project.id, model: projects) == nil)
    }
  }
}
