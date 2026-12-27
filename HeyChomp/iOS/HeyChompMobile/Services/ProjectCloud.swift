import Foundation
import UIKit

/// Os projetos do iPhone no iCloud da pessoa.
extension Bot {
    private static let paints = ["blue", "teal", "coral", "gold", "pink"]
    private var paint: String { Self.colors.firstIndex(of: color).map { Self.paints[$0] } ?? "teal" }

    /// `known` devolve o que o iPhone não mostra: a quem ele passa tarefa e se espera a pessoa.
    func cloud(_ known: CloudBot?) -> CloudBot {
        CloudBot(id: id.uuidString, name: name, job: role?.rawValue ?? known?.job ?? Role.developer.rawValue, role: customRole, trait: trait == .headphones ? "phones" : trait.rawValue, paint: paint,
                 brief: job, model: model, passesTo: known?.passesTo, differsFrom: known?.differsFrom, asksFirst: known?.asksFirst)
    }

    mutating func take(_ new: CloudBot) {
        name = new.name; job = new.brief; role = Role(rawValue: new.job) ?? role; customRole = new.role; model = new.model
        trait = new.trait == "phones" ? .headphones : Trait(rawValue: new.trait) ?? trait
        if new.paint != paint { color = Self.paints.firstIndex(of: new.paint).map { Self.colors[$0] } ?? color }
    }
}

extension Project {
    func cloud(_ known: CloudProject?) -> CloudProject {
        CloudProject(id: id.uuidString, name: name, about: about ?? "", bots: bots.map { bot in bot.cloud(known?.bots.first { $0.id == bot.id.uuidString }) })
    }
}

extension AppModel {
    static func cloud(_ folder: String, _ store: any CloudStore) -> CloudSync {
        CloudSync(store: store, url: JSONFile<CloudSync.Memory>(folder + "icloud").url)
    }

    /// Ao sair do app: um projeto criado agora ainda precisa chegar ao Mac.
    func finishCloud() async {
        let task = UIApplication.shared.beginBackgroundTask()
        await finishDesk()
        await syncCloud()
        if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
    }

    /// Liga a sincronização aos projetos daqui.
    func serveCloud() {
        cloud.read = { [weak self] known in self?.cloudProjects(known) }
        cloud.apply = { [weak self] keep, remove in self?.takeCloud(keep, removing: remove) ?? false }
    }

    func cloudProjects(_ known: [CloudProject]) -> [CloudProject]? {
        guard canReadArchive else { return nil }
        return archive.projects.map { project in project.cloud(known.first { $0.id == project.id.uuidString }) }
    }

    func takeCloud(_ keep: [CloudProject], removing: [String]) -> Bool {
        guard canReadArchive else { return false }
        for id in removing.compactMap(UUID.init(uuidString:)) { deleteProject(id) }
        var projects = archive.projects
        for item in keep {
            guard let id = UUID(uuidString: item.id) else { continue }
            var project = projects.first { $0.id == id } ?? Project(id: id, name: item.name)
            project.name = item.name; project.about = item.about
            project.bots = item.bots.compactMap { new in
                guard let id = UUID(uuidString: new.id) else { return nil }
                var bot = project.bots.first { $0.id == id } ?? Bot(id: id, name: new.name, job: new.brief, color: Bot.colors[0], trait: .glasses)
                bot.take(new)
                return bot
            }
            if let at = projects.firstIndex(where: { $0.id == id }) { projects[at] = project } else { projects.append(project) }
        }
        let gone = Set(archive.projects.flatMap(\.bots).map(\.id)).subtracting(projects.flatMap(\.bots).map(\.id))
        for id in gone { clear(.bot(id)) }
        if projects != archive.projects { archive.projects = projects }
        return true
    }
}
