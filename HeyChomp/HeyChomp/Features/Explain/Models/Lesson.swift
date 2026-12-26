import Foundation

/// Uma frase da aula. Quem não é o dono do assunto fala por um balão, de onde está.
struct LessonLine: Sendable, Equatable {
    var speaker: LocalChatPersona = .sig
    let pt: String
    let en: String
    /// Tempo a mais, para o desenho terminar antes da próxima frase.
    var extra: Double = 0
    func text(_ english: Bool) -> String { english ? en : pt }
}

struct LessonPair: Sendable, Equatable {
    let pt: String, en: String
    func text(_ english: Bool) -> String { english ? en : pt }
}

/// Os cartões que a aula sabe desenhar. Quem escreve a aula só preenche o conteúdo.
enum LessonCard: Sendable, Equatable {
    case curvedSpace
    case analogy([[LessonPair]])
    case lightDisk
}

/// Um cartão entra junto com a frase `line` e leva `span` frases para se desenhar.
struct LessonPart: Sendable, Equatable {
    let card: LessonCard
    let line: Int
    var span: Double = 0.85
}

struct LessonBeat: Sendable, Equatable {
    let start: Double, duration: Double
    var end: Double { start + duration }
}

struct Lesson: Sendable, Equatable {
    let title: LessonPair
    var owner: LocalChatPersona = .sig
    let lines: [LessonLine]
    let parts: [LessonPart]
    /// A frase em que o buraco negro escapa do cartão. Sem ela, a aula só termina.
    var escape: Int?

    /// O ritmo de quem fala: 2,6 palavras por segundo, mais uma pausa.
    func beats(_ english: Bool) -> [LessonBeat] {
        var start = 0.0
        return lines.map { line in
            let words = line.text(english).split(whereSeparator: \.isWhitespace).count
            let beat = LessonBeat(start: start, duration: Double(words) / 2.6 + 1.5 + line.extra)
            start = beat.end
            return beat
        }
    }

    /// Com Reduzir Movimento a aula para antes do final que suga a tela.
    func calm() -> Lesson {
        guard let escape else { return self }
        return Lesson(title: title, owner: owner, lines: Array(lines.prefix(escape)), parts: parts.filter { $0.line < escape }, escape: nil)
    }
    func length(_ english: Bool) -> Double { (beats(english).last?.end ?? 0) + 1.2 }

    static let blackHole = Lesson(
        title: LessonPair(pt: "Me explica buraco negro", en: "Explain black holes"),
        lines: [
            LessonLine(pt: "É muita massa num ponto minúsculo. O espaço em volta afunda.", en: "It's a huge mass in a tiny point. The space around it sinks."),
            LessonLine(pt: "A luz que chega perto demais cai junto. Essa borda é o horizonte de eventos.", en: "Light that gets too close falls in too. That edge is the event horizon.", extra: 0.6),
            LessonLine(pt: "É como a queda de uma cachoeira: passou da beira, não volta.", en: "It's like a waterfall: once you're over the edge, there's no way back."),
            LessonLine(pt: "Em volta fica um disco de gás, tão quente que brilha.", en: "Around it there's a disk of gas, so hot that it glows."),
            LessonLine(pt: "Mas calma, isso aqui é só um desenho. Ele não puxa nada.", en: "But relax, this is only a drawing. It can't pull anything.", extra: 0.6),
            LessonLine(speaker: .rita, pt: "Chomp, fecha isso.", en: "Chomp, close that.", extra: 0.2),
            LessonLine(speaker: .gantt, pt: "Isso não estava na agenda!", en: "This was not on the calendar!", extra: 2.6),
            LessonLine(pt: "Ih.", en: "Uh-oh.", extra: 1.3),
            LessonLine(pt: "Pronto, tudo no lugar. Ninguém conta pra Elinor.", en: "There, everything's back in place. Nobody tell Elinor.", extra: 1.4),
        ],
        parts: [
            LessonPart(card: .curvedSpace, line: 0, span: 2.1),
            LessonPart(card: .analogy([
                [LessonPair(pt: "O rio", en: "The river"), LessonPair(pt: "o espaço em volta", en: "the space around it")],
                [LessonPair(pt: "A beira", en: "The edge"), LessonPair(pt: "o horizonte de eventos", en: "the event horizon")],
                [LessonPair(pt: "O barco", en: "The boat"), LessonPair(pt: "a luz: rema, mas não volta", en: "light: it rows, but can't return")],
            ]), line: 2),
            LessonPart(card: .lightDisk, line: 3),
        ],
        escape: 4
    )
}
