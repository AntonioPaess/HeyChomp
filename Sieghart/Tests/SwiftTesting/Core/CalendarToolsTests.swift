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
