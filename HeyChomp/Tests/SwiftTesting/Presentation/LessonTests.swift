import AppKit
import SwiftUI
import Testing

extension LogicTests {
  @Suite @MainActor struct LessonTests {
    private let space = LessonSpace(screen: CGSize(width: 1512, height: 982), notchWidth: 185, notchHeight: 32)
    private func picture(_ stage: LessonStage, _ t: Double) -> NSBitmapImageRep? {
      ImageRenderer(content: Canvas { g, _ in stage.draw(g, time: t, now: t) }.frame(width: 1512, height: 982)).cgImage.map { NSBitmapImageRep(cgImage: $0) }
    }

    @Test("A aula do buraco negro dura menos de um minuto nas duas línguas e cada cartão tem a sua frase", arguments: [false, true])
    func pace(_ en: Bool) {
      let lesson = Lesson.blackHole, beats = lesson.beats(en)
      #expect(beats[beats.count - 1].end < 58 && beats.count == lesson.lines.count)
      #expect(zip(beats, beats.dropFirst()).allSatisfy { abs($0.end - $1.start) < 0.001 })
      #expect(lesson.parts.allSatisfy { lesson.lines.indices.contains($0.line) })
      #expect(lesson.lines.filter { $0.speaker != .sig }.map(\.speaker) == [.rita, .gantt], "Só os dois falam por balão")
      #expect(lesson.lines.allSatisfy { !$0.pt.contains(":") || $0.speaker == .sig }, "O balão já mostra quem fala")
    }

    /// Uma fala de mentira: um tom com a duração pedida.
    private func tone(_ seconds: Double) -> [Float] { (0..<Int(seconds * LessonTake.rate)).map { Float(sin(Double($0) * 0.08)) * 0.3 } }

    @Test("Com voz, nenhuma frase começa antes de a anterior terminar, e a trilha tem o tamanho da aula")
    func voiced() {
      let lesson = Lesson.blackHole
      var take = LessonTake(lines: lesson.lines.indices.map { tone(1.5 + Double($0 % 4) * 1.6) })
      for line in lesson.shouts { take.shouts[line.speaker] = tone(1) }
      let stage = LessonStage(lesson: lesson, space: space, english: false, spoken: take.durations), cues = stage.cues
      for (i, next) in cues.lines.dropFirst().enumerated() { #expect(cues.lines[i].at + take.durations[i] < next.at) }
      #expect(cues.flights.count == 6 && cues.landings.count == 6 && cues.flights.allSatisfy { $0.at > cues.sucks && $0.at < cues.returns })
      #expect(cues.lines.last!.at > cues.landings[0].at, "O Chomp pousa antes de falar")
      #expect(cues.flights.allSatisfy { $0.at + LessonStage.pull < cues.returns }, "Todos, e a ilha com o Chomp, somem antes da volta")
      #expect(cues.landings.allSatisfy { $0.at > cues.returns && $0.at < cues.length })
      let mix = LessonSoundtrack.render(cues, take), n = mix.left.count
      #expect(n == Int(stage.length * LessonTake.rate) && mix.right.count == n)
      #expect(mix.left.allSatisfy { $0.isFinite && abs($0) < 1 })
      func loud(_ from: Double, _ to: Double) -> Float { mix.left[Int(from * LessonTake.rate)..<Int(to * LessonTake.rate)].reduce(0) { max($0, abs($1)) } }
      #expect(loud(0, 0.4) == 0 && loud(cues.returns - 1, cues.returns - 0.2) > 0.2)
      #expect(loud(cues.returns + 0.02, cues.returns + 0.2) < 0.2, "Um respiro quando ele engole tudo")
      #expect(LessonSoundtrack.wav(mix).count == 44 + n * 4)
    }

    private actor Service: NeuralSpeechProviding {
      private(set) var asked: [LocalChatPersona] = []
      func audio(for text: String, language: String, rate: Int) async throws -> Data { throw NeuralSpeechError.noAudio }
      func audio(for text: String, language: String, rate: Int, speaker: LocalChatPersona) async throws -> Data { asked.append(speaker); throw NeuralSpeechError.noAudio }
    }
    @Test("Voz desligada em Ajustes não grava nem pede nada")
    func muted() async {
      var voice = SigVoiceConfiguration.chomp; voice.enabled = false
      let service = Service()
      #expect(await LessonVoices.record(.blackHole, english: false, voice: voice, service: service) == nil)
      #expect(await service.asked.isEmpty)
    }

    private struct Voice: NeuralSpeechProviding {
      let clip: Data
      func audio(for text: String, language: String, rate: Int) async throws -> Data { clip }
    }
    @Test("Aula sem gritos abre assim que as falas ficam prontas, sem esperar o prazo da internet")
    func noShouts() async throws {
      // Um apito de 0,2 segundo em MP3, como o serviço manda.
      let clip = try #require(Data(base64Encoded: "//MUxAACeDrAAUMAAXd3dziAYGBgbh6H//MUxAECgDrYAYsAAH+QQMKhJIGTzgAL//MUxAICwELZ4coAAj+mCEWApCKFpcFd//MUxAIC2DaIAAB2AQzomfm2Sqv6QdUA//MUxAEB4DcOgABWI0OAgwBbTpXV9Wp+//MUxAQC2DqEAAB2AVN0d4Ww1t0qAEOA//MUxAMB+DcOgABWI4cAUzUrAA4hmqAX//MUxAYCQDbB4ACeIcVmBgAOP6nkgCBO//MUxAgCaDbV4UoAAWACePIL38+QR5yo//MUxAkEUEK8AY8AAZ/QjSEvfH8CqkxB//MUxAIAAANIAcAAAE1FMy4xMDCqqqqq"))
      let from = ContinuousClock.now, take = await LessonVoices.record(.snack(false), english: false, voice: .chomp, service: Voice(clip: clip))
      #expect(take?.online == true && take?.lines.count == 6)
      #expect(ContinuousClock.now - from < .seconds(6))
    }

    @Test("A pergunta da aula é reconhecida como as pessoas falam, e outras não abrem a aula")
    func question() {
      for ask in ["Como funcionam os buracos negros?", "como funciona um buraco negro", "Me explica buraco negro", "how do black holes work", "BURACOS NEGROS"] { #expect(Lesson.blackHole.answers(ask)) }
      for ask in ["Quanto espaço livre tem no meu Mac?", "tapa o buraco da rua", "quadro negro", ""] { #expect(!Lesson.blackHole.answers(ask)) }
    }

    @Test("Na apresentação, a pergunta falada abre a aula e não vira pedido à IA; outra pergunta segue o caminho normal")
    func spokenQuestion() throws {
      let f = try PresentationFixture(); defer { f.cleanup() }
      let voice = try f.activation(); var asked: [String] = []
      voice.answersFirst = { asked.append($0); return Lesson.blackHole.answers($0) }
      voice.executeVoiceCommand("como funcionam os buracos negros")
      #expect(asked.count == 1 && !voice.isVoiceBusy && !voice.voicePresented && voice.transcript.isEmpty)
      voice.executeVoiceCommand("inicia o foco em 20 minutos")
      #expect(asked.count == 2 && f.assistant.isRunning && f.assistant.focusMinutes == 20)
    }

    @Test("Com Reduzir Movimento a aula termina antes de o buraco escapar")
    func calm() {
      let calm = Lesson.blackHole.calm()
      #expect(calm.escape == nil && calm.lines.count == 4 && calm.parts.count == 3)
      #expect(LessonStage(lesson: calm, space: space, english: false).escapes == .infinity)
    }

    @Test("A espiral sai do lugar da janela e termina dentro do buraco")
    func spiral() {
      let from = CGPoint(x: 900, y: 100), hole = CGPoint(x: 640, y: 400)
      let start = LessonStage.spiral(from: from, to: hole, 0).point, end = LessonStage.spiral(from: from, to: hole, 1).point
      #expect(hypot(start.x - from.x, start.y - from.y) < 0.01 && hypot(end.x - hole.x, end.y - hole.y) < 0.01)
    }

    @Test("Antes de sugar e depois de devolver, a mesa de verdade aparece; no meio, a foto cobre tudo")
    func covers() throws {
      let stage = LessonStage(lesson: .blackHole, space: space, english: false)
      let desk = ImageRenderer(content: Color.blue.frame(width: 1512, height: 982)).cgImage
      stage.setDesktop(desk)
      #expect(stage.tiles.count == LessonStage.columns * LessonStage.rows)
      func alpha(_ t: Double) throws -> Double { try #require(picture(stage, t)?.colorAt(x: 60, y: 500)).alphaComponent }
      #expect(try alpha(5) < 0.01)
      #expect(try alpha(stage.sucks + 0.1) > 0.99)
      #expect(try alpha(stage.length) < 0.01)
    }

    @Test("O xis da gaveta fica dentro da tela em telas pequenas e grandes", arguments: [CGSize(width: 1280, height: 800), CGSize(width: 1512, height: 982), CGSize(width: 2560, height: 1440)])
    func close(_ size: CGSize) {
      let space = LessonSpace(screen: size, notchWidth: 0, notchHeight: 0)
      #expect(CGRect(origin: .zero, size: size).contains(space.closeButton))
    }
  }
}
