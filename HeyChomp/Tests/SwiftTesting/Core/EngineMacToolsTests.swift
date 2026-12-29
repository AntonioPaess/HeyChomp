import Foundation
import Testing

extension LogicTests {
  @Suite(.tags(.engine), .timeLimit(.minutes(1)))
  struct EngineMacToolsTests {
    private static let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private static let agent = AgentRef(role: .bot, id: "bot1", project: nil)

    final class Calls: @unchecked Sendable {
      private let lock = NSLock()
      private var _items: [[String]] = []
      func add(_ operation: String, _ query: String, _ minutes: Int, _ original: String) {
        lock.withLock { _items.append([operation, query, String(minutes), original]) }
      }
      var items: [[String]] { lock.withLock { _items } }
    }

    private func catalog(_ calls: Calls) -> MacToolCatalog {
      MacToolCatalog { operation, query, minutes, original in
        calls.add(operation, query, minutes, original)
        return "ok \(operation)"
      }
    }

    @Test("G33.14 catálogo descreve catorze ferramentas com o efeito certo")
    func fourteenTools() async {
      let specs = await catalog(Calls()).specs(for: Self.agent)
      let expected: [(String, ActionKind?)] = [
        ("app_info", nil), ("weather", nil), ("specialist_context", .read), ("ask_agent", nil),
        ("read_screen", .screenRead), ("screen_controls", .screenRead), ("read_file", .read),
        ("draw", .screenControl), ("screen_action", .screenControl), ("open_app", .screenControl), ("keep_awake", .write),
        ("stop_keep_awake", .write), ("start_break", .write), ("add_reminder", .write),
      ]
      #expect(specs.count == 14)
      for (name, effect) in expected {
        let spec = specs.first { $0.name == name }
        #expect(spec != nil, "\(name)")
        #expect(spec?.effect == effect, "\(name)")
      }
    }

    @Test("Abrir um app ou site passa pelo app, com o endereço inteiro no cartão, e recusa o que não é da web")
    func opensApps() async {
      @MainActor final class Opened { var items: [String] = [] }
      let opened = Opened()
      let catalog = MacToolCatalog(launch: { app, link in opened.items.append("\(app ?? "-") \(link?.absoluteString ?? "-")"); return "ok" }) { _, _, _, _ in "não devia" }
      func open(_ arguments: [String: JSONValue]) async -> ToolOutcome { await catalog.executor.execute("open_app", arguments: arguments, agent: Self.agent, userText: "u") }
      let video = "https://www.youtube.com/results?search_query=ei+nerd"
      #expect(await open(["query": .string("Safari"), "link": .string(video)]).confirmed == true)
      #expect(await open(["query": .string("Safari")]).confirmed == true)
      #expect(await open(["link": .string("youtube.com")]).confirmed == true)
      for bad in ["file:///etc/passwd", "javascript:alert(1)", "https://eu:senha@site.com", "localhost"] { #expect(await open(["link": .string(bad)]).confirmed == false, "\(bad)") }
      #expect(await open([:]).confirmed == false)
      #expect(await opened.items == ["Safari \(video)", "Safari -", "- https://youtube.com"])
      #expect(MacToolCatalog.summary("open_app", ["query": .string("Safari"), "link": .string(video)])?.contains(video) == true)
    }

    @Test("G33.50 a mesma ação roda de novo em outro turno, e uma vez só no mesmo")
    func receiptsArePerTurn() async {
      let calls = Calls()
      let catalog = MacToolCatalog { operation, query, minutes, original in
        calls.add(operation, query, minutes, original)
        return "Verified result: \(original)"
      }
      func remind(_ executor: any ToolExecutor, _ query: String, _ text: String) async -> String {
        await executor.execute(
          "add_reminder", arguments: ["query": .string(query)], agent: Self.agent, userText: text).text
      }
      let first = catalog.executor
      #expect(await remind(first, "a", "lembrete A") == "Verified result: lembrete A")
      #expect(await remind(first, "outro texto", "lembrete A") == "Verified result: lembrete A")
      #expect(calls.items.count == 1)
      #expect(await remind(catalog.executor, "b", "lembrete B") == "Verified result: lembrete B")
      #expect(calls.items.count == 2)
    }

    @Test("G33.15 executor traduz ask_agent")
    func askAgent() async {
      let calls = Calls()
      let outcome = await catalog(calls).executor.execute(
        "ask_agent", arguments: ["agent": .string("rita"), "query": .string("x")], agent: Self.agent,
        userText: "pergunta à rita")
      #expect(calls.items == [["ask_rita", "x", "0", "pergunta à rita"]])
      #expect(outcome.text == "ok ask_rita" && outcome.confirmed == nil)
      let unknown = await catalog(calls).executor.execute(
        "ask_agent", arguments: ["agent": .string("bash"), "query": .string("x")], agent: Self.agent,
        userText: "")
      #expect(calls.items.count == 1)
      #expect(unknown.confirmed == false)
    }

    @Test("G33.216 pergunta de saúde levada à pessoa errada não chega a ela, e o Chomp fica sabendo de quem é")
    func wrongSpecialist() async {
      let calls = Calls()
      func ask(_ who: String, _ query: String) async -> ToolOutcome {
        await catalog(calls).executor.execute("ask_agent", arguments: ["agent": .string(who), "query": .string(query)], agent: Self.agent, userText: "")
      }
      let wrong = await ask("ada", "Como foi a semana de treinos, de 21 a 27/12?")
      #expect(calls.items.isEmpty && wrong.confirmed == false && wrong.text.contains("Rita") && wrong.text.contains("Ada"))
      #expect(await ask("rita", "Como foi a semana de treinos, de 21 a 27/12?").text == "ok ask_rita")
      #expect(await ask("ada", "Quais os próximos passos do projeto?").text == "ok ask_ada")
      #expect(await ask("gantt", "Cria um lembrete para treinar às 9h").text == "ok ask_gantt")
    }

    @Test("G33.217 o assunto decide quem é chamado, não o nome dito", arguments: [
      ("ada", "como foi minha semana de treinos", true), ("ada", "qual o melhor horário para treinar se vou dormir às 2h", true), ("gantt", "quanto eu dormi ontem", true),
      ("elinor", "quantos passos eu dei hoje", true), ("toni", "how was my sleep this week", true), ("ada", "how many steps did I take", true),
      ("rita", "como foi meu sono", false), ("ada", "como treinar um modelo pequeno", false), ("ada", "quais os próximos passos", false), ("ada", "quantos passos faltam para o app ficar pronto", false),
      ("ada", "como está a recuperação de senha", false), ("elinor", "como está minha saúde financeira", false), ("elinor", "quanto gastei com treino", false), ("elinor", "quanto deu de corridas de uber", false),
      ("gantt", "quantas horas livres tenho até dormir", false), ("gantt", "lembra de treinar às 9h, qual horário fica melhor", false), ("toni", "qual o melhor tênis de corrida", false), ("toni", "quanto custa um hotel para dormir", false),
    ])
    func field(_ who: String, _ text: String, _ rita: Bool) { #expect(TeamField.isRitas(text, askedTo: who) == rita) }

    @Test("G33.218 um pedido misto: acha o nome errado e separa só o trecho de saúde")
    func mixed() {
      let text = "pergunta a ada por favor como foi minha semana referente a treinos. Outra coisa pede pro gantt adicionar dois lembretes:\nO primeiro que é treinar pela manhã entre as 9 e as 12 (pede pra ele perguntar a ada o melhor horario baseado que estou indo dormir umas 2 horas da manhã aí ele adiciona o lembrete) e também pra ele criar o evento que começa às 15hrs, das 15 às 16, chamado Aniversário"
      #expect(TeamField.mistaken(in: text) == "ada")
      #expect(TeamField.healthPart(of: text) == "como foi minha semana referente a treinos")
      #expect(TeamField.healthPart(of: "Pergunte para a Rita, por favor, como foi meu sono e cria um evento às 15h") == "como foi meu sono")
      #expect(TeamField.mistaken(in: "pergunta à Rita como foi meu treino e pede pro Gantt marcar outro") == nil)
      #expect(TeamField.mistaken(in: "pergunta à Ada se o código está pronto") == nil && TeamField.healthPart(of: "cria um evento às 15h") == nil)
    }

    @Test("G33.219 falar com a equipe inteira é diferente de falar de várias coisas", arguments: [
      ("Galera quero que vcs conversem entre si falem algu que cada um acha leval sobre sua responsabilidade", true), ("quero que cada um explique sua funcionalidade", true), ("todos vocês, digam oi", true), ("oi pessoal, tudo bem?", true),
      ("cada um de vocês me dá uma dica", true), ("team, introduce yourselves", true), ("each of you, one tip", true),
      ("quanto gastei com cada um dos meus cartões", false), ("todos os treinos da semana", false), ("quanto o pessoal da obra cobrou", false), ("tem gente demais na reunião?", false), ("qual o time de hoje", false), ("como está meu dia e quanto posso gastar?", false),
    ])
    func everyone(_ text: String, _ all: Bool) { #expect(TeamField.asksEveryone(text) == all) }

    @Test("G33.16 keep_awake leva minutos e o pedido original")
    func keepAwake() async {
      let calls = Calls()
      let executor = catalog(calls).executor
      _ = await executor.execute(
        "keep_awake", arguments: ["minutes": .number(30)], agent: Self.agent,
        userText: "deixa o mac acordado 30 min")
      _ = await executor.execute(
        "keep_awake", arguments: ["minutes": .number(99_999)], agent: Self.agent, userText: "u")
      _ = await executor.execute(
        "add_reminder", arguments: ["query": .string(String(repeating: "a", count: 400))],
        agent: Self.agent, userText: "u")
      #expect(calls.items[0] == ["keep_awake", "", "30", "deixa o mac acordado 30 min"])
      #expect(calls.items[1][2] == "1440")
      #expect(calls.items[2][1].count == 300)
    }

    // MARK: Runner

    /// Driver que chama uma ferramenta e termina.
    final class CallingDriver: ProviderDriver, @unchecked Sendable {
      let provider: ProviderID
      private let tool: String
      private let lock = NSLock()
      private var _result: String?
      init(_ provider: ProviderID, tool: String) {
        self.provider = provider
        self.tool = tool
      }
      var result: String? { lock.withLock { _result } }
      func run(_ input: DriverTurnInput) -> AsyncStream<DriverEvent> {
        let tool = tool
        return AsyncStream { continuation in
          Task {
            if let tools = input.tools {
              let text = await tools.call(tool, argumentsJSON: "{}")
              lock.withLock { _result = text }
            }
            continuation.yield(.finished("pronto"))
            continuation.finish()
          }
        }
      }
      func toolResult(_ key: String, allowed: Bool) async {}
    }

    final class Shared: @unchecked Sendable {
      private let lock = NSLock()
      private var _items: [ProviderID] = []
      func add(_ item: ProviderID) { lock.withLock { _items.append(item) } }
      var items: [ProviderID] { lock.withLock { _items } }
    }

    private func turn(
      _ provider: ProviderID, text: String, shared: Shared = Shared(), calls: Calls = Calls()
    ) async -> (events: [EngineEvent], driver: CallingDriver) {
      let driver = CallingDriver(provider, tool: "read_screen")
      let gate = ActionGate(
        policy: SimpleActionPolicy(),
        state: GateState(levels: [:], standingGrants: [], completedKeys: []), now: { Self.t0 })
      let runner = TurnRunner(
        drivers: [provider: driver], gate: gate, judge: nil, clock: { Self.t0 },
        sleep: { _ in try? await Task.sleep(for: .seconds(3600)) }, tools: catalog(calls),
        screenShared: { shared.add($0) })
      var events: [EngineEvent] = []
      let model = ModelRef(provider: provider, model: "m", account: nil)
      let request = RouteRequest(
        text: text, agent: Self.agent, isVoice: false, online: true, userChoice: nil)
      for await event in runner.run(
        request, plan: FallbackPlan(primary: model, backups: []), transcript: [])
      {
        events.append(event)
        if case .permission(let asked) = event {
          await runner.respond(asked.idempotencyKey, allow: false, always: false)
        }
      }
      return (events, driver)
    }

    private func permissionCards(_ events: [EngineEvent]) -> Int {
      events.filter { if case .permission = $0 { return true } else { return false } }.count
    }

    @Test("G33.17 pedido explícito de tela não pede cartão")
    func explicitScreenRequestSkipsCard() async {
      let calls = Calls()
      let explicit = await turn(.codex, text: "olha minha tela", calls: calls)
      #expect(permissionCards(explicit.events) == 0, "\(explicit.events)")
      #expect(calls.items.first?.first == "read_screen")
      #expect(explicit.driver.result == "ok read_screen")
      let uses = explicit.events.compactMap { event -> ToolUse?? in if case .tool(let use) = event { return .some(use) } else { return nil } }
      #expect(uses == [ToolUse(name: "read_screen"), nil], "\(explicit.events)")

      let otherCalls = Calls()
      let implicit = await turn(.codex, text: "me conta uma piada", calls: otherCalls)
      #expect(permissionCards(implicit.events) == 1, "\(implicit.events)")
      #expect(otherCalls.items.isEmpty)
    }

    @Test("G33.17b tela lida por modelo de fora publica o aviso")
    func screenSharedNotice() async {
      let outside = Shared()
      _ = await turn(.claudeCode, text: "olha minha tela", shared: outside)
      #expect(outside.items == [.claudeCode])

      let local = Shared()
      _ = await turn(.appleOnDevice, text: "olha minha tela", shared: local)
      _ = await turn(.ollama, text: "olha minha tela", shared: local)
      #expect(local.items.isEmpty)
    }

    @Test("G33.17c detector de pedido de tela só vale para as ferramentas de tela")
    func detectorScope() {
      let hook = catalog(Calls()).userInitiated
      let screen = MacToolCatalog.all.first { $0.name == "read_screen" }!
      let weather = MacToolCatalog.all.first { $0.name == "weather" }!
      #expect(hook(screen, "olha minha tela"))
      #expect(hook(screen, "leia minha tela"))
      #expect(!hook(screen, "me conta uma piada"))
      #expect(!hook(weather, "olha minha tela"))
      for text in [
        "olha, não precisa ver minha tela", "check if screen recording is on",
        "veja se a tela de login está certa",
      ] {
        #expect(!hook(screen, text), "\(text)")
      }
      #expect(ScreenSemanticInspector.isScreenInspectionIntent("olha minha tela"))
      #expect(ScreenSemanticInspector.isScreenInspectionIntent("olhe a minha tela"))
      #expect(ScreenSemanticInspector.isScreenInspectionIntent("look at my screen"))
    }
  }
}
