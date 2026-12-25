import Foundation
import Testing

extension LogicTests {
  @Suite(.tags(.engine))
  struct EngineUsageTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let codex = ModelRef(provider: .codex, model: "gpt", account: nil)
    let claude = ModelRef(provider: .claudeCode, model: "sonnet", account: nil)

    @Test("G31.11 folga de 15% em janelas curtas e 5% nas longas")
    func headroom() {
      func usable(_ percent: Double, _ minutes: Int?, reset: Date? = nil) -> Bool {
        UsageHeadroom.isUsable(
          [UsageWindow(usedPercent: percent, windowMinutes: minutes, resetsAt: reset)], now: now)
      }
      #expect(usable(84, 300))
      #expect(!usable(85, 300))
      #expect(usable(84, nil))
      #expect(!usable(85, nil))
      #expect(usable(94, 10_080))
      #expect(!usable(95, 10_080))
      #expect(usable(100, 300, reset: now.addingTimeInterval(-1)))
      #expect(usable(100, 300, reset: now))
      #expect(!usable(100, 300, reset: now.addingTimeInterval(60)))
      #expect(!UsageHeadroom.isUsable(
        [UsageWindow(usedPercent: 10, windowMinutes: 300, resetsAt: nil),
         UsageWindow(usedPercent: 95, windowMinutes: 10_080, resetsAt: nil)], now: now))
    }

    @Test("G31.12 o turno novo começa no reserva quando o principal está sem folga")
    func newTurnSkipsExhausted() {
      let plan = FallbackPlan(primary: codex, backups: [claude])
      let ledger = RestLedger()
      let high = [codex: [UsageWindow(usedPercent: 90, windowMinutes: 300, resetsAt: nil)]]
      let low = [codex: [UsageWindow(usedPercent: 10, windowMinutes: 300, resetsAt: nil)]]
      #expect(plan.modelForNewTurn(ledger: ledger, usage: high, now: now) == claude)
      #expect(plan.modelForNewTurn(ledger: ledger, usage: low, now: now) == codex)
      #expect(plan.modelForNewTurn(ledger: ledger, usage: [:], now: now) == codex)
    }

    @Test("G31.13 leitura de uso respeita o ritmo e a espera crescente")
    func readPacing() {
      var gate = UsageReadGate()
      let r1 = gate.mayRead(account: "a", now: now)
      #expect(r1)
      let r2 = gate.mayRead(account: "a", now: now.addingTimeInterval(100))
      #expect(!r2)
      let r3 = gate.mayRead(account: "a", now: now.addingTimeInterval(241))
      #expect(r3)

      var fails = UsageReadGate()
      let t0 = now
      fails.recordFailure(account: "a", now: t0)
      let r4 = fails.mayRead(account: "a", now: t0.addingTimeInterval(299))
      #expect(!r4)
      let r5 = fails.mayRead(account: "a", now: t0.addingTimeInterval(300))
      #expect(r5)
      let t1 = t0.addingTimeInterval(300)
      fails.recordFailure(account: "a", now: t1)
      let r6 = fails.mayRead(account: "a", now: t1.addingTimeInterval(599))
      #expect(!r6)
      let r7 = fails.mayRead(account: "a", now: t1.addingTimeInterval(600))
      #expect(r7)
      let r8 = fails.mayRead(account: "b", now: t1)
      #expect(r8)

      let t2 = t1.addingTimeInterval(600)
      fails.recordSuccess(account: "a", now: t2)
      let r9 = fails.mayRead(account: "a", now: t2.addingTimeInterval(239))
      #expect(!r9)
      let r10 = fails.mayRead(account: "a", now: t2.addingTimeInterval(240))
      #expect(r10)

      var many = UsageReadGate()
      for _ in 0..<7 { many.recordFailure(account: "a", now: t0) }
      let r11 = many.mayRead(account: "a", now: t0.addingTimeInterval(3599))
      #expect(!r11)
      let r12 = many.mayRead(account: "a", now: t0.addingTimeInterval(3600))
      #expect(r12)
    }
  }
}
