import Foundation
import Testing

extension MacContractsTests {
  @Suite(.tags(.calendar, .isolated), .timeLimit(.minutes(1))) @MainActor struct CalendarToolsTests {
    private let gantt = AgentRef(role: .gantt, id: "gantt", project: nil)
    private struct Base: ToolProvider {
      func specs(for agent: AgentRef) async -> [EngineToolSpec] { [] }
      var executor: any ToolExecutor { MacToolCatalog { _, _, _, _ in "base" }.executor }
    }
    private func tools(_ model: CalendarViewModel) -> CalendarTools { CalendarTools(base: Base()) { model } }
    private func run(_ model: CalendarViewModel, _ name: String, _ arguments: [String: JSONValue]) async -> ToolOutcome {
      await tools(model).executor.execute(name, arguments: arguments, agent: gantt, userText: "")
    }
    private func stamp(_ date: Date) -> JSONValue { .string(date.formatted(.iso8601)) }

    @Test("G15.31 só o Gantt recebe as ferramentas da agenda; criar e mudar gravam, apagar apaga")
    func offered() async throws {
      let f = try CoreCalendarFixture(); defer { f.cleanup() }
      let specs = await tools(f.model()).specs(for: gantt)
      #expect(specs.map(\.name) == ["list_events", "create_event", "update_event", "delete_event"])
      #expect(specs.map(\.effect) == [.read, .write, .write, .delete])
      for role in [AgentRole.chomp, .rita, .bot] { #expect(await tools(f.model()).specs(for: AgentRef(role: role, id: "x", project: nil)).isEmpty) }
      let other = await tools(f.model()).executor.execute(
        "delete_event", arguments: ["id": .string("a"), "title": .string("Meeting"), "start": stamp(f.now.addingTimeInterval(1800))],
        agent: AgentRef(role: .bot, id: "b", project: "p"), userText: "")
      #expect(other.confirmed == false && f.reader.events.count == 2)
    }

    @Test("Pedido com aviso: o evento já nasce com ele, dá para trocar, e o cartão mostra")
    func alert() async throws {
      let f = try CoreCalendarFixture(); defer { f.cleanup() }
      let model = f.model(), start = f.now.addingTimeInterval(86_400)
      let asked: [String: JSONValue] = ["title": .string("Massagem"), "start": stamp(start), "alert_minutes": .number(120)]
      #expect(CalendarTools.summary("create_event", asked, locale: Locale(identifier: "pt_BR"))?.contains("Aviso: 2 h antes") == true)
      let made = await run(model, "create_event", asked)
      #expect(made.confirmed == true && made.text.contains("alert 120 min before"))
      let id = try #require(f.reader.events.last?.id)
      #expect(await run(model, "update_event", ["id": .string(id), "title": .string("Massagem"), "start": stamp(start), "alert_minutes": .number(30)]).confirmed == true)
      #expect(f.reader.events.last?.alerts == [30])
    }

    @Test("G15.32 cria, muda de horário mantendo a duração, e apaga")
    func cycle() async throws {
      let f = try CoreCalendarFixture(); defer { f.cleanup() }
      let model = f.model(), start = f.now.addingTimeInterval(86_400)
      #expect(await run(model, "create_event", ["title": .string("Treino"), "start": stamp(start), "end": stamp(start.addingTimeInterval(5_400))]).confirmed == true)
      let made = try #require(f.reader.events.last)
      #expect(made.title == "Treino" && made.calendarID == "two" && made.endDate == start.addingTimeInterval(5_400))
      #expect(await run(model, "create_event", ["title": .string("Treino"), "start": stamp(start)]).confirmed == false, "repetido")
      let moved = start.addingTimeInterval(3_600)
      #expect(await run(model, "update_event", ["id": .string(made.id), "title": .string("Treino"), "start": stamp(start), "new_start": stamp(moved)]).confirmed == true)
      #expect(f.reader.events.last?.startDate == moved && f.reader.events.last?.endDate == moved.addingTimeInterval(5_400))
      let listed = await run(model, "list_events", ["from": stamp(moved.addingTimeInterval(-60)), "to": stamp(moved.addingTimeInterval(60))]).text
      #expect(listed.contains("id \(made.id) | Treino") && !listed.contains("Meeting"))
      #expect(await run(model, "delete_event", ["id": .string(made.id), "title": .string("Treino"), "start": stamp(moved), "following": .bool(true)]).confirmed == true)
      #expect(f.reader.events.map(\.id) == ["a", "b"] && f.reader.following == [false, true])
    }

    @Test("G15.33 não mexe se o nome ou o início não batem com o evento de verdade", arguments: [("Outro", 1_800.0), ("Meeting", 0.0)])
    func mismatch(_ title: String, _ offset: Double) async throws {
      let f = try CoreCalendarFixture(); defer { f.cleanup() }
      let arguments: [String: JSONValue] = ["id": .string("a"), "title": .string(title), "start": stamp(f.now.addingTimeInterval(offset))]
      #expect(await run(f.model(), "delete_event", arguments).confirmed == false)
      #expect(await run(f.model(), "update_event", arguments.merging(["new_title": .string("x")]) { a, _ in a }).confirmed == false)
      #expect(f.reader.events.map(\.title) == ["Meeting", "Home"])
    }

    @Test("G15.34 calendário só de leitura, com convidados, desmarcado ou sem permissão não muda")
    func refuses() async throws {
      let f = try CoreCalendarFixture(); defer { f.cleanup() }
      let model = f.model()
      let arguments: [String: JSONValue] = ["id": .string("a"), "title": .string("Meeting"), "start": stamp(f.now.addingTimeInterval(1800))]
      f.reader.events[0].hasGuests = true
      #expect(await run(model, "delete_event", arguments).text.contains("notify_guests"))
      f.reader.events[0].hasGuests = false; f.reader.events[0].canChange = false
      #expect(await run(model, "delete_event", arguments).confirmed == false)
      f.reader.events[0].canChange = true
      model.setSelected(false, id: "one")
      #expect(await run(model, "delete_event", arguments).confirmed == false)
      model.setSelected(true, id: "one"); f.reader.accessState = .denied
      #expect(await run(model, "delete_event", arguments).confirmed == false && f.reader.events.count == 2)
      f.reader.accessState = .fullAccess
      #expect(await run(model, "create_event", ["title": .string("x"), "start": stamp(f.now), "calendar": .string("Nada")]).text.contains("Work, Home"))
      #expect(await run(model, "create_event", ["title": .string("x"), "start": stamp(f.now), "end": stamp(f.now)]).confirmed == false)
      #expect(await run(model, "create_event", ["title": .string("x"), "start": .string("amanhã")]).confirmed == false)
    }

    @Test("G15.35 se o calendário não gravou, não diz que deu certo")
    func unconfirmed() async throws {
      let f = try CoreCalendarFixture(); defer { f.cleanup() }
      f.reader.ignoresChanges = true
      let start = f.now.addingTimeInterval(1800)
      #expect(await run(f.model(), "create_event", ["title": .string("x"), "start": stamp(f.now)]).confirmed == false)
      #expect(await run(f.model(), "update_event", ["id": .string("a"), "title": .string("Meeting"), "start": stamp(start), "new_title": .string("y")]).confirmed == false)
      #expect(await run(f.model(), "delete_event", ["id": .string("a"), "title": .string("Meeting"), "start": stamp(start)]).confirmed == false)
    }

    @Test("G15.37 dia inteiro vira evento com hora, e volta; sem a hora, não mexe")
    func wholeDay() async throws {
      let f = try CoreCalendarFixture(); defer { f.cleanup() }
      let model = f.model(), day = f.calendar.startOfDay(for: f.now)
      f.reader.events = [CalendarEventSummary(id: "t", title: "teste", startDate: day, endDate: day.addingTimeInterval(86_399), calendarID: "one", calendarTitle: "Work", isAllDay: true, url: nil)]
      let event: [String: JSONValue] = ["id": .string("t"), "title": .string("teste"), "start": stamp(day)]
      func edit(_ more: [String: JSONValue]) async -> ToolOutcome { await run(model, "update_event", event.merging(more) { $1 }) }
      #expect(await edit(["all_day": .bool(false)]).confirmed == false)
      #expect(f.reader.events[0].isAllDay)
      let six = day.addingTimeInterval(18 * 3_600)
      #expect(await edit(["new_start": stamp(six), "new_end": stamp(six.addingTimeInterval(3_600))]).confirmed == true)
      #expect(!f.reader.events[0].isAllDay && f.reader.events[0].startDate == six && f.reader.events[0].endDate == six.addingTimeInterval(3_600))
      #expect(await run(model, "update_event", ["id": .string("t"), "title": .string("teste"), "start": stamp(six), "all_day": .bool(true)]).confirmed == true)
      #expect(f.reader.events[0].isAllDay)
    }

    @Test("G15.38 se o calendário deixou o evento em dia inteiro, não diz que mudou")
    func staysWhole() async throws {
      let f = try CoreCalendarFixture(); defer { f.cleanup() }
      f.reader.ignoresChanges = true
      let day = f.calendar.startOfDay(for: f.now)
      f.reader.events = [CalendarEventSummary(id: "t", title: "teste", startDate: day, endDate: day.addingTimeInterval(86_399), calendarID: "one", calendarTitle: "Work", isAllDay: true, url: nil)]
      #expect(await run(f.model(), "update_event", ["id": .string("t"), "title": .string("teste"), "start": stamp(day), "new_start": stamp(day.addingTimeInterval(64_800))]).confirmed == false)
    }

    @Test("G15.39 a mesma consulta depois de apagar lê de novo, em vez de repetir a resposta antiga")
    func fresh() async throws {
      let f = try CoreCalendarFixture(); defer { f.cleanup() }
      let provider = tools(f.model())
      let gate = ActionGate(policy: SimpleActionPolicy(), state: GateState(levels: ["gantt": .allowed], standingGrants: ["gantt|delete_event"], completedKeys: []), now: { Date() })
      let session = ToolSession(
        turnID: "t", specs: await provider.specs(for: gantt), agent: gantt, userText: "", history: [], executor: provider.executor,
        authorize: { await gate.check($0) == .allow }, record: { if $0.hadEffect { await gate.markCompleted($0.idempotencyKey) } })
      func iso(_ seconds: Double) -> String { f.now.addingTimeInterval(seconds).formatted(.iso8601) }
      let list = "{\"from\":\"\(iso(0))\",\"to\":\"\(iso(7_200))\"}"
      #expect(await session.call("list_events", argumentsJSON: list).contains("Meeting"))
      _ = await session.call("delete_event", argumentsJSON: "{\"id\":\"a\",\"title\":\"Meeting\",\"start\":\"\(iso(1_800))\"}")
      #expect(f.reader.events.map(\.id) == ["b"])
      let after = await session.call("list_events", argumentsJSON: list)
      #expect(after.contains("Home") && !after.contains("Meeting"))
    }

    @Test("G15.40 o filtro separa os calendários por conta e esconde ou mostra todos")
    func accounts() throws {
      let f = try CoreCalendarFixture(); defer { f.cleanup() }
      let model = f.model(); model.prepare()
      model.setAllSelected(false); #expect(model.events.isEmpty)
      model.setAllSelected(true); #expect(model.events.count == 2)
      let sources = [("Feriados", "Google"), ("Pessoal", "iCloud"), ("Aula", "Google")].map { CalendarSource(id: $0.0, title: $0.0, color: .red, account: $0.1) }
      #expect(AgendaSettings.accounts(sources).map(\.name) == ["Google", "iCloud"])
      #expect(AgendaSettings.accounts(sources)[0].calendars.map(\.title) == ["Aula", "Feriados"])
    }

    @Test("G15.36 o cartão diz o evento, e mudar evento com convidados vale como envio")
    func card() async throws {
      let f = try CoreCalendarFixture(); defer { f.cleanup() }
      let provider = tools(f.model()), seen = Seen()
      let session = ToolSession(
        turnID: "t", specs: await provider.specs(for: gantt), agent: gantt, userText: "", history: [], executor: provider.executor,
        authorize: { await seen.add($0); return false }, record: { _ in })
      let event = #""id":"a","title":"Meeting","start":"2027-01-15T08:30""#
      _ = await session.call("delete_event", argumentsJSON: "{\(event)}")
      _ = await session.call("update_event", argumentsJSON: "{\(event),\"new_title\":\"Almoço\"}")
      _ = await session.call("update_event", argumentsJSON: "{\(event),\"new_title\":\"Almoço\",\"notify_guests\":true}")
      let asked = await seen.items
      #expect(asked.map(\.kind) == [.delete, .write, .send] && asked.allSatisfy { $0.target == "Meeting" })
      let text = try #require(CalendarTools.summary("delete_event", ["title": .string("Meeting"), "start": .string("2027-01-15T08:30")], locale: Locale(identifier: "pt_BR")))
      #expect(text.hasPrefix("Apagar evento: Meeting\n15 de jan. de 2027") && text.contains("8:30") && text.hasSuffix("Não dá para desfazer"))
      #expect(f.reader.events.count == 2)
    }
    private actor Seen { var items: [ActionRequest] = []; func add(_ item: ActionRequest) { items.append(item) } }
  }
}
