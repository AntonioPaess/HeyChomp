import Foundation

/// One line of Gantt's bullet journal.
struct JournalLine: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case task, event, note
        var mark: String { switch self { case .task: "•"; case .event: "○"; case .note: "–" } }
        func title(_ en: Bool) -> String { switch self { case .task: en ? "Task" : "Tarefa"; case .event: en ? "Event" : "Evento"; case .note: en ? "Note" : "Nota" } }
    }
    var id = UUID()
    var kind: Kind
    var text: String
    var day: Date
    var done = false
    /// Levada para outro dia pelo iPhone: a de hoje é outra linha.
    var moved: Bool?
}

/// The journal the person writes, saved in the app's folder on this Mac.
@MainActor
final class JournalViewModel: ObservableObject {
    static let shared = JournalViewModel()

    @Published private(set) var lines: [JournalLine] = []
    @Published private(set) var saveFailed = false
    /// O arquivo existe e não abriu: o que está na tela não vale para comparar com o iCloud.
    private(set) var isUnreadable = false
    private let url: URL

    init(url: URL = PersonalData.directory.appendingPathComponent("Journal/journal.json")) {
        self.url = url
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard let data = try? Data(contentsOf: url) else { isUnreadable = true; return }
        if let saved = try? JSONDecoder().decode([JournalLine].self, from: data) { lines = saved }
        else { try? data.write(to: url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date.now.timeIntervalSince1970)).json"), options: .atomic) }
    }

    func lines(on day: Date) -> [JournalLine] { lines.filter { Calendar.current.isDate($0.day, inSameDayAs: day) } }

    /// Open tasks from earlier days, to finish or bring to today.
    func leftovers(before day: Date = .now) -> [JournalLine] {
        let start = Calendar.current.startOfDay(for: day)
        return lines.filter { $0.kind == .task && !$0.done && $0.moved != true && $0.day < start }
    }

    func add(_ text: String, kind: JournalLine.Kind, day: Date = .now) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        lines.append(JournalLine(kind: kind, text: text, day: day)); save()
    }
    func toggle(_ id: UUID) { edit(id) { $0.done.toggle() } }
    func bringToToday(_ id: UUID) { edit(id) { $0.day = .now } }
    func remove(_ id: UUID) { lines.removeAll { $0.id == id }; save() }

    var notes: [CloudNote] { lines.map { CloudNote(id: $0.id, kind: $0.kind.rawValue, text: $0.text, day: $0.day, state: $0.moved == true ? .migrated : $0.done ? .done : .open) } }
    func take(_ notes: [CloudNote]) -> Bool {
        let new = notes.map { JournalLine(id: $0.id, kind: .init(rawValue: $0.kind) ?? .note, text: $0.text, day: $0.day, done: $0.state == .done, moved: $0.state == .migrated ? true : nil) }
        guard new != lines else { return true }
        lines = new; save()
        return !saveFailed
    }

    private func edit(_ id: UUID, _ change: (inout JournalLine) -> Void) {
        guard let index = lines.firstIndex(where: { $0.id == id }) else { return }
        change(&lines[index]); save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(lines).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            saveFailed = false
        } catch { saveFailed = true }
    }
}
