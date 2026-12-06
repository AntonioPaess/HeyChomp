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
      #expect(decide(.shell, .allowed) == .allow)
      for level in [nil, AccessLevel.askAlways, .readAllowed, .allowed] {
        #expect(decide(.spend, level) == .ask)
      }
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

    @Test("G31.27b negar remove o pedido e não concede; spend nunca vira concessão")
    func denyAndSpend() async {
      let gate = ActionGate(policy: SimpleActionPolicy(), state: state(), now: { self.t0 })
      let pay = request(.spend, tool: "pay", key: "p")
      #expect(await gate.check(pay) == .ask)
      await gate.answer(pay, allow: true, always: true)
      #expect(await gate.pending().isEmpty)
      #expect(await gate.snapshot().standingGrants.isEmpty)
      #expect(await gate.check(request(.spend, tool: "pay", key: "q")) == .ask)
    }
  }

  private final class Clock: @unchecked Sendable {
    var value = Date()
  }
}
