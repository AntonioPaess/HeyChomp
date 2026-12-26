import Foundation

struct DayEvent: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay = false
    var location: String?

    func isPast(at now: Date) -> Bool { !isAllDay && end <= now }
}

/// Pedido de um agente esperando a pessoa.
struct PendingRequest: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var agent: Agent
    var title: String
    var detail: String
}

/// Resumo que o iPhone entrega ao Watch e aos widgets. Campo vazio quer dizer que não há dado.
struct TeamSnapshot: Codable, Hashable, Sendable {
    var userName = ""
    var updatedAt = Date.distantPast
    var events: [DayEvent] = []
    var focus = FocusTimer()
    var requests: [PendingRequest] = []
    var sleepMinutes: Int?
    var steps: Int?
    var spentToday: String?
    var freeUntilPayday: String?
    var budgetProgress: Double?
    var nextPayment: String?
    /// O modelo do iPhone está pronto para conversar.
    var canChat = false
    /// Quando a pessoa apagou tudo no iPhone. O Watch esquece as conversas ao ver uma data nova.
    var erasedAt: Date?

    func nextEvent(at now: Date) -> DayEvent? { events.first { !$0.isAllDay && $0.end > now } }
}

/// O que o Watch pede ao iPhone.
enum WatchCommand: Codable, Sendable {
    case refresh
    case stood
    case focus(minutes: Int)
    case pauseFocus
    case resumeFocus
    case stopFocus
    case answer(request: UUID, allow: Bool)
    case ask(agent: Agent, text: String)
}

struct WatchReply: Codable, Sendable {
    var snapshot: TeamSnapshot?
    var text: String?
    var speaker: Agent?
    var helper: Agent?
    var failure: String?
}

/// Arquivo JSON dentro do app. Quando o App Group existe, os widgets leem o mesmo lugar.
struct JSONFile<Value: Codable>: Sendable {
    let url: URL

    init(_ name: String, shared: Bool = false) {
        let group = shared ? FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.heychomp") : nil
        let folder = (group ?? URL.applicationSupportDirectory).appending(path: "HeyChomp", directoryHint: .isDirectory)
        url = folder.appending(path: "\(name).json")
    }

    func load() -> Value? { try? read() }

    /// `nil` quando não há arquivo. Falha quando ele existe e não deu para ler, ou quando está
    /// ilegível e a cópia não foi criada: nos dois casos, salvar por cima perderia o original.
    func read() throws -> Value? {
        let data: Data
        do { data = try Data(contentsOf: url) } catch CocoaError.fileReadNoSuchFile { return nil }
        if let value = try? JSONDecoder().decode(Value.self, from: data) { return value }
        // Não deu para ler: guarda uma cópia antes que o próximo salvamento escreva por cima.
        try data.write(to: url.deletingPathExtension().appendingPathExtension("ilegivel-\(Int(Date.now.timeIntervalSince1970)).json"))
        return nil
    }

    func save(_ value: Value) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        // Widgets precisam ler com a tela bloqueada depois do primeiro desbloqueio.
        try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
        #endif
    }

    /// Apaga o arquivo e as cópias ilegíveis dele.
    func delete() throws {
        let folder = url.deletingLastPathComponent(), name = url.deletingPathExtension().lastPathComponent
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        for item in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where item.lastPathComponent.hasPrefix(name + ".") {
            try FileManager.default.removeItem(at: item)
        }
    }
}
