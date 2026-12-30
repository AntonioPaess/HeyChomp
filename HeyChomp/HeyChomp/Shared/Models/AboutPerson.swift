import Foundation

/// O que a pessoa contou de si na apresentação. Vai junto nas conversas, para a equipe responder do jeito dela.
struct AboutPerson: Equatable, Sendable {
    enum Like: String, CaseIterable, Sendable {
        case coding, gym, reading, investing, travel, cooking, videos, music
        func title(_ en: Bool) -> String {
            switch self {
            case .coding: en ? "Coding" : "Programar"
            case .gym: en ? "Working out" : "Academia"
            case .reading: en ? "Reading" : "Ler"
            case .investing: en ? "Investing" : "Investir"
            case .travel: en ? "Travelling" : "Viajar"
            case .cooking: en ? "Cooking" : "Cozinhar"
            case .videos: en ? "YouTube videos" : "Vídeos no YouTube"
            case .music: en ? "Music" : "Música"
            }
        }
    }
    enum Chore: String, CaseIterable, Sendable {
        case meetings, email, sheets, files
        func title(_ en: Bool) -> String {
            switch self {
            case .meetings: en ? "Long meetings" : "Reuniões longas"
            case .email: en ? "Answering e-mail" : "Responder e-mail"
            case .sheets: en ? "Spreadsheets" : "Planilhas"
            case .files: en ? "Tidying files" : "Organizar arquivos"
            }
        }
    }
    static let likesKey = "companion.likes", choresKey = "companion.chores", nameKey = "companion.userName"

    var name = ""
    var likes: Set<Like> = []
    var chores: Set<Chore> = []

    init() {}
    init(_ defaults: UserDefaults) {
        name = defaults.string(forKey: Self.nameKey) ?? ""
        likes = Set((defaults.stringArray(forKey: Self.likesKey) ?? []).compactMap(Like.init(rawValue:)))
        chores = Set((defaults.stringArray(forKey: Self.choresKey) ?? []).compactMap(Chore.init(rawValue:)))
    }
    func save(_ defaults: UserDefaults) {
        defaults.set(Self.clean(name), forKey: Self.nameKey)
        defaults.set(Like.allCases.filter(likes.contains).map(\.rawValue), forKey: Self.likesKey)
        defaults.set(Chore.allCases.filter(chores.contains).map(\.rawValue), forKey: Self.choresKey)
    }
    /// Uma linha só, no máximo 32 letras: o nome entra nas instruções da IA.
    static func clean(_ name: String) -> String {
        String(name.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
    }
    /// A frase que entra nas instruções; vazia quando a pessoa não contou nada.
    var instruction: String {
        var parts: [String] = []
        let name = Self.clean(name)
        if !name.isEmpty { parts.append("Chame a pessoa de \(name).") }
        if !likes.isEmpty { parts.append("Ela gosta de: \(Like.allCases.filter(likes.contains).map { $0.title(false).lowercased() }.joined(separator: ", ")).") }
        if !chores.isEmpty { parts.append("Ela quer ser poupada de: \(Chore.allCases.filter(chores.contains).map { $0.title(false).lowercased() }.joined(separator: ", ")).") }
        return parts.isEmpty ? "" : "\n" + parts.joined(separator: " ") + " Use isso só quando ajudar."
    }
}

/// Bots sugeridos na apresentação para o primeiro projeto, conforme os gostos.
struct BotSuggestion: Equatable, Sendable {
    var name: String, job: BotJob, paint: BotLook.Paint, brief: String
    /// Já vem marcado; os outros a pessoa escolhe.
    var starts = false
    /// Um bot por função. Os três que combinam com os gostos vêm primeiro e marcados.
    static func of(_ likes: Set<AboutPerson.Like>, en: Bool) -> [BotSuggestion] {
        let coding = likes.contains(.coding)
        let first: [BotJob] = coding ? [.architecture, .product, .developer]
            : likes.contains(.videos) || likes.contains(.music) ? [.content, .design, .research] : [.product, .research, .content]
        return (first + BotJob.allCases.filter { !first.contains($0) }).map { job in
            var bot = switch job {
            case .architecture: BotSuggestion(name: "CTO", job: job, paint: .blue, brief: en ? "Decides the architecture and splits the work." : "Decide a arquitetura e divide o trabalho.")
            case .developer: BotSuggestion(name: "Dev", job: job, paint: .teal, brief: en ? "Reads the code and proposes changes." : "Lê o código e propõe as mudanças.")
            case .product: coding
                ? BotSuggestion(name: "PO", job: job, paint: .coral, brief: en ? "Turns ideas into small, clear tasks." : "Transforma ideias em tarefas pequenas e claras.")
                : BotSuggestion(name: en ? "Planner" : "Planejamento", job: job, paint: .blue, brief: en ? "Splits the goal into next steps." : "Divide o objetivo em próximos passos.")
            case .design: BotSuggestion(name: "Design", job: job, paint: .pink, brief: en ? "Takes care of the look." : "Cuida do visual.")
            case .quality: BotSuggestion(name: "QA", job: job, paint: .gold, brief: en ? "Tests what was made and says what failed." : "Testa o que foi feito e diz o que falhou.")
            case .review: BotSuggestion(name: en ? "Reviewer" : "Revisor", job: job, paint: .blue, brief: en ? "Reads the change and points out real defects." : "Lê a mudança e aponta defeito de verdade.")
            case .content: BotSuggestion(name: en ? "Content" : "Conteúdo", job: job, paint: .coral, brief: en ? "Writes scripts, posts and captions." : "Escreve roteiros, posts e legendas.")
            case .research: BotSuggestion(name: en ? "Research" : "Pesquisa", job: job, paint: .teal, brief: en ? "Finds and summarises sources." : "Procura e resume fontes.")
            }
            bot.starts = first.contains(job)
            return bot
        }
    }
    func bot(access: AccessLevel) -> ProjectBot {
        ProjectBot(name: name, job: job, look: BotLook(trait: job.trait, paint: paint), brief: brief, access: access)
    }
}
