import Foundation

/// Finanças, diário e foco deste iPhone, iguais no Mac, e o que o Mac conta de si.
extension AppModel {
    static func life(_ folder: String, _ store: any CloudStore) -> CloudLife { CloudLife(store: store, url: JSONFile<CloudBox.Memory>(folder + "vida").url) }

    func serveLife() {
        life.isOn = { [weak self] in self.map { $0.usesCloud && $0.cloud.isOn } ?? false }
        life.entries = { [weak self] in self?.lifeEntries() }
        life.apply = { [weak self] in self?.takeLife($0) ?? false }
        life.onErased = { [weak self] in self?.cloud.stopErased() }
        life.onNews = { [weak self] in self?.readLife() }
        readLife()
    }

    private func lifeEntries() -> LifeBook.Entries? {
        guard canReadArchive, canReadMoney, canReadFocus else { return nil }
        var all = LifeBook.entries(finance)
        all.merge(LifeBook.entries(archive.journal.map { CloudNote(id: $0.id, kind: $0.kind.rawValue, text: $0.text, day: $0.day, state: .init(rawValue: $0.state.rawValue) ?? .open) })) { $1 }
        var days: [String: Int] = [:]
        for (day, sessions) in Dictionary(grouping: focus.sessions, by: { FinanceSummary.dayKey($0.start, .current) }) { days[day] = Int(sessions.reduce(0) { $0 + $1.seconds } / 60) }
        let running = focus.startedAt.map { start in CloudFocus(on: "iPhone", start: start, ends: focus.endsAt, left: focus.pausedRemaining, minutes: focus.minutes) }
        all.merge(LifeBook.entries(focus: days, now: running, device: life.device)) { $1 }
        return all
    }

    /// Só troca o que mudou: cada troca grava o arquivo e refaz os widgets.
    private func takeLife(_ all: LifeBook.Entries) -> Bool {
        let book = LifeBook.book(all, after: finance)
        if LifeBook.entries(book) != LifeBook.entries(finance) { finance = book }
        let journal = LifeBook.notes(all, after: archive.journal.map(\.id)).map { JournalEntry(id: $0.id, kind: .init(rawValue: $0.kind) ?? .note, text: $0.text, day: $0.day, state: .init(rawValue: $0.state.rawValue) ?? .open) }
        if journal != archive.journal { archive.journal = journal }
        return saveProblem == nil
    }

    /// O que é do Mac e aqui só aparece.
    func readLife() {
        let base = life.base
        if !base.isEmpty { takeFocus(elsewhere: LifeBook.focus(base, except: life.device)) }
        let running = LifeBook.running(base, except: life.device), board = LifeBook.board(base)
        if macFocus != running { macFocus = running }
        if self.board != board { self.board = board }
    }

    /// O uso de IA mais novo: pela rede de casa ou pelo iCloud.
    var macUsage: MacUsage? {
        guard let far = board?.usage else { return mac.usage }
        guard let near = mac.usage else { return far }
        return near.updatedAt > far.updatedAt ? near : far
    }
}
