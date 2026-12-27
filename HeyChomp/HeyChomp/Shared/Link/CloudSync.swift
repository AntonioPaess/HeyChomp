import Combine
import Foundation

/// Mantém os projetos iguais nos aparelhos da pessoa. O aparelho é sempre quem guarda: sem iCloud, sem
/// internet ou sem espaço, o app segue igual e tenta de novo depois.
@MainActor
final class CloudSync: ObservableObject {
    struct Memory: Codable {
        var account: String?
        var token: Data?
        /// O que o iCloud tinha da última vez.
        var items: [String: CloudItem] = [:]
        /// Projetos que a pessoa apagou aqui e o iCloud ainda não sabe.
        var deleted: Set<String> = []
    }

    @Published private(set) var isOn: Bool
    @Published private(set) var isWorking = false
    @Published private(set) var problem: CloudProblem?
    @Published private(set) var syncedAt: Date?
    /// Os modelos do Mac, do jeito que ele mandou por último.
    @Published private(set) var offer: CloudOffer?

    /// Os projetos daqui, ou `nil` quando ainda não deu para ler. Recebe a última versão combinada,
    /// para devolver intacto o que este aparelho não sabe mostrar.
    var read: @MainActor ([CloudProject]) -> [CloudProject]? = { _ in nil }
    /// Grava aqui o resultado. Falso quando não gravou.
    var apply: @MainActor (_ keep: [CloudProject], _ remove: [String]) -> Bool = { _, _ in false }
    /// Só no Mac.
    var offers: @MainActor () -> CloudOffer? = { nil }

    private let store: any CloudStore, url: URL, defaults: UserDefaults
    private var memory: Memory
    private var isApplying = false, wantsAnother = false
    /// Muda ao desligar: o que voltar da rede depois disso não vale mais.
    private var session = 0
    private var waiting: Task<Void, Never>?
    /// O que avisa que algo mudou neste aparelho.
    var watching: [AnyCancellable] = []
    private static let offKey = "cloud.off", projects = "project-", models = "models"

    init(store: any CloudStore, url: URL, defaults: UserDefaults = .standard) {
        self.store = store; self.url = url; self.defaults = defaults
        isOn = !defaults.bool(forKey: Self.offKey)
        memory = (try? JSONDecoder().decode(Memory.self, from: Data(contentsOf: url))) ?? Memory()
        offer = Self.decode(memory.items[Self.models])
    }

    /// Alguma coisa mudou neste aparelho.
    func touch() {
        guard isOn, !isApplying else { return }
        waiting?.cancel()
        waiting = Task { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { await sync() } }
    }

    /// A pessoa apagou este projeto aqui.
    func deleted(_ id: String) {
        guard isOn, !isApplying, memory.items[Self.projects + id] != nil else { return }
        memory.deleted.insert(id); keep()
    }

    func turnOn() { guard !isOn else { return }; set(true); problem = nil; Task { await sync() } }

    /// Para de sincronizar. Tudo continua neste aparelho; `erasing` apaga também o que está no iCloud.
    @discardableResult func turnOff(erasing: Bool = false) async -> Bool {
        stop(); problem = nil
        guard erasing else { return true }
        do { try await store.erase(); return true } catch { problem = error as? CloudProblem ?? .other; return false }
    }

    /// Desliga e esquece, sem tocar no iCloud.
    func stop() {
        session += 1; waiting?.cancel(); wantsAnother = false
        set(false); memory = Memory(); offer = nil; syncedAt = nil
        try? FileManager.default.removeItem(at: url)
    }
    /// Outro aparelho apagou o que estava no iCloud.
    func stopErased() { stop(); problem = .erased }
    private func set(_ on: Bool) { isOn = on; defaults.set(!on, forKey: Self.offKey) }

    func sync() async {
        guard isOn else { return }
        guard !isWorking else { wantsAnother = true; return }
        isWorking = true
        let session = session
        defer { isWorking = false }
        var tries = 0
        repeat {
            wantsAnother = false; tries += 1
            do {
                try await round(session)
                guard session == self.session else { return }
                problem = nil; syncedAt = .now
            } catch {
                guard session == self.session else { return }
                let cause = error as? CloudProblem ?? .other
                if cause == .conflict { wantsAnother = true; if tries >= 4 { problem = .offline } }
                else if cause == .erased { stop(); problem = .erased; return }
                else { problem = cause; return }
            }
        } while wantsAnother && tries < 4
    }

    private func round(_ session: Int) async throws {
        let who = try await store.account()
        guard session == self.session else { return }
        // Outra conta no aparelho: o que se sabia da anterior não serve para comparar.
        var next = memory.account == who ? memory : Memory(account: who)
        let news = try await store.changes(since: next.token)
        guard session == self.session else { return }
        // O que foi apagado aqui enquanto a rede respondia.
        next.deleted.formUnion(memory.deleted)
        let base = Self.projects(in: next.items)
        if news.isWhole { next.items = news.items } else {
            next.items.merge(news.items) { $1 }
            for name in news.removed { next.items[name] = nil }
        }
        next.token = news.token ?? next.token
        let there = Self.projects(in: next.items)
        guard let here = read(base) else { return }
        let plan = CloudMerge.plan(base: base, here: here, there: there, deleted: next.deleted)
        if !plan.removeHere.isEmpty || plan.keep.contains(where: { project in here.first { $0.id == project.id } != project }) {
            isApplying = true
            defer { isApplying = false }
            guard apply(plan.keep, plan.removeHere) else { throw CloudProblem.other }
        }
        next.deleted = next.deleted.intersection(plan.removeThere)
        memory = next; keep()
        offer = Self.decode(next.items[Self.models])

        var sending: [String: CloudItem] = [:]
        for project in plan.keep where there.first(where: { $0.id == project.id }) != project {
            let name = Self.projects + project.id
            sending[name] = CloudItem(body: try JSONEncoder().encode(project), tag: next.items[name]?.tag ?? Data())
        }
        if let mine = offers(), mine != offer { sending[Self.models] = CloudItem(body: try JSONEncoder().encode(mine), tag: next.items[Self.models]?.tag ?? Data()) }
        let removing = plan.removeThere.map { Self.projects + $0 }
        guard !sending.isEmpty || !removing.isEmpty else { return }
        let tags = try await store.save(sending, removing: removing)
        guard session == self.session else { return }
        for (name, item) in sending { memory.items[name] = CloudItem(body: item.body, tag: tags[name] ?? item.tag) }
        for name in removing { memory.items[name] = nil }
        memory.deleted.subtract(plan.removeThere)
        keep()
        offer = Self.decode(memory.items[Self.models])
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

    private static func projects(in items: [String: CloudItem]) -> [CloudProject] { items.filter { $0.key.hasPrefix(projects) }.sorted { $0.key < $1.key }.compactMap { decode($0.value) } }
    private static func decode<Value: Decodable>(_ item: CloudItem?) -> Value? { item.flatMap { try? JSONDecoder().decode(Value.self, from: $0.body) } }

    /// Uma linha para os Ajustes.
    func status(_ en: Bool) -> String {
        switch problem {
        case .noAccount: return en ? "Sign in to iCloud in this device's Settings" : "Entre no iCloud nos Ajustes deste aparelho"
        case .full: return en ? "Your iCloud is full. Everything stays saved here" : "Seu iCloud está cheio. Tudo continua salvo aqui"
        case .offline: return en ? "No connection now. I'll try again" : "Sem conexão agora. Tento de novo"
        case .erased: return en ? "Erased from iCloud on another device. It's all still here" : "Apagado do iCloud em outro aparelho. Aqui continua tudo"
        case .other, .conflict: return en ? "Couldn't sync now. I'll try again" : "Não consegui sincronizar agora. Tento de novo"
        case nil: break
        }
        guard isOn else { return en ? "Everything stays only on this device" : "Tudo só neste aparelho" }
        return syncedAt.map { (en ? "Projects, conversations, finances, journal and focus up to date at " : "Projetos, conversas, finanças, diário e foco em dia às ") + $0.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) } ?? (en ? "Projects, conversations, finances, journal and focus on all your devices" : "Projetos, conversas, finanças, diário e foco nos seus aparelhos")
    }
}
