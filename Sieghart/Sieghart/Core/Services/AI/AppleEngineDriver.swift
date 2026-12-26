import Foundation
import FoundationModels

/// Erros que o gerador da Apple entrega ao driver (o driver não conhece o FoundationModels).
enum AppleEngineError: Error, Equatable {
  case unavailable(String)
  case contextWindowExceeded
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

/// Modelo no dispositivo (`SystemLanguageModel.default`). Private Cloud Compute fica desligado.
struct SystemAppleTextGenerator: AppleTextGenerating {
  init() {}

  func stream(instructions: String, prompt: String, tools: ToolSession?)
    -> AsyncThrowingStream<String, Error>
  {
    AsyncThrowingStream { continuation in
      guard #available(macOS 27.0, *) else {
        continuation.finish(
          throwing: AppleEngineError.unavailable("O modelo da Apple exige o macOS 27 ou mais novo."))
        return
      }
      let task = Task {
        let model = SystemLanguageModel.default
        guard case .available = model.availability else {
          continuation.finish(
            throwing: AppleEngineError.unavailable(
              "O modelo da Apple no dispositivo não está disponível. Confira o Apple Intelligence."))
          return
        }
        do {
          let session: LanguageModelSession
          if let tools, !tools.specs.isEmpty {
            session = LanguageModelSession(
              model: model, tools: [HeyChompModelTool(session: tools)], instructions: instructions)
          } else {
            session = LanguageModelSession(model: model, instructions: instructions)
          }
          for try await snapshot in session.streamResponse(to: prompt) {
            try Task.checkCancellation()
            continuation.yield(snapshot.content)
          }
          continuation.finish()
        } catch let error as LanguageModelError {
          if case .contextSizeExceeded = error {
            continuation.finish(throwing: AppleEngineError.contextWindowExceeded)
          } else {
            continuation.finish(throwing: error)
          }
        } catch {
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }
}

/// Driver do modelo da Apple no dispositivo: converte snapshots em deltas de texto.
struct AppleEngineDriver: ProviderDriver {
  let provider: ProviderID = .appleOnDevice
  private let generator: any AppleTextGenerating

  init(generator: any AppleTextGenerating) { self.generator = generator }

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
    return block.isEmpty ? input.userText : block + "\n\n" + input.userText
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
          cause: .contextLimit, message: "O pedido passou da janela de contexto do modelo da Apple.",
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
        return .done(.failed(ProviderFailure(cause: .startFailure, message: message, resetsAt: nil)))
      }
    } catch {
      return .done(
        .failed(
          ProviderFailure(
            cause: .unknown, message: "Falha no modelo da Apple no dispositivo.", resetsAt: nil)))
    }
    if full.isEmpty {
      return .done(
        .failed(
          ProviderFailure(
            cause: .startFailure, message: "O modelo da Apple não devolveu resposta.", resetsAt: nil)))
    }
    return .done(.finished(full))
  }
}
