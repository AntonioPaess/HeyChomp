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
        #expect(!CompanionSpecialistInstructions.make(persona).contains("Sieg"))
        #expect(!AdaAgentInstructions.make(persona: persona, githubConnected: false).contains("Sieg"))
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
