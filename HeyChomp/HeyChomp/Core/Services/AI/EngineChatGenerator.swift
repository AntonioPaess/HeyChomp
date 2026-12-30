import Foundation

/// O que o gerador de chat precisa do host do motor (e o que os testes simulam).
@MainActor protocol EngineChatHosting: AnyObject {
  func turn(
    _ text: String, agent: AgentRef, transcript: [TranscriptEntry], instructions: String,
    conversationID: String?, userChoice: ModelRef?
  ) async -> AsyncStream<EngineEvent>
  func turn(
    _ text: String, agent: AgentRef, transcript: [TranscriptEntry], instructions: String,
    conversationID: String?, userChoice: ModelRef?, attached: TurnAttachments
  ) async -> AsyncStream<EngineEvent>
  func respond(_ key: String, allow: Bool, always: Bool) async
  /// Modelos que o usuário pode escolher na conversa.
  func modelOptions() async -> [ModelRef]
  /// Os que não podem ser escolhidos agora, com o motivo.
  func unavailableModels() -> [UnavailableModel]
  /// Especialistas que ajudaram desde a última chamada; esvazia a lista.
  func takeHelpers() -> [String]
  /// Algum provedor pode responder agora.
  var hasReadyProvider: Bool { get }
  func refreshProviders() async
}

extension EngineChatHosting {
  /// Turnos de grupo e de especialista já guardam os anexos no próprio host.
  func turn(
    _ text: String, agent: AgentRef, transcript: [TranscriptEntry], instructions: String,
    conversationID: String?, userChoice: ModelRef?, attached: TurnAttachments
  ) async -> AsyncStream<EngineEvent> {
    await turn(
      text, agent: agent, transcript: transcript, instructions: instructions,
      conversationID: conversationID, userChoice: userChoice)
  }
  var hasReadyProvider: Bool { true }
  func refreshProviders() async {}
  func modelOptions() async -> [ModelRef] { [] }
  func unavailableModels() -> [UnavailableModel] { [] }
  func takeHelpers() -> [String] { [] }
}

struct UnavailableModel: Equatable, Sendable {
  enum Reason: Equatable, Sendable { case off, login, missing, other(String) }
  var provider: ProviderID
  var reason: Reason
}

/// Gerador de chat sobre o motor de agentes (preferência `useAgentEngine`).
@MainActor final class EngineChatGenerator: LocalChatGenerating {
  static var expiredNotice: String { tr("Pedido expirou sem resposta.", "The request expired without an answer.") }

  static func switchNotice(_ from: ModelRef, _ cause: FailureCause, _ to: ModelRef) -> String {
    tr("\(TurnRunner.name(from)) não respondeu (\(causeText(cause))). Quem respondeu foi \(TurnRunner.name(to)).", "\(TurnRunner.name(from)) didn't answer (\(causeText(cause))). \(TurnRunner.name(to)) answered instead.")
  }

  static var noProvider: String { tr("Nenhum provedor pronto. Abra Provedores.", "No provider ready. Open AI models in Settings.") }

  let host: any EngineChatHosting
  private let center: EnginePermissionCenter
  /// Modelo escolhido para a conversa (id do chat); `nil` deixa o motor rotear.
  var userChoice: (@MainActor (String) -> ModelRef?)?
  private let instructions: @MainActor (LocalChatPersona) async -> String
  private let attachments: AttachmentStore
  /// O que o agente faz agora; ligado por quem mostra o personagem.
  var onGesture: (@MainActor (WorkGesture) -> Void)?
  /// Cada passo, para quem acompanha a equipe.
  var onStep: (@MainActor (WorkStep) -> Void)?
  var onStepEnd: (@MainActor (_ id: String, _ failed: Bool) -> Void)?
  /// Quem escreveu a última resposta entregue.
  private(set) var answeredBy: String?
  private(set) var answeredModel: ModelRef?
  /// Para onde vai o registro do que a equipe fez e consumiu; ligado pelo app.
  static var record: (@MainActor (_ use: GroupUse, _ persona: LocalChatPersona, _ request: String, _ answer: String, _ failed: Bool, _ from: String?, _ conversation: String?) -> Void)?
  /// Vazio: não registra. `""`: pedido direto da pessoa. Um id: quem passou o trabalho.
  var reports: String?
  /// Como o registro escreve a resposta, quando ela não é texto para ler.
  var tidy: ((String) -> String)?
  /// A conversa que o registro acompanha; no trabalho passado adiante, a de quem pediu.
  var conversation: String?

  init(
    host: any EngineChatHosting, center: EnginePermissionCenter = .shared, attachments: AttachmentStore = .shared,
    instructions: @MainActor @escaping (LocalChatPersona) async -> String
  ) {
    self.host = host
    self.attachments = attachments
    self.center = center
    self.instructions = instructions
  }

  static func production() -> EngineChatGenerator {
    let generator = EngineChatGenerator(host: EngineHost.shared, instructions: productionInstructions)
    generator.reports = ""
    return generator
  }

  /// Mesma persona do chat da Apple (`AppleLocalChatEngine`), sem o contexto do app: o modelo
  /// pode ser de fora, e dados pessoais só saem pela ferramenta que pede permissão (spec §9.5).
  static func productionInstructions(_ persona: LocalChatPersona) async -> String {
    let coordinator = SpatialAssistantCoordinator.activeInstance
    let github = persona == .ada ? await GitHubTools.live?.ready() == true : false
    return AdaAgentInstructions.make(persona: persona, githubConnected: github)
      + "\n" + CompanionSpecialistInstructions.make(persona, language: coordinator?.responseLanguage)
      + "\n" + AdaAgentInstructions.plainReply
      + "\nAgora: \(Date().formatted(.iso8601.timeZone(separator: .colon))), fuso \(TimeZone.current.identifier)."
      + (persona == .ada
        ? "\nPara ler commits, issues, mudanças de um PR ou arquivos de um repositório, use github_read. Conectar é na página da Ada, botão Conectar GitHub." : "")
      + (persona == .sig
        ? "\nQuando o pedido for da área de um especialista, passe a ele com ask_agent em vez de responder de cabeça, e junte as respostas numa só. Se o pedido tiver duas áreas, chame os dois; se um depender do outro, leve o resultado do primeiro no pedido do segundo. Quem decide o especialista é o assunto, não o nome que o usuário disse: se ele citar a pessoa errada (treino ou sono com a Ada, dinheiro com o Gantt), chame quem cuida daquilo e corrija em uma frase curta, sem sermão." : "")
      + (![.sig, .rita].contains(persona)
        ? "\nSaúde, sono e treinos são da Rita, e você não alcança esses dados. Se perguntarem isso a você, diga em uma frase que é com ela." : "")
      // Nome e gostos vêm da apresentação, que avisa que vão para a IA conectada.
      + AboutPerson(.standard).instruction + DisplayUnits(defaults: .standard).instruction
      + "\nDados do app (agenda, tarefas, gastos, saúde) não vêm nesta mensagem. Quando precisar deles,"
      + " chame specialist_context com query \"\(persona.rawValue)\". Sem o resultado, diga que não consultou."
  }

  var readiness: LocalChatReadiness {
    host.hasReadyProvider ? .available : .unavailable(Self.noProvider)
  }
  func refreshProviders() async { await host.refreshProviders() }
  var modelName: String { tr("Motor de agentes", "Agent engine") }
  func modelOptions() async -> [ModelRef] { await host.modelOptions() }
  func unavailableModels() -> [UnavailableModel] { host.unavailableModels() }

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
    // Um arquivo anexado com a IA privada escolhida só vai para outra se a pessoa anexar de novo.
    var files = history.filter { $0.role == .user }.map { $0.attachments ?? [] }
    var held: [String] = []
    if !(choice.map { ModelRouter.privateProviders.contains($0.provider) } ?? false), files.last?.isEmpty == true {
      held = (files.suffix(AttachmentStore.reach).last { !$0.isEmpty } ?? []).filter { $0.onlyPrivate == true }.map(\.name)
      for index in files.indices { files[index].removeAll { $0.onlyPrivate == true } }
    }
    let stream = await host.turn(
      history[last].text, agent: agent, transcript: Array(transcript),
      instructions: await instructions(persona), conversationID: history.first?.id, userChoice: choice,
      attached: attachments.recent(files))

    var text = ""
    answeredBy = nil
    answeredModel = nil
    _ = host.takeHelpers()
    var current: ModelRef?
    var use = GroupUse()
    let since = Date()
    func report(_ answer: String, failed: Bool) {
      guard let reports else { return }
      use.model = current
      use.seconds = Date().timeIntervalSince(since)
      Self.record?(use, persona, history[last].text, answer, failed, reports.isEmpty ? nil : reports, conversation ?? history.first?.id)
    }
    var left: (model: ModelRef, cause: FailureCause)?, took: ModelRef?
    var notes: [String] = []
    if !held.isEmpty { notes.append(Self.heldNotice(held)) }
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
      case .started(let model):
        text = ""
        current = model
        onGesture?(.thinking)
      case .text(let delta):
        text += delta
        onSnapshot(text)
        onGesture?(.answering)
      case .switched(let from, let to, let cause):
        // Várias trocas no mesmo pedido viram uma linha: quem a pessoa escolheu, por que saiu e quem respondeu.
        let first = left ?? (model: from, cause: cause)
        left = first; took = to
      case .waiting(let reason, _):
        onSnapshot(reason)
      case .model: break
      case .step(let step): onStep?(step)
      case .stepEnded(let id, let failed): onStepEnd?(id, failed)
      case .tool(let use): onGesture?(use.map { WorkGesture(tool: $0.name, agent: $0.agent) } ?? .thinking)
      case .permission(let request):
        onGesture?(.asking)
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
      case .spent(let model, let spend): use.spent.append(.init(model: model, spend: spend))
      case .finished(let answer, _):
        final = answer.isEmpty ? text : answer
      case .failed(let message):
        if !Task.isCancelled { report(message, failed: true) }
        throw LocalChatError.generationFailed(message)
      }
    }
    try Task.checkCancellation()
    guard let final else {
      throw LocalChatError.generationFailed(tr("O motor encerrou sem resposta.", "The engine ended without an answer."))
    }
    answeredModel = current
    report(tidy?(final) ?? final, failed: false)
    let helpers = host.takeHelpers()
    answeredBy = current.map { TurnRunner.name($0) + (helpers.isEmpty ? "" : ", com \(helpers.formatted(.list(type: .and).locale(AppLanguage.locale)))") }
    if let left, let took, took != left.model { notes.append(Self.switchNotice(left.model, left.cause, took)) }
    if final.utf8.count > Self.maxAnswerBytes { notes.append(Self.cutNotice) }
    let answer = Self.clip(final)
    return notes.isEmpty ? answer : answer + "\n\n" + notes.joined(separator: "\n")
  }

  /// A conversa guarda até 16 KB por mensagem; sobra espaço para os avisos.
  static let maxAnswerBytes = 15_000
  static func heldNotice(_ names: [String]) -> String {
    {
      let list = names.formatted(.list(type: .and).locale(AppLanguage.locale))
      return tr("Não mandei \(list) para esta IA: você anexou com uma IA privada. Anexe de novo se quiser mandar.", "I didn't send \(list) to this AI: you attached it for a private AI. Attach it again if you want to send it.")
    }()
  }
  static var cutNotice: String { tr("Resposta cortada: passou do tamanho que a conversa guarda.", "Answer cut: it was longer than the conversation can keep.") }

  static func clip(_ text: String) -> String {
    guard text.utf8.count > maxAnswerBytes else { return text }
    var end = text.utf8.index(text.startIndex, offsetBy: maxAnswerBytes)
    while end.samePosition(in: text) == nil { end = text.utf8.index(before: end) }
    return String(text[..<end])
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
    case .usageLimit: tr("limite de uso", "usage limit")
    case .noCredit: tr("sem crédito", "out of credit")
    case .rateLimit: tr("limite de taxa", "rate limit")
    case .overloaded: tr("provedor sobrecarregado", "provider overloaded")
    case .authentication: tr("precisa entrar de novo", "needs you to sign in again")
    case .network: tr("falha de rede", "network error")
    case .timeout: tr("sem resposta a tempo", "no answer in time")
    case .startFailure: tr("falha ao iniciar", "failed to start")
    case .refusal: tr("recusa", "declined")
    case .outputLimit: tr("limite de saída", "output limit")
    case .contextLimit: tr("conversa grande demais", "conversation too long")
    case .notReady: tr("ainda não está pronto neste Mac", "not ready on this Mac yet")
    case .unknown: tr("falha desconhecida", "unknown error")
    }
  }
}
