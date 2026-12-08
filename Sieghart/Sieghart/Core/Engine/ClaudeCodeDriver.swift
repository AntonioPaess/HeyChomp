import Foundation

/// Driver do Claude Code pela CLI (`claude -p --output-format stream-json`). Um processo
/// por turno, encerrado no fim do turno ou no cancelamento. Só leitura (`--permission-mode
/// plan`): as aprovações da CLI ficam para a ponte MCP.
///
/// Opções da CLI conforme o brief; NÃO conferidas com `claude --help` (a CLI não está
/// instalada nesta máquina).
struct ClaudeCodeDriver: ProviderDriver {
  let provider: ProviderID = .claudeCode

  private let executable: String
  private let process: any EngineProcess
  private let clock: @Sendable () -> Date
  private let parentEnvironment: [String: String]

  init(
    executable: String, process: any EngineProcess,
    // Reservado para o cálculo de horários de liberação.
    clock: @Sendable @escaping () -> Date = Date.init,
    parentEnvironment: [String: String] = ProcessInfo.processInfo.environment
  ) {
    self.executable = executable
    self.process = process
    self.clock = clock
    self.parentEnvironment = parentEnvironment
  }

  /// Ambiente da CLI: PATH fixo e variáveis não secretas. Usa o login da própria CLI;
  /// `ANTHROPIC_API_KEY` e `CLAUDE_CODE_OAUTH_TOKEN` nunca passam.
  static func environment(parent: [String: String]) -> [String: String] {
    ChildEnvironment.build(parent: parent, allow: ["CLAUDE_CONFIG_DIR"])
  }

  static func arguments(for input: DriverTurnInput) -> [String] {
    var args = ["-p", "--output-format", "stream-json", "--verbose"]
    if input.model.model != "default" { args += ["--model", input.model.model] }
    args += ["--permission-mode", "plan"]
    return args
  }

  func toolResult(_ key: String, allowed: Bool) async {}

  func run(_ input: DriverTurnInput) -> AsyncStream<DriverEvent> {
    let (stream, continuation) = AsyncStream<DriverEvent>.makeStream(bufferingPolicy: .unbounded)
    let task = Task {
      // `nil` = cancelado pelo consumidor: termina sem falha espúria.
      if let terminal = await self.execute(input, emit: { continuation.yield($0) }) {
        continuation.yield(terminal)
      }
      continuation.finish()
    }
    continuation.onTermination = { _ in task.cancel() }
    return stream
  }

  private func execute(_ input: DriverTurnInput, emit: @Sendable (DriverEvent) -> Void) async
    -> DriverEvent?
  {
    let handle: any EngineProcessHandle
    do {
      handle = try process.start(
        executable: executable, arguments: Self.arguments(for: input),
        environment: Self.environment(parent: parentEnvironment),
        workingDirectory: input.workingDirectory)
    } catch {
      return Task.isCancelled ? nil : .failed(Self.failure("Falha ao iniciar o Claude Code."))
    }
    let outcome = await Self.consume(handle, input: input, emit: emit)
    // Um processo por turno: nunca fica rodando.
    await handle.terminate()
    return Task.isCancelled ? nil : outcome
  }

  private static func consume(
    _ handle: any EngineProcessHandle, input: DriverTurnInput,
    emit: @Sendable (DriverEvent) -> Void
  ) async -> DriverEvent {
    do {
      try await handle.write(prompt(input))
      // `claude -p` lê o stdin até o EOF.
      await handle.closeInput()
    } catch {
      return .failed(failure("Falha de rede ao escrever no Claude Code."))
    }
    var emitted = ""
    for await line in handle.lines {
      if Task.isCancelled { break }
      guard let packet = try? JSONDecoder().decode(AgentJSON.self, from: Data(line.utf8)),
        let type = packet["type"].string
      else {
        // Qualquer linha do turno prova que a CLI está viva.
        emit(.activity)
        continue
      }
      switch type {
      case "assistant":
        var spoke = false
        for block in packet["message"]["content"].array where block["type"].string == "text" {
          if let text = block["text"].string, !text.isEmpty {
            emitted += text
            spoke = true
            emit(.text(text))
          }
        }
        // Mensagem só com tool_use (ou raciocínio): sinal de vida sem texto.
        if !spoke { emit(.activity) }
      case "result":
        return result(packet, emitted: emitted)
      default:
        emit(.activity)
      }
    }
    if emitted.isEmpty {
      return .failed(
        ProviderFailure(
          cause: .startFailure, message: "O Claude Code encerrou sem responder.", resetsAt: nil))
    }
    return .failed(
      ProviderFailure(
        cause: .network, message: "O Claude Code parou no meio do turno (falha de rede).",
        resetsAt: nil))
  }

  private static func result(_ packet: AgentJSON, emitted: String) -> DriverEvent {
    let body = packet["result"].string ?? ""
    let subtype = packet["subtype"].string
    if packet["is_error"].bool == true || (subtype != nil && subtype != "success") {
      return .failed(errorFailure(body.isEmpty ? (subtype ?? "erro desconhecido") : body))
    }
    return .finished(body.isEmpty ? emitted : body)
  }

  /// Classifica pelo texto; `...|<epoch>` no fim traz o horário de liberação.
  private static func errorFailure(_ raw: String) -> ProviderFailure {
    var text = raw
    var resetsAt: Date?
    if let bar = raw.lastIndex(of: "|"),
      let epoch = TimeInterval(raw[raw.index(after: bar)...].trimmingCharacters(in: .whitespaces))
    {
      resetsAt = Date(timeIntervalSince1970: epoch)
      text = String(raw[..<bar])
    }
    var failure = FailureClassifier.classify(
      statusCode: nil, message: clip(SecretRedactor.redact(text), 500), resetsAt: nil)
    if failure.cause == .usageLimit || failure.cause == .rateLimit { failure.resetsAt = resetsAt }
    return failure
  }

  private static func failure(_ message: String) -> ProviderFailure {
    FailureClassifier.classify(statusCode: nil, message: message, resetsAt: nil)
  }

  private static func prompt(_ input: DriverTurnInput) -> String {
    [input.instructions, input.handoff ?? "", ConversationWindow.block(input.history), input.userText]
      .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
      .joined(separator: "\n\n")
  }

  private static func clip(_ text: String, _ limit: Int) -> String {
    text.count > limit ? String(text.prefix(limit)) + "…" : text
  }
}
