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
    /// Um cartão que a IA preencheu.
    case board(LessonBoard)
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

/// Uma mordida: em que ponto da frase, e onde na gaveta (de 0 a 1).
struct LessonBite: Sendable, Equatable { let line: Int, at: Double, x: Double, y: Double }

struct Lesson: Sendable, Equatable {
    let title: LessonPair
    var owner: LocalChatPersona = .sig
    let lines: [LessonLine]
    let parts: [LessonPart]
    /// O que cada um grita ao ser sugado.
    var shouts: [LessonLine] = []
    /// A frase em que o buraco negro escapa do cartão. Sem ela, a aula só termina.
    var escape: Int?
    /// As mordidas do Chomp no cartão. Vazio em toda aula séria.
    var bites: [LessonBite] = []

    /// O respiro antes da voz: a gaveta entrando, ou o balão aparecendo.
    /// No fim, o Chomp só fala depois de cair e pousar.
    func lead(_ i: Int) -> Double {
        guard let escape else { return i == 0 ? 0.45 : 0.1 }
        return i == 0 ? 0.45 : i == escape + 1 ? 0.35 : i == lines.count - 1 && i > escape ? 1.5 : 0.1
    }

    /// Com voz (`spoken`, em segundos por frase), a gravação manda no ritmo. Sem voz, 2,6 palavras por segundo.
    /// No final, cada frase dura pelo menos o que a animação precisa.
    func beats(_ english: Bool, spoken: [Double] = []) -> [LessonBeat] {
        var start = 0.0
        return lines.enumerated().map { i, line in
            let words = line.text(english).split(whereSeparator: \.isWhitespace).count, silent = Double(words) / 2.6 + 1.5 + line.extra
            var duration = silent
            if spoken.indices.contains(i), spoken[i] > 0 {
                let voiced = lead(i) + spoken[i] + 0.5 + line.extra
                duration = escape.map { i > $0 } == true ? max(silent, voiced) : max(3, voiced)
            }
            let beat = LessonBeat(start: start, duration: duration)
            start = beat.end
            return beat
        }
    }

    /// Com Reduzir Movimento a aula para antes do final que suga a tela.
    func calm() -> Lesson {
        if let first = bites.first { return Lesson(title: title, owner: owner, lines: Array(lines.prefix(first.line)), parts: parts.filter { $0.line < first.line }) }
        guard let escape else { return self }
        return Lesson(title: title, owner: owner, lines: Array(lines.prefix(escape)), parts: parts.filter { $0.line < escape }, escape: nil)
    }

    /// Se a pergunta da pessoa é a desta aula, dita ou escrita.
    func answers(_ question: String) -> Bool {
        let text = question.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
        return text.range(of: #"\b(buracos? negros?|black ?holes?)\b"#, options: .regularExpression) != nil
    }

    static let blackHole = Lesson(
        title: LessonPair(pt: "Como funcionam os buracos negros?", en: "How do black holes work?"),
        lines: [
            LessonLine(pt: "É muita massa num ponto minúsculo. O espaço em volta afunda.", en: "It's a huge mass in a tiny point. The space around it sinks."),
            LessonLine(pt: "A luz que chega perto demais cai junto. Essa borda é o horizonte de eventos.", en: "Light that gets too close falls in too. That edge is the event horizon.", extra: 0.6),
            LessonLine(pt: "É como a queda de uma cachoeira: passou da beira, não volta.", en: "It's like a waterfall: once you're over the edge, there's no way back."),
            LessonLine(pt: "Em volta fica um disco de gás, tão quente que brilha.", en: "Around it there's a disk of gas, so hot that it glows."),
            LessonLine(pt: "Mas calma, isso aqui é só um desenho. Ele não puxa nada.", en: "But relax, this is only a drawing. It can't pull anything.", extra: 0.6),
            LessonLine(speaker: .rita, pt: "Chomp, fecha isso.", en: "Chomp, close that.", extra: 0.2),
            LessonLine(speaker: .gantt, pt: "Isso não estava na agenda!", en: "This was not on the calendar!", extra: 2.6),
            LessonLine(pt: "Ih.", en: "Uh-oh.", extra: 1.3),
            LessonLine(pt: "Pronto, tudo no lugar. Ninguém conta pra Elinor.", en: "There, everything's back in place. Nobody tell Elinor.", extra: 2.4),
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
        shouts: [
            LessonLine(speaker: .rita, pt: "Aaaaaaaah!", en: "Aaaaaaaah!"),
            LessonLine(speaker: .ada, pt: "Eu não salvei!", en: "I didn't save!"),
            LessonLine(speaker: .elinor, pt: "Meu cofrinho!", en: "My savings!"),
            LessonLine(speaker: .toni, pt: "Uhuuuuuul!", en: "Woohoooooo!"),
            LessonLine(speaker: .gantt, pt: "Nãããããão!", en: "Noooooooo!"),
            LessonLine(pt: "Eitaaaaaa!", en: "Whoaaaaaa!"),
        ],
        escape: 4
    )
}
