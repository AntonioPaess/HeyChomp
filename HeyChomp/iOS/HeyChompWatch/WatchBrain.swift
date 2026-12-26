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
            let recent = history.filter { !$0.isFailure && $0.speaker != .rita && $0.helper != .rita }.suffix(8).map { "\($0.speaker?.name ?? tr("Pessoa", "Person")): \($0.text.prefix(400))" }.joined(separator: "\n")
            do {
                let session = CloudModel.session(instructions: instructions(for: agent, snapshot: snapshot, now: now))
                let reply = try await session.respond(to: recent.isEmpty ? text : tr("Conversa até aqui:\n\(recent)\n\nPedido agora: \(text)", "Conversation so far:\n\(recent)\n\nRequest now: \(text)")).content
                let clean = PlainReply.readable(reply)
                guard !clean.isEmpty else { return WatchReply(failure: tr("Não consegui responder agora. Tente de novo.", "I couldn't answer right now. Try again.")) }
                return WatchReply(text: clean, speaker: agent)
            } catch { return WatchReply(failure: CloudModel.explain(error) ?? tr("Não consegui responder agora. Tente de novo.", "I couldn't answer right now. Try again.")) }
        }
        #endif
        return WatchReply(failure: tr("Não alcancei o iPhone. Deixe-o por perto e tente de novo.", "I couldn't reach your iPhone. Keep it nearby and try again."))
    }

    static func instructions(for agent: Agent, snapshot: TeamSnapshot, now: Date) -> String {
        var facts: [String] = []
        switch agent {
        case .gantt:
            facts = snapshot.events.filter { $0.end > now }.prefix(8).map { "\($0.start.formatted(.dateTime.weekday().day().month().hour().minute().locale(AppLanguage.locale))): \($0.title.prefix(60))" }
        case .rita:
            facts.append(tr("Foco hoje: \(Clock.span(minutes: snapshot.focus.minutes(on: now, now: now))).", "Focus today: \(Clock.span(minutes: snapshot.focus.minutes(on: now, now: now)))."))
            // Aqui quem responde é a nuvem da Apple, e os dados do app Saúde não vão para ela.
            facts.append(tr("Você não recebeu sono nem passos: eles não saem do iPhone e do Watch. Se perguntarem, diga que com o iPhone por perto você responde.", "You were not given sleep or steps: they never leave the iPhone and the Watch. If asked, say you can answer with the iPhone nearby."))
        case .elinor:
            if let value = snapshot.spentToday { facts.append(tr("Gasto hoje: \(value).", "Spent today: \(value).")) }
            if let value = snapshot.freeUntilPayday { facts.append(tr("Livre até o salário: \(value).", "Free until payday: \(value).")) }
            if let value = snapshot.nextPayment { facts.append(tr("Próxima conta: \(value).", "Next bill: \(value).")) }
        case .chomp, .ada, .toni: break
        }
        if AppLanguage.english {
            return """
            You are \(agent.name), from the HeyChomp team, answering on Apple Watch. The iPhone is away.
            It is \(now.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute().locale(AppLanguage.locale))).
            Answer in English, in up to two short sentences. Don't use dashes or emoji.
            \(PlainReply.rule)
            Use only the data below and what the person says. Never make up a number, an appointment or a result.
            You can't take actions now: to create, call or send something, say the iPhone needs to be nearby.
            \(facts.isEmpty ? "You have no saved data about this." : "Data from the iPhone's last summary, from \(snapshot.updatedAt.formatted(.dateTime.day().month().hour().minute().locale(AppLanguage.locale))):\n" + facts.joined(separator: "\n"))
            """
        }
        return """
        Você é \(agent.name), da equipe HeyChomp, respondendo no Apple Watch. O iPhone está longe.
        Agora é \(now.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute().locale(AppLanguage.locale))).
        Responda em português do Brasil, em até duas frases curtas. Não use travessão nem emoji.
        \(PlainReply.rule)
        Use só os dados abaixo e o que a pessoa disser. Nunca invente número, compromisso ou resultado.
        Você não faz ações agora: para criar, ligar ou enviar algo, diga que precisa do iPhone por perto.
        \(facts.isEmpty ? "Você não tem dados guardados sobre isso." : "Dados do último resumo do iPhone, de \(snapshot.updatedAt.formatted(.dateTime.day().month().hour().minute().locale(AppLanguage.locale))):\n" + facts.joined(separator: "\n"))
        """
    }
}
