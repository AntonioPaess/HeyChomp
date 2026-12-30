import Foundation
import Testing

extension LogicTests {
  @Suite @MainActor struct TalkCloudTests {
    /// Um Mac inteiro, com as conversas dele e o mesmo iCloud.
    @MainActor final class Device {
      let folder = FileManager.default.temporaryDirectory.appendingPathComponent("conversas-\(UUID())")
      let projects: ProjectsViewModel, chat: LocalChatViewModel, talks: CloudTalks, cloud: TalkCloud
      var stopped = 0, isOn = true
      init(_ store: FakeCloud, _ chats: [LocalChatConversation] = []) async {
        projects = ProjectsViewModel(url: folder.appendingPathComponent("projects.json"))
        chat = LocalChatViewModel(generator: UnavailableLocalChatEngine(), store: MemoryLocalChatStore(chats))
        talks = CloudTalks(store: store, url: folder.appendingPathComponent("conversas.json"))
        let name = "conversas-\(UUID())"
        cloud = TalkCloud(talks: talks, projects: projects, chat: chat, health: HealthViewModel(url: folder.appendingPathComponent("health.json")), defaults: UserDefaults(suiteName: name)!)
        talks.isOn = { [weak self] in self?.isOn == true }
        talks.onErased = { [weak self] in self?.stopped += 1; self?.isOn = false }
        await chat.prepare()
      }
      func say(_ text: String, _ author: GroupMessage.Author = .you, in group: String = ProjectBook.board, stays: Bool? = nil) {
        projects.receive(GroupMessage(author: author, text: text, date: .now, stays: stays), in: group)
      }
      var board: [String] { projects.messages(ProjectBook.board).map(\.text) }
    }
    private func texts(_ cloud: FakeCloud) async throws -> [String] {
      try await cloud.changes(since: nil).items.values.compactMap { try? JSONDecoder().decode(CloudLine.self, from: $0.body).text }.sorted()
    }

    @Test("Os dois aparelhos escrevem ao mesmo tempo e ficam com a mesma conversa, na ordem")
    func merges() async {
      let store = FakeCloud(), a = await Device(store), b = await Device(store)
      a.say("um"); try? await Task.sleep(for: .milliseconds(5)); b.say("dois", .team(.rita))
      try? await Task.sleep(for: .milliseconds(5)); a.say("três")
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
      a.say("fica"); await a.talks.sync(); await b.talks.sync()
      try await store.erase()
      await b.talks.sync(); await b.talks.sync()
      #expect(b.stopped == 1 && b.board == ["fica"] && store.names.isEmpty)
    }

    @Test("Sem internet nada se perde: a fala vai quando volta")
    func offline() async {
      let store = FakeCloud(), a = await Device(store), b = await Device(store)
      store.failure = .offline
      a.say("guardada"); await a.talks.sync()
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
