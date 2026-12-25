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
        guard #available(iOS 26.0, *) else { return "As conversas usam o modelo da Apple, que precisa do iOS 26 ou mais novo." }
        switch SystemLanguageModel.default.availability {
        case .available: return nil
        case .unavailable(.appleIntelligenceNotEnabled): return "Ligue o Apple Intelligence nos Ajustes do iPhone para conversar com a equipe."
        case .unavailable(.modelNotReady): return "O iPhone ainda está baixando o modelo da Apple. Tente daqui a pouco."
        case .unavailable(.deviceNotEligible): return "Este iPhone não tem o Apple Intelligence, que é quem responde por aqui."
        case .unavailable: return "O modelo da Apple não está disponível agora."
        }
        #else
        return "As conversas precisam do iOS 26 ou mais novo."
        #endif
    }

    /// O Chomp escolhe quem responde.
    static func route(_ request: String, limit: Int) async throws -> [Agent] {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let guide = Agent.allCases.map { "\($0.rawValue): \(Self.job($0))" }.joined(separator: "\n")
            let instructions = "Você distribui pedidos entre especialistas. Escolha quem entende do assunto principal do pedido, no máximo \(limit). Use chomp só para conversa geral.\n\(guide)"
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
                return recent.isEmpty ? request : "Conversa até aqui:\n\(recent)\n\nPedido agora: \(request)"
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
        case .chomp: "conversa geral, dúvidas e o que não é de ninguém"
        case .rita: "foco, pausas, sono, treino, passos, água e hábitos de saúde"
        case .ada: "programação, código, erros, GitHub e modelos de IA"
        case .gantt: "agenda, compromissos, lembretes, tarefas e diário"
        case .elinor: "dinheiro, gastos, contas a pagar e quanto dá para gastar"
        case .toni: "ligar, mandar mensagem, achar restaurante, loja ou endereço"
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
            case .guardrailViolation, .refusal: return Failure(errorDescription: "O modelo da Apple não respondeu a este pedido. Tente escrever de outro jeito.")
            case .exceededContextWindowSize: return Failure(errorDescription: "O pedido ficou grande demais para o modelo do iPhone. Tente mais curto.")
            case .unsupportedLanguageOrLocale: return Failure(errorDescription: "O modelo da Apple ainda não responde neste idioma aqui.")
            case .rateLimited, .concurrentRequests: return Failure(errorDescription: "O modelo está ocupado. Tente de novo em instantes.")
            default: break
            }
        }
        return Failure(errorDescription: "O modelo do iPhone não conseguiu responder agora. Tente de novo.")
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
            if stored.contains(where: { $0.kind == action.kind && $0.title == action.title && $0.date == action.date }) { return "Isso já está preparado." }
            guard stored.count < 3 else { return "Limite de três ações por resposta." }
            stored.append(action)
            return "Preparado: \(action.verb), \(action.title). O app mostra o cartão e cuida da permissão. Não diga que já foi feito."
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

    static let badDate = "Data inválida ou no passado. Use aaaa-MM-dd HH:mm, ou pergunte quando."

    struct ReminderTool: Tool {
        let tray: ActionTray
        let name = "criar_lembrete"
        let description = "Prepara um lembrete com data e hora no app Lembretes."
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
        let description = "Prepara um evento no Calendário."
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
        let description = "Prepara uma tarefa ou nota no diário de hoje."
        @Generable struct Arguments { @Guide(description: "Texto da nota") var text: String }
        func call(arguments: Arguments) async throws -> String {
            tray.add(ProposedAction(agent: .gantt, kind: .journal, title: arguments.text))
        }
    }

    struct FocusTool: Tool {
        let tray: ActionTray
        let name = "comecar_foco"
        let description = "Prepara uma sessão de foco agora."
        @Generable struct Arguments { @Guide(description: "Duração em minutos", .range(5...180)) var minutes: Int }
        func call(arguments: Arguments) async throws -> String {
            tray.add(ProposedAction(agent: .rita, kind: .focus, title: "Foco de \(arguments.minutes) min", minutes: arguments.minutes))
        }
    }

    struct RepeatingTool: Tool {
        let tray: ActionTray
        let name = "lembrar_de_tempos_em_tempos"
        let description = "Prepara um aviso que se repete todo dia, como beber água a cada 2 horas."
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
        let description = "Guarda uma conta a pagar informada pela pessoa. Não paga nada."
        @Generable struct Arguments {
            @Guide(description: "Nome da conta") var title: String
            @Guide(description: "Valor em reais, como 120,50") var amount: String
            @Guide(description: "Vencimento, em aaaa-MM-dd") var due: String
            @Guide(description: "Se repete todo mês") var monthly: Bool
        }
        func call(arguments: Arguments) async throws -> String {
            guard let amount = Money.parse(arguments.amount), amount > 0 else { return "Valor inválido. Pergunte o valor." }
            guard let date = AgentTools.date(arguments.due) else { return AgentTools.badDate }
            return tray.add(ProposedAction(agent: .elinor, kind: .bill, title: arguments.title, date: date, amount: amount, repeatsMonthly: arguments.monthly))
        }
    }

    struct CallTool: Tool {
        let tray: ActionTray
        let name = "ligar"
        let description = "Prepara uma ligação para um número que a pessoa disse."
        @Generable struct Arguments {
            @Guide(description: "Para quem") var name: String
            @Guide(description: "Número dito pela pessoa, só dígitos") var phone: String
        }
        func call(arguments: Arguments) async throws -> String {
            let digits = arguments.phone.filter { $0.isNumber || $0 == "+" }
            guard digits.count >= 3 else { return "Falta o número. Pergunte." }
            return tray.add(ProposedAction(agent: .toni, kind: .call, title: arguments.name, phone: digits))
        }
    }

    struct MessageTool: Tool {
        let tray: ActionTray
        let name = "preparar_mensagem"
        let description = "Escreve uma mensagem para a pessoa enviar pelo WhatsApp."
        @Generable struct Arguments { @Guide(description: "Texto pronto da mensagem") var text: String }
        func call(arguments: Arguments) async throws -> String {
            tray.add(ProposedAction(agent: .toni, kind: .message, title: arguments.text))
        }
    }

    struct PlaceTool: Tool {
        let tray: ActionTray
        let name = "procurar_lugar"
        let description = "Prepara uma busca no app Mapas, como restaurante japonês perto."
        @Generable struct Arguments { @Guide(description: "O que procurar") var query: String }
        func call(arguments: Arguments) async throws -> String {
            tray.add(ProposedAction(agent: .toni, kind: .place, title: arguments.query))
        }
    }
}
#endif
