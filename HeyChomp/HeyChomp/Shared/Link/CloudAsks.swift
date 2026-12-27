import Combine
import Foundation

/// Um pedido que o iPhone deixa no iCloud da pessoa para o Mac fazer. Só o iPhone escreve nele, e some
/// do iCloud quando a resposta chega ou a conversa é apagada.
struct CloudAsk: Codable, Equatable, Sendable, Identifiable {
    /// Uma fala de antes, para quem responde saber do que se trata. `who` vazio é de quem responde.
    struct Line: Codable, Equatable, Sendable { var who: String?; var text: String }
    var id = UUID().uuidString
    /// O aparelho que pediu.
    var from: String
    /// O grupo do projeto, ou o projeto do bot.
    var project: String?
    var bot: String?
    var agent: String?
    var text: String
    /// Vazio usa o modelo de cada bot.
    var model: BotModelRef?
    var history: [Line] = []
    var date = Date.now
    var english = false
    /// O que a pessoa respondeu a cada permissão.
    var answers: [String: Bool] = [:]
}

/// O andamento e a resposta. Só o Mac que pegou o pedido escreve.
struct CloudReply: Codable, Equatable, Sendable {
    enum State: String, Codable, Sendable { case queued, working, done, failed }
    struct Line: Codable, Equatable, Sendable, Identifiable {
        var id: String
        var bot: String?
        var agent: String?
        var text: String
        var date: Date
        var isNotice = false
        /// O modelo que respondeu.
        var by: String?
    }
    struct Permit: Codable, Equatable, Sendable, Identifiable {
        var id: String
        var bot: String?
        var agent: String?
        var title: String
        var place: String
        var summary: String
        /// O pedido inteiro, quando o resumo foi cortado.
        var detail: String?
    }
    var mac: String
    var name: String
    var state = State.queued
    /// Quem está trabalhando agora, e em quê.
    var bot: String?
    var step: String?
    var lines: [Line] = []
    var permits: [Permit] = []
    var problem: String?
    var date = Date.now
    var isOver: Bool { state == .done || state == .failed }
}

/// O correio entre os aparelhos: guarda o que falta mandar e confere o que chegou.
@MainActor
final class CloudDesk: ObservableObject {
    struct Memory: Codable {
        var account: String?
        var token: Data?
        /// O que o iCloud tem.
        var items: [String: CloudItem] = [:]
        /// O que falta mandar. Vale o último de cada nome.
        var outbox: [String: Data] = [:]
        var removing: Set<String> = []
    }

    @Published private(set) var asks: [String: CloudAsk] = [:]
    @Published private(set) var replies: [String: CloudReply] = [:]
    @Published private(set) var problem: CloudProblem?
    /// Depois de ler e depois de mandar. O que for guardado aqui ainda vai na mesma volta.
    var onNews: @MainActor () -> Void = {}

    private let store: any CloudStore, url: URL
    private var memory: Memory
    private var checkedAccount: Date?, session = 0
    private var isWorking = false, again = false
    private var nap: Task<Void, Never>?
    static let ask = "ask-", reply = "reply-"

    init(store: any CloudStore, url: URL) {
        self.store = store; self.url = url
        memory = (try? JSONDecoder().decode(Memory.self, from: Data(contentsOf: url))) ?? Memory()
        read()
    }

    func put(_ ask: CloudAsk) { set(Self.ask + ask.id, try? JSONEncoder().encode(ask)) }
    func put(_ reply: CloudReply, for id: String) { set(Self.reply + id, try? JSONEncoder().encode(reply)) }
    private func set(_ name: String, _ body: Data?) {
        guard let body, memory.outbox[name] ?? memory.items[name]?.body != body else { return }
        memory.outbox[name] = body; memory.removing.remove(name)
        keep(); read()
    }

    /// Tira do iCloud o pedido e a resposta.
    func drop(_ id: String) { drop([Self.ask + id, Self.reply + id]) }
    func dropReply(_ id: String) { drop([Self.reply + id]) }
    private func drop(_ names: [String]) {
        let known = names.filter { memory.items[$0] != nil || memory.outbox[$0] != nil }
        guard !known.isEmpty else { return }
        for name in known { memory.outbox[name] = nil; memory.removing.insert(name) }
        keep(); read()
    }

    /// A resposta que está no iCloud, sem contar a que falta mandar.
    func sentReply(_ id: String) -> CloudReply? { memory.items[Self.reply + id].flatMap { try? JSONDecoder().decode(CloudReply.self, from: $0.body) } }
    /// Outro Mac pegou antes.
    func giveUpReply(_ id: String) { if memory.outbox.removeValue(forKey: Self.reply + id) != nil { keep(); read() } }

    /// Confere no ritmo pedido até ser cancelado. `kick` adianta a próxima volta.
    func run(pace: @escaping @MainActor () -> Duration) async {
        while !Task.isCancelled {
            await round()
            guard !Task.isCancelled else { return }
            let pause = pace(), nap = Task { _ = try? await Task.sleep(for: pause) }
            self.nap = nap
            await withTaskCancellationHandler { await nap.value } onCancel: { nap.cancel() }
        }
    }
    func kick() { if isWorking { again = true } else { nap?.cancel() } }

    /// Esquece tudo, sem tocar no iCloud.
    func reset() {
        session += 1; memory = Memory(); checkedAccount = nil; problem = nil
        try? FileManager.default.removeItem(at: url)
        read()
    }

    func round() async {
        guard !isWorking else { again = true; return }
        isWorking = true
        defer { isWorking = false }
        var conflicts = 0
        repeat {
            again = false
            let session = session
            do {
                try await turn(session)
                guard session == self.session else { return }
                if problem != nil { problem = nil }
            } catch {
                guard session == self.session else { return }
                let cause = error as? CloudProblem ?? .other
                guard cause == .conflict || cause == .erased, conflicts < 3 else { problem = cause; return }
                if cause == .erased { memory.items = [:]; memory.token = nil; memory.removing = []; keep(); read() }
                conflicts += 1; again = true
            }
        } while again && !Task.isCancelled
    }

    private func turn(_ session: Int) async throws {
        if checkedAccount.map({ Date.now.timeIntervalSince($0) > 300 }) ?? true {
            let who = try await store.account()
            guard session == self.session else { return }
            // Outra conta no aparelho: nada da anterior segue para ela.
            if let old = memory.account, old != who { memory = Memory() }
            memory.account = who; checkedAccount = .now
        }
        let news = try await store.changes(since: memory.token)
        guard session == self.session else { return }
        if news.isWhole { memory.items = news.items } else {
            memory.items.merge(news.items) { $1 }
            for name in news.removed { memory.items[name] = nil }
        }
        memory.token = news.token ?? memory.token
        memory.removing.formIntersection(memory.items.keys)
        if news.isWhole || !news.items.isEmpty || !news.removed.isEmpty { keep(); read() }
        onNews()

        let sending = memory.outbox, removing = memory.removing
        guard !sending.isEmpty || !removing.isEmpty else { return }
        let tags = try await store.save(sending.reduce(into: [:]) { $0[$1.key] = CloudItem(body: $1.value, tag: memory.items[$1.key]?.tag ?? Data()) }, removing: removing.sorted())
        guard session == self.session else { return }
        for (name, body) in sending {
            memory.items[name] = CloudItem(body: body, tag: tags[name] ?? Data())
            if memory.outbox[name] == body { memory.outbox[name] = nil }
        }
        for name in removing { memory.items[name] = nil }
        memory.removing.subtract(removing)
        keep(); read()
        onNews()
        if !memory.outbox.isEmpty || !memory.removing.isEmpty { again = true }
    }

    private func read() {
        var asks: [String: CloudAsk] = [:], replies: [String: CloudReply] = [:]
        let bodies = memory.items.mapValues(\.body).merging(memory.outbox) { $1 }.filter { !memory.removing.contains($0.key) }
        for (name, body) in bodies {
            if name.hasPrefix(Self.ask) { asks[String(name.dropFirst(Self.ask.count))] = try? JSONDecoder().decode(CloudAsk.self, from: body) }
            if name.hasPrefix(Self.reply) { replies[String(name.dropFirst(Self.reply.count))] = try? JSONDecoder().decode(CloudReply.self, from: body) }
        }
        if asks != self.asks { self.asks = asks }
        if replies != self.replies { self.replies = replies }
    }

    private func keep() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        let options: Data.WritingOptions = .atomic
        #endif
        try? JSONEncoder().encode(memory).write(to: url, options: options)
        #if os(macOS)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        #endif
    }
}
