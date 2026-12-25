import Foundation
import Testing

@MainActor private final class LessonCapture: VoiceCapturing {
  var receive: (@MainActor (VoiceCaptureEvent) -> Void)?
  var starts = 0, finished = 0, open = false, denied = false
  func prepareAccess() async throws { if denied { throw VoiceCaptureFailure.microphoneAccess } }
  func start(language: String, receive: @escaping @MainActor (VoiceCaptureEvent) -> Void) throws { starts += 1; open = true; self.receive = receive }
  func finish() { finished += 1; open = false }
  func cancel() { open = false }
}

extension LogicTests {
  @Suite(.timeLimit(.minutes(1))) @MainActor struct VoiceLessonTests {
    private let common: Set<String> = ["vita", "tony", "data", "a"]

    @Test("G33.139 aprende o que foi ouvido no lugar do nome e não adivinha quando há dúvida")
    func corrections() {
      let all = VoiceVocabulary.phrases(name: "Antônio Paes", en: false), isCommon = { (word: String) in common.contains(word.lowercased()) }
      #expect(all.count == 3 && all[0].text.contains("Antônio.") && all[0].names == ["Chomp", "Antônio"])
      #expect(all[0].corrections("Ei Chump quem fala é Antonio vamos começar", isCommon: isCommon) == [.init(heard: "Chump", right: "Chomp", always: true)])
      #expect(all[1].corrections("Vita, avisa a data que eu vou treinar amanhã.", isCommon: isCommon) == [.init(heard: "Vita", right: "Rita", always: false), .init(heard: "data", right: "Ada", always: false)])
      #expect(all[2].corrections("Toni, fala com a é linor primeiro e depois chama o Gantt para a reunião", isCommon: isCommon) == [.init(heard: "é linor", right: "Elinor", always: true)])
      #expect(all[2].corrections("Tony Chamada Ogangel para a reunião.", isCommon: isCommon).isEmpty, "Um bolo de palavras não diz quem é quem")
      #expect(all[1].corrections("Ada, avisa a Rita que eu vou treinar amanhã", isCommon: isCommon).isEmpty, "Nunca troca um da equipe por outro")
      #expect(all[1].accepts("Vita avisa a data que eu vou treinar amanhã") && !all[1].accepts("bom dia para todo mundo"))
    }

    @Test("G33.140 palavra comum só vira nome quando a pessoa chama alguém")
    func fixing() {
      let words = [VoiceCorrection(heard: "data", right: "Ada", always: false), .init(heard: "Chump", right: "Chomp", always: true), .init(heard: "é linor", right: "Elinor", always: true)]
      #expect(VoiceVocabulary.fix("Oi data, qual é a data da reunião?", words) == "Oi Ada, qual é a data da reunião?")
      #expect(VoiceVocabulary.fix("Data, revisa isso. A data mudou", words) == "Ada, revisa isso. A data mudou")
      #expect(VoiceVocabulary.fix("chama o chump e a É  linor", words) == "chama o Chomp e a Elinor")
      #expect(VoiceVocabulary.fix("chumpinho", words) == "chumpinho")
      #expect(VoiceVocabulary.fix("nada muda", []) == "nada muda")
    }

    private func until(_ ready: () -> Bool) async { for _ in 0..<400 where !ready() { try? await Task.sleep(for: .milliseconds(5)) } }

    @Test("G33.141 três frases: o microfone abre em cada uma, fecha no fim, e só no final guarda")
    func lesson() async throws {
      let fixture = try TestDefaults(), capture = LessonCapture(); defer { fixture.cleanup() }
      let lesson = VoiceLesson(defaults: fixture.value, pace: .init(settle: .milliseconds(20), wait: .seconds(5), drain: .milliseconds(20), between: .milliseconds(10)), isCommon: { _, _ in false }) { capture }
      #expect(capture.starts == 0, "Nada abre sem o clique")
      lesson.begin(name: "", en: false)
      await until { lesson.phase == .listening }
      capture.receive?(.recognition(text: "outra coisa", final: true))
      #expect(lesson.phase == .unclear && !capture.open && lesson.index == 0)
      lesson.retry(); await until { lesson.phase == .listening }
      // Silêncio encerra a frase, mesmo sem o resultado final.
      capture.receive?(.recognition(text: "Ei Chump, vamos começar o dia", final: false))
      await until { lesson.index == 1 && lesson.phase == .listening }
      #expect(capture.finished == 1 && VoiceVocabulary.load(fixture.value).isEmpty)
      capture.receive?(.recognition(text: "Rita, avisa a Ada que eu vou treinar amanhã", final: true))
      await until { lesson.index == 2 && lesson.phase == .listening }
      capture.receive?(.recognition(text: "Toni, fala com a Elinor primeiro e depois chama o Gantt para a reunião", final: true))
      await until { lesson.phase == .done }
      #expect(!capture.open && lesson.learned.map(\.right) == ["Chomp"] && VoiceVocabulary.load(fixture.value) == lesson.learned)
      lesson.forget()
      #expect(VoiceVocabulary.load(fixture.value).isEmpty && lesson.phase == .intro)
      #expect(PersonalData.preferenceKeys.contains(VoiceVocabulary.key))
    }

    @Test("G33.142 sem permissão, sem fala ou saindo da etapa, o microfone fica fechado")
    func closes() async throws {
      let fixture = try TestDefaults(), capture = LessonCapture(); defer { fixture.cleanup() }
      let lesson = VoiceLesson(defaults: fixture.value, pace: .init(wait: .milliseconds(30)), isCommon: { _, _ in false }) { capture }
      capture.denied = true; lesson.begin(name: "", en: false)
      await until { if case .blocked = lesson.phase { true } else { false } }
      #expect(capture.starts == 0 && lesson.settings != nil)
      capture.denied = false; lesson.retry()
      await until { lesson.phase == .silent }
      #expect(!capture.open)
      lesson.retry(); await until { lesson.phase == .listening }
      lesson.stop()
      #expect(!capture.open && lesson.phase == .intro)
      lesson.busy = { true }; lesson.begin(name: "", en: false)
      #expect(capture.starts == 2)
    }

    @Test("G33.143 o ditado usa os nomes aprendidos")
    func dictation() async {
      let capture = LessonCapture(); var text = ""
      let dictation = DictationController(vocabulary: { [.init(heard: "Chump", right: "Chomp", always: true)] }) { capture }
      dictation.toggle("a", language: "pt-BR", read: { text }, write: { text = $0 }, fail: { _ in })
      await until { dictation.phase == .listening }
      capture.receive?(.recognition(text: "chama o Chump", final: false))
      #expect(text == "chama o Chomp" && dictation.isActive("a"))
      dictation.cancel()
    }
  }
}
