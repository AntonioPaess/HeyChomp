import Foundation
import OSLog
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Quem responde no iPhone: o modelo da Apple, no Private Cloud Compute quando ele está pronto e
/// no próprio aparelho no resto. Sem nenhum, o app diz o motivo e não inventa resposta.
@MainActor
struct TeamBrain {
    struct Answer: Sendable {
        var text: String
        var actions: [ProposedAction] = []
    }

    struct Failure: LocalizedError {
        var errorDescription: String?
    }

    /// `nil` quando algum dos dois está pronto.
    static var problem: String? {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, *), CloudModel.isReady { return nil }
        #endif
        return deviceProblem
    }

    /// O modelo do aparelho responde. É o único que pode receber dados do app Saúde.
    static var answersOnDevice: Bool { deviceProblem == nil }

    private static var deviceProblem: String? {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *) else { return tr("As conversas usam o modelo da Apple, que precisa do iOS 26 ou mais novo.", "Conversations use Apple's model, which needs iOS 26 or later.") }
        switch SystemLanguageModel.default.availability {
        case .available: return nil
        case .unavailable(.appleIntelligenceNotEnabled): return tr("Ligue o Apple Intelligence nos Ajustes do iPhone para conversar com a equipe.", "Turn on Apple Intelligence in iPhone Settings to talk to the team.")
        case .unavailable(.modelNotReady): return tr("O iPhone ainda está baixando o modelo da Apple. Tente daqui a pouco.", "Your iPhone is still downloading Apple's model. Try again in a while.")
        case .unavailable(.deviceNotEligible): return tr("Este iPhone não tem o Apple Intelligence, que é quem responde por aqui.", "This iPhone doesn't have Apple Intelligence, which is what answers here.")
        case .unavailable: return tr("O modelo da Apple não está disponível agora.", "Apple's model isn't available right now.")
        }
        #else
        return tr("As conversas precisam do iOS 26 ou mais novo.", "Conversations need iOS 26 or later.")
        #endif
    }

    /// O Chomp escolhe quem responde.
    static func route(_ request: String, limit: Int) async throws -> [Agent] {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let guide = Agent.allCases.map { "\($0.rawValue): \(Self.job($0))" }.joined(separator: "\n")
            let instructions = tr("Você distribui pedidos entre especialistas. Escolha quem entende do assunto principal do pedido, no máximo \(limit). Use chomp só para conversa geral.\n\(guide)", "You route requests to specialists. Pick who knows the main subject of the request, at most \(limit). Use chomp only for general conversation.\n\(guide)")
            var session = LanguageModelSession(instructions: instructions)
            if #available(iOS 27.0, *), deviceProblem != nil, CloudModel.isReady { session = CloudModel.session(instructions: instructions) }
            do {
                let picked = try await session.respond(to: request, generating: RoutedAgents.self).content.agents.compactMap(Agent.init)
                var seen = Set<Agent>()
                let unique = picked.filter { seen.insert($0).inserted }.prefix(limit)
                return unique.isEmpty ? [.chomp] : Array(unique)
            } catch { throw explain(error) }
        }
        #endif
        throw Failure(errorDescription: problem)
    }

    static func answer(_ request: String, as speaker: String, instructions: String, history: [ChatMessage], names: (ChatMessage) -> String, tools agent: Agent?) async throws -> Answer {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            func compose(last: Int, length: Int, cloud: Bool = false) -> String {
                // As respostas da Rita podem citar sono e passos: não vão para a nuvem.
                let recent = history.filter { !cloud || $0.speaker != .agent(.rita) }.suffix(last).map { "\(names($0)): \($0.text.prefix(length))" }.joined(separator: "\n")
                return recent.isEmpty ? request : tr("Conversa até aqui:\n\(recent)\n\nPedido agora: \(request)", "Conversation so far:\n\(recent)\n\nRequest now: \(request)")
            }
            // Os dados de saúde da Rita ficam no aparelho sempre que ele consegue responder.
            if #available(iOS 27.0, *), CloudModel.isReady, agent != .rita || deviceProblem != nil {
                let tray = ActionTray()
                do {
                    let session = CloudModel.session(tools: agent.map { AgentTools.all(for: $0, tray: tray) } ?? [], instructions: instructions)
                    let text = try await session.respond(to: compose(last: 20, length: 1_500, cloud: true)).content.trimmingCharacters(in: .whitespacesAndNewlines)
                    return Answer(text: text, actions: tray.actions)
                } catch {
                    // Limite de uso, rede ou serviço fora: o modelo do aparelho assume, se puder.
                    guard CloudModel.canRetryOnDevice(error), deviceProblem == nil else { throw explain(error) }
                }
            }
            let tray = ActionTray()
            let session = LanguageModelSession(tools: agent.map { AgentTools.all(for: $0, tray: tray) } ?? [], instructions: instructions)
            // O modelo do aparelho tem pouca memória: vão só as últimas trocas, cortadas.
            let prompt = compose(last: 6, length: 280)
            do {
                let text = try await session.respond(to: prompt).content.trimmingCharacters(in: .whitespacesAndNewlines)
                return Answer(text: text, actions: tray.actions)
            } catch { throw explain(error) }
        }
        #endif
        throw Failure(errorDescription: problem)
    }

    static func job(_ agent: Agent) -> String {
        switch agent {
        case .chomp: tr("conversa geral, dúvidas e o que não é de ninguém", "general conversation, questions and anything nobody else covers")
        case .rita: tr("foco, pausas, sono, treino, passos, água e hábitos de saúde", "focus, breaks, sleep, workouts, steps, water and healthy habits")
        case .ada: tr("programação, código, erros, GitHub e modelos de IA", "programming, code, errors, GitHub and AI models")
        case .gantt: tr("agenda, compromissos, lembretes, tarefas e diário", "calendar, appointments, reminders, tasks and journal")
        case .elinor: tr("dinheiro, gastos, contas a pagar e quanto dá para gastar", "money, spending, bills and how much you can spend")
        case .toni: tr("ligar, mandar mensagem, achar restaurante, loja ou endereço", "calls, messages, finding restaurants, shops or addresses")
        }
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private static func explain(_ error: any Error) -> any Error {
        if error is CancellationError { return error }
        // Só o tipo do erro; o texto da pessoa nunca vai para o registro.
        Logger(subsystem: "com.heychomp.ios", category: "modelo").error("falhou: \(String(describing: error), privacy: .private(mask: .hash)) \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)")
        #if DEBUG
        print("modelo:", error)
        #endif
        if #available(iOS 27.0, *), let text = CloudModel.explain(error) { return Failure(errorDescription: text) }
        if let error = error as? LanguageModelSession.GenerationError {
            switch error {
            case .guardrailViolation, .refusal: return Failure(errorDescription: tr("O modelo da Apple não respondeu a este pedido. Tente escrever de outro jeito.", "Apple's model didn't answer this request. Try wording it differently."))
            case .exceededContextWindowSize: return Failure(errorDescription: tr("O pedido ficou grande demais para o modelo do iPhone. Tente mais curto.", "The request is too long for the iPhone's model. Try a shorter one."))
            case .unsupportedLanguageOrLocale: return Failure(errorDescription: tr("O modelo da Apple ainda não responde neste idioma aqui.", "Apple's model doesn't answer in this language here yet."))
            case .rateLimited, .concurrentRequests: return Failure(errorDescription: tr("O modelo está ocupado. Tente de novo em instantes.", "The model is busy. Try again in a moment."))
            default: break
            }
        }
        return Failure(errorDescription: tr("O modelo do iPhone não conseguiu responder agora. Tente de novo.", "The iPhone's model couldn't answer right now. Try again."))
    }
    #endif
}

/// Recebe as ações que o modelo pediu durante uma resposta.
final class ActionTray: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [ProposedAction] = []
    var actions: [ProposedAction] { lock.withLock { stored } }

    /// No máximo três por resposta, sem repetir.
    func add(_ action: ProposedAction) -> String {
        lock.withLock {
            if stored.contains(where: { $0.kind == action.kind && $0.title == action.title && $0.date == action.date }) { return tr("Isso já está preparado.", "That is already prepared.") }
            guard stored.count < 3 else { return tr("Limite de três ações por resposta.", "Limit of three actions per reply.") }
            stored.append(action)
            return tr("Preparado: \(action.verb), \(action.title). O app mostra o cartão e cuida da permissão. Não diga que já foi feito.", "Prepared: \(action.verb), \(action.title). The app shows the card and handles permission. Don't say it is done.")
        }
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct RoutedAgents {
    @Guide(description: "Quem responde, do mais importante para o menos", .count(1...2), .element(.anyOf(["chomp", "rita", "ada", "gantt", "elinor", "toni"])))
    var agents: [String]
}

@available(iOS 26.0, *)
enum AgentTools {
    static func all(for agent: Agent, tray: ActionTray) -> [any Tool] {
        switch agent {
        case .gantt: [ReminderTool(tray: tray), EventTool(tray: tray), JournalTool(tray: tray)]
        case .rita: [FocusTool(tray: tray), RepeatingTool(tray: tray)]
        case .elinor: [BillTool(tray: tray)]
        case .toni: [CallTool(tray: tray), MessageTool(tray: tray), PlaceTool(tray: tray)]
        case .chomp, .ada: []
        }
    }

    /// Só aceita data completa e que ainda não passou.
    static func date(_ text: String) -> Date? {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX"); format.timeZone = .current
        for pattern in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd"] {
            format.dateFormat = pattern
            if let date = format.date(from: text.trimmingCharacters(in: .whitespaces)) { return date }
        }
        return nil
    }

    static let badDate = tr("Data inválida ou no passado. Use aaaa-MM-dd HH:mm, ou pergunte quando.", "Invalid or past date. Use yyyy-MM-dd HH:mm, or ask when.")

    struct ReminderTool: Tool {
        let tray: ActionTray
        let name = "criar_lembrete"
        let description = tr("Prepara um lembrete com data e hora no app Lembretes.", "Prepares a reminder with date and time in the Reminders app.")
        @Generable struct Arguments {
            @Guide(description: "O que lembrar, curto") var title: String
            @Guide(description: "Quando, em aaaa-MM-dd HH:mm") var when: String
        }
        func call(arguments: Arguments) async throws -> String {
            guard let date = AgentTools.date(arguments.when), date > .now else { return AgentTools.badDate }
            return tray.add(ProposedAction(agent: .gantt, kind: .reminder, title: arguments.title, date: date))
        }
    }

    struct EventTool: Tool {
        let tray: ActionTray
        let name = "criar_evento"
        let description = tr("Prepara um evento no Calendário.", "Prepares an event in Calendar.")
        @Generable struct Arguments {
            @Guide(description: "Título do evento") var title: String
            @Guide(description: "Início, em aaaa-MM-dd HH:mm") var start: String
            @Guide(description: "Duração em minutos", .range(5...720)) var minutes: Int
        }
        func call(arguments: Arguments) async throws -> String {
            guard let date = AgentTools.date(arguments.start), date > .now else { return AgentTools.badDate }
            return tray.add(ProposedAction(agent: .gantt, kind: .event, title: arguments.title, date: date, minutes: arguments.minutes))
        }
    }

    struct JournalTool: Tool {
        let tray: ActionTray
        let name = "anotar_no_diario"
        let description = tr("Prepara uma tarefa ou nota no diário de hoje.", "Prepares a task or note in today's journal.")
        @Generable struct Arguments { @Guide(description: "Texto da nota") var text: String }
        func call(arguments: Arguments) async throws -> String {
            tray.add(ProposedAction(agent: .gantt, kind: .journal, title: arguments.text))
        }
    }

    struct FocusTool: Tool {
        let tray: ActionTray
        let name = "comecar_foco"
        let description = tr("Prepara uma sessão de foco agora.", "Prepares a focus session now.")
        @Generable struct Arguments { @Guide(description: "Duração em minutos", .range(5...180)) var minutes: Int }
        func call(arguments: Arguments) async throws -> String {
            tray.add(ProposedAction(agent: .rita, kind: .focus, title: tr("Foco de \(arguments.minutes) min", "\(arguments.minutes) min focus"), minutes: arguments.minutes))
        }
    }

    struct RepeatingTool: Tool {
        let tray: ActionTray
        let name = "lembrar_de_tempos_em_tempos"
        let description = tr("Prepara um aviso que se repete todo dia, como beber água a cada 2 horas.", "Prepares an alert that repeats every day, like drinking water every 2 hours.")
        @Generable struct Arguments {
            @Guide(description: "O aviso, curto, por exemplo: Beber água") var title: String
            @Guide(description: "Intervalo em minutos", .range(30...480)) var everyMinutes: Int
        }
        func call(arguments: Arguments) async throws -> String {
            tray.add(ProposedAction(agent: .rita, kind: .repeating, title: arguments.title, minutes: arguments.everyMinutes))
        }
    }

    struct BillTool: Tool {
        let tray: ActionTray
        let name = "guardar_conta"
        let description = tr("Guarda uma conta a pagar informada pela pessoa. Não paga nada.", "Saves a bill the person mentioned. Doesn't pay anything.")
        @Generable struct Arguments {
            @Guide(description: "Nome da conta") var title: String
            @Guide(description: "Valor em reais, como 120,50") var amount: String
            @Guide(description: "Vencimento, em aaaa-MM-dd") var due: String
            @Guide(description: "Se repete todo mês") var monthly: Bool
        }
        func call(arguments: Arguments) async throws -> String {
            guard let amount = Money.entered(arguments.amount), amount > 0 else { return tr("Valor inválido. Pergunte o valor.", "Invalid amount. Ask for the amount.") }
            guard let date = AgentTools.date(arguments.due) else { return AgentTools.badDate }
            return tray.add(ProposedAction(agent: .elinor, kind: .bill, title: arguments.title, date: date, amount: amount, repeatsMonthly: arguments.monthly))
        }
    }

    struct CallTool: Tool {
        let tray: ActionTray
        let name = "ligar"
        let description = tr("Prepara uma ligação para um número que a pessoa disse.", "Prepares a call to a number the person said.")
        @Generable struct Arguments {
            @Guide(description: "Para quem") var name: String
            @Guide(description: "Número dito pela pessoa, só dígitos") var phone: String
        }
        func call(arguments: Arguments) async throws -> String {
            let digits = arguments.phone.filter { $0.isNumber || $0 == "+" }
            guard digits.count >= 3 else { return tr("Falta o número. Pergunte.", "The number is missing. Ask for it.") }
            return tray.add(ProposedAction(agent: .toni, kind: .call, title: arguments.name, phone: digits))
        }
    }

    struct MessageTool: Tool {
        let tray: ActionTray
        let name = "preparar_mensagem"
        let description = tr("Escreve uma mensagem para a pessoa enviar pelo WhatsApp.", "Writes a message for the person to send on WhatsApp.")
        @Generable struct Arguments { @Guide(description: "Texto pronto da mensagem") var text: String }
        func call(arguments: Arguments) async throws -> String {
            tray.add(ProposedAction(agent: .toni, kind: .message, title: arguments.text))
        }
    }

    struct PlaceTool: Tool {
        let tray: ActionTray
        let name = "procurar_lugar"
        let description = tr("Prepara uma busca no app Mapas, como restaurante japonês perto.", "Prepares a search in the Maps app, like a Japanese restaurant nearby.")
        @Generable struct Arguments { @Guide(description: "O que procurar") var query: String }
        func call(arguments: Arguments) async throws -> String {
            tray.add(ProposedAction(agent: .toni, kind: .place, title: arguments.query))
        }
    }
}
#endif
