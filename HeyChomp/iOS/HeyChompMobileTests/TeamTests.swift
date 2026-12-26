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
        for text in ["Rita, quero um foco de 40 minutos", "foco de 40 min", "Inicia uma sessão de foco de 40 minutos", "pode começar um foco de 40 minutos"] {
            #expect(QuickRequest.parse(text)?.minutes == 40, "\(text)")
        }
        for text in ["Não quero foco de 25 minutos", "Ontem fiz foco de 25 minutos", "Vale a pena um foco de 25 minutos?", "Cancela o foco de 25 minutos", "Li que foco de 25 minutos ajuda"] {
            #expect(QuickRequest.parse(text) == nil, "\(text)")
        }
    }

    @Test("Em inglês, os mesmos pedidos simples funcionam sem modelo")
    func quickInEnglish() {
        let water = QuickRequest.parse("Remind me to drink water every 2 hours")
        #expect(water?.kind == .repeating && water?.title == "Drink water" && water?.minutes == 120)
        #expect(QuickRequest.parse("remind me to stretch every half hour")?.minutes == 30)
        #expect(QuickRequest.parse("Remind me to stand every hour")?.minutes == 60)
        #expect(QuickRequest.parse("Remind me to call the school tomorrow") == nil)
        for text in ["Start a 40 minute focus", "Rita, start a 40-minute focus session now", "focus for 40 minutes", "I want to start a 40 min focus."] {
            #expect(QuickRequest.parse(text)?.minutes == 40, "\(text)")
        }
        for text in ["Don't start a 25 minute focus", "Is a 25 minute focus worth it?", "I did a 25 minute focus yesterday", "Start a 25 minute focus tomorrow", "Cancel the 25 minute focus"] {
            #expect(QuickRequest.parse(text) == nil, "\(text)")
        }
    }

    @Test("Só português abre em português; qualquer outro idioma abre em inglês")
    func language() {
        #expect(!AppLanguage.isEnglish(["pt-BR", "en-US"]))
        #expect(!AppLanguage.isEnglish(["pt-PT"]))
        #expect(AppLanguage.isEnglish(["en-US", "pt-BR"]))
        #expect(AppLanguage.isEnglish(["fr-FR"]))
        #expect(AppLanguage.isEnglish([]))
    }

    @Test("Valor digitado segue a vírgula de cada idioma")
    func typedAmount() {
        #expect(Money.entered("1,234.50", english: true) == Decimal(string: "1234.5"))
        #expect(Money.entered("1,234", english: true) == 1234)
        #expect(Money.entered("12.50", english: true) == Decimal(string: "12.5"))
        #expect(Money.entered("12,50", english: true) == Decimal(string: "12.5"))
        #expect(Money.entered("1.234,50", english: false) == Decimal(string: "1234.5"))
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

    @Test("Duas aprovações ao mesmo tempo executam uma vez")
    func approveTogether() async {
        let app = AppModel(folder: "teste-\(UUID().uuidString)-")
        defer { try? app.eraseEverything() }
        let action = ProposedAction(agent: .gantt, kind: .journal, title: "Comprar pão")
        app.archive.conversations = [Conversation(kind: .agent(.gantt), messages: [ChatMessage(speaker: .agent(.gantt), text: "ok", date: .now, actions: [action])])]
        async let first: Void = app.decide(action.id, allow: true)
        async let second: Void = app.decide(action.id, allow: true)
        _ = await (first, second)
        #expect(app.archive.journal.count == 1)
    }

    @Test("Arquivo que não pôde ser lido fica como está, e volta quando a leitura volta")
    func locked() async throws {
        let folder = "teste-\(UUID().uuidString)-", files = FileManager.default
        AppModel(folder: folder).userName = "Alex"
        let url = JSONFile<TeamArchive>(folder + "equipe").url, original = try Data(contentsOf: url)
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        let app = AppModel(folder: folder)
        defer { try? app.eraseEverything() }
        #expect(app.saveProblem != nil)
        app.archive.journal = []
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        #expect(try Data(contentsOf: url) == original)
        #expect(AppModel(folder: folder).userName == "Alex")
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

    @Test("Projeto e bot gravados antes de ter descrição e função continuam abrindo")
    func oldProject() throws {
        let json = #"{"id":"6F0C1D1E-0000-4000-8000-000000000001","name":"Antigo","bots":[{"id":"6F0C1D1E-0000-4000-8000-000000000002","name":"Dev","job":"Ajuda","color":1,"trait":"cap"}]}"#
        let project = try JSONDecoder().decode(Project.self, from: Data(json.utf8))
        #expect(project.about == nil && project.bots.first?.role == nil && project.bots.first?.trait == .cap)
    }

    @Test("Apagar um bot leva só a conversa dele; apagar o projeto leva todas")
    func deleteProject() throws {
        let app = AppModel(folder: "teste-\(UUID().uuidString)-")
        let project = Project(name: "App", bots: StarterTeam.app.bots, about: "Entregas")
        app.archive.projects = [project]
        let bot = project.bots[0], other = project.bots[1]
        app.archive.conversations = [bot, other].map { Conversation(kind: .bot($0.id), messages: [ChatMessage(speaker: .bot($0.id), text: "Oi", date: .now)]) }
            + [Conversation(kind: .project(project.id), messages: [ChatMessage(speaker: .bot(bot.id), text: "Oi", date: .now)]), Conversation(kind: .team)]
        #expect(app.answers(of: bot.id) == 2 && app.lastTalk(in: project) != nil)
        app.deleteBot(bot.id)
        #expect(app.project(project.id)?.bots.count == 4 && app.conversation(.bot(other.id)).messages.count == 1)
        app.deleteProject(project.id)
        #expect(app.archive.projects.isEmpty && app.archive.conversations.map(\.kind) == [.team])
        try app.eraseEverything()
    }

    @Test("A resposta da pessoa vale mesmo se o iOS ainda disser que nunca perguntou")
    func agendaAccess() {
        #expect(AgendaService.access(.notDetermined, answer: nil) == .notDetermined)
        #expect(AgendaService.access(.notDetermined, answer: true) == .fullAccess)
        #expect(AgendaService.access(.notDetermined, answer: false) == .denied)
        #expect(AgendaService.access(.denied, answer: true) == .denied && AgendaService.access(.fullAccess, answer: false) == .fullAccess)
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
