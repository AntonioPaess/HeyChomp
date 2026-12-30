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
    /// Opcionais: um resumo guardado por uma versão antiga não tem estes campos.
    var vitals: Vitals?
    var spentMonth: String?
    var spentWeek: [Double]?
    var bills: [SnapshotRow]?
    var reminders: [SnapshotRow]?
    var tasks: [SnapshotRow]?
    var handedToday: Int?
    var handoffs: [AgentCount]?
    var lastHandoffs: [SnapshotRow]?
    var done: [SnapshotRow]?
    var projects: [SnapshotRow]?
    /// Os projetos com os bots, para o widget que a pessoa aponta para um deles.
    var teams: [SnapshotTeam]?
    /// O que os bots e a equipe pedem no Mac e espera a pessoa.
    var permits: [SnapshotPermit]?
    /// Uso de IA do Mac em 7 dias, e quando o Mac leu os registros.
    var aiWeek: String?
    var aiAt: Date?
    var aiLimits: [SnapshotGauge]?
    /// Quem está trabalhando no Mac, os últimos trabalhos feitos lá e a hora dessa leitura.
    var working: [SnapshotRow]?
    var latest: [SnapshotRow]?
    var macAt: Date?
    /// Qual Mac, para o widget perguntar ao iCloud sozinho. Vazio com a sincronização desligada.
    var macLink: String?
    /// Quando a pessoa apagou tudo no iPhone. O Watch esquece as conversas ao ver uma data nova.
    var erasedAt: Date?

    func nextEvent(at now: Date) -> DayEvent? { events.first { !$0.isAllDay && $0.end > now } }
}

struct SnapshotRow: Codable, Hashable, Sendable {
    var title: String
    var detail = ""
    var agent: Agent?
    /// Quando quem fez é um bot de projeto: o rosto é o dele, e não o do Chomp.
    var bot: SnapshotTeam.Bot?
}

struct SnapshotTeam: Codable, Hashable, Sendable, Identifiable {
    struct Bot: Codable, Hashable, Sendable, Identifiable { var id: UUID; var name: String; var color: UInt32; var trait: BotTrait }
    /// O que um bot está fazendo agora, ou acabou de entregar.
    struct Work: Codable, Hashable, Sendable { var bot: UUID; var steps: [String]; var isDone = false; var date: Date
        /// A última notícia de que ele continua trabalhando.
        var seen: Date?
    }
    var id: UUID
    var name: String
    var bots: [Bot]
    var work: Work?
}

struct SnapshotPermit: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var place: String
    /// O motivo e o pedido inteiro, para ler antes de permitir.
    var text: String
    var agent: Agent?
    var bot: SnapshotTeam.Bot?
    /// Pode falar de saúde: só se responde no Mac.
    var isSealed = false
}

struct SnapshotGauge: Codable, Hashable, Sendable {
    var title: String
    var part: Double
}

struct AgentCount: Codable, Hashable, Sendable {
    var agent: Agent
    var count: Int
}

/// O corpo, para a Rita no pulso. Vai do iPhone ao Watch, de aparelho a aparelho, e nunca para a nuvem.
struct Vitals: Codable, Hashable, Sendable {
    /// Última medida e a hora dela.
    var heart: Int?
    var heartAt: Date?
    var resting: Int?
    var variability: Int?
    var readiness: Int?
    var energy: Int?
    var trainingMinutes: Int?
    var lastWorkout: SnapshotRow?
    var sleepWeek: [Int?] = []
    var sleepGoal: Int?
    var stepGoal: Int?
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
    case permit(id: String, allow: Bool)
    case hear(WatchSound)

    /// Sem escapar "/": o som em base64 tem muitas, e a mensagem passaria do limite do sistema.
    func message() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return try encoder.encode(self)
    }
}

/// Um pedaço do que o Watch ouviu, em 16 bits, mono, para o iPhone transcrever.
struct WatchSound: Codable, Sendable {
    static let rate = 16_000.0
    /// O sistema recusa mensagens acima de 64 KB, e em JSON o som cresce um terço.
    static let maximumBytes = 36_000
    var session: UUID
    var audio: Data
    var isFirst: Bool
    var isLast: Bool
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
