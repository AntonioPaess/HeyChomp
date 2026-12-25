import Foundation
import Testing

extension LogicTests {
  @Suite("Aviso de limite") struct LimitWarningTests {
    private let now = Date(timeIntervalSince1970: 1_798_000_000)
    private func ref(_ id: ProviderID, _ model: String = "default") -> ModelRef { ModelRef(provider: id, model: model, account: nil) }
    private func reading(_ id: ProviderID, _ used: Double, minutes: Int? = 300, resets: TimeInterval? = 3600, age: TimeInterval = 60) -> LimitWarning.Reading {
      .init(provider: id, used: used, minutes: minutes, resets: resets.map { now.addingTimeInterval($0) }, readAt: now.addingTimeInterval(-age))
    }
    private func provider(_ id: ProviderID, ready: Bool = true, network: Bool = true)
      -> DetectedProvider
    {
      DetectedProvider(
        id: id, availability: ready ? .ready : .notInstalled, executable: nil,
        capabilities: ProviderCapabilities(
          tools: true, streaming: true, vision: false, realtimeVoice: false,
          contextWindowTokens: 32_000, needsNetwork: network, needsLogin: false))
    }
    private func plan(_ settings: EngineSettings, choice: ModelRef? = nil, _ ids: [ProviderID]) async -> FallbackPlan? {
      await ModelRouter(table: .default, triage: KeywordTriage(), overrides: [:], settings: settings).plan(
        for: RouteRequest(text: "oi", agent: AgentRef(role: .chomp, id: "a", project: nil), isVoice: false, online: true, userChoice: choice),
        available: ids.map { provider($0) })
    }

    @Test("G31.23 avisa em 80% na janela curta e 90% na semana, só com leitura válida")
    func warnsNearTheEnd() {
      func warn(_ item: LimitWarning.Reading) -> Bool { LimitWarning.current([item], using: nil, now: now) != nil }
      #expect(!warn(reading(.codex, 79)))
      #expect(warn(reading(.codex, 80)))
      #expect(!warn(reading(.codex, 89, minutes: 10080)))
      #expect(warn(reading(.codex, 90, minutes: 10080)))
      #expect(!warn(reading(.codex, 95, age: 3600)), "leitura velha")
      #expect(!warn(reading(.codex, 95, resets: -1)), "janela que já renovou")
      #expect(warn(reading(.claudeCode, 95, resets: nil)), "o Claude não informa a renovação")
    }

    @Test("G31.24 avisa sobre a IA desta conversa, não sobre outra")
    func followsTheConversation() {
      let all = [reading(.codex, 82), reading(.claudeCode, 97)]
      #expect(LimitWarning.current(all, using: .codex, now: now)?.used == 82)
      #expect(LimitWarning.current(all, using: nil, now: now)?.provider == .claudeCode)
      #expect(LimitWarning.current(all, using: .antigravity, now: now) == nil)
      #expect(LimitWarning.provider(choice: nil, answeredBy: "Claude Code (Opus), com Codex") == .claudeCode)
      #expect(LimitWarning.provider(choice: ref(.codex), answeredBy: "Claude Code") == .codex)
    }

    @Test("G31.25 fechado some nesta janela e volta uma vez em 95%")
    func dismissal() {
      func key(_ used: Int, _ resets: TimeInterval) -> String {
        LimitWarning(provider: .codex, used: used, minutes: 300, resets: Date(timeIntervalSince1970: 1_798_002_000 + resets)).key(now: now)
      }
      #expect(key(81, 0) == key(94, 20))
      #expect(key(94, 0) != key(95, 0))
      #expect(key(81, 0) != key(81, 18_000))
    }

    @Test("G31.26 a IA escolhida assume primeiro quando a conta acaba")
    func chosenBackupComesFirst() async {
      var settings = EngineSettings(); settings.afterLimit = [.claudeCode: ref(.antigravity, "gemini")]
      let ids: [ProviderID] = [.claudeCode, .codex, .antigravity]
      let plan = await plan(settings, choice: ref(.claudeCode, "opus"), ids)
      #expect(plan?.primary == ref(.claudeCode, "opus"))
      #expect(plan?.backups.first == ref(.antigravity, "gemini"))
      var ledger = RestLedger()
      ledger.record(ProviderFailure(cause: .usageLimit, message: "", resetsAt: now.addingTimeInterval(60)), for: ref(.claudeCode, "opus"), now: now)
      #expect(plan?.modelForNewTurn(ledger: ledger, now: now) == ref(.antigravity, "gemini"))
      #expect(plan?.modelForNewTurn(ledger: ledger, now: now.addingTimeInterval(61)) == ref(.claudeCode, "opus"), "volta quando renova")
    }

    @Test("G31.27 reserva desligada ou fora do ar não entra")
    func unusableBackup() async {
      var settings = EngineSettings(); settings.afterLimit = [.claudeCode: ref(.antigravity)]
      let missing = await plan(settings, choice: ref(.claudeCode), [.claudeCode, .codex])
      #expect(missing?.backups.contains { $0.provider == .antigravity } == false)
      settings.disabledProviders = [.antigravity]
      let off = await plan(settings, choice: ref(.claudeCode), [.claudeCode, .codex, .antigravity])
      #expect(off?.backups.contains { $0.provider == .antigravity } == false)
    }

    @Test("G31.28 ajustes gravados antes deste campo continuam valendo")
    func oldSettingsSurvive() throws {
      var settings = EngineSettings(disabledProviders: [.gemini], defaultModel: [.openAI: "x"])
      let data = try JSONEncoder().encode(settings)
      #expect(!String(decoding: data, as: UTF8.self).contains("afterLimit"))
      #expect(try JSONDecoder().decode(EngineSettings.self, from: data) == settings)
      settings.afterLimit = [.codex: ref(.claudeCode, "sonnet")]
      #expect(try JSONDecoder().decode(EngineSettings.self, from: JSONEncoder().encode(settings)) == settings)
    }

    @Test("G31.29 o texto diz a IA, o limite e a hora")
    func words() {
      var utc = Calendar(identifier: .gregorian); utc.timeZone = .gmt
      let day = Date(timeIntervalSince1970: 1_798_156_800)
      let item = LimitWarning(provider: .codex, used: 95, minutes: 300, resets: day.addingTimeInterval(19 * 3600))
      #expect(item.title(false) == "Codex: 95% do limite de 5 horas")
      #expect(item.renewal(false, now: day, calendar: utc) == "Renova às 19:00")
      #expect(LimitWarning(provider: .claudeCode, used: 100, minutes: 10080, resets: nil).title(false) == "Claude Code: limite da semana esgotado")
    }
  }
}
