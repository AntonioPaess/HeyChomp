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
        self.pace = pace
        func model(_ provider: String, _ model: String, _ title: String) -> CloudOffer.Choice { .init(ref: BotModelRef(provider: provider, model: model), title: title) }
        put("models", CloudOffer(mac: "MacBook", models: [
            model("codex", "default", "Codex"), model("codex", "gpt-6.3-astra", "Codex · gpt-6.3-astra"), model("claudeCode", "default", "Claude Code"), model("claudeCode", "opus", "Claude Code · opus"),
            model("claudeCode", "sonnet", "Claude Code · sonnet"), model("antigravity", "default", "Antigravity"), model("appleOnDevice", "default", "Apple no aparelho"),
        ], asks: true, team: true))
        put("project-" + Self.project, CloudProject(id: Self.project, name: "Site", about: "loja de plantas", bots: [
            CloudBot(id: Self.dev, name: "Dev", job: "developer", trait: "glasses", paint: "blue", brief: "Escreve e corrige o código", model: BotModelRef(provider: "claudeCode", model: "opus")),
            CloudBot(id: Self.ana, name: "Ana", job: "quality", trait: "sprout", paint: "coral", brief: "Testa tudo"),
        ]))
        if Self.isOn { startChat() }
    }

    /// Uma conversa com a Elinor que a pessoa começou no Mac.
    static let chat = "44444444-4444-4444-4444-444444444444"
    func startChat() {
        let talk = "agent/elinor/" + Self.chat, now = Date.now
        put("line-55555555-5555-5555-5555-555555555555", CloudLine(id: "55555555-5555-5555-5555-555555555555", talk: talk, who: CloudLine.you, text: "Compara conta digital com conta de banco", date: now.addingTimeInterval(-90)))
        put("line-66666666-6666-6666-6666-666666666666", CloudLine(id: "66666666-6666-6666-6666-666666666666", talk: talk, who: "agent/elinor", text: "A digital costuma não ter tarifa mensal. O banco tem agência, se você usa dinheiro vivo.", date: now.addingTimeInterval(-60), by: "Claude Code · opus"))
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
        reply.permits = [.init(id: "k-" + id, bot: bot, title: "Dev quer rodar um comando", place: "no Terminal · ~/Projetos/site", summary: "swift test --filter FormTests", reason: "Quero conferir se a correção do botão Salvar funciona antes de te dizer que terminei.")]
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
#endif
