import SwiftUI
import WidgetKit

/// Estado do app inteiro. Tudo vem do aparelho: arquivos do app, Calendário, Lembretes e Saúde.
@MainActor
@Observable
final class AppModel {
    var archive: TeamArchive { didSet { save(archive, to: archiveFile) } }
    var finance: FinanceBook { didSet { save(finance, to: financeFile); publish() } }
    private(set) var focus: FocusTimer { didSet { save(focus, to: focusFile) } }

    let agenda = AgendaService()
    let health = HealthService()

    /// Quem está pensando agora. Só uma resposta por vez.
    private(set) var thinking: Conversation.Kind?
    private(set) var thinkingAgent: Agent?
    var saveProblem: String?

    @ObservationIgnored private let archiveFile: JSONFile<TeamArchive>
    @ObservationIgnored private let financeFile: JSONFile<FinanceBook>
    @ObservationIgnored private let focusFile: JSONFile<FocusTimer>
    @ObservationIgnored private let snapshotFile = JSONFile<TeamSnapshot>("resumo", shared: true)
    @ObservationIgnored private var watch: WatchLink?
    @ObservationIgnored private var reply: Task<Void, Never>?

    /// `folder` separa os arquivos dos testes e das prévias.
    init(folder: String = "") {
        archiveFile = JSONFile(folder + "equipe")
        financeFile = JSONFile(folder + "financas")
        focusFile = JSONFile(folder + "foco")
        archive = TeamArchive(); finance = FinanceBook(); focus = FocusTimer()
        reopen([archiveFile.url, financeFile.url, focusFile.url])
        isOpening = false
    }

    /// Arquivos que existem e não puderam ser lidos (antes do primeiro desbloqueio, por exemplo).
    /// Enquanto estiverem aqui, nada escreve por cima deles.
    @ObservationIgnored private var unread: Set<URL> = []

    private func reopen(_ files: Set<URL>) {
        guard !files.isEmpty else { return }
        // Trancados até a leitura dar certo: atribuir o que foi lido não regrava um arquivo ruim.
        unread.formUnion(files)
        func read<Value: Codable>(_ file: JSONFile<Value>, _ use: (Value) -> Void) {
            guard files.contains(file.url) else { return }
            do { if let value = try file.read() { use(value) }; unread.remove(file.url) } catch {}
        }
        read(archiveFile) { archive = $0 }
        read(financeFile) { finance = $0 }
        read(focusFile) { focus = $0 }
        if unread.isEmpty { if saveProblem == Self.unreadText { saveProblem = nil } } else { saveProblem = Self.unreadText }
    }
    private static let unreadText = "Não consegui abrir seus dados guardados. Eles continuam no iPhone e nada foi trocado. Feche e abra o app."

    private func save<Value: Codable>(_ value: Value, to file: JSONFile<Value>) {
        guard !unread.contains(file.url) else { return }
        do { try file.save(value) } catch { saveProblem = "Não consegui salvar no iPhone. Confira o espaço livre." }
    }

    // MARK: Ciclo de vida

    func start() {
        guard watch == nil else { return }
        watch = WatchLink { [weak self] command in await self?.answerWatch(command) ?? WatchReply(failure: "Abra o HeyChomp no iPhone.") }
        agenda.onChange = { [weak self] in
            guard let self else { return }
            publish()
            Task { await Alerts.events(self.agenda.events, on: self.profile.eventAlerts) }
        }
        health.onChange = { [weak self] in self?.publish() }
        Task { await agenda.watchForChanges() }
    }

    /// Ao abrir e ao voltar para o app.
    func refresh() async {
        reopen(unread)
        focus.settle(at: .now)
        await FocusLive.sync(focus)
        await agenda.reload()
        await health.reload()
        publish()
    }

    // MARK: Perfil

    var profile: Profile {
        get { archive.profile }
        set { archive.profile = newValue; publish() }
    }

    var userName: String {
        get { profile.name }
        set { profile.name = newValue }
    }

    // MARK: Foco

    func changeFocus(_ change: (inout FocusTimer) -> Void) {
        var next = focus
        next.settle(at: .now)
        change(&next)
        focus = next
        Alerts.focusEnds(at: next.endsAt)
        publish()
        Task { await FocusLive.sync(next) }
    }

    // MARK: Pedidos esperando

    struct Waiting: Identifiable {
        var conversation: Conversation.Kind
        var action: ProposedAction
        var id: UUID { action.id }
    }

    var waiting: [Waiting] {
        archive.conversations.flatMap { item in
            item.messages.flatMap(\.actions).filter { $0.state == .waiting }.map { Waiting(conversation: item.kind, action: $0) }
        }
    }

    func decide(_ id: UUID, allow: Bool) async {
        guard !running.contains(id), let action = waiting.first(where: { $0.id == id })?.action else { return }
        guard allow else { update(id) { $0.state = .denied }; return }
        await run(action)
    }

    private func update(_ id: UUID, _ change: (inout ProposedAction) -> Void) {
        for c in archive.conversations.indices {
            for m in archive.conversations[c].messages.indices {
                if let a = archive.conversations[c].messages[m].actions.firstIndex(where: { $0.id == id }) {
                    change(&archive.conversations[c].messages[m].actions[a])
                    publish()
                    return
                }
            }
        }
    }

    @ObservationIgnored private var running: Set<UUID> = []

    /// Único lugar que executa uma ação.
    private func run(_ action: ProposedAction) async {
        // iPhone e Watch podem aprovar o mesmo pedido enquanto o primeiro ainda espera o sistema.
        guard running.insert(action.id).inserted else { return }
        defer { running.remove(action.id) }
        do {
            var result: String?
            switch action.kind {
            case .reminder: result = try await agenda.createReminder(title: action.title, date: action.date)
            case .event:
                guard let date = action.date else { throw CocoaError(.formatting) }
                result = try await agenda.createEvent(title: action.title, start: date, minutes: action.minutes ?? 60)
            case .journal:
                let entry = JournalEntry(kind: .task, text: action.title, day: .now)
                archive.journal.append(entry); result = entry.id.uuidString
            case .focus: changeFocus { $0.start(minutes: action.minutes, at: .now) }
            case .repeating: result = try await Alerts.repeating(title: action.title, everyMinutes: action.minutes ?? 120)
            case .bill:
                let bill = Commitment(title: action.title, amount: action.amount ?? 0, firstDue: action.date ?? .now, repeatsMonthly: action.repeatsMonthly)
                finance.commitments.append(bill); result = bill.id.uuidString
            case .call: try await open("tel:\(action.phone ?? "")")
            case .message: try await open("https://wa.me/\((action.phone ?? "").filter(\.isNumber))?text=\(Self.encoded(action.title))")
            case .place: try await open("https://maps.apple.com/?q=\(Self.encoded(action.title))")
            }
            update(action.id) { $0.state = .done; $0.resultID = result }
            Haptics.success()
        } catch {
            update(action.id) { $0.state = .failed((error as? LocalizedError)?.errorDescription ?? "Não consegui fazer isso agora.") }
            Haptics.warning()
        }
    }

    func undo(_ action: ProposedAction) async {
        guard action.state == .done, let id = action.resultID else { return }
        do {
            switch action.kind {
            case .reminder, .event: try await agenda.remove(createdID: id)
            case .journal: archive.journal.removeAll { $0.id.uuidString == id }
            case .repeating: await Alerts.cancel(prefix: id)
            case .bill: finance.commitments.removeAll { $0.id.uuidString == id }
            default: return
            }
            update(action.id) { $0.state = .undone }
        } catch { update(action.id) { $0.state = .failed("Não consegui desfazer.") } }
    }

    private func open(_ address: String) async throws {
        guard let url = URL(string: address), await UIApplication.shared.open(url) else {
            throw TeamBrain.Failure(errorDescription: "O iPhone não abriu o app para isso.")
        }
    }

    private static func encoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }

    // MARK: Conversas

    func conversation(_ kind: Conversation.Kind) -> Conversation {
        archive.conversations.first { $0.kind == kind } ?? Conversation(kind: kind)
    }

    func clear(_ kind: Conversation.Kind) {
        if thinking == kind { cancelReply() }
        archive.conversations.removeAll { $0.kind == kind }
        publish()
    }

    private func append(_ message: ChatMessage, to kind: Conversation.Kind) {
        if let index = archive.conversations.firstIndex(where: { $0.kind == kind }) { archive.conversations[index].messages.append(message) }
        else { archive.conversations.append(Conversation(kind: kind, messages: [message])) }
    }

    func send(_ text: String, to kind: Conversation.Kind) {
        guard thinking == nil else { return }
        reply = Task { _ = await respond(to: text, in: kind) }
    }

    func cancelReply() { reply?.cancel() }

    /// Guarda o pedido, escolhe quem responde e guarda a resposta. Devolve o que foi respondido.
    func respond(to raw: String, in kind: Conversation.Kind) async -> [ChatMessage] {
        let text = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
        guard !text.isEmpty, thinking == nil else { return [] }
        let history = conversation(kind).messages.filter { $0.speaker != .notice }
        append(ChatMessage(speaker: .person, text: text, date: .now), to: kind)
        thinking = kind
        defer { thinking = nil; thinkingAgent = nil; publish() }

        if let problem = TeamBrain.problem { return [await quickAnswer(to: text, in: kind) ?? note(problem, in: kind)] }
        var answers: [ChatMessage] = []
        do {
            for speaker in try await speakers(for: text, in: kind) {
                try Task.checkCancellation()
                if case .agent(let agent) = speaker { thinkingAgent = agent }
                let answer = try await TeamBrain.answer(text, as: name(of: speaker), instructions: instructions(for: speaker, in: kind), history: history + answers,
                                                        names: { [unowned self] in self.name(of: $0.speaker) }, tools: { if case .agent(let agent) = speaker { agent } else { nil } }())
                try Task.checkCancellation()
                let message = ChatMessage(speaker: speaker, text: answer.text, date: .now, actions: answer.actions)
                append(message, to: kind)
                answers.append(message)
                for action in answer.actions where !profile.autonomy.asks(for: action.kind) { await run(action) }
            }
        } catch is CancellationError {
            answers.append(note("Você parou a resposta.", in: kind))
        } catch {
            let quick = answers.isEmpty ? await quickAnswer(to: text, in: kind) : nil
            answers.append(quick ?? note((error as? LocalizedError)?.errorDescription ?? "Não consegui responder agora.", in: kind))
        }
        return answers
    }

    /// Quando o modelo não está disponível ou falha, dois pedidos simples ainda funcionam de verdade.
    private func quickAnswer(to text: String, in kind: Conversation.Kind) async -> ChatMessage? {
        guard let action = QuickRequest.parse(text) else { return nil }
        let message = ChatMessage(speaker: .agent(action.agent), text: "Entendi assim:", date: .now, actions: [action])
        append(message, to: kind)
        if !profile.autonomy.asks(for: action.kind) { await run(action) }
        return message
    }

    private func note(_ text: String, in kind: Conversation.Kind) -> ChatMessage {
        let message = ChatMessage(speaker: .notice, text: text, date: .now)
        append(message, to: kind)
        return message
    }

    /// Um agente responde na conversa dele. No Chomp e nos grupos, o Chomp escolhe, ou a pessoa com @.
    private func speakers(for text: String, in kind: Conversation.Kind) async throws -> [Speaker] {
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        switch kind {
        case .agent(.chomp), .team:
            let called = Agent.allCases.filter { plain.contains("@\($0.rawValue)") }
            if !called.isEmpty { return called.prefix(2).map(Speaker.agent) }
            let picked = try await TeamBrain.route(text, limit: kind == .team ? 2 : 1)
            for agent in picked where agent != .chomp { archive.handoffs.append(Handoff(agent: agent, text: text, date: .now)) }
            return picked.map(Speaker.agent)
        case .agent(let agent): return [.agent(agent)]
        case .bot(let id): return [.bot(id)]
        case .project(let id):
            let bots = archive.projects.first { $0.id == id }?.bots ?? []
            let called = bots.filter { plain.contains("@" + $0.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()) }
            return (called.isEmpty ? Array(bots.prefix(1)) : Array(called.prefix(2))).map { .bot($0.id) }
        }
    }

    func bot(_ id: UUID) -> Bot? { archive.projects.lazy.flatMap(\.bots).first { $0.id == id } }

    func name(of speaker: Speaker) -> String {
        switch speaker {
        case .person: userName.isEmpty ? "Pessoa" : userName
        case .agent(let agent): agent.name
        case .bot(let id): bot(id)?.name ?? "Bot"
        case .notice: "Aviso"
        }
    }

    func title(of kind: Conversation.Kind) -> String {
        switch kind {
        case .agent(let agent): agent.name
        case .team: "Equipe toda"
        case .bot(let id): bot(id)?.name ?? "Bot apagado"
        case .project(let id): archive.projects.first { $0.id == id }?.name ?? "Projeto apagado"
        }
    }

    // MARK: O que cada um sabe

    private func instructions(for speaker: Speaker, in kind: Conversation.Kind) -> String {
        let now = Date.now
        let base = """
        Agora é \(now.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute().locale(Locale(identifier: "pt_BR")))). Hoje em aaaa-MM-dd: \(FinanceSummary.dayKey(now, .current)).
        Responda em português do Brasil, em até três frases, direto e com calor humano. Não use travessão nem emoji.
        Use só os dados abaixo e o que a pessoa disser. Se faltar um dado, diga que não tem. Nunca invente número, compromisso ou resultado.
        Você só faz algo por uma ferramenta. Sem ferramenta para o pedido, diga o que não consegue.
        A pessoa se chama \(userName.isEmpty ? "(não disse)" : userName).\(profile.likes.isEmpty ? "" : " Gosta de: \(profile.likes.joined(separator: ", ")).")\(profile.dislikes.isEmpty ? "" : " Quer se livrar de: \(profile.dislikes.joined(separator: ", ")).")
        """
        switch speaker {
        case .agent(let agent):
            return "Você é \(agent.name), da equipe HeyChomp. Cuida de \(TeamBrain.job(agent)).\n\(base)\n\(facts(for: agent))"
        case .bot(let id):
            guard let bot = bot(id) else { return base }
            return "Você é \(bot.name), um bot criado pela pessoa. Seu trabalho: \(bot.job)\nVocê só conversa: não tem ferramentas neste aparelho.\n\(base)"
        default: return base
        }
    }

    /// Dados de verdade, em texto curto.
    private func facts(for agent: Agent) -> String {
        let now = Date.now
        switch agent {
        case .gantt:
            guard agenda.canReadCalendar else { return "Você ainda não tem acesso ao Calendário." }
            let events = agenda.events.filter { $0.end > now }.prefix(10).map { "- \(Clock.day($0.start)) \($0.isAllDay ? "dia todo" : Clock.time($0.start)): \($0.title.prefix(60))" }
            let tasks = archive.journal.filter { $0.kind == .task && $0.state == .open }.suffix(8).map { "- \($0.text.prefix(60))" }
            return "Próximos eventos:\n\(events.isEmpty ? "nenhum em 14 dias" : events.joined(separator: "\n"))\nTarefas abertas do diário:\n\(tasks.isEmpty ? "nenhuma" : tasks.joined(separator: "\n"))"
        case .rita:
            let data = insights
            var lines = ["Foco hoje: \(Clock.span(minutes: focus.minutes(on: now, now: now))) de \(Clock.span(minutes: focus.dailyGoal))."]
            // Só o modelo do aparelho vê os dados do app Saúde; para a nuvem eles não vão.
            guard TeamBrain.answersOnDevice else {
                return lines.joined() + " Você não recebeu sono, passos nem prontidão: esses dados não saem do iPhone, e o modelo do aparelho não está disponível agora. Se perguntarem, diga isso. Você não é médica: em sintoma ou dor, sugira procurar um profissional."
            }
            if let today = data.today {
                if let value = today.sleepMinutes { lines.append("Dormiu \(Clock.span(minutes: value)).") }
                if let value = today.steps { lines.append("Passos hoje: \(value).") }
            }
            if let value = data.readiness { lines.append("Prontidão: \(value) de 100.") }
            if !health.hasData { lines.append("Você não tem dados do app Saúde.") }
            return lines.joined(separator: " ") + " Você não é médica: em sintoma ou dor, sugira procurar um profissional."
        case .elinor:
            guard !finance.isEmpty else { return "Você ainda não tem nenhum extrato nem conta cadastrada." }
            let summary = FinanceSummary(book: finance)
            var lines: [String] = []
            if let free = summary.free { lines.append("Livre até o salário: \(Money.text(free)).") }
            if !summary.checking.isEmpty { lines.append("Em conta: \(Money.text(summary.inAccount)).") }
            lines.append("Gasto no mês: \(Money.text(summary.spentThisMonth)).")
            lines += summary.spending(inMonthOf: now).prefix(6).map { "\($0.category.title): \(Money.text($0.spent))." }
            lines += summary.upcoming.prefix(6).map { "A pagar \(Clock.day($0.date)): \($0.title.prefix(40)), \(Money.text($0.amount))." }
            return lines.joined(separator: " ") + " Você só lê: não paga, não transfere e não recomenda investimento."
        case .ada: return "Neste iPhone você só conversa sobre código. Não vê repositórios nem roda nada."
        case .toni: return "Você não compra, não reserva e não paga. Você prepara ligação, mensagem ou busca no Mapas, e a pessoa conclui."
        case .chomp: return "Outros da equipe: \(Agent.specialists.map { "\($0.name) (\(TeamBrain.job($0)))" }.joined(separator: "; "))."
        }
    }

    // MARK: Resumos

    var insights: HealthInsights { HealthInsights(days: health.days, workouts: health.workouts, sleepGoal: profile.sleepGoalMinutes, now: .now) }

    var snapshot: TeamSnapshot {
        let now = Date.now, summary = FinanceSummary(book: finance), today = insights.today
        var value = TeamSnapshot(userName: userName, updatedAt: now, events: Array(agenda.events.filter { $0.end > now }.prefix(8)), focus: focus,
                                 requests: waiting.map { PendingRequest(id: $0.id, agent: $0.action.agent, title: $0.action.verb, detail: [$0.action.title, $0.action.detail].filter { !$0.isEmpty }.joined(separator: " · ")) },
                                 sleepMinutes: today?.sleepMinutes, steps: today?.steps, canChat: TeamBrain.problem == nil)
        value.erasedAt = Self.erasedAt
        // Só o que a semana usa vai para o Watch e os widgets.
        value.focus.sessions = focus.sessions.filter { now.timeIntervalSince($0.start) < 7 * 86_400 }
        if !finance.transactions.isEmpty { value.spentToday = Money.text(summary.spentToday) }
        value.freeUntilPayday = summary.free.map { Money.text($0) }
        if let budget = summary.monthlyBudget, budget > 0 { value.budgetProgress = min(1, Money.double(summary.spentThisMonth) / Money.double(budget)) }
        value.nextPayment = summary.upcoming.first.map { "\($0.title) · \(Clock.day($0.date))" }
        return value
    }

    /// Depois de apagar tudo, agenda e saúde ainda estão na memória: nada sai até a pessoa refazer a apresentação.
    private var publishes: Bool { !isOpening && !erased && profile.finishedOnboarding }
    @ObservationIgnored private var erased = false
    /// Lendo os arquivos: um resumo sem agenda nem saúde apagaria o dos widgets.
    @ObservationIgnored private var isOpening = true

    private func publish() {
        guard publishes else { return }
        let value = snapshot
        try? snapshotFile.save(value)
        WidgetCenter.shared.reloadAllTimelines()
        watch?.push(value)
    }

    // MARK: Watch

    private func answerWatch(_ command: WatchCommand) async -> WatchReply {
        var reply = WatchReply()
        switch command {
        case .refresh: await refresh()
        case .stood: archive.stands.append(.now)
        case .focus(let minutes): changeFocus { $0.start(minutes: minutes, at: .now) }
        case .pauseFocus: changeFocus { $0.pause(at: .now) }
        case .resumeFocus: changeFocus { $0.resume(at: .now) }
        case .stopFocus: changeFocus { $0.stop(at: .now) }
        case .answer(let id, let allow):
            if allow, let action = waiting.first(where: { $0.id == id })?.action, action.kind.leavesTheApp, UIApplication.shared.applicationState != .active {
                reply.failure = "Este pedido abre outro app. Conclua no iPhone."
            } else { await decide(id, allow: allow) }
        case .ask(let agent, let text):
            if thinking != nil { reply.failure = "A equipe ainda está respondendo no iPhone." }
            else if let answer = await respond(to: text, in: .agent(agent)).last {
                if case .agent(let speaker) = answer.speaker { reply.text = answer.text; reply.speaker = speaker } else { reply.failure = answer.text }
            }
        }
        reply.snapshot = publishes ? snapshot : TeamSnapshot(erasedAt: Self.erasedAt)
        return reply
    }

    // MARK: Apagar

    /// Apaga tudo o que o app guardou neste iPhone. O que está no Calendário, nos Lembretes e na Saúde continua lá.
    func eraseEverything() throws {
        cancelReply()
        erased = true
        unread = []
        // A tela de confirmação ainda está aberta: a apresentação só volta em `restartOnboarding`.
        var empty = TeamArchive()
        empty.profile.finishedOnboarding = true
        archive = empty; finance = FinanceBook(); focus = FocusTimer()
        try archiveFile.delete(); try financeFile.delete(); try focusFile.delete(); try snapshotFile.delete()
        try? FileManager.default.removeItem(at: Self.exportURL)
        UserDefaults.standard.removeObject(forKey: "ocultaValores")
        Alerts.removeAll()
        Task { await FocusLive.sync(FocusTimer()) }
        WidgetCenter.shared.reloadAllTimelines()
        // O Watch pode estar desligado agora: a data segue nos próximos resumos até ele ver.
        UserDefaults.standard.set(Date.now, forKey: Self.erasedKey)
        watch?.push(TeamSnapshot(erasedAt: Self.erasedAt))
    }

    private static let erasedKey = "apagadoEm"
    private static var erasedAt: Date? { UserDefaults.standard.object(forKey: erasedKey) as? Date }

    func restartOnboarding() { profile.finishedOnboarding = false; erased = false }

    private static let exportURL = URL.temporaryDirectory.appending(path: "HeyChomp-meus-dados.json")

    /// Cópia legível de tudo o que o app guarda.
    func exportFile() throws -> URL {
        struct Export: Encodable { let team: TeamArchive; let finance: FinanceBook; let focus: FocusTimer }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        let url = Self.exportURL
        try encoder.encode(Export(team: archive, finance: finance, focus: focus)).write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}
