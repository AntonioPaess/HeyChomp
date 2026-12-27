import Foundation

/// O que fica no iPhone, mesmo quando a conversa responde pelo Mac: os dados e as ações que só existem aqui.
enum Errand {
    private static func plain(_ text: String) -> String { text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased() }

    static func staysHere(_ raw: String, in kind: Conversation.Kind) -> Bool {
        switch kind { case .bot, .project, .agent(.ada), .chat(.ada, _): return false; case .agent, .chat, .team: break }
        if QuickRequest.parse(raw) != nil || tellsHealth(raw) { return true }
        let text = plain(raw)
        let researches = text.firstMatch(of: /\b(?:pesquis\w*|artigos?|estudos?|internet|noticias?|compar\w*|fontes?|cientific\w*|sites?|research|articles?|stud(?:y|ies)|news|sources?|papers?|web)\b/) != nil
        if researches { return false }
        let mine = text.firstMatch(of: /\b(?:eu|meus?|minhas?|dormi|andei|corri|treinei|queimei|gastei|recebi|estou|to|tenho|posso|devo|i|my|i'm|am|slept|did)\b/) != nil
        if mine, text.firstMatch(of: /\b(?:son[oa]|dormi\w*|passos?|andei|corri|trein\w*|prontidao|batimentos?|coracao|frequencia|calorias?|queimei|recuperacao|saude|aneis|peso|foco|sleep|slept|steps?|workouts?|readiness|heart|calories|recovery|health|rings|weight|focus)\b/) != nil { return true }
        if mine || text.contains("quanto") || text.contains("how much"),
           text.firstMatch(of: /\b(?:gast\w*|saldo|contas?|faturas?|salario|livre|extrato|parcelas?|orcamento|dinheiro|spend\w*|spent|balance|bills?|payday|budget|money|statement)\b/) != nil { return true }
        if text.firstMatch(of: /\b(?:agenda|compromissos?|eventos?|reuni(?:ao|oes)|meu\s+dia|lembretes?|minhas\s+tarefas|diario|calendar|appointments?|events?|meetings?|my\s+day|reminders?|my\s+tasks|journal)\b/) != nil { return true }
        guard OrderText.isOrder(raw) else { return false }
        return text.firstMatch(of: /\b(?:lembr\w*|avis\w*|alarme|marc(?:a|ar|que)|agend\w*|anot\w*|guard\w*|registr\w*|lig(?:a|ar|ue)|telefon\w*|mensagem|whatsapp|perto|restaurantes?|mapas?|foco|remind|alert|schedule|book|call|text|message|nearby|near|restaurants?|maps?|focus)\b/) != nil
    }

    /// A pessoa conta uma medida do próprio corpo. Isso não sai do iPhone.
    static func tellsHealth(_ raw: String) -> Bool {
        let text = plain(raw)
        return text.firstMatch(of: /\d/) != nil
            && text.firstMatch(of: /\b(?:eu|meu|minha|dormi|peso|estou|to|tive|medi|deu|i|my|slept|weigh)\b/) != nil
            && text.firstMatch(of: /(?:\b(?:bpm|pressao|glicose|glicemia|batimentos?|dormi|sono|peso|febre|colesterol|saturacao|blood|glucose|heart|slept|sleep|weigh|weight|fever)\b|\d\s*kg\b)/) != nil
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
