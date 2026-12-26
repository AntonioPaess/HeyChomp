import Foundation
import Testing

extension LogicTests {
  @Suite(.tags(.engine))
  struct EngineRouterTests {
    private func ref(_ id: ProviderID) -> ModelRef {
      ModelRef(provider: id, model: "default", account: nil)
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

    private func request(
      _ text: String = "escreve o roteiro", role: AgentRole = .chomp, voice: Bool = false,
      online: Bool = true, choice: ModelRef? = nil
    ) -> RouteRequest {
      RouteRequest(
        text: text, agent: AgentRef(role: role, id: "a", project: nil), isVoice: voice,
        online: online, userChoice: choice)
    }

    private func router(overrides: [AgentRole: [ModelRef]] = [:]) -> ModelRouter {
      ModelRouter(table: .default, triage: KeywordTriage(), overrides: overrides)
    }

    @Test("G31.18 palavras levam ao tipo certo")
    func keywordTriage() async {
      let triage = KeywordTriage()
      let cases: [(String, TaskKind)] = [
        ("escreve o roteiro do vídeo", .script),
        ("corrige esse bug no Swift", .code),
        ("resume esse e-mail", .summary),
        ("o que tem na minha tela?", .screen),
        ("oi", .chat),
      ]
      for (text, kind) in cases {
        #expect(await triage.classify(text) == kind, "\(text)")
      }
    }

    @Test("G31.19 o plano segue a tabela, só com provedores prontos")
    func planFollowsTable() async {
      let available = [
        provider(.gemini, ready: false), provider(.claudeCode), provider(.ollama, network: false),
      ]
      let table = RoutingTable(
        version: 1, routes: [.script: [ref(.gemini), ref(.claudeCode), ref(.ollama)]])
      let plan = await ModelRouter(table: table, triage: KeywordTriage(), overrides: [:])
        .plan(for: request(), available: available)
      #expect(plan?.primary == ref(.claudeCode))
      #expect(plan?.backups == [ref(.ollama)])
    }

    @Test("G31.20 a escolha do usuário e as preferências do agente vêm antes da tabela")
    func userChoiceAndOverrides() async {
      let available = [
        provider(.gemini), provider(.claudeCode), provider(.codex), provider(.ollama, network: false),
      ]
      let chosen = await router().plan(for: request(choice: ref(.codex)), available: available)
      #expect(chosen?.primary == ref(.codex))
      // Depois da rota do tipo vem a geral.
      #expect(chosen?.backups == [ref(.gemini), ref(.claudeCode), ref(.ollama)])

      let overridden = await router(overrides: [.ada: [ref(.codex), ref(.claudeCode)]])
        .plan(
          for: request("corrige esse bug", role: .ada), available: available)
      #expect(overridden?.primary == ref(.codex))
      #expect(overridden?.backups == [ref(.claudeCode), ref(.ollama)])
    }

    @Test("G33.74 modelo privado escolhido à mão responde sozinho ou não responde")
    func privateChoiceStays() async {
      let available = [provider(.codex), provider(.claudeCode), provider(.applePCC), provider(.ollama, network: false)]
      for id in [ProviderID.applePCC, .ollama] {
        let plan = await router().plan(for: request(choice: ref(id)), available: available)
        #expect(plan == FallbackPlan(primary: ref(id), backups: [], exclusive: true))
      }
      // Fora do ar: sem plano, em vez de ir para o Codex.
      #expect(await router().plan(for: request(choice: ref(.appleOnDevice)), available: available) == nil)
    }

    @Test("G33.48 pedido especial usa a rota geral quando a dele não tem provedor pronto",
      arguments: ["corrige esse bug", "escreve o roteiro", "pesquisa isso", "o que tem na minha tela?"])
    func generalRouteClosesEveryPlan(text: String) async {
      let plan = await router().plan(for: request(text), available: [provider(.ollama, network: false)])
      #expect(plan?.primary == ref(.ollama))
    }

    @Test("G31.21 offline só usa o que não precisa de rede")
    func offlineOnlyLocal() async {
      let available = [
        provider(.appleOnDevice, network: false), provider(.claudeCode),
        provider(.ollama, network: false),
      ]
      let plan = await router().plan(for: request("oi", online: false), available: available)
      #expect(plan?.primary == ref(.appleOnDevice))
      // Sem rede, o modelo local do Ollama é a reserva do chat.
      #expect(plan?.backups == [ref(.ollama)])

      let none = await router().plan(
        for: request(online: false), available: [provider(.claudeCode), provider(.gemini)])
      #expect(none == nil)
    }

    @Test("G31.22 a tabela empacotada decodifica e cobre todos os tipos")
    func bundledTableCoversEveryKind() throws {
      let data = try JSONEncoder().encode(RoutingTable.default)
      let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
      #expect(object["routes"] is [String: Any])
      let decoded = try JSONDecoder().decode(RoutingTable.self, from: data)
      #expect(decoded == RoutingTable.default)
      for kind in TaskKind.allCases {
        #expect(decoded.routes[kind]?.isEmpty == false, "\(kind)")
      }
    }

    @Test("G31.22b a voz usa a rota de voz")
    func voiceUsesVoiceRoute() async {
      var router = router()
      router.settings.defaultModel[.openAI] = "gpt-realtime"
      let plan = await router.plan(
        for: request("corrige esse bug", voice: true),
        available: [provider(.openAI), provider(.codex)])
      #expect(plan?.primary == ModelRef(provider: .openAI, model: "gpt-realtime", account: nil))
    }
  }
}
