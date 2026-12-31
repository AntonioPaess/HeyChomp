import Foundation
import Testing

/// Responde pelo roteiro de cada um e guarda o que recebeu.
@MainActor private final class ScriptedGroup: GroupTurnRunning {
  var script: [String: [String]] = [:]
  var steps: [GroupStep] = []
  var hangs = false
  /// O que o bot faz de verdade na pasta que recebeu.
  var acts: ((GroupTurn) async throws -> Void)?
  /// O que acontece no meio do primeiro turno, e o que quem trabalha lê no passo seguinte.
  var midway: (() -> Void)?
  private(set) var heard: [String?] = []
  private(set) var turns: [GroupTurn] = []
  var allows = true
  private(set) var confirmed: [ActionRequest] = []
  func confirm(_ request: ActionRequest) async -> Bool { confirmed.append(request); return allows }
  func groupTurn(_ turn: GroupTurn, watch: @escaping @MainActor (GroupStep) -> Void) async throws -> String {
    turns.append(turn)
    steps.forEach(watch)
    if let act = midway { midway = nil; act(); heard.append(turn.hear()); heard.append(turn.hear()) }
    try await acts?(turn)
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
      let worker = GroupWorker(model: model, runner: runner, team: { $0.rawValue }, ledger: WorkLedger(url: url.deletingLastPathComponent().appendingPathComponent("tasks.json")), desks: url.deletingLastPathComponent().appendingPathComponent("mesas"))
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
      await worker.finish(ProjectBook.board)
      let messages = model.messages(ProjectBook.board)
      #expect(messages.map(\.kind) == [.said, .passed(to: .team(.gantt)), .said, .summary])
      #expect(messages.map(\.author) == [.you, .team(.sig), .team(.gantt), .team(.sig)])
      #expect(runner.turns.map(\.delegated) == [false] && model.writing.isEmpty)
    }

    @Test("Mensagem no meio do trabalho: quem trabalha lê no próximo passo, uma vez, e o colega chamado responde depois")
    func interactive() async {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = project(model)
      runner.script = ["dev": ["Feito."], "qa": ["Vou falar com ele."]]
      runner.midway = { #expect(model.send("Não mexe no README", in: project.id)); #expect(model.send("@QA por que tanto comando?", in: project.id)) }
      model.send("@Dev Bot arruma", in: project.id)
      await worker.finish(project.id)
      #expect(runner.heard.count == 2 && runner.heard[0]?.contains("Não mexe no README") == true && runner.heard[0]?.contains("para QA") == true && runner.heard[1] == nil)
      #expect(runner.turns.map(\.agent.id) == ["dev", "qa"] && runner.turns.last?.text == "@QA por que tanto comando?")
      #expect(model.messages(project.id).map(\.author) == [.you, .you, .you, .bot("dev"), .bot("qa")] && model.writing.isEmpty)
    }

    @Test("Mensagem que ninguém leu a tempo vira o próximo turno de quem trabalhava; parar descarta a fila")
    func unread() async {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = project(model)
      runner.script = ["dev": ["Um.", "Dois."]]
      model.send("@Dev Bot arruma", in: project.id)
      #expect(model.send("e o rodapé?", in: project.id))
      await worker.finish(project.id)
      #expect(runner.turns.map(\.text) == ["@Dev Bot arruma", "e o rodapé?"] && runner.turns.map(\.agent.id) == ["dev", "dev"])
      runner.hangs = true
      model.send("@Dev Bot de novo", in: project.id)
      while runner.turns.count < 3 { await Task.yield() }
      model.send("mais uma", in: project.id); model.stop(project.id)
      await worker.finish(project.id)
      #expect(runner.turns.count == 3 && model.writing.isEmpty)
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

    @Test("G33.220 conversem entre si: o citado começa, todos falam e cada um lê quem veio antes")
    func round() async {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let team = ["elinor", "sig", "rita", "ada", "gantt", "toni"]
      runner.script = Dictionary(uniqueKeysWithValues: team.map { ($0, ["Fala de \($0)."]) })
      let ask = "Galera, conversem entre si, começando por @Elinor"
      model.send(ask, in: ProjectBook.board)
      await worker.finish(ProjectBook.board)
      #expect(runner.turns.map(\.agent.id) == team)
      #expect(runner.turns.map(\.text) == Array(repeating: ask, count: 6))
      #expect(runner.turns[0].instructions.contains(TeamRound.rule(after: nil)) && runner.turns[1].instructions.contains(TeamRound.rule(after: "Elinor")))
      #expect(runner.turns[5].transcript.last?.text == "Gantt: Fala de gantt." && runner.turns[5].transcript.count == 6)
      #expect(model.messages(ProjectBook.board).count == 7)
      // Dois citados conversam só entre eles.
      #expect(TeamRound.order([1, 2, 3], called: [3, 1]) == [3, 1] && TeamRound.order([1, 2, 3], called: [2]) == [2, 1, 3] && TeamRound.order([1, 2], called: []) == [1, 2])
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

    @Test("G33.253 quem coordena recebe a regra de passar e fica sem editar código; quem faz edita")
    func coordinatorsDelegate() async {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = Project(name: "App", folder: "/tmp/x", bots: [
        ProjectBot(id: "cto", name: "CTO", job: .architecture, brief: "Decide"), ProjectBot(id: "dev", name: "Dev", job: .developer, brief: "Faz"),
      ])
      model.save(project)
      runner.script = ["cto": ["Combinado.\n@Dev: arrume o crash"], "dev": ["Feito."]]
      model.send("@CTO arruma o crash", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.map(\.agent.id) == ["cto", "dev"] && runner.turns.map(\.makers) == [["Dev"], []])
      #expect(runner.turns[0].instructions.contains("Você coordena") && !runner.turns[1].instructions.contains("Você coordena"))
      // Sozinho, quem decide também faz.
      #expect(GroupWorker.makers(for: project.bots[0], in: Project(name: "Só", bots: [project.bots[0]])).isEmpty)
    }

    @Test("G33.107 bots que se chamam sem parar param no teto")
    func loopStops() async {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = project(model)
      runner.script = ["dev": Array(repeating: "@QA: de novo", count: 60), "qa": Array(repeating: "@Dev Bot: de novo", count: 60)]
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
                       "Dev": ["@QA: pronto", "@QA: corrigi"], "QA": ["@Dev: falhou", "@Revisor: passou"], "Revisor": ["@CTO: aprovado"]]
      model.send("quero um login", in: project.id); await worker.finish(project.id)
      // O plano espera a aprovação.
      #expect(runner.turns.map(\.agent.id) == ["PO"])
      model.send("aprovado", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.dropFirst().map(\.agent.id) == ["PO", "CTO", "Designer", "Dev", "QA", "Dev", "QA", "Revisor", "CTO", "PO"])
      #expect(model.messages(project.id).last?.text == "Sprint fechada.")
      #expect(runner.turns.allSatisfy { $0.instructions.contains("SPRINT.md") })
      #expect(runner.turns[0].instructions.contains("PARE para ele aprovar") && !runner.turns[4].instructions.contains("PARE para ele aprovar"))
    }

    /// CTO, Dev, QA e Revisor, com ids iguais aos nomes.
    private func reviewers(_ model: ProjectsViewModel) -> Project {
      let project = Project(name: "App", folder: "/tmp/x", bots: [
        ProjectBot(id: "CTO", name: "CTO", job: .architecture, brief: "Decide"), ProjectBot(id: "Dev", name: "Dev", job: .developer, brief: "Faz"),
        ProjectBot(id: "QA", name: "QA", job: .quality, brief: "Testa"), ProjectBot(id: "Revisor", name: "Revisor", job: .review, brief: "Revisa", passesTo: ["Dev"]),
      ])
      model.save(project)
      return project
    }

    @Test("Triagem: o achado do Revisor vai ao CTO mesmo que ele chame o Dev; o que é raro vira anotação e a tarefa acaba")
    func triage() async throws {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = reviewers(model)
      #expect(project.receivers(of: project.bots[3]).map(\.id) == ["CTO"] && project.rival(of: project.bots[3]) == nil)
      runner.script = ["Revisor": ["Achei.\n@Dev: envia para a develop pelo endereço de push", "Achei.\n@Dev: nome com ẞ escapa"],
                       "CTO": ["**Corrigir agora**: quebra o critério.\n@Dev: confira todo endereço", "**Anotar**: raro. Está no BUG_REPORT.md. Tarefa aceita."],
                       "Dev": ["Corrigi.\n@Revisor: confira só isso"]]
      model.send("@Revisor revise a entrega", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.map(\.agent.id) == ["Revisor", "CTO", "Dev", "Revisor", "CTO"])
      #expect(runner.turns[0].instructions.contains("nunca direto a quem fez") && runner.turns[1].text == "envia para a develop pelo endereço de push")
      #expect(runner.turns[1].instructions.contains("Chegaram achados") && runner.turns[1].instructions.contains("revise a entrega") && !runner.turns[1].instructions.contains("já voltou"))
      #expect(runner.turns[4].instructions.contains("já voltou para correção uma vez") && runner.turns[1].instructions.contains("BUG_REPORT.md"))
      #expect(!runner.turns[2].instructions.contains("Norma da sua função"))
      #expect(model.messages(project.id).last?.kind != .failed && model.writing.isEmpty)
    }

    @Test("Triagem: na terceira volta o app pergunta à pessoa em vez de seguir")
    func triageAsks() async throws {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = reviewers(model)
      runner.script = ["QA": Array(repeating: "@CTO: falhou", count: 9), "CTO": Array(repeating: "@Dev: arrume o login", count: 9), "Dev": Array(repeating: "@QA: pronto", count: 9)]
      model.send("@QA teste", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.filter { $0.agent.id == "Dev" }.count == TeamTriage.rounds && runner.turns.last?.agent.id == "CTO")
      let last = try #require(model.messages(project.id).last)
      #expect(last.calls == .you && last.text.contains("arrume o login"))
      // A resposta dela abre outra conta.
      model.send("corrija mais uma vez", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.filter { $0.agent.id == "Dev" }.count > TeamTriage.rounds)
    }

    @Test("G33.244 na sprint com pasta, cada tarefa tem uma ficha com escopo e critérios de aceite")
    func sheets() {
      var project = Project(name: "App", folder: "/tmp/x", bots: ProjectTemplate.app.bots(false, access: .readAllowed))
      for bot in project.bots { #expect(GroupWorker.sprint(bot, in: project).contains("docs/tarefas/")) }
      #expect(GroupWorker.sprint(project.bots.first { $0.job == .product }!, in: project).contains("cada uma com a sua ficha"))
      // Sem pasta não há onde guardar: o quadro fica na conversa.
      project.folder = nil
      #expect(project.bots.allSatisfy { !GroupWorker.sprint($0, in: project).contains("ficha") })
    }

    @Test("G33.241 QA devolve a quem fez, Revisor leva ao CTO, e são duas voltas no total")
    func shortFlow() async throws {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = reviewers(model)
      runner.script = ["QA": ["@Dev: o login fecha o app", "@Revisor: passou"], "Dev": ["@QA: arrumei", "@Revisor: arrumei"],
                       "Revisor": ["@Dev: perde o rascunho", "@CTO: nome raro escapa"], "CTO": ["@Dev: não perca o rascunho", "**Anotar**: raro. Tarefa aceita."]]
      model.send("@QA teste", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.map(\.agent.id) == ["QA", "Dev", "QA", "Revisor", "CTO", "Dev", "Revisor", "CTO"])
      #expect(runner.turns[4].instructions.contains("já voltou para correção uma vez") && runner.turns[7].instructions.contains("já voltou para correção 2 vezes"))
      #expect(model.messages(project.id).last?.calls != .you)
    }

    @Test("G33.242 depois de duas voltas, o QA leva ao CTO em vez de devolver outra vez")
    func shortFlowLimit() async throws {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = reviewers(model)
      runner.script = ["QA": Array(repeating: "@Dev: falhou", count: 9), "Dev": Array(repeating: "@QA: pronto", count: 9), "CTO": ["Anotado. Tarefa aceita."]]
      model.send("@QA teste", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.map(\.agent.id) == ["QA", "Dev", "QA", "Dev", "QA", "CTO"])
      // Sem quem decida, quem decide é a pessoa.
      var small = Project(name: "Loja", folder: "/tmp/y", bots: [ProjectBot(id: "d", name: "Dev", job: .developer), ProjectBot(id: "q", name: "QA", job: .quality)])
      small.rules = nil; model.save(small)
      runner.script = ["q": Array(repeating: "@Dev: falhou", count: 9), "d": Array(repeating: "@QA: pronto", count: 9)]
      model.send("@QA teste", in: small.id); await worker.finish(small.id)
      #expect(runner.turns.filter { $0.agent.id == "d" }.count == TeamTriage.rounds && model.messages(small.id).last?.calls == .you)
    }

    @Test("G33.243 com Revisor na equipe, o PR novo não chama a Ada")
    func reviewedOnce() async {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = reviewers(model)
      runner.script = ["Revisor": ["Aprovado: https://github.com/dono/app/pull/31"]]
      model.send("@Revisor revise", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.map(\.agent.id) == ["Revisor"])
    }

    @Test("Sem quem decida, o achado grave volta direto a quem fez")
    func noJudge() {
      let project = Project(name: "App", bots: [ProjectBot(id: "Dev", name: "Dev", job: .developer, brief: ""), ProjectBot(id: "QA", name: "QA", job: .quality, brief: "")])
      #expect(project.receivers(of: project.bots[1]).map(\.id) == ["Dev"] && project.judge(for: project.bots[1]) == nil)
      #expect(TeamTriage.norm(for: project.bots[1], in: project)?.contains("Só o que é grave volta") == true)
    }

    @Test("G33.162 completar a equipe põe só quem falta e não mexe em quem já está")
    func completes() {
      let mine = [ProjectBot(id: "a", name: "CTO", job: .architecture), ProjectBot(id: "b", name: "PO", job: .product), ProjectBot(id: "c", name: "Dev", job: .developer)]
      var project = Project(name: "HeyChomp", bots: mine, access: .readAllowed)
      #expect(!project.sprints)
      let missing = ProjectTemplate.app.missing(in: project, false)
      #expect(missing.map(\.name) == ["Designer", "QA", "Revisor"] && missing.allSatisfy { $0.access == .readAllowed })
      project.bots += missing
      #expect(project.sprints && ProjectTemplate.app.missing(in: project, false).isEmpty)
    }

    /// Uma equipe de app com ids iguais aos nomes.
    private func team(_ model: ProjectsViewModel, _ edit: (inout [ProjectBot]) -> Void = { _ in }) -> Project {
      var bots = ProjectTemplate.app.bots(false, access: .readAllowed)
      for at in bots.indices { bots[at].id = bots[at].name }
      edit(&bots)
      let project = Project(name: "App", folder: "/tmp/x", bots: bots)
      model.save(project)
      return project
    }

    /// A equipe numa pasta com Git de verdade, e o registro das tarefas dela.
    private func atWork(_ room: GitRoom) -> (model: ProjectsViewModel, runner: ScriptedGroup, worker: GroupWorker, ledger: WorkLedger, project: Project) {
      let model = ProjectsViewModel(url: room.home.appendingPathComponent("projects.json")), runner = ScriptedGroup()
      let ledger = WorkLedger(url: room.home.appendingPathComponent("tasks.json"))
      let worker = GroupWorker(model: model, runner: runner, team: { $0.rawValue }, ledger: ledger, desks: room.home.appendingPathComponent("mesas"))
      model.engine = worker
      var project = team(model) { bots in
        for at in bots.indices {
          if bots[at].name == "Designer" { bots[at].role = "Design e frontend"; bots[at].passesTo = ["CTO"] }
          if bots[at].name == "Dev" { bots[at].passesTo = ["CTO"] }
          if bots[at].name == "CTO" { bots[at].passesTo = ["Dev", "Designer", "QA", "PO"] }
        }
      }
      project.folder = room.folder.path; model.save(project)
      return (model, runner, worker, ledger, project)
    }

    @Test("G33.236 Dev e Designer ao mesmo tempo: cada um na sua cópia, o CTO confere uma vez só, e a tarefa sabe quem mexeu em quê")
    func sideBySide() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let (model, runner, worker, ledger, project) = atWork(room)
      runner.script = ["CTO": ["Dividi.\n@Dev: o motor\n@Designer: a tela", "Você pergunta bem: 24.", "@QA: teste tudo"], "Dev": ["@CTO: motor pronto"], "Designer": ["@CTO? qual o raio?", "@CTO: tela pronta"], "QA": ["Passou."]]
      var together = 0, most = 0, lanes = 0
      runner.acts = { turn in
        guard let desk = turn.desk else { return }
        #expect(turn.folder == room.folder.path && turn.instructions.contains(desk) && !turn.instructions.contains(room.folder.path) && turn.instructions.contains("ao mesmo tempo que"))
        guard turn.agent.id != "CTO" else { return }
        together += 1; most = max(most, together); lanes = max(lanes, model.lanes[project.id]?.count ?? 0)
        try GitDesk(desk).write(turn.agent.id == "Dev" ? "motor.txt" : "tela.txt", "x\n")
        #expect(room.read("motor.txt") == nil && room.read("tela.txt") == nil)
        // Espera o outro chegar: preparar a segunda cópia pode passar de 0,3 s numa máquina lenta.
        _ = await until(20) { most == 2 }
        try await Task.sleep(for: .milliseconds(300)); together -= 1
      }
      model.send("@CTO faça o login", in: project.id); await worker.finish(project.id)
      #expect(most == 2 && lanes == 2)
      #expect(runner.turns.filter { $0.agent.id == "CTO" }.count == 3 && runner.turns.last?.agent.id == "QA")
      let check = try #require(runner.turns.last { $0.agent.id == "CTO" })
      #expect(check.text.contains("De Dev: motor pronto") && check.text.contains("De Designer: tela pronta") && check.text.contains("Dev mudou: motor.txt") && check.desk == nil)
      #expect(room.read("motor.txt") == "x\n" && room.read("tela.txt") == "x\n" && model.writing.isEmpty && model.lanes.isEmpty)
      let task = try #require(ledger.latest(in: project.id))
      #expect(task.files == 2 && task.added == 2 && task.author(of: "motor.txt") == "Dev" && task.author(of: "tela.txt") == "Designer" && task.ended != nil)
      #expect(!FileManager.default.fileExists(atPath: room.home.appendingPathComponent("mesas/" + TeamDesks.slug(project.id)).path))
      // Fechou e abriu o app: o registro continua.
      #expect(WorkLedger(url: room.home.appendingPathComponent("tasks.json")).tasks == ledger.tasks)
    }

    @Test("G33.237 parar um dos dois: o outro termina, o que o parado já fez entra e o CTO fica sabendo; parar tudo não perde nada")
    func stopsOne() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let (model, runner, worker, _, project) = atWork(room)
      runner.script = ["CTO": ["@Dev: o motor\n@Designer: a tela", "Certo.", "@Dev: mais\n@Designer: mais"], "Dev": ["@CTO: pronto"], "Designer": []]
      runner.acts = { turn in
        guard let desk = turn.desk else { return }
        try GitDesk(desk).write(turn.agent.id + ".txt", "x\n")
        if turn.agent.id == "Designer" { model.stop("Designer", in: project.id) }
        try await Task.sleep(for: .milliseconds(200))
      }
      model.send("@CTO vai", in: project.id); await worker.finish(project.id)
      #expect(room.read("Dev.txt") == "x\n" && room.read("Designer.txt") == "x\n")
      #expect(runner.turns.last?.agent.id == "CTO" && runner.turns.last?.text.contains("Designer não terminou") == true)
      var wrote: Set<String> = []
      runner.acts = { turn in
        guard let desk = turn.desk else { return }
        try GitDesk(desk).write("depois-" + turn.agent.id + ".txt", "x\n")
        wrote.insert(turn.agent.id)
        // Só para depois que os dois escreveram de verdade: tempo fixo falhava com o Mac cheio.
        if turn.agent.id == "Dev" { _ = await until(20) { wrote.count == 2 }; model.stop(project.id) }
        try await Task.sleep(for: .seconds(20))
      }
      model.send("@CTO de novo", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.last?.agent.id != "CTO" && room.read("depois-Dev.txt") == "x\n" && room.read("depois-Designer.txt") == "x\n" && model.writing.isEmpty)
    }

    // MARK: Uma vez para cada um

    /// A equipe com dois desenvolvedores, como a do HeyChomp.
    private func twoDevs(_ room: GitRoom) -> (model: ProjectsViewModel, runner: ScriptedGroup, worker: GroupWorker, ledger: WorkLedger, project: Project) {
      let made = atWork(room)
      made.model.save(ProjectBot(id: "Mano", name: "Mano Deyvin", job: .developer, brief: "Escreve código", access: .readAllowed, passesTo: ["CTO"]), in: made.project.id, entry: nil)
      var boss = made.project.bots.first { $0.id == "CTO" }!
      boss.passesTo?.append("Mano"); made.model.save(boss, in: made.project.id, entry: nil)
      return made
    }
    /// Espera acontecer, sem travar o teste se não acontecer.
    private func until(_ seconds: Double = 5, _ done: () -> Bool) async -> Bool {
      let end = Date.now.addingTimeInterval(seconds)
      while !done(), Date.now < end { try? await Task.sleep(for: .milliseconds(20)) }
      return done()
    }

    @Test("Quem está livre responde na hora, mesmo com outro trabalhando")
    func freeAnswersNow() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let (model, runner, worker, _, project) = twoDevs(room)
      runner.script = ["Dev": ["Feito."], "CTO": ["Estou aqui."]]
      var before = false
      runner.acts = { turn in
        guard turn.agent.id == "Dev" else { return }
        model.send("@CTO tudo certo?", in: project.id)
        before = await until { model.messages(project.id).contains { $0.author == .bot("CTO") } }
      }
      model.send("@Dev arruma", in: project.id); await worker.finish(project.id)
      #expect(before && runner.turns.map(\.agent.id) == ["Dev", "CTO"] && model.writing.isEmpty && model.lanes.isEmpty)
    }

    @Test("CTO marcado junto com os dois desenvolvedores: ele divide, os dois começam juntos e ninguém recebe duas vezes")
    func leadDivides() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let (model, runner, worker, _, project) = twoDevs(room)
      runner.script = ["CTO": ["@Dev: o 200A\n@Mano Deyvin: o item 5", "Certo.", "Certo."], "Dev": ["Pronto o 200A."], "Mano": ["Pronto o item 5."]]
      var both = false
      runner.acts = { turn in
        guard turn.agent.id != "CTO" else { return }
        both = await until { Set(runner.turns.map(\.agent.id)).isSuperset(of: ["Dev", "Mano"]) }
        try await Task.sleep(for: .milliseconds(100))
      }
      model.send("@CTO divida entre o @Dev e o @Mano Deyvin", in: project.id); await worker.finish(project.id)
      #expect(both && runner.turns.first?.agent.id == "CTO" && runner.turns[0].instructions.contains("também marcou Dev e Mano Deyvin"))
      #expect(runner.turns.filter { $0.agent.id == "Dev" }.map(\.text) == ["o 200A"] && runner.turns.filter { $0.agent.id == "Mano" }.map(\.text) == ["o item 5"])
    }

    @Test("Marcado junto com o CTO sem estar na lista dele: não recebe o pedido inteiro, e depois do sim recebe só a parte dele")
    func leadHoldsStranger() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let (model, runner, worker, _, project) = atWork(room)
      model.save(ProjectBot(id: "Mano", name: "Mano Deyvin", job: .developer, passesTo: ["CTO"]), in: project.id, entry: nil)
      runner.script = ["CTO": ["@Dev: a\n@Mano Deyvin: o item 5", "Certo.", "Certo."], "Dev": ["Feito a."], "Mano": ["Feito o item 5.", "De novo."]]
      model.send("@CTO @Dev @Mano Deyvin dividam", in: project.id); await worker.finish(project.id)
      #expect(!runner.turns.contains { $0.agent.id == "Mano" } && runner.turns.filter { $0.agent.id == "Dev" }.map(\.text) == ["a"])
      let offer = try #require(model.offers[project.id]?.first)
      model.answer(offer, include: true, in: project.id); await worker.finish(project.id)
      #expect(runner.turns.filter { $0.agent.id == "Mano" }.map(\.text) == ["o item 5"])
    }

    @Test("Pedido do iPhone para quem está ocupado aparece na fila do Mac com o motivo, e sai dela quando começa")
    func phoneWaitsInSight() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let (model, runner, worker, _, project) = twoDevs(room)
      runner.script = ["Dev": ["Feito.", "Feito o outro."]]
      var seen = false, left = false
      runner.acts = { turn in
        if turn.text == "@Dev arruma" {
          #expect(model.send("@Dev e o outro", fromPhone: project.id, model: nil, line: "p1"))
          seen = await until { model.waiting[project.id]?.map(\.id) == ["Dev"] && model.waiting[project.id]?.first?.reason == .busy }
        } else { left = await until { model.waiting[project.id] == nil } }
      }
      model.send("@Dev arruma", in: project.id); await worker.finish(project.id)
      #expect(seen && left && runner.turns.map(\.text) == ["@Dev arruma", "@Dev e o outro"] && model.waiting.isEmpty)
    }

    @Test("O painel sabe quem faz o quê: a tarefa, cada passo de verdade, para quem passou, e fica vazio no fim")
    func livePanel() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let (model, runner, worker, _, project) = twoDevs(room)
      runner.script = ["CTO": ["@Dev: o 200A\n@Mano Deyvin: o item 5", "Certo.", "Certo."], "Dev": ["@CTO: pronto"], "Mano": ["Pronto."]]
      runner.steps = [.model(ModelRef(provider: .claudeCode, model: "opus")), .model(ModelRef(provider: .claudeCode, model: "claude-opus-5-6")), .switched(to: ModelRef(provider: .codex, model: "gpt-6.2-sol"), .usageLimit), .gesture(.files), .step(WorkStep(id: "1", kind: .read, targets: ["A.swift"])), .stepEnded("1", failed: false), .step(WorkStep(id: "2", kind: .edit, targets: ["B.swift"]))]
      var tasks: Set<String> = [], steps: [WorkStep] = [], handed = false, named = "", cause: FailureCause?
      runner.acts = { turn in
        guard turn.agent.id != "CTO" else { return }
        tasks.formUnion((model.live.rows[project.id] ?? []).filter { $0.done == nil }.map(\.task))
        if turn.agent.id == "Dev" { let row = model.live.rows[project.id]?.first { $0.id == "Dev" }; named = LiveWork.name(row?.model); cause = row?.swap?.cause }
        if turn.agent.id == "Dev" { steps = model.live.rows[project.id]?.first { $0.id == "Dev" }?.steps ?? [] }
        if turn.agent.id == "Mano" { handed = await until { model.live.rows[project.id]?.first { $0.id == "Dev" }?.done == [.bot("CTO")] } }
      }
      model.send("@CTO divida", in: project.id); await worker.finish(project.id)
      #expect(tasks.contains("o 200A") && handed)
      #expect(named == "GPT-6.2 Sol" && cause == .usageLimit)
      #expect(steps.map(\.id) == ["1", "2"] && steps.map(\.state) == [.done, .going])
      #expect(model.live.rows[project.id]?.contains { $0.done == nil } != true)
      #expect(await until(8) { model.live.rows.isEmpty })
      // Parar tira da tela na hora, sem comemorar.
      runner.acts = { _ in model.stop(project.id); try await Task.sleep(for: .seconds(20)) }
      model.send("@Mano Deyvin mais uma", in: project.id)
      #expect(model.live.rows[project.id]?.map(\.task) == ["mais uma"])
      await worker.finish(project.id)
      #expect(model.live.rows.isEmpty)
    }

    @Test("Quem termina entrega já: o CTO recebe do Dev com o Mano Deyvin ainda trabalhando")
    func deliversAlone() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let (model, runner, worker, _, project) = twoDevs(room)
      runner.script = ["CTO": ["@Dev: a\n@Mano Deyvin: b", "@QA: teste a", "Tudo certo."], "Dev": ["@CTO: a pronta"], "Mano": ["@CTO: b pronta"], "QA": ["Passou."]]
      var early = false
      runner.acts = { turn in
        if turn.agent.id == "Dev" { try GitDesk(try #require(turn.desk)).write("a-dev.txt", "x\n") }
        guard turn.agent.id == "Mano" else { return }
        early = await until { runner.turns.contains { $0.agent.id == "QA" } }
        #expect(room.read("a-dev.txt") == "x\n")
        try GitDesk(try #require(turn.desk)).write("b-mano.txt", "x\n")
      }
      model.send("@CTO vai", in: project.id); await worker.finish(project.id)
      #expect(early && room.read("b-mano.txt") == "x\n" && runner.turns.filter { $0.agent.id == "CTO" }.count == 3 && model.writing.isEmpty)
    }

    @Test("Quem revisa espera a pasta ficar livre e a fila diz por quê; quem coordena não espera")
    func reviewerWaits() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let (model, runner, worker, _, project) = twoDevs(room)
      runner.script = ["Dev": ["Feito."], "Revisor": ["Aprovado."], "CTO": ["Oi."]]
      var waited: [ProjectsViewModel.Waiting]?, desk: String?
      runner.acts = { turn in
        if turn.agent.id == "CTO" { desk = turn.desk }
        guard turn.agent.id == "Dev" else { return }
        #expect(turn.desk == nil)
        try room.write("meio.txt", "pela metade\n")
        model.send("@Revisor abra o PR", in: project.id); model.send("@CTO e aí?", in: project.id)
        _ = await until { model.messages(project.id).contains { $0.author == .bot("CTO") } }
        waited = model.waiting[project.id]
      }
      model.send("@Dev arruma", in: project.id); await worker.finish(project.id)
      #expect(waited == [.init(id: "Revisor", author: .bot("Revisor"), reason: .folder, task: "abra o PR")] && desk != nil)
      #expect(runner.turns.map(\.agent.id) == ["Dev", "CTO", "Revisor"] && runner.turns.last?.desk == nil && model.waiting.isEmpty && room.read("meio.txt") == "pela metade\n")
    }

    @Test("Colega fora da lista: o app pergunta à pessoa, e o sim inclui e passa a tarefa")
    func offers() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let (model, runner, worker, _, project) = atWork(room)
      model.save(ProjectBot(id: "Mano", name: "Mano Deyvin", job: .developer, passesTo: ["CTO"]), in: project.id, entry: nil)
      runner.script = ["CTO": ["@Mano Deyvin: o item 5"], "Mano": ["Feito o item 5."]]
      model.send("@CTO divida", in: project.id); await worker.finish(project.id)
      let offer = try #require(model.offers[project.id]?.first)
      #expect(runner.turns.map(\.agent.id) == ["CTO"] && offer.to == "Mano" && offer.text == "o item 5")
      model.answer(offer, include: true, in: project.id); await worker.finish(project.id)
      #expect(runner.turns.map(\.agent.id) == ["CTO", "Mano"] && model.offers.isEmpty)
      #expect(model.project(project.id)?.bots.first { $0.id == "CTO" }?.passesTo?.contains("Mano") == true)
    }

    @Test("Dois mudam o mesmo lugar: o primeiro entra, o outro fica guardado no Git e quem recebe sabe; nada se perde")
    func samePlace() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let (model, runner, worker, _, project) = twoDevs(room)
      runner.script = ["CTO": ["@Dev: a\n@Mano Deyvin: b", "Ok.", "Ok."], "Dev": ["@CTO: a"], "Mano": ["@CTO: b"]]
      runner.acts = { turn in
        guard let desk = turn.desk, turn.agent.id != "CTO" else { return }
        if turn.agent.id == "Mano" { _ = await until { room.read("a.txt")?.hasPrefix("DEV") == true } }
        try GitDesk(desk).write("a.txt", (turn.agent.id == "Dev" ? "DEV" : "MANO") + "\ndois\ntrês\nquatro\ncinco\nseis\n")
      }
      model.send("@CTO vai", in: project.id); await worker.finish(project.id)
      #expect(room.read("a.txt")?.hasPrefix("DEV") == true)
      let told = try #require(runner.turns.last { $0.agent.id == "CTO" }?.text)
      #expect(told.contains("NÃO entrou") && told.contains("a.txt") && model.messages(project.id).contains { $0.kind == .failed && $0.text.contains("guardado no Git") })
    }

    @Test("Tarefas para quem está ocupado chegam juntas, numa vez só, e a dúvida de um colega vai antes delas")
    func gathers() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let (model, runner, worker, _, project) = twoDevs(room)
      runner.script = ["CTO": ["@Dev: a\n@Mano Deyvin: b\n@QA: c", "Pensando.", "Resposta.", "Fim."], "Dev": ["@CTO: a pronta"], "QA": ["@CTO: c pronta"], "Mano": ["@CTO? qual nome?", "@CTO: b pronta"]]
      runner.acts = { turn in
        @MainActor func passed(_ id: String) -> Bool { model.messages(project.id).contains { $0.author == .bot(id) && $0.kind == .passed(to: .bot("CTO")) } }
        if turn.text == "@CTO oi" { _ = await until(10) { passed("Dev") && passed("QA") && model.messages(project.id).contains { $0.kind == .asked(to: .bot("CTO")) } } }
        if turn.agent.id == "Mano", turn.text == "b" { model.send("@CTO oi", in: project.id); _ = await until { runner.turns.filter { $0.agent.id == "CTO" }.count >= 2 } }
        if turn.agent.id != "CTO", turn.agent.id != "Mano" { _ = await until { runner.turns.filter { $0.agent.id == "CTO" }.count >= 2 } }
      }
      model.send("@CTO vai", in: project.id); await worker.finish(project.id)
      let boss = runner.turns.filter { $0.agent.id == "CTO" }
      #expect(boss.count >= 4 && boss[1].text == "@CTO oi" && boss[2].instructions.contains("pergunta de Mano Deyvin"))
      #expect(boss[3].text.contains("De Dev: a pronta") && boss[3].text.contains("De QA: c pronta"))
    }

    @Test("Parar tudo com três em andamento: nada se perde, ninguém recomeça e o próximo pedido funciona")
    func stopsAll() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let (model, runner, worker, _, project) = twoDevs(room)
      runner.script = ["CTO": ["@Dev: a\n@Mano Deyvin: b\n@QA: c"], "Dev": ["Voltei."]]
      runner.acts = { turn in
        guard let desk = turn.desk else { return }
        try GitDesk(desk).write(turn.agent.id + ".txt", "x\n")
        try await Task.sleep(for: .seconds(20))
      }
      model.send("@CTO vai", in: project.id)
      #expect(await until { (try? FileManager.default.subpathsOfDirectory(atPath: room.home.appendingPathComponent("mesas").path).filter { $0.hasSuffix("QA.txt") || $0.hasSuffix("Dev.txt") || $0.hasSuffix("Mano.txt") }.count) == 3 })
      model.stop(project.id); await worker.finish(project.id)
      #expect(room.read("Dev.txt") == "x\n" && room.read("Mano.txt") == "x\n" && room.read("QA.txt") == "x\n")
      #expect(runner.turns.count == 4 && model.writing.isEmpty && model.lanes.isEmpty && model.waiting.isEmpty)
      runner.acts = nil
      model.send("@Dev e agora?", in: project.id); await worker.finish(project.id)
      #expect(model.messages(project.id).last?.text == "Voltei.")
    }

    @Test("Pedido do iPhone com a equipe trabalhando: responde já, e parar esse pedido não para os outros")
    func phoneJoins() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let (model, runner, worker, _, project) = twoDevs(room)
      runner.script = ["Dev": ["Feito."], "CTO": ["Do iPhone, ok."]]
      var early = false, over = false
      runner.acts = { turn in
        if turn.agent.id == "QA" { try await Task.sleep(for: .seconds(20)) }
        guard turn.agent.id == "Dev" else { return }
        #expect(model.send("@CTO oi", fromPhone: project.id, model: nil, line: "p1") && worker.isWorking(on: "p1", in: project.id))
        early = await until { model.messages(project.id).contains { $0.author == .bot("CTO") && $0.questionID == "p1" } && !worker.isWorking(on: "p1", in: project.id) }
        #expect(model.send("@QA teste", fromPhone: project.id, model: nil, line: "p2"))
        _ = await until { runner.turns.contains { $0.agent.id == "QA" } }
        worker.drop("p2", in: project.id)
        over = await until { !worker.isWorking(on: "p2", in: project.id) }
      }
      model.send("@Dev arruma", in: project.id); await worker.finish(project.id)
      #expect(early && over && model.messages(project.id).last?.text == "Feito.")
    }

    @Test("Tarefa nova depois de uma aprovação não conta como mais uma correção")
    func newTask() async throws {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = reviewers(model)
      runner.script = ["QA": Array(repeating: "@CTO: passou", count: 9), "CTO": (1...5).map { "@Dev: Tarefa nova: item \($0)" } + ["Acabou."], "Dev": Array(repeating: "@QA: pronto", count: 9)]
      model.send("@QA teste", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.filter { $0.agent.id == "Dev" }.count == 5 && model.messages(project.id).last?.text == "Acabou.")
    }

    @Test("G33.238 desfazer tira só o que a tarefa mudou, refaz, e para quando a pessoa mexeu no mesmo lugar")
    func undoes() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let (model, runner, worker, ledger, project) = atWork(room)
      runner.script = ["Dev": ["Feito."]]
      runner.acts = { turn in
        #expect(turn.desk == nil)
        try room.write("a.txt", "UM\ndois\ntrês\nquatro\ncinco\nseis\n"); try room.write("novo.txt", "n\n")
        try FileManager.default.removeItem(at: room.folder.appendingPathComponent("b.txt"))
      }
      model.send("@Dev muda", in: project.id); await worker.finish(project.id)
      // Depois a pessoa muda outra linha, e o app fecha e abre.
      try room.write("a.txt", "UM\ndois\ntrês\nquatro\ncinco\nSEIS\n")
      let again = WorkLedger(url: room.home.appendingPathComponent("tasks.json")), id = try #require(ledger.latest(in: project.id)).id
      #expect(try await again.toggle(id) == .done)
      #expect(room.read("a.txt") == "um\ndois\ntrês\nquatro\ncinco\nSEIS\n" && room.read("novo.txt") == nil && room.read("b.txt") == "b\n")
      #expect(try await again.toggle(id) == .done)
      #expect(room.read("a.txt") == "UM\ndois\ntrês\nquatro\ncinco\nSEIS\n" && room.read("novo.txt") == "n\n" && room.read("b.txt") == nil && again.task(id)?.undone == nil)
      try room.write("a.txt", "da pessoa\ndois\ntrês\nquatro\ncinco\nSEIS\n")
      #expect(try await again.toggle(id) == .clash(["a.txt"]))
      #expect(room.read("a.txt")?.hasPrefix("da pessoa") == true && room.read("novo.txt") == "n\n")
    }

    @Test("G33.242 explicar: outra IA lê o que mudou, a resposta fica na tarefa e o uso entra no projeto")
    func explains() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let (model, runner, worker, ledger, project) = atWork(room)
      var dev = project.bots.first { $0.name == "Dev" }!; dev.model = ModelRef(provider: .claudeCode, model: "opus", account: nil); model.save(dev, in: project.id, entry: nil)
      runner.script = ["Dev": ["Rodei os testes: 3 passaram."], "ada": ["**O que mudou** a tela."]]
      runner.acts = { if $0.agent.id == "Dev" { try room.write("novo.txt", "senha nova\n") } }
      model.send("@Dev muda", in: project.id); await worker.finish(project.id)
      let id = try #require(ledger.latest(in: project.id)).id
      runner.steps = [.used(GroupUse(model: ModelRef(provider: .codex, model: "gpt", account: nil)))]
      try await worker.explain(id)
      let turn = try #require(runner.turns.last)
      #expect(turn.agent.role == .ada && turn.avoids == .claudeCode && turn.text.contains("+senha nova") && turn.text.contains("3 passaram") && turn.instructions.contains("Maior risco"))
      #expect(ledger.task(id)?.explained == "**O que mudou** a tela." && ledger.task(id)?.sameMaker == false && model.project(project.id)?.history.first?.bot == "ada")
      runner.script = [:]
      await #expect(throws: (any Error).self) { try await worker.explain(id) }
      #expect(ledger.task(id)?.explained == "**O que mudou** a tela.")
    }

    @Test("G33.239 três comentários em dois arquivos chegam juntos, cada um a quem mexeu")
    func comments() {
      var task = TeamTask(project: "p", group: "p", title: "login", began: .now, folder: "/", before: "a", after: "b", steps: [.init(bot: "1", files: ["a.swift", "b.swift"]), .init(bot: "2", files: ["b.swift"])])
      #expect(WorkLedger.request(task, names: [:], fallback: nil) == nil)
      task.comments = [.init(file: "b.swift", line: 9, quote: " let x", text: "nome ruim"), .init(file: "a.swift", line: 30, quote: "}", text: "sobra"), .init(file: "a.swift", line: 2, removed: true, quote: "import B", text: "por que saiu?")]
      let text = WorkLedger.request(task, names: ["1": "Dev", "2": "Designer"], fallback: nil) ?? ""
      #expect(text.hasPrefix("@Designer @Dev "))
      let dev = text.range(of: "Dev:\n")!, designer = text.range(of: "Designer:\n")!
      #expect(designer.lowerBound < dev.lowerBound && text[designer.upperBound..<dev.lowerBound].contains("b.swift:9") && text[dev.upperBound...].contains("a.swift:2") && text[dev.upperBound...].contains("a.swift:30"))
      #expect(GroupMention.called(in: text, among: ["Dev", "Designer", "QA"]).count == 2)
    }

    @Test("G33.194 o caminho escolhido no bot vale sobre a ordem da sprint, e um revisor próprio entra no meio")
    func chosenPath() {
      let (model, _, _, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = team(model) { bots in
        var reviewer = ProjectBot(id: "Olho", name: "Olho"); reviewer.role = "Revisão de código"; reviewer.passesTo = ["QA", "Dev"]; reviewer.differsFrom = "Dev"
        bots.append(reviewer)
        for at in bots.indices where bots[at].name == "Dev" { bots[at].passesTo = ["Olho"] }
      }
      func bot(_ name: String) -> ProjectBot { project.bots.first { $0.name == name }! }
      #expect(project.receivers(of: bot("Dev")).map(\.name) == ["Olho"])
      #expect(GroupWorker.sprint(bot("Dev"), in: project).contains("vale sobre a ordem acima: Olho."))
      let review = GroupWorker.sprint(bot("Olho"), in: project)
      #expect(review.contains("passe adiante") && review.contains("Dev, QA"))
      #expect(project.rival(of: bot("Olho"))?.name == "Dev")
      #expect(!GroupWorker.sprint(bot("QA"), in: project).contains("vale sobre a ordem acima"))
    }

    @Test("G33.170 na sprint, a tarefa só anda pela função: o Dev não manda no PO nem no CTO")
    func flow() {
      let (model, _, _, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      var project = team(model)
      func to(_ name: String) -> Set<String> { Set(project.receivers(of: project.bots.first { $0.id == name }!).map(\.id)) }
      #expect(to("PO") == ["CTO"] && to("CTO") == ["Designer", "Dev", "Revisor", "PO"] && to("Designer") == ["Dev"] && to("Dev") == ["QA", "Revisor"] && to("QA") == ["Designer", "Dev", "Revisor", "CTO"] && to("Revisor") == ["CTO"])
      #expect(project.rival(of: project.bots.first { $0.id == "QA" }!)?.id == "Dev")
      // Função própria entra no projeto sem virar parte da sprint, e a escolha da pessoa vale sobre a da função.
      project.bots.append(ProjectBot(id: "adv", name: "Advogada", role: "Direito digital"))
      #expect(to("Dev") == ["QA", "Revisor", "adv"] && to("adv").count == 6)
      project.bots[project.bots.firstIndex { $0.id == "Dev" }!].passesTo = []
      #expect(to("Dev").isEmpty)
      project.bots[project.bots.firstIndex { $0.id == "Dev" }!].passesTo = [ProjectBot.anyone]
      #expect(to("Dev").count == 6)
      // Trocar a função de quem testa desfaz a sprint: volta a valer qualquer colega.
      project.bots[project.bots.firstIndex { $0.id == "QA" }!].role = "Revisora"
      #expect(!project.sprints && to("PO").count == 6)
    }

    @Test("G33.171 projeto salvo antes das regras abre igual")
    func oldProject() throws {
      let old = #"{"id":"a","name":"CTO","job":"architecture","look":{"trait":"cap","paint":"blue"},"brief":"","access":"askAlways"}"#
      let bot = try JSONDecoder().decode(ProjectBot.self, from: Data(old.utf8))
      #expect(bot.duty == .architecture && bot.title(false) == "Arquitetura" && bot.passesTo == nil && bot.asksFirst == nil)
    }

    @Test("G33.172 pergunta volta para quem perguntou, com a tarefa, e não muda de dono")
    func question() async {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = team(model)
      runner.script = ["Dev": ["@CTO? posso usar SwiftData?\n@QA: teste", "@QA: pronto"], "CTO": ["Pode.\n@Designer: faça a tela"], "QA": ["Passou."]]
      model.send("@Dev faça o login", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.map(\.agent.id) == ["Dev", "CTO", "Dev", "QA"])
      #expect(runner.turns[1].instructions.contains("Isto é uma pergunta de Dev"))
      #expect(runner.turns[2].text.contains("Pode.") && runner.turns[2].text.contains("faça o login"))
      #expect(model.messages(project.id).contains { $0.kind == .asked(to: .bot("CTO")) })
    }

    @Test("G33.173 tarefa fora da regra vira pergunta; perguntas têm teto")
    func blocked() async {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = team(model)
      runner.script = ["Dev": Array(repeating: "@PO: faça você", count: 40), "PO": Array(repeating: "É sua.", count: 40)]
      model.send("@Dev faça o login", in: project.id); await worker.finish(project.id)
      let messages = model.messages(project.id)
      #expect(!messages.contains { if case .passed = $0.kind { true } else { false } })
      #expect(messages.filter { $0.kind == .asked(to: .bot("PO")) }.count == GroupWorker.maxQuestions && messages.last?.kind == .failed)
    }

    @Test("G33.174 quem espera o ok só passa a tarefa depois do cartão")
    func waitsForMe() async {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = team(model) { $0[$0.firstIndex { $0.id == "Dev" }!].asksFirst = true }
      runner.script = ["Dev": ["@QA: teste", "@QA: teste"], "QA": ["Passou."]]
      runner.allows = false
      model.send("@Dev vai", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.map(\.agent.id) == ["Dev"] && runner.confirmed.map(\.target) == ["QA"] && model.messages(project.id).last?.kind == .failed)
      runner.allows = true
      model.send("@Dev vai", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.map(\.agent.id) == ["Dev", "Dev", "QA"])
      #expect(model.states["Dev"] == .free)
    }

    @Test("G33.175 PR novo: a Ada revisa com outra IA e o CTO recebe tudo de uma vez")
    func adaReviews() async {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = team(model) {
        $0[$0.firstIndex { $0.id == "Dev" }!].model = ModelRef(provider: .claudeCode, model: "opus", account: nil)
        $0.removeAll { $0.job == .review }
      }
      let pr = "https://github.com/dono/app/pull/12"
      runner.script = ["Dev": ["Abri \(pr)\n@QA: teste"], "QA": ["@CTO: passou"], "ada": ["Falta um teste em Login.swift:10."], "CTO": ["Vale. O PR \(pr) espera o teste."]]
      model.send("@Dev abra o PR", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.map(\.agent.id) == ["Dev", "QA", "ada", "CTO"])
      #expect(runner.turns[1].avoids == .claudeCode && runner.turns[2].avoids == .claudeCode && runner.turns[3].avoids == nil)
      #expect(runner.turns[2].agent.role == .ada && runner.turns[2].text.contains("number 12"))
      #expect(runner.turns[3].text.contains("passou") && runner.turns[3].text.contains("Login.swift:10"))
      // Falar de um PR que já estava na conversa não chama outra revisão.
      runner.script = ["CTO": ["O PR \(pr) está bom."]]
      model.send("@CTO e o PR?", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.last?.agent.id == "CTO")
    }

    @Test("G33.176 o mesmo fabricante não conta como outra IA")
    func makers() {
      #expect(ProviderID.codex.sameMaker(as: .openAI) && ProviderID.antigravity.sameMaker(as: .gemini) && !ProviderID.codex.sameMaker(as: .claudeCode))
      #expect(PullRequestLink.all(in: "veja https://github.com/a/b/pull/7/files e http://x.com/a/b/pull/8").map(\.number) == [7])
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

    @Test("G33.211 no meio do trabalho o bot fala no grupo, marca a pessoa e ela responde a quem marcou")
    func talks() async {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = project(model)
      var rung: [String] = []
      model.onCall = { rung.append($1 + ": " + $0.text) }
      runner.script = ["dev": ["Parei no login.", "Vou de Apple."], "qa": ["Entendi."]]
      runner.steps = [.told(.group("Vou mexer no login.")), .told(.colleague("QA", "o botão mudou de lugar")), .told(.user("Apple ou Google?")), .told(.privately("A chave venceu.")), .told(.note("Feito: tela"))]
      model.send("@Dev Bot faça o login", in: project.id); await worker.finish(project.id)
      let messages = model.messages(project.id)
      #expect(messages.map(\.calls) == [nil, nil, .bot("qa"), .you, nil])
      #expect(rung == [project.id + ": Apple ou Google?", "bot/dev: A chave venceu."])
      #expect(Set(model.calls.map(\.group)) == [project.id, "bot/dev"])
      #expect(runner.turns[0].colleagues == ["QA"] && runner.turns[0].instructions.contains("team_message"))
      #expect(model.project(project.id)?.notes?["dev"]?.text == "Feito: tela")
      // O colega falou depois, mas a resposta sem @ é de quem marcou.
      model.receive(GroupMessage(author: .bot("qa"), text: "ok", date: .now), in: project.id)
      runner.steps = []
      model.send("Apple", in: project.id); await worker.finish(project.id)
      #expect(runner.turns.last?.agent.id == "dev" && runner.turns.last?.instructions.contains("Feito: tela") == true)
      #expect(model.calls.map(\.group) == ["bot/dev"])
      // Em particular ele sabe do que se tratava, e não há colega para marcar.
      runner.script["dev"] = ["Troco agora."]
      model.send("troque", in: "bot/dev"); await worker.finish("bot/dev")
      #expect(runner.turns.last?.instructions.contains("Usuário: Apple") == true && runner.turns.last?.colleagues == [] && model.calls.isEmpty)
      model.clear(project.id)
      #expect(model.project(project.id)?.notes == nil)
    }

    @Test("G33.212 as ferramentas da equipe entregam a quem existe, têm teto e guardam o bilhete")
    func teamTools() async {
      final class Heard { var words: [TeamWord] = [] }
      let heard = Heard(), agent = AgentRef(role: .bot, id: "dev", project: "p")
      let tools = TeamTools(base: nil, colleagues: ["QA"], canGoPrivate: true) { heard.words.append($0) }
      func say(_ to: String, _ text: String) async -> Bool? { await tools.executor.execute("team_message", arguments: ["to": .string(to), "text": .string(text)], agent: agent, userText: "").confirmed }
      #expect(await say("@qa", "vi") == true); #expect(await say("Usuário", "e aí?") == true); #expect(await say("particular", "só nós") == true)
      #expect(await say("Fulano", "oi") == false); #expect(await say("grupo", " ") == false)
      #expect(heard.words == [.colleague("QA", "vi"), .user("e aí?"), .privately("só nós")])
      for _ in 3..<TeamTools.maxWords { #expect(await say("grupo", "x") == true) }
      #expect(await say("grupo", "x") == false)
      #expect(await tools.workNote() == nil)
      _ = await tools.executor.execute("work_note", arguments: ["done": .string("a.swift"), "next": .string("testar"), "decisions": .string("")], agent: agent, userText: "")
      #expect(await tools.workNote() == "Feito: a.swift\nFalta: testar")
      let alone = TeamTools(base: nil, colleagues: []) { _ in }
      #expect(alone.own.map(\.name) == ["work_note"])
    }

    @Test("G33.109 só a linha @Nome: pedido passa trabalho")
    func handoffLines() {
      let result = GroupHandoff.split("O @QA viu isso.\n**@qa: teste o botão**\n@Outro: x\n@QA obrigado", colleagues: ["QA"])
      #expect(result.said == "O @QA viu isso.\n@Outro: x\n@QA obrigado")
      #expect(result.passes.map(\.request) == ["teste o botão"])
    }

    @Test("G33.110 bot de projeto não ganha permissão para sempre; voltar para Só perguntar tira a que havia")
    func access() async {
      #expect(EnginePermissionCard.choices(for: .write) == [.once, .always, .deny])
      let gate = ActionGate(policy: SimpleActionPolicy(), state: GateState(levels: [:], standingGrants: ["dev|shell"], completedKeys: []), now: { .now })
      await gate.setLevel(.allowed, for: "dev"); await gate.setLevel(.askAlways, for: "dev")
      #expect(await gate.snapshot().standingGrants.isEmpty)
    }

    @Test("200B — GroupWorker registra origem efetiva e classificação sem inferir pelo modelo atual")
    func groupReplyOriginAndPrivacy() async throws {
      let (model, runner, worker, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      var project = project(model)
      let codex = ModelRef(provider: .codex, model: "gpt-5", account: nil)
      let ollama = ModelRef(provider: .ollama, model: "llama3", account: nil)
      project.bots[0].model = codex
      model.save(project)

      // 1. Resposta comum com origem externa comprovada libera Ouvir e mantém questionID.
      runner.script = ["dev": ["Status público pronto."]]
      runner.steps = [.used(GroupUse(model: codex))]
      #expect(model.send("@Dev Bot status", in: project.id))
      await worker.finish(project.id)
      let q1 = try #require(model.messages(project.id).first { $0.author == .you })
      let r1 = try #require(model.messages(project.id).last { $0.author == .bot("dev") })
      #expect(r1.questionID == q1.id && r1.by == TurnRunner.name(codex) && r1.stays == false)
      #expect(GroupConversation.reader(for: r1, in: project.id, model: model) == .sig)

      // 2. Sem modelo efetivo reportado, não confia no modelo atual (Codex).
      runner.script = ["dev": ["Sem modelo informado."]]
      runner.steps = []
      #expect(model.send("@Dev Bot sem modelo", in: project.id))
      await worker.finish(project.id)
      let r2 = try #require(model.messages(project.id).last { $0.author == .bot("dev") })
      #expect(r2.by == nil && r2.stays == nil)
      #expect(GroupConversation.reader(for: r2, in: project.id, model: model) == nil)

      // 3. Resposta com IA privada fica marcada com stays = true e bloqueada mesmo após trocar para Codex.
      var dev = project.bots[0]; dev.model = ollama; model.save(dev, in: project.id, entry: nil)
      runner.script = ["dev": ["Resposta local no Ollama."]]
      runner.steps = [.used(GroupUse(model: ollama))]
      #expect(model.send("@Dev Bot privado", in: project.id))
      await worker.finish(project.id)
      let r3 = try #require(model.messages(project.id).last { $0.author == .bot("dev") })
      #expect(r3.by == TurnRunner.name(ollama) && r3.stays == true)
      dev.model = codex; model.save(dev, in: project.id, entry: nil)
      #expect(GroupConversation.reader(for: r3, in: project.id, model: model) == nil)

      // 4. Depois de uma mensagem stays = true no histórico, resposta seguinte com Codex também fica local.
      runner.script = ["dev": ["Seguimento após privado."]]
      runner.steps = [.used(GroupUse(model: codex))]
      #expect(model.send("@Dev Bot continue", in: project.id))
      await worker.finish(project.id)
      let r4 = try #require(model.messages(project.id).last { $0.author == .bot("dev") })
      #expect(r4.by == TurnRunner.name(codex) && r4.stays == true)
      #expect(GroupConversation.reader(for: r4, in: project.id, model: model) == nil)
    }
  }
}
