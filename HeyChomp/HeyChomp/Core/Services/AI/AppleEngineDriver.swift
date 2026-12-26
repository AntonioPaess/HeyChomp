import Foundation
import FoundationModels

/// Erros que o gerador da Apple entrega ao driver (o driver não conhece o FoundationModels).
enum AppleEngineError: Error, Equatable {
  case unavailable(String)
  case contextWindowExceeded
  /// Limite de uso do Private Cloud Compute, com a hora em que volta (se a Apple disser).
  case usageLimit(resetsAt: Date?)
  case network
  case rateLimited(resetsAt: Date?)
  case timeout
  case refused
  /// Erro que a Apple não explica: guarda domínio e código para dar para investigar.
  case other(String)

  /// Lê o erro do FoundationModels, inclusive a causa escondida dentro dele.
  static func from(_ error: any Error) -> AppleEngineError {
    if let known = error as? AppleEngineError { return known }
    if #available(macOS 27.0, *), let model = error as? LanguageModelError {
      switch model {
      case .contextSizeExceeded: return .contextWindowExceeded
      case .rateLimited(let limit): return .rateLimited(resetsAt: limit.resetDate)
      case .guardrailViolation, .refusal: return .refused
      case .timeout: return .timeout
      case .unsupportedLanguageOrLocale: return .unavailable(tr("O modelo da Apple não aceita este idioma.", "Apple's model doesn't support this language."))
      default: break
      }
    }
    return from(chain: chain(error as NSError))
  }

  /// O filtro de segurança da Apple roda no Mac antes de cada resposta, até no Private Cloud.
  static func from(chain: [String]) -> AppleEngineError {
    if chain.contains(where: { $0.contains("SensitiveContentAnalysisML") }) {
      return .unavailable(
        tr("O filtro de segurança da Apple não conseguiu rodar neste Mac. O Apple Intelligence ainda está sendo preparado.", "Apple's safety filter couldn't run on this Mac. Apple Intelligence is still being prepared."))
    }
    return .other(chain.last ?? "sem detalhe")
  }

  /// "domínio código" de cada nível, de fora para dentro.
  static func chain(_ error: NSError, depth: Int = 0) -> [String] {
    let inner = depth < 8 ? error.underlyingErrors.flatMap { chain($0 as NSError, depth: depth + 1) } : []
    return ["\(error.domain) \(error.code)"] + inner
  }
}

/// Gera texto no modelo da Apple. Cada item do stream é o texto completo até agora.
protocol AppleTextGenerating: Sendable {
  func stream(instructions: String, prompt: String, tools: ToolSession?)
    -> AsyncThrowingStream<String, Error>
}

/// Ponte entre o `ToolSession` do motor e a ferramenta única registrada no modelo da Apple.
enum AppleToolBridge {
  /// Uma linha `- nome: descrição (parâmetros: chaves)` por ferramenta.
  static func describe(_ specs: [EngineToolSpec]) -> String {
    specs.map { spec in
      var keys: [String] = []
      if case .object(let root) = spec.parameters, case .object(let properties)? = root["properties"] {
        keys = properties.keys.sorted()
      }
      return "- \(spec.name): \(spec.description) (parâmetros: \(keys.joined(separator: ", ")))"
    }.joined(separator: "\n")
  }

  static func forward(_ session: ToolSession, tool: String, input: String) async -> String {
    await session.call(tool, argumentsJSON: input.isEmpty ? "{}" : input)
  }
}

/// Ferramenta do FoundationModels que repassa as chamadas ao `ToolSession`, que já tem o
/// limite de chamadas, a permissão e a redação de segredos.
@available(macOS 27.0, *)
private struct HeyChompModelTool: Tool {
  let name = "heychomp_tools"
  let description: String
  let session: ToolSession

  init(session: ToolSession) {
    self.session = session
    self.description =
      "Ferramentas reais do HeyChomp.\n" + AppleToolBridge.describe(session.specs)
  }

  @Generable struct Arguments {
    @Guide(description: "Nome exato da ferramenta") var tool: String
    @Guide(description: "Argumentos em JSON, por exemplo {\"query\":\"Recife\"}") var input: String
  }

  func call(arguments: Arguments) async throws -> String {
    try Task.checkCancellation()
    let result = await AppleToolBridge.forward(session, tool: arguments.tool, input: arguments.input)
    try Task.checkCancellation()
    return result
  }
}

/// Modelo no dispositivo ou, com `cloud`, o modelo da Apple no Private Cloud Compute.
struct SystemAppleTextGenerator: AppleTextGenerating {
  private let cloud: Bool
  init(cloud: Bool = false) { self.cloud = cloud }

  @available(macOS 27.0, *)
  private static func session(
    _ model: some LanguageModel, instructions: String, tools: ToolSession?
  ) -> LanguageModelSession {
    if let tools, !tools.specs.isEmpty {
      return LanguageModelSession(
        model: model, tools: [HeyChompModelTool(session: tools)], instructions: instructions)
    }
    return LanguageModelSession(model: model, instructions: instructions)
  }

  func stream(instructions: String, prompt: String, tools: ToolSession?)
    -> AsyncThrowingStream<String, Error>
  {
    AsyncThrowingStream { continuation in
      guard #available(macOS 27.0, *) else {
        continuation.finish(
          throwing: AppleEngineError.unavailable(tr("O modelo da Apple exige o macOS 27 ou mais novo.", "Apple's model needs macOS 27 or later.")))
        return
      }
      let task = Task {
        if let problem = cloud ? AppleModelStatus.pccProblem() : AppleModelStatus.modelProblem() {
          continuation.finish(throwing: AppleEngineError.unavailable(problem))
          return
        }
        do {
          let session =
            cloud
            ? Self.session(PrivateCloudComputeLanguageModel(), instructions: instructions, tools: tools)
            : Self.session(SystemLanguageModel.default, instructions: instructions, tools: tools)
          for try await snapshot in session.streamResponse(to: prompt) {
            try Task.checkCancellation()
            continuation.yield(snapshot.content)
          }
          continuation.finish()
        } catch let error as PrivateCloudComputeLanguageModel.Error {
          switch error {
          case .quotaLimitReached(let limit):
            continuation.finish(throwing: AppleEngineError.usageLimit(resetsAt: limit.resetDate))
          case .networkFailure: continuation.finish(throwing: AppleEngineError.network)
          default:
            continuation.finish(
              throwing: AppleEngineError.unavailable(tr("O Private Cloud Compute não respondeu agora.", "Private Cloud Compute didn't answer just now.")))
          }
        } catch {
          continuation.finish(throwing: error is CancellationError ? error : AppleEngineError.from(error))
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }
}

/// Driver do modelo da Apple (aparelho ou Private Cloud): converte snapshots em deltas de texto.
struct AppleEngineDriver: ProviderDriver {
  let provider: ProviderID
  private let generator: any AppleTextGenerating

  init(generator: any AppleTextGenerating, provider: ProviderID = .appleOnDevice) {
    self.generator = generator
    self.provider = provider
  }

  func toolResult(_ key: String, allowed: Bool) async {}

  func run(_ input: DriverTurnInput) -> AsyncStream<DriverEvent> {
    let (stream, continuation) = AsyncStream<DriverEvent>.makeStream(bufferingPolicy: .unbounded)
    let task = Task {
      let terminal = await self.execute(input) { continuation.yield($0) }
      continuation.yield(terminal)
      continuation.finish()
    }
    continuation.onTermination = { _ in task.cancel() }
    return stream
  }

  private static func prompt(_ input: DriverTurnInput) -> String {
    prompt(input, history: input.history)
  }

  private static func prompt(_ input: DriverTurnInput, history: [TranscriptEntry]) -> String {
    let block = ConversationWindow.block(history)
    return block.isEmpty ? input.fullText : block + "\n\n" + input.fullText
  }

  private func execute(_ input: DriverTurnInput, emit: @Sendable (DriverEvent) -> Void) async -> DriverEvent {
    var system = input.instructions
    if let handoff = input.handoff, !handoff.isEmpty { system += "\n\n" + handoff }
    // Estouro antes de qualquer texto: tenta com metade da conversa e depois sem ela.
    var history = input.history
    while true {
      let outcome = await stream(input, system: system, history: history, emit: emit)
      guard case .overflow(let started) = outcome else {
        if case .done(let event) = outcome { return event }
        continue
      }
      if !started, !history.isEmpty, !Task.isCancelled {
        history = Array(history.suffix(history.count / 2))
        continue
      }
      return .failed(
        ProviderFailure(
          cause: .contextLimit, message: tr("O pedido passou da janela de contexto do modelo da Apple.", "The request is larger than the context window of Apple's model."),
          resetsAt: nil))
    }
  }

  private enum Outcome {
    case done(DriverEvent)
    /// Estouro da janela; `started` diz se já saiu texto.
    case overflow(started: Bool)
  }

  private func stream(
    _ input: DriverTurnInput, system: String, history: [TranscriptEntry],
    emit: @Sendable (DriverEvent) -> Void
  ) async -> Outcome {
    var full = ""
    do {
      for try await snapshot in generator.stream(
        instructions: system, prompt: Self.prompt(input, history: history), tools: input.tools) {
        if Task.isCancelled {
          return .done(.failed(ProviderFailure(cause: .unknown, message: "Cancelado.", resetsAt: nil)))
        }
        // Só cresce por prefixo; uma reescrita do início fica para o texto final.
        if snapshot.hasPrefix(full) {
          let delta = String(snapshot.dropFirst(full.count))
          if !delta.isEmpty { emit(.text(delta)) }
        }
        full = snapshot
      }
    } catch let error as AppleEngineError {
      switch error {
      case .contextWindowExceeded:
        return .overflow(started: !full.isEmpty)
      case .unavailable(let message):
        return .done(.failed(ProviderFailure(cause: .notReady, message: message, resetsAt: nil)))
      case .usageLimit(let date):
        return .done(
          .failed(
            ProviderFailure(
              cause: .usageLimit, message: tr("O limite de uso do Private Cloud Compute acabou por agora.", "The Private Cloud Compute usage limit is used up for now."),
              resetsAt: date)))
      case .network:
        return .done(
          .failed(
            ProviderFailure(
              cause: .network, message: tr("Sem conexão com o Private Cloud Compute.", "No connection to Private Cloud Compute."), resetsAt: nil)))
      case .rateLimited(let date):
        return .done(
          .failed(
            ProviderFailure(cause: .rateLimit, message: tr("Muitos pedidos seguidos ao modelo da Apple.", "Too many requests in a row to Apple's model."), resetsAt: date)))
      case .timeout:
        return .done(
          .failed(ProviderFailure(cause: .timeout, message: tr("O modelo da Apple demorou demais.", "Apple's model took too long."), resetsAt: nil)))
      case .refused:
        return .done(
          .failed(ProviderFailure(cause: .refusal, message: tr("O modelo da Apple recusou este pedido.", "Apple's model declined this request."), resetsAt: nil)))
      case .other(let detail):
        return .done(
          .failed(ProviderFailure(cause: .unknown, message: tr("Falha no modelo da Apple (\(detail)).", "Apple's model failed (\(detail))."), resetsAt: nil)))
      }
    } catch {
      return .done(
        .failed(
          ProviderFailure(
            cause: .unknown, message: tr("Falha no modelo da Apple.", "Apple's model failed."), resetsAt: nil)))
    }
    if full.isEmpty {
      return .done(
        .failed(
          ProviderFailure(
            cause: .startFailure, message: tr("O modelo da Apple não devolveu resposta.", "Apple's model returned no answer."), resetsAt: nil)))
    }
    return .done(.finished(full))
  }
}

/// Estado real dos modelos da Apple neste Mac, em palavras para a tela.
enum AppleModelStatus {
  static func modelProblem() -> String? {
    guard #available(macOS 27.0, *) else { return tr("O modelo da Apple exige o macOS 27 ou mais novo.", "Apple's model needs macOS 27 or later.") }
    switch SystemLanguageModel.default.availability {
    case .available: return nil
    case .unavailable(.appleIntelligenceNotEnabled): return tr("Ligue o Apple Intelligence nos Ajustes do Sistema.", "Turn on Apple Intelligence in System Settings.")
    case .unavailable(.modelNotReady): return tr("O Mac ainda está preparando o modelo da Apple.", "Your Mac is still preparing Apple's model.")
    case .unavailable(.deviceNotEligible): return tr("Este Mac não tem o Apple Intelligence.", "This Mac doesn't have Apple Intelligence.")
    case .unavailable: return tr("O modelo da Apple não está disponível agora.", "Apple's model isn't available right now.")
    }
  }

  static func pccProblem() -> String? {
    guard #available(macOS 27.0, *) else { return tr("O Private Cloud Compute exige o macOS 27 ou mais novo.", "Private Cloud Compute needs macOS 27 or later.") }
    let model = PrivateCloudComputeLanguageModel()
    switch model.availability {
    case .available: break
    case .unavailable(.deviceNotEligible): return tr("Este Mac ou região não tem o Private Cloud Compute.", "This Mac or region doesn't have Private Cloud Compute.")
    case .unavailable(.systemNotReady): return tr("O Private Cloud Compute ainda não está pronto. Confira o Apple Intelligence e a rede.", "Private Cloud Compute isn't ready yet. Check Apple Intelligence and your network.")
    case .unavailable: return tr("O Private Cloud Compute não está disponível agora.", "Private Cloud Compute isn't available right now.")
    }
    if case .limitReached = model.quotaUsage.status { return tr("O limite de uso do Private Cloud Compute acabou por agora.", "The Private Cloud Compute usage limit is used up for now.") }
    return nil
  }
}
