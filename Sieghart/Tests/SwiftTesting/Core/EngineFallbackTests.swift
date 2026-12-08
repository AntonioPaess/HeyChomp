import Foundation
import Testing

extension LogicTests {
  @Suite(.tags(.engine))
  struct EngineFallbackTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let codex = ModelRef(provider: .codex, model: "gpt", account: nil)
    let claude = ModelRef(provider: .claudeCode, model: "sonnet", account: nil)
    let ollama = ModelRef(provider: .ollama, model: "llama", account: nil)

    private func failure(_ cause: FailureCause, resetsAt: Date? = nil) -> ProviderFailure {
      ProviderFailure(cause: cause, message: "x", resetsAt: resetsAt)
    }

    @Test("G31.07 descanso por causa")
    func restByCause() {
      let cases: [(FailureCause, Date?, Date)] = [
        (.usageLimit, now.addingTimeInterval(7200), now.addingTimeInterval(7200)),
        (.usageLimit, nil, now.addingTimeInterval(3600)),
        (.usageLimit, now.addingTimeInterval(-60), now.addingTimeInterval(3600)),
        (.noCredit, nil, now.addingTimeInterval(21600)),
        (.network, nil, now.addingTimeInterval(600)),
        (.timeout, nil, now.addingTimeInterval(600)),
        (.startFailure, nil, now.addingTimeInterval(600)),
        (.unknown, nil, now.addingTimeInterval(600)),
      ]
      for (cause, reset, expected) in cases {
        var ledger = RestLedger()
        ledger.record(failure(cause, resetsAt: reset), for: codex, now: now)
        #expect(ledger.restingUntil(codex, now: now) == expected, "\(cause)")
        #expect(ledger.restingUntil(codex, now: expected) == nil)
      }
      var ledger = RestLedger()
      ledger.record(failure(.authentication), for: codex, now: now)
      #expect(ledger.restingUntil(codex, now: now) == .distantFuture)
      #expect(ledger.restingUntil(codex, now: now.addingTimeInterval(1_000_000)) == .distantFuture)
      ledger.release(codex)
      #expect(ledger.restingUntil(codex, now: now) == nil)
    }

    @Test("G31.08 rate limit escala 1, 5, 25 e 60 minutos e zera com sucesso")
    func escalation() {
      var ledger = RestLedger()
      for seconds in [60.0, 300, 1500, 3600, 3600] {
        ledger.record(failure(.rateLimit), for: codex, now: now)
        #expect(ledger.restingUntil(codex, now: now) == now.addingTimeInterval(seconds))
      }
      ledger.record(failure(.overloaded), for: codex, now: now)
      #expect(ledger.restingUntil(codex, now: now) == now.addingTimeInterval(3600))
      ledger.record(failure(.network), for: codex, now: now)
      ledger.record(failure(.rateLimit), for: codex, now: now)
      #expect(ledger.restingUntil(codex, now: now) == now.addingTimeInterval(3600))
      ledger.recordSuccess(codex)
      #expect(ledger.restingUntil(codex, now: now) == nil)
      ledger.record(failure(.rateLimit), for: codex, now: now)
      #expect(ledger.restingUntil(codex, now: now) == now.addingTimeInterval(60))
    }

    @Test("G31.09 reserva e retorno na fronteira do turno")
    func backups() throws {
      let plan = FallbackPlan(primary: codex, backups: [claude, ollama])
      var ledger = RestLedger()
      #expect(plan.modelForNewTurn(ledger: ledger, now: now) == codex)
      ledger.record(failure(.usageLimit, resetsAt: now.addingTimeInterval(7200)), for: codex, now: now)
      #expect(plan.modelAfterFailure(of: codex, ledger: ledger, now: now) == claude)
      #expect(plan.modelForNewTurn(ledger: ledger, now: now) == claude)
      ledger.record(failure(.noCredit), for: claude, now: now)
      #expect(plan.modelAfterFailure(of: codex, ledger: ledger, now: now) == ollama)
      #expect(plan.modelAfterFailure(of: ollama, ledger: ledger, now: now) == nil)
      let later = now.addingTimeInterval(7200)
      #expect(plan.modelForNewTurn(ledger: ledger, now: later) == codex)
      #expect(plan.modelAfterFailure(of: ollama, ledger: ledger, now: later) == codex)
      ledger.record(failure(.network), for: ollama, now: now)
      #expect(plan.modelForNewTurn(ledger: ledger, now: now) == nil)
      #expect(ledger.earliestReturn(in: plan.order, now: now) == now.addingTimeInterval(600))
      let data = try JSONEncoder().encode(ledger)
      let back = try JSONDecoder().decode(RestLedger.self, from: data)
      #expect(back.restingUntil(claude, now: now) == now.addingTimeInterval(21600))
    }

    @Test("G31.10 recusa não coloca o modelo em descanso")
    func refusal() {
      var ledger = RestLedger()
      ledger.record(failure(.refusal), for: codex, now: now)
      ledger.record(failure(.outputLimit), for: codex, now: now)
      #expect(ledger.restingUntil(codex, now: now) == nil)
    }
    @Test("G32.49 login refeito libera só o descanso de autenticação; sem fim não volta do disco")
    func authenticationRelease() throws {
      var ledger = RestLedger()
      ledger.record(failure(.authentication), for: codex, now: now)
      ledger.record(failure(.usageLimit, resetsAt: now.addingTimeInterval(7200)), for: claude, now: now)
      ledger.record(failure(.authentication), for: ollama, now: now)
      #expect(ledger.restingUntil(codex, now: now) == .distantFuture)

      // Corte anterior ao início: ainda não libera.
      ledger.releaseAuthentication(for: .codex, startedBefore: now.addingTimeInterval(-1))
      #expect(ledger.restingUntil(codex, now: now) == .distantFuture)
      ledger.releaseAuthentication(for: .codex)
      #expect(ledger.restingUntil(codex, now: now) == nil)
      // Limite de uso com horário real fica.
      ledger.releaseAuthentication(for: .claudeCode)
      #expect(ledger.restingUntil(claude, now: now) == now.addingTimeInterval(7200))

      var loaded = try JSONDecoder().decode(RestLedger.self, from: JSONEncoder().encode(ledger))
      #expect(loaded.restingUntil(ollama, now: now) == .distantFuture)
      loaded.dropIndefiniteRests()
      #expect(loaded.restingUntil(ollama, now: now) == nil)
      #expect(loaded.restingUntil(claude, now: now) == now.addingTimeInterval(7200))

      // Registro antigo, sem causa: o "sem fim" é reconhecido pela data.
      var single = RestLedger()
      single.record(failure(.authentication), for: codex, now: now)
      var object = try #require(
        JSONSerialization.jsonObject(with: JSONEncoder().encode(single)) as? [String: Any])
      var entries = try #require(object["entries"] as? [[String: Any]])
      entries[0].removeValue(forKey: "cause")
      entries[0].removeValue(forKey: "since")
      object["entries"] = entries
      let legacy = try JSONSerialization.data(withJSONObject: object)
      var old = try JSONDecoder().decode(RestLedger.self, from: legacy)
      #expect(old.restingUntil(codex, now: now) == .distantFuture)
      old.dropIndefiniteRests()
      #expect(old.restingUntil(codex, now: now) == nil)
    }
  }
}
