import Foundation

/// O que as telas de projeto pedem ao motor (`GroupWorker`). Com o motor desligado, as telas
/// mostram só o que está guardado neste Mac e dizem que os bots não respondem.
@MainActor protocol ProjectEngine: AnyObject {
    /// `to` vazio quer dizer "quem coordena decide". As respostas voltam por `ProjectsViewModel.receive`.
    func send(_ text: String, group: String, to: [AgentRef])
    func stop(_ group: String)
}

/// Projetos, bots e grupos: um arquivo na pasta do app, que "Baixar meus dados" e "Apagar conta" já cobrem.
@MainActor final class ProjectsViewModel: ObservableObject {
    enum BotState: Equatable { case free, working(String), waiting }
    static let shared = ProjectsViewModel()

    @Published private(set) var book = ProjectBook()
    @Published private(set) var saveFailed = false
    @Published var selected: String?
    /// O grupo aberto em Conversas.
    @Published var openGroup: String?
    /// Vindos do motor.
    @Published private(set) var states: [String: BotState] = [:]
    @Published private(set) var spent: [String: Decimal] = [:]
    @Published private(set) var writing: [String: GroupMessage.Author] = [:]
    @Published private(set) var ready = false
    /// O que está sendo escrito e anexado em cada grupo; trocar de conversa não apaga.
    @Published var drafts: [String: String] = [:]
    @Published private(set) var attachments: [String: [CompanionDocument]] = [:]
    @Published private(set) var attaching: [String: Int] = [:]
    @Published var notices: [String: String] = [:]
    weak var engine: (any ProjectEngine)? { didSet { ready = engine != nil } }

    private let url: URL
    private let now: () -> Date
    private let store: AttachmentStore

    init(url: URL = PersonalData.directory.appendingPathComponent("Projects/projects.json"), store: AttachmentStore = .shared, now: @escaping () -> Date = { .now }) {
        self.url = url; self.now = now; self.store = store
        guard let data = try? Data(contentsOf: url) else { return }
        if let saved = try? JSONDecoder().decode(ProjectBook.self, from: data) { book = saved; selected = saved.projects.first?.id }
        // Ilegível: guarda uma cópia antes que a próxima gravação passe por cima.
        else { try? data.write(to: url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(now().timeIntervalSince1970)).json"), options: .atomic) }
    }

    var project: Project? { book.projects.first { $0.id == selected } }
    func project(_ id: String) -> Project? { book.projects.first { $0.id == id } }
    func state(_ bot: ProjectBot) -> BotState { states[bot.id] ?? .free }

    func save(_ project: Project) {
        change { book in
            if let at = book.projects.firstIndex(where: { $0.id == project.id }) { book.projects[at] = project } else { book.projects.append(project) }
        }
        selected = project.id
    }

    func delete(_ project: Project) {
        store.remove(messages(project.id).flatMap { $0.attachments ?? [] })
        drafts[project.id] = nil; attachments[project.id] = nil; notices[project.id] = nil
        change { $0.projects.removeAll { $0.id == project.id }; $0.messages[project.id] = nil }
        if selected == project.id { selected = book.projects.first?.id }
        if openGroup == project.id { openGroup = nil }
    }

    /// Bot novo ou editado. `entry` é a linha que aparece em Atividade.
    func save(_ bot: ProjectBot, in id: String, entry: String?) {
        change { book in
            guard let at = book.projects.firstIndex(where: { $0.id == id }) else { return }
            if let old = book.projects[at].bots.firstIndex(where: { $0.id == bot.id }) { book.projects[at].bots[old] = bot } else { book.projects[at].bots.append(bot) }
        }
        if let entry { note(entry, bot: bot.id, in: id) }
    }

    func delete(_ bot: ProjectBot, in id: String) {
        change { book in
            guard let at = book.projects.firstIndex(where: { $0.id == id }) else { return }
            book.projects[at].bots.removeAll { $0.id == bot.id }; book.projects[at].entries.removeAll { $0.bot == bot.id }
        }
    }

    /// Uma linha em Atividade. O motor usa a mesma para contar o que cada bot fez.
    func note(_ text: String, bot: String?, in id: String) {
        let entry = Project.Entry(date: now(), bot: bot, text: text)
        change { book in
            guard let at = book.projects.firstIndex(where: { $0.id == id }) else { return }
            book.projects[at].entries = Array(([entry] + book.projects[at].entries).prefix(200))
        }
    }

    func setState(_ state: BotState, for bot: String) { if states[bot] ?? .free != state { states[bot] = state } }
    func setSpent(_ value: Decimal, in project: String) { spent[project] = value }
    func setWriting(_ author: GroupMessage.Author?, in group: String) { writing[group] = author }

    func messages(_ group: String) -> [GroupMessage] { book.messages[group] ?? [] }
    func receive(_ message: GroupMessage, in group: String) { change { $0.messages[group] = Array((($0.messages[group] ?? []) + [message]).suffix(500)) } }

    /// Só manda quando existe motor para responder; sem ele, nada fica guardado como se tivesse ido.
    @discardableResult func send(_ text: String, in group: String) -> Bool {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty, attachments[group]?.isEmpty == false { text = CompanionDocument.bareRequest }
        guard let engine, !text.isEmpty, writing[group] == nil else { return false }
        let members = members(of: group)
        guard !members.isEmpty else { return false }
        guard attaching[group] == nil else { return false }
        var files: [ChatAttachment] = []
        if let documents = attachments[group], !documents.isEmpty {
            do { files = try store.save(documents) } catch { notices[group] = "Não consegui guardar os arquivos: \(error.localizedDescription)"; return false }
        }
        attachments[group] = nil; notices[group] = nil
        let called = GroupMention.called(in: text, among: members.map(\.name))
        receive(GroupMessage(author: .you, text: text, date: now(), attachments: files.isEmpty ? nil : files), in: group)
        engine.send(text, group: group, to: members.filter { called.contains($0.name) }.map(\.ref))
        return true
    }

    func stop(_ group: String) { engine?.stop(group) }

    func attach(to group: String, _ load: () async throws -> CompanionDocument) async {
        guard (attachments[group]?.count ?? 0) + (attaching[group] ?? 0) < CompanionDocument.limit else { notices[group] = AttachmentFailure.tooMany(CompanionDocument.limit).localizedDescription; return }
        attaching[group, default: 0] += 1; notices[group] = nil
        defer { attaching[group] = (attaching[group] ?? 1) > 1 ? attaching[group]! - 1 : nil }
        do { attachments[group, default: []].append(try await load()) }
        catch { notices[group] = (error as? AttachmentFailure)?.localizedDescription ?? "Este arquivo não pôde ser lido. Tente outro." }
    }
    func removeAttachment(at index: Int, from group: String) {
        if attachments[group]?.indices.contains(index) == true { attachments[group]?.remove(at: index) }
    }

    struct Member: Identifiable, Equatable {
        let author: GroupMessage.Author, name: String, ref: AgentRef, look: BotLook?
        var id: String { ref.id }
    }
    func members(of group: String) -> [Member] {
        if group == ProjectBook.board {
            return [LocalChatPersona.sig, .rita, .ada, .gantt, .elinor, .toni].map { person in
                Member(author: .team(person), name: person.title, ref: AgentRef(role: person == .sig ? .chomp : AgentRole(rawValue: person.rawValue) ?? .bot, id: person.rawValue, project: nil), look: nil)
            }
        }
        return (project(group)?.bots ?? []).map { Member(author: .bot($0.id), name: $0.name, ref: AgentRef(role: .bot, id: $0.id, project: group), look: $0.look) }
    }

    private func change(_ edit: (inout ProjectBook) -> Void) {
        var copy = book; edit(&copy)
        guard copy != book else { return }
        book = copy
        do {
            let folder = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(copy).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            saveFailed = false
        } catch { saveFailed = true }
    }
}
