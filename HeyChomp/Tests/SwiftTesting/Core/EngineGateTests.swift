import Foundation
import Testing

extension LogicTests {
  @Suite(.tags(.engine))
  struct EngineGateTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func agent(_ id: String = "bot1") -> AgentRef {
      AgentRef(role: .bot, id: id, project: nil)
    }

    private func request(
      _ kind: ActionKind, tool: String = "tool", key: String = "k", userInitiated: Bool = false,
      background: Bool = false, at: Date? = nil
    ) -> ActionRequest {
      ActionRequest(
        agent: agent(), tool: tool, kind: kind, target: "alvo", summary: "faz algo",
        idempotencyKey: key, userInitiated: userInitiated, background: background,
        requestedAt: at ?? t0)
    }

    private func state(_ level: AccessLevel? = nil) -> GateState {
      GateState(
        levels: level.map { ["bot1": $0] } ?? [:], standingGrants: [], completedKeys: [])
    }

    private func decide(_ kind: ActionKind, _ level: AccessLevel?) -> ActionDecision {
      SimpleActionPolicy().decide(request(kind), state: state(level))
    }

    @Test("G31.23 padrão é perguntar; ler é livre no nível de leitura")
    func defaults() {
      #expect(decide(.write, nil) == .ask)
      #expect(decide(.read, .readAllowed) == .allow)
      #expect(decide(.screenRead, .readAllowed) == .allow)
      #expect(decide(.send, .readAllowed) == .ask)
      #expect(decide(.shell, .allowed) == .ask, "Um comando pode apagar ou publicar")
      for level in [nil, AccessLevel.askAlways, .readAllowed, .allowed] {
        #expect(decide(.spend, level) == .ask)
      }
    }

    @Test("G33.64 liberado ainda pergunta antes de enviar, apagar e publicar",
      arguments: [ActionKind.send, .delete, .publish])
    func allowedStillAsksForIrreversible(kind: ActionKind) async {
      #expect(decide(kind, .allowed) == .ask)
      #expect(decide(.write, .allowed) == .allow)
      // "Sempre para este bot" segue valendo, só para aquela ferramenta.
      let gate = ActionGate(policy: SimpleActionPolicy(), state: state(.allowed), now: { self.t0 })
      let first = request(kind, tool: "a", key: "1")
      #expect(await gate.check(first) == .ask)
      await gate.answer(first, allow: true, always: true)
      #expect(await gate.check(request(kind, tool: "a", key: "2")) == .allow)
      #expect(await gate.check(request(kind, tool: "b", key: "3")) == .ask)
    }

    @Test("G31.24 'sempre para este bot' vale só para aquela ferramenta")
    func standingGrant() async {
      let gate = ActionGate(policy: SimpleActionPolicy(), state: state(), now: { self.t0 })
      let mail = request(.send, tool: "send_email", key: "a")
      #expect(await gate.check(mail) == .ask)
      await gate.answer(mail, allow: true, always: true)
      #expect(await gate.check(request(.send, tool: "send_email", key: "b")) == .allow)
      #expect(await gate.check(request(.delete, tool: "delete_file", key: "c")) == .ask)
    }

    @Test("G33.59 permissão permanente pode ser revogada, e sai ao voltar para só perguntar")
    func revokeStandingGrant() async {
      let gate = ActionGate(policy: SimpleActionPolicy(), state: state(.allowed), now: { self.t0 })
      func grant(_ key: String) async {
        await gate.setLevels(["bot1": .readAllowed])
        let shell = request(.shell, tool: "shell", key: key)
        #expect(await gate.check(shell) == .ask)
        await gate.answer(shell, allow: true, always: true)
        #expect(await gate.standingGrants() == ["bot1": ["shell"]])
      }
      await grant("a")
      await gate.revokeGrants("bot1")
      #expect(await gate.check(request(.shell, tool: "shell", key: "b")) == .ask)
      await gate.answer(request(.shell, tool: "shell", key: "b"), allow: false, always: false)
      await grant("c")
      await gate.setLevels(["bot1": .askAlways])
      #expect(await gate.standingGrants().isEmpty)
    }

    @Test("G33.60 pedido cortado leva o texto completo")
    func longRequestKeepsDetail() {
      let command = String(repeating: "a", count: 400) + " && rm -rf ~"
      let text = ActionRequest.describe(command, limit: 300)
      #expect(text.summary.count == 300 && text.detail == command)
      #expect(ActionRequest.describe("curto", limit: 300).detail == nil)
      let huge = ActionRequest.describe(String(repeating: "a", count: 20_000), limit: 300)
      #expect(huge.detail?.contains("20000 caracteres") == true)
    }

    @Test("G31.25 pedido do usuário libera leitura de tela naquele turno")
    func userInitiatedScreenRead() {
      let result = SimpleActionPolicy().decide(
        request(.screenRead, userInitiated: true), state: state())
      #expect(result == .allow)
    }

    @Test("G31.26 chave de idempotência impede repetir ação concluída")
    func idempotency() async {
      let gate = ActionGate(policy: SimpleActionPolicy(), state: state(.allowed), now: { self.t0 })
      #expect(await gate.check(request(.write, key: "k1")) == .allow)
      await gate.markCompleted("k1")
      guard case .deny(let reason) = await gate.check(request(.write, key: "k1")) else {
        Issue.record("esperava deny")
        return
      }
      #expect(reason.contains("já executada"))
    }

    @Test("G31.27 pedidos em segundo plano expiram em 30 minutos")
    func expiry() async {
      let clock = Clock()
      let gate = ActionGate(policy: SimpleActionPolicy(), state: state(), now: { clock.value })
      clock.value = t0
      let bg = request(.send, key: "bg", background: true)
      let fg = request(.send, key: "fg")
      #expect(await gate.check(bg) == .ask)
      #expect(await gate.check(bg) == .ask)
      #expect(await gate.check(fg) == .ask)
      #expect(await gate.pending() == [bg, fg])
      clock.value = t0.addingTimeInterval(29 * 60)
      #expect(await gate.expireStale().isEmpty)
      clock.value = t0.addingTimeInterval(31 * 60)
      #expect(await gate.expireStale() == [bg])
      #expect(await gate.pending() == [fg])
    }

    private struct AllowAll: ActionPolicy {
      func decide(_ request: ActionRequest, state: GateState) -> ActionDecision { .allow }
    }

    @Test("G31.27b resposta só vale para pedido pendente; spend nunca vira concessão nem passa livre")
    func answerAndSpendGuards() async {
      let gate = ActionGate(policy: SimpleActionPolicy(), state: state(), now: { self.t0 })
      // (a) pedido nunca enfileirado: sem concessão
      let ghost = request(.shell, tool: "rm_all", key: "ghost")
      await gate.answer(ghost, allow: true, always: true)
      #expect(await gate.snapshot().standingGrants.isEmpty)
      #expect(await gate.check(request(.shell, tool: "rm_all", key: "g2")) == .ask)
      // (b) negar remove o pendente e não concede
      let mail = request(.send, tool: "send_email", key: "m")
      #expect(await gate.check(mail) == .ask)
      await gate.answer(mail, allow: false, always: false)
      #expect(await gate.pending().count == 1)  // só o g2 acima
      #expect(await gate.snapshot().standingGrants.isEmpty)
      // spend com "sempre" não cria concessão
      let pay = request(.spend, tool: "pay", key: "p")
      #expect(await gate.check(pay) == .ask)
      await gate.answer(pay, allow: true, always: true)
      #expect(await gate.snapshot().standingGrants.isEmpty)
      // (c) política que libera tudo não libera spend
      let open = ActionGate(policy: AllowAll(), state: state(), now: { self.t0 })
      let spend = request(.spend, tool: "pay", key: "s")
      #expect(await open.check(spend) == .ask)
      #expect(await open.pending() == [spend])
      #expect(await open.check(request(.write, key: "w")) == .allow)
      // (d) chave concluída em spend continua negada
      await gate.markCompleted("done")
      guard case .deny(let reason) = await gate.check(request(.spend, key: "done")) else {
        Issue.record("esperava deny")
        return
      }
      #expect(reason.contains("já executada"))
    }

    @Test("G32.48 chaves concluídas guardadas ficam nas 500 mais recentes")
    func completedKeysBounded() async {
      let gate = ActionGate(policy: SimpleActionPolicy(), state: state(), now: { self.t0 })
      for index in 0..<600 { await gate.markCompleted("k\(index)") }
      await gate.markCompleted("k599")
      let snapshot = await gate.snapshot()
      #expect(snapshot.completedKeys.count == ActionGate.maxCompletedKeys)
      #expect(!snapshot.completedKeys.contains("k0"))
      #expect(!snapshot.completedKeys.contains("k99"))
      #expect(snapshot.completedKeys.contains("k100"))
      #expect(snapshot.completedKeys.contains("k599"))
      #expect(snapshot.completedOrder?.count == ActionGate.maxCompletedKeys)
      #expect(await gate.check(request(.write, key: "k599")) == .deny("Ação já executada (chave k599)."))

      // Estado antigo (sem ordem) continua valendo e passa a ser limitado.
      let legacy = GateState(levels: [:], standingGrants: [], completedKeys: ["velha"])
      let data = try! JSONEncoder().encode(legacy)
      let decoded = try! JSONDecoder().decode(GateState.self, from: data)
      #expect(decoded.completedOrder == nil)
      let old = ActionGate(policy: SimpleActionPolicy(), state: decoded, now: { self.t0 })
      await old.markCompleted("nova")
      #expect(await old.snapshot().completedOrder == ["velha", "nova"])
    }
  }

  private final class Clock: @unchecked Sendable {
    var value = Date()
  }
}
