import Foundation
import Testing
@testable import HeyChompMobile

@Suite("Foco")
struct FocusTests {
    private let start = Date(timeIntervalSince1970: 1_797_000_000)

    @Test("Pausar guarda o que falta e continuar segue dali")
    func pause() {
        var focus = FocusTimer(); focus.start(minutes: 25, at: start)
        focus.pause(at: start.addingTimeInterval(600))
        #expect(focus.remaining(at: start.addingTimeInterval(9999)) == 900)
        focus.resume(at: start.addingTimeInterval(1200))
        #expect(focus.endsAt == start.addingTimeInterval(2100))
    }

    @Test("Com o app fechado, a sessão termina na hora certa e conta inteira")
    func settle() {
        var focus = FocusTimer(); focus.start(minutes: 25, at: start)
        focus.settle(at: start.addingTimeInterval(86_400))
        #expect(!focus.isActive)
        #expect(focus.sessions.map(\.seconds) == [1500])
        #expect(focus.sessions[0].isComplete)
    }

    @Test("Encerrar antes de um minuto não conta") func short() {
        var focus = FocusTimer(); focus.start(at: start); focus.stop(at: start.addingTimeInterval(30))
        #expect(focus.sessions.isEmpty && !focus.isActive)
    }

    @Test("Começar de novo não apaga a sessão em andamento") func twice() {
        var focus = FocusTimer(); focus.start(minutes: 25, at: start); focus.start(minutes: 50, at: start.addingTimeInterval(60))
        #expect(focus.minutes == 25)
        #expect(focus.startedAt == start)
    }
}

@Suite("Saúde")
struct HealthTests {
    private let now = Date.now

    private func days(_ count: Int, heart: Double = 60, today: Double = 60, sleep: Int? = 480) -> [HealthDay] {
        let start = Calendar.current.startOfDay(for: now)
        return (0..<count).map { offset in
            var day = HealthDay(date: Calendar.current.date(byAdding: .day, value: offset - count + 1, to: start)!)
            day.restingHeart = offset == count - 1 ? today : heart; day.sleepMinutes = sleep
            return day
        }
    }

    @Test("Prontidão só existe com duas medidas e histórico")
    func readiness() {
        #expect(HealthInsights(days: days(3), workouts: [], sleepGoal: 480, now: now).readiness == nil)
        #expect(HealthInsights(days: days(10), workouts: [], sleepGoal: 480, now: now).readiness == 90)
        let tired = HealthInsights(days: days(10, today: 66), workouts: [], sleepGoal: 480, now: now)
        #expect(tired.readiness == 70)
    }

    @Test("Noite gravada por dois aparelhos conta uma vez")
    func union() {
        let start = Date(timeIntervalSince1970: 0)
        #expect(HealthInsights.union([DateInterval(start: start, duration: 3600), DateInterval(start: start.addingTimeInterval(1800), duration: 3600), DateInterval(start: start.addingTimeInterval(9000), duration: 600)]) == 6000)
    }
}

@Suite("Equipe")
@MainActor
struct TeamTests {
    @Test("Pedidos simples funcionam sem modelo")
    func quick() {
        let water = QuickRequest.parse("Me lembra de beber água a cada 2 horas")
        #expect(water?.kind == .repeating && water?.title == "Beber água" && water?.minutes == 120)
        #expect(QuickRequest.parse("me lembre de alongar a cada meia hora")?.minutes == 30)
        #expect(QuickRequest.parse("Me lembra de levantar a cada hora")?.minutes == 60)
        #expect(QuickRequest.parse("Começa um foco de 25 minutos")?.minutes == 25)
        #expect(QuickRequest.parse("Me lembra de ligar para a escola") == nil)
        #expect(QuickRequest.parse("Me lembra de piscar a cada 5 minutos") == nil)
    }

    @Test("Ligar, mensagem e mapa perguntam em qualquer nível")
    func autonomy() {
        for level in Profile.Autonomy.allCases { for kind in [ProposedAction.Kind.call, .message, .place] { #expect(level.asks(for: kind)) } }
        #expect(Profile.Autonomy.important.asks(for: .bill))
        #expect(!Profile.Autonomy.act.asks(for: .bill))
    }

    @Test("Aprovar anota no diário uma vez, desfazer tira")
    func approve() async throws {
        let app = AppModel(folder: "teste-\(UUID().uuidString)-")
        defer { try? app.eraseEverything() }
        let action = ProposedAction(agent: .gantt, kind: .journal, title: "Comprar pão")
        app.archive.conversations = [Conversation(kind: .agent(.gantt), messages: [ChatMessage(speaker: .agent(.gantt), text: "ok", date: .now, actions: [action])])]
        #expect(app.waiting.count == 1)
        await app.decide(action.id, allow: true)
        await app.decide(action.id, allow: true)
        #expect(app.archive.journal.map(\.text) == ["Comprar pão"])
        let done = try #require(app.archive.conversations[0].messages[0].actions.first)
        await app.undo(done)
        #expect(app.archive.journal.isEmpty)
    }

    @Test("Negar não executa nada")
    func deny() async {
        let app = AppModel(folder: "teste-\(UUID().uuidString)-")
        defer { try? app.eraseEverything() }
        let action = ProposedAction(agent: .elinor, kind: .bill, title: "Luz", date: .now, amount: 10)
        app.archive.conversations = [Conversation(kind: .agent(.elinor), messages: [ChatMessage(speaker: .agent(.elinor), text: "ok", date: .now, actions: [action])])]
        await app.decide(action.id, allow: false)
        #expect(app.finance.commitments.isEmpty && app.waiting.isEmpty)
    }

    @Test("O que foi salvo volta ao abrir, e apagar tudo não deixa arquivo")
    func persistence() throws {
        let folder = "teste-\(UUID().uuidString)-"
        let first = AppModel(folder: folder)
        first.userName = "Alex"
        first.changeFocus { $0.dailyGoal = 90 }
        let second = AppModel(folder: folder)
        #expect(second.userName == "Alex" && second.focus.dailyGoal == 90)
        try second.eraseEverything()
        #expect(!FileManager.default.fileExists(atPath: JSONFile<TeamArchive>(folder + "equipe").url.path))
        #expect(AppModel(folder: folder).userName.isEmpty)
    }

    @Test("Arquivo ilegível é guardado antes de ser trocado, e some ao apagar")
    func unreadable() throws {
        let file = JSONFile<TeamArchive>("teste-\(UUID().uuidString)")
        try file.save(TeamArchive())
        try Data("quebrado".utf8).write(to: file.url)
        #expect(file.load() == nil)
        let folder = file.url.deletingLastPathComponent(), name = file.url.deletingPathExtension().lastPathComponent
        func copies() throws -> Int { try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix(name) }.count }
        #expect(try copies() == 2)
        try file.delete()
        #expect(try copies() == 0)
    }

    @Test("Pedido do Watch vai e volta igual")
    func watch() throws {
        let id = UUID(), data = try JSONEncoder().encode(WatchCommand.answer(request: id, allow: true))
        guard case .answer(let request, let allow) = try JSONDecoder().decode(WatchCommand.self, from: data) else { Issue.record("comando trocado"); return }
        #expect(request == id && allow)
    }
}
