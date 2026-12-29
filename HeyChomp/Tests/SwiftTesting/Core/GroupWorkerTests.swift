import Foundation
import Testing

/// Responde pelo roteiro de cada um e guarda o que recebeu.
@MainActor private final class ScriptedGroup: GroupTurnRunning {
  var script: [String: [String]] = [:]
  var steps: [GroupStep] = []
  var hangs = false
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

    /// Uma equipe de app com ids iguais aos nomes.
    private func team(_ model: ProjectsViewModel, _ edit: (inout [ProjectBot]) -> Void = { _ in }) -> Project {
      var bots = ProjectTemplate.app.bots(false, access: .readAllowed)
      for at in bots.indices { bots[at].id = bots[at].name }
      edit(&bots)
      let project = Project(name: "App", folder: "/tmp/x", bots: bots)
      model.save(project)
      return project
    }

    @Test("G33.194 o caminho escolhido no bot vale sobre a ordem da sprint, e um revisor próprio entra no meio")
    func chosenPath() {
      let (model, _, _, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      let project = team(model) { bots in
        var reviewer = ProjectBot(id: "Revisor", name: "Revisor"); reviewer.role = "Revisão de código"; reviewer.passesTo = ["QA", "Dev"]; reviewer.differsFrom = "Dev"
        bots.append(reviewer)
        for at in bots.indices where bots[at].name == "Dev" { bots[at].passesTo = ["Revisor"] }
      }
      func bot(_ name: String) -> ProjectBot { project.bots.first { $0.name == name }! }
      #expect(project.receivers(of: bot("Dev")).map(\.name) == ["Revisor"])
      #expect(GroupWorker.sprint(bot("Dev"), in: project).contains("vale sobre a ordem acima: Revisor."))
      let review = GroupWorker.sprint(bot("Revisor"), in: project)
      #expect(review.contains("passe adiante") && review.contains("Dev, QA"))
      #expect(project.rival(of: bot("Revisor"))?.name == "Dev")
      #expect(!GroupWorker.sprint(bot("QA"), in: project).contains("vale sobre a ordem acima"))
    }

    @Test("G33.170 na sprint, a tarefa só anda pela função: o Dev não manda no PO nem no CTO")
    func flow() {
      let (model, _, _, url) = room(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      var project = team(model)
      func to(_ name: String) -> Set<String> { Set(project.receivers(of: project.bots.first { $0.id == name }!).map(\.id)) }
      #expect(to("PO") == ["CTO"] && to("CTO") == ["Designer", "Dev", "PO"] && to("Designer") == ["Dev"] && to("Dev") == ["QA"] && to("QA") == ["Dev", "CTO"])
      #expect(project.rival(of: project.bots.first { $0.id == "QA" }!)?.id == "Dev")
      // Função própria entra no projeto sem virar parte da sprint, e a escolha da pessoa vale sobre a da função.
      project.bots.append(ProjectBot(id: "adv", name: "Advogada", role: "Direito digital"))
      #expect(to("Dev") == ["QA", "adv"] && to("adv").count == 5)
      project.bots[project.bots.firstIndex { $0.id == "Dev" }!].passesTo = []
      #expect(to("Dev").isEmpty)
      project.bots[project.bots.firstIndex { $0.id == "Dev" }!].passesTo = [ProjectBot.anyone]
      #expect(to("Dev").count == 5)
      // Trocar a função de quem testa desfaz a sprint: volta a valer qualquer colega.
      project.bots[project.bots.firstIndex { $0.id == "QA" }!].role = "Revisora"
      #expect(!project.sprints && to("PO").count == 5)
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
      runner.script = ["Dev": Array(repeating: "@PO: faça você", count: 9), "PO": Array(repeating: "É sua.", count: 9)]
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
      let project = team(model) { $0[$0.firstIndex { $0.id == "Dev" }!].model = ModelRef(provider: .claudeCode, model: "opus", account: nil) }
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
      for _ in 0..<3 { #expect(await say("grupo", "x") == true) }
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
      #expect(EnginePermissionCard.choices(for: .write, bot: true) == [.once, .deny])
      let gate = ActionGate(policy: SimpleActionPolicy(), state: GateState(levels: [:], standingGrants: ["dev|shell"], completedKeys: []), now: { .now })
      await gate.setLevel(.allowed, for: "dev"); await gate.setLevel(.askAlways, for: "dev")
      #expect(await gate.snapshot().standingGrants.isEmpty)
    }
  }
}
