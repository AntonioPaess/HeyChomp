import Combine
import Foundation

/// O que as telas de projeto pedem ao motor (`GroupWorker`). Com o motor desligado, as telas
/// mostram só o que está guardado neste Mac e dizem que os bots não respondem.
@MainActor protocol ProjectEngine: AnyObject {
    /// `to` vazio quer dizer "quem coordena decide". As respostas voltam por `ProjectsViewModel.receive`.
    func send(_ text: String, group: String, to: [AgentRef])
    func send(_ question: GroupMessage, group: String, to: [AgentRef])
    func stop(_ group: String)
    /// Para só um dos que trabalham ao mesmo tempo.
    func stop(_ bot: String, in group: String)
}

extension ProjectEngine {
    func send(_ question: GroupMessage, group: String, to: [AgentRef]) {
        send(question.text, group: group, to: to)
    }
}

/// Projetos, bots e grupos: um arquivo na pasta do app, que "Baixar meus dados" e "Apagar conta" já cobrem.
@MainActor final class ProjectsViewModel: ObservableObject {
    enum BotState: Equatable { case free, working(String), waiting }
    static let shared = ProjectsViewModel()

    @Published private(set) var book = ProjectBook()
    @Published private(set) var saveFailed = false
    @Published var selected: String?
    /// O grupo aberto em Conversas.
    @Published var openGroup: String?
    /// Vindos do motor.
    @Published private(set) var states: [String: BotState] = [:]
    /// Preço de tabela em dólar e em real de um consumo; ligado pelo app ao catálogo e ao câmbio.
    var price: (@MainActor (ModelRef, TurnSpend) -> (usd: Decimal?, brl: Decimal?))?
    /// Busca de novo a tabela de preços e o câmbio; ligado pelo app.
    var recovery: AnyCancellable?
    /// A pessoa apagou um projeto; ligado ao iCloud.
    var onDelete: (@MainActor (String) -> Void)?
    /// A pessoa apagou estas conversas; ligado ao iCloud.
    var onClear: (@MainActor (Set<String>) -> Void)?
    var refreshPrices: (@MainActor () async -> Void)?
    /// Alguém da equipe marcou a pessoa; ligado aos avisos do Mac e do iPhone.
    var onCall: (@MainActor (GroupMessage, String) -> Void)?
    @Published private(set) var refreshing = false
    @Published private(set) var refreshedAt: Date?
    @Published private(set) var writing: [String: GroupMessage.Author] = [:]
    /// O que quem escreve em cada grupo está fazendo, para o iPhone mostrar.
    var gestures: [String: WorkGesture] = [:]
    /// Quem trabalha agora e cada passo, para o painel do grupo.
    let live = LiveWork()
    @Published private(set) var ready = false
    /// O pedido em que cada bot está agora.
    @Published private(set) var doing: [String: String] = [:]
    /// O que está sendo escrito e anexado em cada grupo; trocar de conversa não apaga.
    @Published var drafts: [String: String] = [:]
    @Published private(set) var attachments: [String: [CompanionDocument]] = [:]
    @Published private(set) var attaching: [String: Int] = [:]
    @Published var notices: [String: String] = [:]
    weak var engine: (any ProjectEngine)? { didSet { ready = engine != nil } }

    private var file: GuardedFile
    private let now: () -> Date
    private let store: AttachmentStore

    init(url: URL = PersonalData.directory.appendingPathComponent("Projects/projects.json"), store: AttachmentStore = .shared, now: @escaping () -> Date = { .now }) {
        self.now = now; self.store = store
        file = GuardedFile(url: url, now: now)
        if let saved = file.load(ProjectBook.self) { book = saved.cleaned(); selected = saved.projects.first?.id }
        saveFailed = file.isLocked
    }

    var project: Project? { book.projects.first { $0.id == selected } }
    /// `id` é um projeto ou a conversa particular com um bot, que é o projeto dele com ele sozinho.
    func project(_ id: String) -> Project? {
        guard let bot = Self.bot(in: id) else { return book.projects.first { $0.id == id } }
        guard var project = book.projects.first(where: { $0.bots.contains { $0.id == bot } }) else { return nil }
        project.bots.removeAll { $0.id != bot }
        return project
    }
    static func privately(_ bot: String) -> String { "bot/" + bot }
    static func bot(in group: String) -> String? { group.hasPrefix("bot/") ? String(group.dropFirst(4)) : nil }
    /// O projeto onde o trabalho desta conversa é registrado.
    private func home(_ group: String) -> String { Self.bot(in: group).flatMap { bot in book.projects.first { $0.bots.contains { $0.id == bot } }?.id } ?? group }
    /// As conversas particulares que já começaram, a mais recente primeiro.
    var privateTalks: [String] {
        book.projects.flatMap(\.bots).map { Self.privately($0.id) }.filter { !messages($0).isEmpty }.sorted { (messages($0).last?.date ?? .distantPast) > (messages($1).last?.date ?? .distantPast) }
    }
    private func works(_ bot: String, in group: String) -> Bool { writing[group] == .bot(bot) || lanes[group]?.contains { $0.id == bot || $0.author == .bot(bot) } == true }
    func state(_ bot: ProjectBot) -> BotState { states[bot.id] ?? .free }

    func save(_ project: Project) {
        change { book in
            // O editor tem uma cópia de quando abriu: só o que ele edita vale sobre o projeto de agora.
            if let at = book.projects.firstIndex(where: { $0.id == project.id }) { book.projects[at].edit(from: project) } else { book.projects.append(project) }
        }
        selected = project.id
    }

    /// Os projetos como vão para o iCloud, ou `nil` com o arquivo ilegível.
    var isUnreadable: Bool { file.isLocked }
    var cloudProjects: [CloudProject]? { file.isLocked ? nil : book.projects.map(\.cloud) }
    /// O que chegou de outro aparelho. O que é só deste Mac (pasta, acesso, gastos, conversa) fica como está.
    func takeCloud(_ keep: [CloudProject], removing: [String]) -> Bool {
        for project in book.projects where removing.contains(project.id) { delete(project) }
        for item in keep { for bot in project(item.id)?.bots ?? [] where !item.bots.contains(where: { $0.id == bot.id }) && works(bot.id, in: item.id) { engine?.stop(item.id) } }
        change { book in
            for item in keep {
                if let at = book.projects.firstIndex(where: { $0.id == item.id }) { book.projects[at].take(item) }
                else { var project = Project(id: item.id); project.take(item); book.projects.append(project) }
            }
        }
        if selected == nil { selected = book.projects.first?.id }
        return !saveFailed
    }

    /// Apaga só a conversa; o projeto e os bots ficam.
    func clear(_ group: String) {
        guard writing[group] != nil || !messages(group).isEmpty else { return }
        if writing[group] != nil { engine?.stop(group) }
        store.remove(messages(group).flatMap { $0.attachments ?? [] })
        offers[group] = nil
        onClear?([group])
        change { book in
            book.messages[group] = nil
            // O bilhete conta o que foi pedido na conversa.
            for at in book.projects.indices {
                if book.projects[at].id == group { book.projects[at].notes = nil }
                else if let bot = Self.bot(in: group), book.projects[at].notes?[bot] != nil { book.projects[at].notes?[bot] = nil }
            }
        }
        if Self.bot(in: group) != nil, openGroup == group { openGroup = nil }
    }

    func delete(_ project: Project) {
        onDelete?(project.id)
        WorkLedger.shared.forget(project: project.id)
        project.bots.forEach { clear(Self.privately($0.id)) }
        onClear?([project.id])
        engine?.stop(project.id)
        store.remove(messages(project.id).flatMap { $0.attachments ?? [] })
        drafts[project.id] = nil; attachments[project.id] = nil; notices[project.id] = nil
        change { $0.projects.removeAll { $0.id == project.id }; $0.messages[project.id] = nil }
        if selected == project.id { selected = book.projects.first?.id }
        if openGroup == project.id { openGroup = nil }
    }

    /// Bot novo ou editado. `entry` é a linha que aparece em Atividade.
    func save(_ bot: ProjectBot, in id: String, entry: String?) {
        change { book in
            guard let at = book.projects.firstIndex(where: { $0.id == id }) else { return }
            if let old = book.projects[at].bots.firstIndex(where: { $0.id == bot.id }) { book.projects[at].bots[old] = bot } else { book.projects[at].bots.append(bot) }
        }
        if let entry { note(entry, bot: bot.id, in: id) }
    }

    func delete(_ bot: ProjectBot, in id: String) {
        if works(bot.id, in: id) { engine?.stop(id) }
        clear(Self.privately(bot.id))
        change { book in
            guard let at = book.projects.firstIndex(where: { $0.id == id }) else { return }
            book.projects[at].bots.removeAll { $0.id == bot.id }; book.projects[at].entries.removeAll { $0.bot == bot.id }; book.projects[at].notes?[bot.id] = nil
        }
    }

    /// Uma linha em Atividade. O motor usa a mesma para contar o que cada bot fez.
    func note(_ text: String, bot: String?, in id: String) {
        let id = home(id)
        let entry = Project.Entry(date: now(), bot: bot, text: text)
        change { book in
            guard let at = book.projects.firstIndex(where: { $0.id == id }) else { return }
            book.projects[at].entries = Array(([entry] + book.projects[at].entries).prefix(200))
        }
    }

    /// O bilhete de trabalho de um bot; o novo toma o lugar do anterior.
    func keep(_ note: String, of bot: String, in id: String) {
        let id = home(id), date = now()
        change { book in
            guard let at = book.projects.firstIndex(where: { $0.id == id }) else { return }
            book.projects[at].notes = (book.projects[at].notes ?? [:]).merging([bot: .init(date: date, text: note)]) { $1 }
        }
    }
    /// Quem marcou a pessoa em cada conversa e ainda não teve resposta, do mais novo para o mais antigo.
    struct Call: Identifiable, Equatable { var group: String; var message: GroupMessage; var id: String { message.id } }
    var calls: [Call] {
        book.messages.compactMap { group, messages in
            guard group == ProjectBook.board || project(group) != nil else { return nil }
            return messages.reversed().prefix { $0.author != .you }.first { $0.calls == .you }.map { Call(group: group, message: $0) }
        }.sorted { $0.message.date > $1.message.date }
    }

    func setState(_ state: BotState, for bot: String) { if states[bot] ?? .free != state { states[bot] = state } }

    func setDoing(_ request: String?, for bot: String) { doing[bot] = request.map { Self.short($0, 240) } }
    static let maxRuns = 1_000
    /// O que um bot acabou de fazer, com o consumo que a IA informou. Sem informação fica sem valor.
    func record(_ use: GroupUse, bot: String, request: String, answer: String, failed: Bool, in id: String, from: String? = nil, conversation: String? = nil) {
        guard id == ProjectBook.board || project(id) != nil else { return }
        let id = home(id)
        var uses = use.spent.map { part in
            let model = part.spend.model ?? part.model.model, value = price?(ModelRef(provider: part.model.provider, model: model, account: nil), part.spend)
            return BotRun.Use(provider: part.model.provider, model: model, tokens: part.spend.tokens, read: part.spend.input, cached: part.spend.cached, usd: value?.usd ?? part.spend.usd.map { Decimal($0) }, brl: value?.brl)
        }
        // Um turno pode pedir mais de uma volta ao mesmo modelo.
        uses = uses.reduce(into: []) { list, use in
            guard let at = list.firstIndex(where: { $0.ref == use.ref }) else { list.append(use); return }
            list[at].tokens = (list[at].tokens ?? 0) + (use.tokens ?? 0)
            list[at].read = (list[at].read ?? 0) + (use.read ?? 0)
            list[at].cached = (list[at].cached ?? 0) + (use.cached ?? 0)
            list[at].usd = list[at].usd.flatMap { old in use.usd.map { old + $0 } }
            list[at].brl = list[at].brl.flatMap { old in use.brl.map { old + $0 } }
        }
        if uses.isEmpty, !failed, let model = use.model { uses = [.init(provider: model.provider, model: model.model)] }
        let run = BotRun(date: now(), bot: bot, request: Self.short(request, 240), answer: Self.short(answer, 400), seconds: use.seconds, failed: failed, uses: uses, from: from, conversation: conversation)
        if id == ProjectBook.board { return change { $0.team = Array(([run] + ($0.team ?? [])).prefix(Self.maxRuns)) } }
        change { book in
            guard let at = book.projects.firstIndex(where: { $0.id == id }) else { return }
            book.projects[at].runs = Array(([run] + book.projects[at].history).prefix(Self.maxRuns))
        }
        note((failed ? tr("não terminou: ", "didn't finish: ") : tr("respondeu: ", "answered: ")) + "“\(Self.short(request, 80))”", bot: bot, in: id)
    }
    var team: [BotRun] { book.team ?? [] }
    /// Conversas apagadas: some o que foi escrito nelas; o consumo fica, sem dizer do que era.
    func forget(_ chats: [LocalChatConversation]) {
        let ids = Set(chats.flatMap { $0.messages.map(\.id) })
        // Registros de antes da 154 não guardavam a conversa: vale o texto do pedido.
        let asked = Set(chats.flatMap(\.messages).filter { $0.role == .user }.map { Self.short($0.text, 240) })
        change { book in
            book.team = book.team?.map { run in
                let imported = ids.contains { run.id.hasPrefix("chat-\($0)-") }
                guard run.conversation.map(ids.contains) ?? (imported || asked.contains(run.request)) else { return run }
                var run = run; run.request = "—"; run.answer = ""
                return run
            }
        }
    }
    /// As conversas de antes da 145 não guardavam consumo. Entram uma vez, sem valor, com quem ajudou.
    func seedTeam(_ conversations: [LocalChatConversation]) {
        guard book.team?.contains(where: { $0.id.hasPrefix("chat-") }) != true, !conversations.isEmpty else { return }
        let first = team.map(\.date).min() ?? now()
        var old: [BotRun] = []
        for chat in conversations {
            for (ask, reply) in zip(chat.messages, chat.messages.dropFirst()) where ask.role == .user && reply.role == .assistant && reply.date < first {
                func run(_ who: LocalChatPersona, from: String?) -> BotRun {
                    BotRun(id: "chat-\(reply.id)-\(who.rawValue)", date: reply.date, bot: who.rawValue, request: Self.short(ask.text, 240), answer: from == nil ? Self.short(reply.text, 400) : "", seconds: 0, from: from)
                }
                let helped = reply.answeredBy?.components(separatedBy: ", com ").dropFirst().joined() ?? ""
                for who in LocalChatPersona.allCases where who != chat.persona && helped.contains(who.title + " (") { old.append(run(who, from: chat.persona.rawValue)) }
                old.append(run(chat.persona, from: nil))
            }
        }
        guard !old.isEmpty else { return }
        change { $0.team = Array((($0.team ?? []) + old).sorted { $0.date > $1.date }.prefix(Self.maxRuns)) }
    }
    /// O Codex guarda o consumo de cada sessão neste Mac. O que ele registrou entre o pedido e a
    /// resposta, na pasta em que o app o abre, é o consumo daquela resposta. O Claude Code não guarda.
    func recoverTeam(_ conversations: [LocalChatConversation], points: [AIUsagePoint], folder: String = FileManager.default.temporaryDirectory.lastPathComponent) {
        let missing = Set(team.filter { $0.uses.isEmpty && $0.from == nil && $0.id.hasPrefix("chat-") }.map(\.id))
        guard !missing.isEmpty else { return }
        let mine = points.filter { $0.provider == .codex && $0.project == folder }
        var found: [String: [BotRun.Use]] = [:]
        for chat in conversations {
            for (ask, reply) in zip(chat.messages, chat.messages.dropFirst()) where ask.role == .user && reply.role == .assistant && reply.answeredBy?.hasPrefix("Codex") == true {
                let id = "chat-\(reply.id)-\(chat.persona.rawValue)"
                guard missing.contains(id) else { continue }
                let spent = mine.filter { $0.date > ask.date && $0.date <= reply.date.addingTimeInterval(2) }
                let uses = Dictionary(grouping: spent, by: \.model).sorted { $0.key < $1.key }.map { model, part in
                    let spend = TurnSpend(model: model, input: Int(part.map(\.input).reduce(0, +)), cached: Int(part.map(\.cached).reduce(0, +)), written: Int(part.map(\.cacheCreation).reduce(0, +)), output: Int(part.map(\.output).reduce(0, +)))
                    let value = price?(ModelRef(provider: .codex, model: model, account: nil), spend)
                    return BotRun.Use(provider: .codex, model: model, tokens: spend.tokens, read: spend.input, cached: spend.cached, usd: value?.usd, brl: value?.brl)
                }
                if !uses.isEmpty { found[id] = uses }
            }
        }
        guard !found.isEmpty else { return }
        change { book in book.team = book.team?.map { run in var run = run; if let uses = found[run.id] { run.uses = uses }; return run } }
    }
    private static func short(_ text: String, _ limit: Int) -> String {
        // Antes de cortar: metade de uma chave não seria mais reconhecida.
        let line = SecretRedactor.redact(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.count > limit ? line.prefix(limit).trimmingCharacters(in: .whitespaces) + "…" : line
    }
    /// O uso entra sozinho a cada resposta. Atualizar busca preços e câmbio e dá valor ao que
    /// tinha ficado sem preço; o que já tinha valor continua no câmbio do dia em que foi feito.
    func refreshUsage() async {
        guard !refreshing else { return }
        refreshing = true; defer { refreshing = false }
        await refreshPrices?()
        reprice()
        refreshedAt = now()
    }
    /// O Antigravity guarda os tokens de cada conversa neste Mac. Uma resposta gravada sem consumo
    /// recebe o da conversa que rodou naquele intervalo; com mais de uma, não dá para saber qual é.
    func recover(_ points: [AIUsagePoint]) {
        let agy = points.filter { $0.provider == .antigravity }
        guard !agy.isEmpty else { return }
        var changed = false
        func filled(_ runs: [BotRun]?) -> [BotRun]? {
            runs.map { $0.map { run in
                guard run.uses.count == 1, let use = run.uses.first, use.provider == .antigravity, use.tokens == nil else { return run }
                let from = run.date.addingTimeInterval(-run.seconds - 3), until = run.date.addingTimeInterval(2)
                let mine = agy.filter { $0.model == use.model && $0.date >= from && $0.date <= until }
                guard !mine.isEmpty, Set(mine.map { $0.id.split(separator: ":").dropLast().joined(separator: ":") }).count == 1 else { return run }
                var run = run
                run.uses[0].read = Int(mine.map(\.input).reduce(0, +)); run.uses[0].cached = Int(mine.map(\.cached).reduce(0, +))
                run.uses[0].tokens = Int(mine.map { $0.input + $0.output }.reduce(0, +))
                changed = true
                return run
            } }
        }
        var next = book
        for at in next.projects.indices { next.projects[at].runs = filled(next.projects[at].runs) }
        next.team = filled(next.team)
        guard changed else { return }
        change { $0 = next }
        reprice()
    }
    private func reprice() {
        var changed = false
        func priced(_ runs: [BotRun]?) -> [BotRun]? { runs.map { $0.map { run in var run = run; run.uses = run.uses.map(value); return run } } }
        func value(_ use: BotRun.Use) -> BotRun.Use {
            guard use.brl == nil, let tokens = use.tokens, let read = use.read else { return use }
            let spend = TurnSpend(model: use.model, input: read, cached: use.cached ?? 0, output: max(0, tokens - read), usd: use.usd.map { NSDecimalNumber(decimal: $0).doubleValue })
            guard let value = price?(use.ref, spend), value.brl != nil || (value.usd != nil && use.usd == nil) else { return use }
            var use = use; use.usd = use.usd ?? value.usd; use.brl = value.brl; changed = true
            return use
        }
        var next = book
        for at in next.projects.indices { next.projects[at].runs = priced(next.projects[at].runs) }
        next.team = priced(next.team)
        if changed { change { $0 = next } }
    }
    func usage(_ project: Project) -> ProjectUsage { ProjectUsage(project.history, month: now()) }
    /// O limite é um freio: chegou nele, os bots param até a pessoa aumentar ou o mês virar.
    func limitNotice(_ id: String) -> String? {
        guard let project = project(id), let limit = project.monthlyLimit, usage(project).brl >= limit else { return nil }
        return tr("O projeto chegou ao limite de \(DisplayUnits().round(limit, from: .brl)) deste mês. Para continuar agora, aumente o limite em Editar projeto.", "The project reached this month's limit of \(DisplayUnits().round(limit, from: .brl)). To go on now, raise the limit in Edit project.")
    }
    /// Desde quando quem está na vez trabalha, por grupo e por raia. Fica aqui e não na tela: sair e voltar não zera a conta.
    private(set) var since: [String: Date] = [:]
    func setWriting(_ author: GroupMessage.Author?, in group: String) {
        if author == nil { since = since.filter { $0.key != group && !$0.key.hasPrefix(group + "/") } } else if writing[group] != author || since[group] == nil { since[group] = now() }
        writing[group] = author; if author == nil { lanes[group] = nil }
    }
    /// Quem trabalha ao mesmo tempo em um grupo: o bot da vez e quem fala por ela agora, que pode ser um colega respondendo a uma pergunta.
    struct Lane: Equatable, Identifiable { var id: String; var author: GroupMessage.Author }
    @Published private(set) var lanes: [String: [Lane]] = [:]
    func setLane(_ id: String, _ author: GroupMessage.Author?, in group: String) {
        var list = lanes[group] ?? []
        let key = group + "/" + id
        if author == nil { since[key] = nil } else if since[key] == nil || list.first(where: { $0.id == id })?.author != author { since[key] = now() }
        if let author { if let at = list.firstIndex(where: { $0.id == id }) { list[at].author = author } else { list.append(Lane(id: id, author: author)) } }
        else { list.removeAll { $0.id == id }; gestures[group + "/" + id] = nil }
        lanes[group] = list.isEmpty ? nil : list
        if let first = list.first { writing[group] = first.author }
    }
    func stop(_ bot: String, in group: String) { engine?.stop(bot, in: group) }
    /// Quem já tem tarefa e ainda não começou, e por quê.
    struct Waiting: Equatable, Identifiable { enum Reason { case busy, soon, folder, turn }; var id: String; var author: GroupMessage.Author; var reason: Reason; var task = ""
        /// Outras tarefas dele logo atrás desta.
        var more = 0 }
    @Published private(set) var waiting: [String: [Waiting]] = [:]
    func setWaiting(_ list: [Waiting], in group: String) { let new = list.isEmpty ? nil : list; if waiting[group] != new { waiting[group] = new } }
    /// Uma tarefa parada porque quem passa não pode chamar quem recebe. A pessoa decide.
    struct Offer: Equatable, Identifiable { var id = UUID().uuidString; var from: String; var to: String; var text: String; var question: String?; var asked = "" }
    @Published private(set) var offers: [String: [Offer]] = [:]
    func offer(_ offer: Offer, in group: String) { offers[group, default: []].append(offer) }
    func answer(_ offer: Offer, include: Bool, in group: String) {
        offers[group]?.removeAll { $0.id == offer.id }
        if offers[group]?.isEmpty == true { offers[group] = nil }
        guard include, let engine = engine as? GroupWorker, var bot = project(group)?.bots.first(where: { $0.id == offer.from }) else { return }
        if bot.passesTo?.contains(offer.to) != true { bot.passesTo = (bot.passesTo ?? []) + [offer.to]; save(bot, in: group, entry: nil) }
        engine.start(offer, in: group)
    }

    func messages(_ group: String) -> [GroupMessage] { book.messages[group] ?? [] }
    /// O trabalho que começou em `question` terminou. Com saúde ou falha no meio, as perguntas dele continuam presas.
    func settle(_ group: String, from question: String) {
        guard group == ProjectBook.board, let list = book.messages[group],
              let start = list.firstIndex(where: { $0.id == question }),
              !list[start...].contains(where: { $0.stays == true || $0.kind == .failed }) else { return }
        let answered = Set(list[start...].filter(\.isAnswer).compactMap(\.questionID))
        let ready = list.indices[start...].filter { list[$0].pending == true && answered.contains(list[$0].id) }
        guard !ready.isEmpty else { return }
        change { book in for at in ready { book.messages[group]?[at].pending = nil } }
    }
    func receive(_ message: GroupMessage, in group: String) {
        // Resposta atrasada de projeto ou bot apagado não recria a conversa.
        guard group == ProjectBook.board || project(group) != nil else { return }
        if case .bot(let id) = message.author, group != ProjectBook.board, project(group)?.bots.contains(where: { $0.id == id }) != true { return }
        change { $0.messages[group] = Array((($0.messages[group] ?? []) + [message]).suffix(500)) }
    }

    /// Só manda quando existe motor para responder; sem ele, nada fica guardado como se tivesse ido.
    /// Com alguém trabalhando, a mensagem entra na conversa e ele a lê no próximo passo.
    @discardableResult func send(_ text: String, in group: String) -> Bool {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty, attachments[group]?.isEmpty == false { text = CompanionDocument.bareRequest }
        guard let engine, !text.isEmpty else { return false }
        let members = members(of: group)
        guard !members.isEmpty else { return false }
        guard attaching[group] == nil else { return false }
        var files: [ChatAttachment] = []
        if let documents = attachments[group], !documents.isEmpty {
            do { files = try store.save(documents) } catch { notices[group] = tr("Não consegui guardar os arquivos: \(error.localizedDescription)", "I couldn't keep the files: \(error.localizedDescription)"); return false }
        }
        attachments[group] = nil; notices[group] = nil
        let called = GroupMention.called(in: text, among: members.map(\.name))
        var question = GroupMessage(author: .you, text: text, date: now(), attachments: files.isEmpty ? nil : files, pending: group == ProjectBook.board ? true : nil)
        question.questionID = question.id
        receive(question, in: group)
        engine.send(question, group: group, to: members.filter { called.contains($0.name) }.map(\.ref))
        return true
    }

    /// Um pedido que veio do iPhone. O que está sendo escrito ou anexado aqui no Mac não vai junto.
    func send(_ text: String, fromPhone group: String, model: ModelRef?, line: String? = nil) -> Bool {
        guard let engine = engine as? GroupWorker, !text.isEmpty, engine.takesMore(group) else { return false }
        let members = members(of: group), called = GroupMention.called(in: text, among: members.map(\.name))
        guard !members.isEmpty else { return false }
        let id = line ?? UUID().uuidString
        let question = GroupMessage(id: id, author: .you, text: text, date: now(), questionID: id)
        if let existing = messages(group).first(where: { $0.id == id }) {
            guard existing.author == .you, existing.stays != true,
                  existing.questionID == nil || existing.pending != true else { return false }
            change { book in
                if let at = book.messages[group]?.firstIndex(where: { $0.id == id }) {
                    book.messages[group]?[at].questionID = id
                    book.messages[group]?[at].pending = nil
                }
            }
        } else { receive(question, in: group) }
        engine.send(question, group: group, to: members.filter { called.contains($0.name) }.map(\.ref), model: model, fromPhone: true)
        return true
    }

    /// Falas que chegaram de outro aparelho, no lugar delas pela hora. Devolve as que couberam em uma conversa daqui.
    func take(_ new: [String: [GroupMessage]], removing gone: Set<String>) -> Set<String>? {
        let known = new.filter { group, _ in group == ProjectBook.board || project(group) != nil }
        change { book in
            if !gone.isEmpty {
                for group in book.messages.keys { book.messages[group]?.removeAll { gone.contains($0.id) }; if book.messages[group]?.isEmpty == true { book.messages[group] = nil } }
            }
            for (group, lines) in known {
                var list = book.messages[group] ?? []
                for var line in lines where !list.contains(where: { $0.id == line.id }) {
                    // Chegou no meio de um trabalho daqui: o que vier depois dela pode ser resposta à pergunta de antes.
                    if group == ProjectBook.board, line.author == .you, writing[group] != nil { line.pending = true }
                    list.insert(line, at: (list.lastIndex { $0.date <= line.date } ?? -1) + 1)
                }
                book.messages[group] = Array(list.suffix(500))
            }
        }
        return saveFailed ? nil : Set(known.values.flatMap { $0 }.map(\.id))
    }

    func stop(_ group: String) { engine?.stop(group) }

    func attach(to group: String, _ load: () async throws -> CompanionDocument) async {
        guard (attachments[group]?.count ?? 0) + (attaching[group] ?? 0) < CompanionDocument.limit else { notices[group] = AttachmentFailure.tooMany(CompanionDocument.limit).localizedDescription; return }
        attaching[group, default: 0] += 1; notices[group] = nil
        defer { attaching[group] = (attaching[group] ?? 1) > 1 ? attaching[group]! - 1 : nil }
        do { attachments[group, default: []].append(try await load()) }
        catch { notices[group] = (error as? AttachmentFailure)?.localizedDescription ?? tr("Este arquivo não pôde ser lido. Tente outro.", "This file couldn't be read. Try another one.") }
    }
    func removeAttachment(at index: Int, from group: String) {
        if attachments[group]?.indices.contains(index) == true { attachments[group]?.remove(at: index) }
    }

    struct Member: Identifiable, Equatable {
        let author: GroupMessage.Author, name: String, ref: AgentRef, look: BotLook?
        var id: String { ref.id }
    }
    func members(of group: String) -> [Member] {
        if group == ProjectBook.board {
            return [LocalChatPersona.sig, .rita, .ada, .gantt, .elinor, .toni].map { person in
                Member(author: .team(person), name: person.title, ref: AgentRef(role: person == .sig ? .chomp : AgentRole(rawValue: person.rawValue) ?? .bot, id: person.rawValue, project: nil), look: nil)
            }
        }
        return (project(group)?.bots ?? []).map { Member(author: .bot($0.id), name: $0.name, ref: AgentRef(role: .bot, id: $0.id, project: group), look: $0.look) }
    }

    private func change(_ edit: (inout ProjectBook) -> Void) {
        if file.isLocked, let saved = file.load(ProjectBook.self) { book = saved.cleaned() }
        guard !file.isLocked else { saveFailed = true; return }
        var copy = book; edit(&copy)
        guard copy != book else { return }
        book = copy
        saveFailed = !file.save(copy)
    }
}
