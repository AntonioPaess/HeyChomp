import AppKit
import Combine
import Foundation

/// Faz no Mac o que o iPhone pediu pelo iCloud e devolve o andamento, as permissões e a resposta.
/// O trabalho passa pelo mesmo motor e pelas mesmas permissões dos pedidos feitos aqui.
@MainActor
final class PhoneDesk: ObservableObject {
    /// `nil` quando este app não foi assinado com o iCloud.
    static let shared: PhoneDesk? = PrivateCloud.isAvailable
        ? PhoneDesk(desk: CloudDesk(store: PrivateCloud(zone: PrivateCloud.asks), url: PersonalData.directory.appendingPathComponent("Projects/pedidos.json")), projects: .shared, ring: PhoneDesk.callPhone, nudge: PhoneDesk.stirPhone) : nil

    private static func stirPhone() async { try? await PrivateCloud.nudge() }
    private static func callPhone(_ ring: CloudRing) async { try? await PrivateCloud.ring(ring) }

    @Published var accepts: Bool { didSet { defaults.set(!accepts, forKey: Self.offKey); if accepts { if !oldValue { macOnlyPermits.formUnion(center.pending.map(\.idempotencyKey)) }; desk.kick() } else { macOnlyPermits.formUnion(center.pending.map(\.idempotencyKey)); told = nil; desk.dropNow(me); desk.dropPower(me); showPermits(center.pending); Task { await desk.round() } } } }
    let desk: CloudDesk
    private let projects: ProjectsViewModel, center: EnginePermissionCenter, defaults: UserDefaults
    /// Este Mac, para dois Macs da mesma pessoa não fazerem o mesmo pedido.
    private let me: String
    private var jobs: [String: Task<Void, Never>] = [:], lanes: [String: String] = [:]
    /// Permissões que atravessaram o desligamento dos pedidos do iPhone: só o Mac pode decidir.
    private var macOnlyPermits: Set<String> = []
    private var watching: [AnyCancellable] = [], loop: Task<Void, Never>?, busyUntil = Date.distantPast
    /// Busca os projetos no iCloud: o bot do pedido pode ter acabado de ser criado no iPhone.
    private var refresh: @MainActor () async -> Void = {}
    /// Avisa o iPhone com o app fechado.
    private let ring: (@MainActor (CloudRing) async -> Void)?
    /// Os pedidos que mudaram agora, e as permissões de cada um que o iPhone já soube.
    private var rung: [String: Set<String>] = [:]
    /// O que o Mac faz sem o iPhone ter pedido: o que já foi contado, desde quando, e o que ele já soube por aviso.
    private var told: MacNow?, since: [String: Date] = [:], called: Set<String> = [], finished: MacNow.Done?, nudged = Date.distantPast, stirring: Task<Void, Never>?, awake: (any NSObjectProtocol)?
    /// A conversa particular com alguém da equipe que está respondendo aqui; ligada pelo app.
    var talking: @MainActor () -> MacNow.Work? = { nil }
    /// Essa conversa já recebeu saúde em alguma resposta.
    var talkHoldsHealth: @MainActor () -> Bool = { false }
    /// Quem atende as ligações do iPhone; ligado pelo app.
    var calls: PhoneCalls?
    /// O Keep Awake deste Mac, que o iPhone vê e muda; ligado pelo app.
    var power: KeepAwakeViewModel?
    private var isOn: @MainActor () -> Bool = { true }
    /// Há quantos segundos ninguém mexe neste Mac.
    private let idle: @MainActor () -> TimeInterval
    private let nudge: (@MainActor () async -> Void)?
    private static let offKey = "phone.asks.off", idKey = "phone.asks.mac"
    /// Um pedido esquecido não roda dias depois, quando a pessoa já nem lembra dele.
    static let oldest: TimeInterval = 86_400

    init(desk: CloudDesk, projects: ProjectsViewModel, center: EnginePermissionCenter = .shared, defaults: UserDefaults = .standard, ring: (@MainActor (CloudRing) async -> Void)? = nil, nudge: (@MainActor () async -> Void)? = nil,
         idle: (@MainActor () -> TimeInterval)? = nil) {
        self.ring = ring; self.nudge = nudge; self.idle = idle ?? { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) }
        self.desk = desk; self.projects = projects; self.center = center; self.defaults = defaults
        accepts = !defaults.bool(forKey: Self.offKey)
        me = defaults.string(forKey: Self.idKey) ?? UUID().uuidString
        if !accepts { macOnlyPermits.formUnion(center.pending.map(\.idempotencyKey)) }
        defaults.set(me, forKey: Self.idKey)
        desk.onNews = { [weak self] in self?.look() }
        center.$pending.dropFirst().sink { [weak self] pending in Task { @MainActor in self?.showPermits(pending) } }.store(in: &watching)
        projects.$writing.dropFirst().sink { [weak self] _ in Task { @MainActor in self?.showNow() } }.store(in: &watching)
    }

    /// Confere rápido enquanto há conversa com o iPhone, e com calma no resto do tempo.
    func serve(isOn: @escaping @MainActor () -> Bool, projects refresh: @escaping @MainActor () async -> Void) {
        guard loop == nil else { return }
        self.refresh = refresh; self.isOn = isOn
        loop = Task { [weak self] in
            // Sem isto o macOS atrasa as conferências de um app que está só no notch.
            let awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "HeyChomp iPhone")
            defer { ProcessInfo.processInfo.endActivity(awake) }
            while !Task.isCancelled, let self {
                if isOn(), self.accepts { self.showNow(); self.showPower(); await self.desk.round() }
                let pause = self.jobs.isEmpty && Date.now > self.busyUntil && !self.isBusyHere && self.calls?.isBusy != true ? 4.0 : self.calls?.isBusy == true ? 1 : 1.5
                try? await Task.sleep(for: .seconds(pause))
            }
        }
    }

    /// Com a sincronização desligada, nada do que estava em andamento continua.
    func stop() { for job in jobs.values { job.cancel() }; rung = [:]; told = nil; finished = nil; calls?.stop(); keepAwake(false); desk.reset() }

    // MARK: Pedidos

    private func look() {
        takeSays(); takeWishes()
        if accepts { calls?.look(desk, me) }
        for (id, job) in jobs where desk.asks[id] == nil { job.cancel() }
        for (id, reply) in desk.replies where reply.mac == me {
            // O iPhone tirou o pedido: a pessoa parou, apagou a conversa ou já recebeu.
            if desk.asks[id] == nil { jobs[id]?.cancel(); desk.dropReply(id) }
            // O iPhone que pediu não voltou para buscar.
            else if reply.isOver, Date.now.timeIntervalSince(reply.date) > 7 * Self.oldest { desk.drop(id) }
        }
        for ask in desk.asks.values.sorted(by: { $0.date < $1.date }) {
            if let sent = desk.sentReply(ask.id), sent.mac != me { desk.giveUpReply(ask.id); jobs[ask.id]?.cancel(); continue }
            guard let reply = desk.replies[ask.id] else { claim(ask); continue }
            // Com os pedidos desligados, ou se a permissão atravessou o desligamento, só quem está no Mac responde.
            if accepts { for (key, allow) in ask.answers where !macOnlyPermits.contains(key) && reply.permits.contains(where: { $0.id == key }) { center.answer(key, allow: allow, always: false) } }
            guard !reply.isOver, jobs[ask.id] == nil else { continue }
            if reply.state == .working { fail(ask, tr(ask, "O HeyChomp fechou no meio deste pedido. Peça de novo.", "HeyChomp closed in the middle of this request. Ask again.")) }
            // Só começa com o pedido marcado no iCloud como deste Mac.
            else if desk.sentReply(ask.id) != nil { start(ask) }
        }
        ringPhone(); ringNow()
    }

    /// Só depois que a resposta ou a permissão já está no iCloud: quem abrir pelo aviso a encontra.
    private func ringPhone() {
        for (id, told) in rung {
            guard let ask = desk.asks[id] else { rung[id] = nil; continue }
            guard let sent = desk.sentReply(id), sent.mac == me else { continue }
            if sent.isOver { rung[id] = nil; Task { await ring?(CloudRing(ask)) }; continue }
            let new = Set(sent.permits.map(\.id)).subtracting(told)
            if !new.isEmpty { rung[id] = told.union(new); Task { await ring?(CloudRing(ask, needs: true)) } }
        }
    }

    private func claim(_ ask: CloudAsk) {
        guard accepts, !isLate(ask) else { return }
        desk.put(CloudReply(mac: me, name: PhoneLinkViewModel.macName), for: ask.id)
    }

    private func isLate(_ ask: CloudAsk) -> Bool {
        guard Date.now.timeIntervalSince(ask.date) >= Self.oldest else { return false }
        fail(ask, tr(ask, "Este pedido esperou mais de um dia pelo Mac e não foi feito. Peça de novo se ainda quiser.", "This request waited more than a day for the Mac and wasn't done. Ask again if you still want it."))
        return true
    }

    private func fail(_ ask: CloudAsk, _ problem: String) { update(ask.id) { $0.state = .failed; $0.problem = problem; $0.permits = []; $0.step = nil } }
    private func update(_ id: String, _ change: (inout CloudReply) -> Void) {
        guard desk.asks[id] != nil else { return }
        let old = desk.replies[id] ?? CloudReply(mac: me, name: PhoneLinkViewModel.macName)
        var reply = old
        change(&reply)
        guard reply != old || desk.replies[id] == nil else { return }
        reply.date = .now
        if rung[id] == nil { rung[id] = [] }
        desk.put(reply, for: id)
    }

    /// Um pedido por vez em cada projeto: dois bots na mesma pasta se atropelariam.
    private func start(_ ask: CloudAsk) {
        // A pessoa pode ter desligado depois da reserva. O pedido espera, e vale a mesma idade máxima ao religar.
        guard accepts, !isLate(ask) else { return }
        let lane = Self.group(ask) ?? ask.agent ?? ""
        guard lanes[lane] == nil else { return }
        // Com a equipe trabalhando lado a lado, o pedido ao grupo entra já: quem está livre responde.
        guard projects.writing[lane] == nil || (ask.bot == nil && (projects.engine as? GroupWorker)?.takesMore(lane) == true) else { return }
        guard let worker = projects.engine as? GroupWorker else { return fail(ask, tr(ask, "As IAs do Mac estão desligadas. Ligue em Ajustes, no Mac.", "The AIs on your Mac are off. Turn them on in Settings, on the Mac.")) }
        lanes[lane] = ask.id
        update(ask.id) { $0.state = .working; $0.bot = ask.bot }
        jobs[ask.id] = Task { [weak self] in
            // O Mac não dorme no meio do pedido, e a saúde não entra no que vai para o iCloud.
            let awake = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "HeyChomp iPhone")
            HealthViewModel.phoneWork += 1
            defer { ProcessInfo.processInfo.endActivity(awake); HealthViewModel.phoneWork -= 1 }
            if let self, let id = ask.project, projects.project(id).map({ project in ask.bot.map { bot in !project.bots.contains { $0.id == bot } } ?? project.bots.isEmpty }) ?? true { await refresh() }
            guard let self else { return }
            // Desligou enquanto o Mac buscava o projeto: volta para a fila sem começar.
            if !accepts { update(ask.id) { $0.state = .queued; $0.bot = nil } }
            else if ask.bot == nil, ask.agent == nil { await group(ask, worker) } else { await single(ask, worker) }
            jobs[ask.id] = nil; lanes[lane] = nil; busyUntil = .now + 120
            await desk.round()
        }
    }

    /// O grupo do pedido neste Mac: um projeto ou a Diretoria.
    private static func group(_ ask: CloudAsk) -> String? { ask.talk == CloudLine.team ? ProjectBook.board : ask.project }

    /// A fala entra na conversa daqui na hora, com o mesmo nome que tem no iPhone.
    private func write(_ id: String?, _ ask: CloudAsk, who: String, _ text: String, by: String? = nil) {
        guard let id, let talk = ask.talk else { return }
        TalkCloud.shared?.write(CloudLine(id: id, talk: talk, who: who, text: text, date: .now, by: by))
    }

    /// Alguém em particular: um bot ou uma pessoa da equipe.
    private func single(_ ask: CloudAsk, _ worker: GroupWorker) async {
        var use = GroupUse()
        write(ask.line, ask, who: CloudLine.you, ask.text)
        do {
            let answer = try await worker.answer(ask) { [weak self] step in
                switch step {
                case .gesture(let gesture): self?.update(ask.id) { $0.step = gesture.title(ask.english) }
                // O iPhone ainda mostra só o gesto.
                case .step, .stepEnded, .model, .switched: break
                case .told: break
                case .used(let value): use = value
                case .waiting, .passed, .answered: break
                }
            }
            guard !Task.isCancelled else { return }
            let by = use.model.map(BotEditor.title), line = UUID().uuidString
            write(line, ask, who: ask.bot.map { "bot/" + $0 } ?? "agent/" + (ask.agent ?? ""), Self.clean(answer), by: by)
            update(ask.id) {
                $0.state = .done; $0.step = nil; $0.permits = []
                $0.lines = [.init(id: line, bot: ask.bot, agent: ask.agent, text: Self.clean(answer), date: .now, by: by)]
            }
        } catch { if !Task.isCancelled { fail(ask, error.localizedDescription) } }
    }

    /// O grupo do projeto: a conversa é a deste Mac, e o que cada bot disser vai para o iPhone.
    private func group(_ ask: CloudAsk, _ worker: GroupWorker) async {
        guard let id = Self.group(ask), id == ProjectBook.board || projects.project(id) != nil else { return fail(ask, tr(ask, "Este projeto não está no Mac.", "This project isn't on the Mac.")) }
        let known = Set(projects.messages(id).map(\.id)), question = ask.line ?? UUID().uuidString
        guard projects.send(ask.text, fromPhone: id, model: ask.model?.engine, line: question) else { return fail(ask, tr(ask, "O projeto não tem bots no Mac.", "The project has no bots on the Mac.")) }
        while worker.isWorking(on: question, in: id) {
            if Task.isCancelled { worker.drop(question, in: id); break }
            show(ask, id, known, question)
            try? await Task.sleep(for: .milliseconds(400))
        }
        if !worker.takesMore(id) { await worker.finish(id) }
        guard !Task.isCancelled else { return }
        show(ask, id, known, question)
        update(ask.id) { $0.state = .done; $0.step = nil; $0.bot = nil; $0.permits = [] }
    }

    private func show(_ ask: CloudAsk, _ group: String, _ known: Set<String>, _ question: String) {
        let lines = projects.messages(group).filter { !known.contains($0.id) && $0.author != .you && $0.questionID == question }.map { message in
            var line = CloudReply.Line(id: message.id, text: Self.clean(message.text), date: message.date)
            switch message.author { case .bot(let id): line.bot = id; case .team(let person): line.agent = person == .sig ? "chomp" : person.rawValue; case .you: break }
            @MainActor func name(_ who: GroupMessage.Author) -> String { projects.members(of: group).first { $0.author == who }?.name ?? { if case .team(let person) = who { person.title } else { "Bot" } }() }
            switch message.kind {
            case .said, .summary: break
            case .passed(let to): line.text = tr(ask, "Para \(name(to)): ", "To \(name(to)): ") + line.text
            case .asked(let to): line.text = tr(ask, "Pergunta para \(name(to)): ", "Question for \(name(to)): ") + line.text
            case .failed: line.isNotice = true
            }
            return line
        }
        let author = projects.writing[group], step = projects.gestures[group]?.title(ask.english)
        update(ask.id) {
            $0.lines = lines
            if case .bot(let id) = author { $0.bot = id }
            $0.step = step
        }
    }

    private func showPermits(_ pending: [ActionRequest]) {
        if !accepts { macOnlyPermits.formUnion(pending.map(\.idempotencyKey)) }
        macOnlyPermits.formIntersection(Set(pending.map(\.idempotencyKey)))
        for ask in desk.asks.values where jobs[ask.id] != nil {
            let mine = pending.filter { Self.isFrom(ask, $0) && !macOnlyPermits.contains($0.idempotencyKey) }
            update(ask.id) { $0.permits = mine.map { Self.permit($0, ask.english) } }
        }
        showNow()
        Task { await desk.round() }
    }

    private static func isFrom(_ ask: CloudAsk, _ request: ActionRequest) -> Bool {
        ask.agent.map { request.agent.project == GroupWorker.phone($0) } ?? (request.agent.project == group(ask) && (ask.bot == nil || request.agent.id == ask.bot))
    }
    private static func permit(_ request: ActionRequest, _ english: Bool) -> CloudReply.Permit {
        .init(id: request.idempotencyKey, bot: request.agent.role == .bot ? request.agent.id : nil, agent: request.agent.role == .bot ? nil : TalkCloud.name(request.agent.id),
              title: EnginePermissionCard.headline(request, english: english), place: EnginePermissionCard.place(request, english: english), summary: request.summary, detail: request.detail, reason: EnginePermissionCard.why(request, english: english), scene: request.scene)
    }

    // MARK: O que começou neste Mac

    private var isBusyHere: Bool { told.map { !$0.needs.isEmpty || !$0.works.isEmpty } ?? false }
    /// O pedido da Rita fica no Mac. O do Chomp, só quando a saúde entrou mesmo neste trabalho: se ela veio de uma
    /// fala antiga da conversa, um comando que não toca no assunto pode ser respondido de longe.
    static func holdsHealth(_ who: String, readNow: Bool, readBefore: Bool, text: String = "", long: Bool = false) -> Bool {
        guard who != LocalChatPersona.rita.rawValue else { return true }
        guard who == LocalChatPersona.sig.rawValue else { return false }
        return readNow || (readBefore && (long || CompanionConversationRouting.isHealthTopic(text)))
    }
    private func holdsHealth(_ who: String, in group: String?, since: Date, _ text: String = "", long: Bool = false) -> Bool {
        // O começo do trabalho é visto alguns segundos depois de acontecer.
        Self.holdsHealth(who, readNow: HealthViewModel.wasShared(since: since.addingTimeInterval(-10)),
                         readBefore: group.map { projects.messages($0).contains { $0.stays == true } } ?? talkHoldsHealth(), text: text, long: long)
    }
    private static func short(_ text: String, _ limit: Int) -> String { String(SecretRedactor.redact(text).split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(limit)) }

    private func works() -> [MacNow.Work] {
        let en = AppLanguage.english
        var list = projects.writing.compactMap { group, author -> MacNow.Work? in
            // Este é do iPhone, que já recebe tudo pelo próprio pedido.
            guard !desk.asks.values.contains(where: { jobs[$0.id] != nil && $0.bot == nil && Self.group($0) == group }) else { return nil }
            let who = switch author { case .bot(let id): id; case .team(let person): person.rawValue; case .you: "" }
            guard !who.isEmpty else { return nil }
            let name = projects.members(of: group).first { $0.author == author }?.name ?? LocalChatPersona(rawValue: who)?.title ?? "Bot"
            return MacNow.Work(who: TalkCloud.name(who), name: name, talk: TalkCloud.talk(group), text: holdsHealth(who, in: group, since: since[TalkCloud.talk(group)] ?? .now, projects.doing[who] ?? "") ? nil : projects.doing[who].map { Self.short($0, 120) }, step: projects.gestures[group]?.title(en), since: .now)
        }
        if var one = talking() {
            let who = one.who
            one.who = TalkCloud.name(who); one.text = holdsHealth(who, in: nil, since: since[one.talk] ?? .now, one.text ?? "") ? nil : one.text.map { Self.short($0, 120) }
            list.append(one)
        }
        for at in list.indices { since[list[at].talk] = since[list[at].talk] ?? .now; list[at].since = since[list[at].talk]! }
        since = since.filter { key, _ in list.contains { $0.talk == key } }
        return list.sorted { ($0.since, $0.talk) < ($1.since, $1.talk) }
    }

    /// Conta ao iPhone quem trabalha aqui e o que espera a pessoa, na hora em que muda.
    private func showNow() {
        guard accepts, isOn() else { return }
        let en = AppLanguage.english, working = works()
        let needs = center.pending.filter { request in !macOnlyPermits.contains(request.idempotencyKey) && !desk.asks.values.contains { jobs[$0.id] != nil && Self.isFrom($0, request) } }.map { request in
            var permit = Self.permit(request, en), sealed: Bool?
            let start = working.first { $0.who == TalkCloud.name(request.agent.id) }?.since ?? request.requestedAt
            if holdsHealth(request.agent.id, in: request.agent.project, since: start, [permit.title, permit.summary, permit.reason ?? "", permit.detail ?? ""].joined(separator: " "), long: permit.detail != nil) { permit.summary = ""; permit.detail = nil; permit.reason = nil; permit.scene = nil; sealed = true }
            permit.summary = SecretRedactor.redact(permit.summary); permit.detail = permit.detail.map { SecretRedactor.redact($0) }; permit.reason = permit.reason.map { SecretRedactor.redact($0) }
            let talk = request.agent.project.map(TalkCloud.talk) ?? working.first { $0.who == TalkCloud.name(request.agent.id) }?.talk
            return MacNow.Need(permit: permit, talk: talk, date: request.requestedAt, sealed: sealed)
        }
        let old = told ?? desk.nows[me]
        guard old != nil || !needs.isEmpty || !working.isEmpty else { return }
        var now = MacNow(mac: me, name: PhoneLinkViewModel.macName, needs: needs, works: working, done: old?.done)
        // Só o fim do trabalho todo conta: no meio, um bot passa para o outro. O que o app deixou aberto ao fechar não terminou.
        if let last = told?.works.last, working.isEmpty, let run = lastRun(of: last) {
            now.done = .init(id: run.id, who: last.who, name: last.name, talk: last.talk, text: holdsHealth(run.bot, in: last.talk == CloudLine.team ? ProjectBook.board : nil, since: last.since, run.answer) ? nil : Self.short(run.answer, 180), failed: run.failed, date: .now)
            finished = now.done
        }
        keepAwake(!working.isEmpty || needs.contains { Date.now.timeIntervalSince($0.date) < 3 * 3600 })
        let isBusy = !needs.isEmpty || !working.isEmpty
        if !now.says(sameAs: old) || (isBusy && now.date.timeIntervalSince(old?.date ?? .distantPast) > 120) {
            let moved = old?.works.map(\.id) != now.works.map(\.id) || old?.needs.map(\.id) != now.needs.map(\.id)
            desk.put(now)
            if moved { stir() }
            Task { await desk.round() }
        }
        told = desk.nows[me] ?? now
    }

    private func lastRun(of work: MacNow.Work) -> BotRun? {
        (projects.team + projects.book.projects.flatMap(\.history)).filter { TalkCloud.name($0.bot) == work.who && $0.date >= work.since }.max { $0.date < $1.date }
    }

    /// Acorda o iPhone em silêncio, para o widget. O iOS limita quantas vezes por hora isto funciona.
    private func stir() {
        guard let nudge, stirring == nil else { return }
        stirring = Task {
            try? await Task.sleep(for: .seconds(max(1, 15 - Date.now.timeIntervalSince(nudged))))
            stirring = nil; nudged = .now
            await desk.round(); await nudge()
        }
    }

    /// O Mac não dorme com trabalho em andamento nem, por três horas, com uma permissão esperando.
    private func keepAwake(_ on: Bool) {
        if on, awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "HeyChomp") }
        else if !on, let held = awake { ProcessInfo.processInfo.endActivity(held); awake = nil }
    }

    /// O Keep Awake pedido do iPhone. Vale o último, e o que chegou tarde demais não liga nada.
    private func takeWishes() {
        let mine = desk.wishes.values.filter { $0.mac == me }.sorted { $0.date < $1.date }
        if accepts, let power { for wish in mine where !wish.isLate() { power.obey(wish) } }
        if !mine.isEmpty { desk.dropWishes(mine.map(\.id)) }
        showPower()
    }
    private func showPower() {
        guard accepts, let power else { return }
        let now = power.shown(mac: me, name: PhoneLinkViewModel.macName)
        if !now.says(sameAs: desk.powers[me]) { desk.put(now) }
    }

    private func takeSays() {
        let mine = desk.says.values.filter { $0.mac == me }
        for say in mine where accepts && !macOnlyPermits.contains(say.permit) && Date.now.timeIntervalSince(say.date) < Self.oldest && told?.needs.contains(where: { $0.id == say.permit && $0.sealed != true }) == true { center.answer(say.permit, allow: say.allow, always: false) }
        if !mine.isEmpty { desk.dropSays(mine.map(\.id)) }
    }

    /// Chama a pessoa quando ela não está mexendo no Mac, ou quando o cartão ficou uns segundos sem resposta aqui.
    private func ringNow() {
        guard let sent = desk.sentNow(me) else { return }
        let away = idle(), open = Set(sent.needs.map(\.id))
        called.formIntersection(open)
        for need in sent.needs where !called.contains(need.id) && (away >= 4 || Date.now.timeIntervalSince(need.date) >= 12) {
            called.insert(need.id)
            let bell = CloudRing(bot: need.permit.bot, agent: need.permit.agent, needs: true)
            Task { await ring?(bell) }
        }
        guard let done = finished, sent.done?.id == done.id else { return }
        let age = Date.now.timeIntervalSince(done.date)
        if age > 600 || away < age - 2 { finished = nil }
        else if away >= 45 { finished = nil; let bell = CloudRing(bot: UUID(uuidString: done.who) == nil ? nil : done.who, agent: done.who); Task { await ring?(bell) } }
    }

    private static func clean(_ text: String) -> String { String(SecretRedactor.redact(text).prefix(40_000)) }
    private func tr(_ ask: CloudAsk, _ pt: String, _ en: String) -> String { ask.english ? en : pt }
}

extension BotModelRef {
    var engine: ModelRef { ModelRef(provider: ProviderID(rawValue: provider), model: model, account: nil) }
}

extension KeepAwakeViewModel {
    func shown(mac: String, name: String) -> MacPower {
        let mode: AwakePlan.Mode = switch request.mode { case .duration: .duration; case .until: .until; case .indefinite: .indefinite }
        return MacPower(mac: mac, name: name, on: enabled, holding: holding,
            waits: missing.map { switch $0 { case .power: "power"; case .display: "display"; case .apps: "apps" } }, end: enabled ? request.end : nil,
            plan: AwakePlan(mode: mode, minutes: request.minutes, until: request.until, keepsDisplay: request.keepDisplay, onlyOnPower: request.onlyOnAC, onlyWithDisplay: request.externalDisplayOnly),
            apps: request.applications.count)
    }

    /// O pedido do iPhone. Mudar uma condição não recomeça a contagem; os apps escolhidos aqui continuam valendo.
    func obey(_ wish: PowerWish) {
        guard wish.act != .stop else { return stop() }
        if wish.act == .start, wish.plan.mode == .until, wish.plan.until <= .now { return }
        var new = request
        new.keepDisplay = wish.plan.keepsDisplay; new.onlyOnAC = wish.plan.onlyOnPower; new.externalDisplayOnly = wish.plan.onlyWithDisplay
        if wish.act == .start {
            new.mode = switch wish.plan.mode { case .duration: .duration; case .until: .until; case .indefinite: .indefinite }
            new.minutes = min(1440, max(1, wish.plan.minutes)); new.until = wish.plan.until
        }
        request = new
        if wish.act == .start { start() }
    }
}
