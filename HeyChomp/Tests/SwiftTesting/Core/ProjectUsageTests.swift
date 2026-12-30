import Foundation
import Testing

@MainActor private final class MeasuredGroup: GroupTurnRunning {
  func confirm(_ request: ActionRequest) async -> Bool { true }
  var use = GroupUse()
  private(set) var turns = 0
  func groupTurn(_ turn: GroupTurn, watch: @escaping @MainActor (GroupStep) -> Void) async throws -> String {
    turns += 1
    watch(.used(use))
    return "Pronto."
  }
}

private func json(_ text: String) -> AgentJSON { try! JSONDecoder().decode(AgentJSON.self, from: Data(text.utf8)) }
private let haiku = ModelRef(provider: .claudeCode, model: "haiku", account: nil)

extension LogicTests {
  @Suite(.tags(.engine)) @MainActor struct ProjectUsageTests {
    @Test("G33.127 consumo do Claude Code: soma os modelos, conta o cache e guarda o valor")
    func claude() throws {
      let packet = json(#"{"type":"result","total_cost_usd":0.0058,"modelUsage":{"claude-haiku-5-5":{"inputTokens":2,"outputTokens":63,"cacheReadInputTokens":19441,"cacheCreationInputTokens":27839},"claude-sonnet-5-6":{"inputTokens":10,"outputTokens":5}}}"#)
      let spend = try #require(TurnSpend.claude(packet))
      #expect(spend.model == "claude-haiku-5-5" && spend.usd == 0.0058)
      #expect(spend.input == 2 + 19441 + 27839 + 10 && spend.output == 68 && spend.cached == 19441)
      #expect(TurnSpend.claude(json(#"{"type":"result","result":"oi"}"#)) == nil)
    }

    @Test("G33.128 consumo do Codex: o total da conversa vira só o que este turno gastou")
    func codex() {
      let total = json(#"{"inputTokens":300,"cachedInputTokens":100,"outputTokens":40}"#)
      let turn = TurnSpend.codex(total, model: "gpt").since(TurnSpend(model: "gpt", input: 200, cached: 100, output: 30))
      #expect(turn == TurnSpend(model: "gpt", input: 100, cached: 0, output: 10))
    }

    private func room(_ limit: Decimal?) -> (ProjectsViewModel, MeasuredGroup, GroupWorker, Project, URL) {
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("uso-\(UUID())/projects.json")
      let model = ProjectsViewModel(url: url), runner = MeasuredGroup(), worker = GroupWorker(model: model, runner: runner, team: { $0.rawValue })
      model.engine = worker
      model.price = { _, spend in (spend.usd.map { Decimal($0) }, spend.usd.map { Decimal($0) * 5 }) }
      var project = Project(name: "X", bots: [ProjectBot(id: "dev", name: "Dev")]); project.monthlyLimit = limit
      model.save(project)
      return (model, runner, worker, project, url)
    }

    @Test("G33.129 cada pedido fica no histórico do bot, com modelo, tokens e valor, e volta após reabrir")
    func history() async throws {
      let (model, runner, worker, project, url) = room(nil); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      runner.use = GroupUse(model: haiku, spent: [.init(model: haiku, spend: TurnSpend(model: "claude-haiku-5-5", input: 100, output: 20, usd: 2)), .init(model: haiku, spend: TurnSpend(model: "claude-haiku-5-5", input: 50, output: 30, usd: 1))], seconds: 12)
      model.send("Faça o login", in: project.id)
      await worker.finish(project.id)
      let run = try #require(ProjectsViewModel(url: url).project?.history.first)
      #expect(run.bot == "dev" && run.request == "Faça o login" && run.answer == "Pronto." && run.seconds == 12)
      #expect(run.uses == [.init(provider: .claudeCode, model: "claude-haiku-5-5", tokens: 200, read: 150, cached: 0, usd: 3, brl: 15)])
      #expect(model.doing.isEmpty)
      let saved = try #require(model.project)
      #expect(model.usage(saved).brl == 15)
    }

    @Test("G33.130 no limite o bot para e diz por quê; aumentar o limite libera")
    func limit() async throws {
      let (model, runner, worker, project, url) = room(10); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      runner.use = GroupUse(model: haiku, spent: [.init(model: haiku, spend: TurnSpend(input: 1, output: 1, usd: 2))], seconds: 1)
      model.send("um", in: project.id); await worker.finish(project.id)
      model.send("dois", in: project.id); await worker.finish(project.id)
      #expect(runner.turns == 1)
      #expect(model.messages(project.id).last?.kind == .failed && model.messages(project.id).last?.text.contains("limite") == true)
      var raised = try #require(model.project); raised.monthlyLimit = 50; model.save(raised)
      model.send("três", in: project.id); await worker.finish(project.id)
      #expect(runner.turns == 2)
    }

    @Test("G33.131 o mês soma só o próprio mês, e resposta sem preço aparece sem entrar no valor")
    func month() {
      let now = Date(), old = Calendar.current.date(byAdding: .month, value: -2, to: now)!
      let priced = BotRun.Use(provider: .claudeCode, model: "a", tokens: 10, usd: 1, brl: 5), unknown = BotRun.Use(provider: .gemini, model: "b")
      func run(_ date: Date, _ use: BotRun.Use) -> BotRun { BotRun(date: date, bot: "x", request: "", answer: "", seconds: 1, uses: [use]) }
      let usage = ProjectUsage([run(now, priced), run(now, unknown), run(old, priced)], month: now)
      #expect(usage.brl == 5 && usage.answers == 2 && usage.unpriced == 1)
      #expect(usage.lines.map(\.ref.model) == ["a", "b"] && usage.days.last == 5)
    }

    @Test("G33.135 o uso por bot aponta quem gasta mais e por quê, só com números medidos")
    func causes() {
      func run(_ bot: String, _ brl: Decimal, failed: Bool = false) -> BotRun { BotRun(date: .now, bot: bot, request: "", answer: "", seconds: 1, failed: failed, uses: failed ? [] : [.init(provider: .claudeCode, model: "a", tokens: 100, read: 95, usd: brl / 5, brl: brl)]) }
      let runs = [run("dev", 9), run("dev", 3), run("dev", 0, failed: true), run("qa", 2)]
      let whole = ProjectUsage(runs, month: .now), dev = ProjectUsage(runs.filter { $0.bot == "dev" }, month: .now)
      #expect(whole.bots.map(\.id) == ["dev", "qa"] && whole.bots[0].average == 6 && whole.bots[0].failures == 1)
      let causes = UsageText.causes(dev, of: "dev", in: whole, false)
      #expect(causes.count == 3 && causes[0].contains("3×") && causes[1].contains("95%"))
      #expect(UsageText.causes(ProjectUsage([], month: .now), of: "qa", in: whole, false) == ["Nada fora do comum."])
    }

    @Test("G33.138 atualizar dá valor ao que ficou sem preço e não mexe no que já tinha")
    @MainActor func refresh() async throws {
      let file = FileManager.default.temporaryDirectory.appendingPathComponent("ref-\(UUID())/p.json")
      defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
      let model = ProjectsViewModel(url: file)
      var project = Project(name: "P", bots: [])
      let old = BotRun.Use(provider: .claudeCode, model: "a", tokens: 10, read: 8, usd: 1, brl: 5), blank = BotRun.Use(provider: .codex, model: "b", tokens: 100, read: 60, cached: 20)
      project.runs = [BotRun(date: .now, bot: "x", request: "", answer: "", seconds: 1, uses: [old, blank])]
      model.save(project)
      var fetched = 0, seen: TurnSpend?
      model.refreshPrices = { fetched += 1 }
      model.price = { _, spend in seen = spend; return fetched > 0 ? (2, 12) : (nil, nil) }
      await model.refreshUsage()
      let uses = try #require(model.project(project.id)?.runs?.first?.uses)
      #expect(uses[0] == old && uses[1].usd == 2 && uses[1].brl == 12 && seen?.input == 60 && seen?.cached == 20 && seen?.output == 40)
      #expect(fetched == 1 && !model.refreshing && model.refreshedAt != nil)
      #expect(ProjectsViewModel(url: file).project(project.id)?.runs?.first?.brl == 17)
    }

    @Test("G33.144 a causa separa volume de preço do modelo")
    func why() {
      // Os números de um projeto real de 25/12: 4,8× = 2,6× mais tokens a um preço 1,9× maior.
      func run(_ bot: String, _ tokens: Int, _ brl: String) -> BotRun { BotRun(date: .now, bot: bot, request: "", answer: "", seconds: 1, uses: [.init(provider: .claudeCode, model: bot, tokens: tokens, read: tokens / 2, brl: Decimal(string: brl))]) }
      let runs = [run("dev", 398_551, "6.71"), run("po", 211_343, "1.949"), run("cto", 99_806, "0.837")]
      let causes = UsageText.causes(ProjectUsage([runs[0]], month: .now), of: "dev", in: ProjectUsage(runs, month: .now), false)
      #expect(causes == ["Esta resposta custou 4,8× a média dos outros bots: processou 2,6× mais tokens e o modelo custa 1,9× mais por token."])
    }

    @Test("G33.136 a hora na Atividade tem sempre dois dígitos nos minutos")
    @MainActor func clock() throws {
      let date = try #require(Calendar.current.date(bySettingHour: 0, minute: 2, second: 0, of: .now))
      #expect(ProjectsPage.when(date, false).hasSuffix(":02"))
    }

    @Test("G33.132 projeto salvo antes do histórico continua abrindo")
    func oldFile() throws {
      var data = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Project(name: "Antigo"))) as! [String: Any]
      data["runs"] = nil
      let project = try JSONDecoder().decode(Project.self, from: JSONSerialization.data(withJSONObject: data))
      #expect(project.name == "Antigo" && project.history.isEmpty)
    }

    @Test("G33.133 os modelos prontos trazem bots completos, sem nome repetido", arguments: [true, false])
    func templates(en: Bool) {
      for template in ProjectTemplate.allCases {
        let bots = template.bots(en, access: .readAllowed)
        #expect(bots.isEmpty == (template == .blank))
        #expect(Set(bots.map(\.name)).count == bots.count && bots.allSatisfy { !$0.brief.isEmpty && $0.access == .readAllowed })
      }
    }

    @Test("Modelos de app e de TCC: regras da equipe, revisor que passa a quem decide, e a lista certa para o que fica para depois", arguments: [true, false])
    func rules(en: Bool) throws {
      for (template, list) in [(ProjectTemplate.app, "BUG_REPORT.md"), (.thesis, "PENDENCIAS.md")] {
        let rules = try #require(template.rules(en))
        var project = Project(name: "X", rules: rules, folder: "/tmp/x", bots: template.bots(en, access: .askAlways))
        #expect(rules.contains(list) && rules.contains("10. "))
        let checker = try #require(project.bot(.review)), judge = try #require(project.bot(.architecture))
        #expect(project.judge(for: checker) == judge && !project.receivers(of: checker).contains { $0.makes })
        #expect(TeamTriage.norm(for: judge, in: project)?.contains(list) == true)
        #expect(project.bots.allSatisfy { GroupWorker.instructions($0, in: project, from: nil).contains(rules) })
        project.rules = nil
        #expect(!GroupWorker.instructions(judge, in: project, from: nil).contains("Regras deste projeto"))
        #expect(template.missing(in: project, en).isEmpty)
      }
      #expect(ProjectTemplate.idea.rules(en) == nil)
    }

    @Test("G33.134 os cartões encolhem com a equipe e nunca passam da largura")
    func grid() {
      for slots in 1...24 {
        let grid = BotGrid(slots: slots, width: 780, height: 760)
        #expect(grid.columns * grid.rows >= slots && grid.figure >= 52 && grid.figure <= 168)
      }
      // Quatro bots e o "Novo bot" cabem em uma fileira.
      #expect(BotGrid(slots: 5, width: 740, height: 760).rows == 1)
      #expect(BotGrid(slots: 10, width: 780, height: 760).total <= 460)
      #expect(BotGrid(slots: 14, width: 780, height: 760).figure < BotGrid(slots: 7, width: 780, height: 760).figure)
    }
  }
}
