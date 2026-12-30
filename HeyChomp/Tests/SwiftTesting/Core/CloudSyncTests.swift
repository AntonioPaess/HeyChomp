import Foundation
import Testing

/// Um iCloud de mentira, dividido pelos aparelhos do teste. Guarda uma versão por item, como o de verdade.
final class FakeCloud: CloudStore, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: (body: Data, version: Int)] = [:], log: [(version: Int, name: String)] = [], version = 0, isErased = false
    var failure: CloudProblem?, who = "ana"
    /// Roda uma vez antes do próximo envio, para imitar o outro aparelho chegando na frente.
    var beforeSave: (@Sendable () async -> Void)?
    var names: [String] { lock.withLock { items.keys.sorted() } }

    func account() async throws -> String { if let failure { throw failure }; return who }
    func changes(since token: Data?) async throws -> CloudNews {
        if let failure { throw failure }
        return try lock.withLock {
            if isErased { guard token == nil else { throw CloudProblem.erased }; isErased = false }
            let from = token.flatMap { String(data: $0, encoding: .utf8) }.flatMap(Int.init) ?? 0
            var news = CloudNews(token: Data("\(version)".utf8), isWhole: token == nil)
            for name in Set(log.filter { $0.version > from }.map(\.name)) {
                if let item = items[name] { news.items[name] = CloudItem(body: item.body, tag: Data("\(item.version)".utf8)) } else { news.removed.append(name) }
            }
            return news
        }
    }
    func save(_ new: [String: CloudItem], removing: [String]) async throws -> [String: Data] {
        if let hook = beforeSave { beforeSave = nil; await hook() }
        if let failure { throw failure }
        return try lock.withLock {
            for (name, item) in new where items[name].map({ Data("\($0.version)".utf8) }) ?? Data() != item.tag { throw CloudProblem.conflict }
            var tags: [String: Data] = [:]
            for (name, item) in new { version += 1; items[name] = (item.body, version); log.append((version, name)); tags[name] = Data("\(version)".utf8) }
            for name in removing { version += 1; items[name] = nil; log.append((version, name)) }
            return tags
        }
    }
    func erase() async throws { lock.withLock { items = [:]; log = []; isErased = true } }
}

extension LogicTests {
    @Suite @MainActor struct CloudSyncTests {
        /// Um Mac inteiro: arquivo próprio, memória própria, o mesmo iCloud.
        @MainActor final class Device {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nuvem-\(UUID())"), projects: ProjectsViewModel, sync: CloudSync, defaults: UserDefaults
            init(_ cloud: FakeCloud) {
                let name = "nuvem-\(UUID())"; defaults = UserDefaults(suiteName: name)!; defaults.removePersistentDomain(forName: name)
                projects = ProjectsViewModel(url: folder.appendingPathComponent("projects.json"))
                sync = CloudSync(store: cloud, url: folder.appendingPathComponent("icloud.json"), defaults: defaults)
                sync.read = { [projects] _ in projects.cloudProjects }
                sync.apply = { [projects] in projects.takeCloud($0, removing: $1) }
                projects.onDelete = { [weak sync] in sync?.deleted($0) }
            }
            var all: [Project] { projects.book.projects }
        }

        private func pair() async -> (FakeCloud, Device, Device, Project) {
            let cloud = FakeCloud(), a = Device(cloud), b = Device(cloud)
            var project = Project(name: "Site", about: "loja", folder: "/Users/ana/site", bots: [ProjectBot(name: "Dev", brief: "código", model: ModelRef(provider: .codex, model: "gpt", account: "conta-1"), access: .allowed)])
            project.monthlyLimit = 50
            a.projects.save(project)
            await a.sync.sync(); await b.sync.sync()
            return (cloud, a, b, project)
        }

        @Test("Projeto criado em um aparelho aparece no outro; pasta, limite, acesso e conta não viajam")
        func arrives() async throws {
            let (_, a, b, project) = await pair()
            let copy = try #require(b.all.first), bot = try #require(copy.bots.first)
            #expect(copy.id == project.id && copy.name == "Site" && copy.about == "loja" && bot.name == "Dev" && bot.model?.model == "gpt")
            #expect(copy.folder == nil && copy.monthlyLimit == nil && bot.access == .askAlways && bot.model?.account == nil)
            await a.sync.sync()
            #expect(a.all.first?.folder == "/Users/ana/site" && a.all.first?.bots.first?.access == .allowed && a.all.first?.bots.first?.model?.account == "conta-1")
        }

        @Test("Mudanças nos dois lados se juntam, campo a campo e bot a bot")
        func merges() async throws {
            let (_, a, b, project) = await pair()
            var here = try #require(a.projects.project(project.id)); here.name = "Site novo"; a.projects.save(here)
            var bot = try #require(b.all.first?.bots.first); bot.brief = "código e testes"
            b.projects.save(bot, in: project.id, entry: nil)
            b.projects.save(ProjectBot(name: "Ana"), in: project.id, entry: nil)
            await a.sync.sync(); await b.sync.sync(); await a.sync.sync()
            for device in [a, b] {
                #expect(device.all.count == 1 && device.all[0].name == "Site novo" && device.all[0].bots.map(\.name) == ["Dev", "Ana"] && device.all[0].bots[0].brief == "código e testes")
            }
        }

        @Test("Quem perde a corrida lê de novo e não apaga o que o outro salvou")
        func races() async throws {
            let (cloud, a, b, project) = await pair()
            var here = try #require(a.projects.project(project.id)); here.name = "Daqui"; a.projects.save(here)
            var there = try #require(b.projects.project(project.id)); there.about = "de lá"; b.projects.save(there)
            cloud.beforeSave = { await b.sync.sync() }
            await a.sync.sync(); await b.sync.sync()
            #expect(a.sync.problem == nil && a.all[0].name == "Daqui" && a.all[0].about == "de lá" && a.projects.cloudProjects == b.projects.cloudProjects)
        }

        @Test("Apagar vale nos dois, mas nunca por cima de uma mudança que ainda não foi vista")
        func deletes() async throws {
            var (cloud, a, b, project) = await pair()
            a.projects.delete(project)
            await a.sync.sync(); await b.sync.sync()
            #expect(a.all.isEmpty && b.all.isEmpty && cloud.names.isEmpty)
            (cloud, a, b, project) = await pair()
            var there = try #require(b.projects.project(project.id)); there.name = "Mudou"; b.projects.save(there)
            await b.sync.sync()
            a.projects.delete(project)
            await a.sync.sync(); await b.sync.sync()
            #expect(a.all.map(\.name) == ["Mudou"] && b.all.map(\.name) == ["Mudou"])
        }

        @Test("Arquivo perdido não vira projeto apagado: tudo volta do iCloud")
        func survivesLoss() async throws {
            let (cloud, a, _, _) = await pair()
            a.sync.read = { _ in [] }
            var came: [CloudProject] = []
            a.sync.apply = { keep, _ in came = keep; return true }
            await a.sync.sync()
            #expect(came.map(\.name) == ["Site"] && cloud.names.count == 1)
            a.sync.read = { _ in nil }; came = []
            await a.sync.sync()
            #expect(came.isEmpty && cloud.names.count == 1)
        }

        @Test("Sem rede ou sem espaço nada se perde; ao voltar, vai")
        func recovers() async throws {
            let (cloud, a, b, project) = await pair()
            cloud.failure = .full
            var here = try #require(a.projects.project(project.id)); here.name = "Sem espaço"; a.projects.save(here)
            await a.sync.sync()
            #expect(a.sync.problem == .full && a.all[0].name == "Sem espaço")
            cloud.failure = nil
            await a.sync.sync(); await b.sync.sync()
            #expect(a.sync.problem == nil && b.all[0].name == "Sem espaço")
        }

        @Test("Apagado do iCloud em um aparelho: o outro para de mandar e guarda o que tem")
        func erases() async throws {
            let (cloud, a, b, _) = await pair()
            #expect(await a.sync.turnOff(erasing: true))
            await b.sync.sync()
            #expect(!b.sync.isOn && b.sync.problem == .erased && b.all.count == 1 && a.all.count == 1 && cloud.names.isEmpty)
            b.sync.turnOn(); a.sync.turnOn()
            await b.sync.sync(); await a.sync.sync(); await b.sync.sync()
            #expect(a.all.count == 1 && b.all.count == 1 && cloud.names.count == 1)
        }

        @Test("A lista de modelos do Mac chega ao outro aparelho e só vai de novo quando muda")
        func models() async throws {
            let (cloud, a, b, _) = await pair()
            a.sync.offers = { CloudOffer(mac: "Mac", models: [.init(ref: BotModelRef(provider: "codex", model: "gpt"), title: "Codex · gpt")]) }
            await a.sync.sync(); await b.sync.sync()
            #expect(b.sync.offer?.models.first?.title == "Codex · gpt" && cloud.names.contains("models"))
            cloud.beforeSave = { Issue.record("Mandou sem mudança") }
            await a.sync.sync()
            let again = CloudSync(store: cloud, url: b.folder.appendingPathComponent("icloud.json"), defaults: b.defaults)
            #expect(again.offer?.mac == "Mac")
        }
    }
}
