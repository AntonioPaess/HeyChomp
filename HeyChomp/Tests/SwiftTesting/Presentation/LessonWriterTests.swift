import AppKit
import SwiftUI
import Testing

@MainActor private final class TeacherHost: EngineChatHosting {
  let answers: [String]
  private(set) var instructions: [String] = []
  init(_ answers: String...) { self.answers = answers }
  var hasReadyProvider: Bool { true }
  func turn(
    _ text: String, agent: AgentRef, transcript: [TranscriptEntry], instructions: String,
    conversationID: String?, userChoice: ModelRef?
  ) async -> AsyncStream<EngineEvent> {
    self.instructions.append(instructions)
    let answer = answers[min(self.instructions.count, answers.count) - 1]
    return AsyncStream { c in c.yield(.finished(answer, .done)); c.finish() }
  }
  func respond(_ key: String, allow: Bool, always: Bool) async {}
}

@MainActor private final class Board: LessonShowing {
  private(set) var shown: [Lesson] = []
  private(set) var stops = 0
  var started: (@MainActor () -> Void)?, finished: (@MainActor (Bool) -> Void)?
  func show(_ lesson: Lesson, english: Bool, voice: SigVoiceConfiguration, started: @escaping @MainActor () -> Void, finished: @escaping @MainActor (Bool) -> Void) {
    shown.append(lesson); self.started = started; self.finished = finished
  }
  func stop() { stops += 1 }
}

extension LogicTests {
  @Suite(.timeLimit(.minutes(1))) @MainActor struct LessonWriterTests {
    static let good = """
      Aqui está: {"titulo":"Por que o sono vem","dono":"rita","frases":["O corpo junta adenosina ao longo do dia.","A cafeína ocupa o lugar dela.","Metade ainda está lá depois de umas cinco horas."],
      "pecas":[{"peca":"analogia","de":0,"o":{"itens":[["Adenosina","bateria fraca"],["Cafeína","adesivo na tela"]]}},{"peca":"passos","de":1,"o":{"itens":["Você toma","Ela chega ao cérebro","O sinal some"]}},{"peca":"numeros","de":2,"o":{"itens":[[5,"horas para cair pela metade","~","h"]]}}]}
      """

    @Test("A resposta da IA vira aula, mesmo com texto em volta do JSON")
    func parses() throws {
      let lesson = try #require(LessonWriter.parse(Self.good, question: "?"))
      #expect(lesson.owner == .rita && lesson.lines.count == 3 && lesson.parts.map(\.line) == [0, 1, 2] && lesson.escape == nil)
      #expect(lesson.lines.allSatisfy { $0.speaker == .rita && $0.pt == $0.en })
      let take = LessonTake(lines: lesson.lines.map { _ in [Float](repeating: 0.2, count: Int(LessonTake.rate * 4)) })
      let stage = LessonStage(lesson: lesson, space: LessonSpace(screen: CGSize(width: 1512, height: 982), notchWidth: 185, notchHeight: 32), english: false, spoken: take.durations), cues = stage.cues
      #expect(zip(cues.lines, cues.lines.dropFirst()).allSatisfy { $0.at + 4 < $1.at } && cues.flights.isEmpty && stage.escapes == .infinity)
      #expect(LessonSoundtrack.render(cues, take).left.count == Int(stage.length * LessonTake.rate))
      #expect(lesson.parts[2].card == .board(.figures([.init(value: 5, label: "horas para cair pela metade", prefix: "~", unit: " h")])))
    }

    @Test("Resposta sem JSON, sem frases ou sem cartão bom não vira aula", arguments: [
      "Não sei.", #"{"fora":true}"#, "{", "{}", #"{"frases":["só uma"],"pecas":[]}"#, #"{"frases":["uma","duas"],"pecas":[{"peca":"video","de":0,"o":{}}]}"#,
      #"{"frases":["uma","duas"],"pecas":[{"peca":"tempo","de":9,"o":{}}]}"#, #"{"frases":["uma","duas"],"pecas":["x",3,null]}"#,
    ])
    func refuses(_ text: String) { #expect(LessonWriter.parse(text, question: "?") == nil) }

    @Test("Cartão com conteúdo impossível cai sozinho", arguments: [
      ("lugar", #"{"nome":"X","lat":120,"lon":10}"#), ("tempo", #"{"marcos":[[1900,"a"],[1800,"b"]]}"#), ("barras", #"{"itens":[["a",-1,"x"],["b","n","y"]]}"#),
      ("curva", #"{"valor":"x","pontos":[1,1,1,1]}"#), ("compara", #"{"lados":["a"],"linhas":[]}"#), ("numeros", #"{"itens":[[true,"x"]]}"#), ("codigo", #"{"linhas":[]}"#),
      ("ideias", #"{"centro":"a","ramos":["b"]}"#), ("conta", #"{"passos":[{"t":[]}]}"#), ("pessoa", #"{"nome":""}"#),
    ])
    func bad(_ kind: String, _ content: String) throws {
      let object = try #require(try JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any])
      #expect(LessonWriter.board(kind, object) == nil)
    }

    @Test("Texto longo é cortado na palavra, e emoji, markdown e travessão somem")
    func cleans() {
      let long = String(repeating: "palavra ", count: 60)
      guard case .points(_, let items)? = LessonWriter.board("pontos", ["itens": ["**Oi** 🎉 — tudo\nbem", long]]) else { Issue.record("sem cartão"); return }
      #expect(items[0] == "Oi, tudo bem" || items[0] == "Oi , tudo bem")
      #expect(items[1].count <= 91 && items[1].hasSuffix("palavra…"))
    }

    @Test("Nome comprido diminui em vez de ser cortado")
    func fits() {
      for name in ["Alberto Santos Dumont", "Pressões sobre preços", "Revolução Francesa"] {
        #expect(LessonBrush.width(name, LessonBoards.fit(name, 206, 30, .light, least: 15), .light) <= 206)
      }
    }

    @Test("Só pergunta de entender um assunto abre aula", arguments: [
      ("Como funciona um terremoto?", true), ("Chomp, por que o céu é azul?", true), ("Por que o céu é azul?", true), ("o que é inflação", true), ("Me explica a fotossíntese", true),
      ("Quem foi Santos Dumont?", true), ("Onde fica o Butão?", true), ("How do airplanes fly?", true), ("What is recursion?", true), ("Qual a diferença entre vírus e bactéria?", true),
      ("O que tenho na agenda hoje?", false), ("Como foi meu sono?", false), ("Cria um lembrete para amanhã", false), ("O que é isso na tela?", false), ("Quanto gastei esse mês?", false),
      ("Abre o Safari", false), ("Oi tudo bem", false), ("What's on my calendar?", false), ("Como está o projeto?", false), ("Explica", false),
      ("Como foi a queda do muro de Berlim", true), ("O que foi o 8 de janeiro aqui no Brasil", true), ("Me fale sobre a primavera árabe", true), ("Me fala sobre a série Emily em Paris", true),
      ("Quem é Virgínia Fonseca", true), ("Me conta a história de Roma", true), ("Quando começou a Segunda Guerra?", true), ("Quais são os planetas?", true), ("Você sabe como nasce uma estrela?", true),
      ("Eu queria saber sobre os vikings", true), ("E por que ela caiu?", true), ("O que foi o projeto Manhattan?", true), ("Quantos ossos tem o corpo humano?", true), ("Tell me about the Roman Empire", true),
      ("Que horas são?", false), ("Quanto é 12 vezes 8?", false), ("Quem é você?", false), ("O que você consegue fazer?", false), ("Como vai você", false), ("Quanto custa um iPhone?", false),
      ("Consegue me explicar como é que aconteceu a queda da Bastilha?", true), ("Tu consegue me explicar, por favor, como é que aconteceu a queda da Bastilha?", true), ("Ei Chomp, você consegue explicar pro meu amigo como foi a queda da Bastilha", true),
      ("Beleza, agora me explica a queda da Bastilha", true), ("A queda da Bastilha, me explica como foi", true), ("Será que tu consegue me dizer por que a Bastilha caiu?", true), ("Escreve um e-mail que explica como funciona o prazo", false), ("Agora abre o Safari", false),
      ("Toca uma música", false), ("How are you?", false), ("Obrigado, Chomp", false),
    ])
    func wants(_ question: String, _ yes: Bool) { #expect(LessonWriter.wants(question) == yes) }

    /// Um exemplo de cada cartão, para medir e desenhar.
    nonisolated static let boards: [LessonBoard] = [
      .person(name: "Pelé", dates: "1940 a 2022", what: "Jogador brasileiro, três vezes campeão do mundo"),
      .timeline([.init(year: -44, fact: "Morre Júlio César"), .init(year: 476, fact: "Cai Roma"), .init(year: 1453, fact: "Cai Constantinopla")]),
      .points(title: "Efeitos", ["Aumenta o alerta", "Não substitui o sono"]), .steps(["Um", "Dois", "Três"]),
      .compare(sides: ["Vírus", "Bactéria"], rows: [["Tamanho", "muito menor", "maior"], ["Antibiótico", "não funciona", "funciona"]]),
      .figures([.init(value: 5.5, label: "horas", prefix: "~", unit: " h"), .init(value: 12_742, label: "km de diâmetro", prefix: "", unit: "")]),
      .bars([.init(name: "Terra", value: 1, written: "1"), .init(name: "Júpiter", value: 11, written: "11")]),
      .curve(from: "hoje", to: "10 anos", value: "Cresce cada vez mais", note: "juro sobre juro", [1, 1.2, 1.5, 2, 3]), .layers(["Crosta", "Manto", "Núcleo"]),
      .place(name: "Butão", what: "País entre a Índia e a China", latitude: 27.5, longitude: 90.4),
      .sum([.init(terms: [.text("x ="), .fraction("10", "2")], note: "dividir"), .init(terms: [.text("x = 5")], note: "")]),
      .code(["def f(n):", "  if n == 0: return 1", "  return n * f(n-1)"], focus: 2, output: "120"), .ideas(center: "Cidade", ["Rua", "Casa", "Praça"]),
      .likeness([["Vírus", "um pen drive"], ["Célula", "o computador"]]),
    ] + LessonBoard.Drawing.allCases.map { .drawing($0) }

    @Test("Todo cartão tem altura finita, título nas duas línguas e desenha sem deixar a faísca fugir do cartão", arguments: boards)
    func draws(_ board: LessonBoard) {
      for en in [false, true] {
        let card = LessonCard.board(board), size = CGSize(width: 332, height: LessonCards.height(card, width: 332, en: en)), r = CGRect(origin: .zero, size: size)
        #expect(size.height.isFinite && size.height > 60 && size.height < 420 && !board.title(en).isEmpty)
        for p in [0, 0.02, 0.35, 0.7, 0.99, 1] {
          let image = ImageRenderer(content: Canvas { g, _ in
            if let tip = LessonCards.draw(g, card, r, progress: p, now: 1.7, entrance: 1, en: en, escaped: false) { #expect(r.insetBy(dx: -24, dy: -24).contains(tip), "\(board) \(p) \(tip)") }
          }.frame(width: size.width, height: size.height)).cgImage
          #expect(image != nil)
        }
      }
    }

    private func coordinator(_ host: TeacherHost, _ board: Board?) -> SpatialAssistantCoordinator {
      let team = EngineChatGenerator(host: host) { _ in "equipe" }, teacher = EngineChatGenerator(host: host) { _ in "aula" }
      let engine = VoiceAnswerEngine(apple: AppleLocalChatEngine(forVoice: true), localReady: { false }, team: team, teamOn: { true }, teacher: teacher)
      let overlay = SpatialOverlayViewModel(voiceSynthesizer: SigVoiceSynthesizer(playsHardwareAudio: false), managesWindow: false)
      let coordinator = SpatialAssistantCoordinator(overlay: overlay, voiceEngine: engine, managesWindows: false)
      coordinator.lessons = board
      return coordinator
    }

    @Test("A pergunta falada abre a aula; o texto só aparece quando ela abre, e parar a conversa para a aula")
    func spoken() async throws {
      let host = TeacherHost(Self.good), board = Board(), coordinator = coordinator(host, board); defer { coordinator.cancelVoiceResponse() }
      var replies: [String] = []
      coordinator.answerVoiceQuestion("Por que o café tira o sono?") { reply, ok in replies.append(reply); #expect(ok) }
      try await PresentationWait.until { !board.shown.isEmpty }
      #expect(host.instructions == ["aula"] && replies.isEmpty && coordinator.isTeaching && coordinator.response == nil)
      board.started?()
      #expect(replies.count == 1 && replies[0].hasPrefix("O corpo junta") && coordinator.lastStatus == replies[0])
      coordinator.cancelVoiceResponse()
      #expect(board.stops == 1 && !coordinator.isTeaching)
      board.finished?(false)
      #expect(replies.count == 1)
    }

    @Test("O que a pessoa fala segurando o atalho chega até o desenho", arguments: [
      "Consegue me explicar como é que aconteceu a queda da Bastilha?", "Tu consegue me explicar, por favor, como é que aconteceu a queda da Bastilha?",
      "Beleza, agora me explica a queda da Bastilha", "A queda da Bastilha, me explica como foi",
    ])
    func fromShortcut(_ heard: String) async throws {
      let host = TeacherHost(Self.good), board = Board(), coordinator = coordinator(host, board); defer { coordinator.cancelVoiceResponse() }
      let text = VoiceAddressNormalization.request(VoiceVocabulary.fix(heard, []))
      if case .notSpatialIntent = coordinator.tryHandleVoiceCommand(text, onAsyncComplete: { _, _ in }) {
        guard case .ask(let question)? = FocusVoiceParser.parse(text) else { Issue.record("não virou pergunta"); return }
        coordinator.answerVoiceQuestion(question)
      }
      try await PresentationWait.until { !board.shown.isEmpty }
      #expect(host.instructions == ["aula"] && coordinator.isTeaching)
    }

    @Test("A brincadeira da fome abre só quando a pergunta é para o Chomp", arguments: [
      ("Chomp, tá com fome?", true), ("tá com fome", true), ("Você está com fome, Chomp?", true), ("Chomp are you hungry", true), ("Tu tá com muita fome?", true),
      ("Estou com fome", false), ("A Rita está com fome?", false), ("Por que a gente fica com fome?", false), ("Tá com fome de quê o leão?", false), ("", false),
    ])
    func hungry(_ heard: String, _ yes: Bool) { #expect(Lesson.asksForSnack(heard) == yes) }

    @Test("Ele come o cartão inteiro antes da última fala, sem chamar a IA, e com som em cada mordida")
    func snack() async throws {
      for en in [false, true] {
        let lesson = Lesson.snack(en), take = LessonTake(lines: lesson.lines.map { _ in [Float](repeating: 0.2, count: Int(LessonTake.rate * 1.5)) })
        let stage = LessonStage(lesson: lesson, space: LessonSpace(screen: CGSize(width: 1512, height: 982), notchWidth: 185, notchHeight: 32), english: en, spoken: take.durations), cues = stage.cues
        #expect(cues.bites.count == 9 && zip(cues.bites, cues.bites.dropFirst()).allSatisfy { $0.at < $1.at } && cues.bites[8].at < stage.beats[3].start)
        // A voz da Rita e a do Gantt saem do lado em que cada um está.
        #expect(cues.lines.map(\.who) == [.sig, .sig, .sig, .gantt, .sig, .rita] && cues.lines[5].side < cues.lines[3].side && cues.lines[3].side < 0.3 && cues.lines[0].side == 0)
        let mix = LessonSoundtrack.render(cues, take)
        #expect(mix.left.allSatisfy { $0.isFinite && abs($0) < 1 })
        #expect(lesson.calm().bites.isEmpty && lesson.calm().lines.count == 1)
      }
      let host = TeacherHost("x"), board = Board(), coordinator = coordinator(host, board); defer { coordinator.cancelVoiceResponse() }
      var reply = ""
      if case .handledAsync = coordinator.tryHandleVoiceCommand("Chomp, tá com fome?", onAsyncComplete: { text, _ in reply = text }) {} else { Issue.record("não abriu") }
      #expect(board.shown.count == 1 && !board.shown[0].bites.isEmpty && host.instructions.isEmpty && coordinator.isTeaching)
      board.started?(); board.finished?(true)
      #expect(!reply.isEmpty && !coordinator.isTeaching)
    }

    @Test("Se a IA não devolver uma aula, a pessoa ouve a resposta normal; pergunta sobre a vida dela nem tenta")
    func fallsBack() async throws {
      let host = TeacherHost("não consigo", "O café bloqueia o sono."), board = Board(), first = coordinator(host, board); defer { first.cancelVoiceResponse() }
      var reply = ""
      first.answerVoiceQuestion("Por que o café tira o sono?") { text, _ in reply = text }
      try await PresentationWait.until { !reply.isEmpty }
      #expect(host.instructions == ["aula", "equipe"] && board.shown.isEmpty && reply.contains("bloqueia"))
      let other = TeacherHost("Você tem uma reunião."), second = coordinator(other, board); defer { second.cancelVoiceResponse() }
      reply = ""
      second.answerVoiceQuestion("O que eu tenho na minha agenda hoje?") { text, _ in reply = text }
      try await PresentationWait.until { !reply.isEmpty }
      #expect(other.instructions == ["equipe"] && board.shown.isEmpty)
    }
  }
}
