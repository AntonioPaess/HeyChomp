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
        case .reminder: tr("Criar lembrete", "Create reminder")
        case .event: tr("Criar evento", "Create event")
        case .journal: tr("Anotar no diário", "Write in the journal")
        case .focus: tr("Começar foco", "Start focus")
        case .repeating: tr("Lembrar de tempos em tempos", "Remind from time to time")
        case .bill: tr("Guardar conta a pagar", "Save a bill")
        case .call: tr("Ligar", "Call")
        case .message: tr("Preparar mensagem", "Prepare message")
        case .place: tr("Procurar no Mapas", "Search in Maps")
        }
    }

    var detail: String {
        switch kind {
        case .reminder: date.map { "\(Clock.day($0)), \(Clock.time($0))" } ?? tr("sem horário", "no time")
        case .event: date.map { "\(Clock.day($0)), \(Clock.time($0)) · \(Clock.span(minutes: minutes ?? 60))" } ?? ""
        case .journal: tr("no diário de hoje", "in today's journal")
        case .focus: Clock.span(minutes: minutes ?? 25)
        case .repeating: tr("a cada \(Clock.span(minutes: minutes ?? 120)), das 8h às 22h", "every \(Clock.span(minutes: minutes ?? 120)), from 8 AM to 10 PM")
        case .bill: [amount.map { Money.shown($0, cents: true) }, date.map(Clock.day), repeatsMonthly ? tr("todo mês", "every month") : nil].compactMap { $0 }.joined(separator: " · ")
        case .call: phone ?? ""
        case .message: tr("abre o WhatsApp; você escolhe para quem e toca em enviar", "opens WhatsApp; you choose who and tap send")
        case .place: tr("abre o app Mapas", "opens the Maps app")
        }
    }

    var doneText: String {
        switch kind {
        case .call: tr("Abri o telefone", "Opened the phone")
        case .message: tr("Abri o WhatsApp", "Opened WhatsApp")
        case .place: tr("Abri o Mapas", "Opened Maps")
        default: tr("Feito", "Done")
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
    /// Quem fez o trabalho quando o dono da conversa respondeu por ele.
    var helper: Agent?
    /// O modelo do Mac que respondeu.
    var by: String?
    /// Escrita em outro aparelho: já está no iCloud.
    var remote: Bool?
    /// A Rita falou sem receber nenhum dado do app Saúde.
    var withoutHealth: Bool?

    /// Pode citar sono e passos, que não vão para a nuvem.
    var mayHoldHealth: Bool { (speaker == .agent(.rita) || helper == .rita) && withoutHealth != true }
}

struct Conversation: Codable, Identifiable, Hashable, Sendable {
    enum Kind: Codable, Hashable, Sendable {
        /// `chat` é outra conversa com a mesma pessoa da equipe, começada no Mac.
        case agent(Agent), team, bot(UUID), project(UUID), chat(Agent, UUID)
        /// Com quem é a conversa particular.
        var agent: Agent? { switch self { case .agent(let agent), .chat(let agent, _): agent; case .team, .bot, .project: nil } }
    }

    var kind: Kind
    var messages: [ChatMessage] = []
    /// O modelo do Mac escolhido nesta conversa. Vazio usa o de cada bot.
    var model: BotModelRef?
    /// A pessoa preferiu o modelo deste iPhone.
    var staysHere: Bool?
    /// O endereço da conversa principal de cada um da equipe, igual no Mac.
    var thread: UUID?
    var id: Kind { kind }

    /// O que pode sair do iPhone. Resposta feita aqui com dados de saúde fica, com a pergunta dela e as respostas
    /// daqui que vieram depois, porque podem repetir os números.
    var shareable: [ChatMessage] {
        var result: [ChatMessage] = [], question: ChatMessage?, tainted = false
        for message in messages where message.speaker != .notice {
            if message.speaker == .person {
                if let question { result.append(question) }
                question = message.remote == true || !Errand.tellsHealth(message.text) ? message : nil
                continue
            }
            let isMine = message.remote != true && message.by == nil
            if isMine, message.mayHoldHealth { tainted = true }
            if !(isMine && tainted) { if let question { result.append(question) }; result.append(message) }
            question = nil
        }
        if let question { result.append(question) }
        return result
    }

    /// Conversas de versões anteriores: numa conversa particular só o dono fala, e JSON não é resposta.
    func repaired() -> Conversation {
        var copy = self, asksForCode = false
        for index in messages.indices {
            let message = messages[index]
            if message.speaker == .person { asksForCode = PlainReply.asksForCode(message.text); continue }
            if let owner = kind.agent, case .agent(let other) = message.speaker, other != owner {
                copy.messages[index].speaker = .agent(owner); copy.messages[index].helper = other
            }
            if !asksForCode, message.speaker != .notice, PlainReply.readable(message.text).isEmpty {
                copy.messages[index].text = message.actions.isEmpty ? tr("Não consegui fazer este pedido. Peça de novo.", "I couldn't do this request. Ask again.") : tr("Preparei assim:", "Here is what I prepared:")
            }
        }
        return copy
    }
}

struct Bot: Codable, Identifiable, Hashable, Sendable {
    typealias Trait = BotTrait

    var id = UUID()
    var name: String
    var job: String
    var color: UInt32
    var trait: Trait
    /// Ausente nos bots criados antes desta versão.
    var role: Role?
    /// A função escrita no Mac; vale no lugar da lista.
    var customRole: String?
    /// O modelo que ele usa quando trabalha no Mac. Ausente é o Automático.
    var model: BotModelRef?
    var title: String? { customRole ?? role?.title }

    /// As mesmas funções do Mac.
    enum Role: String, Codable, CaseIterable, Identifiable, Sendable {
        case developer, architecture, product, design, quality, review, content, research
        var id: Self { self }
        var title: String {
            switch self {
            case .developer: tr("Desenvolvedor", "Developer")
            case .architecture: tr("Arquitetura", "Architecture")
            case .product: tr("Produto", "Product")
            case .design: "Design"
            case .quality: tr("Qualidade", "Quality")
            case .review: tr("Revisor", "Reviewer")
            case .content: tr("Conteúdo", "Content")
            case .research: tr("Pesquisa", "Research")
            }
        }
        var trait: Trait {
            switch self { case .developer: .glasses; case .architecture: .cap; case .product: .tie; case .design: .pencil; case .quality: .sprout; case .review: .glasses; case .content, .research: .headphones }
        }
    }

    static let colors: [UInt32] = [0x2F9BE0, 0x2FB3A6, 0xE0663A, 0xD6A23A, 0xD94F8C]
}

struct Project: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var bots: [Bot] = []
    /// Ausente nos projetos criados antes desta versão.
    var about: String?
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
        var title: String { switch self { case .task: tr("Tarefa", "Task"); case .event: tr("Evento", "Event"); case .note: tr("Nota", "Note") } }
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
            case .always: tr("Sempre perguntar", "Always ask")
            case .important: tr("Perguntar no que importa", "Ask when it matters")
            case .act: tr("Fazer e me contar depois", "Do it and tell me later")
            }
        }

        var detail: String {
            switch self {
            case .always: tr("antes de qualquer ação", "before any action")
            case .important: tr("agenda, dinheiro, ligar e enviar", "calendar, money, calls and sending")
            case .act: tr("ligar e enviar ainda pedem Permitir", "calls and sending still ask you to Allow")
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
