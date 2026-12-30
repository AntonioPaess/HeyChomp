import SwiftUI

/// O que está acontecendo agora, dito de mais de um jeito. O começo é sempre o passo de verdade;
/// as outras formas dizem o mesmo passo e só entram quando ele demora. No iPhone o passo chega do Mac
/// já escrito, então a frase sai dele.
nonisolated enum WorkPhrase {
    static let interval = 5.0
    private static let all: [(String, [String])] = [
        ("pensando", ["mastigando a ideia", "juntando as peças", "quase no ponto"]),
        ("thinking", ["chewing on it", "putting the pieces together", "nearly there"]),
        ("pesquisando", ["indo atrás disso", "conferindo o que achei"]),
        ("looking it up", ["chasing it down", "checking what I found"]),
        ("mexendo em arquivos", ["com a mão nos arquivos", "um arquivo de cada vez"]),
        ("working on files", ["hands on the files", "one file at a time"]),
        ("executando", ["pondo a mão na massa", "ainda rodando"]),
        ("getting it done", ["on the tools", "still running"]),
        ("desenhando", ["passando a caneta", "acertando o traço"]),
        ("drawing", ["pen on paper", "fixing the lines"]),
        ("escrevendo a resposta", ["escolhendo as palavras", "passando a limpo"]),
        ("writing the answer", ["picking the words", "tidying it up"]),
    ]

    static func text(_ step: String, after seconds: Double) -> String {
        guard let more = all.first(where: { $0.0 == step })?.1 else { return step }
        let ways = [step] + more
        return ways[Int(max(0, seconds) / interval) % ways.count]
    }
}

/// A frase com uma luz que passa por ela. Com Reduzir Movimento ela só troca.
struct WorkPhraseText: View {
    let step: String, since: Date
    var prefix = "", showsTime = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: since, by: 1)) { context in
            let seconds = max(0, context.date.timeIntervalSince(since))
            let words = Text(verbatim: prefix + WorkPhrase.text(step, after: seconds) + (showsTime ? " · " + Self.span(Int(seconds)) : ""))
            words.monospacedDigit().foregroundStyle(Color.primary.opacity(0.6))
                .overlay { if !reduceMotion { Shine().mask(words.monospacedDigit()) } }
                .contentTransition(.opacity).animation(.easeInOut(duration: 0.35), value: WorkPhrase.text(step, after: seconds))
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(prefix + step)
    }

    static func span(_ seconds: Int) -> String { 
        if seconds < 60 { return "\(seconds) s" }
        let rest = seconds < 3600 ? (seconds % 60, "s") : (seconds % 3600 / 60, "min")
        return (seconds < 3600 ? "\(seconds / 60) min" : "\(seconds / 3600) h") + (rest.0 == 0 ? "" : " \(rest.0) \(rest.1)")
    }
}

private struct Shine: View {
    @State private var passed = false
    var body: some View {
        GeometryReader { space in
            LinearGradient(colors: [Color.primary.opacity(0), .primary, Color.primary.opacity(0)], startPoint: .leading, endPoint: .trailing)
                .frame(width: 60).offset(x: passed ? space.size.width : -60)
        }
        .onAppear { withAnimation(.linear(duration: 2.2).repeatForever(autoreverses: false)) { passed = true } }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
