import Foundation

/// Onde um pedido é feito quando a conversa responde pelo Mac. Saúde nunca sai do iPhone.
enum Errand {
    /// `both`: a saúde é respondida aqui, e o resto vai para o Mac.
    enum Place { case here, mac, both }
    private static func plain(_ text: String) -> String { text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased() }
    /// Acima disto o pedido costuma ter mais de uma parte, e o modelo do iPhone se perde.
    private static let long = 160

    /// `chosen`: a pessoa escolheu um modelo do Mac nesta conversa. Sem escolha, o que é curto e só daqui responde na hora, aqui.
    static func place(_ raw: String, in kind: Conversation.Kind, chosen: Bool) -> Place {
        switch kind { case .bot, .project, .agent(.ada), .chat(.ada, _): return .mac; case .agent, .chat, .team: break }
        if QuickRequest.parse(raw) != nil || tellsHealth(raw) { return .here }
        let text = plain(raw)
        let researches = text.firstMatch(of: /\b(?:pesquis\w*|artigos?|estudos?|internet|noticias?|compar\w*|fontes?|cientific\w*|sites?|research|articles?|stud(?:y|ies)|news|sources?|papers?|web)\b/) != nil
        if researches { return .mac }
        let mine = text.firstMatch(of: /\b(?:eu|meus?|minhas?|dormi|andei|corri|treinei|queimei|gastei|recebi|estou|to|tenho|posso|devo|i|my|i'm|am|slept|did)\b/) != nil
        let body = mine && text.firstMatch(of: /\b(?:son[oa]|dormi\w*|passos?|andei|corri|trein\w*|prontidao|batimentos?|coracao|frequencia|calorias?|queimei|recuperacao|saude|aneis|peso|foco|sleep|slept|steps?|workouts?|readiness|heart|calories|recovery|health|rings|weight|focus)\b/) != nil
        let money = (mine || text.contains("quanto") || text.contains("how much"))
            && text.firstMatch(of: /\b(?:gast\w*|saldo|contas?|faturas?|salario|livre|extrato|parcelas?|orcamento|dinheiro|spend\w*|spent|balance|bills?|payday|budget|money|statement)\b/) != nil
        let agenda = text.firstMatch(of: /\b(?:agenda|compromissos?|eventos?|reuni(?:ao|oes)|meu\s+dia|lembretes?|minhas\s+tarefas|diario|calendar|appointments?|events?|meetings?|my\s+day|reminders?|my\s+tasks|journal)\b/) != nil
        let order = OrderText.isOrder(raw)
        let plans = agenda || (order && text.firstMatch(of: /\b(?:lembr\w*|avis\w*|marc(?:a|ar|que)|agend\w*|anot\w*|guard\w*|registr\w*|remind|alert|schedule|book)\b/) != nil)
        // Ligar, escrever para alguém, o mapa e o foco são deste aparelho.
        let device = order && text.firstMatch(of: /\b(?:alarme|lig(?:a|ar|ue)|telefon\w*|mensagem|whatsapp|perto|restaurantes?|mapas?|foco|call|text|message|nearby|near|restaurants?|maps?|focus)\b/) != nil

        let goes = chosen || raw.count > long || (money && plans)
        if body {
            guard money || plans else { return .here }
            // "Me lembra de treinar" não pede número nenhum; "como foi minha semana de treinos" pede.
            let asks = text.firstMatch(of: /\b(?:como|quant\w*|qual|quais|resumo|media|analis\w*|how|what|which|summary|average)\b/) != nil
            return asks ? .both : goes ? .mac : .here
        }
        if money || plans { return goes ? .mac : .here }
        return device ? .here : .mac
    }

    /// A pessoa conta uma medida do próprio corpo. Isso não sai do iPhone.
    static func tellsHealth(_ raw: String) -> Bool {
        let text = plain(raw)
        // "Cria um evento às 15h" tem número, mas não é medida do corpo.
        let numbers = text.split(whereSeparator: { ".?!;\n".contains($0) }).filter { $0.firstMatch(of: /\d/) != nil }
        guard !numbers.allSatisfy({ part in
            part.firstMatch(of: /\b(?:evento|lembrete|reuniao|compromisso|agenda|event|reminder|meeting|appointment)\b/) != nil
                && part.firstMatch(of: /\b(?:bpm|pressao|glicose|glicemia|batimentos?|dormi|sono|peso|febre|colesterol|saturacao|medi|deu|blood|glucose|heart|slept|sleep|weigh|weight|fever|kg)\b/) == nil
        }) else { return false }
        return text.firstMatch(of: /\d/) != nil
            && text.firstMatch(of: /\b(?:eu|meu|minha|dormi|peso|estou|to|tive|medi|deu|i|my|slept|weigh)\b/) != nil
            && text.firstMatch(of: /(?:\b(?:bpm|pressao|glicose|glicemia|batimentos?|dormi|sono|peso|febre|colesterol|saturacao|blood|glucose|heart|slept|sleep|weigh|weight|fever)\b|\d\s*kg\b)/) != nil
    }
}

/// O que a parte de saúde, respondida aqui, pode dizer enquanto o Mac faz o resto do pedido.
enum HealthReply {
    /// Sem ferramenta nenhuma, falar de agenda, de lembrete ou do que um colega disse só pode ser invenção: essas frases saem.
    static func only(_ raw: String) -> String {
        var kept = ""
        raw.enumerateSubstrings(in: raw.startIndex..., options: .bySentences) { _, _, range, _ in
            let sentence = String(raw[range]), text = sentence.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
            if text.firstMatch(of: /\b(?:ada|gantt|elinor|toni|lembretes?|eventos?|agenda\w*|calendario|compromissos?|reminders?|events?|calendar|schedul\w*|appointments?)\b/) == nil { kept += sentence }
        }
        let text = kept.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? tr("Não consegui resumir sua saúde neste pedido. Pergunte só isso, em uma frase.", "I couldn't sum up your health in this request. Ask just that, in one sentence.") : text
    }
    static func correction(_ wrong: Agent) -> String {
        tr("Isso é com a Rita, não com \([.gantt, .toni].contains(wrong) ? "o" : "a") \(wrong.name).", "That's Rita's area, not \(wrong.name)'s.")
    }
}

/// As conversas deste iPhone, iguais no Mac.
extension AppModel {
    static func talks(_ folder: String, _ store: any CloudStore) -> CloudTalks { CloudTalks(store: store, url: JSONFile<CloudBox.Memory>(folder + "conversas").url) }
    static func newThread(_ kind: Conversation.Kind) -> UUID? { if case .agent = kind { UUID() } else { nil } }

    /// O endereço da conversa, o mesmo no Mac. `nil` antes da primeira fala.
    func talk(of kind: Conversation.Kind) -> String? {
        switch kind {
        case .team: CloudLine.team
        case .project(let id): "project/" + id.uuidString
        case .bot(let id): "bot/" + id.uuidString
        case .chat(let agent, let id): "agent/\(agent.rawValue)/\(id.uuidString)"
        case .agent(let agent): conversation(kind).thread.map { "agent/\(agent.rawValue)/\($0.uuidString)" }
        }
    }
    func kind(talk: String) -> Conversation.Kind? {
        if talk == CloudLine.team { return .team }
        let parts = talk.split(separator: "/").map(String.init)
        guard parts.count >= 2, let id = UUID(uuidString: parts[parts.count - 1]) else { return nil }
        switch parts[0] {
        case "project": return project(id) == nil ? nil : .project(id)
        case "bot": return bot(id) == nil ? nil : .bot(id)
        case "agent":
            guard parts.count == 3, let agent = Agent(rawValue: parts[1]) else { return nil }
            return conversation(.agent(agent)).thread == id ? .agent(agent) : .chat(agent, id)
        default: return nil
        }
    }

    func serveTalks() {
        talks.isOn = { [weak self] in self.map { $0.usesCloud && $0.cloud.isOn } ?? false }
        talks.lines = { [weak self] in self?.talkLines() }
        talks.apply = { [weak self] new, gone in self?.takeTalks(new, removing: gone) }
        talks.onErased = { [weak self] in self?.cloud.stopErased() }
    }

    private func talkLines() -> [CloudLine]? {
        guard canReadArchive else { return nil }
        // Conversas de antes da 185 ainda não tinham endereço. Guardado já, para não mudar ao reabrir.
        if archive.conversations.contains(where: { $0.thread == nil && Self.newThread($0.kind) != nil }) {
            var copy = archive
            for at in copy.conversations.indices where copy.conversations[at].thread == nil { copy.conversations[at].thread = Self.newThread(copy.conversations[at].kind) }
            archive = copy
        }
        var result: [CloudLine] = []
        for item in archive.conversations {
            guard let talk = talk(of: item.kind) else { continue }
            var messages = item.shareable
            // A resposta que está sendo escrita aqui ainda pode usar a saúde: a pergunta espera por ela.
            if thinking == item.kind, messages.last?.speaker == .person { messages.removeLast() }
            for message in messages {
                let who: String
                switch message.speaker { case .person: who = CloudLine.you; case .agent(let agent): who = "agent/" + agent.rawValue; case .bot(let id): who = "bot/" + id.uuidString; case .notice: continue }
                let text = ([message.text] + message.actions.map { "\($0.verb): \($0.title)" + ($0.detail.isEmpty ? "" : " (\($0.detail))") }).joined(separator: "\n")
                result.append(CloudLine(id: message.id.uuidString, talk: talk, who: who, text: text, date: message.date, by: message.by))
            }
        }
        return result
    }

    private func takeTalks(_ new: [CloudLine], removing gone: Set<String>) -> Set<String>? {
        guard canReadArchive else { return nil }
        var taken: Set<String> = [], all = archive.conversations
        if !gone.isEmpty {
            for at in all.indices { all[at].messages.removeAll { gone.contains($0.id.uuidString) } }
            all.removeAll { item in if case .chat = item.kind { item.messages.isEmpty } else { false } }
        }
        for line in new {
            guard let id = UUID(uuidString: line.id), let kind = kind(talk: line.talk), let speaker = Self.speaker(line) else { continue }
            taken.insert(line.id)
            let at = all.firstIndex { $0.kind == kind } ?? { all.append(Conversation(kind: kind, thread: Self.newThread(kind))); return all.count - 1 }()
            guard !all[at].messages.contains(where: { $0.id == id }) else { continue }
            // Pedidos de antes da 185 foram guardados nos dois aparelhos com nomes diferentes.
            if speaker == .person, line.date < Self.talksSince, all[at].messages.contains(where: { $0.speaker == .person && $0.text == line.text && abs($0.date.timeIntervalSince(line.date)) < 120 }) { continue }
            all[at].messages.insert(ChatMessage(id: id, speaker: speaker, text: line.text, date: line.date, by: line.by, remote: true), at: (all[at].messages.lastIndex { $0.date <= line.date } ?? -1) + 1)
        }
        if all != archive.conversations { archive.conversations = all }
        return taken
    }

    private static func speaker(_ line: CloudLine) -> Speaker? {
        if line.isNotice == true { return .notice }
        if line.who == CloudLine.you { return .person }
        let parts = line.who.split(separator: "/").map(String.init)
        guard parts.count == 2 else { return nil }
        return parts[0] == "bot" ? UUID(uuidString: parts[1]).map { .bot($0) } : Agent(rawValue: parts[1]).map { .agent($0) }
    }

    /// Quando este iPhone passou a dividir as conversas.
    private static let talksSince: Date = {
        let key = "conversas.desde"
        if let known = UserDefaults.standard.object(forKey: key) as? Date { return known }
        UserDefaults.standard.set(Date.now, forKey: key)
        return .now
    }()
}
