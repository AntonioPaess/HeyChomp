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
      #expect(lesson.length(en) < 60 && beats.count == lesson.lines.count)
      #expect(zip(beats, beats.dropFirst()).allSatisfy { abs($0.end - $1.start) < 0.001 })
      #expect(lesson.parts.allSatisfy { lesson.lines.indices.contains($0.line) })
      #expect(lesson.lines.filter { $0.speaker != .sig }.map(\.speaker) == [.rita, .gantt], "Só os dois falam por balão")
      #expect(lesson.lines.allSatisfy { !$0.pt.contains(":") || $0.speaker == .sig }, "O balão já mostra quem fala")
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
