import Foundation
import Testing

private func ref(_ provider: ProviderID, _ model: String) -> ModelRef {
  ModelRef(provider: provider, model: model, account: nil)
}
private let opus = ref(.claudeCode, "opus"), haiku = ref(.claudeCode, "haiku"), sol = ref(.codex, "gpt-6.2-sol")
private func answer(_ model: String, without missing: String? = nil) -> String {
  let kinds = WorkKind.allCases.map(\.rawValue).filter { $0 != missing }
  let body = kinds.map {
    #""\#($0)":[{"model":"inventado/x","reason":"n","source":""},{"model":"\#(model)","reason":"bom","source":"https://a.b/c"},{"model":"codex/gpt-6.2-sol","reason":"ok","source":"javascript:1"}]"#
  }
  return "Aqui está:\n```json\n{\(body.joined(separator: ","))}\n```"
}

extension LogicTests {
  @Suite(.tags(.engine), .timeLimit(.minutes(1)))
  struct EngineModelGuideTests {
    @Test("G33.97 pesquisa aceita só modelos conectados e fontes https, e exige todos os tipos")
    func parsing() throws {
      let picks = try #require(ModelGuide.parse(answer("claudeCode/opus"), connected: [opus, sol]))
      #expect(picks[.code]?.map(\.model) == [opus, sol])
      #expect(picks[.code]?.map(\.source) == ["https://a.b/c", nil])
      #expect(ModelGuide.parse(answer("claudeCode/opus", without: "codigo"), connected: [opus, sol]) == nil)
      #expect(ModelGuide.parse("não sei", connected: [opus]) == nil)
    }

    @Test("G33.98 o roteador segue a memória; o tipo dito pelo Chomp vale mais que o texto; a escolha do usuário vence")
    func routing() async throws {
      var router = ModelRouter(table: .default, triage: KeywordTriage(), overrides: [:])
      router.guide.picks = [
        .quick: [.init(model: haiku, reason: "", source: nil)], .code: [.init(model: sol, reason: "", source: nil)],
      ]
      let ready = [ProviderID.codex, .claudeCode].map {
        DetectedProvider(
          id: $0, availability: .ready, executable: nil,
          capabilities: ProviderCapabilities(
            tools: true, streaming: true, vision: false, realtimeVoice: false, contextWindowTokens: 1,
            needsNetwork: true, needsLogin: true))
      }
      var request = RouteRequest(
        text: "corrige este bug", agent: AgentRef(role: .ada, id: "ada", project: nil), isVoice: false,
        online: true, userChoice: nil)
      #expect(await router.plan(for: request, available: ready)?.primary == sol)
      request.work = .quick
      #expect(await router.plan(for: request, available: ready)?.primary == haiku)
      request.userChoice = opus
      #expect(await router.plan(for: request, available: ready)?.primary == opus)
      // Provedor fora do ar: a memória não prende o pedido.
      request.userChoice = nil
      #expect(await router.plan(for: request, available: [ready[0]])?.primary.provider == .codex)
    }

    @Test("G33.99 quem falha muito neste Mac vai para o fim da lista")
    func reliability() {
      var guide = ModelGuide()
      guide.picks = [.code: [.init(model: opus, reason: "", source: nil), .init(model: sol, reason: "", source: nil)]]
      for _ in 0..<3 { guide.record(opus, answered: true, seconds: 4) }
      #expect(guide.order(for: .code) == [opus, sol])
      for _ in 0..<3 { guide.record(opus, answered: false) }
      #expect(guide.order(for: .code) == [sol, opus])
      #expect(guide.records.first?.seconds == 4)
    }

    @Test("G33.100 pesquisa de novo em uma semana ou com modelo novo, sem insistir no mesmo dia")
    func due() {
      let now = Date(timeIntervalSince1970: 1_800_000_000)
      var guide = ModelGuide()
      #expect(guide.isDue(connected: [opus], now: now))
      #expect(!guide.isDue(connected: [], now: now))
      guide.attemptedAt = now
      #expect(!guide.isDue(connected: [opus], now: now.addingTimeInterval(3600)))
      guide.updatedAt = now
      guide.considered = [opus]
      #expect(!guide.isDue(connected: [opus], now: now.addingTimeInterval(2 * 86_400)))
      #expect(guide.isDue(connected: [opus, sol], now: now.addingTimeInterval(2 * 86_400)))
      #expect(guide.isDue(connected: [opus], now: now.addingTimeInterval(8 * 86_400)))
    }

    @Test("G33.101 a memória sobrevive ao disco e o medidor separa a espera por permissão")
    func storage() {
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent("guide-\(UUID().uuidString)")
      defer { try? FileManager.default.removeItem(at: directory) }
      var guide = ModelGuide()
      guide.picks = [.writing: [.init(model: opus, reason: "texto", source: nil)]]
      guide.record(sol, answered: true, seconds: 2)
      guide.save(to: directory)
      #expect(ModelGuide.load(from: directory) == guide)
      let start = Date(timeIntervalSince1970: 0)
      var meter = TurnMeter()
      meter.note(.started(sol), now: start)
      meter.note(.switched(from: sol, to: opus, cause: .usageLimit), now: start)
      meter.note(.started(opus), now: start)
      meter.note(.finished("ok", .done), now: start.addingTimeInterval(3))
      #expect(meter.results.map(\.answered) == [false, true])
      #expect(meter.results.last?.seconds == 3)
    }
  }
}
