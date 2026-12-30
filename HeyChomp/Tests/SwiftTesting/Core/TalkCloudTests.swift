import Foundation
import Testing

extension LogicTests {
  @Suite @MainActor struct TalkCloudTests {
    /// Um Mac inteiro, com as conversas dele e o mesmo iCloud.
    @MainActor final class Device {
      let folder: URL
      let projects: ProjectsViewModel, chat: LocalChatViewModel, talks: CloudTalks, cloud: TalkCloud
      var stopped = 0, isOn = true
      init(_ store: FakeCloud, _ chats: [LocalChatConversation] = [], since: Date = .distantPast,
           folder: URL = FileManager.default.temporaryDirectory.appendingPathComponent("conversas-\(UUID())")) async {
        self.folder = folder
        projects = ProjectsViewModel(url: folder.appendingPathComponent("projects.json"))
        chat = LocalChatViewModel(generator: UnavailableLocalChatEngine(), store: MemoryLocalChatStore(chats))
        talks = CloudTalks(store: store, url: folder.appendingPathComponent("conversas.json"))
        let name = "conversas-\(UUID())", defaults = UserDefaults(suiteName: name)!
        defaults.set(since, forKey: "cloud.talks.since")
        cloud = TalkCloud(talks: talks, projects: projects, chat: chat, defaults: defaults)
        talks.isOn = { [weak self] in self?.isOn == true }
        talks.onErased = { [weak self] in self?.stopped += 1; self?.isOn = false }
        await chat.prepare()
      }
      func say(_ text: String, _ author: GroupMessage.Author = .you, in group: String = ProjectBook.board, kind: GroupMessage.Kind = .said, stays: Bool? = nil) {
        projects.receive(GroupMessage(author: author, text: text, date: .now, kind: kind, stays: stays), in: group)
      }
      var board: [String] { projects.messages(ProjectBook.board).map(\.text) }
    }
    /// A equipe de verdade respondendo neste Mac, com as falas que o teste escolhe.
    @MainActor final class Team: GroupTurnRunning {
      var act: (GroupTurn, @MainActor (GroupStep) -> Void) async throws -> String = { _, _ in "Pronto." }
      private(set) var turns: [GroupTurn] = []
      func confirm(_ request: ActionRequest) async -> Bool { true }
      func groupTurn(_ turn: GroupTurn, watch: @escaping @MainActor (GroupStep) -> Void) async throws -> String { turns.append(turn); return try await act(turn, watch) }
    }
    private func team(_ device: Device) -> (runner: Team, worker: GroupWorker) {
      let runner = Team(), worker = GroupWorker(model: device.projects, runner: runner, team: { $0.rawValue }, ledger: WorkLedger(url: device.folder.appendingPathComponent("tasks.json")), desks: device.folder.appendingPathComponent("mesas"))
      device.projects.engine = worker
      return (runner, worker)
    }
    private func texts(_ cloud: FakeCloud) async throws -> [String] {
      try await cloud.changes(since: nil).items.values.compactMap { try? JSONDecoder().decode(CloudLine.self, from: $0.body).text }.sorted()
    }

    @Test("Os dois aparelhos escrevem ao mesmo tempo e ficam com a mesma conversa, na ordem")
    func merges() async {
      let store = FakeCloud(), a = await Device(store), b = await Device(store)
      a.say("um"); try? await Task.sleep(for: .milliseconds(5)); b.say("dois", .team(.rita))
      try? await Task.sleep(for: .milliseconds(5)); a.say("três", .team(.sig))
      for _ in 0..<3 { await a.talks.sync(); await b.talks.sync() }
      #expect(a.board == ["um", "dois", "três"] && b.board == a.board && store.names.count == 3)
      // Nada volta a ser mandado.
      await a.talks.sync(); await b.talks.sync()
      #expect(store.names.count == 3 && a.talks.memory.outbox.isEmpty && b.talks.memory.outbox.isEmpty)
    }

    @Test("Uma conversa particular continua no outro aparelho, e apagar em um apaga nos dois")
    func chats() async throws {
      let item = LocalChatConversation(persona: .sig, title: "Viagem", messages: [.init(role: .user, text: "roteiro"), .init(role: .assistant, text: "Três dias.")])
      let store = FakeCloud(), a = await Device(store, [item]), b = await Device(store)
      await a.talks.sync(); await b.talks.sync()
      let copy = try #require(b.chat.conversations.first)
      #expect(copy.id == item.id && copy.persona == .sig && copy.title == "roteiro" && copy.messages.map(\.text) == ["roteiro", "Três dias."])
      await b.chat.delete(item.id)
      for _ in 0..<3 { await b.talks.sync(); await a.talks.sync() }
      #expect(store.names.isEmpty)
      for _ in 0..<50 where !a.chat.conversations.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
      #expect(a.chat.conversations.isEmpty && b.chat.conversations.isEmpty)
    }

    @Test("Resposta com saúde e a pergunta dela não vão para o iCloud, e o resto vai")
    func health() async throws {
      let store = FakeCloud(), a = await Device(store)
      a.say("oi"); a.say("olá", .team(.sig)); a.say("como dormi?"); a.say("Você dormiu 5h.", .team(.rita), stays: true); a.say("e a agenda?"); a.say("Livre.", .team(.gantt))
      var chat = LocalChatConversation(persona: .rita, title: "x", messages: [.init(role: .user, text: "meu pulso?"), .init(role: .assistant, text: "58 bpm")])
      chat.messages[1].stays = true
      let b = await Device(store, [chat])
      await a.talks.sync(); await b.talks.sync()
      #expect(try await texts(store) == ["Livre.", "e a agenda?", "oi", "olá"])
    }

    @Test("Pergunta sem resposta fica neste Mac, e vai com a resposta quando ela chega")
    func unanswered() async throws {
      let store = FakeCloud(), chat = LocalChatConversation(persona: .rita, title: "x", messages: [.init(role: .user, text: "e o meu pulso?")])
      let a = await Device(store, [chat])
      a.say("oi"); a.say("olá", .team(.sig)); a.say("como dormi?")
      await a.talks.sync()
      #expect(try await texts(store) == ["oi", "olá"])
      #expect(a.board == ["oi", "olá", "como dormi?"] && a.chat.conversations.first?.messages.count == 1)
      a.say("Sem dados aqui.", .team(.rita))
      await a.talks.sync()
      #expect(try await texts(store) == ["Sem dados aqui.", "como dormi?", "oi", "olá"])
    }

    @Test("Aviso de falha, passagem e troca de pessoa não são resposta: a pergunta não vai")
    func notAnswers() async throws {
      var receipt = LocalChatMessage(role: .assistant, text: "Vamos continuar com Rita.")
      receipt.handoff = .init(conversationID: UUID().uuidString, persona: .rita)
      let store = FakeCloud(), a = await Device(store, [LocalChatConversation(persona: .sig, title: "x", messages: [.init(role: .user, text: "dormi mal?"), receipt])])
      a.say("meu sono?"); a.say("Sem resposta.", .team(.rita), kind: .failed)
      a.say("meu pulso?"); a.say("veja o pulso", .team(.sig), kind: .passed(to: .team(.rita)))
      await a.talks.sync()
      #expect(try await texts(store) == [])
    }

    @Test("Se uma das respostas usou saúde, a pergunta e todas as respostas dela ficam")
    func wholeTurn() async throws {
      let store = FakeCloud(), a = await Device(store)
      a.say("como dormi?"); a.say("Vou chamar a Rita.", .team(.sig)); a.say("Você dormiu 5h.", .team(.rita), stays: true)
      await a.talks.sync()
      #expect(try await texts(store) == [])
      #expect(a.board.count == 3)
    }

    @Test("Perguntas seguidas: a resposta da segunda não libera a primeira", arguments: [false, true])
    func consecutive(_ failed: Bool) async throws {
      let store = FakeCloud(), a = await Device(store, [LocalChatConversation(persona: .sig, title: "x", messages: [.init(role: .user, text: "meu pulso?"), .init(role: .user, text: "e a viagem?"), .init(role: .assistant, text: "Três dias.")])])
      a.say("como dormi?"); if failed { a.say("Falhou.", .team(.rita), kind: .failed) }
      let (runner, worker) = team(a)
      runner.act = { _, _ in "Livre." }
      #expect(a.projects.send("e a agenda?", in: ProjectBook.board))
      await worker.finish(ProjectBook.board)
      await a.talks.sync()
      #expect(try await texts(store) == ["Livre.", "Três dias.", "e a agenda?", "e a viagem?"])
      #expect(a.board.contains("como dormi?") && a.chat.conversations.first?.messages.count == 3)
    }

    /// Confere o arquivo inteiro e o que chega ao outro aparelho, inclusive após uma nova sincronização.
    private func checkHistory(_ a: Device, _ b: Device, _ store: FakeCloud, in group: String,
                              local: [GroupMessage], sent: [GroupMessage]) async throws {
      for _ in 0..<2 { await a.talks.sync(); await b.talks.sync() }
      #expect(a.projects.messages(group) == local)
      let reopened = await Device(store, folder: a.folder)
      #expect(reopened.projects.messages(group) == local)
      for device in [a, reopened] {
        await device.talks.sync()
        await b.talks.sync()
        let lines = try await store.changes(since: nil).items.values.map { try JSONDecoder().decode(CloudLine.self, from: $0.body) }
        #expect(lines.map(\.id).sorted() == sent.map(\.id).sorted())
        #expect(lines.map(\.text).sorted() == sent.map(\.text).sorted())
        #expect(b.projects.messages(group).map(\.id) == sent.map(\.id))
        #expect(b.projects.messages(group).map(\.text) == sent.map(\.text))
        #expect(device.projects.messages(group) == local)
      }
    }

    @Test("A em andamento e B na fila: só os pares com resposta própria chegam ao outro aparelho",
          arguments: [false, true], ["A", "B", "AB", "lida", "falha", "parado"])
    func queued(_ board: Bool, _ result: String) async throws {
      let store = FakeCloud(), a = await Device(store), b = await Device(store), (runner, worker) = team(a)
      let project = Project(name: "Site", bots: [ProjectBot(id: "dev", name: "Dev")])
      let group = board ? ProjectBook.board : project.id
      if !board { a.projects.save(project); b.projects.save(project) }
      a.say("anterior", in: group); a.say("ok", board ? .team(.sig) : .bot("dev"), in: group)
      let prior = a.projects.messages(group).map(\.id)
      var during: [String] = []
      runner.act = { turn, watch in
        if turn.text == "A" {
          #expect(a.projects.send("B", in: group))
          await a.talks.sync(); await b.talks.sync()
          #expect(b.projects.messages(group).map(\.id) == prior)
          if result == "lida" { #expect(turn.hear()?.contains("B") == true) }
          return result == "B" ? "" : "rA"
        }
        await a.talks.sync()
        during = try await self.texts(store)
        if result == "falha" { throw LocalChatError.generationFailed("falhou") }
        if result == "parado" {
          watch(.told(.group("Ainda trabalhando.")))
          await a.talks.sync()
          a.projects.stop(group)
        }
        return result.contains("B") ? "rB" : ""
      }
      #expect(a.projects.send("A", in: group))
      await worker.finish(group)
      let local = a.projects.messages(group)
      let interrupted = result == "falha" || result == "parado"
      let expected = ["anterior", "ok"] + (board && interrupted ? [] :
        result == "AB" ? ["A", "B", "rA", "rB"] : result == "B" ? ["B", "rB"] : ["A", "rA"])
      if result != "lida" {
        #expect(during == (!board && result != "B" ? ["A", "anterior", "ok", "rA"] : ["anterior", "ok"]))
      }
      #expect(local.map(\.text).prefix(4) == ["anterior", "ok", "A", "B"])
      #expect(local.prefix(2).map(\.id) == prior)
      let sent = local.filter { expected.contains($0.text) }
      #expect(sent.map(\.text) == expected)
      try await checkHistory(a, b, store, in: group, local: local, sent: sent)
    }

    @Test("Pedidos iguais: o Mac responde ao identificador enviado pelo iPhone", arguments: [false, true])
    func sameText(_ board: Bool) async throws {
      let store = FakeCloud(), a = await Device(store), b = await Device(store), (runner, worker) = team(a)
      let project = Project(name: "Site", bots: [ProjectBot(id: "dev", name: "Dev")])
      let group = board ? ProjectBook.board : project.id
      if !board { a.projects.save(project); b.projects.save(project) }
      let id = UUID().uuidString
      a.cloud.write(CloudLine(id: id, talk: TalkCloud.talk(group), who: CloudLine.you, text: "igual", date: .now))
      a.say("igual", in: group)
      let questions = a.projects.messages(group).map(\.id)
      #expect(questions.count == 2 && questions.first == id && questions.last != id)
      runner.act = { _, _ in "respondida" }
      #expect(a.projects.send("igual", fromPhone: group, model: nil, line: id))
      await worker.finish(group)
      let local = a.projects.messages(group)
      #expect(local.prefix(2).map(\.id) == questions)
      #expect(local.map(\.text) == ["igual", "igual", "respondida"])
      #expect(local.last?.questionID == id)
      try await checkHistory(a, b, store, in: group, local: local, sent: local.filter { $0.id == id || $0.text == "respondida" })
    }

    @Test("Saúde em A preserva o par anterior e só libera B com resposta própria", arguments: [false, true], [false, true])
    func linkedHealth(_ board: Bool, _ answered: Bool) async throws {
      let store = FakeCloud(), a = await Device(store), b = await Device(store)
      let project = Project(name: "Site", bots: [ProjectBot(id: "dev", name: "Dev")])
      let group = board ? ProjectBook.board : project.id
      if !board { a.projects.save(project); b.projects.save(project) }
      let author: GroupMessage.Author = board ? .team(.rita) : .bot("dev")
      a.say("anterior", in: group); a.say("ok", author, in: group)
      let first = UUID().uuidString, second = UUID().uuidString
      for (id, text) in [(first, "A"), (second, "B")] {
        a.projects.receive(GroupMessage(id: id, author: .you, text: text, date: .now, questionID: id), in: group)
      }
      a.projects.receive(GroupMessage(author: author, text: "parcial", date: .now, questionID: first, progress: true), in: group)
      await a.talks.sync(); await b.talks.sync()
      #expect(try await texts(store) == ["anterior", "ok"])
      a.projects.receive(GroupMessage(author: author, text: "5h", date: .now, stays: true, questionID: first), in: group)
      if answered {
        a.projects.receive(GroupMessage(author: author, text: "rB", date: .now, questionID: second), in: group)
      }
      let local = a.projects.messages(group)
      #expect(local.map(\.text) == ["anterior", "ok", "A", "B", "parcial", "5h"] + (answered ? ["rB"] : []))
      let sent = Array(local.prefix(2)) + (answered ? local.filter { $0.id == second || $0.text == "rB" } : [])
      try await checkHistory(a, b, store, in: group, local: local, sent: sent)
    }

    @Test("Duas perguntas antigas sem vínculo e uma resposta incerta ficam no Mac", arguments: [false, true])
    func ambiguous(_ board: Bool) async throws {
      let store = FakeCloud(), a = await Device(store), b = await Device(store)
      let project = Project(name: "Site", bots: [ProjectBot(id: "dev", name: "Dev")])
      if !board { a.projects.save(project); b.projects.save(project) }
      let group = board ? ProjectBook.board : project.id
      a.say("A", in: group); a.say("B", in: group); a.say("resposta", board ? .team(.sig) : .bot("dev"), in: group)
      let local = a.projects.messages(group)
      #expect(local.map(\.text) == ["A", "B", "resposta"])
      try await checkHistory(a, b, store, in: group, local: local, sent: [])
    }

    @Test("Mensagem no meio do trabalho: a resposta parcial não sobe antes nem depois de a Rita usar saúde")
    func interleavedHealth() async throws {
      let store = FakeCloud(), a = await Device(store), (runner, worker) = team(a)
      a.say("oi"); a.say("olá", .team(.sig))
      var during: [String]?
      runner.act = { turn, watch in
        guard turn.text == "como dormi?" else { return "Livre." }
        watch(.told(.group("Vou ver com a Rita.")))
        a.projects.send("e a agenda?", in: ProjectBook.board)
        await a.talks.sync(); during = try await self.texts(store)
        a.say("Você dormiu 5h.", .team(.rita), stays: true)
        return "Durma mais cedo."
      }
      #expect(a.projects.send("como dormi?", in: ProjectBook.board))
      await worker.finish(ProjectBook.board)
      for _ in 0..<2 { await a.talks.sync() }
      #expect(during == ["oi", "olá"])
      #expect(try await texts(store) == ["oi", "olá"])
      #expect(a.board == ["oi", "olá", "como dormi?", "Vou ver com a Rita.", "e a agenda?", "Você dormiu 5h.", "Durma mais cedo.", "Livre."])
    }

    @Test("Mensagem no meio do trabalho, sem saúde: tudo sobe quando a equipe termina, na ordem")
    func interleavedClear() async throws {
      let store = FakeCloud(), a = await Device(store), b = await Device(store), (runner, worker) = team(a)
      var during: [String]?
      runner.act = { turn, watch in
        guard turn.text == "faça a lista" else { return "Livre." }
        watch(.told(.group("Começando.")))
        try await Task.sleep(for: .milliseconds(3))
        a.projects.send("e a agenda?", in: ProjectBook.board)
        await a.talks.sync(); during = try await self.texts(store)
        return "Lista pronta."
      }
      a.projects.send("faça a lista", in: ProjectBook.board)
      await worker.finish(ProjectBook.board)
      await a.talks.sync(); await b.talks.sync()
      #expect(during == [])
      #expect(a.board == ["faça a lista", "Começando.", "e a agenda?", "Lista pronta.", "Livre."] && b.board == a.board)
    }

    @Test("Trabalho parado, com falha ou com o app fechado no meio: a resposta parcial fica neste Mac", arguments: ["parado", "falha", "fechado"])
    func interrupted(_ how: String) async throws {
      let store = FakeCloud(), a = await Device(store), (runner, worker) = team(a)
      a.say("oi"); a.say("olá", .team(.sig))
      var reopened: [String]?
      runner.act = { _, watch in
        watch(.told(.group("Vou ver com a Rita.")))
        // O que está gravado neste instante é o que o app lê ao abrir de novo.
        reopened = TalkCloud.shareable(ProjectsViewModel(url: a.folder.appendingPathComponent("projects.json")).messages(ProjectBook.board), in: ProjectBook.board).map(\.text)
        if how == "parado" { a.projects.stop(ProjectBook.board) }
        if how != "fechado" { throw LocalChatError.generationFailed("sem conexão") }
        return "Pronto."
      }
      a.projects.send("como dormi?", in: ProjectBook.board)
      await worker.finish(ProjectBook.board)
      if how == "fechado" { #expect(reopened == ["oi", "olá"]); return }
      await a.talks.sync()
      #expect(try await texts(store) == ["oi", "olá"])
      // O que vem depois segue normalmente.
      runner.act = { _, _ in "Livre." }
      a.projects.send("e a agenda?", in: ProjectBook.board)
      await worker.finish(ProjectBook.board); await a.talks.sync()
      #expect(try await texts(store) == ["Livre.", "e a agenda?", "oi", "olá"])
    }

    @Test("Uma fala do iPhone que chega no meio do trabalho não solta a resposta parcial")
    func arrivesMidway() async throws {
      let store = FakeCloud(), a = await Device(store), (runner, worker) = team(a)
      runner.act = { turn, watch in
        guard turn.text == "como dormi?" else { return "Boa noite." }
        a.cloud.write(CloudLine(id: UUID().uuidString, talk: CloudLine.team, who: CloudLine.you, text: "e a agenda?", date: .now))
        watch(.told(.group("Seu sono caiu, vou ver com a Rita.")))
        await a.talks.sync()
        a.say("Você dormiu 5h.", .team(.rita), stays: true)
        a.projects.send("obrigado", in: ProjectBook.board)
        return "Durma mais cedo."
      }
      a.projects.send("como dormi?", in: ProjectBook.board)
      await worker.finish(ProjectBook.board); await a.talks.sync()
      #expect(try await texts(store) == [])
    }

    @Test("Pedido do iPhone: quem responde não lê a pergunta antiga sem resposta, mesmo sem o aviso de falha no meio")
    func phonePath() async throws {
      let a = await Device(FakeCloud()), (runner, worker) = team(a)
      let project = Project(name: "Site", bots: [ProjectBot(id: "dev", name: "Dev"), ProjectBot(id: "ana", name: "Ana")])
      a.projects.save(project)
      a.say("dormi mal", in: project.id); a.say("Falhou.", .bot("dev"), in: project.id, kind: .failed)
      runner.act = { turn, _ in turn.agent.id == "dev" ? "@Ana: confira" : "Certo." }
      #expect(a.projects.send("@Dev faça a lista", fromPhone: project.id, model: nil))
      await worker.finish(project.id)
      #expect(runner.turns.map { $0.transcript.map(\.text) } == [[], ["Usuário: @Dev faça a lista"]])
    }

    @Test("Conversa de antes da marca de saúde fica, mesmo com a permissão desligada")
    func unmarked() async throws {
      func chat(_ persona: LocalChatPersona) -> LocalChatConversation { .init(persona: persona, title: "x", messages: [.init(role: .user, text: "pergunta \(persona.rawValue)"), .init(role: .assistant, text: "resposta \(persona.rawValue)")]) }
      let store = FakeCloud(), a = await Device(store, [chat(.rita), chat(.sig), chat(.ada)], since: .now.addingTimeInterval(60))
      a.say("como dormi?"); a.say("5h.", .team(.rita))
      await a.talks.sync()
      #expect(try await texts(store) == ["pergunta ada", "resposta ada"])
    }

    @Test("Histórico misto: só os pares liberados seguem, inteiros e na ordem")
    func mixed() async {
      let store = FakeCloud(), a = await Device(store), b = await Device(store)
      func say(_ text: String, _ author: GroupMessage.Author = .you, stays: Bool? = nil) async { a.say(text, author, stays: stays); try? await Task.sleep(for: .milliseconds(3)) }
      await say("p1"); await say("r1", .team(.sig)); await say("r1b", .team(.gantt))
      await say("saúde"); await say("5h", .team(.rita), stays: true)
      await say("p2")
      let id = UUID().uuidString
      a.projects.receive(GroupMessage(id: id, author: .you, text: "p2b", date: .now, questionID: id), in: ProjectBook.board)
      try? await Task.sleep(for: .milliseconds(3))
      a.projects.receive(GroupMessage(author: .team(.gantt), text: "r2", date: .now, questionID: id), in: ProjectBook.board)
      await say("sem resposta")
      let before = a.board
      for _ in 0..<2 { await a.talks.sync(); await b.talks.sync() }
      #expect(b.board == ["p1", "r1", "r1b", "p2b", "r2"] && a.board == before)
    }

    @Test("Quem responde ao iPhone vê o pedido em andamento, mas não uma pergunta antiga sem resposta")
    func phoneContext() {
      let old = GroupMessage(author: .you, text: "dormi mal", date: .now), failed = GroupMessage(author: .team(.sig), text: "Falhou.", date: .now, kind: .failed)
      let ask = GroupMessage(author: .you, text: "faça a lista", date: .now), pass = GroupMessage(author: .team(.sig), text: "lista", date: .now, kind: .passed(to: .team(.gantt)))
      let late = GroupMessage(author: .you, text: "e o meu pulso?", date: .now)
      // O caminho do iPhone tira o aviso de falha antes de filtrar.
      for lines in [[old, failed, ask, pass], [old, ask, pass], [old, ask, pass, late]] {
        #expect(TalkCloud.shareable(lines, in: ProjectBook.board, open: ask.id).map(\.text) == ["faça a lista", "lista"])
        #expect(TalkCloud.shareable(lines, in: ProjectBook.board).isEmpty)
      }
    }

    @Test("Senha não vai, conversa com um bot vira linha do bot, e a de um bot apagado não fica")
    func bots() async throws {
      let store = FakeCloud(), a = await Device(store), project = Project(name: "Site", folder: "/tmp/site", bots: [ProjectBot(id: "dev", name: "Dev"), ProjectBot(id: "ana", name: "Ana")])
      a.projects.save(project)
      let group = ProjectsViewModel.privately("dev")
      a.say("a chave é sk-ant-REDACTED", in: group); a.say("Certo.", .bot("dev"), in: group)
      await a.talks.sync()
      let sent = try await texts(store)
      #expect(sent.count == 2 && !sent.contains { $0.contains("sk-ant-REDACTED") })
      #expect(a.projects.privateTalks == [group] && a.projects.members(of: group).map(\.name) == ["Dev"] && a.projects.project(group)?.folder == "/tmp/site")
      a.projects.clear(group)
      await a.talks.sync()
      #expect(store.names.isEmpty && a.projects.privateTalks.isEmpty && a.projects.project(project.id)?.bots.count == 2)
    }

    @Test("Apagar tudo do iCloud para a troca nos outros, sem apagar o que está neles nem mandar de novo")
    func erased() async throws {
      let store = FakeCloud(), a = await Device(store), b = await Device(store)
      a.say("fica", .team(.sig)); await a.talks.sync(); await b.talks.sync()
      try await store.erase()
      await b.talks.sync(); await b.talks.sync()
      #expect(b.stopped == 1 && b.board == ["fica"] && store.names.isEmpty)
    }

    @Test("Sem internet nada se perde: a fala vai quando volta")
    func offline() async {
      let store = FakeCloud(), a = await Device(store), b = await Device(store)
      store.failure = .offline
      a.say("guardada", .team(.sig)); await a.talks.sync()
      #expect(store.names.isEmpty)
      store.failure = nil
      await a.talks.sync(); await b.talks.sync()
      #expect(b.board == ["guardada"] && a.stopped == 0)
    }
  }
}

extension LogicTests {
  @Suite("Produtos na resposta") struct ReplyProductTests {
    @Test("Item com preço e link vira cartão; fonte, texto solto, código e endereço da rede de casa não")
    func finds() {
      let text = """
      Achei estes na faixa de até R$ 500, segundo o [site](https://exemplo.com/lista):
      - **Adidas Terrex Tracefinder (R$ 450 a R$ 500):** bom em descida. [Adidas](https://www.adidas.com.br/tenis/IF123.html?x=1)
      2. [Olympikus Corre Trilha](https://loja.com.br/corre) por R$ 430,90.
      | Quechua MH500 | R$ 499 | [Decathlon](https://www.decathlon.com.br/mh500) |
      - Estudo sobre bolhas: [fonte](https://estudo.org/bolhas)
      - Roteador R$ 10 [aqui](https://192.168.0.1/a) e R$ 5 [ali](https://casa.local/b)
      - Sem link, R$ 300
      ```
      - **X** R$ 1 [y](https://z.com/1)
      ```
      """
      let found = ReplyProduct.find(text)
      #expect(found.map(\.price) == ["R$ 450 a R$ 500", "R$ 430,90", "R$ 499"])
      #expect(found.prefix(2).map(\.name) == ["Adidas Terrex Tracefinder", "Olympikus Corre Trilha"] && found.map(\.store) == ["adidas.com.br", "loja.com.br", "decathlon.com.br"])
    }

    @Test("A prévia da lista mostra palavras, sem as marcas")
    func preview() {
      #expect(WorkspaceConversations.preview("\n## Minha parte como **Dev**\nresto") == "Minha parte como Dev" && WorkspaceConversations.preview("O app segue **MVVM organizado**") == "O app segue MVVM organizado")
    }

    @Test("Compras são do Toni: só ele recebe a regra do link")
    func toni() {
      let rule = "Markdown link to that exact store page"
      #expect(LocalChatPersona.allCases.filter { CompanionSpecialistInstructions.make($0).contains(rule) } == [.toni])
    }

    @Test("A foto é a que a loja publica, com endereço completo")
    func photo() throws {
      let page = try #require(URL(string: "https://loja.com.br/tenis"))
      #expect(ProductPages.photo(in: #"<meta content="/f/1.jpg?a=1&amp;b=2" property="og:image">"#, page: page)?.absoluteString == "https://loja.com.br/f/1.jpg?a=1&b=2")
      #expect(ProductPages.photo(in: "<title>nada</title>", page: page) == nil)
    }
  }
}
