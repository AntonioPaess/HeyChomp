#if DEBUG
import Foundation

/// Um Mac de ensaio, só em Debug: guarda na memória o que iria para o iCloud e responde como o Mac responde.
/// `-reviewMac YES` no simulador, e os testes. Nunca toca no iCloud de ninguém.
final class ReviewMac: CloudStore, @unchecked Sendable {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "reviewMac") }
    static let project = "11111111-1111-1111-1111-111111111111", dev = "22222222-2222-2222-2222-222222222222", ana = "33333333-3333-3333-3333-333333333333"

    private let lock = NSLock()
    private var items: [String: (body: Data, version: Int)] = [:], log: [(version: Int, name: String)] = [], version = Int(Date.now.timeIntervalSince1970)
    /// Segundos de cada passo.
    let pace: Double
    var answer = "Achei o erro: o botão **Salvar** ficava apagado quando o nome tinha espaço no fim. Corrigi em `FormView.swift` e rodei os testes, os 42 passaram.\n\n| Arquivo | Mudança |\n|---|---|\n| FormView.swift | tira o espaço do fim |\n| FormTests.swift | um teste novo |\n\nQuer que eu faça o commit?"
    var teamAnswer = "Encontrei três pontos em comum nas recomendações: horário fixo para dormir, luz baixa na última hora e café só até o começo da tarde."
    var names: [String] { lock.withLock { items.keys.sorted() } }

    init(pace: Double = 1.6) {
        let slow = UserDefaults.standard.double(forKey: "pace")
        self.pace = slow > 0 ? slow : pace
        func model(_ provider: String, _ model: String, _ title: String) -> CloudOffer.Choice { .init(ref: BotModelRef(provider: provider, model: model), title: title) }
        put("models", CloudOffer(mac: "MacBook", models: [
            model("codex", "default", "Codex"), model("codex", "gpt-6.3-astra", "Codex · gpt-6.3-astra"), model("claudeCode", "default", "Claude Code"), model("claudeCode", "opus", "Claude Code · opus"),
            model("claudeCode", "sonnet", "Claude Code · sonnet"), model("antigravity", "default", "Antigravity"), model("appleOnDevice", "default", "Apple no aparelho"),
        ], asks: true, team: true, calls: true))
        put("project-" + Self.project, CloudProject(id: Self.project, name: "Site", about: "loja de plantas", bots: [
            CloudBot(id: Self.dev, name: "Dev", job: "developer", trait: "glasses", paint: "blue", brief: "Escreve e corrige o código", model: BotModelRef(provider: "claudeCode", model: "opus")),
            CloudBot(id: Self.ana, name: "Ana", job: "quality", trait: "sprout", paint: "coral", brief: "Testa tudo"),
        ]))
        if Self.isOn { startChat(); showBoard(); showPower() }
        if Self.isOn, UserDefaults.standard.bool(forKey: "macNeeds") { startWork() }
    }

    /// A pessoa pediu no Mac e saiu: um bot trabalha e espera por ela.
    func startWork(sealed: Bool = false) {
        let permit = CloudReply.Permit(id: "mac-1", bot: sealed ? nil : Self.dev, agent: sealed ? "rita" : nil, title: sealed ? "Rita quer ler sua saúde" : "Dev quer apagar um arquivo", place: "no projeto Site", summary: sealed ? "" : "teste-194.txt", reason: sealed ? nil : "Você pediu para limpar os testes. Este arquivo não é usado por mais nada.")
        put("now-ensaio", MacNow(mac: "ensaio", name: "MacBook", date: .now, needs: [.init(permit: permit, talk: sealed ? nil : "project/" + Self.project, date: .now, sealed: sealed ? true : nil)],
            works: [.init(who: Self.dev, name: "Dev", talk: "project/" + Self.project, text: "Apaga os arquivos de teste", step: "mexendo em arquivos", since: .now.addingTimeInterval(-90))]))
    }
    func says() -> [MacSay] { lock.withLock { items.filter { $0.key.hasPrefix("say-") }.values.compactMap { try? JSONDecoder().decode(MacSay.self, from: $0.body) } } }

    func showPower(_ wish: PowerWish? = nil) {
        let plan = wish?.plan ?? AwakePlan(minutes: 60), on = wish?.act == .start
        put("power-ensaio", MacPower(mac: "ensaio", name: "MacBook", on: on, holding: on && !plan.onlyOnPower, waits: on && plan.onlyOnPower ? ["power"] : [], end: on ? .now.addingTimeInterval(Double(plan.minutes) * 60) : nil, plan: plan))
    }
    func wishes() -> [PowerWish] { lock.withLock { items.filter { $0.key.hasPrefix("wish-") }.values.compactMap { try? JSONDecoder().decode(PowerWish.self, from: $0.body) } } }
    private func obey(_ name: String) async {
        try? await Task.sleep(for: .seconds(pace))
        guard let wish = wishes().first(where: { "wish-" + $0.id == name }) else { return }
        showPower(wish)
        lock.withLock { version += 1; items[name] = nil; log.append((version, name)) }
    }

    /// Uma conversa com a Elinor que a pessoa começou no Mac.
    static let chat = "44444444-4444-4444-4444-444444444444"
    func startChat() {
        let talk = "agent/elinor/" + Self.chat, now = Date.now
        put("line-55555555-5555-5555-5555-555555555555", CloudLine(id: "55555555-5555-5555-5555-555555555555", talk: talk, who: CloudLine.you, text: "Compara conta digital com conta de banco", date: now.addingTimeInterval(-90)))
        put("line-66666666-6666-6666-6666-666666666666", CloudLine(id: "66666666-6666-6666-6666-666666666666", talk: talk, who: "agent/elinor", text: "A digital costuma não ter tarifa mensal. O banco tem agência, se você usa dinheiro vivo.", date: now.addingTimeInterval(-60), by: "Claude Code · opus"))
    }
    /// O retrato de um Mac com a equipe trabalhando.
    func showBoard() {
        let now = Date.now
        func share(_ id: String, _ name: String, _ count: Int, _ cost: String? = nil) -> CloudBoard.Share { .init(id: id, name: name, answers: count, failed: 0, cost: cost) }
        func pane(_ provider: String?) -> MacUsage.Pane { .init(days: 7, provider: provider, tokens: 808_000, cost: "R$ 48,20", start: Calendar.current.startOfDay(for: now.addingTimeInterval(-6 * 86_400)), bars: [40_000, 90_000, 120_000, 80_000, 200_000, 160_000, 118_000], costs: [2, 5, 7, 5, 12, 10, 7], shares: [.init(name: "Codex", tokens: 388_000), .init(name: "Claude Code", tokens: 259_000), .init(name: "Antigravity", tokens: 161_000)], models: [], projects: []) }
        let usage = MacUsage(updatedAt: now, month: now, total: "R$ 48,20", answers: 31, groups: [.init(id: Self.project, name: "Site", value: "R$ 31,40", part: 0.6, answers: 12, limit: "R$ 80,00", limitPart: 0.39, bots: [], models: [], days: [], jobs: [])], limits: [.init(provider: "Claude Code", minutes: 10_080, used: 0.38, resetsAt: now.addingTimeInterval(3 * 86_400))], panes: [pane(nil)], readAt: now)
        let jobs = [CloudBoard.Row(id: "j1", who: Self.dev, name: "Dev", text: "Corrigir o botão Salvar", date: now.addingTimeInterval(-3000)), .init(id: "j2", who: Self.dev, name: "Dev", text: "Rodar os testes do formulário", date: now.addingTimeInterval(-90_000))]
        let board = CloudBoard(mac: "MacBook", date: now, awake: true, asked: 9, handed: 4, delivered: [2, 1, 4, 0, 3, 5, 4],
            running: [.init(id: "r1", who: "ada", name: "Ada", text: "Revisar o PR do formulário"), .init(id: "r2", who: Self.ana, name: "Ana", text: "Testar o carrinho")],
            latest: [.init(id: "l1", who: "toni", name: "Toni", text: "Achar tênis de corrida até 400 reais", date: now.addingTimeInterval(-900)), .init(id: "l2", who: "ada", name: "Ada", text: "Explicar o erro do build", date: now.addingTimeInterval(-4000)), .init(id: "l3", who: "rita", name: "Rita", date: now.addingTimeInterval(-7000))],
            routines: [.init(id: "h1", title: "Resumo da agenda", hour: 9, minute: 0, on: true)],
            people: [share("ada", "Ada", 9), share("gantt", "Gantt", 5), share("toni", "Toni", 3), share("rita", "Rita", 2)],
            bots: [.init(id: Self.dev, access: "readAllowed", folder: "site", notes: 6, week: share(Self.dev, "Dev", 8, "R$ 21,10"), jobs: jobs), .init(id: Self.ana, access: "askAlways", folder: "site", notes: 0, week: share(Self.ana, "Ana", 4), jobs: [])],
            pulls: [.init(repository: "loja/site", number: 14, title: "Corrige o formulário de contato", url: "https://github.com", draft: false, ci: "SUCCESS", review: "REVIEW_REQUIRED", asksMe: true, author: "marina", added: 84, removed: 21, files: 5, branch: "corrige-contato", base: "main", about: "O formulário não avisava quando o e-mail era inválido. Agora mostra o erro no campo e só envia quando tudo está certo.", updatedAt: now.addingTimeInterval(-5400)), .init(repository: "loja/site", number: 12, title: "Carrinho novo", url: "https://github.com", draft: false, ci: "FAILURE", review: "", asksMe: false)], usage: usage,
            vault: .init(accounts: [.init(id: "Claude Code"), .init(id: "Codex"), .init(id: "GitHub", detail: "loja", who: "ada")],
                reaches: [.init(id: "money", who: ["elinor"], asks: ["chomp"]), .init(id: "health", who: [], asks: []), .init(id: "calendar", who: ["gantt"], asks: ["chomp", "toni"]), .init(id: "github", who: ["ada"], asks: []), .init(id: "screen", who: [], asks: ["chomp", "rita", "ada", "gantt", "elinor", "toni"])],
                accesses: [.init(id: "a1", who: Self.dev, name: "Dev", text: "Escrever em Formulario.tsx", date: now.addingTimeInterval(-600), answer: "person"), .init(id: "a2", who: "ada", name: "Ada", text: "Rodar npm test", date: now.addingTimeInterval(-4000), answer: "denied"), .init(id: "a3", who: "rita", name: "Rita", date: now.addingTimeInterval(-9000), answer: "standing")], today: 11))
        put("vida-mac", [LifeBook.board + "ensaio": LifeBook.pack(board)])
        let book = FinanceSample.book(now)
        put("vida-financas", LifeBook.entries(book))
        let notes = LifeBook.entries([CloudNote(id: UUID(), kind: "task", text: "Mandar o orçamento", day: now, state: .open)])
        put("vida-diario-" + (notes.first.map { LifeBook.shelf($0.key, $0.value).replacingOccurrences(of: "diario-", with: "") } ?? ""), notes)
    }
    /// Atende a ligação de ensaio e, num grupo, passa a palavra.
    private func ring(_ id: String) async {
        put("tone-" + id, CloudTone(mac: "ensaio"))
        try? await Task.sleep(for: .seconds(pace))
        guard let body = lock.withLock({ items["call-" + id]?.body }), let call = try? JSONDecoder().decode(CloudCall.self, from: body) else { return }
        put("tone-" + id, CloudTone(mac: "ensaio", state: .open, answer: "ensaio", who: call.talk == CloudLine.team ? "gantt" : call.talk.hasPrefix("project/") ? Self.dev : nil))
    }
    func remove(_ name: String) { lock.withLock { version += 1; items[name] = nil; log.append((version, name)) } }

    private func put(_ name: String, _ value: some Encodable) {
        guard let body = try? JSONEncoder().encode(value) else { return }
        lock.withLock { version += 1; items[name] = (body, version); log.append((version, name)) }
    }
    private func ask(_ id: String) -> CloudAsk? { lock.withLock { items["ask-" + id]?.body }.flatMap { try? JSONDecoder().decode(CloudAsk.self, from: $0) } }

    func account() async throws -> String { "ensaio" }
    func changes(since token: Data?) async throws -> CloudNews {
        lock.withLock {
            let from = token.flatMap { String(data: $0, encoding: .utf8) }.flatMap(Int.init) ?? 0
            var news = CloudNews(token: Data("\(version)".utf8), isWhole: token == nil)
            for name in Set(log.filter { $0.version > from }.map(\.name)) {
                if let item = items[name] { news.items[name] = CloudItem(body: item.body, tag: Data("\(item.version)".utf8)) } else { news.removed.append(name) }
            }
            return news
        }
    }
    func save(_ new: [String: CloudItem], removing: [String]) async throws -> [String: Data] {
        let result: (tags: [String: Data], asks: [String]) = lock.withLock {
            var tags: [String: Data] = [:], asks: [String] = []
            for (name, item) in new {
                if name.hasPrefix("ask-"), items[name] == nil { asks.append(String(name.dropFirst(4))) }
                if name.hasPrefix("wish-"), items[name] == nil { Task { await obey(name) } }
                if name.hasPrefix("call-"), items[name] == nil { let id = String(name.dropFirst(5)); Task { await ring(id) } }
                version += 1; items[name] = (item.body, version); log.append((version, name)); tags[name] = Data("\(version)".utf8)
            }
            for name in removing { version += 1; items[name] = nil; log.append((version, name)) }
            return (tags, asks)
        }
        for id in result.asks { Task { await work(id) } }
        return result.tags
    }
    func erase() async throws { lock.withLock { items = [:]; log = [] } }

    private func work(_ id: String) async {
        guard let ask = ask(id) else { return }
        let bot = ask.bot ?? (ask.agent == nil ? Self.dev : nil)
        var reply = CloudReply(mac: "ensaio", name: "MacBook", state: .working, bot: bot)
        for step in ["pensando", "mexendo em arquivos"] {
            reply.step = step; put("reply-" + id, reply)
            try? await Task.sleep(for: .seconds(pace))
        }
        if ask.agent != nil || ask.talk == CloudLine.team {
            reply.state = .done; reply.step = nil
            reply.lines = [.init(id: UUID().uuidString, bot: nil, agent: ask.agent ?? "chomp", text: teamAnswer, date: .now, by: "Claude Code · opus")]
            put("reply-" + id, reply)
            return
        }
        reply.step = "esperando você"
        reply.permits = [.init(id: "k-" + id, bot: bot, title: "Dev quer rodar um comando", place: "no Terminal · ~/Projetos/site", summary: "swift test --filter FormTests", reason: "Quero conferir se a correção do botão Salvar funciona antes de te dizer que terminei.", scene: PermitScene(.gate, "Terminal"))]
        put("reply-" + id, reply)
        while let now = self.ask(id), now.answers["k-" + id] == nil { try? await Task.sleep(for: .seconds(pace / 8)) }
        guard let now = self.ask(id) else { return }
        reply.permits = []; reply.step = "escrevendo a resposta"; put("reply-" + id, reply)
        try? await Task.sleep(for: .seconds(pace))
        guard self.ask(id) != nil else { return }
        reply.state = .done; reply.step = nil
        reply.lines = [.init(id: UUID().uuidString, bot: bot, agent: ask.agent, text: now.answers["k-" + id] == true ? answer : "Sem rodar os testes, não posso dizer que funciona.", date: .now, by: "Claude Code · opus")]
        put("reply-" + id, reply)
    }
}

/// O som de uma ligação de ensaio: nenhum microfone abre e nada toca.
@MainActor final class ReviewSound: CallSound {
    var onLevel: ((_ person: Double, _ voice: Double) -> Void)?
    var onDrop: (() -> Void)?
    private weak var call: PhoneCall?
    private var play: Task<Void, Never>?
    init(_ call: PhoneCall) { self.call = call }
    func offer() async throws -> String { "ensaio" }
    func accept(_ answer: String) async throws {
        play = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            self?.call?.said(tr("Gantt: amanhã você tem a reunião das 9h e o dentista às 15h.", "Gantt: tomorrow you have the 9 AM meeting and the dentist at 3 PM."), person: false)
            var step = 0.0
            while !Task.isCancelled { self?.onLevel?(0, 0.35 + 0.25 * sin(step)); step += 0.7; try? await Task.sleep(for: .milliseconds(100)) }
        }
    }
    func mute(_ on: Bool) {}
    func close() { play?.cancel(); onLevel = nil; onDrop = nil }
}
#endif
