import Foundation
import Testing

private struct DelegationEnvironment: EngineEnvironment {
  var homeDirectory = "/nonexistent-home"
  var searchPath: [String] = []
  var macOSSupportsFoundationModels: Bool { true }
  var pccEntitled = true
  func isExecutable(_ path: String) -> Bool { false }
  func fileExists(_ path: String) -> Bool { false }
  func localEndpointResponds(_ url: URL) async -> Bool { false }
  func hasStoredAPIKey(_ provider: ProviderID) -> Bool { false }
}
private struct DelegationNoProcess: EngineProcess {
  func start(
    executable: String, arguments: [String], environment: [String: String], workingDirectory: String?
  ) throws -> any EngineProcessHandle { throw EngineIOError.startFailed }
}
private struct DelegationNoHTTP: EngineHTTP {
  func stream(_ request: URLRequest) async throws -> (
    status: Int, headers: [String: String], lines: AsyncThrowingStream<String, Error>
  ) { throw EngineIOError.startFailed }
}
private final class DelegationKeychain: KeychainStore, @unchecked Sendable {
  func read(service: String, account: String) -> Data? { nil }
  func write(_ data: Data, service: String, account: String) throws {}
  func delete(service: String, account: String) throws {}
}

/// Modelo simulado: o Chomp chama o Gantt; o Gantt lê a agenda e responde com o que leu.
private final class TeamModel: AppleTextGenerating, @unchecked Sendable {
  private let lock = NSLock()
  private var _prompts: [String] = []
  private var _tools: [[String]] = []
  var prompts: [String] { lock.withLock { _prompts } }
  var tools: [[String]] { lock.withLock { _tools } }
  func stream(instructions: String, prompt: String, tools: ToolSession?) -> AsyncThrowingStream<String, Error> {
    lock.withLock {
      _prompts.append(prompt)
      _tools.append(tools?.specs.map(\.name) ?? [])
    }
    return AsyncThrowingStream { continuation in
      Task {
        if instructions.hasPrefix("sig") {
          let reply = await tools?.call("ask_agent", argumentsJSON: #"{"agent":"gantt","query":"Agenda de amanhã"}"#)
          continuation.yield("Chomp: \(reply ?? "")")
        } else {
          let read = await tools?.call("specialist_context", argumentsJSON: #"{"query":"gantt"}"#)
          continuation.yield("Gantt leu: \(read ?? "")")
        }
        continuation.finish()
      }
    }
  }
}

@MainActor private final class HostBox { var host: EngineHost? }

extension LogicTests {
  @Suite(.tags(.engine), .timeLimit(.minutes(1)))
  @MainActor struct EngineDelegationTests {
    private func run(choice: ModelRef?, allow: Bool) async throws -> (String, String?, TeamModel, TeamModel, [String]) {
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent("delegation-\(UUID().uuidString)")
      defer { try? FileManager.default.removeItem(at: directory) }
      let center = EnginePermissionCenter()
      let device = TeamModel(), cloud = TeamModel()
      let box = HostBox()
      let host = EngineHost(
        environment: DelegationEnvironment(), process: DelegationNoProcess(), http: DelegationNoHTTP(),
        secrets: KeychainEngineSecrets(store: DelegationKeychain()), apple: device, usage: nil,
        stateDirectory: directory, sleep: { try? await Task.sleep(for: $0) },
        tools: MacToolCatalog(consult: { who, question, work, request in
          await box.host?.consult(who, question: question, work: work, from: request, center: center, instructions: { $0.rawValue }) ?? ""
        }) { _, _, _, _ in "indevido" },
        delegatedTools: MacToolCatalog(delegated: true) { _, query, _, _ in "dentista às 15h (\(query))" },
        applePCC: cloud)
      box.host = host
      let generator = EngineChatGenerator(host: host, center: center, instructions: { $0.rawValue })
      generator.userChoice = { _ in choice }
      var asked: [String] = []
      let clerk = Task { @MainActor in
        while !Task.isCancelled {
          if let card = center.pending.first {
            asked.append("\(card.agent.id):\(card.tool)")
            center.answer(card.idempotencyKey, allow: allow, always: false)
          }
          try? await Task.sleep(for: .milliseconds(10))
        }
      }
      defer { clerk.cancel() }
      let history = [LocalChatMessage(role: .user, text: "Como está meu dia amanhã?")]
      let text = try await LocalChatExecutionContext.$owner.withValue(.init(chatID: "c", generationID: UUID())) {
        try await generator.generate(history: history, persona: .sig, onSnapshot: { _ in })
      }
      return (text, generator.answeredBy, device, cloud, asked)
    }

    @Test("G33.93 o Chomp passa o pedido, o Gantt lê a agenda com permissão própria e a resposta volta")
    func delegates() async throws {
      let (text, author, device, _, asked) = try await run(choice: nil, allow: true)
      #expect(text.contains("Gantt leu: dentista às 15h"))
      #expect(asked == ["gantt:specialist_context"])
      #expect(author?.contains(", com Gantt") == true)
      #expect(device.prompts == ["Como está meu dia amanhã?", "Agenda de amanhã"])
      #expect(device.tools.first?.contains("ask_agent") == true)
      #expect(device.tools.last?.contains("ask_agent") == false)
    }

    @Test("G33.94 permissão negada ao especialista: nada é lido e o Chomp fica sabendo")
    func denied() async throws {
      let (text, _, _, _, _) = try await run(choice: nil, allow: false)
      #expect(text.contains(ToolSession.denied))
      #expect(!text.contains("dentista"))
    }

    @Test("G33.95 modelo privado escolhido vale também para o especialista")
    func privateChoiceTravels() async throws {
      let pcc = ModelRef(provider: .applePCC, model: "default", account: nil)
      let (_, _, device, cloud, _) = try await run(choice: pcc, allow: true)
      #expect(cloud.prompts.count == 2)
      #expect(device.prompts.isEmpty)
    }

    @Test("G33.96 lembrete com data do modelo vira ação; data passada ou ausente não cria nada")
    func reminder() async {
      final class Box: @unchecked Sendable { var actions: [SpecialistAppAction] = [] }
      let box = Box()
      let catalog = MacToolCatalog(act: { box.actions.append($0); return "Verified result: ok" }) { _, _, _, _ in "texto" }
      let agent = AgentRef(role: .gantt, id: "gantt", project: nil)
      func remind(_ when: String) async -> ToolOutcome {
        await catalog.executor.execute(
          "add_reminder", arguments: ["query": .string("Pagar a luz"), "when": .string(when)], agent: agent,
          userText: "me lembra de pagar a luz amanhã cedo")
      }
      let good = await remind("2099-01-02T09:00")
      #expect(good.confirmed == true)
      guard case .addReminder(let title, let due)? = box.actions.first else { Issue.record("sem ação"); return }
      #expect(title == "Pagar a luz" && Calendar.current.component(.hour, from: due) == 9)
      #expect(await remind("2001-01-01T09:00").confirmed == false)
      #expect(await remind("amanhã").confirmed == false)
      #expect(box.actions.count == 1)
    }
  }
}
