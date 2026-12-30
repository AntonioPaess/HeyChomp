import AVFoundation
import CloudKit
import Foundation
import Network
import Testing
import WebKit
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
        defer { try? app.eraseDevice() }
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
        defer { try? app.eraseDevice() }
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
        defer { try? app.eraseDevice() }
        #expect(app.saveProblem != nil)
        app.archive.journal = []
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        #expect(try Data(contentsOf: url) == original)
        #expect(AppModel(folder: folder).userName == "Alex")
    }

    @Test("Negar não executa nada")
    func deny() async {
        let app = AppModel(folder: "teste-\(UUID().uuidString)-")
        defer { try? app.eraseDevice() }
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
        try second.eraseDevice()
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
        try app.eraseDevice()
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

    @Test func blackHoleQuestion() {
        #expect(BlackHoleStory.answers("Como funcionam os Buracos Negros?"))
        #expect(BlackHoleStory.answers("how do black holes work"))
        #expect(!BlackHoleStory.answers("Me lembra de beber água a cada 2 horas"))
        #expect(!BlackHoleStory.answers("tem um buraco na rua"))
    }

    @Test func heartZones() {
        let zones = HeartZones(beats: [80, 100, 119, 120, 159, 160, 180, 200], peak: 200)
        #expect(zones?.minutes == [2, 1, 1, 1, 2])
        #expect(HeartZones(beats: [], peak: 200) == nil)
        #expect(HeartZones(beats: [120], peak: 0) == nil)
    }

    @Test func trainingRecords() {
        let day = Date(timeIntervalSince1970: 1_798_000_000)
        func workout(_ activity: HealthActivity, _ minutes: Int, _ kilometers: Double?) -> HealthWorkout { HealthWorkout(id: UUID(), activity: activity, start: day, minutes: minutes, kilometers: kilometers, source: "Teste") }
        let summary = TrainingSummary(items: [workout(.running, 30, 5), workout(.running, 60, 8), workout(.strength, 50, nil), workout(.yoga, 20, nil)])
        #expect(summary.profile == [.running, .strength])
        #expect(summary.records.count == 2)
        #expect(summary.records.last?.value == "6:00 /km")
        #expect(TrainingSummary(items: []).records.isEmpty)
    }
}

@Suite("Marcar no grupo") @MainActor
struct MentionTests {
    @Test("Bot e agente marcados respondem na ordem escrita; e-mail não marca ninguém") func called() {
        let app = AppModel(folder: "teste-\(UUID())")
        let project = Project(name: "Site", bots: [Bot(name: "Dev", job: "", color: 0, trait: .cap), Bot(name: "Dev Dois", job: "", color: 0, trait: .cap), Bot(name: "QA", job: "", color: 0, trait: .cap)])
        app.archive.projects = [project]
        #expect(app.called(in: "@qa vê com o @Dev Dois e o @dev", .project(project.id)).map(\.name) == ["QA", "Dev Dois", "Dev"])
        #expect(app.called(in: "@Rita e @Elinor, tudo bem?", .team).map(\.id) == ["rita", "elinor"])
        #expect(app.called(in: "manda para ana@rita.com", .team).isEmpty)
        #expect(app.called(in: "@Rita", .agent(.gantt)).isEmpty)
    }
}

@Suite("Resposta para gente")
struct PlainReplyTests {
    /// O texto exato que apareceu no iPhone.
    private let leaked = "[{\n  \"titulo\": \"Beber água\",\n  \"intervalo\": 120\n}]"

    @Test("JSON não vira resposta, nem com cerca, quebrado ou cortado") func machine() {
        for text in [leaked, "```json\n\(leaked)\n```", "{\"titulo\": \"Água\", \"intervalo\": 120,}", "[{\"titulo\": \"Beber", "{titulo: \"Água\"}", "lembrar_de_tempos_em_tempos(title: \"Água\")", "json\n{\"a\": 1}"] {
            #expect(PlainReply.readable(text).isEmpty, "\(text)")
        }
        #expect(PlainReply.readable("Pronto, vou preparar.\n\(leaked)") == "Pronto, vou preparar.")
    }

    @Test("Texto comum fica igual") func plain() {
        for text in ["Você tem 3 compromissos amanhã.", "Veja a nota [1] e o item [opcional].", "Use {nome} no lugar.", "Total: R$ 1.250,00"] { #expect(PlainReply.readable(text) == text) }
        #expect(PlainReply.asksForCode("Me manda isso em JSON") && PlainReply.asksForCode("escreve um código em Swift"))
        #expect(!PlainReply.asksForCode("Me lembra de beber água a cada 2h00"))
    }

    @Test("Só ordem vira ação") func orders() {
        for text in ["Marca reunião com a Ana amanhã às 15h", "Quero um aviso para alongar", "Chomp, pode me lembrar de pagar a luz?", "Acha um restaurante japonês", "Por favor, anota que acabou o café", "Remind me to call mom", "Can you find a pharmacy?"] { #expect(OrderText.isOrder(text), "\(text)") }
        for text in ["Hoje corri 5 km e estou cansado", "Ontem almocei num japonês ótimo", "Não gosto de reunião cedo", "Não me lembra disso", "Quanto dormi essa noite?", "Lembra quando fomos à praia?", "Quero dormir mais", "Note que choveu?"] { #expect(!OrderText.isOrder(text), "\(text)") }
        #expect(OrderText.saysMonthly(["Conta de luz todo mês"]) && !OrderText.saysMonthly(["Conta de luz que vence amanhã"]))
        #expect(OrderText.claimsDone("Feito, guardei a conta.") && !OrderText.claimsDone("Vou preparar o lembrete para amanhã."))
    }

    @Test("O ditado escreve 2h00") func dictated() {
        #expect(QuickRequest.parse("Me lembra de beber água a cada 2h00")?.minutes == 120)
        #expect(QuickRequest.parse("Me lembra de beber água a cada 2h00")?.title == "Beber água")
        #expect(QuickRequest.parse("Me lembra de alongar a cada 1h30")?.minutes == 90)
        #expect(QuickRequest.parse("Remind me to stretch every 2:00 hours")?.minutes == 120)
    }

    @Test("Na conversa do Chomp só o Chomp fala, e o grupo continua com todos") func owner() {
        let talk = [ChatMessage(speaker: .person, text: "Me lembra de beber água a cada 2h00", date: .now), ChatMessage(speaker: .agent(.rita), text: leaked, date: .now)]
        let fixed = Conversation(kind: .agent(.chomp), messages: talk).repaired().messages[1]
        #expect(fixed.speaker == .agent(.chomp) && fixed.helper == .rita && fixed.mayHoldHealth)
        #expect(!fixed.text.contains("{"))
        #expect(Conversation(kind: .team, messages: talk).repaired().messages[1].speaker == .agent(.rita))
        let asked = [ChatMessage(speaker: .person, text: "Quero em JSON", date: .now), ChatMessage(speaker: .agent(.chomp), text: leaked, date: .now)]
        #expect(Conversation(kind: .agent(.chomp), messages: asked).repaired().messages[1].text == leaked)
    }
}

#if targetEnvironment(simulator)
import EventKit

/// Derrubava o app no iPhone de quem tinha lembretes. Só no simulador, para nunca mexer na lista de alguém.
/// Pede antes: `xcrun simctl privacy <simulador> grant reminders com.heychomp.ios`.
struct ReminderReadingTests {
    @MainActor @Test(.enabled(if: EKEventStore.authorizationStatus(for: .reminder) == .fullAccess))
    func readsRealReminders() async throws {
        let store = EKEventStore(), item = EKReminder(eventStore: store), title = "Teste \(UUID().uuidString)"
        item.title = title
        item.calendar = try #require(store.defaultCalendarForNewReminders() ?? store.calendars(for: .reminder).first)
        item.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: .now)
        try store.save(item, commit: true)
        defer { try? store.remove(item, commit: true) }
        let agenda = AgendaService()
        await agenda.reload()
        #expect(agenda.reminders.contains { $0.title == title })
    }
}

/// Conversa com o modelo da Apple de verdade. Demora, então só roda quando pedida:
/// `TEST_RUNNER_REAL_MODEL=1 xcodebuild ... -only-testing:HeyChompMobileTests/RealModelTests test`.
struct RealModelTests {
    static let orders: [(String, ProposedAction.Kind)] = [
        ("Me lembra de beber água a cada 2h00", .repeating), ("Quero um aviso para alongar de 90 em 90 minutos", .repeating),
        ("Me lembra de ligar para o dentista amanhã às 9h", .reminder), ("Marca reunião com a Ana amanhã às 15h", .event),
        ("Começa um foco de 25 minutos", .focus), ("Guarda a conta de luz de 120 reais que vence amanhã", .bill),
        ("Escreve uma mensagem dizendo que vou me atrasar 10 minutos", .message), ("Acha um restaurante japonês aqui perto", .place),
    ]

    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["REAL_MODEL"] == "1"), .timeLimit(.minutes(4)))
    func ordersBecomeActions() async {
        let app = AppModel(folder: "teste-\(UUID().uuidString)-")
        for (text, kind) in Self.orders {
            app.clear(.agent(.chomp))
            let answer = await app.respond(to: text, in: .agent(.chomp)).last
            print("REAL \(answer?.actions.map(\.kind.rawValue) ?? []) \(answer?.actions.first?.detail ?? "") <- \(text) -> \(answer?.text ?? "")")
            #expect(answer?.actions.contains { $0.kind == kind } == true, "\(text)")
            #expect(answer?.speaker == .agent(.chomp))
            let shown = answer?.text ?? ""
            #expect(!PlainReply.readable(shown).isEmpty)
        }
        app.clear(.agent(.chomp))
    }

    /// Conversa não pode virar ação: em "Liberado" ela rodaria sozinha.
    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["REAL_MODEL"] == "1"), .timeLimit(.minutes(4)))
    func talkStaysTalk() async {
        let app = AppModel(folder: "teste-\(UUID().uuidString)-")
        for text in ["Hoje corri 5 km e estou cansado", "Bom dia, tudo bem?", "Quanto dormi essa noite?", "Não gosto de reunião cedo", "Ontem almocei num japonês ótimo", "O que você acha de foco de 25 minutos?"] {
            app.clear(.agent(.chomp))
            let answer = await app.respond(to: text, in: .agent(.chomp)).last
            print("REAL \(answer?.actions.map(\.kind.rawValue) ?? []) <- \(text) -> \(answer?.text ?? "")")
            #expect(answer?.actions.isEmpty == true, "\(text)")
        }
    }
}
#endif

struct WatchSoundTests {
    @Test("O som do relógio chega inteiro ao reconhecedor") func converts() throws {
        var audio = Data()
        for value in [Int16(0), 16_384, -16_384, .max] { withUnsafeBytes(of: value.littleEndian) { audio.append(contentsOf: $0) } }
        let buffer = try #require(WatchEar.buffer(audio))
        #expect(buffer.frameLength == 4 && buffer.format.sampleRate == WatchSound.rate)
        #expect(Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: 3)) == [0, 0.5, -0.5])
        #expect(WatchEar.buffer(Data()) == nil)
    }

    @Test("Uma parte cheia cabe na mensagem do sistema") func fits() throws {
        let command = WatchCommand.hear(WatchSound(session: UUID(), audio: Data(repeating: 255, count: WatchSound.maximumBytes), isFirst: true, isLast: false))
        #expect(try command.message().count < 65_536)
    }

    @MainActor @Test("Parte perdida não abre outra escuta") func lost() async {
        #expect(await WatchEar().hear(WatchSound(session: UUID(), audio: Data(), isFirst: false, isLast: true)).failure != nil)
    }

    /// Com SPEECH_FILE, uma fala gravada em 16 kHz passa em partes, como vem do relógio.
    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["SPEECH_FILE"] != nil), .timeLimit(.minutes(1)))
    func hears() async throws {
        let audio = try Data(contentsOf: URL(filePath: ProcessInfo.processInfo.environment["SPEECH_FILE"]!)).dropFirst(44)
        let ear = WatchEar(), id = UUID(), size = 8_000
        var parts = stride(from: audio.startIndex, to: audio.endIndex, by: size).map { Data(audio[$0..<min($0 + size, audio.endIndex)]) }
        let last = parts.removeLast()
        for (index, part) in parts.enumerated() {
            let reply = await ear.hear(WatchSound(session: id, audio: part, isFirst: index == 0, isLast: false))
            print("REAL parte \(index): \(reply.text ?? "") \(reply.failure ?? "")")
            try await Task.sleep(for: .milliseconds(250))
        }
        let released = ContinuousClock.now
        let end = await ear.hear(WatchSound(session: id, audio: last, isFirst: false, isLast: true))
        print("REAL espera: \(ContinuousClock.now - released)")
        print("REAL fim: \(end.text ?? "") \(end.failure ?? "")")
        #expect(end.text?.lowercased().contains("tarde") == true)
    }
}

/// Os dois lados na mesma máquina, pela rede de verdade.
struct DeviceLinkTests {
    private func server(_ pairing: LinkPairing, _ answer: @escaping @Sendable (LinkRequest) async -> LinkReply?) async throws -> (LinkServer, NWEndpoint) {
        let server = try LinkServer(pairing, answer: answer)
        return (server, .hostPort(host: "127.0.0.1", port: try #require(await server.start())))
    }

    @Test("O código do QR volta igual, e outro texto não vale") func code() throws {
        let pairing = try #require(LinkPairing.make(mac: "Mac de teste"))
        #expect(LinkPairing(code: pairing.code) == pairing)
        #expect(LinkPairing(code: "https://exemplo.com") == nil)
        #expect(LinkPairing(code: LinkPairing(id: pairing.id, key: Data([1]), mac: "x").code) == nil)
        #expect(LinkPairing.make(mac: "Mac de teste")?.key != pairing.key)
    }

    @Test("Com a chave certa, vai e volta", .timeLimit(.minutes(1))) func talks() async throws {
        let pairing = try #require(LinkPairing.make(mac: "Mac de teste"))
        // Um quadro grande, como 90 dias de treino.
        let health = HealthSnapshot(device: "iPhone", readAt: .now, timeZone: "America/Sao_Paulo", sleepGoal: 480, stepGoal: 8000,
                                    workouts: (0..<800).map { HealthWorkout(id: UUID(), activity: .running, start: .now.addingTimeInterval(Double(-$0) * 3600), minutes: 30, source: String(repeating: "x", count: 100)) })
        let (server, endpoint) = try await server(pairing) { request in
            LinkReply(mac: "Mac de teste", usage: MacUsage(updatedAt: .now, month: .now, total: "R$ 1", answers: request.health?.workouts.count ?? 0, groups: [], limits: []), tookHealth: true)
        }
        defer { server.stop() }
        for _ in 0..<6 {
            let reply = try await DeviceLink.ask(LinkRequest(device: "iPhone", health: health), pairing: pairing, at: endpoint)
            #expect(reply.usage?.answers == 800 && reply.tookHealth)
        }
    }

    @Test("Com outra chave, nada passa", .timeLimit(.minutes(1))) func refuses() async throws {
        let pairing = try #require(LinkPairing.make(mac: "Mac de teste")), other = try #require(LinkPairing.make(mac: "Outro"))
        let (server, endpoint) = try await server(pairing) { _ in Issue.record("Respondeu a quem não tem a chave"); return nil }
        defer { server.stop() }
        await #expect(throws: LinkError.self) {
            _ = try await DeviceLink.ask(LinkRequest(device: "Intruso"), pairing: LinkPairing(id: pairing.id, key: other.key, mac: ""), at: endpoint, timeout: .seconds(5))
        }
    }

    @Test("Pelo nome na rede local", .timeLimit(.minutes(1))) func finds() async throws {
        let pairing = try #require(LinkPairing.make(mac: "Mac de teste"))
        let (server, _) = try await server(pairing) { LinkReply(mac: $0.device) }
        defer { server.stop() }
        #expect(try await DeviceLink.ask(LinkRequest(device: "iPhone"), pairing: pairing).mac == "iPhone")
    }
}

/// A trilha é só escrita em arquivo: nada toca durante os testes.
@MainActor struct StorySoundTests {
    @Test("A aula do buraco negro tem voz, buraco e quedas, do começo ao fim", .timeLimit(.minutes(1))) func track() async throws {
        let take = await StorySound.record(calm: false)
        #expect(take.lines.count == BlackHoleStory.lines.count && take.lines.allSatisfy { !$0.isEmpty } && take.shouts.count == 6)
        for (index, line) in take.durations.enumerated() { #expect(line <= BlackHoleStory.room(index) + 0.4, "fala \(index): \(line)s") }
        let cues = StorySound.cues(calm: false), mix = LessonSoundtrack.render(cues, take)
        func loud(_ from: Double, _ to: Double) -> Float { mix.left[Int(from * LessonTake.rate)..<Int(to * LessonTake.rate)].reduce(0) { max($0, abs($1)) } }
        for cue in cues.lines { #expect(loud(cue.at, cue.at + 1) > 0.1) }
        #expect(loud(BlackHoleStory.back - 1.5, BlackHoleStory.back - 0.2) > 0.1 && loud(BlackHoleStory.back + 1.3, BlackHoleStory.back + 2) > 0.1)
        let wav = try #require(await StorySound.track(calm: false))
        #expect(try AVAudioPlayer(data: wav).duration > BlackHoleStory.starts[7] - 0.1)
        try wav.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("aula.wav"))
    }
}

struct RitaBriefTests {
    @Test("A Rita recebe o último treino, com dia, duração e de onde veio", arguments: [false, true]) func workout(_ en: Bool) throws {
        let now = Date.now, items = [3, 1, 8].map { HealthWorkout(id: UUID(), activity: $0 == 1 ? .strength : .running, start: now.addingTimeInterval(Double(-$0) * 86_400), minutes: 40 + $0, kilometers: $0 == 1 ? nil : 5.2, calories: 300, source: "Hevy") }
        let lines = HealthInsights(days: [], workouts: items, sleepGoal: 480, now: now).brief(en)
        let last = try #require(lines.first { $0.hasPrefix(en ? "Last workout" : "Último treino") })
        #expect(last.contains(en ? "Strength" : "Força") && last.contains("41 min") && last.contains("Hevy") && !last.contains("km"))
        #expect(lines.count { $0.hasPrefix(en ? "Earlier" : "Treino anterior") } == 2)
        #expect(HealthInsights(days: [], workouts: [], sleepGoal: 480, now: now).brief(en).isEmpty)
    }
}

@MainActor struct SpeechProblemTests {
    @Test("Cada falha do microfone diz o que fazer") func reasons() {
        #expect(SpeechInput.explain(peak: 0, problem: nil).contains(tr("som nenhum", "no sound")))
        #expect(SpeechInput.explain(peak: 0, problem: nil, isShared: true).contains("Device Hub"))
        #expect(SpeechInput.explain(peak: 0.004, problem: nil).contains(tr("baixo", "quiet")))
        #expect(SpeechInput.explain(peak: 0.3, problem: "kAF 1101").contains("1101"))
        #expect(SpeechInput.explain(peak: 0.3, problem: nil).contains(tr("não entendi", "didn't understand")))
    }
}

struct MovementTests {
    private let now = Date(timeIntervalSince1970: 1_797_000_000)

    @Test("Caminhada em curso vale agora; a que acabou vale quando parou") func motion() {
        let start = now.addingTimeInterval(-1200), stop = now.addingTimeInterval(-300)
        #expect(MotionService.end(of: [(start, true)], now: now) == now)
        #expect(MotionService.end(of: [(start, true), (stop, false)], now: now) == stop)
        #expect(MotionService.end(of: [(start, false)], now: now) == nil)
    }

    @Test("Mexer o braço não é andar") func steps() {
        let walk = (start: now.addingTimeInterval(-600), end: now.addingTimeInterval(-540), value: 95.0), arm = (start: now.addingTimeInterval(-120), end: now.addingTimeInterval(-60), value: 3.0)
        #expect(HealthService.lastWalk([walk, arm]) == walk.end)
        #expect(HealthService.lastWalk([arm]) == nil)
    }

    @Test("Quem andou há pouco pula só o próximo aviso") func skips() throws {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))
        let at = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 14, minute: 40)))
        #expect(Alerts.skippedStand(movedAt: at, now: at, calendar: calendar) == 14)
        #expect(Alerts.skippedStand(movedAt: at.addingTimeInterval(-1800), now: at, calendar: calendar) == nil)
        #expect(Alerts.skippedStand(movedAt: nil, now: at, calendar: calendar) == nil)
        // Às 14h55 o próximo é o das 15h50, longe do último passo.
        #expect(Alerts.skippedStand(movedAt: at.addingTimeInterval(900), now: at.addingTimeInterval(900), calendar: calendar) == nil)
    }
}

struct EnergyTests {
    @Test("O gasto do dia vem separado: treino, dia a dia, repouso e total") func split() {
        let now = Date.now, today = Calendar.current.startOfDay(for: now)
        var day = HealthDay(date: today); day.energy = 900; day.restingEnergy = 1300
        let runs = [361, 225, 51].map { HealthWorkout(id: UUID(), activity: .running, start: today.addingTimeInterval(1), minutes: 30, calories: $0, source: "Apple Watch") }
        let lines = HealthInsights(days: [day], workouts: runs, sleepGoal: 480, now: now).brief(facts: [HealthFact(kind: .moveGoal, value: 700, date: today), HealthFact(kind: .exercise, value: 90, date: today.addingTimeInterval(-86_400)), HealthFact(kind: .age, value: 25, date: today)])
        #expect(lines.contains("Dessas, gastas em treinos: 637 kcal.") && lines.contains("Dessas, gastas no dia a dia, fora dos treinos: 263 kcal."))
        #expect(lines.contains { $0.hasPrefix("Gasto total") && $0.contains("2200 kcal") } && lines.contains("Meta do anel Mover: 700 kcal.") && lines.contains("Idade: 25."))
        // O exercício de ontem não é de hoje.
        #expect(!lines.contains { $0.hasPrefix("Minutos de exercício") })
    }

    @Test("Um quadro antigo, sem os dados novos, ainda abre") func old() throws {
        let sent = HealthSnapshot(device: "iPhone", readAt: .now, timeZone: "UTC", sleepGoal: 480, stepGoal: 8000)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(sent)) as? [String: Any]); json["facts"] = nil
        #expect(try JSONDecoder().decode(HealthSnapshot.self, from: JSONSerialization.data(withJSONObject: json)).facts == nil)
    }
}

@MainActor @Suite("Pedidos ao Mac") struct MacDeskTests {
    private func room() async -> (AppModel, ReviewMac) {
        let mac = ReviewMac(pace: 0.02), app = AppModel(folder: "teste-\(UUID().uuidString)-", store: mac)
        UserDefaults.standard.removeObject(forKey: "cloud.off")
        app.serveCloud(); app.serveDesk(); app.serveTalks()
        // Uma chave desligada por outro teste não vale aqui.
        app.cloud.turnOn()
        await app.syncCloud()
        return (app, mac)
    }
    private func settle(_ app: AppModel, _ done: () -> Bool) async {
        for _ in 0..<300 where !done() { await app.desk.round(); try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test("O pedido vai ao Mac, a permissão volta, e a resposta entra uma vez só e sai do iCloud") func whole() async throws {
        let (app, mac) = await room(), kind = Conversation.Kind.bot(UUID(uuidString: ReviewMac.dev)!)
        #expect(app.runsOnMac(kind) && app.runsOnMac(.agent(.ada)) && app.runsOnMac(.agent(.rita)) && app.runsOnMac(.team))
        app.choose(kind, here: false, model: BotModelRef(provider: "codex", model: "gpt-6.3-astra"))
        app.send("arruma o botão", to: kind)
        #expect(app.isBusy(kind) && app.thinking == nil && !app.isBusy(.agent(.chomp)))
        await settle(app) { app.macWork[kind]?.permits.isEmpty == false }
        let work = try #require(app.macWork[kind]), permit = try #require(work.permits.first)
        #expect(work.ask.model?.model == "gpt-6.3-astra" && work.ask.project == ReviewMac.project && permit.summary.contains("swift test"))
        app.answerMac(permit.id, in: kind, allow: true)
        #expect(app.macWork[kind]?.permits.isEmpty == true)
        await settle(app) { app.macWork.isEmpty }
        for _ in 0..<3 { await app.desk.round() }
        let messages = app.conversation(kind).messages
        #expect(messages.map(\.speaker) == [.person, .bot(UUID(uuidString: ReviewMac.dev)!)] && messages.last?.by == "Claude Code · opus" && app.fresh == [messages.last!.id])
        #expect(!mac.names.contains { $0.hasPrefix("ask-") || $0.hasPrefix("reply-") })
        // A conversa vai junto no pedido seguinte; em particular ela mora aqui.
        app.send("faz o commit", to: kind)
        #expect(app.macWork[kind]?.ask.history.count == 2 && app.macWork[kind]?.ask.history.last?.who == nil)
        try app.eraseDevice()
        UserDefaults.standard.removeObject(forKey: "cloud.off")
    }

    @Test("Parar ou apagar a conversa tira o pedido do iCloud, e a escolha deste iPhone não chama o Mac") func leaves() async throws {
        let (app, mac) = await room(), kind = Conversation.Kind.bot(UUID(uuidString: ReviewMac.dev)!)
        app.send("arruma", to: kind)
        await settle(app) { app.macWork[kind]?.reply != nil }
        app.stop(kind)
        #expect(app.macWork.isEmpty && app.conversation(kind).messages.last?.speaker == .notice)
        app.send("de novo", to: kind)
        await settle(app) { app.macWork[kind]?.reply != nil }
        app.clear(kind)
        await app.desk.round()
        #expect(app.macWork.isEmpty && app.conversation(kind).messages.isEmpty && !mac.names.contains { $0.hasPrefix("ask-") })
        app.choose(kind, here: true, model: nil)
        #expect(!app.runsOnMac(kind) && app.canUseMac(kind))
        try app.eraseDevice()
        UserDefaults.standard.removeObject(forKey: "cloud.off")
    }

    @Test("Saúde não vai no histórico, e o aviso abre a conversa certa") func quiet() async throws {
        let (app, _) = await room(), kind = Conversation.Kind.agent(.ada)
        app.append(ChatMessage(speaker: .agent(.ada), text: "Você dormiu 7h", date: .now, helper: .rita), to: kind)
        app.send("e o código?", to: kind)
        #expect(app.macWork[kind]?.ask.agent == "ada" && app.macWork[kind]?.ask.history.isEmpty == true)
        for kind in [Conversation.Kind.bot(UUID()), .project(UUID()), .agent(.ada), .team, .chat(.elinor, UUID())] { #expect(AppModel.kind(at: AppModel.address(kind)) == kind) }
        #expect(MacModels.groups(app.cloud.offer?.models ?? []).map(\.name).prefix(3) == ["Claude Code", "Codex", "Antigravity"])
        #expect(MacModels.groups(app.cloud.offer?.models ?? []).flatMap(\.choices).count == app.cloud.offer?.models.count)
        try app.eraseDevice()
        UserDefaults.standard.removeObject(forKey: "cloud.off")
    }
}

@MainActor @Suite("Finanças, diário e foco iguais") struct LifeTests {
    @Test("O que o Mac tem aparece aqui, o que nasce aqui vai para ele, e apagar o app não apaga o Mac") func both() async throws {
        let store = ReviewMac(pace: 0.02), app = AppModel(folder: "teste-\(UUID().uuidString)-", store: store)
        UserDefaults.standard.removeObject(forKey: "cloud.off")
        app.serveCloud(); app.serveDesk(); app.serveTalks(); app.serveLife()
        let mac = CloudLife(store: store, url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), defaults: UserDefaults(suiteName: "vida-\(UUID())")!)
        let day = FinanceSummary.dayKey(.now, .current), account = MoneyAccount(name: "Nubank", balance: 100, updatedAt: .now)
        var book = FinanceBook(); book.accounts = [account]
        var here = LifeBook.entries(book).merging(LifeBook.entries([CloudNote(id: UUID(), kind: "note", text: "do Mac", day: .now, state: .open)])) { $1 }
        here.merge(LifeBook.entries(focus: [day: 30], now: CloudFocus(on: "Mac", start: .now, ends: .now + 600, minutes: 10), device: mac.device)) { $1 }
        mac.isOn = { true }; mac.entries = { here }; mac.apply = { here = $0; return true }
        await mac.sync()
        app.cloud.turnOn(); await app.syncCloud()
        #expect(app.finance.accounts == [account] && app.archive.journal.map(\.text) == ["do Mac"])
        #expect(app.focus.minutes(on: .now, now: .now) == 30 && app.macFocus?.minutes == 10 && app.snapshot.focus.minutes(on: .now, now: .now) == 30)
        app.archive.journal.append(JournalEntry(kind: .task, text: "do iPhone", day: .now)); app.finance.salary = Salary(amount: 10, day: 5)
        await app.syncCloud(); await mac.sync()
        #expect(LifeBook.notes(here, after: []).count == 2 && LifeBook.book(here, after: book).salary?.day == 5 && LifeBook.book(here, after: book).accounts == [account])
        try app.eraseDevice()
        #expect(app.finance.accounts.isEmpty && app.life.base.isEmpty)
        await mac.sync()
        #expect(LifeBook.book(here, after: book).accounts == [account])
        UserDefaults.standard.removeObject(forKey: "cloud.off")
    }
}

@MainActor @Suite("Conversas iguais") struct TalkTests {
    private func room(_ mac: ReviewMac = ReviewMac(pace: 0.02)) async -> (AppModel, ReviewMac) {
        let app = AppModel(folder: "teste-\(UUID().uuidString)-", store: mac)
        UserDefaults.standard.removeObject(forKey: "cloud.off")
        app.serveCloud(); app.serveDesk(); app.serveTalks()
        app.cloud.turnOn()
        await app.syncCloud()
        return (app, mac)
    }
    private func sent(_ mac: ReviewMac) async throws -> [CloudLine] {
        try await mac.changes(since: nil).items.filter { $0.key.hasPrefix("line-") }.values.compactMap { try? JSONDecoder().decode(CloudLine.self, from: $0.body) }.sorted { $0.date < $1.date }
    }
    private func leave(_ app: AppModel) throws { try app.eraseDevice(); UserDefaults.standard.removeObject(forKey: "cloud.off") }

    @Test("O que o Mac começou aparece aqui, e a permissão respondida no iPhone ou no Watch volta para ele") func macOrigin() async throws {
        let (app, mac) = await room(), group = Conversation.Kind.project(UUID(uuidString: ReviewMac.project)!)
        mac.startWork(); await app.syncCloud(); await app.desk.round()
        #expect(app.macNeeds(group).map(\.id) == ["mac-1"] && app.macWork(at: group)?.text == "Apaga os arquivos de teste")
        #expect(app.permits()?.map(\.id) == ["mac-1"] && app.permits()?.first?.text.contains("limpar os testes") == true)
        await app.answerNotice("mac-1", allow: true)
        #expect(mac.says().map(\.permit) == ["mac-1"] && mac.says().first?.allow == true && app.macNeeds.isEmpty)
        // Responder de novo não manda uma segunda resposta.
        app.answerPermit("mac-1", allow: false); await app.desk.round()
        #expect(mac.says().count == 1 && mac.says().first?.allow == true)
        try leave(app)
    }

    @Test("O Keep Awake do Mac liga e desliga daqui, e um pedido novo substitui o que o Mac ainda não viu") func power() async throws {
        let (app, mac) = await room()
        mac.showPower(); await app.desk.round()
        #expect(app.macPower?.isOn() == false && AwakeWords.short(app.macPower!) == tr("desligado", "off"))
        app.wantPower(.start, .init(minutes: 30)); app.wantPower(.start, .init(minutes: 120))
        #expect(app.powerWish?.plan.minutes == 120 && app.desk.wishes.count == 1)
        for _ in 0..<300 where app.powerWish != nil { await app.desk.round(); try? await Task.sleep(for: .milliseconds(10)) }
        #expect(app.macPower?.isOn() == true && app.macPower?.plan.minutes == 120 && mac.wishes().isEmpty)
        #expect(app.macPower?.isOn(.now.addingTimeInterval(7300)) == false)
        app.wantPower(.stop, .init())
        for _ in 0..<300 where app.powerWish != nil { await app.desk.round(); try? await Task.sleep(for: .milliseconds(10)) }
        #expect(app.macPower?.isOn() == false)
        try leave(app)
    }

    @Test("Permissão que envolve saúde chega sem conteúdo e só pode ser respondida no Mac") func sealedNeed() async throws {
        let (app, mac) = await room()
        mac.startWork(sealed: true); await app.syncCloud(); await app.desk.round()
        #expect(app.permits()?.first?.isSealed == true)
        app.answerPermit("mac-1", allow: true); await app.desk.round()
        #expect(mac.says().isEmpty && app.macNeeds.count == 1)
        try leave(app)
    }

    @Test("Mensagem escrita durante a resposta espera a vez, na ordem, e dá para tirar") func waits() async throws {
        let (app, mac) = await room(), kind = Conversation.Kind.agent(.rita)
        #expect(app.send("pesquisa artigos sobre sono", to: kind) && app.send("pesquisa também sobre café", to: kind) && app.send("deixa para lá", to: kind))
        #expect(app.waitingTexts[kind] == ["pesquisa também sobre café", "deixa para lá"] && app.conversation(kind).messages.count == 1)
        #expect(app.takeBack(1, in: kind) == "deixa para lá")
        for _ in 0..<500 where app.conversation(kind).messages.count < 4 { await app.desk.round(); try? await Task.sleep(for: .milliseconds(10)) }
        #expect(app.conversation(kind).messages.filter { $0.speaker == .person }.map(\.text) == ["pesquisa artigos sobre sono", "pesquisa também sobre café"] && app.waitingTexts.isEmpty)
        _ = mac; try leave(app)
    }

    @Test("A Rita pesquisa pelo Mac, e a pergunta e a resposta ficam com o mesmo nome nos dois") func research() async throws {
        let (app, mac) = await room(), kind = Conversation.Kind.agent(.rita)
        #expect(app.send("pesquisa o que os estudos dizem sobre sono", to: kind))
        let ask = try #require(app.macWork[kind]?.ask)
        #expect(ask.agent == "rita" && ask.talk == app.talk(of: kind) && ask.line == app.conversation(kind).messages.first?.id.uuidString)
        for _ in 0..<300 where !app.macWork.isEmpty { await app.desk.round(); try? await Task.sleep(for: .milliseconds(10)) }
        await app.talks.sync()
        let lines = try await sent(mac)
        #expect(lines.map(\.who) == ["you", "agent/rita"] && lines.map(\.id) == app.conversation(kind).messages.map(\.id.uuidString) && Set(lines.map(\.talk)).count == 1)
        try leave(app)
    }

    @Test("Cada um da diretoria vai ao Mac no que pede internet ou texto, e fica no iPhone no que é seu", arguments: [
        (Agent.chomp, "Me ajuda a montar um plano para a viagem", "O que eu tenho na agenda hoje?"),
        (.rita, "Pesquisa artigos sobre sono e memória", "Como eu dormi essa noite?"),
        (.ada, "Explica esse erro de compilação do projeto", ""),
        (.gantt, "Escreve um e-mail pedindo mais prazo", "Marca reunião amanhã às 10h"),
        (.elinor, "Compara os rendimentos do Tesouro e do CDB", "Quanto eu gastei esse mês?"),
        (.toni, "Pesquisa os melhores tênis de corrida até 500 reais", "Liga para o restaurante mais perto"),
    ]) func everyone(_ agent: Agent, _ away: String, _ mine: String) async throws {
        let (app, _) = await room(), kind = Conversation.Kind.agent(agent)
        #expect(app.goesToMac(away, kind) && app.goesToMac(away, .chat(agent, UUID())))
        if !mine.isEmpty { #expect(!app.goesToMac(mine, kind) && !app.goesToMac(mine, .chat(agent, UUID()))) }
        #expect(app.send(away, to: kind) && app.macWork[kind]?.ask.agent == agent.rawValue)
        for _ in 0..<300 where !app.macWork.isEmpty { await app.desk.round(); try? await Task.sleep(for: .milliseconds(10)) }
        #expect(app.conversation(kind).messages.count == 2 && app.conversation(kind).messages.last?.text.isEmpty == false)
        try leave(app)
    }

    @Test("O que é do iPhone fica no iPhone; pesquisa vai para o Mac", arguments: [
        ("como foi meu sono?", true), ("quanto posso gastar até o salário?", true), ("me lembra de ligar para a escola amanhã às 9h", true), ("começa um foco de 25 minutos", true),
        ("o que tenho na agenda hoje?", true), ("acha um restaurante japonês perto", true), ("minha pressão deu 14 por 9, pesquisa isso", true), ("how did I sleep?", true),
        ("pesquisa sobre sono e treino", false), ("compara conta digital com banco", false), ("me explica juros compostos", false), ("pesquisa se 8 horas de sono fazem bem", false), ("search the web for sleep studies", false)])
    func errands(_ text: String, _ here: Bool) {
        #expect(Errand.place(text, in: .agent(.chomp), chosen: false) == (here ? .here : .mac) && Errand.place(text, in: .team, chosen: false) == (here ? .here : .mac))
        #expect(Errand.place(text, in: .bot(UUID()), chosen: false) == .mac && Errand.place(text, in: .agent(.ada), chosen: false) == .mac)
    }

    @Test("Com um modelo do Mac escolhido, só a saúde e o que é do aparelho ficam no iPhone", arguments: [
        ("o que tenho na agenda hoje?", Errand.Place.mac), ("quanto posso gastar até o salário?", .mac), ("cria um evento amanhã das 15 às 16 chamado aniversário", .mac), ("adiciona um lembrete para eu treinar de manhã", .mac),
        ("como foi meu sono?", .here), ("minha pressão deu 14 por 9, anota na agenda", .here), ("começa um foco de 25 minutos", .here), ("acha um restaurante japonês perto", .here),
        ("como foi minha semana de treinos? e cria um evento às 15h", .both), ("como foi meu sono? cria um evento das 15 às 16", .both), ("medi minha pressão. deu 14 por 9. cria um evento às 15h", .here), ("dormi 5 horas, cria um evento às 15h", .here), ("how was my sleep this week? also add an event at 3pm", .both)])
    func chosen(_ text: String, _ place: Errand.Place) { #expect(Errand.place(text, in: .chat(.chomp, UUID()), chosen: true) == place) }

    @Test("Um pedido comprido, com treinos, lembrete e evento, é dividido mesmo sem modelo escolhido") func mixed() async throws {
        let text = "Pergunta como foi minha semana referente a treinos. Outra coisa: pede para o Gantt adicionar um lembrete para treinar pela manhã e criar um evento, sabendo que vou dormir umas 2 horas da manhã, que começa às 15h, das 15 às 16, chamado Aniversário"
        #expect(Errand.place(text, in: .agent(.chomp), chosen: false) == .both)
        let (app, _) = await room(), kind = Conversation.Kind.agent(.chomp)
        #expect(app.send(text, to: kind) && app.macWork[kind]?.ask.text == text)
        for _ in 0..<600 where !app.macWork.isEmpty || app.thinking != nil { await app.desk.round(); try? await Task.sleep(for: .milliseconds(20)) }
        #expect(app.conversation(kind).messages.filter { $0.speaker == .person }.count == 1 && app.conversation(kind).messages.contains { $0.by != nil || $0.remote == true })
        try leave(app)
    }

    @Test("A parte de saúde não fala do que o Mac está fazendo, e diz de quem é o assunto") func healthOnly() {
        #expect(HealthReply.only("Você treinou 5 dias, 6 h 10 no total. O Gantt salvou o lembrete para as 9h. Seu treino mais longo foi na terça.") == "Você treinou 5 dias, 6 h 10 no total. Seu treino mais longo foi na terça.")
        #expect(HealthReply.only("Criei o evento Aniversário das 15h às 16h.").contains("saúde") || HealthReply.only("Criei o evento Aniversário das 15h às 16h.").contains("health"))
        #expect(HealthReply.correction(.ada).contains("Rita") && HealthReply.correction(.ada).contains("Ada"))
    }

    @Test("Número de saúde não vai para o modelo na nuvem, com ou sem ferramenta no pedido") func cloud() {
        #expect(!TeamBrain.mayUseCloud(holdsHealth: true, onDevice: true) && TeamBrain.mayUseCloud(holdsHealth: false, onDevice: true))
        // Sem o modelo do aparelho, as instruções da Rita já vêm sem os números.
        #expect(TeamBrain.mayUseCloud(holdsHealth: true, onDevice: false))
        let plain = ChatMessage(speaker: .agent(.rita), text: "Cuido do foco.", date: .now, withoutHealth: true), usual = ChatMessage(speaker: .agent(.rita), text: "Dormiu 5h.", date: .now)
        #expect(!plain.mayHoldHealth && usual.mayHoldHealth)
        let talk = Conversation(kind: .team, messages: [ChatMessage(speaker: .person, text: "oi, equipe", date: .now), plain, ChatMessage(speaker: .agent(.ada), text: "Boa, Rita.", date: .now)])
        #expect(talk.shareable.count == 3)
    }

    @Test("Saúde respondida aqui, a pergunta dela e o que vem depois não saem do iPhone") func health() async throws {
        let (app, mac) = await room(), kind = Conversation.Kind.agent(.chomp)
        func say(_ speaker: Speaker, _ text: String, helper: Agent? = nil, by: String? = nil) { app.append(ChatMessage(speaker: speaker, text: text, date: .now, helper: helper, by: by), to: kind) }
        say(.person, "oi"); say(.agent(.chomp), "Olá."); say(.person, "como dormi?"); say(.agent(.chomp), "Você dormiu 5h.", helper: .rita)
        say(.person, "e então?"); say(.agent(.chomp), "Com 5h, descanse."); say(.person, "pesquisa cochilo"); say(.agent(.chomp), "Vinte minutos.", by: "Claude Code · opus"); say(.person, "eu peso 82 kg")
        await app.talks.sync()
        #expect(try await sent(mac).map(\.text) == ["oi", "Olá.", "pesquisa cochilo", "Vinte minutos."])
        try leave(app)
    }

    @Test("Conversa começada no Mac aparece aqui, continua no Mac e some quando é apagada") func fromMac() async throws {
        let (app, mac) = await room(), kind = Conversation.Kind.chat(.elinor, UUID(uuidString: ReviewMac.chat)!)
        mac.startChat()
        await app.syncCloud()
        #expect(app.conversation(kind).messages.map(\.speaker) == [.person, .agent(.elinor)] && app.title(of: kind).hasPrefix("Elinor · Compara") && app.runsOnMac(kind))
        #expect(app.send("e a poupança rende?", to: kind) && app.macWork[kind]?.ask.history.count == 2 && app.macWork[kind]?.ask.talk == "agent/elinor/" + ReviewMac.chat)
        app.stop(kind)
        app.clear(kind)
        await app.syncCloud(); await app.syncCloud()
        #expect(try await sent(mac).isEmpty && app.archive.conversations.allSatisfy { $0.kind != kind })
        // Apagada no Mac, some daqui.
        mac.startChat(); await app.syncCloud()
        #expect(app.conversation(kind).messages.count == 2)
        app.append(ChatMessage(speaker: .person, text: "outra", date: .now), to: .team); await app.syncCloud()
        for id in ["55555555-5555-5555-5555-555555555555", "66666666-6666-6666-6666-666666666666"] { mac.remove("line-" + id) }
        await app.syncCloud()
        #expect(app.archive.conversations.allSatisfy { $0.kind != kind } && app.conversation(.team).messages.count == 1 && app.cloud.isOn)
        try leave(app)
    }

    @Test("Sem o Mac, a pergunta que já está na conversa é respondida por aqui, sem repetir") func falls() async throws {
        let (app, mac) = await room(), kind = Conversation.Kind.agent(.toni)
        app.send("me explica juros compostos", to: kind)
        #expect(app.canAnswerHere(kind) && !app.canAnswerHere(.bot(UUID())))
        app.answerHere(kind)
        #expect(app.macWork[kind] == nil && app.conversation(kind).messages.map(\.text) == ["me explica juros compostos"])
        app.cancelReply()
        for _ in 0..<200 where app.thinking != nil { try? await Task.sleep(for: .milliseconds(20)) }
        await app.desk.round()
        #expect(app.conversation(kind).messages.filter { $0.speaker == .person }.count == 1 && !mac.names.contains { $0.hasPrefix("ask-") })
        try leave(app)
    }
}

@MainActor @Suite("Projetos no iCloud") struct ProjectCloudTests {
    @Test("Vai e volta sem mudar, e o que o iPhone não mostra continua como veio") func roundTrip() throws {
        let app = AppModel(folder: "teste-\(UUID().uuidString)-"), bot = UUID().uuidString
        let mac = CloudProject(id: UUID().uuidString, name: "Site", about: "loja", bots: [CloudBot(id: bot, name: "Dev", job: "quality", role: "Guardião", trait: "phones", paint: "teal", brief: "testa tudo",
                                                                                                         model: BotModelRef(provider: "codex", model: "gpt"), passesTo: ["*"], differsFrom: "", asksFirst: true)])
        #expect(app.takeCloud([mac], removing: []))
        let shown = try #require(app.archive.projects.first?.bots.first)
        #expect(shown.title == "Guardião" && shown.trait == .headphones && shown.model?.model == "gpt")
        #expect(app.cloudProjects([mac]) == [mac])
        app.archive.projects[0].bots[0].name = "Ana"
        var changed = mac; changed.bots[0].name = "Ana"
        #expect(app.cloudProjects([mac]) == [changed])
        // Os bots de fábrica também: depois de ir e voltar, nada mais a mandar.
        app.archive.projects.append(Project(name: "Pronto", bots: StarterTeam.allCases.flatMap(\.bots), about: nil))
        let sent = try #require(app.cloudProjects([changed]))
        #expect(app.takeCloud(sent, removing: []) && app.cloudProjects(sent) == sent)
        #expect(app.takeCloud([], removing: [mac.id]) && app.archive.projects.map(\.name) == ["Pronto"])
        try app.eraseDevice()
        #expect(!app.cloud.isOn)
        UserDefaults.standard.removeObject(forKey: "cloud.off")
    }
}

/// Um iCloud de ensaio que só termina de apagar quando o teste deixa, e falha quando ele pede.
private actor HeldCloud: CloudStore {
    let inner = ReviewMac(pace: 0.01)
    private(set) var erases = 0, sent: [Data] = []
    private var failures: [CloudProblem], isHeld: Bool
    /// O que o CloudKit responde ao apagar e o que ele diz da conta: passa pela mesma regra do app de verdade.
    private var refusal: (code: CKError.Code, status: CKAccountStatus?)?
    init(held: Bool = false, failures: [CloudProblem] = [], refusal: (CKError.Code, CKAccountStatus?)? = nil) { isHeld = held; self.failures = failures; self.refusal = refusal }
    func release() { isHeld = false }
    func recover() { refusal = nil }
    func account() async throws -> String { try await inner.account() }
    func changes(since token: Data?) async throws -> CloudNews { try await inner.changes(since: token) }
    func save(_ items: [String: CloudItem], removing: [String]) async throws -> [String: Data] {
        sent += items.values.map(\.body)
        return try await inner.save(items, removing: removing)
    }
    func erase() async throws {
        erases += 1
        while isHeld { try? await Task.sleep(for: .milliseconds(5)) }
        if !failures.isEmpty { throw failures.removeFirst() }
        if let refusal {
            try await PrivateCloud.erase([CKRecordZone.ID(zoneName: PrivateCloud.projects)], delete: { _ in throw CKError(refusal.code) },
                                         status: { if let status = refusal.status { status } else { throw CKError(.networkUnavailable) } })
        }
        try await inner.erase()
    }
}

/// Uma conta Apple de ensaio, que anota se o login foi revogado ou esquecido.
private final class FakeLogin: AppleAccountStoring, AppleLoginRevoking, AppleAuthorizing, @unchecked Sendable {
    nonisolated(unsafe) var saved: AppleAccount? = AppleAccount(userID: "ana", name: "Ana", email: nil)
    var revokes = 0
    nonisolated func load() -> AppleAccount? { saved }
    nonisolated func save(_ account: AppleAccount) { saved = account }
    nonisolated func clear() { saved = nil }
    func revoke(code: String) async { revokes += 1 }
    func confirm(userID: String) async -> AppleAuthorization { AppleAuthorization(userID: userID, code: "ensaio") }
    func isStillAuthorized(userID: String) async -> Bool { true }
}

@MainActor @Suite("Apagar tudo") struct EraseTests {
    private func room(_ store: HeldCloud) async -> (app: AppModel, file: URL) {
        let folder = "teste-\(UUID().uuidString)-", app = AppModel(folder: folder, store: store)
        app.serveCloud(); app.serveDesk(); app.serveTalks(); app.serveLife()
        app.cloud.turnOn()
        app.userName = "Alex"
        await app.syncCloud()
        return (app, JSONFile<TeamArchive>(folder + "equipe").url)
    }
    private func until(_ done: () async -> Bool) async { for _ in 0..<400 { if await done() { return }; try? await Task.sleep(for: .milliseconds(5)) } }
    private func leave(_ app: AppModel) { try? app.eraseDevice(); UserDefaults.standard.removeObject(forKey: "cloud.off") }

    @Test("Só diz que apagou depois que o iCloud confirma, e até lá mostra que está apagando") func waits() async throws {
        let store = HeldCloud(held: true), (app, file) = await room(store)
        defer { leave(app) }
        #expect(app.erasure == .idle)
        var finished = false
        let work = Task { try await app.eraseEverything(); finished = true }
        await until { await store.erases == 1 }
        #expect(app.erasure == .working && !finished)
        #expect(app.userName == "Alex" && FileManager.default.fileExists(atPath: file.path))
        await store.release()
        try await work.value
        #expect(app.erasure == .done(cloudLeft: false) && store.inner.names.isEmpty)
        #expect(app.userName.isEmpty && !FileManager.default.fileExists(atPath: file.path) && !app.cloud.isOn)
    }

    @Test("Pedir duas vezes apaga uma vez só, e as duas esperam o mesmo fim") func once() async throws {
        let store = HeldCloud(held: true), (app, _) = await room(store)
        defer { leave(app) }
        var ends = 0
        let first = Task { try await app.eraseEverything(); ends += 1 }, second = Task { try await app.eraseEverything(); ends += 1 }
        await until { await store.erases > 0 }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(await store.erases == 1 && ends == 0)
        await store.release()
        try await first.value; try await second.value
        #expect(await store.erases == 1 && ends == 2)
    }

    @Test("Se o iCloud falha, avisa, não diz que apagou e nada some do iPhone", arguments: [CloudProblem.offline, .other]) func fails(_ problem: CloudProblem) async throws {
        let store = HeldCloud(failures: [problem]), (app, file) = await room(store)
        defer { leave(app) }
        await #expect(throws: AppModel.Erasure.Failure.cloud(problem)) { try await app.eraseEverything() }
        #expect(app.erasure == .failed(.cloud(problem)))
        #expect(app.userName == "Alex" && FileManager.default.fileExists(atPath: file.path) && !store.inner.names.isEmpty)
        // Parado: o que ainda não saiu do iCloud não volta a ser mandado.
        await app.syncCloud()
        #expect(!app.cloud.isOn)
    }

    @Test("Tentar de novo depois da falha conclui, e só então diz que apagou") func retries() async throws {
        let store = HeldCloud(failures: [.offline, .offline]), (app, file) = await room(store)
        defer { leave(app) }
        for _ in 0..<2 {
            try? await app.eraseEverything()
            #expect(app.erasure == .failed(.cloud(.offline)) && FileManager.default.fileExists(atPath: file.path))
        }
        try await app.eraseEverything()
        #expect(await store.erases == 3)
        #expect(app.erasure == .done(cloudLeft: false) && store.inner.names.isEmpty && !FileManager.default.fileExists(atPath: file.path))
        app.restartOnboarding()
        #expect(app.erasure == .idle && !app.profile.finishedOnboarding)
    }

    @Test("Sem conta do iCloud apaga o iPhone e avisa que a cópia pode continuar lá") func signedOut() async throws {
        let store = HeldCloud(failures: [.noAccount]), (app, file) = await room(store)
        defer { leave(app) }
        try await app.eraseEverything()
        #expect(app.erasure == .done(cloudLeft: true) && !FileManager.default.fileExists(atPath: file.path))
    }

    /// O erro ao apagar, o que o iCloud diz da conta (`nil`: nem isso respondeu) e o problema que a tela recebe.
    struct Doubt: Sendable, CustomTestStringConvertible {
        var code: CKError.Code, status: CKAccountStatus?, problem: CloudProblem
        var testDescription: String { "erro \(code.rawValue), conta \(status.map { "\($0.rawValue)" } ?? "sem resposta")" }
        static let all = [
            Doubt(code: .accountTemporarilyUnavailable, status: .temporarilyUnavailable, problem: .other),
            Doubt(code: .managedAccountRestricted, status: .restricted, problem: .other),
            Doubt(code: .notAuthenticated, status: .available, problem: .other),
            Doubt(code: .notAuthenticated, status: .restricted, problem: .other),
            Doubt(code: .notAuthenticated, status: .couldNotDetermine, problem: .other),
            Doubt(code: .notAuthenticated, status: nil, problem: .offline)
        ]
    }

    @Test("Conta indisponível, restrita ou incerta não é falta de conta: nada some do iPhone, e tentar de novo conclui", arguments: Doubt.all) func doubtful(_ doubt: Doubt) async throws {
        let store = HeldCloud(refusal: (doubt.code, doubt.status)), (app, file) = await room(store)
        defer { leave(app) }
        try? await app.eraseEverything()
        #expect(app.erasure == .failed(.cloud(doubt.problem)))
        #expect(app.userName == "Alex" && FileManager.default.fileExists(atPath: file.path) && !store.inner.names.isEmpty)
        await store.recover()
        try await app.eraseEverything()
        #expect(app.erasure == .done(cloudLeft: false) && store.inner.names.isEmpty && !FileManager.default.fileExists(atPath: file.path))
    }

    @Test("Sem conta comprovada pelo iCloud, conclui e avisa da cópia", arguments: [CKError.Code.notAuthenticated, .accountTemporarilyUnavailable]) func provenSignedOut(_ code: CKError.Code) async throws {
        let store = HeldCloud(refusal: (code, .noAccount)), (app, file) = await room(store)
        defer { leave(app) }
        try await app.eraseEverything()
        #expect(app.erasure == .done(cloudLeft: true) && app.userName.isEmpty && !FileManager.default.fileExists(atPath: file.path))
    }

    @Test("Com conta Apple, a dúvida sobre o iCloud não revoga o login; ao concluir, revoga uma vez") func keepsLogin() async throws {
        let store = HeldCloud(refusal: (.accountTemporarilyUnavailable, .temporarilyUnavailable)), (app, file) = await room(store), login = FakeLogin()
        defer { leave(app) }
        let account = AccountViewModel(isAvailable: true, store: login, authorizer: login, revoker: login, erase: { try await app.eraseEverything() })
        await account.delete()
        #expect(account.issue == .erase && account.deletion == nil && account.account != nil && login.saved != nil && login.revokes == 0)
        #expect(app.erasure == .failed(.cloud(.other)) && FileManager.default.fileExists(atPath: file.path))
        await store.recover()
        await account.delete()
        #expect(account.deletion == .deleted && account.account == nil && login.saved == nil && login.revokes == 1)
        #expect(app.erasure == .done(cloudLeft: false))
    }

    @Test("Conversa de saúde não vai ao iCloud ao apagar, com falha ou não") func health() async throws {
        let store = HeldCloud(failures: [.offline]), (app, _) = await room(store), kind = Conversation.Kind.agent(.chomp)
        defer { leave(app) }
        app.append(ChatMessage(speaker: .person, text: "como dormi?", date: .now), to: kind)
        app.append(ChatMessage(speaker: .agent(.chomp), text: "Você dormiu 5h17.", date: .now, helper: .rita), to: kind)
        await app.syncCloud()
        try? await app.eraseEverything()
        await app.syncCloud()
        try await app.eraseEverything()
        let sent = await store.sent
        #expect(!sent.contains { String(decoding: $0, as: UTF8.self).contains("5h17") })
        #expect(app.archive.conversations.isEmpty && store.inner.names.isEmpty)
    }
}

/// O aviso do Mac acorda o app por aqui. Até a 200, um registro de medição gravava nesta hora e o app fechava.
@Suite("Aviso do Mac") @MainActor struct PushArrivalTests {
    @Test("Chegar um aviso não fecha o app, com som ou em silêncio") func arrives() async {
        let app = AppModel(folder: "teste-\(UUID().uuidString)-", store: ReviewMac(pace: 0.01))
        _ = await app.takePush(rang: false)
        _ = await app.takePush()
    }
}

@MainActor @Suite("Chamada no iPhone") struct PhoneCallTests {
    private enum FakeError: Error { case staleOffer, staleAccept, current }

    @MainActor private final class FakeCallSound: CallSound {
        var onLevel: ((_ person: Double, _ voice: Double) -> Void)?
        var onDrop: (() -> Void)? {
            didSet { if let onDrop { capturedDrop = onDrop } }
        }
        private(set) var capturedDrop: (() -> Void)?
        var onOffer: (() async throws -> String)?
        var onAccept: ((String) async throws -> Void)?
        private(set) var offerCalls = 0
        private(set) var acceptCalls = 0
        private(set) var closeCalls = 0
        private(set) var mutedStates: [Bool] = []

        func offer() async throws -> String {
            offerCalls += 1
            if let onOffer { return try await onOffer() }
            return "oferta-simulada"
        }

        func accept(_ answer: String) async throws {
            acceptCalls += 1
            if let onAccept { try await onAccept(answer) }
        }

        func mute(_ on: Bool) { mutedStates.append(on) }
        func close() { closeCalls += 1 }
    }

    /// Conta os pedidos de microfone da página verdadeira. O pedido é trocado por um som mudo: nenhum microfone abre.
    @MainActor private final class CaptureCounter: NSObject, WKScriptMessageHandler {
        static let name = "capture"
        private(set) var tries = 0
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { tries += 1 }

        func audio() -> LiveCallAudio {
            LiveCallAudio { setup in
                let fake = """
                Object.defineProperty(navigator, 'mediaDevices', { value: { getUserMedia: async () => {
                  webkit.messageHandlers.\(Self.name).postMessage(1);
                  return new AudioContext().createMediaStreamDestination().stream;
                } } });
                """
                setup.userContentController.addUserScript(WKUserScript(source: fake, injectionTime: .atDocumentStart, forMainFrameOnly: true))
                setup.userContentController.add(self, name: Self.name)
            }
        }
        /// Desligar tira quem recebe as mensagens da página. Volta a escutar para ver uma tentativa atrasada.
        func listenAgain(to audio: LiveCallAudio) {
            let controller = audio.view.configuration.userContentController
            controller.removeScriptMessageHandler(forName: Self.name)
            controller.add(self, name: Self.name)
        }
    }

    /// A permissão do sistema, que só responde quando o teste mandar.
    @MainActor private final class PendingPermission {
        private var waiting: CheckedContinuation<Bool, Never>?
        var isAsked: Bool { waiting != nil }
        func ask() async -> Bool { await withCheckedContinuation { waiting = $0 } }
        func reply(_ yes: Bool) { waiting?.resume(returning: yes); waiting = nil }
    }

    private func makeDesk() -> (CloudDesk, ReviewMac) {
        let mac = ReviewMac(pace: 0.02)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("phone-call-\(UUID().uuidString).json")
        return (CloudDesk(store: mac, url: url), mac)
    }

    private func waitUntil(timeoutMs: Int = 4000, _ condition: @MainActor () -> Bool) async -> Bool {
        let steps = max(1, timeoutMs / 20)
        for _ in 0..<steps {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    @Test("Erro antigo não derruba chamada nova")
    func staleErrorsDoNotDropNewCall() async throws {
        let (desk, _) = makeDesk()
        let call = PhoneCall()

        // Parte A: erro tardio em offer() e onDrop tardio da chamada antiga
        var offerContinuation: CheckedContinuation<String, any Error>?
        let firstSound = FakeCallSound()
        firstSound.onOffer = {
            try await withCheckedThrowingContinuation { offerContinuation = $0 }
        }
        let firstTask = Task { await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: firstSound) }
        #expect(await waitUntil { firstSound.offerCalls == 1 && offerContinuation != nil })

        call.end()

        let secondSound = FakeCallSound()
        await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: secondSound)
        #expect(await waitUntil { call.stage == .open })

        offerContinuation?.resume(throwing: FakeError.staleOffer)
        await firstTask.value
        firstSound.capturedDrop?()
        try? await Task.sleep(for: .milliseconds(40))

        #expect(call.stage == .open)
        #expect(secondSound.closeCalls == 0)
        #expect(call.sound === secondSound)

        // Parte B: erro tardio em accept(_:) da chamada antiga
        call.end()
        var acceptContinuation: CheckedContinuation<Void, any Error>?
        let thirdSound = FakeCallSound()
        thirdSound.onAccept = { _ in
            try await withCheckedThrowingContinuation { acceptContinuation = $0 }
        }
        await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: thirdSound)
        #expect(await waitUntil { thirdSound.acceptCalls == 1 && acceptContinuation != nil })

        call.end()

        let fourthSound = FakeCallSound()
        await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: fourthSound)
        #expect(await waitUntil { call.stage == .open })

        acceptContinuation?.resume(throwing: FakeError.staleAccept)
        try? await Task.sleep(for: .milliseconds(60))

        #expect(call.stage == .open)
        #expect(fourthSound.closeCalls == 0)
        #expect(call.sound === fourthSound)

        call.end()
    }

    @Test("Cancelamento durante preparação impede áudio tardio")
    func cancelDuringPreparationPreventsLateAudio() async {
        let (desk, _) = makeDesk()
        let call = PhoneCall()

        // Subcaso A: end() durante a preparação
        let soundA = FakeCallSound()
        let taskA = Task { await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: soundA) }
        try? await Task.sleep(for: .milliseconds(30))
        call.end()
        await taskA.value
        try? await Task.sleep(for: .milliseconds(50))
        #expect(soundA.offerCalls == 0)
        #expect(call.stage == .idle)
        #expect(call.sound == nil)

        // Subcaso B: cancelamento da Task durante a preparação
        let soundB = FakeCallSound()
        let taskB = Task { await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: soundB) }
        try? await Task.sleep(for: .milliseconds(30))
        taskB.cancel()
        await taskB.value
        try? await Task.sleep(for: .milliseconds(50))
        #expect(soundB.offerCalls == 0)
        #expect(call.stage == .idle)
        #expect(call.sound == nil)
    }

    @Test("Permissão que chega depois de desligar não abre o microfone")
    func latePermissionDoesNotCapture() async {
        let (desk, _) = makeDesk()
        let call = PhoneCall()
        let oldCount = CaptureCounter(), oldPermission = PendingPermission()
        let old = oldCount.audio()
        old.allowed = { await oldPermission.ask() }
        let oldTask = Task { await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: old) }
        #expect(await waitUntil { oldPermission.isAsked })

        call.end()
        oldCount.listenAgain(to: old)

        // A chamada seguinte já está esperando a permissão dela quando a antiga é respondida.
        let newCount = CaptureCounter(), newPermission = PendingPermission()
        let live = newCount.audio()
        live.allowed = { await newPermission.ask() }
        let next = FakeCallSound()
        next.onOffer = { try await live.offer() }
        let nextTask = Task { await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: next) }
        #expect(await waitUntil { newPermission.isAsked })

        oldPermission.reply(true)
        await oldTask.value
        try? await Task.sleep(for: .milliseconds(500))
        #expect(oldCount.tries == 0)
        #expect(newCount.tries == 0)
        #expect(call.stage == .calling)
        #expect(call.sound === next)
        #expect(next.closeCalls == 0)

        newPermission.reply(true)
        await nextTask.value
        #expect(await waitUntil { call.stage == .open })
        #expect(newCount.tries == 1)
        #expect(oldCount.tries == 0)
        call.end()
        live.close()
    }

    @Test("Tarefa cancelada com a permissão pendente não abre o microfone")
    func cancelledTaskWithPendingPermissionDoesNotCapture() async {
        let (desk, _) = makeDesk()
        let call = PhoneCall()
        let count = CaptureCounter(), permission = PendingPermission()
        let sound = count.audio()
        sound.allowed = { await permission.ask() }
        let task = Task { await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: sound) }
        #expect(await waitUntil { permission.isAsked })

        task.cancel()
        permission.reply(true)
        await task.value
        #expect(count.tries == 0)
        #expect(call.stage == .idle)
        #expect(call.sound == nil)
    }

    @Test("Desligar com a página carregando não abre o microfone")
    func closeWhileLoadingDoesNotCapture() async {
        let count = CaptureCounter()
        let sound = count.audio()
        sound.allowed = { true }
        let offer = Task { try await sound.offer() }
        #expect(await waitUntil { sound.view.isLoading })
        sound.close()
        count.listenAgain(to: sound)
        await #expect(throws: CancellationError.self) { try await offer.value }
        try? await Task.sleep(for: .milliseconds(300))
        #expect(count.tries == 0)
    }

    @Test("Cancelamento repetido é seguro")
    func repeatedEndIsSafe() async {
        let (desk, _) = makeDesk()
        let call = PhoneCall()

        call.end()
        call.end()
        #expect(call.stage == .idle)

        var offerContinuation: CheckedContinuation<String, any Error>?
        let sound = FakeCallSound()
        sound.onOffer = {
            try await withCheckedThrowingContinuation { offerContinuation = $0 }
        }
        let task = Task { await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: sound) }
        #expect(await waitUntil { sound.offerCalls == 1 && offerContinuation != nil })

        call.end()
        call.end()
        call.end()

        #expect(call.stage == .idle)
        #expect(call.sound == nil)
        #expect(sound.closeCalls == 1)

        offerContinuation?.resume(throwing: FakeError.staleOffer)
        await task.value
        #expect(call.stage == .idle)
        #expect(call.sound == nil)
    }

    @Test("Erro atual continua visível")
    func currentErrorRemainsVisible() async {
        let (desk, _) = makeDesk()
        let call = PhoneCall()

        // A: erro de microfone
        let micSound = FakeCallSound()
        micSound.onOffer = { throw LiveCallAudio.Trouble.microphone }
        await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: micSound)
        if case .failed(let reason) = call.stage {
            #expect(reason.lowercased().contains("microfone") || reason.lowercased().contains("microphone"))
        } else {
            Issue.record("Esperava falha de microfone, recebeu \(call.stage)")
        }
        #expect(micSound.closeCalls == 1)

        // B: erro genérico em offer()
        let offerFailSound = FakeCallSound()
        offerFailSound.onOffer = { throw FakeError.current }
        await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: offerFailSound)
        if case .failed(let reason) = call.stage {
            #expect(!reason.isEmpty)
        } else {
            Issue.record("Esperava falha em offer, recebeu \(call.stage)")
        }

        // C: erro em accept(_:)
        let acceptFailSound = FakeCallSound()
        acceptFailSound.onAccept = { _ in throw FakeError.current }
        await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: acceptFailSound)
        #expect(await waitUntil {
            if case .failed = call.stage { return true }
            return false
        })

        // D: queda da conexão na chamada aberta
        let dropSound = FakeCallSound()
        await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: dropSound)
        #expect(await waitUntil { call.stage == .open })
        dropSound.onDrop?()
        if case .failed(let reason) = call.stage {
            #expect(!reason.isEmpty)
        } else {
            Issue.record("Esperava falha por queda de conexão, recebeu \(call.stage)")
        }
    }

    @Test("Nova chamada funciona depois de cancelamento e erro")
    func newCallWorksAfterCancelAndFailure() async {
        let (desk, _) = makeDesk()
        let call = PhoneCall()

        // 1. Falha anterior
        let badSound = FakeCallSound()
        badSound.onOffer = { throw FakeError.current }
        await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: badSound)
        if case .failed = call.stage {} else { Issue.record("Esperava falha inicial") }

        // 2. Cancelamento durante preparação
        let canceledSound = FakeCallSound()
        let cancelTask = Task { await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: canceledSound) }
        try? await Task.sleep(for: .milliseconds(30))
        call.end()
        await cancelTask.value
        #expect(canceledSound.offerCalls == 0)
        #expect(call.stage == .idle)

        // 3. Nova chamada abre e funciona normalmente
        let goodSound = FakeCallSound()
        await call.start(.agent(.chomp), talk: "agent/chomp", desk: desk, sound: goodSound)
        #expect(await waitUntil { call.stage == .open })
        #expect(call.startedAt != nil)
        #expect(goodSound.offerCalls == 1)
        #expect(goodSound.acceptCalls == 1)
        #expect(call.sound === goodSound)

        call.toggleMute()
        #expect(call.muted && goodSound.mutedStates == [true])
        call.said("Oi", person: false)
        #expect(call.caption == "Oi")

        call.end()
        #expect(call.stage == .idle)
        #expect(goodSound.closeCalls == 1)
    }
}
