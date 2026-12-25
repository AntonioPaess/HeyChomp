import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Responde no próprio Watch, pelo Private Cloud Compute, quando o iPhone não está por perto.
/// Só conversa com o último resumo guardado: ações continuam no iPhone.
@MainActor
enum WatchBrain {
    static var isReady: Bool {
        #if canImport(FoundationModels)
        if #available(watchOS 27.0, *) { return CloudModel.isReady }
        #endif
        return false
    }

    static func answer(_ text: String, as agent: Agent, snapshot: TeamSnapshot, history: [WatchModel.Line], now: Date = .now) async -> WatchReply {
        #if canImport(FoundationModels)
        if #available(watchOS 27.0, *), CloudModel.isReady {
            let recent = history.filter { !$0.isFailure && $0.speaker != .rita }.suffix(8).map { "\($0.speaker?.name ?? "Pessoa"): \($0.text.prefix(400))" }.joined(separator: "\n")
            do {
                let session = CloudModel.session(instructions: instructions(for: agent, snapshot: snapshot, now: now))
                let reply = try await session.respond(to: recent.isEmpty ? text : "Conversa até aqui:\n\(recent)\n\nPedido agora: \(text)").content
                return WatchReply(text: reply.trimmingCharacters(in: .whitespacesAndNewlines), speaker: agent)
            } catch { return WatchReply(failure: CloudModel.explain(error) ?? "Não consegui responder agora. Tente de novo.") }
        }
        #endif
        return WatchReply(failure: "Não alcancei o iPhone. Deixe-o por perto e tente de novo.")
    }

    static func instructions(for agent: Agent, snapshot: TeamSnapshot, now: Date) -> String {
        var facts: [String] = []
        switch agent {
        case .gantt:
            facts = snapshot.events.filter { $0.end > now }.prefix(8).map { "\($0.start.formatted(.dateTime.weekday().day().month().hour().minute().locale(Locale(identifier: "pt_BR")))): \($0.title.prefix(60))" }
        case .rita:
            facts.append("Foco hoje: \(Clock.span(minutes: snapshot.focus.minutes(on: now, now: now))).")
            // Aqui quem responde é a nuvem da Apple, e os dados do app Saúde não vão para ela.
            facts.append("Você não recebeu sono nem passos: eles não saem do iPhone e do Watch. Se perguntarem, diga que com o iPhone por perto você responde.")
        case .elinor:
            if let value = snapshot.spentToday { facts.append("Gasto hoje: \(value).") }
            if let value = snapshot.freeUntilPayday { facts.append("Livre até o salário: \(value).") }
            if let value = snapshot.nextPayment { facts.append("Próxima conta: \(value).") }
        case .chomp, .ada, .toni: break
        }
        return """
        Você é \(agent.name), da equipe HeyChomp, respondendo no Apple Watch. O iPhone está longe.
        Agora é \(now.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute().locale(Locale(identifier: "pt_BR")))).
        Responda em português do Brasil, em até duas frases curtas. Não use travessão nem emoji.
        Use só os dados abaixo e o que a pessoa disser. Nunca invente número, compromisso ou resultado.
        Você não faz ações agora: para criar, ligar ou enviar algo, diga que precisa do iPhone por perto.
        \(facts.isEmpty ? "Você não tem dados guardados sobre isso." : "Dados do último resumo do iPhone, de \(snapshot.updatedAt.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: "pt_BR")))):\n" + facts.joined(separator: "\n"))
        """
    }
}
