import Foundation
import Testing

/// Responde pelo roteiro; `asks` abre um cartão de permissão no meio, como o motor de verdade.
@MainActor private final class PhoneGroup: GroupTurnRunning {
  let center: EnginePermissionCenter
  var answer = "Pronto.", request: ActionRequest?, hangs = false
  private(set) var turns: [GroupTurn] = [], stopped = 0, allowed: Bool?
  init(_ center: EnginePermissionCenter) { self.center = center }
  func confirm(_ request: ActionRequest) async -> Bool { await center.ask(request).allow }
  func groupTurn(_ turn: GroupTurn, watch: @escaping @MainActor (GroupStep) -> Void) async throws -> String {
    turns.append(turn)
    watch(.gesture(.files))
    if let request { allowed = await center.ask(request).allow }
    if hangs { do { try await Task.sleep(for: .seconds(30)) } catch { stopped += 1; throw error } }
    watch(.used(GroupUse(model: ModelRef(provider: .claudeCode, model: "opus", account: nil), spent: [], seconds: 1)))
    return answer
  }
}

extension LogicTests {
  @Suite @MainActor struct CloudAsksTests {
    @MainActor final class Room {
      let cloud = FakeCloud(), center = EnginePermissionCenter(), folder = FileManager.default.temporaryDirectory.appendingPathComponent("pedidos-\(UUID())")
      let projects: ProjectsViewModel, phone: CloudDesk
      fileprivate let runner: PhoneGroup
      let worker: GroupWorker, project: Project
      private(set) var mac: PhoneDesk
      private(set) var defaults: UserDefaults
      @MainActor final class Bell { var rings: [CloudRing] = [] }
      let bell = Bell()
      /// Segundos sem ninguém mexer no Mac.
      @MainActor final class Away { var seconds = 0.0; var nudges = 0 }
      let away = Away()
      init() {
        projects = ProjectsViewModel(url: folder.appendingPathComponent("projects.json"))
        runner = PhoneGroup(center)
        worker = GroupWorker(model: projects, runner: runner, team: { $0.rawValue })
        projects.engine = worker
        project = Project(name: "Site", folder: "/tmp/site", bots: [ProjectBot(id: "dev", name: "Dev", model: ModelRef(provider: .codex, model: "gpt", account: nil), access: .readAllowed), ProjectBot(id: "ana", name: "Ana")])
        projects.save(project)
        phone = CloudDesk(store: cloud, url: folder.appendingPathComponent("iphone.json"))
        defaults = Self.fresh()
        mac = PhoneDesk(desk: CloudDesk(store: cloud, url: folder.appendingPathComponent("mac.json")), projects: projects, center: center, defaults: defaults, ring: { [bell] in bell.rings.append($0) }, nudge: { [away] in away.nudges += 1 }, idle: { [away] in away.seconds })
      }
      static func fresh() -> UserDefaults { let name = "pedidos-\(UUID())"; return UserDefaults(suiteName: name)! }
      func anotherMac() -> PhoneDesk { PhoneDesk(desk: CloudDesk(store: cloud, url: folder.appendingPathComponent("mac-\(UUID()).json")), projects: projects, center: center, defaults: Self.fresh()) }
      /// O mesmo Mac, com o app aberto de novo.
      func reopen() { mac = PhoneDesk(desk: CloudDesk(store: cloud, url: folder.appendingPathComponent("mac.json")), projects: projects, center: center, defaults: defaults) }
      func ask(_ text: String = "arruma", bot: String? = "dev", model: BotModelRef? = nil) -> CloudAsk {
        CloudAsk(from: "iphone", project: project.id, bot: bot, text: text, model: model, history: [.init(who: "Usuário", text: "oi"), .init(who: nil, text: "olá")])
      }
      func settle(_ done: () -> Bool) async {
        for _ in 0..<200 where !done() { await phone.round(); await mac.desk.round(); try? await Task.sleep(for: .milliseconds(10)) }
      }
    }

    @Test("O pedido do iPhone roda no Mac com a pasta, o acesso e o modelo do bot, e some do iCloud depois de entregue")
    func delivers() async throws {
      let room = Room(), ask = room.ask()
      room.phone.put(ask)
      await room.settle { room.phone.replies[ask.id]?.isOver == true }
      let reply = try #require(room.phone.replies[ask.id]), turn = try #require(room.runner.turns.first)
      #expect(reply.state == .done && reply.lines.map(\.text) == ["Pronto."] && reply.lines.first?.bot == "dev" && reply.lines.first?.by?.contains("opus") == true)
      #expect(turn.folder == "/tmp/site" && turn.access == .readAllowed && turn.choice?.model == "gpt" && turn.delegated && room.runner.turns.count == 1)
      #expect(turn.transcript.map(\.role) == ["user", "assistant"] && !turn.instructions.contains("Ana"))
      #expect(room.projects.project(room.project.id)?.history.first?.request == "arruma" && room.projects.messages(room.project.id).isEmpty)
      room.phone.drop(ask.id)
      await room.phone.round()
      #expect(room.cloud.names.isEmpty)
    }

    @Test("O modelo escolhido na conversa vale no lugar do modelo do bot, em particular e no grupo")
    func model() async throws {
      let room = Room(), choice = BotModelRef(provider: "claudeCode", model: "opus")
      let first = room.ask(model: choice), second = room.ask("@Ana olha isso", bot: nil, model: choice)
      room.phone.put(first); room.phone.put(second)
      await room.settle { [first, second].allSatisfy { room.phone.replies[$0.id]?.isOver == true } }
      #expect(room.runner.turns.map { $0.choice?.model } == ["opus", "opus"] && Set(room.runner.turns.map(\.agent.id)) == ["dev", "ana"])
      #expect(room.phone.replies[second.id]?.lines.map(\.bot) == ["ana"])
      #expect(room.projects.messages(room.project.id).map(\.author) == [.you, .bot("ana")])
      // O modelo do bot no projeto continua o mesmo.
      #expect(room.projects.project(room.project.id)?.bots.first?.model?.model == "gpt")
    }

    @Test("A permissão aparece no iPhone, e a resposta dele vale no Mac", arguments: [true, false])
    func permission(allow: Bool) async throws {
      let room = Room()
      var ask = room.ask()
      room.runner.request = ActionRequest(agent: AgentRef(role: .bot, id: "dev", project: room.project.id), tool: "run_command", kind: .shell, target: "/tmp/site", summary: "rm -rf build", idempotencyKey: "k1", userInitiated: false, background: false, requestedAt: .now)
      room.phone.put(ask)
      await room.settle { room.phone.replies[ask.id]?.permits.isEmpty == false }
      let permit = try #require(room.phone.replies[ask.id]?.permits.first)
      #expect(permit.id == "k1" && permit.summary == "rm -rf build" && permit.title.hasPrefix("Bot ") && room.runner.allowed == nil)
      ask.answers["k1"] = allow
      room.phone.put(ask)
      await room.settle { room.phone.replies[ask.id]?.isOver == true }
      #expect(room.runner.allowed == allow && room.center.pending.isEmpty && room.phone.replies[ask.id]?.permits.isEmpty == true)
    }

    @Test("Pedido feito no Mac: a permissão chega ao iPhone, toca só com a pessoa longe, e a resposta dele vale", arguments: [true, false])
    func macOrigin(allow: Bool) async throws {
      let room = Room(), group = room.project.id
      room.runner.request = ActionRequest(agent: AgentRef(role: .bot, id: "dev", project: group), tool: "delete_file", kind: .delete, target: "teste.txt", summary: "teste.txt", idempotencyKey: "k9", userInitiated: false, background: false, requestedAt: .now)
      room.projects.send("@Dev apaga o teste", in: group)
      await room.settle { room.phone.nows.values.first?.needs.isEmpty == false }
      let now = try #require(room.phone.nows.values.first), need = try #require(now.needs.first)
      #expect(need.permit.id == "k9" && need.permit.bot == "dev" && need.permit.summary == "teste.txt" && need.talk == "project/" + group && need.sealed == nil)
      #expect(now.works.map(\.who) == ["dev"] && now.works.first?.text?.contains("apaga o teste") == true && room.bell.rings.isEmpty)
      room.away.seconds = 40
      await room.settle { !room.bell.rings.isEmpty }
      for _ in 0..<5 { await room.mac.desk.round() }
      #expect(room.bell.rings == [CloudRing(who: .bot, needs: true)])
      room.phone.put(MacSay(mac: now.mac, permit: "k9", allow: allow))
      await room.settle { room.runner.allowed != nil }
      #expect(room.runner.allowed == allow && room.center.pending.isEmpty)
      await room.settle { room.phone.nows.values.first?.done != nil && room.phone.says.isEmpty }
      let end = try #require(room.phone.nows.values.first)
      #expect(end.needs.isEmpty && end.works.isEmpty && end.done?.text == "Pronto." && end.done?.talk == "project/" + group && room.phone.says.isEmpty)
      // Longe do Mac, ela também sabe que terminou, uma vez.
      room.away.seconds = 4000
      await room.settle { room.bell.rings.count > 1 }
      for _ in 0..<5 { await room.mac.desk.round() }
      #expect(room.bell.rings.count == 2)
    }

    @Test("O iPhone liga, muda e desliga o Keep Awake do Mac, e a contagem não recomeça ao mudar uma condição")
    func power() async throws {
      let room = Room(), backend = CoreSampleAwake(), awake = KeepAwakeViewModel(backend: backend, defaults: Room.fresh())
      defer { awake.stop(); awake.shutdown() }
      awake.request.applications = ["com.apple.dt.Xcode"]; backend.current.applications = ["com.apple.dt.Xcode"]
      room.mac.power = awake
      await room.settle { !room.phone.powers.isEmpty }
      let off = try #require(room.phone.powers.values.first)
      #expect(!off.on && off.end == nil && off.apps == 1)
      var plan = AwakePlan(mode: .duration, minutes: 120, keepsDisplay: true)
      room.phone.put(PowerWish(mac: off.mac, act: .start, plan: plan))
      await room.settle { room.phone.powers.values.first?.on == true && room.phone.wishes.isEmpty }
      let on = try #require(room.phone.powers.values.first), end = try #require(on.end)
      #expect(on.holding && on.waits.isEmpty && on.plan.keepsDisplay && abs(end.timeIntervalSinceNow - 7200) < 30 && awake.request.applications.count == 1)
      // Só na tomada, com o Mac na bateria: continua ligado, mas diz que espera.
      backend.current.onAC = false; plan.onlyOnPower = true; plan.minutes = 5
      room.phone.put(PowerWish(mac: off.mac, act: .change, plan: plan))
      await room.settle { room.phone.powers.values.first?.waits == ["power"] }
      let waiting = try #require(room.phone.powers.values.first)
      #expect(waiting.on && !waiting.holding && waiting.end == end)
      room.phone.put(PowerWish(mac: off.mac, act: .stop, plan: plan))
      await room.settle { room.phone.powers.values.first?.on == false }
      #expect(!awake.enabled && room.phone.wishes.isEmpty)
    }

    @Test("Pedido de Keep Awake que chegou tarde, para outro Mac ou com os pedidos desligados não liga nada")
    func latePower() async throws {
      let room = Room(), awake = KeepAwakeViewModel(backend: CoreSampleAwake(), defaults: Room.fresh())
      defer { awake.shutdown() }
      room.mac.power = awake
      await room.settle { !room.phone.powers.isEmpty }
      let mac = try #require(room.phone.powers.values.first?.mac)
      var late = PowerWish(mac: mac, act: .start, plan: .init()); late.date = .now.addingTimeInterval(-3600)
      let other = PowerWish(mac: "outro", act: .start, plan: .init())
      room.phone.put(late); room.phone.put(other)
      await room.settle { room.phone.wishes[late.id] == nil }
      #expect(!awake.enabled && room.phone.wishes[other.id] != nil)
      room.mac.accepts = false
      await room.settle { room.phone.powers.isEmpty }
      room.phone.put(PowerWish(mac: mac, act: .start, plan: .init()))
      await room.settle { room.phone.wishes.count == 1 }
      #expect(!awake.enabled && room.phone.powers.isEmpty)
    }

    @Test("Pedido da Rita vai ao iPhone sem conteúdo, e a resposta de lá não vale")
    func sealed() async throws {
      let room = Room()
      Task { _ = await room.center.ask(ActionRequest(agent: AgentRef(role: .bot, id: "rita", project: nil), tool: "health", kind: .read, target: "sono", summary: "Ler o sono de ontem", idempotencyKey: "h1", userInitiated: false, background: false, requestedAt: .now, reason: "Você dormiu mal")) }
      await room.settle { room.phone.nows.values.first?.needs.isEmpty == false }
      let now = try #require(room.phone.nows.values.first), need = try #require(now.needs.first)
      #expect(need.sealed == true && need.permit.summary.isEmpty && need.permit.reason == nil && need.permit.detail == nil)
      room.phone.put(MacSay(mac: now.mac, permit: "h1", allow: true))
      await room.settle { room.phone.says.isEmpty }
      #expect(room.center.pending.count == 1)
      room.center.expire("h1")
    }

    @Test("Com a saúde liberada, um comando do Chomp que não a usou chega com os botões, e a resposta do iPhone vale")
    func chompIsOpen() async throws {
      let room = Room()
      room.away.seconds = 5
      let answer = Task { await room.center.ask(ActionRequest(agent: AgentRef(role: .chomp, id: "sig", project: nil), tool: "run_command", kind: .shell, target: "/tmp", summary: "Executar: ls", idempotencyKey: "c1", userInitiated: false, background: false, requestedAt: .now, reason: "Quero ver a pasta")) }
      await room.settle { room.phone.nows.values.first?.needs.isEmpty == false && !room.bell.rings.isEmpty }
      let now = try #require(room.phone.nows.values.first), need = try #require(now.needs.first)
      #expect(need.sealed != true && need.permit.summary == "Executar: ls" && room.bell.rings == [CloudRing(who: .chomp, needs: true)])
      room.phone.put(MacSay(mac: now.mac, permit: "c1", allow: true))
      await room.settle { room.center.pending.isEmpty }
      #expect(await answer.value.allow)
    }

    @Test("Saúde lida agora lacra o pedido do Chomp; saúde antiga só lacra o que fala dela ou traz texto longo")
    func healthRule() {
      func holds(_ who: String, now: Bool = false, before: Bool = false, _ text: String = "ls", long: Bool = false) -> Bool { PhoneDesk.holdsHealth(who, readNow: now, readBefore: before, text: text, long: long) }
      #expect(holds("rita") && holds("sig", now: true) && holds("sig", before: true, "Gravar meu sono") && holds("sig", before: true, long: true))
      #expect(!holds("sig") && !holds("sig", before: true) && !holds("gantt", now: true) && !holds("sig", "Gravar meu treino"))
    }

    @Test("A ligação do iPhone que chegou velha não toca, e a de um lugar que não existe é recusada")
    func staleCall() async throws {
      let room = Room(), chat = LocalChatViewModel(generator: SilentChat(), store: MemoryLocalChatStore(), defaults: Room.fresh())
      room.mac.calls = PhoneCalls(chat: chat, live: LiveCall())
      var old = CloudCall(from: "i", talk: CloudLine.team, offer: "o"); old.date = .now.addingTimeInterval(-300)
      room.phone.put(old)
      await room.settle { room.phone.calls[old.id] == nil }
      #expect(room.phone.tones.isEmpty)
      let lost = CloudCall(from: "i", talk: "bot/x", offer: "o")
      room.phone.put(lost)
      await room.settle { room.phone.tones[lost.id]?.state == .over }
      #expect(room.phone.tones[lost.id]?.problem?.isEmpty == false)
      room.phone.dropCall(lost.id)
      await room.settle { room.cloud.names.isEmpty }
      #expect(room.cloud.names.isEmpty)
      #expect(PhoneCalls.place("agent/chomp/A1") == .chat(.sig, "A1") && PhoneCalls.place("project/p") == .group("p") && PhoneCalls.place("team") == .group(ProjectBook.board))
    }

    @Test("O iPhone fechado é avisado uma vez da permissão e uma vez da resposta, já no iCloud")
    func rings() async throws {
      let room = Room()
      var ask = room.ask()
      room.runner.request = ActionRequest(agent: AgentRef(role: .bot, id: "dev", project: room.project.id), tool: "run_command", kind: .shell, target: "/tmp/site", summary: "ls", idempotencyKey: "k1", userInitiated: false, background: false, requestedAt: .now)
      room.phone.put(ask)
      await room.settle { !room.bell.rings.isEmpty }
      for _ in 0..<5 { await room.mac.desk.round() }
      await room.phone.round()
      #expect(room.bell.rings == [CloudRing(who: .bot, needs: true)] && room.phone.replies[ask.id]?.permits.isEmpty == false)
      ask.answers["k1"] = true
      room.phone.put(ask)
      await room.settle { room.bell.rings.count > 1 }
      for _ in 0..<5 { await room.mac.desk.round() }
      await room.phone.round()
      #expect(room.bell.rings == [CloudRing(who: .bot, needs: true), CloudRing(who: .bot)])
      #expect(room.phone.replies[ask.id]?.isOver == true)
      // Quem parou o pedido não é chamado de volta.
      let stopped = Room(), second = stopped.ask()
      stopped.runner.hangs = true
      stopped.phone.put(second)
      await stopped.settle { stopped.runner.turns.count == 1 }
      stopped.phone.drop(second.id)
      await stopped.settle { stopped.runner.stopped == 1 && stopped.cloud.names.isEmpty }
      #expect(stopped.bell.rings.isEmpty)
    }

    @Test("O aviso diz quem da equipe respondeu, e nunca o nome de um bot ou projeto da pessoa")
    func names() {
      func who(_ agent: String?, bot: String? = nil, project: String? = nil, talk: String? = nil) -> CloudRing {
        CloudRing(CloudAsk(from: "i", project: project, bot: bot, agent: agent, text: "x", talk: talk))
      }
      #expect(who("toni").words(false).title == "Toni te respondeu" && who("toni").words(true).title == "Toni answered you")
      #expect(CloudRing(CloudAsk(from: "i", agent: "rita", text: "x"), needs: true).words(false).title == "Rita precisa de você")
      #expect(who(nil, talk: CloudLine.team).words(false).title == "A equipe te respondeu")
      #expect(who(nil, bot: "Segredo", project: "p").words(false).title == "Seu bot te respondeu" && who(nil, project: "Segredo").words(false).title == "Seu projeto te respondeu")
      #expect(Set(CloudRing.all.map(\.place)).count == 18)
    }

    @Test("Parar ou apagar a conversa no iPhone para o trabalho no Mac e limpa o iCloud")
    func stops() async {
      let room = Room(), ask = room.ask()
      room.runner.hangs = true
      room.phone.put(ask)
      await room.settle { room.runner.turns.count == 1 }
      room.phone.drop(ask.id)
      await room.settle { room.runner.stopped == 1 && room.cloud.names.isEmpty }
      #expect(room.runner.stopped == 1 && room.cloud.names.isEmpty)
    }

    @Test("Dois Macs: só um faz. O app fechado no meio não repete o pedido sozinho")
    func once() async {
      let room = Room(), other = room.anotherMac(), ask = room.ask()
      room.runner.hangs = true
      room.phone.put(ask); await room.phone.round()
      async let one: Void = room.mac.desk.round()
      async let two: Void = other.desk.round()
      _ = await (one, two)
      for _ in 0..<5 { await other.desk.round(); await room.mac.desk.round() }
      try? await Task.sleep(for: .milliseconds(50))
      #expect(room.runner.turns.count == 1)

      let alone = Room(), second = alone.ask()
      alone.runner.hangs = true
      alone.phone.put(second)
      await alone.settle { alone.phone.replies[second.id]?.state == .working }
      alone.reopen()
      await alone.settle { alone.phone.replies[second.id]?.isOver == true }
      #expect(alone.phone.replies[second.id]?.state == .failed && alone.runner.turns.count == 1)
    }

    @Test("Pedido velho não roda, e com a chave desligada o Mac não pega nada")
    func refuses() async {
      let room = Room()
      var old = room.ask(); old.date = .now.addingTimeInterval(-2 * PhoneDesk.oldest)
      room.phone.put(old)
      await room.settle { room.phone.replies[old.id]?.isOver == true }
      #expect(room.phone.replies[old.id]?.state == .failed && room.runner.turns.isEmpty)
      room.mac.accepts = false
      let ask = room.ask(); room.phone.put(ask)
      for _ in 0..<5 { await room.phone.round(); await room.mac.desk.round() }
      #expect(room.phone.replies[ask.id] == nil && room.runner.turns.isEmpty)
    }

    @Test("Desligar enquanto o iCloud confirma a reserva: o pedido não começa, e ao religar roda uma vez só", arguments: ["dev", nil])
    func offWhileClaiming(bot: String?) async {
      let room = Room(), ask = room.ask(bot: bot)
      room.phone.put(ask); await room.phone.round()
      // Este é o envio da reserva: a chave desliga antes de ele terminar.
      room.cloud.beforeSave = { await MainActor.run { room.mac.accepts = false } }
      for _ in 0..<10 { await room.mac.desk.round(); await room.phone.round(); try? await Task.sleep(for: .milliseconds(5)) }
      #expect(!room.mac.accepts && room.phone.replies[ask.id]?.state == .queued)
      #expect(room.runner.turns.isEmpty && room.projects.messages(room.project.id).isEmpty)
      room.mac.accepts = true
      await room.settle { room.phone.replies[ask.id]?.isOver == true }
      for _ in 0..<5 { await room.mac.desk.round() }
      #expect(room.phone.replies[ask.id]?.state == .done && room.runner.turns.count == 1)
    }

    @Test("Pedido na fila do mesmo bot não começa depois de desligar, e um dia depois já não roda ao religar")
    func offWhileWaiting() async {
      let room = Room(), first = room.ask()
      var second = room.ask("depois")
      room.runner.request = ActionRequest(agent: AgentRef(role: .bot, id: "dev", project: room.project.id), tool: "run_command", kind: .shell, target: "/tmp/site", summary: "ls", idempotencyKey: "k1", userInitiated: false, background: false, requestedAt: .now)
      room.phone.put(first)
      await room.settle { room.phone.replies[first.id]?.permits.isEmpty == false }
      room.phone.put(second)
      await room.settle { room.phone.replies[second.id] != nil }
      room.mac.accepts = false
      // O que já tinha começado termina, e a vaga que abre não puxa o próximo.
      room.center.answer("k1", allow: true, always: false)
      await room.settle { room.phone.replies[first.id]?.isOver == true }
      for _ in 0..<10 { await room.mac.desk.round(); await room.phone.round(); try? await Task.sleep(for: .milliseconds(5)) }
      #expect(room.phone.replies[first.id]?.state == .done && room.runner.turns.count == 1)
      #expect(room.phone.replies[second.id]?.state == .queued)
      room.phone.drop(first.id)
      second.date = .now.addingTimeInterval(-2 * PhoneDesk.oldest)
      room.phone.put(second); await room.phone.round()
      room.mac.accepts = true
      await room.settle { room.phone.replies[second.id]?.isOver == true }
      #expect(room.phone.replies[second.id]?.state == .failed && room.runner.turns.count == 1)
      // Tirar o pedido no iPhone limpa o iCloud também com a chave desligada.
      room.mac.accepts = false
      room.phone.drop(second.id)
      await room.settle { room.cloud.names.isEmpty }
      #expect(room.cloud.names.isEmpty)
    }

    @Test("Desligar enquanto o Mac busca o bot do pedido também não deixa começar")
    func offWhileRefreshing() async {
      let room = Room(), ask = room.ask(bot: "novo")
      room.phone.put(ask); await room.phone.round()
      room.mac.serve(isOn: { true }, projects: { [weak room] in
        guard let room else { return }
        room.projects.save(ProjectBot(id: "novo", name: "Novo"), in: room.project.id, entry: nil)
        room.mac.accepts = false
      })
      await room.settle { !room.mac.accepts }
      for _ in 0..<10 { await room.mac.desk.round(); await room.phone.round(); try? await Task.sleep(for: .milliseconds(5)) }
      #expect(!room.mac.accepts && room.runner.turns.isEmpty && room.phone.replies[ask.id]?.state == .queued)
      room.mac.accepts = true
      await room.settle { room.phone.replies[ask.id]?.isOver == true }
      #expect(room.phone.replies[ask.id]?.state == .done && room.runner.turns.map(\.agent.id) == ["novo"])
    }

    @Test("Com a chave desligada, a resposta do iPhone a uma permissão do pedido dele não vale nem ao religar; o Mac decide e uma permissão nova depois vale", arguments: [true, false], [false, true])
    func offIgnoresAnswer(allow: Bool, arrivesLater: Bool) async {
      let room = Room()
      var ask = room.ask()
      room.runner.request = ActionRequest(agent: AgentRef(role: .bot, id: "dev", project: room.project.id), tool: "run_command", kind: .shell, target: "/tmp/site", summary: "ls", idempotencyKey: "k1", userInitiated: false, background: false, requestedAt: .now)
      room.phone.put(ask)
      await room.settle { room.phone.replies[ask.id]?.permits.isEmpty == false }
      room.mac.accepts = false
      if !arrivesLater {
        ask.answers["k1"] = allow
        room.phone.put(ask)
        for _ in 0..<10 { await room.phone.round(); await room.mac.desk.round(); try? await Task.sleep(for: .milliseconds(5)) }
        #expect(room.mac.desk.asks[ask.id]?.answers["k1"] == allow)
        #expect(room.runner.allowed == nil && room.center.pending.map(\.idempotencyKey) == ["k1"])
      }
      room.mac.accepts = true
      if arrivesLater {
        ask.answers["k1"] = allow
        room.phone.put(ask)
      }
      for _ in 0..<10 { await room.phone.round(); await room.mac.desk.round(); try? await Task.sleep(for: .milliseconds(5)) }
      #expect(room.runner.allowed == nil && room.center.pending.map(\.idempotencyKey) == ["k1"])
      room.center.answer("k1", allow: !allow, always: false)
      await room.settle { room.phone.replies[ask.id]?.isOver == true }
      #expect(room.runner.allowed == !allow && room.runner.turns.count == 1)
      // Depois de religar, um pedido novo com permissão nova volta a aceitar a resposta do iPhone uma vez.
      var fresh = room.ask("depois")
      room.runner.request = ActionRequest(agent: AgentRef(role: .bot, id: "dev", project: room.project.id), tool: "run_command", kind: .shell, target: "/tmp/site", summary: "pwd", idempotencyKey: "k2", userInitiated: false, background: false, requestedAt: .now)
      room.phone.put(fresh)
      await room.settle { room.phone.replies[fresh.id]?.permits.isEmpty == false }
      fresh.answers["k2"] = allow
      room.phone.put(fresh)
      await room.settle { room.phone.replies[fresh.id]?.isOver == true }
      #expect(room.runner.allowed == allow && room.runner.turns.count == 2)
    }

    @Test("Com a chave desligada, a resposta do iPhone a uma permissão do Mac não vale nem ao religar; uma permissão nova depois vale", arguments: [true, false], [false, true])
    func offIgnoresSay(allow: Bool, arrivesLater: Bool) async throws {
      let room = Room(), group = room.project.id
      room.runner.request = ActionRequest(agent: AgentRef(role: .bot, id: "dev", project: group), tool: "run_command", kind: .shell, target: "/tmp/site", summary: "ls", idempotencyKey: "k9", userInitiated: false, background: false, requestedAt: .now)
      room.projects.send("@Dev lista", in: group)
      await room.settle { room.phone.nows.values.first?.needs.isEmpty == false }
      let mac = try #require(room.phone.nows.values.first?.mac)
      room.mac.accepts = false
      await room.settle { room.phone.nows.isEmpty }
      if !arrivesLater {
        room.phone.put(MacSay(mac: mac, permit: "k9", allow: allow)); await room.phone.round()
        await room.settle { room.phone.says.isEmpty }
        #expect(room.phone.says.isEmpty && room.runner.allowed == nil && room.center.pending.map(\.idempotencyKey) == ["k9"])
      }
      room.mac.accepts = true
      // Uma permissão nova após religar força o reenvio do estado do Mac, sem reabrir a antiga para o iPhone.
      let fresh = Task { await room.center.ask(ActionRequest(agent: AgentRef(role: .chomp, id: "sig", project: nil), tool: "run_command", kind: .shell, target: "/tmp", summary: "pwd", idempotencyKey: "k10", userInitiated: false, background: false, requestedAt: .now)) }
      await room.settle { room.phone.nows.values.first?.needs.contains { $0.id == "k10" } == true }
      room.phone.put(MacSay(mac: mac, permit: "k9", allow: allow)); await room.phone.round()
      await room.settle { room.phone.says.isEmpty }
      #expect(room.runner.allowed == nil && room.center.pending.map(\.idempotencyKey).contains("k9"))
      // A permissão nova, aberta já com a chave ligada, responde pelo iPhone normalmente.
      room.phone.put(MacSay(mac: mac, permit: "k10", allow: allow)); await room.phone.round()
      await room.settle { !room.center.pending.contains { $0.idempotencyKey == "k10" } }
      #expect(await fresh.value.allow == allow)
      room.center.answer("k9", allow: !allow, always: false)
      await room.settle { room.runner.allowed != nil }
      #expect(room.runner.allowed == !allow)
    }

    @Test("Parar no iPhone após sincronização completa cancela uma vez, ligada ou desligada, sem cancelar sem rede nem afetar outro trabalho", arguments: [true, false])
    func stopsAfterSync(accepts: Bool) async {
      let room = Room(), first = room.ask("para esse"), other = CloudAsk(from: "iphone", agent: "gantt", text: "segue rodando")
      room.runner.hangs = true
      room.phone.put(first); room.phone.put(other)
      await room.settle { room.runner.turns.count == 2 && room.phone.replies[first.id]?.state == .working && room.phone.replies[other.id]?.state == .working }
      for _ in 0..<10 { await room.phone.round(); await room.mac.desk.round(); try? await Task.sleep(for: .milliseconds(5)) }
      room.mac.accepts = accepts
      // Sem rede, nada pode ser cancelado por engano.
      room.cloud.failure = .offline
      room.phone.drop(first.id)
      for _ in 0..<5 { await room.phone.round(); await room.mac.desk.round(); try? await Task.sleep(for: .milliseconds(5)) }
      #expect(room.runner.stopped == 0 && room.mac.desk.problem == .offline)
      // Quando a rede volta e o Mac recebe a remoção confirmada, cancela uma só vez e mantém o outro trabalho.
      room.cloud.failure = nil
      await room.settle { room.runner.stopped == 1 }
      for _ in 0..<5 { await room.phone.round(); await room.mac.desk.round(); try? await Task.sleep(for: .milliseconds(5)) }
      #expect(room.runner.stopped == 1 && room.phone.replies[first.id] == nil)
      #expect(!room.cloud.names.contains(CloudDesk.ask + first.id) && !room.cloud.names.contains(CloudDesk.reply + first.id))
      #expect(room.phone.replies[other.id]?.state == .working)
      room.phone.drop(other.id)
      await room.settle { room.runner.stopped == 2 && room.cloud.names.isEmpty }
      #expect(room.runner.stopped == 2 && room.cloud.names.isEmpty)
    }

    @Test("Os seis da diretoria atendem o iPhone, cada um como ele mesmo, com o modelo escolhido", arguments: ["chomp", "rita", "ada", "gantt", "elinor", "toni"])
    func everyone(_ who: String) async throws {
      let room = Room()
      var ask = CloudAsk(from: "iphone", agent: who, text: "pesquisa isso"); ask.model = BotModelRef(provider: "claudeCode", model: "opus")
      room.phone.put(ask)
      await room.settle { room.phone.replies[ask.id]?.isOver == true }
      let turn = try #require(room.runner.turns.first)
      #expect(room.phone.replies[ask.id]?.lines.first?.agent == who && room.phone.replies[ask.id]?.state == .done)
      #expect(turn.agent.id == (who == "chomp" ? "sig" : who) && turn.agent.role.rawValue == who && turn.agent.project == GroupWorker.phone(who) && turn.choice == ModelRef(provider: .claudeCode, model: "opus"))
    }

    @Test("Qualquer um da equipe responde pelo Mac, e a Diretoria responde no grupo dela")
    func team() async throws {
      let room = Room()
      let rita = CloudAsk(from: "iphone", agent: "rita", text: "pesquisa sobre sono"), chomp = CloudAsk(from: "iphone", agent: "chomp", text: "resume")
      room.runner.request = ActionRequest(agent: AgentRef(role: .rita, id: "rita", project: GroupWorker.phone("rita")), tool: "run_command", kind: .shell, target: "/tmp", summary: "ls", idempotencyKey: "r1", userInitiated: false, background: false, requestedAt: .now, reason: "Quero achar o artigo.")
      room.phone.put(rita)
      await room.settle { room.phone.replies[rita.id]?.permits.isEmpty == false }
      #expect(room.phone.replies[rita.id]?.permits.first?.reason == "Quero achar o artigo." && room.phone.replies[rita.id]?.permits.first?.agent == "rita")
      var answered = rita; answered.answers["r1"] = true
      room.phone.put(answered)
      await room.settle { room.phone.replies[rita.id]?.isOver == true }
      room.runner.request = nil
      room.phone.put(chomp)
      await room.settle { room.phone.replies[chomp.id]?.isOver == true }
      #expect(room.runner.turns.map(\.agent.role) == [.rita, .chomp] && room.runner.turns.map(\.delegated) == [true, false])
      #expect(room.runner.turns.first?.instructions.contains("saúde ficam no iPhone") == true)

      var board = CloudAsk(from: "iphone", text: "@Rita oi"); board.talk = CloudLine.team; board.line = UUID().uuidString
      room.phone.put(board)
      await room.settle { room.phone.replies[board.id]?.isOver == true }
      #expect(room.projects.messages(ProjectBook.board).map(\.author) == [.you, .team(.rita)] && room.projects.messages(ProjectBook.board).first?.id == board.line)
    }

    @Test("Com um pedido do iPhone em andamento, a saúde não vai para nenhuma resposta")
    func health() {
      let model = HealthViewModel(url: FileManager.default.temporaryDirectory.appendingPathComponent("saude-\(UUID())/health.json"))
      HealthViewModel.phoneWork += 1
      defer { HealthViewModel.phoneWork -= 1 }
      #expect(model.share() == HealthViewModel.away && HealthViewModel.away.contains("never goes"))
    }
  }
}

/// Um motor que nunca responde: estes testes só olham a ligação.
@MainActor final class SilentChat: LocalChatGenerating {
    let readiness = LocalChatReadiness.available, modelName = "teste"
    func configure(_ configuration: AppleChatConfiguration) {}
    func generateVoice(history: [LocalChatMessage], language: String, onSnapshot: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(history: [LocalChatMessage], persona: LocalChatPersona, onSnapshot: @escaping @MainActor (String) -> Void) async throws -> String { "" }
}
