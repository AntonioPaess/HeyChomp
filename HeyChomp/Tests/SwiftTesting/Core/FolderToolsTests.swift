import Foundation
import Testing

extension LogicTests {
  @Suite(.tags(.engine), .timeLimit(.minutes(1))) @MainActor struct FolderToolsTests {
    private final class Opened { var urls: [URL] = [] }
    private let agent = AgentRef(role: .bot, id: "b", project: "p")

    private func folder() throws -> URL {
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("pasta-\(UUID().uuidString)/projeto")
      try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
      return url
    }
    private func run(_ tools: FolderTools, _ name: String, _ arguments: [String: JSONValue]) async -> ToolOutcome {
      await tools.executor.execute(name, arguments: arguments, agent: agent, userText: "")
    }

    @Test("G33.148 cria, lê, edita e abre um arquivo dentro da pasta")
    func works() async throws {
      let root = try folder(), opened = Opened()
      defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
      let tools = FolderTools(base: nil, root: root) { opened.urls.append($0); return true }
      #expect(await run(tools, "write_file", ["path": .string("notas/teste.txt"), "content": .string("oi")]).confirmed == true)
      let file = root.appendingPathComponent("notas/teste.txt")
      #expect(try String(contentsOf: file, encoding: .utf8) == "oi")
      #expect(await run(tools, "read_project_file", ["path": .string("notas/teste.txt")]).text == "oi\n")
      #expect(await run(tools, "list_files", [:]).text == "notas/")
      #expect(await run(tools, "edit_file", ["path": .string("notas/teste.txt"), "old_text": .string("oi"), "new_text": .string("olá")]).confirmed == true)
      #expect(try String(contentsOf: file, encoding: .utf8) == "olá")
      #expect(await run(tools, "open_file", ["path": .string("notas/teste.txt")]).confirmed == true)
      #expect(opened.urls.map(\.lastPathComponent) == ["teste.txt"])
    }

    @Test("G33.230 arquivo com quebra do Windows: lê inteiro por partes, edita várias linhas, mantém a quebra e guarda o de antes")
    func windowsLines() async throws {
      let root = try folder(), before = root.deletingLastPathComponent().appendingPathComponent("antes")
      defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
      let tools = FolderTools(base: nil, root: root, before: before)
      let file = root.appendingPathComponent("a.swift")
      let original = (1...4_000).map { "linha \($0)" }.joined(separator: "\r\n")
      try Data(original.utf8).write(to: file)
      let first = await run(tools, "read_project_file", ["path": .string("a.swift")])
      #expect(first.text.hasPrefix("linha 1\nlinha 2\n") && first.text.contains("de 4000 linhas"))
      #expect(await run(tools, "read_project_file", ["path": .string("a.swift"), "from": .number(3_999)]).text == "linha 3999\nlinha 4000\n")
      let edit = await run(tools, "edit_file", ["path": .string("a.swift"), "old_text": .string("linha 2\nlinha 3\n"), "new_text": .string("nova\n$1 e \\n\nlinha 3\n")])
      #expect(edit.confirmed == true)
      let now = try String(decoding: Data(contentsOf: file), as: UTF8.self)
      #expect(Data(now.utf8) == Data(("linha 1\r\nnova\r\n$1 e \\n\r\nlinha 3\r\n" + (4...4_000).map { "linha \($0)" }.joined(separator: "\r\n")).utf8))
      let kept = try FileManager.default.contentsOfDirectory(at: before, includingPropertiesForKeys: nil)
      #expect(try kept.count == 1 && Data(contentsOf: kept[0]) == Data(original.utf8) && edit.text.contains(kept[0].lastPathComponent))
      // Quebra do Unix continua do Unix, mesmo que o trecho venha com a do Windows.
      try Data("a\nb\nc".utf8).write(to: file)
      #expect(await run(tools, "edit_file", ["path": .string("a.swift"), "old_text": .string("a\r\nb"), "new_text": .string("a\r\nB")]).confirmed == true)
      #expect(try Data(contentsOf: file) == Data("a\nB\nc".utf8))
      // Sem conseguir guardar a cópia, nada muda.
      let blocked = FolderTools(base: nil, root: root, before: file.appendingPathComponent("x"))
      #expect(await run(blocked, "edit_file", ["path": .string("a.swift"), "old_text": .string("B"), "new_text": .string("D")]).confirmed == false)
      #expect(try Data(contentsOf: file) == Data("a\nB\nc".utf8))
    }

    @Test("G33.149 não troca arquivo sem pedir, não edita trecho repetido, não abre o que roda")
    func careful() async throws {
      let root = try folder(), opened = Opened()
      defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
      let tools = FolderTools(base: nil, root: root) { opened.urls.append($0); return true }
      let file = root.appendingPathComponent("a.txt")
      try "x x".write(to: file, atomically: true, encoding: .utf8)
      #expect(await run(tools, "write_file", ["path": .string("a.txt"), "content": .string("novo")]).confirmed == false)
      #expect(await run(tools, "edit_file", ["path": .string("a.txt"), "old_text": .string("x"), "new_text": .string("y")]).confirmed == false)
      #expect(try String(contentsOf: file, encoding: .utf8) == "x x")
      try "echo".write(to: root.appendingPathComponent("a.command"), atomically: true, encoding: .utf8)
      #expect(await run(tools, "open_file", ["path": .string("a.command")]).confirmed == false && opened.urls.isEmpty)
    }

    @Test("G33.156 apaga para o Lixo, move e cria pasta; pasta só vai inteira se o cartão disse; atalho não leva o alvo")
    func removes() async throws {
      let root = try folder(), files = FileManager.default, bin = root.deletingLastPathComponent().appendingPathComponent("lixo")
      defer { try? files.removeItem(at: root.deletingLastPathComponent()) }
      try files.createDirectory(at: bin, withIntermediateDirectories: true)
      let tools = FolderTools(base: nil, root: root, trash: { try FileManager.default.moveItem(at: $0, to: bin.appendingPathComponent($0.lastPathComponent)) })
      func has(_ path: String) -> Bool { (try? files.attributesOfItem(atPath: root.appendingPathComponent(path).path)) != nil }
      try "oi".write(to: root.appendingPathComponent("teste.txt"), atomically: true, encoding: .utf8)
      #expect(await run(tools, "make_folder", ["path": .string("notas")]).confirmed == true)
      #expect(await run(tools, "move_file", ["path": .string("teste.txt"), "new_path": .string("notas/a.txt")]).confirmed == true)
      #expect(has("notas/a.txt") && !has("teste.txt"))
      try files.createSymbolicLink(at: root.appendingPathComponent("atalho"), withDestinationURL: root.appendingPathComponent("notas/a.txt"))
      #expect(await run(tools, "move_file", ["path": .string("notas/a.txt"), "new_path": .string("atalho")]).confirmed == false)
      #expect(await run(tools, "delete_file", ["path": .string("atalho")]).confirmed == true)
      #expect(!has("atalho") && has("notas/a.txt"))
      #expect(await run(tools, "delete_file", ["path": .string("notas")]).confirmed == false && has("notas"))
      #expect(await run(tools, "delete_file", ["path": .string("notas"), "folder": .bool(true)]).confirmed == true && !has("notas"))
      #expect(files.fileExists(atPath: bin.appendingPathComponent("notas/a.txt").path))
      try files.createDirectory(at: root.appendingPathComponent(".git"), withIntermediateDirectories: true)
      for path in ["", ".", "..", "/", ".git", "../lixo", root.path, "sub/.."] {
        #expect(await run(tools, "delete_file", ["path": .string(path), "folder": .bool(true)]).confirmed == false, "\(path)")
      }
      #expect(has(".git") && files.fileExists(atPath: bin.path) && FolderTools.all.first { $0.name == "delete_file" }?.effect == .delete)
    }

    @Test("G33.250 quem coordena escreve só documento: o código volta com a ordem de passar")
    func coordinatorHandsOff() async throws {
      let root = try folder(); defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
      let tools = FolderTools(base: nil, root: root, makers: ["Dev", "Designer"])
      let code = await run(tools, "write_file", ["path": .string("App.swift"), "content": .string("x")])
      #expect(code.confirmed == false && code.text.contains("@Dev:") && !FileManager.default.fileExists(atPath: root.appendingPathComponent("App.swift").path))
      #expect(await run(tools, "write_file", ["path": .string("SPRINT.md"), "content": .string("x")]).confirmed != false)
      #expect(await run(FolderTools(base: nil, root: root), "write_file", ["path": .string("App.swift"), "content": .string("x")]).confirmed != false)
    }

    @Test("G33.157 roda na pasta do projeto, devolve a saída e o código, e corta no tempo sem deixar nada rodando")
    func commands() async throws {
      let root = try folder(); defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
      let tools = FolderTools(base: nil, root: root)
      func go(_ command: String, _ seconds: Double = 20) async -> String {
        await run(tools, "run_command", ["command": .string(command), "reason": .string("teste"), "seconds": .number(seconds)]).text
      }
      let here = await go("pwd; echo 'a \"b\" $HOME' > x.txt; cat x.txt; echo erro >&2")
      #expect(here.hasPrefix("Terminou bem (código 0).") && here.contains(root.lastPathComponent) && here.contains("a \"b\" $HOME") && here.contains("erro"))
      #expect(await go("exit 3") == "Terminou com erro (código 3).\nSem saída.")
      #expect(await go("read nome; echo fim").contains("fim"))
      let long = await go("seq 1 20000")
      #expect(long.contains("\n1\n2\n") && long.contains("linhas cortadas") && long.hasSuffix("20000") && long.count < 25_000)
      let start = Date(), slow = await go("(sleep 4; touch depois.txt) & sleep 30", 1)
      #expect(slow.hasPrefix("Parado: passou de 1 segundos") && Date().timeIntervalSince(start) < 5)
      let back = await go("(sleep 3; touch depois.txt) & echo ok")
      #expect(back.contains("ok"))
      try await Task.sleep(for: .seconds(5))
      #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("depois.txt").path))
    }

    @Test("G33.158 comando pergunta até a pessoa liberar o bot, e o cartão mostra o comando inteiro")
    func commandAsks() {
      let request = ActionRequest(agent: agent, tool: "run_command", kind: .shell, target: "ls", summary: "ls", idempotencyKey: "k", userInitiated: false, background: false, requestedAt: .now)
      for level in [AccessLevel.askAlways, .readAllowed, .allowed] {
        #expect(SimpleActionPolicy().decide(request, state: GateState(levels: [agent.id: level], standingGrants: [], completedKeys: [])) == (level == .allowed ? .allow : .ask))
      }
      #expect(FolderTools.summary("run_command", ["command": .string("npm test"), "reason": .string("Rodar os testes")]) == "npm test")
      #expect(FolderTools.reason(["reason": .string("  Rodar\nos testes ")]) == "Rodar os testes")
      #expect(FolderTools.reason([:]) == nil)
      #expect(EnginePermissionCard.toolTitle("run_command", english: false) == "comandos no Terminal")
    }

    @Test("G33.150 nada sai da pasta: nem por .., nem por caminho inteiro, nem por atalho, nem em .git", arguments: [
      "../fora.txt", "/tmp/fora-heychomp.txt", "atalho/fora.txt", "atalho/nova/fora.txt", ".git/config", "sub/../../fora.txt", "",
    ])
    func stays(_ path: String) async throws {
      let root = try folder(), outside = root.deletingLastPathComponent()
      defer { try? FileManager.default.removeItem(at: outside) }
      try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("atalho"), withDestinationURL: outside)
      let tools = FolderTools(base: nil, root: root)
      #expect(await run(tools, "write_file", ["path": .string(path), "content": .string("x")]).confirmed == false)
      #expect(!FileManager.default.fileExists(atPath: outside.appendingPathComponent("fora.txt").path))
      #expect(!FileManager.default.fileExists(atPath: outside.appendingPathComponent("nova").path))
      #expect(!FileManager.default.fileExists(atPath: "/tmp/fora-heychomp.txt"))
    }

    @Test("G33.151 gravar pede permissão com o texto do arquivo no cartão; negado, nada muda")
    func asks() async throws {
      let root = try folder()
      defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
      let tools = FolderTools(base: nil, root: root), specs = await tools.specs(for: agent)
      let seen = Seen()
      let session = ToolSession(
        turnID: "t", specs: specs, agent: agent, userText: "", history: [], executor: tools.executor,
        authorize: { await seen.add($0); return false }, record: { _ in })
      #expect(await session.call("write_file", argumentsJSON: #"{"path":"teste.txt","content":"oi"}"#) == ToolSession.denied)
      let asked = await seen.items
      #expect(asked.count == 1 && asked[0].kind == .write && asked[0].target == "teste.txt" && asked[0].summary == "Criar teste.txt\n\noi")
      #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("teste.txt").path))
    }
    private actor Seen { var items: [ActionRequest] = []; func add(_ item: ActionRequest) { items.append(item) } }

    @Test("G33.152 ninguém da equipe se apresenta com o nome antigo")
    func name() {
      for persona in LocalChatPersona.allCases {
        #expect(LegacyName.cleaned(CompanionSpecialistInstructions.make(persona)) == CompanionSpecialistInstructions.make(persona))
        #expect(LegacyName.cleaned(AdaAgentInstructions.make(persona: persona, githubConnected: false)) == AdaAgentInstructions.make(persona: persona, githubConnected: false))
      }
    }

    @Test("G33.153 o que a equipe fez guarda quem passou, e conversas antigas entram uma vez, com quem ajudou")
    func team() throws {
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("equipe-\(UUID().uuidString).json")
      defer { try? FileManager.default.removeItem(at: url) }
      let model = ProjectsViewModel(url: url)
      let old = Date().addingTimeInterval(-3_600)
      var reply = LocalChatMessage(role: .assistant, text: "Treine às 7h", date: old)
      reply.answeredBy = "Claude Code (Sonnet), com Gantt (Haiku) e Rita (Sonnet)"
      var chat = LocalChatConversation(persona: .sig, title: "Agenda")
      chat.messages = [LocalChatMessage(role: .user, text: "Vê minha agenda", date: old), reply]
      model.seedTeam([chat]); model.seedTeam([chat])
      #expect(model.team.count == 3)
      #expect(Set(model.team.filter { $0.from == "sig" }.map(\.bot)) == ["gantt", "rita"])
      model.record(GroupUse(seconds: 3), bot: "ada", request: "revise", answer: "ok", failed: false, in: ProjectBook.board, from: "sig")
      #expect(ProjectsViewModel(url: url).team.first?.bot == "ada" && model.team.count == 4)
      #expect(ProjectUsage(model.team, month: .now).bots.count == 4)
    }

    @Test("G33.155 uso antigo do Codex volta do registro dele; o que não tem registro aparece como não medido, nunca zero")
    func recovered() throws {
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("volta-\(UUID().uuidString).json")
      defer { try? FileManager.default.removeItem(at: url) }
      let model = ProjectsViewModel(url: url)
      model.price = { _, spend in (Decimal(spend.tokens) / 1_000, Decimal(spend.tokens) / 100) }
      let old = Date().addingTimeInterval(-3_600)
      func talk(_ who: String, _ at: Date) -> LocalChatConversation {
        var reply = LocalChatMessage(role: .assistant, text: "pronto", date: at.addingTimeInterval(20)); reply.answeredBy = who
        return LocalChatConversation(persona: .sig, title: "a", messages: [LocalChatMessage(role: .user, text: "oi", date: at), reply])
      }
      let chats = [talk("Claude Code (Sonnet)", old), talk("Codex (GPT-6.1 Terra), com Gantt (Sonnet)", old.addingTimeInterval(60))]
      model.seedTeam(chats)
      #expect(ProjectUsage(model.team, month: old).unknown && UsageText.total(ProjectUsage(model.team, month: old), false) == "Não medido")
      func point(_ id: String, _ seconds: Double, _ project: String = "T") -> AIUsagePoint {
        AIUsagePoint(id: id, provider: .codex, date: old.addingTimeInterval(seconds), model: "gpt-6.1-terra", project: project, input: 90, output: 10, cached: 50)
      }
      model.recoverTeam(chats, points: [point("a", 10), point("b", 65), point("c", 79), point("d", 70, "outro"), point("e", 200)], folder: "T")
      let month = ProjectUsage(model.team, month: old)
      #expect(month.brl == 2 && month.unmeasured == 2 && !month.unknown)
      #expect(month.lines.map(\.tokens) == [200])
    }

    @Test("G33.160 resposta do Antigravity sem consumo recebe o da conversa daquele momento, com preço; com duas, fica sem")
    func antigravity() throws {
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("agy-\(UUID().uuidString).json")
      defer { try? FileManager.default.removeItem(at: url) }
      let catalog = PriceCatalog.bundled(file: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../HeyChomp/Shared/Resources/ModelTokenPrices.json"))
      let neon = try #require(catalog.price(model: "gemini-4-neon-medium", provider: .antigravity))
      #expect(neon.id == "gemini-4-neon" && neon.rates.inputUSD == 3 && neon.rates.outputUSD == 15)
      for id in ["gemini-4-carbon-low", "gemini-helium-xhigh", "gemini-4-hydrogen-high", "claude-opus-5-5-medium"] { #expect(catalog.price(model: id, provider: .antigravity) != nil) }
      let model = ProjectsViewModel(url: url), ref = ModelRef(provider: .antigravity, model: "gemini-4-neon-medium", account: nil)
      model.price = { _, spend in (Decimal(spend.tokens), Decimal(spend.tokens) * 5) }
      model.record(GroupUse(model: ref, seconds: 20), bot: "sig", request: "oi", answer: "ok", failed: false, in: ProjectBook.board)
      let end = model.team[0].date
      func point(_ id: String, _ seconds: Double) -> AIUsagePoint { AIUsagePoint(id: "antigravity:\(id)", provider: .antigravity, date: end.addingTimeInterval(seconds), model: ref.model, project: "x", input: 90, output: 10, cached: 50) }
      model.recover([point("a:1", -15), point("b:1", -5)])
      #expect(model.team[0].uses[0].tokens == nil)
      model.recover([point("a:1", -15), point("a:6", -5), point("b:1", -60)])
      #expect(model.team[0].uses[0].tokens == 200 && model.team[0].uses[0].cached == 100 && model.team[0].uses[0].brl == 1_000)
    }

    @Test("G33.154 um desenho parado há semanas não está em andamento")
    func stale() throws {
      let store = try TestDefaults(); defer { store.cleanup() }
      let journal = CompanionTaskJournal(defaults: store.value)
      let id = journal.begin(kind: .canvas, request: "desenhe", language: "pt-BR")
      #expect(journal.current().count == 1)
      journal.update(id, state: .paused)
      #expect(journal.current().count == 1 && journal.current(now: .now.addingTimeInterval(90_000)).isEmpty)
      journal.discard(id)
      #expect(journal.tasks.isEmpty)
    }
  }
}
