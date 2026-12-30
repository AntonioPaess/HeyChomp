import Foundation

/// O que Mac e iPhone dividem pelo iCloud da pessoa. Só o que os dois sabem mostrar: a pasta, o acesso
/// aos arquivos, os gastos e a saúde nunca entram aqui.
struct BotModelRef: Codable, Hashable, Sendable { var provider: String; var model: String }

struct CloudBot: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var name: String
    var job: String
    /// A função escrita pela pessoa; vale no lugar da lista.
    var role: String?
    var trait: String
    var paint: String
    var brief: String
    var model: BotModelRef?
    var passesTo: [String]?
    var differsFrom: String?
    var asksFirst: Bool?
}

struct CloudProject: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var name: String
    var about: String
    var bots: [CloudBot]
}

/// Os modelos que o Mac tem agora, para escolher no iPhone.
struct CloudOffer: Codable, Equatable, Sendable {
    struct Choice: Codable, Equatable, Sendable, Identifiable { var ref: BotModelRef; var title: String; var id: BotModelRef { ref } }
    var mac: String
    var models: [Choice]
    /// Este Mac faz os pedidos do iPhone. Ausente nas versões que ainda não faziam.
    var asks: Bool?
    /// Faz também os da equipe fixa, e não só os dos bots e da Ada.
    var team: Bool?
    /// Atende ligações do iPhone: tem o Codex com o login do ChatGPT. Ausente nas versões de antes da 196.
    var calls: Bool?
}

/// Junta três versões: a última em que os dois aparelhos concordaram, a daqui e a do iCloud.
/// Cada campo segue quem mexeu nele. Na dúvida, nada é apagado.
enum CloudMerge {
    struct Plan: Equatable { var keep: [CloudProject] = []; var removeHere: [String] = []; var removeThere: [String] = [] }

    /// `deleted` são os projetos que a pessoa apagou neste aparelho. Um projeto que sumiu sem ela apagar
    /// (arquivo perdido, por exemplo) volta do iCloud em vez de ser apagado lá.
    static func plan(base: [CloudProject], here: [CloudProject], there: [CloudProject], deleted: Set<String>) -> Plan {
        var plan = Plan()
        func find(_ id: String, _ list: [CloudProject]) -> CloudProject? { list.first { $0.id == id } }
        for project in here {
            let old = find(project.id, base)
            if let other = find(project.id, there) { plan.keep.append(merge(old, project, other)) }
            else if let old, old == project { plan.removeHere.append(project.id) }
            else { plan.keep.append(project) }
        }
        for project in there where find(project.id, here) == nil {
            if deleted.contains(project.id), find(project.id, base) == project { plan.removeThere.append(project.id) } else { plan.keep.append(project) }
        }
        return plan
    }

    static func merge(_ old: CloudProject?, _ here: CloudProject, _ there: CloudProject) -> CloudProject {
        var result = there
        guard let old else {
            result.bots += here.bots.filter { bot in !there.bots.contains { $0.id == bot.id } }
            return result
        }
        result.name = pick(old.name, here.name, there.name); result.about = pick(old.about, here.about, there.about)
        func find(_ id: String, _ list: [CloudBot]) -> CloudBot? { list.first { $0.id == id } }
        result.bots = there.bots.compactMap { bot in
            let before = find(bot.id, old.bots)
            guard let mine = find(bot.id, here.bots) else { return before == bot ? nil : bot }
            return before.map { merge($0, mine, bot) } ?? bot
        }
        result.bots += here.bots.filter { bot in find(bot.id, there.bots) == nil && find(bot.id, old.bots) != bot }
        return result
    }

    private static func merge(_ old: CloudBot, _ here: CloudBot, _ there: CloudBot) -> CloudBot {
        CloudBot(id: there.id, name: pick(old.name, here.name, there.name), job: pick(old.job, here.job, there.job), role: pick(old.role, here.role, there.role),
                 trait: pick(old.trait, here.trait, there.trait), paint: pick(old.paint, here.paint, there.paint), brief: pick(old.brief, here.brief, there.brief),
                 model: pick(old.model, here.model, there.model), passesTo: pick(old.passesTo, here.passesTo, there.passesTo),
                 differsFrom: pick(old.differsFrom, here.differsFrom, there.differsFrom), asksFirst: pick(old.asksFirst, here.asksFirst, there.asksFirst))
    }
    private static func pick<Value: Equatable>(_ old: Value, _ here: Value, _ there: Value) -> Value { here == old ? there : here }
}
