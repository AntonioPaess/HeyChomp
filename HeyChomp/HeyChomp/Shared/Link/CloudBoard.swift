import Foundation

/// O que o Mac conta de si para o iPhone mostrar. Só ele escreve. Pedido feito à Rita, ou que possa ter usado
/// a saúde, vai sem o texto.
struct CloudBoard: Codable, Equatable, Sendable {
    /// Um trabalho em andamento ou um repasse. `who` é o nome do agente ("ada") ou o id do bot.
    struct Row: Codable, Equatable, Sendable, Identifiable {
        var id: String
        var who: String
        var name: String
        var text: String?
        var date: Date?
        /// Quem passou, em um repasse.
        var from: String?
        var failed: Bool?
    }
    struct Routine: Codable, Equatable, Sendable, Identifiable { var id: String; var title: String; var hour: Int; var minute: Int; var on: Bool }
    /// Quantos pedidos cada um atendeu nos últimos sete dias, e quanto custou.
    struct Share: Codable, Equatable, Sendable, Identifiable { var id: String; var name: String; var answers: Int; var failed: Int; var cost: String? }
    struct Bot: Codable, Equatable, Sendable, Identifiable {
        var id: String
        var access: String
        var folder: String?
        var notes: Int
        var week: Share
        var jobs: [Row]
    }
    struct Pull: Codable, Equatable, Sendable, Identifiable {
        var repository: String
        var number: Int
        var title: String
        var url: String
        var draft: Bool
        /// Como o GitHub escreve: SUCCESS, FAILURE, PENDING…
        var ci: String
        var review: String
        /// Espera a revisão da pessoa.
        var asksMe: Bool
        var author: String?
        var added: Int?
        var removed: Int?
        var files: Int?
        var branch: String?
        var base: String?
        var about: String?
        var updatedAt: Date?
        var id: String { "\(repository)#\(number)" }
    }

    var mac: String
    var date: Date
    var awake: Bool
    var asked: Int
    var handed: Int
    /// Tarefas concluídas por dia, dos últimos sete até hoje.
    var delivered: [Int]
    var running: [Row]
    var latest: [Row]
    var routines: [Routine]
    var people: [Share]
    var bots: [Bot]
    /// Ausente quando a Ada não está no GitHub.
    var pulls: [Pull]?
    var usage: MacUsage?
    var vault: Vault?

    /// O que o Cofre do Mac mostra e pode sair de lá: contas, alcances e acessos. Senha e documento não entram
    /// aqui, nem o nome deles.
    struct Vault: Codable, Equatable, Sendable {
        struct Account: Codable, Equatable, Sendable, Identifiable { var id: String; var detail: String?; var who: String? }
        /// `id` é "money", "health", "calendar", "github" ou "screen". Quem lê direto e quem pede antes.
        struct Reach: Codable, Equatable, Sendable, Identifiable { var id: String; var who: [String]; var asks: [String] }
        struct Access: Codable, Equatable, Sendable, Identifiable {
            var id: String
            var who: String
            var name: String
            var text: String?
            var date: Date
            /// "person", "standing" ou "denied".
            var answer: String
        }
        var accounts: [Account]
        var reaches: [Reach]
        var accesses: [Access]
        var today: Int
    }

    /// Mudou de verdade, e não só a hora.
    func says(sameAs other: CloudBoard?) -> Bool {
        guard var other else { return false }
        other.date = date
        if let mine = usage { other.usage?.updatedAt = mine.updatedAt; other.usage?.readAt = mine.readAt }
        return self == other
    }
    /// O que a pessoa nota na hora; o resto pode esperar alguns minutos.
    func isUrgent(after other: CloudBoard?) -> Bool { other?.running != running || other?.awake != awake || other?.routines != routines }
}
