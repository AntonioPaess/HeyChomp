import SwiftUI
import WidgetKit

/// Estado do app inteiro. Tudo vem do aparelho: arquivos do app, Calendário, Lembretes e Saúde.
@MainActor
@Observable
final class AppModel {
    var archive: TeamArchive { didSet { save(archive, to: archiveFile); if archive.projects != oldValue.projects { cloud.touch() }; if archive.conversations != oldValue.conversations { talks.touch() }; if archive.journal != oldValue.journal { life.touch() } } }
    var finance: FinanceBook { didSet { save(finance, to: financeFile); publish(); if finance != oldValue { life.touch() } } }
    private(set) var focus: FocusTimer { didSet { save(focus, to: focusFile); if focus != oldValue { life.touch() } } }

    let agenda = AgendaService()
    let health = HealthService()
    let mac: MacLink
    let cloud: CloudSync
    let desk: CloudDesk
    let talks: CloudTalks
    let life: CloudLife
    let call = PhoneCall()
    /// O que o Mac contou de si, e o foco que está rodando nele.
    var board: CloudBoard? { didSet { if board != oldValue { publish() } } }
    var macFocus: CloudFocus?
    /// Falso no simulador e nos testes, onde não há iCloud.
    let usesCloud: Bool
    /// O que está com o Mac agora, por conversa.
    var macWork: [Conversation.Kind: MacWork] = [:] {
        didSet {
            // O widget do projeto acompanha quem foi chamado e em que passo está.
            let now = teams(.now).map(\.work)
            if now != toldWork { toldWork = now; publish() }
        }
    }
    @ObservationIgnored private var toldWork: [SnapshotTeam.Work?] = []
    /// O que o Mac faz por conta de pedidos feitos lá, e o que espera a pessoa.
    var macNow: MacNow? { didSet { if let macNow, !macNow.says(sameAs: oldValue) || macNow.date.timeIntervalSince(oldValue?.date ?? .distantPast) > 100 { publish() } else if macNow == nil, oldValue != nil { publish() } } }
    /// O Keep Awake do Mac, e o que a pessoa pediu e ele ainda não fez.
    var macPower: MacPower?
    var powerWish: PowerWish?
    /// As permissões do Mac já respondidas aqui, até ele confirmar.
    var saidHere: [String: Date] = [:] { didSet { publish() } }
    /// Respostas que acabaram de chegar e ainda vão se escrever na tela.
    var fresh: Set<UUID> = []
    /// O idioma em que a Apple já avisa este iPhone, e a última conversa em que o Mac respondeu ou precisou da pessoa.
    @ObservationIgnored var listening: Bool?
    @ObservationIgnored var lastFromMac: Conversation.Kind?
    var canReadArchive: Bool { !unread.contains(archiveFile.url) }
    var canReadMoney: Bool { !unread.contains(financeFile.url) }
    var canReadFocus: Bool { !unread.contains(focusFile.url) }

    /// Quem está pensando agora. Só uma resposta por vez.
    private(set) var thinking: Conversation.Kind? { didSet { if thinking == nil, oldValue != nil { Task { sendWaiting() } } } }
    /// O que a pessoa escreveu com uma resposta em andamento: vai na ordem, assim que ela termina.
    private(set) var waitingTexts: [Conversation.Kind: [String]] = [:]
    func isAnswering(_ kind: Conversation.Kind) -> Bool { macWork[kind] != nil || thinking == kind }
    func takeBack(_ index: Int, in kind: Conversation.Kind) -> String? {
        guard waitingTexts[kind]?.indices.contains(index) == true else { return nil }
        let text = waitingTexts[kind]?.remove(at: index)
        if waitingTexts[kind]?.isEmpty == true { waitingTexts[kind] = nil }
        return text
    }
    func sendWaiting() {
        for (kind, texts) in waitingTexts where !isBusy(kind) {
            guard let text = texts.first else { continue }
            _ = takeBack(0, in: kind)
            if !send(text, to: kind) { waitingTexts[kind, default: []].insert(text, at: 0) }
        }
    }
    private(set) var thinkingAgent: Agent?
    var saveProblem: String?

    @ObservationIgnored private let archiveFile: JSONFile<TeamArchive>
    @ObservationIgnored private let financeFile: JSONFile<FinanceBook>
    @ObservationIgnored private let focusFile: JSONFile<FocusTimer>
    @ObservationIgnored private let snapshotFile = JSONFile<TeamSnapshot>("resumo", shared: true)
    @ObservationIgnored private var watch: WatchLink?
    @ObservationIgnored private let watchEar = WatchEar()
    @ObservationIgnored private var reply: Task<Void, Never>?

    /// `folder` separa os arquivos dos testes e das prévias.
    init(folder: String = "", store: (any CloudStore)? = nil) {
        mac = MacLink(folder: folder)
        cloud = Self.cloud(folder, store ?? PrivateCloud())
        desk = Self.desk(folder, store ?? PrivateCloud(zone: PrivateCloud.asks))
        talks = Self.talks(folder, store ?? PrivateCloud(zone: PrivateCloud.talks))
        life = Self.life(folder, store ?? PrivateCloud(zone: PrivateCloud.life))
        usesCloud = store != nil || PrivateCloud.isAvailable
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
        read(archiveFile) { saved in
            archive = saved
            archive.conversations = saved.conversations.map { $0.repaired() }
        }
        read(financeFile) { finance = $0 }
        read(focusFile) { focus = $0 }
        if unread.isEmpty { if saveProblem == Self.unreadText { saveProblem = nil } } else { saveProblem = Self.unreadText }
    }
    private static let unreadText = tr("Não consegui abrir seus dados guardados. Eles continuam no iPhone e nada foi trocado. Feche e abra o app.", "I couldn't open your saved data. It is still on this iPhone and nothing was changed. Close and reopen the app.")

    private func save<Value: Codable>(_ value: Value, to file: JSONFile<Value>) {
        guard !unread.contains(file.url) else { return }
        do { try file.save(value) } catch { saveProblem = tr("Não consegui salvar no iPhone. Confira o espaço livre.", "I couldn't save on this iPhone. Check your free space.") }
    }

    // MARK: Ciclo de vida

    func start() {
        guard watch == nil else { return }
        watch = WatchLink { [weak self] command in await self?.answerWatch(command) ?? WatchReply(failure: tr("Abra o HeyChomp no iPhone.", "Open HeyChomp on your iPhone.")) }
        agenda.onChange = { [weak self] in
            guard let self else { return }
            publish()
            Task { await Alerts.events(self.agenda.events, on: self.profile.eventAlerts) }
        }
        health.onChange = { [weak self] in self?.publish() }
        health.onNews = { [weak self] in await self?.passHealthOn() }
        health.watchForNews()
        #if DEBUG
        // `-hearFile nome.wav`: transcreve um arquivo do aparelho, sem abrir o microfone.
        if let name = UserDefaults.standard.string(forKey: "hearFile") { Task { await SpeechText.review(name) } }
        #endif
        // O modelo de fala do idioma vem da Apple uma vez só; o relógio também usa.
        if profile.finishedOnboarding, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil { Task(priority: .utility) { await SpeechText.prepare() } }
        mac.onChange = { [weak self] in self?.publish() }
        serveCloud()
        serveDesk()
        serveTalks()
        serveLife()
        mac.health = { [weak self] in self?.healthForMac }
        mac.movedAt = { [weak self] in self?.health.movedAt }
        Task { await agenda.watchForChanges() }
    }

    /// Ao abrir e ao voltar para o app.
    func refresh() async {
        reopen(unread)
        focus.settle(at: .now)
        await FocusLive.sync(focus)
        await agenda.reload()
        await health.reload()
        await health.readMovement()
        await planStands()
        publish()
        // Não segura quem chamou: o Mac pode estar longe.
        Task { await mac.sync(force: false) }
    }

    /// O Saúde avisou de medida nova, com o app aberto ou fechado: relê e leva ao Mac, se ele estiver perto.
    private func passHealthOn() async {
        await health.reload()
        await health.readMovement()
        await planStands()
        if mac.isLinked, mac.sharesHealth { await mac.sync(quiet: true) }
    }

    /// Com o app aberto, iPhone e Mac se conferem a cada meio minuto. Fechado, quem acorda o app é o iOS.
    func keepUp() async {
        while !Task.isCancelled {
            await syncCloud()
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }
            await passHealthOn()
            if mac.isLinked, !mac.sharesHealth { await mac.sync(quiet: true) }
        }
    }

    /// Ao abrir, a cada meio minuto e ao sair do app.
    func syncCloud() async {
        guard usesCloud else { return }
        await cloud.sync()
        await keepListening()
        // Desligado, aqui ou em outro aparelho: o que esperava o Mac não espera mais.
        if !cloud.isOn, !macWork.isEmpty || !desk.asks.isEmpty || macNow != nil || macPower != nil { for kind in macWork.keys { stopMac(kind) }; desk.reset(); macNow = nil; macPower = nil; powerWish = nil }
        if cloud.isOn { await talks.sync() } else if talks.memory.known != nil { talks.reset() }
        if cloud.isOn { await life.sync() } else if !life.memory.items.isEmpty || !life.memory.outbox.isEmpty { life.reset() }
    }

    /// Quem andou há pouco não recebe o próximo "que tal levantar".
    private func planStands() async {
        if profile.standReminders { await Alerts.stand(true, movedAt: health.movedAt) }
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

    /// Os minutos feitos no Mac entram na conta do dia.
    func takeFocus(elsewhere days: [String: Int]) {
        guard canReadFocus, (focus.elsewhere ?? [:]) != days else { return }
        focus.elsewhere = days
        publish()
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
            update(action.id) { $0.state = .failed((error as? LocalizedError)?.errorDescription ?? tr("Não consegui fazer isso agora.", "I couldn't do that right now.")) }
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
        } catch { update(action.id) { $0.state = .failed(tr("Não consegui desfazer.", "I couldn't undo that.")) } }
    }

    private func open(_ address: String) async throws {
        guard let url = URL(string: address), await UIApplication.shared.open(url) else {
            throw TeamBrain.Failure(errorDescription: tr("O iPhone não abriu o app para isso.", "The iPhone didn't open the app for this."))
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
        stopMac(kind, saying: false)
        if let talk = talk(of: kind) { talks.forget([talk]) }
        archive.conversations.removeAll { $0.kind == kind }
        publish()
    }

    func append(_ message: ChatMessage, to kind: Conversation.Kind) {
        if let index = archive.conversations.firstIndex(where: { $0.kind == kind }) { archive.conversations[index].messages.append(message) }
        else { archive.conversations.append(Conversation(kind: kind, messages: [message], thread: Self.newThread(kind))) }
    }

    /// Falso quando não dá para mandar agora: o texto continua no campo.
    @discardableResult func send(_ text: String, to kind: Conversation.Kind) -> Bool {
        if isAnswering(kind) { waitingTexts[kind, default: []].append(text); return true }
        let place = place(text, kind)
        if place != .here {
            guard macWork[kind] == nil else { return false }
            let both = place == .both && thinking == nil && TeamBrain.problem == nil, asked = askMac(text, in: kind, healthHere: both)
            if both, let asked { reply = Task { _ = await respondHere(to: text, in: kind, asked: asked, healthOnly: true) } }
            return true
        }
        guard thinking == nil else { return false }
        reply = Task { _ = await respondHere(to: text, in: kind) }
        return true
    }

    /// O Mac não atendeu: a pergunta que já está na conversa é respondida por aqui.
    func answerHere(_ kind: Conversation.Kind) {
        guard thinking == nil, let ask = macWork[kind]?.ask else { return }
        stopMac(kind, saying: false)
        reply = Task { _ = await respondHere(to: ask.text, in: kind, asked: ask.line.flatMap(UUID.init(uuidString:))) }
    }

    func cancelReply() { reply?.cancel() }
    func stop(_ kind: Conversation.Kind) { if macWork[kind] != nil { stopMac(kind) } else if thinking == kind { cancelReply() } }

    /// Guarda o pedido, escolhe quem responde e guarda a resposta. Devolve o que foi respondido.
    /// `here` não chama o Mac: o relógio espera pouco.
    func respond(to raw: String, in kind: Conversation.Kind, here: Bool = false) async -> [ChatMessage] {
        let place = here ? .here : place(raw, kind)
        if place != .here {
            let both = place == .both && thinking == nil && TeamBrain.problem == nil, asked = askMac(raw, in: kind, healthHere: both)
            let known = Set(conversation(kind).messages.map(\.id))
            if both, let asked { _ = await respondHere(to: raw, in: kind, asked: asked, healthOnly: true) }
            while let work = macWork[kind], !Task.isCancelled {
                // Quem está falando não espera um Mac desligado.
                if canAnswerHere(kind), thinking == nil, work.reply == nil, Date.now.timeIntervalSince(work.ask.date) > 25 {
                    stopMac(kind, saying: false)
                    return await respondHere(to: raw, in: kind, asked: work.ask.line.flatMap(UUID.init(uuidString:)))
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
            return conversation(kind).messages.filter { !known.contains($0.id) }
        }
        return await respondHere(to: raw, in: kind)
    }

    /// `asked` é a pergunta que já está na conversa. `healthOnly`: o resto do pedido está com o Mac.
    private func respondHere(to raw: String, in kind: Conversation.Kind, asked: UUID? = nil, healthOnly: Bool = false) async -> [ChatMessage] {
        let text = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
        guard !text.isEmpty, thinking == nil else { return [] }
        let history = conversation(kind).messages.filter { $0.speaker != .notice && $0.id != asked }
        thinking = kind
        if asked == nil { append(ChatMessage(speaker: .person, text: text, date: .now), to: kind) }
        defer { thinking = nil; thinkingAgent = nil; publish() }

        if let problem = TeamBrain.problem { return [await quickAnswer(to: text, in: kind) ?? note(problem, in: kind)] }
        var answers: [ChatMessage] = []
        // Em rodada ninguém precisa da saúde nem de ferramenta, a não ser que a pessoa tenha pedido os números.
        let round = kind == .team && TeamField.asksEveryone(text), light = round && !TeamField.asksMeasures(text)
        do {
            let workers = healthOnly ? [.agent(.rita)] : try await speakers(for: text, in: kind)
            for worker in workers {
                // Numa conversa particular quem fala é sempre o dono dela; o especialista só empresta dados e ferramentas.
                let speaker = owner(of: kind) ?? worker, helper: Agent? = if case .agent(let agent) = worker { agent } else { nil }
                try Task.checkCancellation()
                if case .agent(let agent) = speaker { thinkingAgent = agent }
                // O treino que acabou agora também conta.
                if helper == .rita, !light { await health.reload(); await health.readMovement() }
                let said = answers.filter { $0.speaker != .notice }, before = said.last.map { name(of: $0.speaker) }
                // O modelo daqui é pequeno: recebe só o trecho de saúde, sem a conversa, para não falar do que o Mac está fazendo.
                let part = healthOnly ? TeamField.healthPart(of: text) ?? text : text
                let limits = healthOnly ? tr("\nResponda só sobre saúde, sono e treinos. Outra pessoa cuida do resto: não fale de agenda, lembretes nem eventos, e não cite nomes da equipe.", "\nAnswer only about health, sleep and training. Someone else handles the rest: don't talk about the calendar, reminders or events, and don't mention team names.")
                    : round ? "\n" + TeamRound.rule(after: before)
                    : kind == .team && workers.count > 1 ? "\n" + TeamRound.share(after: before) : ""
                let earlier = healthOnly ? [] : light ? (history + said).filter { !$0.mayHoldHealth } : history + said
                func ask(_ earlier: [ChatMessage]) async throws -> TeamBrain.Answer {
                    try await TeamBrain.answer(part, instructions: instructions(for: worker, speaking: speaker, health: !light) + limits, history: earlier,
                                               names: { [unowned self] in self.name(of: $0.speaker) }, tools: healthOnly || light ? nil : helper, holdsHealth: helper == .rita && !light)
                }
                var answer: TeamBrain.Answer
                do { answer = try await ask(earlier) } catch let error where round && !(error is CancellationError) {
                    // O filtro da Apple às vezes recusa uma conversa comum. Tenta com a última fala, depois sem nenhuma; se não der, os outros seguem.
                    var again = try? await ask(Array(earlier.suffix(1)))
                    if again == nil, !Task.isCancelled { again = try? await ask([]) }
                    guard let again else {
                        try Task.checkCancellation()
                        answers.append(note(tr("\(name(of: speaker)) não conseguiu falar agora.", "\(name(of: speaker)) couldn't speak right now."), in: kind))
                        continue
                    }
                    answer = again
                }
                if healthOnly { answer.text = HealthReply.only(answer.text) }
                if helper == .rita, speaker != worker, let wrong = TeamField.mistaken(in: text).flatMap(Agent.init(rawValue:)) { answer.text = HealthReply.correction(wrong) + "\n\n" + answer.text }
                try Task.checkCancellation()
                let message = ChatMessage(speaker: speaker, text: answer.text, date: .now, actions: answer.actions, helper: speaker == worker ? nil : helper, withoutHealth: light && helper == .rita ? true : nil)
                append(message, to: kind)
                answers.append(message)
                for action in answer.actions where !profile.autonomy.asks(for: action.kind) { await run(action) }
            }
        } catch is CancellationError {
            answers.append(note(tr("Você parou a resposta.", "You stopped the reply."), in: kind))
        } catch {
            let quick = answers.isEmpty ? await quickAnswer(to: text, in: kind) : nil
            answers.append(quick ?? note((error as? LocalizedError)?.errorDescription ?? tr("Não consegui responder agora.", "I couldn't answer right now."), in: kind))
        }
        return answers
    }

    /// Quando o modelo não está disponível ou falha, dois pedidos simples ainda funcionam de verdade.
    private func quickAnswer(to text: String, in kind: Conversation.Kind) async -> ChatMessage? {
        guard let action = QuickRequest.parse(text) else { return nil }
        let speaker: Speaker = switch kind {
        case .bot(let id): .bot(id)
        case .project(let id): project(id)?.bots.first.map { .bot($0.id) } ?? .agent(action.agent)
        default: owner(of: kind) ?? .agent(action.agent)
        }
        let message = ChatMessage(speaker: speaker, text: tr("Entendi assim:", "Here is what I understood:"), date: .now, actions: [action])
        append(message, to: kind)
        if !profile.autonomy.asks(for: action.kind) { await run(action) }
        return message
    }

    private func note(_ text: String, in kind: Conversation.Kind) -> ChatMessage {
        let message = ChatMessage(speaker: .notice, text: text, date: .now)
        append(message, to: kind)
        return message
    }

    /// O agente da conversa particular. Grupos não têm dono.
    private func owner(of kind: Conversation.Kind) -> Speaker? { kind.agent.map { .agent($0) } }

    /// Um agente responde na conversa dele. No Chomp e nos grupos, o Chomp escolhe, ou a pessoa com @.
    private func speakers(for text: String, in kind: Conversation.Kind) async throws -> [Speaker] {
        let called = called(in: text, kind)
        // "Conversem entre si, começando por @Chomp": o citado começa, e não fala pelos outros.
        if kind == .team, TeamField.asksEveryone(text) { return TeamRound.order(members(of: kind).map(\.speaker), called: called.map(\.speaker)) }
        if !called.isEmpty { return called.map(\.speaker) }
        switch kind {
        case .agent(.chomp), .chat(.chomp, _), .team:
            // A pessoa citou o nome errado: o assunto decide.
            let picked = TeamField.mistaken(in: text) != nil ? [.rita] : try await TeamBrain.route(text, limit: kind == .team ? 3 : 1)
            for agent in picked where agent != .chomp { archive.handoffs.append(Handoff(agent: agent, text: text, date: .now)) }
            return picked.map(Speaker.agent)
        case .agent(let agent), .chat(let agent, _): return [.agent(agent)]
        case .bot(let id): return [.bot(id)]
        case .project(let id):
            return (project(id)?.bots.prefix(1) ?? []).map { .bot($0.id) }
        }
    }

    struct Member: Identifiable, Hashable { let id: String, name: String, speaker: Speaker }

    /// Quem dá para marcar com @ nesta conversa.
    func members(of kind: Conversation.Kind) -> [Member] {
        switch kind {
        case .agent(.chomp), .chat(.chomp, _), .team: Agent.allCases.map { Member(id: $0.rawValue, name: $0.name, speaker: .agent($0)) }
        case .project(let id): (project(id)?.bots ?? []).map { Member(id: $0.id.uuidString, name: $0.name, speaker: .bot($0.id)) }
        case .agent, .chat, .bot: []
        }
    }

    /// Os marcados, na ordem em que foram escritos. Todos respondem.
    func called(in text: String, _ kind: Conversation.Kind) -> [Member] {
        let members = members(of: kind)
        return GroupMention.called(in: text, among: members.map(\.name)).compactMap { name in members.first { $0.name == name } }
    }

    func project(_ id: UUID) -> Project? { archive.projects.first { $0.id == id } }
    func project(of bot: UUID) -> Project? { archive.projects.first { $0.bots.contains { $0.id == bot } } }

    /// Quantas vezes o bot respondeu, em particular e no grupo.
    func answers(of bot: UUID) -> Int {
        archive.conversations.reduce(0) { $0 + $1.messages.count { $0.speaker == .bot(bot) } }
    }

    /// A última mensagem do projeto, no grupo ou com um bot.
    func lastTalk(in project: Project) -> Date? {
        ([.project(project.id)] + project.bots.map { .bot($0.id) }).compactMap { conversation($0).messages.last?.date }.max()
    }

    func deleteProject(_ id: UUID) {
        cloud.deleted(id.uuidString)
        clear(.project(id))
        project(id)?.bots.forEach { clear(.bot($0.id)) }
        archive.projects.removeAll { $0.id == id }
    }

    func deleteBot(_ id: UUID) {
        clear(.bot(id))
        for index in archive.projects.indices { archive.projects[index].bots.removeAll { $0.id == id } }
    }

    func bot(_ id: UUID) -> Bot? { archive.projects.lazy.flatMap(\.bots).first { $0.id == id } }

    func name(of speaker: Speaker) -> String {
        switch speaker {
        case .person: userName.isEmpty ? tr("Pessoa", "Person") : userName
        case .agent(let agent): agent.name
        case .bot(let id): bot(id)?.name ?? "Bot"
        case .notice: tr("Aviso", "Notice")
        }
    }

    func title(of kind: Conversation.Kind) -> String {
        switch kind {
        case .agent(let agent): agent.name
        case .chat(let agent, _): conversation(kind).messages.first { $0.speaker == .person }.map { "\(agent.name) · \($0.text.prefix(40))" } ?? agent.name
        case .team: tr("Equipe toda", "Whole team")
        case .bot(let id): bot(id)?.name ?? tr("Bot apagado", "Deleted bot")
        case .project(let id): archive.projects.first { $0.id == id }?.name ?? tr("Projeto apagado", "Deleted project")
        }
    }

    // MARK: O que cada um sabe

    private func instructions(for speaker: Speaker, speaking: Speaker, health: Bool = true) -> String {
        let now = Date.now
        let words = AppLanguage.english ? """
        It is \(now.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute().locale(AppLanguage.locale))). Today in yyyy-MM-dd: \(FinanceSummary.dayKey(now, .current)).
        Answer in English, in up to three sentences, direct and warm. Don't use dashes or emoji.
        \(PlainReply.rule)
        Use only the data below and what the person says. If something is missing, say you don't have it. Never make up a number, an appointment or a result.
        You only do things through a tool. With no tool for the request, say what you can't do.
        \(userName.isEmpty ? "You don't know the person's name, so don't address them by one." : "The person's name is \(userName).")\(profile.likes.isEmpty ? "" : " Likes: \(profile.likes.joined(separator: ", ")).")\(profile.dislikes.isEmpty ? "" : " Wants to be spared from: \(profile.dislikes.joined(separator: ", ")).")
        """ : """
        Agora é \(now.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute().locale(AppLanguage.locale))). Hoje em aaaa-MM-dd: \(FinanceSummary.dayKey(now, .current)).
        Responda em português do Brasil, em até três frases, direto e com calor humano. Não use travessão nem emoji.
        \(PlainReply.rule)
        Use só os dados abaixo e o que a pessoa disser. Se faltar um dado, diga que não tem. Nunca invente número, compromisso ou resultado.
        Você só faz algo por uma ferramenta. Sem ferramenta para o pedido, diga o que não consegue.
        \(userName.isEmpty ? "Você não sabe o nome da pessoa, então não a chame por nome." : "A pessoa se chama \(userName).")\(profile.likes.isEmpty ? "" : " Gosta de: \(profile.likes.joined(separator: ", ")).")\(profile.dislikes.isEmpty ? "" : " Quer se livrar de: \(profile.dislikes.joined(separator: ", ")).")
        """
        let base = words + DisplayUnits().instruction
        switch speaker {
        case .agent(let agent):
            if speaking != speaker {
                return tr("Você é \(name(of: speaking)), da equipe HeyChomp, e fala com a pessoa numa conversa só de vocês. Responda você mesmo, em seu nome. Neste pedido, use o que \(agent.name) sabe, que cuida de \(TeamBrain.job(agent)).\n\(base)\n\(facts(for: agent, health: health))", "You are \(name(of: speaking)), from the HeyChomp team, talking with the person one on one. Answer yourself, in your own name. For this request, use what \(agent.name) knows, who takes care of \(TeamBrain.job(agent)).\n\(base)\n\(facts(for: agent, health: health))")
            }
            return tr("Você é \(agent.name), da equipe HeyChomp. Cuida de \(TeamBrain.job(agent)).\n\(base)\n\(facts(for: agent, health: health))", "You are \(agent.name), from the HeyChomp team. You take care of \(TeamBrain.job(agent)).\n\(base)\n\(facts(for: agent, health: health))")
        case .bot(let id):
            guard let bot = bot(id) else { return base }
            let project = project(of: id), about = project?.about ?? ""
            let place = project.map { about.isEmpty ? $0.name : "\($0.name) (\(about))" } ?? ""
            return tr("Você é \(bot.name), um bot criado pela pessoa para o projeto \(place). Seu trabalho: \(bot.job)\nVocê só conversa: não tem ferramentas neste aparelho.\n\(base)", "You are \(bot.name), a bot this person created for the project \(place). Your job: \(bot.job)\nYou only talk: you have no tools on this device.\n\(base)")
        default: return base
        }
    }

    /// Dados de verdade, em texto curto.
    private func facts(for agent: Agent, health withHealth: Bool = true) -> String {
        let now = Date.now
        switch agent {
        case .gantt:
            guard agenda.canReadCalendar else { return tr("Você ainda não tem acesso ao Calendário.", "You don't have access to Calendar yet.") }
            let events = agenda.events.filter { $0.end > now }.prefix(10).map { "- \(Clock.day($0.start)) \($0.isAllDay ? tr("dia todo", "all day") : Clock.time($0.start)): \($0.title.prefix(60))" }
            let tasks = archive.journal.filter { $0.kind == .task && $0.state == .open }.suffix(8).map { "- \($0.text.prefix(60))" }
            return tr("Próximos eventos:\n\(events.isEmpty ? "nenhum em 14 dias" : events.joined(separator: "\n"))\nTarefas abertas do diário:\n\(tasks.isEmpty ? "nenhuma" : tasks.joined(separator: "\n"))", "Upcoming events:\n\(events.isEmpty ? "none in 14 days" : events.joined(separator: "\n"))\nOpen journal tasks:\n\(tasks.isEmpty ? "none" : tasks.joined(separator: "\n"))")
        case .rita:
            let data = insights
            var lines = [tr("Foco hoje: \(Clock.span(minutes: focus.minutes(on: now, now: now))) de \(Clock.span(minutes: focus.dailyGoal)).", "Focus today: \(Clock.span(minutes: focus.minutes(on: now, now: now))) of \(Clock.span(minutes: focus.dailyGoal)).")]
            guard withHealth else { return lines.joined() + tr(" Você não recebeu nenhum dado do corpo nesta conversa: não cite sono, passos nem treinos em números.", " You were given no body data in this conversation: don't quote sleep, steps or workouts in numbers.") }
            // Só o modelo do aparelho vê os dados do app Saúde; para a nuvem eles não vão.
            guard TeamBrain.answersOnDevice else {
                return lines.joined() + tr(" Você não recebeu sono, passos nem prontidão: esses dados não saem do iPhone, e o modelo do aparelho não está disponível agora. Se perguntarem, diga isso. Você não é médica: em sintoma ou dor, sugira procurar um profissional.",
                    " You were not given sleep, steps or readiness: that data never leaves the iPhone, and the on-device model isn't available right now. If asked, say so. You are not a doctor: for symptoms or pain, suggest seeing a professional.")
            }
            lines += data.brief(aerobic: health.aerobic, pulse: health.pulse, weight: health.weight, facts: health.facts, AppLanguage.english)
            if health.asksForMovement { lines.append(tr("Faltam dados do Fitness, como gasto em repouso e anéis: a pessoa libera em \"Completar os dados\", na sua página.", "Fitness data such as resting calories and rings is missing: the person allows it in \"Complete the data\" on your page.")) }
            if let moved = health.movedAt { lines.append(tr("Andou ou ficou de pé pela última vez às \(Clock.time(moved)).", "Last walked or stood at \(Clock.time(moved)).")) }
            if !health.hasData { lines.append(tr("Você não tem dados do app Saúde.", "You have no data from the Health app.")) }
            return lines.joined(separator: "\n") + tr("\nVocê não é médica: em sintoma ou dor, sugira procurar um profissional.", "\nYou are not a doctor: for symptoms or pain, suggest seeing a professional.")
        case .elinor:
            guard !finance.isEmpty else { return tr("Você ainda não tem nenhum extrato nem conta cadastrada.", "You have no statement or account yet.") }
            let summary = FinanceSummary(book: finance, english: AppLanguage.english)
            var lines: [String] = []
            if let free = summary.free { lines.append(tr("Livre até o salário: \(Money.shown(free)).", "Free until payday: \(Money.shown(free)).")) }
            if !summary.checking.isEmpty { lines.append(tr("Em conta: \(Money.shown(summary.inAccount)).", "In account: \(Money.shown(summary.inAccount)).")) }
            lines.append(tr("Gasto no mês: \(Money.shown(summary.spentThisMonth)).", "Spent this month: \(Money.shown(summary.spentThisMonth))."))
            lines += summary.spending(inMonthOf: now).prefix(6).map { "\($0.category.shown): \(Money.shown($0.spent))." }
            lines += summary.upcoming.prefix(6).map { tr("A pagar \(Clock.day($0.date)): \($0.title.prefix(40)), \(Money.shown($0.amount)).", "Due \(Clock.day($0.date)): \($0.title.prefix(40)), \(Money.shown($0.amount)).") }
            return lines.joined(separator: " ") + tr(" Você só lê: não paga, não transfere e não recomenda investimento.", " You only read: you don't pay, transfer or recommend investments.")
        case .ada: return tr("Neste iPhone você só conversa sobre código. Não vê repositórios nem roda nada.", "On this iPhone you only talk about code. You can't see repositories or run anything.")
        case .toni: return tr("Você não compra, não reserva e não paga. Você prepara ligação, mensagem ou busca no Mapas, e a pessoa conclui.", "You don't buy, book or pay. You prepare a call, a message or a Maps search, and the person finishes it.")
        case .chomp: return tr("Outros da equipe: \(Agent.specialists.map { "\($0.name) (\(TeamBrain.job($0)))" }.joined(separator: "; ")).", "Others on the team: \(Agent.specialists.map { "\($0.name) (\(TeamBrain.job($0)))" }.joined(separator: "; ")).")
        }
    }

    // MARK: Resumos

    var insights: HealthInsights { HealthInsights(days: health.days, workouts: health.workouts, sleepGoal: profile.sleepGoalMinutes, now: .now) }

    var snapshot: TeamSnapshot {
        let now = Date.now, summary = FinanceSummary(book: finance, english: AppLanguage.english), today = insights.today
        var value = TeamSnapshot(userName: userName, updatedAt: now, events: Array(agenda.events.filter { $0.end > now }.prefix(8)), focus: focus,
                                 requests: waiting.map { PendingRequest(id: $0.id, agent: $0.action.agent, title: $0.action.verb, detail: [$0.action.title, $0.action.detail].filter { !$0.isEmpty }.joined(separator: " · ")) },
                                 sleepMinutes: today?.sleepMinutes, steps: today?.steps, canChat: TeamBrain.problem == nil)
        value.erasedAt = Self.erasedAt
        // Só o que a semana usa vai para o Watch e os widgets.
        value.focus.sessions = focus.sessions.filter { now.timeIntervalSince($0.start) < 7 * 86_400 }
        value.focus.elsewhere = focus.elsewhere?.filter { $0.key >= FinanceSummary.dayKey(now.addingTimeInterval(-7 * 86_400), .current) }
        if !finance.transactions.isEmpty { value.spentToday = Money.shown(summary.spentToday) }
        value.freeUntilPayday = summary.free.map { Money.shown($0) }
        if let budget = summary.monthlyBudget, budget > 0 { value.budgetProgress = min(1, Money.double(summary.spentInPlan(inMonthOf: .now)) / Money.double(budget)) }
        value.nextPayment = summary.upcoming.first.map { "\($0.title) · \(Clock.day($0.date))" }
        if !finance.transactions.isEmpty {
            value.spentMonth = Money.shown(summary.spentThisMonth)
            value.spentWeek = (0..<7).reversed().map { back in Calendar.current.date(byAdding: .day, value: -back, to: now).map { max(0, Money.double(summary.spent(on: $0))) } ?? 0 }
        }
        value.bills = summary.upcoming.prefix(3).map { SnapshotRow(title: $0.title, detail: "\(Money.shown($0.amount, cents: true)) · \(Clock.day($0.date))") }
        value.reminders = agenda.reminders.prefix(3).map { item in SnapshotRow(title: item.title, detail: item.due.map { "\(Clock.day($0)), \(Clock.time($0))" } ?? tr("sem horário", "no time")) }
        value.tasks = archive.journal.filter { $0.kind == .task && $0.state == .open && Calendar.current.isDate($0.day, inSameDayAs: now) }.prefix(3).map { SnapshotRow(title: $0.text) }
        value.handedToday = archive.handoffs.filter { Calendar.current.isDate($0.date, inSameDayAs: now) }.count
        value.handoffs = Dictionary(grouping: archive.handoffs.filter { now.timeIntervalSince($0.date) < 7 * 86_400 }, by: \.agent).map { AgentCount(agent: $0.key, count: $0.value.count) }
            .sorted { ($1.count, $0.agent.name) < ($0.count, $1.agent.name) }
        value.lastHandoffs = archive.handoffs.suffix(3).reversed().map { SnapshotRow(title: String($0.text.prefix(90)), detail: "\($0.agent.name) · \(Clock.ago($0.date, now: now))", agent: $0.agent) }
        value.done = archive.conversations.flatMap(\.messages).sorted { $0.date > $1.date }.flatMap(\.actions).filter { $0.agent == .toni && $0.state == .done }.prefix(3).map { SnapshotRow(title: $0.title, detail: $0.doneText) }
        if let usage = macUsage {
            if let week = usage.pane(days: 7, provider: nil) { value.aiWeek = week.cost ?? UsageWords.compact(week.tokens) + " tokens"; value.aiAt = usage.readAt }
            value.aiLimits = usage.limits.sorted { $0.used > $1.used }.prefix(4).map { SnapshotGauge(title: $0.title, part: $0.used) }
        }
        if let board {
            let news = SnapshotRow.mac(board, macNow, bot: { self.bot($0) })
            value.working = news.working; value.latest = news.latest; value.macAt = news.at
        }
        value.permits = permits()
        value.macLink = cloud.isOn ? macNow?.mac : nil
        value.projects = archive.projects.prefix(4).map { SnapshotRow(title: $0.name, detail: $0.bots.count == 1 ? "1 bot" : "\($0.bots.count) bots") }
        value.teams = teams(now)
        if health.days.isEmpty {
            // Ainda não leu a Saúde desde que abriu (iPhone bloqueado): vale o resumo de hoje, se houver.
            if let saved = snapshotFile.load(), Calendar.current.isDate(saved.updatedAt, inSameDayAs: now) { value.vitals = saved.vitals; value.sleepMinutes = saved.sleepMinutes; value.steps = saved.steps }
        } else if health.hasData { value.vitals = vitals(now) }
        return value
    }

    /// Quem trabalha em cada projeto: primeiro o pedido feito daqui, com o passo de agora, depois o que o Mac contou.
    private func teams(_ now: Date) -> [SnapshotTeam] {
        func short(_ text: String?) -> String { String((text ?? "").replacingOccurrences(of: "\n", with: " ").prefix(60)) }
        return archive.projects.prefix(8).map { project in
            var team = SnapshotTeam(id: project.id, name: project.name, bots: project.bots.map { .init(id: $0.id, name: $0.name, color: $0.color, trait: $0.trait) })
            let ids = Set(project.bots.map(\.id))
            for (kind, work) in macWork {
                var bot = work.reply?.bot.flatMap(UUID.init(uuidString:))
                if case .bot(let id) = kind { bot = bot ?? id }
                guard let bot, ids.contains(bot) else { continue }
                team.work = .init(bot: bot, steps: [short(work.ask.text), work.permits.isEmpty ? short(work.reply?.step ?? tr("pensando", "thinking")) : tr("precisa de você", "needs you")], date: work.ask.date)
            }
            if team.work == nil, let work = macWorks.first(where: { UUID(uuidString: $0.who).map(ids.contains) ?? false }), let id = UUID(uuidString: work.who) {
                let asks = macNeeds.contains { $0.permit.bot == work.who }
                team.work = .init(bot: id, steps: [work.text.map(short) ?? tr("trabalhando no Mac", "working on the Mac"), asks ? tr("precisa de você", "needs you") : work.step.map(short) ?? tr("trabalhando", "working")], date: work.since, seen: macNow?.date)
            }
            if team.work == nil, let done = macNow?.done, !done.failed, let id = UUID(uuidString: done.who), ids.contains(id), now.timeIntervalSince(done.date) < 600 {
                team.work = .init(bot: id, steps: [short(done.text ?? tr("terminou no Mac", "finished on the Mac"))], isDone: true, date: done.date)
            }
            if team.work == nil, (board?.date ?? .distantPast) > (macNow?.date ?? .distantPast), let row = board?.running.first(where: { UUID(uuidString: $0.who).map(ids.contains) ?? false }), let id = UUID(uuidString: row.who) {
                team.work = .init(bot: id, steps: [short(row.text), tr("trabalhando", "working")], date: row.date ?? now)
            }
            if team.work == nil, let row = board?.latest.first(where: { UUID(uuidString: $0.who).map(ids.contains) ?? false && $0.failed != true }), let id = UUID(uuidString: row.who), let date = row.date, now.timeIntervalSince(date) < 600 {
                team.work = .init(bot: id, steps: [short(row.text)], isDone: true, date: date)
            }
            return team
        }
    }

    /// Tudo o que a Rita lê, para o Mac da pessoa. Sem leitura desde que abriu, nada vai: o quadro vazio apagaria o de lá.
    private var healthForMac: HealthSnapshot? {
        guard health.hasData else { return nil }
        return HealthSnapshot(device: UIDevice.current.name, readAt: .now, timeZone: TimeZone.current.identifier, sleepGoal: profile.sleepGoalMinutes, stepGoal: profile.stepGoal,
                              days: health.days, workouts: health.workouts, aerobic: health.aerobic, weight: health.weight, facts: health.facts)
    }

    private func vitals(_ now: Date) -> Vitals {
        let data = insights, last = health.workouts.first
        return Vitals(heart: health.pulse.map { Int($0.value.rounded()) }, heartAt: health.pulse?.date, resting: health.lastResting.map { Int($0.value.rounded()) },
                      variability: data.today?.variability.map { Int($0.rounded()) }, readiness: data.readiness, energy: data.today?.energy,
                      trainingMinutes: health.workouts.isEmpty ? nil : Int(data.trainingWeek.current),
                      lastWorkout: last.map { SnapshotRow(title: $0.activity.title(AppLanguage.english), detail: "\(Clock.span(minutes: $0.minutes)) · \(Clock.day($0.start))") },
                      sleepWeek: data.lastDays(7).map { $0?.sleepMinutes }, sleepGoal: profile.sleepGoalMinutes, stepGoal: profile.stepGoal)
    }

    /// Depois de apagar tudo, agenda e saúde ainda estão na memória: nada sai até a pessoa refazer a apresentação.
    private var publishes: Bool { !isOpening && !erased && profile.finishedOnboarding }
    @ObservationIgnored private var erased = false
    /// Lendo os arquivos: um resumo sem agenda nem saúde apagaria o dos widgets.
    @ObservationIgnored private var isOpening = true

    /// O que os widgets receberam por último.
    @ObservationIgnored private var shown: TeamSnapshot?

    private func publish() {
        guard publishes else { return }
        let value = snapshot
        try? snapshotFile.save(value)
        // O iOS dá uma cota de atualizações por dia: redesenhar o mesmo conteúdo a gastaria à toa.
        var same = value; same.updatedAt = shown?.updatedAt ?? value.updatedAt
        if same != shown { shown = value; WidgetCenter.shared.reloadAllTimelines() }
        watch?.push(value)
    }

    // MARK: Watch

    private func answerWatch(_ command: WatchCommand) async -> WatchReply {
        var reply = WatchReply()
        switch command {
        // Muitas partes por segundo: devolve só o texto, sem montar o resumo de novo.
        case .hear(let sound): return await watchEar.hear(sound)
        case .refresh: await refresh()
        case .stood: archive.stands.append(.now)
        case .focus(let minutes): changeFocus { $0.start(minutes: minutes, at: .now) }
        case .pauseFocus: changeFocus { $0.pause(at: .now) }
        case .resumeFocus: changeFocus { $0.resume(at: .now) }
        case .stopFocus: changeFocus { $0.stop(at: .now) }
        case .answer(let id, let allow):
            if allow, let action = waiting.first(where: { $0.id == id })?.action, action.kind.leavesTheApp, UIApplication.shared.applicationState != .active {
                reply.failure = tr("Este pedido abre outro app. Conclua no iPhone.", "This request opens another app. Finish it on your iPhone.")
            } else { await decide(id, allow: allow) }
        case .permit(let id, let allow): await answerNotice(id, allow: allow)
        case .ask(let agent, let text):
            if thinking != nil { reply.failure = tr("A equipe ainda está respondendo no iPhone.", "The team is still answering on your iPhone.") }
            else if let answer = await respond(to: text, in: .agent(agent), here: true).last {
                reply.helper = answer.helper
                if case .agent(let speaker) = answer.speaker { reply.text = answer.text; reply.speaker = speaker } else { reply.failure = answer.text }
            }
        }
        reply.snapshot = publishes ? snapshot : TeamSnapshot(erasedAt: Self.erasedAt)
        return reply
    }

    // MARK: Apagar

    /// Em que pé está a exclusão. A tela só diz que apagou em `.done`.
    enum Erasure: Equatable {
        enum Failure: Error, Equatable {
            case cloud(CloudProblem), device
            var message: String {
                switch self {
                case .cloud(.offline): tr("Sem conexão com o iCloud. Seus dados continuam neste iPhone. Confira a internet e tente de novo.", "No connection to iCloud. Your data is still on this iPhone. Check your internet and try again.")
                case .cloud: tr("Não consegui apagar tudo do iCloud. Seus dados continuam neste iPhone. Tente de novo.", "I couldn't delete everything from iCloud. Your data is still on this iPhone. Try again.")
                case .device: tr("Não consegui apagar tudo deste iPhone. Tente de novo.", "I couldn't delete everything from this iPhone. Try again.")
                }
            }
        }
        case idle, working, failed(Failure)
        /// `cloudLeft`: sem conta do iCloud neste iPhone, uma cópia antiga pode continuar lá.
        case done(cloudLeft: Bool)
    }
    private(set) var erasure = Erasure.idle
    @ObservationIgnored private var erasing: Task<Void, any Error>?

    /// Apaga do iCloud, espera ele confirmar e só então apaga deste iPhone: numa falha, nada some daqui e dá
    /// para tentar de novo. Pedir outra vez no meio espera a mesma exclusão.
    func eraseEverything() async throws {
        if let erasing { return try await erasing.value }
        erasure = .working
        let work = Task {
            defer { erasing = nil }
            do { erasure = .done(cloudLeft: try await eraseCloud()) } catch {
                erasure = .failed(error as? Erasure.Failure ?? .device)
                throw error
            }
        }
        erasing = work
        try await work.value
    }

    /// Verdadeiro quando não havia conta do iCloud para apagar, como no Mac.
    private func eraseCloud() async throws -> Bool {
        var cloudLeft = false
        stopSharing()
        if usesCloud, await !cloud.turnOff(erasing: true) {
            let problem = cloud.problem ?? .other
            guard problem == .noAccount else { throw Erasure.Failure.cloud(problem) }
            cloudLeft = true
        }
        do { try eraseDevice() } catch { throw Erasure.Failure.device }
        return cloudLeft
    }

    /// Desliga antes de esvaziar: apagar daqui não pode virar "apagar no Mac".
    private func stopSharing() {
        cancelReply()
        cloud.stop()
        waitingTexts = [:]; macWork = [:]; macNow = nil; macPower = nil; powerWish = nil; saidHere = [:]; fresh = []; desk.reset(); talks.reset(); life.reset()
    }

    /// Só a parte deste iPhone. O que está no Calendário, nos Lembretes e na Saúde continua lá.
    func eraseDevice() throws {
        // De novo: uma conferência pode ter trazido algo enquanto o iCloud apagava.
        stopSharing()
        erased = true
        unread = []
        // A tela de confirmação ainda está aberta: a apresentação só volta em `restartOnboarding`.
        var empty = TeamArchive()
        empty.profile.finishedOnboarding = true
        archive = empty; finance = FinanceBook(); focus = FocusTimer()
        try archiveFile.delete(); try financeFile.delete(); try focusFile.delete(); try snapshotFile.delete()
        try? FileManager.default.removeItem(at: Self.exportURL)
        mac.unlink()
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

    func restartOnboarding() { profile.finishedOnboarding = false; erased = false; erasure = .idle }

    private static let exportURL = URL.temporaryDirectory.appending(path: tr("HeyChomp-meus-dados.json", "HeyChomp-my-data.json"))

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
