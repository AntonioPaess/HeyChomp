import Foundation
import Testing

extension LogicTests {
  @Suite(.tags(.engine)) @MainActor struct WorkStepTests {
    @Test("O tipo do comando sai do comando, sem confundir o nome de um arquivo com um teste", arguments: [
      ("cd app && xcodebuild test -scheme X | tail -5", WorkStep.Kind.tests), ("swift test --filter A", .tests), ("npm run test", .tests), ("python3 -m pytest", .tests),
      ("xcodebuild -project A.xcodeproj build", .build), ("npm run build", .build), ("git status --short", .git), ("cd 'a b' && git diff", .git),
      ("cat Tests/A.swift", .command), ("ls -la", .command), ("grep -rn test .", .command), ("xcodebuild -version", .command),
    ])
    func kinds(_ command: String, _ kind: WorkStep.Kind) { #expect(WorkStep.command(command).0 == kind) }

    @Test("Segredo nunca chega à tela", arguments: [
      "curl -H 'Authorization: Basic abc123XYZ' https://a.com", "GITHUB_TOKEN=abc123XYZ gh pr list", "export API_KEY='abc123XYZ' && ./x", "deploy --password abc123XYZ",
      "deploy --token=abc123XYZ", "psql postgres://eu:abc123XYZ@casa/db", "echo SENHA=\"abc123XYZ de verdade\"", "curl -H 'x-api-key: abc123XYZ' a.com", "x sk-ant-abc123XYZ",
    ])
    func secrets(_ command: String) {
      let shown = WorkStep.command(command).1.joined()
      #expect(!shown.contains("abc123XYZ") && !shown.contains("de verdade"))
      let step = WorkStep(tool: "run_command", arguments: ["command": .string(command), "reason": .string("Usar sk-ant-abc123XYZ")], id: "1")
      #expect(step?.note.contains("abc123XYZ") == false && step.map { !$0.title(false).contains("abc123XYZ") } == true)
    }

    /// Como um segredo aparece no meio de uma frase. Todos são inventados.
    nonisolated static let marked = [
      "API_KEY=EXEMPLO206 confere o login", "Confere o login com API_KEY=EXEMPLO206", "API_KEY = 'EXEMPLO206 inteiro' no login", "**Senha:** EXEMPLO206 no login", "`API_KEY`=EXEMPLO206 no login",
      "`API_KEY=EXEMPLO206` no login", "api key: EXEMPLO206 no login", "**`API_KEY`**: `EXEMPLO206 inteiro` no login", "- --password EXEMPLO206 no login", "Login em https://eu:EXEMPLO206@casa.com", "API_KEY=sk-ant-EXEMPLO206 no login",
      "API_KEY=\"EXEMPLO206\ninteiro\" no login", String(repeating: "a", count: 128) + " API_KEY=EXEMPLO206" + String(repeating: "b", count: 200),
      String(repeating: "a", count: 288) + " API_KEY=EXEMPLO206" + String(repeating: "b", count: 200),
    ]

    @Test("A justificativa do passo e a tarefa não mostram segredo, nem pela metade", arguments: marked)
    func prose(_ text: String) throws {
      let run = try #require(WorkStep(tool: "run_command", arguments: ["command": .string("API_KEY=EXEMPLO206 ./entrar"), "reason": .string(text)], id: "1"))
      let live = LiveWork(), dev = GroupMessage.Author.bot("Dev")
      live.enter("Dev", dev, task: "@Dev " + text, in: "g"); live.step(run, of: "Dev", in: "g")
      let going = live.rows["g"]?.first
      live.ended("1", failed: false, of: "Dev", in: "g")
      let done = live.rows["g"]?.first
      for row in [going, done] {
        let step = try #require(row?.steps.first), shown = [step.note, step.title(false), step.title(true), step.targets.joined(), row?.task ?? ""]
        #expect(!step.note.isEmpty && row?.task.isEmpty == false)
        #expect(!shown.contains { $0.contains("EXEM") || $0.contains("inteiro") || $0.contains("removido] removido") }, "\(shown)")
      }
    }

    @Test("O nome do modelo é curto e certo, e a troca só acende quando houve motivo")
    @MainActor func modelNames() {
      func name(_ provider: ProviderID, _ id: String) -> String { LiveWork.name(ModelRef(provider: provider, model: id)) }
      #expect(name(.claudeCode, "claude-opus-5-6") == "Opus 5.6" && name(.claudeCode, "claude-haiku-4-5-20251001") == "Haiku 4.5" && name(.claudeCode, "claude-opus-5-6[1m]") == "Opus 5.6")
      #expect(name(.codex, "gpt-6.2-sol") == "GPT-6.2 Sol" && name(.antigravity, "gemini-4-neon-medium") == "Gemini 4 Neon" && name(.ollama, "qwen3:8b") == "qwen3:8b")
      #expect(name(.codex, "default") == "" && LiveWork.name(nil) == "")
      let live = LiveWork(), dev = GroupMessage.Author.bot("Dev"), toni = GroupMessage.Author.team(.toni)
      let alias = ModelRef(provider: .claudeCode, model: "opus"), real = ModelRef(provider: .claudeCode, model: "claude-opus-5-6"), sol = ModelRef(provider: .codex, model: "gpt-6.2-sol")
      live.enter("Dev", dev, task: "a", in: "g")
      live.model(alias, of: "Dev", in: "g"); live.model(real, of: "Dev", in: "g")
      #expect(live.rows["g"]?.first?.model == real && live.rows["g"]?.first?.swap == nil)
      live.model(sol, cause: .usageLimit, of: "Dev", in: "g"); live.model(sol, of: "Dev", in: "g")
      #expect(live.rows["g"]?.first?.model == sol && live.rows["g"]?.first?.swap?.cause == .usageLimit && live.known == [alias: real])
      // O colega que responde no lugar dele tem a própria IA; de volta, a do Dev continua lá.
      live.enter("Dev", toni, in: "g"); #expect(live.rows["g"]?.first?.model == nil)
      live.enter("Dev", dev, in: "g"); #expect(live.rows["g"]?.first?.model == sol)
      // Na próxima vez o apelido já aparece com a versão.
      live.enter("QA", .bot("QA"), in: "g"); live.model(alias, of: "QA", in: "g")
      #expect(live.rows["g"]?.last?.model == real)
    }

    @Test("Texto comum continua igual, e o longo é cortado só no limite de cada campo")
    func plain() {
      for text in ["Conferir se a chamada toca no iPhone.", "Trocar a senha de quem esqueceu", "Contar os tokens da conversa", "Item 5: a tela (PR 2), em português e inglês", "Ver https://a.com/b?c=1"] {
        #expect(FolderTools.reason(["reason": .string(text)]) == text && LiveWork.short(text) == text)
      }
      #expect(LiveWork.short("\n@Dev @QA **Item 8**: `PhoneCall.swift`\noutra linha") == "Item 8: PhoneCall.swift")
      #expect(FolderTools.reason(["reason": .string("  Rodar\n os   testes ")]) == "Rodar os testes")
      let long = String(repeating: "palavra ", count: 60)
      #expect(LiveWork.short(long) == long.prefix(140) + "…" && FolderTools.reason(["reason": .string(long)]) == String(long.prefix(300)))
      #expect(LiveWork.short("API_KEY=EXEMPLO206 confere o login") == "API_KEY=[segredo removido] confere o login")
    }

    @Test("Um bloco enorme sem espaço não trava o app, e o segredo junto dele continua escondido", arguments: [
      String(repeating: "a", count: 4_000), String(repeating: "aB3_-", count: 800), String(repeating: "token", count: 800),
    ])
    func fast(_ block: String) {
      let clock = ContinuousClock()
      var task = "", reason: String?, glued = "", after = ""
      let spent = clock.measure {
        task = LiveWork.short("@Dev confira este valor\n" + block)
        reason = FolderTools.reason(["reason": .string("Conferir " + block)])
        glued = WorkStep.hide(block + "_API_KEY=EXEMPLO206")
        after = WorkStep.hide(block + "\nMY_TOKEN=EXEMPLO206 github-secret: EXEMPLO206")
      }
      #expect(spent < .milliseconds(500), "\(spent)")
      #expect(task == "confira este valor" && reason == String(("Conferir " + block).prefix(300)))
      #expect(glued == block + "_API_KEY=[segredo removido]" && after == block + "\nMY_TOKEN=[segredo removido] github-secret: [segredo removido]")
    }

    /// Segura o primeiro turno até o teste ver a fila.
    @MainActor private final class Slow: GroupTurnRunning {
      var during: ((Int) async -> Void)?
      private var count = 0
      func confirm(_ request: ActionRequest) async -> Bool { false }
      func groupTurn(_ turn: GroupTurn, watch: @escaping @MainActor (GroupStep) -> Void) async throws -> String { count += 1; await during?(count); return "Feito." }
    }

    @Test("A tarefa não mostra segredo trabalhando, na fila nem quando sai da fila e começa")
    func queue() async throws {
      let home = FileManager.default.temporaryDirectory.appendingPathComponent("agora-\(UUID())"); defer { try? FileManager.default.removeItem(at: home) }
      let model = ProjectsViewModel(url: home.appendingPathComponent("projects.json")), runner = Slow()
      let worker = GroupWorker(model: model, runner: runner, team: { $0.rawValue }, ledger: WorkLedger(url: home.appendingPathComponent("tasks.json")), desks: home.appendingPathComponent("mesas"))
      model.engine = worker
      // Sem pasta e com dois bots, a equipe aceita outro pedido enquanto trabalha.
      let project = Project(name: "Empresa X", bots: [ProjectBot(id: "dev", name: "Dev", job: .developer, brief: "Escreve código"), ProjectBot(id: "qa", name: "QA", job: .product, brief: "Confere")])
      model.save(project)
      var first: String?, waiting: ProjectsViewModel.Waiting?, second: String?
      runner.during = { turn in
        guard turn == 1 else { second = model.live.rows[project.id]?.first?.task; return }
        first = model.live.rows[project.id]?.first?.task
        #expect(model.send("@Dev API_KEY=EXEMPLO206 segunda", fromPhone: project.id, model: nil, line: "p1"))
        for _ in 0..<250 where model.waiting[project.id] == nil { try? await Task.sleep(for: .milliseconds(20)) }
        waiting = model.waiting[project.id]?.first
      }
      model.send("@Dev API_KEY=EXEMPLO206 primeira", in: project.id); await worker.finish(project.id)
      #expect(first == "API_KEY=[segredo removido] primeira" && second == "API_KEY=[segredo removido] segunda")
      #expect(waiting?.task == "API_KEY=[segredo removido] segunda" && waiting?.reason == .busy)
    }

    @Test("As ferramentas do app viram passos nos dois idiomas; fala e chamada de colega já estão na conversa")
    func tools() throws {
      let edit = try #require(WorkStep(tool: "edit_file", arguments: ["path": .string("a/b/PhoneCall.swift"), "new_text": .string("conteúdo")], id: "1"))
      #expect(edit.title(false) == "Mudando PhoneCall.swift" && edit.title(true) == "Changing PhoneCall.swift" && edit.act == .changing)
      let run = try #require(WorkStep(tool: "run_command", arguments: ["command": .string("swift test"), "reason": .string("Confirmar que a chamada toca.")], id: "2"))
      #expect(run.title(false) == "Rodando os testes" && run.note == "Confirmar que a chamada toca." && run.act == .running)
      #expect(WorkStep(tool: "team_message", arguments: [:], id: "3") == nil && WorkStep(tool: "ask_agent", arguments: [:], id: "3") == nil)
      #expect(WorkStep(tool: "weather", arguments: [:], id: "4")?.kind == .lookup)
    }

    @Test("Leituras seguidas viram uma linha, erro aparece como erro e cada um guarda os seus passos")
    func panel() async {
      let live = LiveWork(farewell: .milliseconds(20)), dev = GroupMessage.Author.bot("Dev"), qa = GroupMessage.Author.bot("QA")
      live.enter("Dev", dev, task: "@Dev **Item 8**: chamada\noutra linha", in: "g")
      for (id, file) in [("1", "A"), ("2", "B"), ("3", "A")] { live.step(WorkStep(id: id, kind: .read, targets: [file]), of: "Dev", in: "g"); live.ended(id, failed: true, of: "Dev", in: "g") }
      live.step(WorkStep(id: "4", kind: .tests), of: "Dev", in: "g")
      #expect(live.rows["g"]?.first?.act == .running)
      live.ended("4", failed: true, of: "Dev", in: "g")
      let row = live.rows["g"]?.first
      #expect(row?.task == "Item 8: chamada" && row?.steps.map { $0.title(false) } == ["Leu 2 arquivos", "Os testes terminaram com erro"] && row?.now == nil)
      live.enter("Dev", qa, task: "qual nome?", in: "g")
      #expect(live.rows["g"]?.first?.steps.isEmpty == true && live.rows["g"]?.first?.task == "qual nome?")
      live.enter("Dev", dev, in: "g")
      #expect(live.rows["g"]?.first?.steps.count == 2 && live.rows["g"]?.first?.task == "Item 8: chamada")
      live.finish("Dev", to: [qa], in: "g"); live.close("g")
      #expect(live.rows["g"]?.first?.done == [qa])
      // Voltou a trabalhar antes de sair da tela: a despedida antiga não o tira.
      live.enter("Dev", dev, task: "de novo", in: "g")
      try? await Task.sleep(for: .milliseconds(80))
      #expect(live.rows["g"]?.map(\.task) == ["de novo"])
      live.close("g"); #expect(live.rows.isEmpty)
    }
  }
}
