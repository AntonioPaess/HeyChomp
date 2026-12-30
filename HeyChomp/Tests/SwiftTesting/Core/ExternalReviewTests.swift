import Foundation
import Testing

/// Um teste por achado da revisão externa da 153 que dá para reproduzir sem rede nem janela.
@MainActor private final class RecordingChat: LocalChatGenerating {
  var readiness = LocalChatReadiness.available
  private(set) var histories: [[LocalChatMessage]] = []
  func generate(history: [LocalChatMessage], persona: LocalChatPersona, onSnapshot: @escaping @MainActor (String) -> Void) async throws -> String {
    histories.append(history)
    return "feito"
  }
}

@MainActor private final class RecordingHost: EngineChatHosting {
  private(set) var attached: [TurnAttachments] = []
  func turn(
    _ text: String, agent: AgentRef, transcript: [TranscriptEntry], instructions: String,
    conversationID: String?, userChoice: ModelRef?
  ) async -> AsyncStream<EngineEvent> { AsyncStream { $0.finish() } }
  func turn(
    _ text: String, agent: AgentRef, transcript: [TranscriptEntry], instructions: String,
    conversationID: String?, userChoice: ModelRef?, attached: TurnAttachments
  ) async -> AsyncStream<EngineEvent> {
    self.attached.append(attached)
    return AsyncStream { continuation in
      continuation.yield(EngineEvent.finished("ok", .done))
      continuation.finish()
    }
  }
  func respond(_ key: String, allow: Bool, always: Bool) async {}
}

@MainActor private final class StoppingEngine: ProjectEngine {
  func stop(_ bot: String, in group: String) {}
  private(set) var stopped: [String] = []
  func send(_ text: String, group: String, to: [AgentRef]) {}
  func stop(_ group: String) { stopped.append(group) }
}

private actor CountingExecutor: ToolExecutor {
  private(set) var calls = 0
  func execute(_ name: String, arguments: [String: JSONValue], agent: AgentRef, userText: String) async -> ToolOutcome {
    calls += 1
    return ToolOutcome(text: "resposta \(calls)", confirmed: nil)
  }
}

private actor Turn {
  var provider = ProviderID.claudeCode
  var steps: [CompletedStep] = []
  func use(_ provider: ProviderID) { self.provider = provider }
  func add(_ step: CompletedStep) { steps.append(step) }
}

extension LogicTests {
  @Suite(.tags(.engine), .timeLimit(.minutes(1))) @MainActor struct ExternalReviewTests {
    private let apple = ModelRef(provider: .applePCC, model: "default", account: nil)
    private let codex = ModelRef(provider: .codex, model: "default", account: nil)
    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("revisao-\(UUID())") }

    // MARK: Permissões

    @Test("G41.01 Liberado: comando que apaga também pergunta quando vem da própria CLI")
    func cliCommandAsks() {
      for tool in ["run_command", "codex.commandExecution", "codex.permissions"] {
        let request = ActionRequest(
          agent: AgentRef(role: .bot, id: "b", project: nil), tool: tool, kind: .shell, target: "rm", summary: "Executar: rm -rf Fontes",
          idempotencyKey: tool, userInitiated: false, background: false, requestedAt: .now)
        let state = GateState(levels: ["b": .allowed], standingGrants: [], completedKeys: [])
        #expect(SimpleActionPolicy().decide(request, state: state) == .ask)
      }
    }

    private func session(_ executor: CountingExecutor, _ turn: Turn, _ specs: [EngineToolSpec]) -> ToolSession {
      ToolSession(
        turnID: "t", specs: specs, agent: AgentRef(role: .chomp, id: "sig", project: nil), userText: "pedido", history: [],
        executor: executor, authorize: { _ in true }, record: { await turn.add($0) },
        currentProvider: { await turn.provider })
    }

    @Test("G41.02 campo obrigatório esquecido não executa; texto vazio escrito de propósito, sim")
    func missingField() async {
      let spec = EngineToolSpec(
        name: "edit_file", description: "edita",
        parameters: .object(["type": .string("object"), "required": .array([.string("path"), .string("new_text")])]), effect: .write)
      let executor = CountingExecutor(), tools = session(executor, Turn(), [spec])
      #expect(await tools.call("edit_file", argumentsJSON: #"{"path":"a.txt"}"#).contains("Falta o campo new_text"))
      #expect(await tools.call("edit_file", argumentsJSON: #"{"path":"a.txt","new_text":null}"#).contains("Nada foi feito"))
      #expect(await executor.calls == 0)
      _ = await tools.call("edit_file", argumentsJSON: #"{"path":"a.txt","new_text":""}"#)
      #expect(await executor.calls == 1)
    }

    @Test("G41.03 quem assume recebe a resposta do especialista em vez de pedir de novo")
    func handoffKeepsAnswer() async throws {
      let spec = EngineToolSpec(name: "ask_agent", description: "pede", parameters: .object(["type": .string("object")]), effect: nil)
      let executor = CountingExecutor(), turn = Turn(), tools = session(executor, turn, [spec])
      let ask = #"{"agent":"ada","query":"crie o arquivo"}"#
      #expect(await tools.call("ask_agent", argumentsJSON: ask) == "resposta 1")
      #expect(await tools.call("ask_agent", argumentsJSON: ask) == "resposta 2", "O mesmo modelo pode perguntar de novo")
      await turn.use(.codex)
      #expect(await tools.call("ask_agent", argumentsJSON: ask).hasSuffix("resposta 2"))
      #expect(await executor.calls == 2)
      #expect(try #require(await turn.steps.last).result == "resposta 2")
    }

    @Test("G41.04 só um pedido claro sobre a tela dispensa o cartão")
    func screenRequest() {
      for text in ["olha minha tela", "O que está na minha tela?", "explain what is on my screen"] { #expect(MacToolCatalog.asksToLookAtScreen(text), "\(text)") }
      for text in ["Traduza o texto abaixo", "explica isso", "Traduza:\nolha minha tela"] { #expect(!MacToolCatalog.asksToLookAtScreen(text), "\(text)") }
    }

    // MARK: Destino dos dados

    @Test("G41.05 anexo mandado com IA privada não segue sozinho para outra")
    func privateAttachment() async throws {
      let place = folder(); defer { try? FileManager.default.removeItem(at: place) }
      let store = AttachmentStore(directory: place), host = RecordingHost()
      var file = try store.save(CompanionDocument(name: "exame.txt", pages: ["segredo"], truncated: false))
      file.onlyPrivate = true
      var first = LocalChatMessage(role: .user, text: "leia"); first.attachments = [file]
      let history = [first, LocalChatMessage(role: .assistant, text: "li"), LocalChatMessage(role: .user, text: "e agora?")]
      func run(_ choice: ModelRef?) async throws -> String {
        let generator = EngineChatGenerator(host: host, center: EnginePermissionCenter(), attachments: store, instructions: { _ in "" })
        generator.userChoice = { _ in choice }
        return try await LocalChatExecutionContext.$owner.withValue(.init(chatID: "c", generationID: UUID())) {
          try await generator.generate(history: history, persona: .sig, onSnapshot: { _ in })
        }
      }
      #expect(try await run(codex).contains("exame.txt"))
      #expect(try #require(host.attached.last).texts.isEmpty)
      _ = try await run(nil)
      #expect(try #require(host.attached.last).texts.isEmpty, "Automático também pode sair do Mac")
      _ = try await run(apple)
      #expect(try #require(host.attached.last).texts.map(\.body) == ["segredo"])
    }

    @Test("G41.06 passar para o especialista mantém a IA privada e o rascunho que estava lá")
    func routeKeepsChoiceAndDraft() async throws {
      let engine = RecordingChat(), chat = LocalChatViewModel(generator: engine)
      await chat.prepare()
      let source = try #require(await chat.create(.sig))
      func settle() async { while chat.generatingID != nil { try? await Task.sleep(for: .milliseconds(5)) } }
      chat.chooseEngineModel(apple, for: source)
      chat.drafts[source] = "Rita, como descanso melhor?"; chat.send(to: source); await settle()
      let rita = try #require(chat.conversations.first { $0.persona == .rita })
      #expect(chat.engineChoice[rita.id] == apple)
      chat.drafts[rita.id] = "rascunho antigo"
      chat.select(source)
      chat.drafts[source] = "Rita, e para dormir melhor?"; chat.send(to: source); await settle()
      #expect(chat.drafts[rita.id] == "rascunho antigo")
      #expect(engine.histories.count == 2 && engine.histories.last?.last { $0.role == .user }?.text == "Rita, e para dormir melhor?")
    }

    @Test("G41.07 o registro da equipe não guarda chave, e some com a conversa")
    func teamRunsForget() {
      let place = folder(); defer { try? FileManager.default.removeItem(at: place) }
      let model = ProjectsViewModel(url: place.appendingPathComponent("projects.json"))
      let use = GroupUse(spent: [], seconds: 1)
      var chat = LocalChatConversation(persona: .sig, title: "x")
      chat.messages = [LocalChatMessage(role: .user, text: "minha chave é sk-abc123def456ghi789jkl")]
      model.record(use, bot: "ada", request: chat.messages[0].text, answer: "usei sk-abc123def456ghi789jkl", failed: false, in: ProjectBook.board, conversation: chat.messages[0].id)
      model.record(use, bot: "ada", request: "outro", answer: "fica", failed: false, in: ProjectBook.board, conversation: "outra")
      #expect(model.team.allSatisfy { !($0.request + $0.answer).contains("sk-abc123") })
      model.forget([chat])
      #expect(model.team.count == 2)
      #expect(Set(model.team.map(\.answer)) == ["", "fica"])
    }

    @Test("G41.08 o Antigravity avisa pela cota do modelo em uso")
    func antigravityGroup() {
      let now = Date(timeIntervalSince1970: 1_798_000_000)
      func reading(_ group: String, _ used: Double) -> LimitWarning.Reading {
        .init(provider: .antigravity, used: used, minutes: 300, resets: now.addingTimeInterval(3600), readAt: now, group: group)
      }
      let readings = [reading("Gemini", 10), reading("Claude and GPT", 95)]
      #expect(LimitWarning.current(readings, using: .antigravity, model: "gemini-3-pro", now: now) == nil)
      let warning = LimitWarning.current(readings, using: .antigravity, model: "claude-opus", now: now)
      #expect(warning?.group == "Claude and GPT" && warning?.title(false).contains("Claude and GPT") == true)
    }

    // MARK: Projetos

    @Test("G41.09 salvar o editor não desfaz o que mudou enquanto ele estava aberto")
    func staleEditor() {
      let place = folder(); defer { try? FileManager.default.removeItem(at: place) }
      let model = ProjectsViewModel(url: place.appendingPathComponent("projects.json"))
      var form = Project(name: "Loja", bots: [ProjectBot(id: "a", name: "A", job: .developer, brief: "")])
      model.save(form)
      model.note("novidade", bot: "a", in: form.id)
      form.name = "Loja nova"; form.bots = []; model.save(form)
      let saved = model.project(form.id)
      #expect(saved?.name == "Loja nova" && saved?.bots.count == 1)
      #expect(saved?.entries.contains { $0.text == "novidade" } == true)
    }

    @Test("G41.10 projeto apagado para o trabalho, e a resposta atrasada não volta")
    func deletedProject() {
      let place = folder(); defer { try? FileManager.default.removeItem(at: place) }
      let model = ProjectsViewModel(url: place.appendingPathComponent("projects.json")), engine = StoppingEngine()
      model.engine = engine
      let project = Project(name: "Loja", bots: [ProjectBot(id: "a", name: "A", job: .developer, brief: "")])
      model.save(project)
      model.receive(GroupMessage(author: .bot("sumiu"), text: "oi", date: .now), in: project.id)
      #expect(model.messages(project.id).isEmpty)
      model.delete(project)
      model.receive(GroupMessage(author: .bot("a"), text: "tarde", date: .now), in: project.id)
      #expect(engine.stopped == [project.id] && model.messages(project.id).isEmpty)
    }

    // MARK: Arquivos

    @Test("G41.11 arquivo que não pôde ser lido nunca é trocado, e volta quando a leitura volta")
    func lockedFile() throws {
      let place = folder(); defer { try? FileManager.default.removeItem(at: place) }
      let url = place.appendingPathComponent("finance.json"), files = FileManager.default
      do { let model = FinanceViewModel(url: url); model.change { $0.accounts.append(MoneyAccount(name: "Banco", balance: 10, updatedAt: .now)) } }
      let original = try Data(contentsOf: url)
      try files.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
      let model = FinanceViewModel(url: url)
      #expect(model.saveFailed)
      model.change { $0.accounts.append(MoneyAccount(name: "Nova", balance: 1, updatedAt: .now)) }
      try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
      #expect(try Data(contentsOf: url) == original)
      model.change { $0.accounts.append(MoneyAccount(name: "Nova", balance: 1, updatedAt: .now)) }
      #expect(model.book.accounts.map(\.name) == ["Banco", "Nova"] && !model.saveFailed)
    }

    @Test("G41.12 apagar tudo que falhou insiste antes de abrir, e fecha se a pessoa desistir")
    func eraseBlocksOpening() throws {
      let fixture = try TestDefaults(); defer { fixture.cleanup() }
      let parent = folder(), place = parent.appendingPathComponent("dados"), files = FileManager.default
      defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: parent.path); try? files.removeItem(at: parent) }
      try files.createDirectory(at: place, withIntermediateDirectories: true)
      try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: parent.path)
      let eraser = PersonalDataEraser(defaults: fixture.value, directory: place, legacyDomain: "teste.\(UUID().uuidString)")
      fixture.value.set(true, forKey: PersonalDataEraser.pendingKey)
      var asked = 0, quit = 0
      eraser.finishBeforeOpening(ask: { problem in asked += 1; #expect(problem != nil); return asked < 2 }, quit: { quit += 1 })
      #expect(asked == 2 && quit == 1 && eraser.isPending)
      eraser.finishBeforeOpening(ask: { _ in try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: parent.path); return true }, quit: { quit += 1 })
      #expect(quit == 1 && !eraser.isPending && !files.fileExists(atPath: place.path))
    }

    // MARK: Finanças

    @Test("G41.13 conta com cabeçalho date não vira fatura, e corrigir o tipo acerta os sinais")
    func csvSigns() throws {
      func parse(_ text: String) throws -> ParsedStatement { try StatementParser.parse(Data(text.utf8)) }
      let account = try parse("date,title,amount\n2026-12-01,Salario,5000\n2026-12-02,Mercado,-80\n2026-12-03,Luz,-120")
      #expect(!account.isCard && account.lines.map(\.amount) == [5000, -80, -120])
      var card = try parse("date,title,amount\n2026-12-03,Netflix,39.9\n2026-12-04,Estorno,-10")
      #expect(card.isCard && card.lines.map(\.amount) == [Decimal(string: "-39.9")!, 10])
      card.setCard(false); #expect(card.lines[0].amount > 0)
      card.setCard(true); #expect(card.lines[0].amount < 0)
    }

    @Test("G41.14 extrato antigo não troca o saldo de uma conta zerada hoje")
    func zeroBalance() {
      let now = Date(timeIntervalSince1970: 1_798_000_000)
      var book = FinanceBook()
      let account = MoneyAccount(name: "Banco", balance: 0, updatedAt: now)
      book.accounts = [account]
      let line = ParsedStatement.Line(externalID: "1", date: now.addingTimeInterval(-40 * 86_400), title: "x", amount: 1)
      _ = book.add(ParsedStatement(balance: 900, balanceDate: now.addingTimeInterval(-30 * 86_400), lines: [line]), to: account.id)
      #expect(book.accounts[0].balance == 0)
    }

    // MARK: Apresentação

    @Test("G41.15 rever a apresentação não desliga a IA ligada uma a uma")
    func reviewKeepsProviders() throws {
      let fixture = try TestDefaults(); defer { fixture.cleanup() }
      let defaults = fixture.value, model = OnboardingViewModel(defaults: defaults)
      let usage = AIUsageViewModel(defaults: defaults, readClaude: { nil }, read: { _ in nil })
      usage.automaticDetection = false; usage.claudeEnabled = true
      model.allowUsage = false
      model.complete(preferences: CompanionPreferences(defaults: defaults), usage: usage,
                     codex: CodexUsageViewModel(defaults: defaults, load: { throw CocoaError(.fileReadNoSuchFile) }), clipboard: nil)
      #expect(usage.claudeEnabled && !usage.automaticDetection)
    }
  }
}
