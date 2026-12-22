import Foundation

/// O que o gerador de chat precisa do host do motor (e o que os testes simulam).
@MainActor protocol EngineChatHosting: AnyObject {
  func turn(
    _ text: String, agent: AgentRef, transcript: [TranscriptEntry], instructions: String,
    conversationID: String?, userChoice: ModelRef?
  ) async -> AsyncStream<EngineEvent>
  func respond(_ key: String, allow: Bool, always: Bool) async
  /// Modelos que o usuário pode escolher na conversa.
  func modelOptions() async -> [ModelRef]
  /// Algum provedor pode responder agora.
  var hasReadyProvider: Bool { get }
  func refreshProviders() async
}

extension EngineChatHosting {
  var hasReadyProvider: Bool { true }
  func refreshProviders() async {}
  func modelOptions() async -> [ModelRef] { [] }
}

/// Gerador de chat sobre o motor de agentes (preferência `useAgentEngine`).
@MainActor final class EngineChatGenerator: LocalChatGenerating {
  static let expiredNotice = "Pedido expirou sem resposta."

  static let noProvider = "Nenhum provedor pronto. Abra Provedores."

  let host: any EngineChatHosting
  private let center: EnginePermissionCenter
  /// Modelo escolhido para a conversa (id do chat); `nil` deixa o motor rotear.
  var userChoice: (@MainActor (String) -> ModelRef?)?
  private let instructions: @MainActor (LocalChatPersona) async -> String

  init(
    host: any EngineChatHosting, center: EnginePermissionCenter = .shared,
    instructions: @MainActor @escaping (LocalChatPersona) async -> String
  ) {
    self.host = host
    self.center = center
    self.instructions = instructions
  }

  static func production() -> EngineChatGenerator {
    EngineChatGenerator(host: EngineHost.shared, instructions: productionInstructions)
  }

  /// Mesma persona do chat da Apple (`AppleLocalChatEngine`): instruções do agente, da
  /// especialidade e o contexto do app.
  static func productionInstructions(_ persona: LocalChatPersona) async -> String {
    let coordinator = SpatialAssistantCoordinator.activeInstance
    let context = coordinator?.specialistContextProvider?(persona) ?? "No app context connected."
    return AdaAgentInstructions.make(persona: persona, githubConnected: false)
      + "\n" + CompanionSpecialistInstructions.make(persona, language: coordinator?.responseLanguage)
      + "\n<actual_app_context>\n" + String(context.prefix(6500)) + "\n</actual_app_context>"
  }

  var readiness: LocalChatReadiness {
    host.hasReadyProvider ? .available : .unavailable(Self.noProvider)
  }
  func refreshProviders() async { await host.refreshProviders() }
  var modelName: String { "Motor de agentes" }
  func modelOptions() async -> [ModelRef] { await host.modelOptions() }

  func generate(
    history: [LocalChatMessage], persona: LocalChatPersona,
    onSnapshot: @escaping @MainActor (String) -> Void
  ) async throws -> String {
    guard let last = history.lastIndex(where: { $0.role == .user }) else {
      throw LocalChatError.emptyPrompt
    }
    let transcript = history[..<last].filter { $0.role != .system }.map {
      TranscriptEntry(id: $0.id, role: $0.role.rawValue, text: $0.text, date: $0.date)
    }
    let agent = AgentRef(role: Self.role(persona), id: persona.rawValue, project: nil)
    let choice = LocalChatExecutionContext.owner.flatMap { userChoice?($0.chatID) }
    let stream = await host.turn(
      history[last].text, agent: agent, transcript: Array(transcript),
      instructions: await instructions(persona), conversationID: history.first?.id, userChoice: choice)

    var text = ""
    var notes: [String] = []
    var final: String?
    // Turno encerrado ou cancelado: cartões que ficaram abertos somem.
    var asked: [String: Task<Void, Never>] = [:]
    func close(_ key: String) {
      asked.removeValue(forKey: key)?.cancel()
      center.expire(key)
    }
    defer { for key in Array(asked.keys) { close(key) } }
    for await event in stream {
      switch event {
      case .started:
        text = ""
      case .text(let delta):
        text += delta
        onSnapshot(text)
      case .switched(_, let to, let cause):
        notes.append("trocou para \(TurnRunner.name(to)): \(Self.causeText(cause))")
      case .waiting(let reason, _):
        onSnapshot(reason)
      case .permission(let request):
        // Fora do laço: o turno continua entregando eventos enquanto o cartão espera.
        let key = request.idempotencyKey
        asked[key] = Task { [center, host] in
          // Encerrado antes de o cartão abrir: não abre.
          guard !Task.isCancelled else { return }
          let answer = await center.ask(request)
          guard !Task.isCancelled else { return }
          await host.respond(key, allow: answer.allow, always: answer.always)
        }
      case .denied(let request, _):
        close(request.idempotencyKey)
        if !notes.contains(Self.expiredNotice) { notes.append(Self.expiredNotice) }
      case .finished(let answer, _):
        final = answer.isEmpty ? text : answer
      case .failed(let message):
        throw LocalChatError.generationFailed(message)
      }
    }
    try Task.checkCancellation()
    guard let final else {
      throw LocalChatError.generationFailed("O motor encerrou sem resposta.")
    }
    return notes.isEmpty ? final : final + "\n\n" + notes.joined(separator: "\n")
  }

  private static func role(_ persona: LocalChatPersona) -> AgentRole {
    switch persona {
    case .ada: .ada
    case .sig: .chomp
    case .rita: .rita
    case .gantt: .gantt
    case .elinor: .elinor
    case .toni: .toni
    }
  }

  private static func causeText(_ cause: FailureCause) -> String {
    switch cause {
    case .usageLimit: "limite de uso"
    case .noCredit: "sem crédito"
    case .rateLimit: "limite de taxa"
    case .overloaded: "provedor sobrecarregado"
    case .authentication: "precisa entrar de novo"
    case .network: "falha de rede"
    case .timeout: "sem resposta a tempo"
    case .startFailure: "falha ao iniciar"
    case .refusal: "recusa"
    case .outputLimit: "limite de saída"
    case .unknown: "falha desconhecida"
    }
  }
}
