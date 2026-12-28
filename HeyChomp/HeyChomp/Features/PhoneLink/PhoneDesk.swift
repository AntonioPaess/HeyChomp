import Combine
import Foundation

/// Faz no Mac o que o iPhone pediu pelo iCloud e devolve o andamento, as permissões e a resposta.
/// O trabalho passa pelo mesmo motor e pelas mesmas permissões dos pedidos feitos aqui.
@MainActor
final class PhoneDesk: ObservableObject {
    /// `nil` quando este app não foi assinado com o iCloud.
    static let shared: PhoneDesk? = PrivateCloud.isAvailable
        ? PhoneDesk(desk: CloudDesk(store: PrivateCloud(zone: PrivateCloud.asks), url: PersonalData.directory.appendingPathComponent("Projects/pedidos.json")), projects: .shared, ring: PhoneDesk.callPhone) : nil

    private static func callPhone(_ ring: CloudRing) async { try? await PrivateCloud.ring(ring) }

    @Published var accepts: Bool { didSet { defaults.set(!accepts, forKey: Self.offKey); if accepts { desk.kick() } } }
    let desk: CloudDesk
    private let projects: ProjectsViewModel, center: EnginePermissionCenter, defaults: UserDefaults
    /// Este Mac, para dois Macs da mesma pessoa não fazerem o mesmo pedido.
    private let me: String
    private var jobs: [String: Task<Void, Never>] = [:], lanes: [String: String] = [:]
    private var watching: [AnyCancellable] = [], loop: Task<Void, Never>?, busyUntil = Date.distantPast
    /// Busca os projetos no iCloud: o bot do pedido pode ter acabado de ser criado no iPhone.
    private var refresh: @MainActor () async -> Void = {}
    /// Avisa o iPhone com o app fechado.
    private let ring: (@MainActor (CloudRing) async -> Void)?
    /// Os pedidos que mudaram agora, e as permissões de cada um que o iPhone já soube.
    private var rung: [String: Set<String>] = [:]
    private static let offKey = "phone.asks.off", idKey = "phone.asks.mac"
    /// Um pedido esquecido não roda dias depois, quando a pessoa já nem lembra dele.
    static let oldest: TimeInterval = 86_400

    init(desk: CloudDesk, projects: ProjectsViewModel, center: EnginePermissionCenter = .shared, defaults: UserDefaults = .standard, ring: (@MainActor (CloudRing) async -> Void)? = nil) {
        self.ring = ring
        self.desk = desk; self.projects = projects; self.center = center; self.defaults = defaults
        accepts = !defaults.bool(forKey: Self.offKey)
        me = defaults.string(forKey: Self.idKey) ?? UUID().uuidString
        defaults.set(me, forKey: Self.idKey)
        desk.onNews = { [weak self] in self?.look() }
        center.$pending.dropFirst().sink { [weak self] pending in Task { @MainActor in self?.showPermits(pending) } }.store(in: &watching)
    }

    /// Confere rápido enquanto há conversa com o iPhone, e com calma no resto do tempo.
    func serve(isOn: @escaping @MainActor () -> Bool, projects refresh: @escaping @MainActor () async -> Void) {
        guard loop == nil else { return }
        self.refresh = refresh
        loop = Task { [weak self] in
            // Sem isto o macOS atrasa as conferências de um app que está só no notch.
            let awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "HeyChomp iPhone")
            defer { ProcessInfo.processInfo.endActivity(awake) }
            while !Task.isCancelled, let self {
                if isOn(), self.accepts { await self.desk.round() }
                let pause = self.jobs.isEmpty && Date.now > self.busyUntil ? 6.0 : 1.5
                try? await Task.sleep(for: .seconds(pause))
            }
        }
    }

    /// Com a sincronização desligada, nada do que estava em andamento continua.
    func stop() { for job in jobs.values { job.cancel() }; rung = [:]; desk.reset() }

    // MARK: Pedidos

    private func look() {
        for (id, reply) in desk.replies where reply.mac == me {
            // O iPhone tirou o pedido: a pessoa parou, apagou a conversa ou já recebeu.
            if desk.asks[id] == nil { jobs[id]?.cancel(); desk.dropReply(id) }
            // O iPhone que pediu não voltou para buscar.
            else if reply.isOver, Date.now.timeIntervalSince(reply.date) > 7 * Self.oldest { desk.drop(id) }
        }
        for ask in desk.asks.values.sorted(by: { $0.date < $1.date }) {
            if let sent = desk.sentReply(ask.id), sent.mac != me { desk.giveUpReply(ask.id); jobs[ask.id]?.cancel(); continue }
            guard let reply = desk.replies[ask.id] else { claim(ask); continue }
            for (key, allow) in ask.answers where reply.permits.contains(where: { $0.id == key }) { center.answer(key, allow: allow, always: false) }
            guard !reply.isOver, jobs[ask.id] == nil else { continue }
            if reply.state == .working { fail(ask, tr(ask, "O HeyChomp fechou no meio deste pedido. Peça de novo.", "HeyChomp closed in the middle of this request. Ask again.")) }
            // Só começa com o pedido marcado no iCloud como deste Mac.
            else if desk.sentReply(ask.id) != nil { start(ask) }
        }
        ringPhone()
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
        guard accepts else { return }
        guard Date.now.timeIntervalSince(ask.date) < Self.oldest else { return fail(ask, tr(ask, "Este pedido esperou mais de um dia pelo Mac e não foi feito. Peça de novo se ainda quiser.", "This request waited more than a day for the Mac and wasn't done. Ask again if you still want it.")) }
        desk.put(CloudReply(mac: me, name: PhoneLinkViewModel.macName), for: ask.id)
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
        let lane = Self.group(ask) ?? ask.agent ?? ""
        guard lanes[lane] == nil, projects.writing[lane] == nil else { return }
        guard let worker = projects.engine as? GroupWorker else { return fail(ask, tr(ask, "As IAs do Mac estão desligadas. Ligue em Ajustes, no Mac.", "The AIs on your Mac are off. Turn them on in Settings, on the Mac.")) }
        lanes[lane] = ask.id
        update(ask.id) { $0.state = .working; $0.bot = ask.bot }
        jobs[ask.id] = Task { [weak self] in
            // O Mac não dorme no meio do pedido, e a saúde não entra no que vai para o iCloud.
            let awake = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "HeyChomp iPhone")
            HealthViewModel.phoneWork += 1
            defer { ProcessInfo.processInfo.endActivity(awake); HealthViewModel.phoneWork -= 1 }
            if let self, let id = ask.project, projects.project(id).map({ project in ask.bot.map { bot in !project.bots.contains { $0.id == bot } } ?? project.bots.isEmpty }) ?? true { await refresh() }
            if ask.bot == nil, ask.agent == nil { await self?.group(ask, worker) } else { await self?.single(ask, worker) }
            guard let self else { return }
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
        let known = Set(projects.messages(id).map(\.id))
        guard projects.send(ask.text, fromPhone: id, model: ask.model?.engine, line: ask.line) else { return fail(ask, tr(ask, "O projeto não tem bots no Mac.", "The project has no bots on the Mac.")) }
        while projects.writing[id] != nil {
            if Task.isCancelled { projects.stop(id); break }
            show(ask, id, known)
            try? await Task.sleep(for: .milliseconds(400))
        }
        await worker.finish(id)
        guard !Task.isCancelled else { return }
        show(ask, id, known)
        update(ask.id) { $0.state = .done; $0.step = nil; $0.bot = nil; $0.permits = [] }
    }

    private func show(_ ask: CloudAsk, _ group: String, _ known: Set<String>) {
        let lines = projects.messages(group).filter { !known.contains($0.id) && $0.author != .you }.map { message in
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
        for ask in desk.asks.values where jobs[ask.id] != nil {
            let mine = pending.filter { request in ask.agent.map { request.agent.project == GroupWorker.phone($0) } ?? (request.agent.project == Self.group(ask) && (ask.bot == nil || request.agent.id == ask.bot)) }
            update(ask.id) {
                $0.permits = mine.map { request in
                    .init(id: request.idempotencyKey, bot: request.agent.role == .bot ? request.agent.id : nil, agent: request.agent.role == .bot ? nil : TalkCloud.name(request.agent.id),
                          title: EnginePermissionCard.headline(request, english: ask.english), place: EnginePermissionCard.place(request, english: ask.english), summary: request.summary, detail: request.detail, reason: EnginePermissionCard.why(request, english: ask.english), scene: request.scene)
                }
            }
        }
        Task { await desk.round() }
    }

    private static func clean(_ text: String) -> String { String(SecretRedactor.redact(text).prefix(40_000)) }
    private func tr(_ ask: CloudAsk, _ pt: String, _ en: String) -> String { ask.english ? en : pt }
}

extension BotModelRef {
    var engine: ModelRef { ModelRef(provider: ProviderID(rawValue: provider), model: model, account: nil) }
}
