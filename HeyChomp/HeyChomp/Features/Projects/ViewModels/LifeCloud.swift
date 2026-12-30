import AppKit
import Combine
import Foundation

/// As finanças, o diário e o foco do Mac no iCloud da pessoa, e o resumo que o iPhone mostra.
@MainActor
final class LifeCloud {
    /// `nil` quando este app não foi assinado com o iCloud.
    static private(set) var shared: LifeCloud?

    let life: CloudLife
    private let finance: FinanceViewModel, journal: JournalViewModel, focus: AssistantViewModel
    /// O retrato deste Mac agora.
    var board: @MainActor () -> CloudBoard? = { nil }
    private var sent: CloudBoard?
    private var watching: [AnyCancellable] = []

    init(life: CloudLife, finance: FinanceViewModel, journal: JournalViewModel, focus: AssistantViewModel) {
        self.life = life; self.finance = finance; self.journal = journal; self.focus = focus
        life.entries = { [weak self] in self?.entries() }
        life.apply = { [weak self] in self?.take($0) ?? false }
        life.onNews = { [weak self] in self?.readPhone() }
        readPhone()
        sent = life.base[LifeBook.board + life.device].flatMap { LifeBook.open(CloudBoard.self, $0) }
    }

    static func serve(_ cloud: CloudSync, focus: AssistantViewModel, github: AdaGitHubViewModel, board: @escaping @MainActor () -> CloudBoard?) {
        guard shared == nil else { return }
        let life = CloudLife(store: PrivateCloud(zone: PrivateCloud.life), url: PersonalData.directory.appendingPathComponent("Projects/vida.json"))
        let mine = LifeCloud(life: life, finance: .shared, journal: .shared, focus: focus)
        shared = mine
        mine.board = board
        life.isOn = { [weak cloud] in cloud?.isOn == true }
        life.onErased = { [weak cloud] in cloud?.stopErased() }
        mine.watching = [
            FinanceViewModel.shared.$book.removeDuplicates().dropFirst().sink { [weak life] _ in life?.touch() },
            JournalViewModel.shared.$lines.removeDuplicates().dropFirst().sink { [weak life] _ in life?.touch() },
            focus.$pomodoroPhase.removeDuplicates().dropFirst().sink { [weak life] _ in life?.touch() },
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification).sink { [weak life] _ in life?.touch() },
            Timer.publish(every: 600, tolerance: 60, on: .main, in: .common).autoconnect().prepend(.now).sink { [weak github] _ in Task { await github?.keepFresh() } },
            Timer.publish(every: 20, tolerance: 5, on: .main, in: .common).autoconnect().sink { [weak life] _ in life?.touch() },
            cloud.$isOn.removeDuplicates().sink { [weak life] on in if !on { life?.reset() } },
        ]
        life.touch()
    }

    private func entries() -> LifeBook.Entries? {
        guard !finance.isUnreadable, !journal.isUnreadable else { return nil }
        var all = LifeBook.entries(finance.book)
        all.merge(LifeBook.entries(journal.notes)) { $1 }
        all.merge(LifeBook.entries(focus: focus.focusLog.minutes, now: focus.shared, device: life.device)) { $1 }
        if let board = current() { all[LifeBook.board + life.device] = LifeBook.pack(board) }
        return all
    }

    /// Só troca o que foi mandado quando algo mudou, e o que não é urgente espera cinco minutos.
    private func current() -> CloudBoard? {
        guard let new = board() else { return sent }
        if !new.says(sameAs: sent), new.isUrgent(after: sent) || new.date.timeIntervalSince(sent?.date ?? .distantPast) > 300 { sent = new }
        // Parado por muito tempo, a hora ainda diz que o Mac está vivo.
        else if let old = sent, new.date.timeIntervalSince(old.date) > 1800 { sent = new }
        return sent
    }

    /// Desligado, os minutos que já vieram do iPhone continuam na conta.
    private func readPhone() {
        let base = life.base
        focus.take(elsewhere: base.isEmpty ? focus.focusLog.elsewhere : LifeBook.focus(base, except: life.device), running: LifeBook.running(base, except: life.device))
    }

    private func take(_ all: LifeBook.Entries) -> Bool {
        let book = LifeBook.book(all, after: finance.book)
        if LifeBook.entries(book) != LifeBook.entries(finance.book) {
            finance.change { $0 = book }
            guard !finance.saveFailed else { return false }
        }
        return journal.take(LifeBook.notes(all, after: journal.lines.map(\.id)))
    }
}

extension CloudBoard {
    @MainActor
    static func now(_ notch: NotchWidgetViewModel, projects: ProjectsViewModel, usage: MacUsage, health: HealthViewModel = .shared, at now: Date = .now) -> CloudBoard {
        let en = AppLanguage.english, chat = notch.agentRoom.localChat, calendar = Calendar.current, week = now.addingTimeInterval(-7 * 86_400)
        func name(_ id: String) -> String { LocalChatPersona(rawValue: id)?.title ?? (id == "chomp" ? "Chomp" : nil) ?? projects.book.projects.lazy.flatMap(\.bots).first { $0.id == id }?.name ?? "Bot" }
        /// O pedido à Rita fica no Mac; com a saúde liberada, o do Chomp também, porque ele pode tê-la usado.
        func text(_ request: String, _ people: String?...) -> String? {
            let private_ = people.compactMap { $0 }
            guard !private_.contains(LocalChatPersona.rita.rawValue), !(health.teamUses && private_.contains(LocalChatPersona.sig.rawValue)) else { return nil }
            return String(SecretRedactor.redact(request).replacingOccurrences(of: "\n", with: " ").prefix(120))
        }
        func row(_ run: BotRun) -> Row { Row(id: run.id, who: TalkCloud.name(run.bot), name: name(run.bot), text: text(run.request, run.bot, run.from), date: run.date, from: run.from.map(TalkCloud.name), failed: run.failed ? true : nil) }
        func share(_ id: String, _ runs: [BotRun]) -> Share {
            let runs = runs.filter { $0.date >= week }, cost = runs.reduce(Decimal(0)) { $0 + $1.brl }
            return Share(id: TalkCloud.name(id), name: name(id), answers: runs.filter { !$0.failed }.count, failed: runs.filter(\.failed).count, cost: cost > 0 ? UsageText.money(cost) : nil)
        }

        var running: [Row] = []
        if let id = chat.generatingID, let talk = chat.conversations.first(where: { $0.id == id }) {
            running.append(Row(id: id, who: TalkCloud.name(talk.persona.rawValue), name: talk.persona.title, text: text(talk.messages.last { $0.role == .user }?.text ?? talk.title, talk.persona.rawValue)))
        }
        for (id, request) in projects.doing.sorted(by: { $0.key < $1.key }) { running.append(Row(id: id, who: TalkCloud.name(id), name: name(id), text: text(request, id))) }
        for task in notch.spatialAssistant.taskJournal.current() where task.state != .paused { running.append(Row(id: task.id.uuidString, who: "chomp", name: "Chomp", text: text(task.request, LocalChatPersona.sig.rawValue))) }

        let team = projects.team, today = team.filter { calendar.isDate($0.date, inSameDayAs: now) }, github = chat.github.status.snapshot
        func pull(_ item: AdaGitHubPullRequest, _ asks: Bool) -> Pull { Pull(repository: item.repository, number: item.number, title: String(item.title.prefix(120)), url: item.url, draft: item.draft, ci: item.ci, review: item.review, asksMe: asks, author: item.author, added: item.added, removed: item.removed, files: item.files, branch: item.branch, base: item.base, about: item.about, updatedAt: item.updatedAt) }
        // Os pedidos à equipe podem falar do corpo da pessoa: na nuvem vão só os números.
        var shared = usage
        for at in shared.groups.indices where shared.groups[at].name.isEmpty { shared.groups[at].jobs = [] }
        let log = AccessLog.shared
        let open = VaultPage.Open(health: health.snapshot != nil && health.teamUses, calendar: notch.calendar.accessState == .fullAccess, github: chat.github.status.connected)
        let reaches = TeamData.allCases.map { data in
            @MainActor func who(_ reach: TeamReach) -> [String] { LocalChatPersona.allCases.filter { VaultPage.reach($0, data, EngineHost.shared.settings, open) == reach }.map { TalkCloud.name($0.rawValue) } }
            return Vault.Reach(id: data.rawValue, who: who(.yes), asks: who(.asks))
        }
        let vault = Vault(accounts: VaultPage.accounts(chat).map { .init(id: $0.name, detail: $0.login, who: $0.login == nil ? nil : "ada") }, reaches: reaches,
            accesses: log.entries.prefix(12).map { .init(id: $0.id, who: TalkCloud.name($0.agent), name: name($0.agent), text: text($0.summary, $0.agent), date: $0.date, answer: $0.answer.rawValue) }, today: log.today(now))
        return CloudBoard(mac: PhoneLinkViewModel.macName, date: now, awake: notch.keepAwake.holding, asked: today.filter { $0.from == nil }.count, handed: today.filter { $0.from != nil }.count,
            delivered: TodayNumbers.delivered(notch.spatialAssistant.taskJournal.tasks, now: now), running: running, latest: team.prefix(8).map(row),
            routines: notch.spatialAssistant.routines.items.prefix(8).map { Routine(id: $0.id.uuidString, title: $0.title, hour: $0.hour, minute: $0.minute, on: $0.enabled) },
            people: LocalChatPersona.allCases.map { person in share(person.rawValue, team.filter { $0.bot == person.rawValue }) },
            bots: projects.book.projects.flatMap { project in
                project.bots.map { bot in
                    let runs = project.history.filter { $0.bot == bot.id }
                    return Bot(id: bot.id, access: bot.access.rawValue, folder: project.folder.map { URL(fileURLWithPath: $0).lastPathComponent }, notes: project.entries.filter { $0.bot == bot.id }.count, week: share(bot.id, runs), jobs: runs.prefix(5).map(row))
                }
            },
            pulls: github.map { found in found.reviewRequested.map { pull($0, true) } + found.myPRs.filter { mine in !found.reviewRequested.contains { $0.url == mine.url } }.map { pull($0, false) } },
            usage: shared, vault: vault)
    }
}
