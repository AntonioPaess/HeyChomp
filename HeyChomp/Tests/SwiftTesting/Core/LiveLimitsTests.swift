import Foundation
import Testing

extension LogicTests {
  @Suite("Limites ao vivo") struct LiveLimitsTests {
    // 25/12/2026, 18:31 no Recife.
    private let now = Date(timeIntervalSince1970: 1_798_234_260)

    @Test("G30.24 lê a sessão e a semana do Claude, com a hora de renovar")
    func claude() async throws {
      let text = "You are currently using your subscription\\n\\nCurrent session: 99% used · 4h 31m of 5h · resets Dec 25 at 7pm (America/Recife)\\nCurrent week (all models): 63% used · day 7 of 7 · resets Dec 26 at 6pm (America/Recife)\\n\\nLast 24h · 727 requests\\n  96%  Start fresh"
      let process = FakeEngineProcess(lines: [#"{"is_error":false,"type":"result","result":"\#(text)"}"#])
      let report = try #require(await LiveLimits(process: process, locate: { "/x/" + $0 }).claude(now: now))
      #expect(report.primary?.usedPercent == 99)
      #expect(report.primary?.resetsAt == 1_798_236_000)
      #expect(report.secondary?.usedPercent == 63)
      #expect(report.secondary?.resetsAt == 1_798_318_800)
      #expect(report.source == LiveLimits.claudeSource && report.isValid(now: now))
      #expect(process.started.first?.0 == "/x/claude")
      #expect(process.started.first?.1.contains("/usage") == true)
    }

    @Test("G30.25 hora sem dia, com minutos, e formato desconhecido")
    func renewal() {
      #expect(LiveLimits.renewal("resets 7:30pm (America/Recife)", now: now) == Date(timeIntervalSince1970: 1_798_237_800))
      #expect(LiveLimits.renewal("resets Jan 1 at 12am (America/Recife)", now: now) == Date(timeIntervalSince1970: 1_798_772_400), "vira o ano")
      #expect(LiveLimits.renewal("resets Dec 24 at 7pm (America/Recife)", now: now) == nil, "já passou")
      #expect(LiveLimits.renewal("renova amanhã", now: now) == nil)
      let report = LiveLimits.claude("Current session: 40% used · renova amanhã", now: now)
      #expect(report?.primary?.usedPercent == 40 && report?.primary?.resetsAt == nil)
      #expect(LiveLimits.claude("Not logged in", now: now) == nil)
    }

    @Test("G30.26 lê a cota do Antigravity e vale até a próxima leitura")
    func antigravity() async throws {
      let line = #"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Claude and GPT models","buckets":[{"window":"5h","remaining_fraction":1}]},{"name":"Gemini Models","buckets":[{"window":"weekly","remaining_fraction":0.75,"reset_time":"2027-01-01T14:20:00Z"},{"window":"5h","remaining_fraction":0.125,"reset_time":"2026-12-26T00:20:00Z"},{"window":"outra","remaining_fraction":0.1}]}]}}}"#
      let report = try #require(await LiveLimits(process: FakeEngineProcess(lines: [line]), locate: { $0 }).antigravity(now: now))
      #expect(report.primary?.usedPercent == 87.5 && report.primary?.scope == "Gemini · 5 h")
      #expect(report.secondary?.usedPercent == 25)
      #expect(report.scoped?.count == 3)
      #expect(report.isCurrentAntigravity(at: now.addingTimeInterval(700)))
      #expect(!report.isCurrentAntigravity(at: now.addingTimeInterval(1801)))
    }

    @Test("G30.27 sem a ferramenta, sem login ou com resposta estranha não inventa leitura")
    func nothingToRead() async {
      #expect(await LiveLimits(process: FakeEngineProcess(lines: ["{}"]), locate: { _ in nil }).claude(now: now) == nil)
      #expect(await LiveLimits(process: FakeEngineProcess(lines: ["erro"]), locate: { $0 }).antigravity(now: now) == nil)
      #expect(await LiveLimits(process: FakeEngineProcess(lines: [#"{"command":{"data":{"groups":[]}}}"#]), locate: { $0 }).antigravity(now: now) == nil)
    }
  }
}
