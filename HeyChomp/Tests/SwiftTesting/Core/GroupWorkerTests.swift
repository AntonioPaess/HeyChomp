import Foundation
import Testing

/// Responde pelo roteiro de cada um e guarda o que recebeu.
@MainActor private final class ScriptedGroup: GroupTurnRunning {
  var script: [String: [String]] = [:]
  var steps: [GroupStep] = []
  var hangs = false
  private(set) var turns: [GroupTurn] = []
  func groupTurn(_ turn: GroupTurn, watch: @escaping @MainActor (GroupStep) -> Void) async throws -> String {
    turns.append(turn)
    steps.forEach(watch)
    if hangs { try await Task.sleep(for: .seconds(30)) }
    guard var lines = script[turn.agent.id], !lines.isEmpty else { throw LocalChatError.generationFailed("sem conexão") }
    let answer = lines.removeFirst()
    script[turn.agent.id] = lines
    return answer
  }
}

extension LogicTests {
  @Suite(.tags(.engine)) @MainActor struct GroupWorkerTests {
    private func room() -> (model: ProjectsViewModel, runner: ScriptedGroup, worker: GroupWorker, url: URL) {
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("grupo-\(UUID())/projects.json")
      let model = ProjectsViewModel(url: url), runner = ScriptedGroup()
      let worker = GroupWorker(model: model, runner: runner, team: { $0.rawValue })
      model.engine = worker
      return (model, runner, worker, url)
    }
    private func project(_ model: ProjectsViewModel, limit: Decimal? = nil) -> Project {
      var project = Project(name: "Empresa X", folder: "/tmp/x", bots: [
        ProjectBot(id: "dev", name: "Dev Bot", job: .developer, brief: "Escreve código", access: .readAllowed),
        ProjectBot(id: "qa", name: "QA", job: .product, brief: "Confere"),
      ])
      project.monthlyLimit = limit
      model.save(project)
      return project
    }

    @Test("G33.104 Diretoria: sem @ responde o Chomp, e o trabalho passado aparece na conversa")
    func board() async {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      runner.script = ["sig": ["Dentista às 15h."]]
      runner.steps = [.passed(to: .gantt, question: "Agenda"), .answered(.gantt, text: "15h", failed: false)]
      #expect(model.send("Como está meu dia?", in: ProjectBook.board))
      // Um pedido por vez: o segundo não entra como se tivesse ido.
      #expect(!model.send("E depois?", in: ProjectBook.board))
      await worker.finish(ProjectBook.board)
      let messages = model.messages(ProjectBook.board)
      #expect(messages.map(\.kind) == [.said, .passed(to: .team(.gantt)), .said, .summary])
      #expect(messages.map(\.author) == [.you, .team(.sig), .team(.gantt), .team(.sig)])
      #expect(runner.turns.map(\.delegated) == [false] && model.writing.isEmpty)
    }

    @Test("G33.105 com @ respondem só os chamados, e o segundo lê o que o primeiro disse")
    func called() async {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      runner.script = ["rita": ["Durma às 23h."], "elinor": ["Gaste menos."]]
      model.send("@Rita @Elinor uma dica", in: ProjectBook.board)
      await worker.finish(ProjectBook.board)
      #expect(runner.turns.map(\.agent.id) == ["rita", "elinor"])
      #expect(runner.turns[0].transcript.isEmpty)
      #expect(runner.turns[1].transcript.map(\.text) == ["Usuário: @Rita @Elinor uma dica", "Rita: Durma às 23h."])
    }

    @Test("G33.106 bot passa trabalho ao colega, com pasta, acesso e modelo do projeto")
    func handsOver() async {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = project(model, limit: 50)
      runner.script = ["dev": ["Feito.\n@QA: confira o login"], "qa": ["Conferido."]]
      model.send("arruma o login", in: project.id)
      await worker.finish(project.id)
      #expect(runner.turns.map(\.agent.id) == ["dev", "qa"])
      #expect(runner.turns.allSatisfy { $0.delegated && $0.avoidsBilled && $0.folder == "/tmp/x" && $0.agent.project == project.id })
      #expect(runner.turns[0].access == .readAllowed && runner.turns[0].work == .code && runner.turns[1].text == "confira o login")
      #expect(model.messages(project.id).map(\.text) == ["arruma o login", "Feito.", "confira o login", "Conferido."])
      #expect(model.project(project.id)?.entries.map(\.bot) == ["qa", "dev", "dev"])
      #expect(model.states["dev"] == .free)
    }

    @Test("G33.107 bots que se chamam sem parar param no teto")
    func loopStops() async {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = project(model)
      runner.script = ["dev": Array(repeating: "@QA: de novo", count: 20), "qa": Array(repeating: "@Dev Bot: de novo", count: 20)]
      model.send("vai", in: project.id)
      await worker.finish(project.id)
      #expect(runner.turns.count == GroupWorker.maxPasses + 1)
      #expect(model.messages(project.id).last?.kind == .failed)
    }

    @Test("G33.161 a equipe de app trabalha em sprint: o PO começa, o trabalho dá a volta inteira e cada um sabe a sua parte")
    func sprint() async throws {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      var team = ProjectTemplate.app.bots(false, access: .readAllowed)
      for at in team.indices { team[at].id = team[at].name }
      // O Dev vem primeiro na lista, e mesmo assim quem abre a sprint é o PO.
      team.sort { $0.job == .developer && $1.job != .developer }
      var project = Project(name: "App", bots: team); project.folder = "/tmp/x"
      model.save(project)
      #expect(project.sprints)
      runner.script = ["PO": ["Plano. Posso começar?", "@CTO: tarefa 1", "Sprint fechada."], "CTO": ["@Designer: a tela", "@PO: revisado"], "Designer": ["@Dev: a tela é assim"],
                       "Dev": ["@QA: pronto", "@QA: corrigi"], "QA": ["@Dev: falhou", "@CTO: passou"]]
      model.send("quero um login", in: project.id); await worker.finish(project.id)
      // O plano espera a aprovação.
      #expect(runner.turns.map(\.agent.id) == ["PO"])
      model.send("aprovado", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.dropFirst().map(\.agent.id) == ["PO", "CTO", "Designer", "Dev", "QA", "Dev", "QA", "CTO", "PO"])
      #expect(model.messages(project.id).last?.text == "Sprint fechada.")
      #expect(runner.turns.allSatisfy { $0.instructions.contains("SPRINT.md") })
      #expect(runner.turns[0].instructions.contains("PARE para ele aprovar") && !runner.turns[4].instructions.contains("PARE para ele aprovar"))
    }

    @Test("G33.162 completar a equipe põe só quem falta e não mexe em quem já está")
    func completes() {
      let mine = [ProjectBot(id: "a", name: "CTO", job: .architecture), ProjectBot(id: "b", name: "PO", job: .product), ProjectBot(id: "c", name: "Dev", job: .developer)]
      var project = Project(name: "HeyChomp", bots: mine, access: .readAllowed)
      #expect(!project.sprints)
      let missing = ProjectTemplate.app.missing(in: project, false)
      #expect(missing.map(\.name) == ["Designer", "QA"] && missing.allSatisfy { $0.access == .readAllowed })
      project.bots += missing
      #expect(project.sprints && ProjectTemplate.app.missing(in: project, false).isEmpty)
    }

    @Test("G33.108 falha aparece como falha, e parar não inventa resposta")
    func failsAndStops() async {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      model.send("oi", in: ProjectBook.board)
      await worker.finish(ProjectBook.board)
      #expect(model.messages(ProjectBook.board).last?.kind == .failed)
      runner.hangs = true
      model.send("oi de novo", in: ProjectBook.board)
      while runner.turns.count < 2 { await Task.yield() }
      model.stop(ProjectBook.board)
      await worker.finish(ProjectBook.board)
      #expect(model.messages(ProjectBook.board).last?.author == .you && model.writing.isEmpty)
    }

    @Test("G33.109 só a linha @Nome: pedido passa trabalho")
    func handoffLines() {
      let result = GroupHandoff.split("O @QA viu isso.\n**@qa: teste o botão**\n@Outro: x\n@QA obrigado", colleagues: ["QA"])
      #expect(result.said == "O @QA viu isso.\n@Outro: x\n@QA obrigado")
      #expect(result.passes.map(\.request) == ["teste o botão"])
    }

    @Test("G33.110 bot de projeto não ganha permissão para sempre; voltar para Só perguntar tira a que havia")
    func access() async {
      #expect(EnginePermissionCard.choices(for: .write, bot: true) == [.once, .deny])
      let gate = ActionGate(policy: SimpleActionPolicy(), state: GateState(levels: [:], standingGrants: ["dev|shell"], completedKeys: []), now: { .now })
      await gate.setLevel(.allowed, for: "dev"); await gate.setLevel(.askAlways, for: "dev")
      #expect(await gate.snapshot().standingGrants.isEmpty)
    }
  }
}
