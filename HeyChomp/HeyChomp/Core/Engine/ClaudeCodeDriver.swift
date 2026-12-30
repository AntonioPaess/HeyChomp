import Foundation

/// Driver do Claude Code pela CLI (`claude -p --output-format stream-json`). Um processo
/// por turno, encerrado no fim do turno ou no cancelamento. Nada que mude o Mac roda pela
/// CLI: as ações passam pelas ferramentas do app, com o cartão de permissão.
///
/// Conferido com o Claude Code 2.1.358 em 25/12/2026: resposta, ferramenta do app e recusa.
struct ClaudeCodeDriver: ProviderDriver {
  let provider: ProviderID = .claudeCode

  private let executable: String
  private let process: any EngineProcess
  private let clock: @Sendable () -> Date
  private let parentEnvironment: [String: String]
  /// Servidor MCP local com as ferramentas do Mac; `nil` sem ferramentas.
  private let mcp: MCPLink?
  /// Pasta 0700 dos arquivos de configuração MCP de cada turno (`<estado>/tmp`).
  private let configDirectory: URL
  private let live = LiveHandles()

  /// Processos em andamento, para encerrar com o driver.
  private final class LiveHandles: @unchecked Sendable {
    private let lock = NSLock()
    private var handles: [UUID: any EngineProcessHandle] = [:]
    func add(_ handle: any EngineProcessHandle) -> UUID {
      let id = UUID()
      lock.withLock { handles[id] = handle }
      return id
    }
    func remove(_ id: UUID) { lock.withLock { handles[id] = nil } }
    var all: [any EngineProcessHandle] { lock.withLock { Array(handles.values) } }
  }

  init(
    executable: String, process: any EngineProcess,
    // Reservado para o cálculo de horários de liberação.
    clock: @Sendable @escaping () -> Date = Date.init,
    parentEnvironment: [String: String] = ProcessInfo.processInfo.environment,
    mcp: MCPLink? = nil, stateDirectory: URL? = nil
  ) {
    self.executable = executable
    self.process = process
    self.clock = clock
    self.parentEnvironment = parentEnvironment
    self.mcp = mcp
    let state =
      stateDirectory
      ?? FileManager.default.temporaryDirectory.appendingPathComponent("HeyChompEngine", isDirectory: true)
    configDirectory = state.appendingPathComponent("tmp", isDirectory: true)
  }

  /// Ambiente da CLI: PATH fixo e variáveis não secretas. Usa o login da própria CLI;
  /// `ANTHROPIC_API_KEY`, `CLAUDE_CODE_OAUTH_TOKEN` e o token MCP nunca passam.
  static func environment(parent: [String: String]) -> [String: String] {
    ChildEnvironment.build(parent: parent, allow: ["CLAUDE_CONFIG_DIR"])
  }

  /// Com `mcpConfig`, o servidor local entra pelo arquivo (o token só existe dentro dele) e
  /// as ferramentas dele ficam liberadas na CLI: a permissão é a tomada do app.
  ///
  /// `--restricted` e `--strict-mcp-config` deixam de fora os ajustes, plugins e servidores
  /// MCP pessoais, que agiriam sem passar pela permissão do app. `dontAsk` nega tudo o que
  /// não está em `--allowedTools`. Ler arquivos pela CLI, só com uma pasta de trabalho dada.
  static func arguments(for input: DriverTurnInput, mcpConfig: String? = nil) -> [String] {
    var args = ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages"]
    if !input.attached.images.isEmpty { args += ["--input-format", "stream-json"] }
    if input.model.model != "default" { args += ["--model", input.model.model] }
    let builtIn = (input.workingDirectory == nil ? [] : ["Read", "Glob", "Grep"]) + ["WebSearch"]
    let allowed = builtIn + (mcpConfig == nil ? [] : ["mcp__\(MCPLink.serverName)"])
    args += [
      "--system-prompt", systemPrompt, "--restricted", "--strict-mcp-config",
      "--no-session-persistence", "--permission-mode", "dontAsk",
      "--tools", builtIn.joined(separator: ","), "--allowedTools", allowed.joined(separator: ","),
    ]
    if let mcpConfig { args += ["--mcp-config", mcpConfig] }
    return args
  }

  /// Texto fixo: o papel do agente e a conversa vão pelo stdin, fora da lista de processos.
  static let systemPrompt =
    "Você é um agente do app HeyChomp, no Mac do usuário. Siga o papel e as regras descritos no começo da mensagem e responda no idioma do usuário."

  /// Resposta de `claude auth status`: há login? `nil` se não deu para entender.
  static func loggedIn(status lines: [String]) -> Bool? {
    guard let data = try? JSONDecoder().decode(AgentJSON.self, from: Data(lines.joined(separator: "\n").utf8))
    else { return nil }
    return data["loggedIn"].bool
  }

  func toolResult(_ key: String, allowed: Bool) async {}

  /// Apaga configurações MCP que sobraram de um encerramento no meio do turno.
  static func removeLeftoverConfigs(in stateDirectory: URL) {
    let directory = stateDirectory.appendingPathComponent("tmp", isDirectory: true)
    let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    for name in names where name.hasPrefix("mcp-") && name.hasSuffix(".json") {
      try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
    }
  }

  /// Encerra a CLI em andamento e revoga o token do servidor MCP (driver descartado ou app
  /// fechando).
  func shutdown() async {
    for handle in live.all { await handle.terminate() }
    if let mcp { await mcp.endpoint.revoke(mcp.token) }
  }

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

  /// Com MCP: escreve o arquivo de configuração do turno e liga a sessão ao token; no fim
  /// (sucesso, falha ou cancelamento) solta a sessão e apaga o arquivo.
  private func execute(_ input: DriverTurnInput, emit: @Sendable (DriverEvent) -> Void) async
    -> DriverEvent?
  {
    guard let mcp else { return await launch(input, mcpConfig: nil, emit: emit) }
    guard let config = Self.writeConfig(mcp, in: configDirectory) else {
      return Task.isCancelled
        ? nil : .failed(Self.failure(tr("Falha ao preparar as ferramentas do Claude Code.", "Couldn't prepare Claude Code's tools.")))
    }
    if let tools = input.tools { await mcp.endpoint.bind(mcp.token, to: tools) }
    let outcome = await launch(input, mcpConfig: config.path, emit: emit)
    if let tools = input.tools { await mcp.endpoint.release(mcp.token, from: tools) }
    try? FileManager.default.removeItem(at: config)
    return outcome
  }

  /// Arquivo `mcp-<uuid>.json` 0600 (criado já com essa permissão, sem sobrescrever) numa
  /// pasta 0700. `nil` se não der para criar com segurança.
  static func writeConfig(_ mcp: MCPLink, in directory: URL) -> URL? {
    let manager = FileManager.default
    do {
      try manager.createDirectory(
        at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      // A pasta pode já existir com outra permissão.
      try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    } catch {
      return nil
    }
    let config: JSONValue = .object([
      "mcpServers": .object([
        MCPLink.serverName: .object([
          "type": .string("http"), "url": .string(mcp.url.absoluteString),
          "headers": .object(["Authorization": .string("Bearer \(mcp.token)")]),
          // Sem isto o Claude Code desiste em um minuto: teste, compilação e pedido de permissão caíam no meio.
          "timeout": .number(Double(MCPLink.toolTimeoutSeconds) * 1000),
        ])
      ])
    ])
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    guard let data = try? encoder.encode(config) else { return nil }
    let file = directory.appendingPathComponent("mcp-\(UUID().uuidString).json")
    let descriptor = open(file.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
    guard descriptor >= 0 else { return nil }
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    do {
      try handle.write(contentsOf: data)
      try handle.close()
    } catch {
      try? manager.removeItem(at: file)
      return nil
    }
    return file
  }

  private func launch(
    _ input: DriverTurnInput, mcpConfig: String?, emit: @Sendable (DriverEvent) -> Void
  ) async -> DriverEvent? {
    let handle: any EngineProcessHandle
    do {
      handle = try process.start(
        executable: executable, arguments: Self.arguments(for: input, mcpConfig: mcpConfig),
        environment: Self.environment(parent: parentEnvironment),
        workingDirectory: input.workingDirectory)
    } catch {
      return Task.isCancelled ? nil : .failed(Self.failure("Falha ao iniciar o Claude Code."))
    }
    let id = live.add(handle)
    defer { live.remove(id) }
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
      guard let message = message(input) else { return .failed(unreadableImage) }
      try await handle.write(message)
      // `claude -p` lê o stdin até o EOF.
      await handle.closeInput()
    } catch {
      return .failed(failure(tr("Falha de rede ao escrever no Claude Code.", "Network error while writing to Claude Code.")))
    }
    var emitted = ""
    // O texto chega em pedaços e depois inteiro: o inteiro só vale se não veio em pedaços.
    var streamed = false
    /// A CLI avisa antes que o limite acabou, com a hora em que volta.
    var limit: Date??
    var named: String?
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
      case "stream_event":
        let event = packet["event"]
        if event["type"].string == "content_block_start",
          event["content_block"]["type"].string == "text", !emitted.isEmpty
        {
          emitted += "\n\n"
          emit(.text("\n\n"))
        } else if let piece = event["delta"]["text"].string, !piece.isEmpty {
          emitted += piece
          streamed = true
          emit(.text(piece))
        } else {
          emit(.activity)
        }
      case "assistant":
        // Aviso da própria CLI ("Not logged in"): o `result` a seguir traz a falha.
        if packet["error"].string != nil {
          emit(.activity)
          continue
        }
        // Um ajudante do próprio Claude Code pode usar outro modelo: vale o de quem responde.
        if packet["parent_tool_use_id"].string == nil, let model = packet["message"]["model"].string, model.hasPrefix("claude"), model != named {
          named = model
          emit(.model(model))
        }
        var spoke = false
        for block in packet["message"]["content"].array where block["type"].string == "text" {
          if let text = block["text"].string, !text.isEmpty {
            if streamed {
              streamed = false
              continue
            }
            emitted += text
            spoke = true
            emit(.text(text))
          }
        }
        // Mensagem só com tool_use (ou raciocínio): sinal de vida sem texto.
        let steps = packet["message"]["content"].array.filter { $0["type"].string == "tool_use" }.compactMap(WorkStep.claude)
        steps.forEach { emit(.step($0)) }
        if !spoke, steps.isEmpty { emit(.activity) }
      case "user":
        // O resultado de cada ferramenta: só o número e se deu erro, nunca o conteúdo.
        emit(.activity)
        for block in packet["message"]["content"].array where block["type"].string == "tool_result" {
          if let id = block["tool_use_id"].string { emit(.stepEnded(id, failed: block["is_error"].bool == true)) }
        }
      case "result":
        if let spend = TurnSpend.claude(packet) { emit(.spent(spend)) }
        let end = result(packet, emitted: emitted)
        guard let limit, case .failed(let failure) = end else { return end }
        return .failed(ProviderFailure(cause: .usageLimit, message: failure.message, resetsAt: limit ?? failure.resetsAt))
      case "rate_limit_event":
        let info = packet["rate_limit_info"]
        if info["status"].string == "rejected" { limit = .some(info["resetsAt"].number.map { Date(timeIntervalSince1970: $0) }) } else { limit = nil }
        emit(.activity)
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
        cause: .network, message: tr("O Claude Code parou no meio do turno (falha de rede).", "Claude Code stopped midway (network error)."),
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

  static let unreadableImage = ProviderFailure(
    cause: .unknown, message: tr("A imagem anexada não pôde ser lida. Anexe de novo.", "The attached image couldn't be read. Attach it again."), resetsAt: nil)

  /// Com imagem, uma mensagem em JSON de uma linha; sem imagem, só o texto.
  private static func message(_ input: DriverTurnInput) -> String? {
    guard !input.attached.images.isEmpty else { return prompt(input) }
    var content: [AgentJSON] = []
    for image in input.attached.images {
      guard let data = image.base64 else { return nil }
      content.append(.object(["type": .string("image"), "source": .object([
        "type": .string("base64"), "media_type": .string(image.mime), "data": .string(data)])]))
    }
    content.append(.object(["type": .string("text"), "text": .string(prompt(input))]))
    let packet: AgentJSON = .object([
      "type": .string("user"), "message": .object(["role": .string("user"), "content": .array(content)])])
    return (try? JSONEncoder().encode(packet)).map { String(decoding: $0, as: UTF8.self) }
  }

  private static func prompt(_ input: DriverTurnInput) -> String {
    [input.instructions, input.handoff ?? "", ConversationWindow.block(input.history), input.fullText]
      .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
      .joined(separator: "\n\n")
  }

  private static func clip(_ text: String, _ limit: Int) -> String {
    text.count > limit ? String(text.prefix(limit)) + "…" : text
  }
}
