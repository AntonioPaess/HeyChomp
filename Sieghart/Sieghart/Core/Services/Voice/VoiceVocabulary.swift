import Foundation

/// Um nome que o reconhecedor troca quando esta pessoa fala. Só texto; o áudio nunca é guardado.
struct VoiceCorrection: Codable, Equatable, Sendable {
    var heard: String
    var right: String
    /// Falso quando o que foi ouvido é uma palavra comum ("data" no lugar de "Ada"):
    /// aí só vale quando a pessoa está chamando alguém, nunca no meio de uma frase.
    var always: Bool
}

/// O que o app aprendeu na etapa de voz. Fica neste Mac, aparece na tela e pode ser esquecido.
enum VoiceVocabulary {
    static let key = "companion.voiceWords"
    static let team = ["Chomp", "Rita", "Ada", "Gantt", "Elinor", "Toni"]

    static func load(_ defaults: UserDefaults = .standard) -> [VoiceCorrection] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([VoiceCorrection].self, from: $0) } ?? []
    }
    static func save(_ words: [VoiceCorrection], _ defaults: UserDefaults = .standard) {
        if words.isEmpty { defaults.removeObject(forKey: key) } else if let data = try? JSONEncoder().encode(words) { defaults.set(data, forKey: key) }
    }

    static func fix(_ text: String, _ words: [VoiceCorrection] = load()) -> String {
        words.sorted { $0.heard.count > $1.heard.count }.reduce(text) { text, word in
            let heard = word.heard.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"\s+"#)
            guard !heard.isEmpty else { return text }
            let right = NSRegularExpression.escapedTemplate(for: word.right)
            func swap(_ text: String, _ pattern: String, _ with: String) -> String { text.replacingOccurrences(of: pattern, with: with, options: [.regularExpression, .caseInsensitive]) }
            if word.always { return swap(text, #"(?<![\p{L}\p{N}])"# + heard + #"(?![\p{L}\p{N}])"#, right) }
            let greeted = swap(text, #"(?<![\p{L}\p{N}])(ei|oi|olá|hey|hi|ok)([ ,]+)"# + heard + #"(?![\p{L}\p{N}])"#, "$1$2" + right)
            return swap(greeted, #"(^|[.!?]\s+)"# + heard + #"(?=\s*,)"#, "$1" + right)
        }
    }

    /// Três frases curtas com os nomes da equipe e o da pessoa. Entre dois nomes há sempre
    /// palavras comuns: é por elas que se descobre o que foi ouvido no lugar de cada nome.
    static func phrases(name: String, en: Bool) -> [VoicePhrase] {
        let name = AboutPerson.clean(name).split(separator: " ").first.map(String.init) ?? ""
        let me = name.isEmpty ? [] : [name]
        return en ? [
            VoicePhrase(text: "Hey Chomp, " + (name.isEmpty ? "let's get started today." : "this is \(name). Let's get started."), names: ["Chomp"] + me),
            VoicePhrase(text: "Rita, please tell Ada that I will work out tomorrow.", names: ["Rita", "Ada"]),
            VoicePhrase(text: "Toni, talk to Elinor first and then call Gantt for the meeting.", names: ["Toni", "Elinor", "Gantt"]),
        ] : [
            VoicePhrase(text: "Ei Chomp, " + (name.isEmpty ? "vamos começar o dia." : "quem fala é \(name). Vamos começar."), names: ["Chomp"] + me),
            VoicePhrase(text: "Rita, avisa a Ada que eu vou treinar amanhã.", names: ["Rita", "Ada"]),
            VoicePhrase(text: "Toni, fala com a Elinor primeiro e depois chama o Gantt para a reunião.", names: ["Toni", "Elinor", "Gantt"]),
        ]
    }
}

/// Uma frase para ler em voz alta, comparada palavra por palavra com o que o reconhecedor entendeu.
struct VoicePhrase: Equatable, Sendable {
    struct Word: Equatable, Sendable { var text: String; var folded: String }
    let text: String
    let names: [String]

    static func words(_ text: String) -> [Word] {
        text.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.map { Word(text: $0, folded: fold($0)) }
    }
    static func fold(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")) }

    /// Pares (palavra da frase, palavra ouvida) iguais, na ordem.
    func matches(_ heard: String) -> [(said: Int, heard: Int)] {
        let a = Self.words(text), b = Self.words(heard)
        guard !a.isEmpty, !b.isEmpty else { return [] }
        var best = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in a.indices.reversed() { for j in b.indices.reversed() {
            best[i][j] = a[i].folded == b[j].folded ? best[i + 1][j + 1] + 1 : max(best[i + 1][j], best[i][j + 1])
        } }
        var pairs: [(said: Int, heard: Int)] = [], i = 0, j = 0
        while i < a.count, j < b.count {
            if a[i].folded == b[j].folded { pairs.append((i, j)); i += 1; j += 1 }
            else if best[i + 1][j] >= best[i][j + 1] { i += 1 } else { j += 1 }
        }
        return pairs
    }
    private var nameSet: Set<String> { Set(names.map(Self.fold)) }

    /// A pessoa leu a frase? Nomes trocados não contam contra: é deles que se aprende.
    func accepts(_ heard: String) -> Bool {
        let words = Self.words(text), names = nameSet, hit = Set(matches(heard).map(\.said))
        let plain = words.indices.filter { !names.contains(words[$0].folded) }
        return !plain.isEmpty && Double(plain.filter(hit.contains).count) / Double(plain.count) >= 0.6
    }

    /// O que foi ouvido no lugar de cada nome. Na dúvida sobre qual palavra trocou, não aprende.
    func corrections(_ heard: String, isCommon: (String) -> Bool) -> [VoiceCorrection] {
        let said = Self.words(text), got = Self.words(heard), known = nameSet.union(VoiceVocabulary.team.map(Self.fold))
        var found: [VoiceCorrection] = [], from = (said: 0, heard: 0)
        for pair in matches(heard) + [(said.count, got.count)] {
            let missing = Array(said[from.said..<pair.said]), instead = Array(got[from.heard..<pair.heard])
            from = (pair.said + 1, pair.heard + 1)
            var swaps: [(Word, [Word])] = []
            if missing.count == 1, (1...3).contains(instead.count) { swaps = [(missing[0], instead)] }
            else if missing.count == instead.count { swaps = zip(missing, instead).map { ($0, [$1]) } }
            for (word, heard) in swaps {
                guard let right = names.first(where: { Self.fold($0) == word.folded }) else { continue }
                let form = heard.map(\.text).joined(separator: " ")
                guard form.count >= 2, !heard.contains(where: { known.contains($0.folded) }) else { continue }
                found.append(VoiceCorrection(heard: form, right: right, always: !heard.allSatisfy { isCommon($0.text) }))
            }
        }
        return found
    }
}
