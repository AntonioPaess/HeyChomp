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
    /// A conversa e a fala da pessoa, com o mesmo endereço que elas têm em `CloudLine`.
    var talk: String?
    var line: String?
    /// O iPhone já está respondendo a parte de saúde. Ausente nas versões que não dividiam o pedido.
    var healthHere: Bool?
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
        /// Por que ele precisa disto. Ausente nas versões que não explicavam.
        var reason: String?
        /// O desenho do cartão. Ausente nas versões de antes da 194.
        var scene: PermitScene?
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

/// O que o Mac faz agora sem que o iPhone tenha pedido, e as permissões que isso espera. Só ele escreve.
struct MacNow: Codable, Equatable, Sendable {
    struct Need: Codable, Equatable, Sendable, Identifiable {
        var permit: CloudReply.Permit
        /// A conversa de onde o pedido saiu, com o endereço de `CloudLine`.
        var talk: String?
        var date: Date
        /// Pode falar de saúde: o conteúdo não vai, e a resposta só vale no Mac.
        var sealed: Bool?
        var id: String { permit.id }
    }
    struct Work: Codable, Equatable, Sendable, Identifiable {
        /// "ada" ou o id do bot.
        var who: String
        var name: String
        var talk: String
        var text: String?
        var step: String?
        var since: Date
        var id: String { talk }
    }
    /// O último trabalho que terminou.
    struct Done: Codable, Equatable, Sendable, Identifiable {
        var id: String
        var who: String
        var name: String
        var talk: String
        var text: String?
        var failed: Bool
        var date: Date
    }
    var mac: String
    var name: String
    var date = Date.now
    var needs: [Need] = []
    var works: [Work] = []
    var done: Done?

    /// Enquanto trabalha, o Mac confirma a cada dois minutos. Depois de dez sem notícia, ele pode ter sido desligado.
    func isFresh(_ now: Date = .now) -> Bool { now.timeIntervalSince(date) < 600 }
    func says(sameAs other: MacNow?) -> Bool { guard var other else { return false }; other.date = date; return self == other }
}

/// A resposta do iPhone ou do Watch a uma permissão de `MacNow`. O Mac apaga depois de usar.
struct MacSay: Codable, Equatable, Sendable, Identifiable {
    var id = UUID().uuidString
    var mac: String
    var permit: String
    var allow: Bool
    var date = Date.now
}

/// O iPhone quer falar ao vivo com alguém da equipe. O som vai direto entre ele e o ChatGPT; por aqui passa só
/// o aperto de mão da ligação. Nenhuma palavra dita entra no iCloud. Só o iPhone escreve.
struct CloudCall: Codable, Equatable, Sendable, Identifiable {
    var id = UUID().uuidString
    var from: String
    /// Com quem: o endereço da conversa, como em `CloudLine`.
    var talk: String
    var offer: String
    var english = false
    var date = Date.now
}

/// O que o Mac responde à ligação. Só ele escreve.
struct CloudTone: Codable, Equatable, Sendable {
    enum State: String, Codable, Sendable { case calling, open, over }
    var mac: String
    var state = State.calling
    var answer: String?
    /// "ada" ou o id do bot que está sendo ouvido, num grupo, ou o especialista que atendeu.
    var who: String?
    var problem: String?
    var date = Date.now
}

/// O correio entre os aparelhos: guarda o que falta mandar e confere o que chegou.
@MainActor
class CloudBox: ObservableObject {
    struct Memory: Codable {
        var account: String?
        var token: Data?
        /// O que o iCloud tem.
        var items: [String: CloudItem] = [:]
        /// O que falta mandar. Vale o último de cada nome.
        var outbox: [String: Data] = [:]
        var removing: Set<String> = []
        /// As falas que este aparelho já recebeu ou mandou (`CloudTalks`).
        var known: Set<String>?
        /// O que os dois lados tinham em comum da última vez (`CloudLife`).
        var base: [String: Data]?
    }

    @Published fileprivate(set) var problem: CloudProblem?

    private let store: any CloudStore, url: URL
    fileprivate(set) var memory: Memory
    private var checkedAccount: Date?, session = 0
    private var isWorking = false, again = false
    private var nap: Task<Void, Never>?
    /// Quanto vai de cada vez: o CloudKit recusa envios maiores.
    private static let mostItems = 150, mostBytes = 900_000

    init(store: any CloudStore, url: URL) {
        self.store = store; self.url = url
        memory = (try? JSONDecoder().decode(Memory.self, from: Data(contentsOf: url))) ?? Memory()
        read()
    }

    /// O que está guardado mudou.
    func read() {}
    /// Depois de ler e depois de mandar. O que for guardado aqui ainda vai na mesma volta.
    func news() {}
    /// O que havia no iCloud foi apagado de propósito. Verdadeiro para parar em vez de mandar tudo de novo.
    func erased() -> Bool { false }
    /// A lista inteira veio: verdadeiro quando o vazio dela só pode ser um apagamento.
    func looksErased(_ items: [String: CloudItem]) -> Bool { false }

    fileprivate func set(_ name: String, _ body: Data?) {
        guard let body, memory.outbox[name] ?? memory.items[name]?.body != body else { return }
        memory.outbox[name] = body; memory.removing.remove(name)
        keep(); read()
    }

    fileprivate func drop(_ names: [String]) {
        let known = names.filter { memory.items[$0] != nil || memory.outbox[$0] != nil }
        guard !known.isEmpty else { return }
        for name in known { memory.outbox[name] = nil; memory.removing.insert(name) }
        keep(); read()
    }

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
                if cause == .erased, erased() { return }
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
        if news.isWhole, looksErased(news.items) { throw CloudProblem.erased }
        if news.isWhole { memory.items = news.items } else {
            memory.items.merge(news.items) { $1 }
            for name in news.removed { memory.items[name] = nil }
        }
        memory.token = news.token ?? memory.token
        memory.removing.formIntersection(memory.items.keys)
        if news.isWhole || !news.items.isEmpty || !news.removed.isEmpty { keep(); read() }
        self.news()

        var sending: [String: Data] = [:], size = 0
        for (name, body) in memory.outbox.sorted(by: { $0.key < $1.key }) where sending.isEmpty || (sending.count < Self.mostItems && size + body.count < Self.mostBytes) { sending[name] = body; size += body.count }
        let removing = Set(memory.removing.sorted().prefix(Self.mostItems))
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
        self.news()
        if !memory.outbox.isEmpty || !memory.removing.isEmpty { again = true }
    }

    fileprivate func keep() {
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

/// Os pedidos do iPhone e o que o Mac responde.
@MainActor
final class CloudDesk: CloudBox {
    @Published private(set) var asks: [String: CloudAsk] = [:]
    @Published private(set) var replies: [String: CloudReply] = [:]
    @Published private(set) var nows: [String: MacNow] = [:]
    @Published private(set) var says: [String: MacSay] = [:]
    @Published private(set) var calls: [String: CloudCall] = [:]
    @Published private(set) var tones: [String: CloudTone] = [:]
    @Published private(set) var powers: [String: MacPower] = [:]
    @Published private(set) var wishes: [String: PowerWish] = [:]
    var onNews: @MainActor () -> Void = {}
    static let power = "power-", wish = "wish-"
    static let ask = "ask-", reply = "reply-", now = "now-", say = "say-", call = "call-", tone = "tone-"

    override func news() { onNews() }

    func put(_ ask: CloudAsk) { set(Self.ask + ask.id, try? JSONEncoder().encode(ask)) }
    func put(_ reply: CloudReply, for id: String) { set(Self.reply + id, try? JSONEncoder().encode(reply)) }

    func put(_ now: MacNow) { set(Self.now + now.mac, try? JSONEncoder().encode(now)) }
    func put(_ say: MacSay) { set(Self.say + say.id, try? JSONEncoder().encode(say)) }
    func put(_ call: CloudCall) { set(Self.call + call.id, try? JSONEncoder().encode(call)) }
    func put(_ tone: CloudTone, for id: String) { set(Self.tone + id, try? JSONEncoder().encode(tone)) }
    func put(_ power: MacPower) { set(Self.power + power.mac, try? JSONEncoder().encode(power)) }
    func put(_ wish: PowerWish) { set(Self.wish + wish.id, try? JSONEncoder().encode(wish)) }
    func dropPower(_ mac: String) { drop([Self.power + mac]) }
    func dropWishes(_ ids: [String]) { drop(ids.map { Self.wish + $0 }) }
    func dropCall(_ id: String) { drop([Self.call + id, Self.tone + id]) }
    func dropNow(_ mac: String) { drop([Self.now + mac]) }
    func dropSays(_ ids: [String]) { drop(ids.map { Self.say + $0 }) }
    func sentNow(_ mac: String) -> MacNow? { memory.items[Self.now + mac].flatMap { try? JSONDecoder().decode(MacNow.self, from: $0.body) } }

    /// Tira do iCloud o pedido e a resposta.
    func drop(_ id: String) { drop([Self.ask + id, Self.reply + id]) }
    func dropReply(_ id: String) { drop([Self.reply + id]) }

    /// A resposta que está no iCloud, sem contar a que falta mandar.
    func sentReply(_ id: String) -> CloudReply? { memory.items[Self.reply + id].flatMap { try? JSONDecoder().decode(CloudReply.self, from: $0.body) } }
    /// Outro Mac pegou antes.
    func giveUpReply(_ id: String) { if memory.outbox.removeValue(forKey: Self.reply + id) != nil { keep(); read() } }

    override func read() {
        var asks: [String: CloudAsk] = [:], replies: [String: CloudReply] = [:], nows: [String: MacNow] = [:], says: [String: MacSay] = [:]
        var calls: [String: CloudCall] = [:], tones: [String: CloudTone] = [:]
        let bodies = memory.items.mapValues(\.body).merging(memory.outbox) { $1 }.filter { !memory.removing.contains($0.key) }
        for (name, body) in bodies {
            if name.hasPrefix(Self.ask) { asks[String(name.dropFirst(Self.ask.count))] = try? JSONDecoder().decode(CloudAsk.self, from: body) }
            if name.hasPrefix(Self.reply) { replies[String(name.dropFirst(Self.reply.count))] = try? JSONDecoder().decode(CloudReply.self, from: body) }
        }
        for (name, body) in bodies {
            if name.hasPrefix(Self.now) { nows[String(name.dropFirst(Self.now.count))] = try? JSONDecoder().decode(MacNow.self, from: body) }
            if name.hasPrefix(Self.say) { says[String(name.dropFirst(Self.say.count))] = try? JSONDecoder().decode(MacSay.self, from: body) }
        }
        for (name, body) in bodies {
            if name.hasPrefix(Self.call) { calls[String(name.dropFirst(Self.call.count))] = try? JSONDecoder().decode(CloudCall.self, from: body) }
            if name.hasPrefix(Self.tone) { tones[String(name.dropFirst(Self.tone.count))] = try? JSONDecoder().decode(CloudTone.self, from: body) }
        }
        var powers: [String: MacPower] = [:], wishes: [String: PowerWish] = [:]
        for (name, body) in bodies {
            if name.hasPrefix(Self.power) { powers[String(name.dropFirst(Self.power.count))] = try? JSONDecoder().decode(MacPower.self, from: body) }
            if name.hasPrefix(Self.wish) { wishes[String(name.dropFirst(Self.wish.count))] = try? JSONDecoder().decode(PowerWish.self, from: body) }
        }
        if powers != self.powers { self.powers = powers }
        if wishes != self.wishes { self.wishes = wishes }
        if calls != self.calls { self.calls = calls }
        if tones != self.tones { self.tones = tones }
        if nows != self.nows { self.nows = nows }
        if says != self.says { self.says = says }
        if asks != self.asks { self.asks = asks }
        if replies != self.replies { self.replies = replies }
    }
}

/// Uma fala de uma conversa, igual em todos os aparelhos da pessoa. Nunca muda depois de escrita.
/// Fala que usou dados de saúde não vira `CloudLine`: quem monta a lista já a deixa de fora.
struct CloudLine: Codable, Equatable, Sendable, Identifiable {
    /// O mesmo nos dois aparelhos.
    var id: String
    /// "team", "project/<id>", "bot/<id>" ou "agent/<nome>/<id da conversa>".
    var talk: String
    /// "you", "bot/<id>" ou "agent/<nome>".
    var who: String
    var text: String
    var date: Date
    /// O modelo que respondeu.
    var by: String?
    /// Aviso, e não resposta.
    var isNotice: Bool?
    static let you = "you", team = "team"
}

/// Mantém as conversas iguais nos aparelhos. Cada fala é um item, então dois aparelhos escrevendo ao
/// mesmo tempo só se somam. Uma fala só some daqui quando alguém apagou a conversa.
@MainActor
final class CloudTalks: CloudBox {
    static let line = "line-"
    var isOn: @MainActor () -> Bool = { false }
    /// As falas daqui que podem ir, ou `nil` quando ainda não deu para ler.
    var lines: @MainActor () -> [CloudLine]? = { nil }
    /// Grava as novas e tira as apagadas. Devolve as que conseguiu gravar; as outras voltam na próxima vez.
    var apply: @MainActor (_ new: [CloudLine], _ gone: Set<String>) -> Set<String>? = { _, _ in nil }
    var onErased: @MainActor () -> Void = {}
    /// Tira senhas e chaves do texto antes de mandar.
    var clean: @MainActor (String) -> String = { $0 }
    private var waiting: Task<Void, Never>?
    private var isApplying = false

    override func erased() -> Bool { reset(); problem = .erased; onErased(); return true }
    /// O que ainda não foi não conta: uma primeira vez sem internet não é um apagamento.
    override func looksErased(_ items: [String: CloudItem]) -> Bool { !(memory.known ?? []).subtracting(memory.outbox.keys).isEmpty && !items.keys.contains { $0.hasPrefix(Self.line) } }

    func sync() async { if isOn() { await round() } }
    /// Uma conversa mudou neste aparelho. Mudanças seguidas vão juntas, mas nenhuma adia o envio.
    func touch() {
        guard isOn(), !isApplying, waiting == nil else { return }
        waiting = Task { try? await Task.sleep(for: .seconds(1)); waiting = nil; await sync() }
    }

    /// A pessoa apagou esta conversa aqui: sai do iCloud, e dali dos outros aparelhos.
    func forget(_ talks: Set<String>) {
        guard isOn(), !isApplying, !talks.isEmpty else { return }
        let names = Set(memory.items.filter { name, item in name.hasPrefix(Self.line) && talks.contains(Self.talk(item.body)) }.map(\.key) + memory.outbox.filter { talks.contains(Self.talk($0.value)) }.map(\.key))
        guard !names.isEmpty else { return }
        memory.known?.subtract(names)
        drop(names.sorted())
        Task { await sync() }
    }

    override func news() {
        guard isOn(), let here = lines() else { return }
        var known = memory.known ?? [], changed = false
        // Já está lá: escrita por outro aparelho com o mesmo nome, e fala não muda.
        for name in memory.outbox.keys where memory.items[name] != nil { memory.outbox[name] = nil; changed = true }
        var new: [String: CloudLine] = [:]
        for (name, item) in memory.items where name.hasPrefix(Self.line) && !known.contains(name) && !memory.removing.contains(name) { new[name] = try? JSONDecoder().decode(CloudLine.self, from: item.body) }
        let gone = known.filter { memory.items[$0] == nil && memory.outbox[$0] == nil }
        if !new.isEmpty || !gone.isEmpty {
            isApplying = true
            defer { isApplying = false }
            guard let taken = apply(new.values.sorted { $0.date < $1.date }, Set(gone.map { String($0.dropFirst(Self.line.count)) })) else { return }
            known.subtract(gone)
            for (name, line) in new where taken.contains(line.id) { known.insert(name) }
            changed = true
        }
        for line in here {
            let name = Self.line + line.id
            guard !known.contains(name), !gone.contains(name), memory.items[name] == nil, !memory.removing.contains(name) else { continue }
            var line = line
            line.text = clean(line.text)
            guard let body = try? JSONEncoder().encode(line) else { continue }
            memory.outbox[name] = body; known.insert(name); changed = true
        }
        // O texto já mora na conversa: aqui basta saber de qual ela é.
        for (name, item) in memory.items where !item.tag.isEmpty && known.contains(name) { memory.items[name] = CloudItem(body: Data(Self.talk(item.body).utf8), tag: Data()); changed = true }
        if changed { memory.known = known; keep() }
    }

    private static func talk(_ body: Data) -> String { (try? JSONDecoder().decode(CloudLine.self, from: body))?.talk ?? String(decoding: body, as: UTF8.self) }
}

/// Finanças, diário e foco iguais nos aparelhos, e o resumo do Mac para o iPhone.
@MainActor
final class CloudLife: CloudBox {
    private static let shelf = "vida-"
    /// Este aparelho, em um código sorteado.
    let device: String
    var isOn: @MainActor () -> Bool = { false }
    /// O que há aqui, ou `nil` quando ainda não deu para ler.
    var entries: @MainActor () -> LifeBook.Entries? = { nil }
    /// Grava aqui o resultado. Falso quando não gravou.
    var apply: @MainActor (LifeBook.Entries) -> Bool = { _ in false }
    var onErased: @MainActor () -> Void = {}
    /// O que veio dos outros aparelhos pode ter mudado.
    var onNews: @MainActor () -> Void = {}
    private var waiting: Task<Void, Never>?
    private var isApplying = false, hasOpened = false

    init(store: any CloudStore, url: URL, defaults: UserDefaults = .standard) {
        let key = "cloud.device", known = defaults.string(forKey: key) ?? UUID().uuidString
        defaults.set(known, forKey: key)
        device = known
        super.init(store: store, url: url)
    }

    /// O que estava em dia da última vez.
    var base: LifeBook.Entries { memory.base ?? [:] }
    override func read() { onNews() }

    override func erased() -> Bool { reset(); problem = .erased; onErased(); return true }
    override func looksErased(_ items: [String: CloudItem]) -> Bool { !base.isEmpty && !items.keys.contains { $0.hasPrefix(Self.shelf) } }

    func sync() async { if isOn() { await round() } }
    func touch() {
        guard isOn(), !isApplying else { return }
        waiting?.cancel()
        waiting = Task { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { await sync() } }
    }

    override func news() {
        guard isOn(), var here = entries() else { return }
        // O que é de uma versão mais nova fica guardado como veio.
        var there: LifeBook.Entries = [:], shelves: [String: LifeBook.Entries] = [:], known: [String: LifeBook.Entries] = [:]
        for (name, item) in memory.items where name.hasPrefix(Self.shelf) {
            guard let all = LifeBook.open(LifeBook.Entries.self, item.body) else { continue }
            for (key, data) in all {
                if let same = LifeBook.normal(key, data) { there[key] = same; known[name, default: [:]][key] = same }
                else { shelves[name, default: [:]][key] = data; known[name, default: [:]][key] = data }
            }
        }
        if !hasOpened {
            hasOpened = true
            // Um arquivo que sumiu ou estragou aqui não apaga nada no iCloud: volta de lá.
            for group in LifeBook.groups where !here.keys.contains(where: { key in group.contains { key.hasPrefix($0) } }) { memory.base = base.filter { item in !group.contains { item.key.hasPrefix($0) } } }
        }
        for (key, data) in base where LifeBook.isElsewhere(key, device) { here[key] = data }
        let all = LifeBook.merge(base: base, here: here, there: there)
        if all != here {
            isApplying = true
            defer { isApplying = false }
            guard apply(all) else { return }
        }
        for (key, data) in all { shelves[Self.shelf + LifeBook.shelf(key, data), default: [:]][key] = data }
        let outbox = memory.outbox.filter { !$0.key.hasPrefix(Self.shelf) }.merging(shelves.filter { known[$0.key] != $0.value }.mapValues { LifeBook.pack($0) }) { $1 }
        let gone = Set(known.keys).subtracting(shelves.keys), removing = memory.removing.filter { !$0.hasPrefix(Self.shelf) }.union(gone)
        guard outbox != memory.outbox || removing != memory.removing || memory.base != there else { return }
        memory.outbox = outbox; memory.removing = removing; memory.base = there
        keep(); read()
    }
}
