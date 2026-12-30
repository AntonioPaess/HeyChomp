import Foundation

/// Quem foi chamado com @ em um texto. Nomes compostos ("@Dev Bot") valem inteiros.
enum GroupMention {
    static func called(in text: String, among names: [String]) -> [String] {
        var rest = text[...], found: [String] = []
        let longest = names.sorted { $0.count > $1.count }
        while let at = rest.firstIndex(of: "@") {
            rest = rest[rest.index(after: at)...]
            guard opens(text, at), let name = longest.first(where: { rest.range(of: $0, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil }) else { continue }
            if !found.contains(name) { found.append(name) }
        }
        return found
    }
    /// "ana@rita.com" é um endereço, não uma menção.
    private static func opens(_ text: String, _ at: String.Index) -> Bool {
        guard at > text.startIndex else { return true }
        let before = text[text.index(before: at)]
        return !before.isLetter && !before.isNumber && !"._-+".contains(before)
    }
    struct Token: Equatable { var range: NSRange; var query: String }
    /// A menção que está sendo escrita onde está o cursor, com o @ incluído no trecho.
    static func token(in text: String, caret: Int, among names: [String]) -> Token? {
        guard let cursor = Range(NSRange(location: caret, length: 0), in: text)?.lowerBound,
              let at = text[..<cursor].lastIndex(of: "@"), opens(text, at) else { return nil }
        let query = String(text[text.index(after: at)..<cursor])
        guard query.isEmpty || names.contains(where: { $0.count > query.count && matches($0, query) }) else { return nil }
        return Token(range: NSRange(at..<cursor, in: text), query: query)
    }
    /// Começo do nome ou de uma das palavras dele.
    static func matches(_ name: String, _ query: String) -> Bool {
        let options: String.CompareOptions = [.anchored, .caseInsensitive, .diacriticInsensitive]
        return query.isEmpty || name.range(of: query, options: options) != nil
            || name.split(separator: " ").contains { $0.range(of: query, options: options) != nil }
    }
}
