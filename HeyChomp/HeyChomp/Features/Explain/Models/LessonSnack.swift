import Foundation

/// A brincadeira escondida: perguntam ao Chomp se ele está com fome, e ele come o cartão.
extension Lesson {
    static func snack(_ en: Bool) -> Lesson {
        func line(_ pt: String, _ english: String, extra: Double = 0) -> LessonLine { LessonLine(pt: pt, en: english, extra: extra) }
        let excuses = en
            ? LessonBoard.points(title: "Reasons not to eat this card", ["I'm still using it", "Rita says it's bad for me", "People are watching"])
            : LessonBoard.points(title: "Motivos para eu não comer este cartão", ["Ainda estou usando", "A Rita disse que faz mal", "Tem gente olhando"])
        return Lesson(
            title: LessonPair(pt: "Chomp, tá com fome?", en: "Chomp, are you hungry?"),
            lines: [
                line("Eu? Com fome? Imagina. Estou trabalhando.", "Me? Hungry? No way. I'm working.", extra: 0.6),
                line("Só uma mordidinha.", "Just one little bite.", extra: 0.6),
                line("Tá. Mais uma. E outra.", "Okay. One more. And another.", extra: 2.2),
                LessonLine(speaker: .gantt, pt: "Eu ainda estava usando!", en: "I was still using that!"),
                line("Não conta pra Rita.", "Don't tell Rita."),
                LessonLine(speaker: .rita, pt: "Eu estou vendo, Chomp.", en: "I can see you, Chomp.", extra: 0.6),
            ],
            parts: [LessonPart(card: .board(excuses), line: 0)],
            bites: [
                .init(line: 1, at: 0.35, x: 0, y: 1), .init(line: 1, at: 0.8, x: 0.32, y: 0.95),
                .init(line: 2, at: 0.12, x: 0.62, y: 1), .init(line: 2, at: 0.26, x: 1, y: 0.9), .init(line: 2, at: 0.4, x: 0.05, y: 0.5), .init(line: 2, at: 0.54, x: 0.42, y: 0.5),
                .init(line: 2, at: 0.68, x: 0.82, y: 0.45), .init(line: 2, at: 0.8, x: 0.2, y: 0.1), .init(line: 2, at: 0.92, x: 0.75, y: 0.05),
            ])
    }

    /// Só quando a pergunta é para ele. "Estou com fome" e "a Rita está com fome" seguem o caminho normal.
    static func asksForSnack(_ heard: String) -> Bool {
        let text = heard.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return text.range(of: #"^(?:(?:ei|oi|ola|hey|hi|e ai|chomp|entao|so)[\s,.!]+)*(?:(?:voce|vc|ce|tu)\s+)?(?:ja\s+)?(?:ta|tas|esta|estas|are you|you)\s+(?:voce\s+)?(?:com (?:muita )?fome|hungry)(?:[\s,.!?]+(?:chomp|ai|hoje|agora|now|today))*$"#, options: .regularExpression) != nil
    }
}
