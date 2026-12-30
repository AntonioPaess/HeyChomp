import Foundation

/// O pedaço de `MacNow` que cabe num widget: quem trabalha no Mac agora e o que acabou de sair.
/// O widget lê isto direto do iCloud da pessoa, sem esperar ela abrir o app. Saúde nunca está aqui.
struct MacGlance: Codable, Equatable, Sendable {
    struct Need: Codable, Equatable, Sendable { struct Permit: Codable, Equatable, Sendable { var bot: String? }; var permit: Permit }
    struct Work: Codable, Equatable, Sendable { var who: String; var name: String; var text: String?; var step: String?; var since: Date }
    struct Done: Codable, Equatable, Sendable { var who: String; var name: String; var text: String?; var failed: Bool; var date: Date }
    var date: Date
    var needs: [Need] = []
    var works: [Work] = []
    var done: Done?

    /// O nome do item no iCloud, igual ao de `CloudDesk`.
    static func item(_ mac: String) -> String { "now-" + mac }
}

extension TeamSnapshot {
    /// O mesmo resumo, com a notícia do Mac por cima quando ela é mais nova.
    func hearing(_ news: MacGlance?, at now: Date = .now) -> TeamSnapshot {
        guard let news, news.date > (macAt ?? .distantPast) else { return self }
        var value = self
        let bots = (teams ?? []).flatMap(\.bots)
        func row(_ who: String, _ name: String, _ text: String?, _ empty: String) -> SnapshotRow {
            SnapshotRow(title: name, detail: SnapshotRow.plain(text) ?? empty, agent: Agent(rawValue: who), bot: UUID(uuidString: who).flatMap { id in bots.first { $0.id == id } })
        }
        func short(_ text: String) -> String { String(text.replacingOccurrences(of: "\n", with: " ").prefix(60)) }
        // Depois de dez minutos sem notícia, o Mac pode ter sido desligado.
        let works = now.timeIntervalSince(news.date) < 600 ? news.works : []
        value.macAt = news.date
        value.working = works.prefix(4).map { row($0.who, $0.name, $0.step ?? $0.text, tr("trabalhando agora", "working now")) }
        if let done = news.done, !done.failed {
            let made = row(done.who, done.name, done.text, tr("terminou", "finished"))
            value.latest = Array(([made] + (latest ?? []).filter { $0 != made }).prefix(3))
        }
        value.teams = teams?.map { team in
            var team = team; let ids = Set(team.bots.map(\.id)); team.work = nil
            func mine(_ who: String) -> UUID? { UUID(uuidString: who).flatMap { ids.contains($0) ? $0 : nil } }
            if let work = works.first(where: { mine($0.who) != nil }), let id = mine(work.who) {
                let asks = news.needs.contains { $0.permit.bot == work.who }
                team.work = .init(bot: id, steps: [work.text.map(short) ?? tr("trabalhando no Mac", "working on the Mac"), asks ? tr("precisa de você", "needs you") : work.step.map(short) ?? tr("trabalhando", "working")], date: work.since, seen: news.date)
            } else if let done = news.done, !done.failed, let id = mine(done.who), now.timeIntervalSince(done.date) < 600 {
                team.work = .init(bot: id, steps: [short(done.text ?? tr("terminou no Mac", "finished on the Mac"))], isDone: true, date: done.date)
            }
            return team
        }
        return value
    }
}

extension SnapshotRow {
    /// Uma linha de widget não desenha as marcas do texto: crase, asterisco e título saem.
    static func plain(_ text: String?) -> String? {
        let flat = (text ?? "").replacingOccurrences(of: "[`*#]+", with: "", options: .regularExpression).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return flat.isEmpty ? nil : String(flat.prefix(90))
    }
}
