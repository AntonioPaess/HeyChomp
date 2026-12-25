import Foundation

/// Ação que um agente preparou. Nada sai daqui sem passar por `ActionRunner`.
struct ProposedAction: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case reminder, event, journal, focus, repeating, bill, call, message, place

        /// Abre outro app ou fala com outra pessoa: sempre pergunta, em qualquer nível.
        var leavesTheApp: Bool { self == .call || self == .message || self == .place }
    }

    enum State: Codable, Hashable, Sendable { case waiting, done, undone, denied, failed(String) }

    var id = UUID()
    var agent: Agent
    var kind: Kind
    var title: String
    var date: Date?
    var minutes: Int?
    var amount: Decimal?
    var phone: String?
    var repeatsMonthly = false
    var state: State = .waiting
    /// Identificador do que foi criado, para desfazer.
    var resultID: String?

    var verb: String {
        switch kind {
        case .reminder: "Criar lembrete"
        case .event: "Criar evento"
        case .journal: "Anotar no diário"
        case .focus: "Começar foco"
        case .repeating: "Lembrar de tempos em tempos"
        case .bill: "Guardar conta a pagar"
        case .call: "Ligar"
        case .message: "Preparar mensagem"
        case .place: "Procurar no Mapas"
        }
    }

    var detail: String {
        switch kind {
        case .reminder: date.map { "\(Clock.day($0)), \(Clock.time($0))" } ?? "sem horário"
        case .event: date.map { "\(Clock.day($0)), \(Clock.time($0)) · \(Clock.span(minutes: minutes ?? 60))" } ?? ""
        case .journal: "no diário de hoje"
        case .focus: Clock.span(minutes: minutes ?? 25)
        case .repeating: "a cada \(Clock.span(minutes: minutes ?? 120)), das 8h às 22h"
        case .bill: [amount.map { Money.text($0, cents: true) }, date.map(Clock.day), repeatsMonthly ? "todo mês" : nil].compactMap { $0 }.joined(separator: " · ")
        case .call: phone ?? ""
        case .message: "abre o WhatsApp; você escolhe para quem e toca em enviar"
        case .place: "abre o app Mapas"
        }
    }

    var doneText: String {
        switch kind {
        case .call: "Abri o telefone"
        case .message: "Abri o WhatsApp"
        case .place: "Abri o Mapas"
        default: "Feito"
        }
    }

    var canUndo: Bool { !kind.leavesTheApp && kind != .focus }
}

enum Speaker: Codable, Hashable, Sendable { case person, agent(Agent), bot(UUID), notice }

struct ChatMessage: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var speaker: Speaker
    var text: String
    var date: Date
    var actions: [ProposedAction] = []
}

struct Conversation: Codable, Identifiable, Hashable, Sendable {
    enum Kind: Codable, Hashable, Sendable { case agent(Agent), team, bot(UUID), project(UUID) }

    var kind: Kind
    var messages: [ChatMessage] = []
    var id: Kind { kind }
}

struct Bot: Codable, Identifiable, Hashable, Sendable {
    enum Trait: String, Codable, CaseIterable, Sendable { case glasses, headphones, cap, sprout, tie, pencil }

    var id = UUID()
    var name: String
    var job: String
    var color: UInt32
    var trait: Trait

    static let colors: [UInt32] = [0x2F9BE0, 0x6E5BF5, 0xE0663A, 0xD6A23A, 0xD94F8C]
}

struct Project: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var bots: [Bot] = []
}

/// Um pedido que o Chomp passou para alguém.
struct Handoff: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var agent: Agent
    var text: String
    var date: Date
}

struct JournalEntry: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case task, event, note
        var mark: String { switch self { case .task: "•"; case .event: "○"; case .note: "–" } }
        var title: String { switch self { case .task: "Tarefa"; case .event: "Evento"; case .note: "Nota" } }
    }

    enum State: String, Codable, Sendable { case open, done, migrated }

    var id = UUID()
    var kind: Kind
    var text: String
    var day: Date
    var state: State = .open
}

/// O que a pessoa contou no primeiro uso.
struct Profile: Codable, Hashable, Sendable {
    enum Autonomy: String, Codable, CaseIterable, Identifiable, Sendable {
        case always, important, act
        var id: String { rawValue }

        var title: String {
            switch self {
            case .always: "Sempre perguntar"
            case .important: "Perguntar no que importa"
            case .act: "Fazer e me contar depois"
            }
        }

        var detail: String {
            switch self {
            case .always: "antes de qualquer ação"
            case .important: "agenda, dinheiro, ligar e enviar"
            case .act: "ligar e enviar ainda pedem Permitir"
            }
        }

        func asks(for kind: ProposedAction.Kind) -> Bool {
            switch self {
            case .always: true
            case .important: kind.leavesTheApp || kind == .bill || kind == .event
            case .act: kind.leavesTheApp
            }
        }
    }

    var name = ""
    var likes: [String] = []
    var dislikes: [String] = []
    var autonomy = Autonomy.important
    var finishedOnboarding = false
    var sleepGoalMinutes = 480
    var stepGoal = 8000
    var standReminders = false
    var eventAlerts = false
    var morningSummary = false
}

/// Tudo o que o app guarda além das finanças e do foco.
struct TeamArchive: Codable, Sendable {
    var profile = Profile()
    var conversations: [Conversation] = []
    var projects: [Project] = []
    var journal: [JournalEntry] = []
    var handoffs: [Handoff] = []
    /// Pedidos feitos ao Toni que viraram ação.
    var stands: [Date] = []
}
