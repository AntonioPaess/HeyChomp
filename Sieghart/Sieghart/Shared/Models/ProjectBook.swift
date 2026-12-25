import Foundation

/// O traço que diferencia um bot da família: corpo e olhos são sempre os mesmos.
struct BotLook: Codable, Equatable, Sendable {
    enum Trait: String, Codable, CaseIterable, Sendable { case glasses, phones, cap, tie, pencil, sprout
        func title(_ en: Bool) -> String {
            switch self {
            case .glasses: en ? "Glasses" : "Óculos"
            case .phones: en ? "Headphones" : "Fone"
            case .cap: en ? "Cap" : "Boné"
            case .tie: en ? "Tie" : "Gravata"
            case .pencil: en ? "Pencil" : "Lápis"
            case .sprout: en ? "Sprout" : "Broto"
            }
        }
    }
    enum Paint: String, Codable, CaseIterable, Sendable { case blue, coral, gold, pink, teal
        func title(_ en: Bool) -> String {
            switch self {
            case .blue: en ? "Blue" : "Azul"
            case .coral: "Coral"
            case .gold: en ? "Gold" : "Dourado"
            case .pink: en ? "Pink" : "Rosa"
            case .teal: en ? "Teal" : "Verde-água"
            }
        }
    }
    var trait: Trait = .glasses
    var paint: Paint = .blue
}

enum BotJob: String, Codable, CaseIterable, Sendable {
    case developer, architecture, product, design, content, research
    func title(_ en: Bool) -> String {
        switch self {
        case .developer: en ? "Developer" : "Desenvolvedor"
        case .architecture: en ? "Architecture" : "Arquitetura"
        case .product: en ? "Product" : "Produto"
        case .design: "Design"
        case .content: en ? "Content" : "Conteúdo"
        case .research: en ? "Research" : "Pesquisa"
        }
    }
    /// O traço sugerido pela função; a pessoa pode trocar.
    var trait: BotLook.Trait {
        switch self { case .developer: .glasses; case .architecture: .cap; case .product: .tie; case .design: .pencil; case .content: .phones; case .research: .sprout }
    }
}

struct ProjectBot: Identifiable, Codable, Equatable, Sendable {
    var id = UUID().uuidString
    var name = ""
    var job = BotJob.developer
    var look = BotLook()
    /// O que ele faz, nas palavras da pessoa. Vira a instrução do bot.
    var brief = ""
    /// `nil` é o Automático.
    var model: ModelRef?
    var access = AccessLevel.askAlways
}

struct Project: Identifiable, Codable, Equatable, Sendable {
    struct Entry: Identifiable, Codable, Equatable, Sendable { var id = UUID().uuidString; var date: Date; var bot: String?; var text: String }
    var id = UUID().uuidString
    var name = ""
    var about = ""
    var folder: String?
    var bots: [ProjectBot] = []
    /// O acesso com que cada bot novo começa.
    var access = AccessLevel.askAlways
    var monthlyLimit: Decimal?
    var entries: [Entry] = []
}

/// Uma fala dentro de um grupo.
struct GroupMessage: Identifiable, Codable, Equatable, Sendable {
    enum Author: Codable, Equatable, Hashable, Sendable { case you, team(LocalChatPersona), bot(String) }
    enum Kind: Codable, Equatable, Sendable { case said, passed(to: Author), summary, failed }
    var id = UUID().uuidString
    var author: Author
    var text: String
    var date: Date
    var kind = Kind.said
    var attachments: [ChatAttachment]? = nil
}

struct ProjectBook: Codable, Equatable, Sendable {
    /// O grupo da equipe fixa.
    static let board = "diretoria"
    var projects: [Project] = []
    /// Por grupo: `board` ou o id do projeto.
    var messages: [String: [GroupMessage]] = [:]
}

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
