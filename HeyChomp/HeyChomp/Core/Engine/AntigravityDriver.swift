import Foundation

/// Driver do Antigravity por `agy acp` (Agent Client Protocol, JSON-RPC em linhas no stdio).
/// Um processo por turno; o histórico vai no pedido. Conferido com o agy 1.5.22 em 25/12/2026.
///
/// O Antigravity lê arquivos sem perguntar quando os ajustes pessoais dele liberam a pasta
/// do usuário. Por isso roda numa cerca do macOS (`sandbox-exec`): não enxerga os arquivos
/// pessoais, e as ações passam só pelas ferramentas do app, com o cartão de permissão.
struct AntigravityDriver: ProviderDriver {
  let provider: ProviderID = .antigravity

  private let executable: String
  private let process: any EngineProcess
  private let parentEnvironment: [String: String]
  private let mcp: MCPLink?
  private let live = LiveHandles()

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

  private struct Failure: Error { let failure: ProviderFailure }

  init(
    executable: String, process: any EngineProcess,
    parentEnvironment: [String: String] = ProcessInfo.processInfo.environment, mcp: MCPLink? = nil
  ) {
    self.executable = executable
    self.process = process
    self.parentEnvironment = parentEnvironment
    self.mcp = mcp
  }

  // MARK: Cerca

  /// Nega ler e escrever na pasta pessoal, em `/private/tmp` e em outros discos; libera só o
  /// que o Antigravity precisa (a pasta dele, o chaveiro do login) e a pasta do turno.
  static let sandboxProfile = """
    (version 1)
    (allow default)
    (deny file-read-data file-write* (subpath (param "HOME")) (subpath "/private/tmp") (subpath "/Volumes"))
    (allow file-read-data (literal (param "HOME")) (literal (param "BINARY")) (subpath (string-append (param "HOME") "/Library/Keychains")) (literal (string-append (param "HOME") "/Library/Preferences/.GlobalPreferences.plist")))
    (allow file-read-data file-write* (subpath (string-append (param "HOME") "/.gemini")) (subpath (param "WORK")))
    """

  static func arguments(executable: String, home: String, work: String) -> [String] {
    [
      "-D", "HOME=\(realPath(home))", "-D", "BINARY=\(realPath(executable))",
      "-D", "WORK=\(realPath(work))", "-p", sandboxProfile, executable, "acp",
    ]
  }

  /// A cerca compara caminhos reais (`/var` é um atalho para `/private/var`).
  private static func realPath(_ path: String) -> String {
    guard let resolved = realpath(path, nil) else { return path }
    defer { free(resolved) }
    return String(cString: resolved)
  }

  static func environment(parent: [String: String]) -> [String: String] {
    ChildEnvironment.build(parent: parent, allow: [])
  }

  // MARK: ProviderDriver

  func toolResult(_ key: String, allowed: Bool) async {}

  func shutdown() async {
    for handle in live.all { await handle.terminate() }
    if let mcp { await mcp.endpoint.revoke(mcp.token) }
  }

  func run(_ input: DriverTurnInput) -> AsyncStream<DriverEvent> {
    let (stream, continuation) = AsyncStream<DriverEvent>.makeStream(bufferingPolicy: .unbounded)
    let task = Task {
      if let mcp, let tools = input.tools { await mcp.endpoint.bind(mcp.token, to: tools) }
      let terminal = await self.execute(input, emit: { continuation.yield($0) })
      if let mcp, let tools = input.tools { await mcp.endpoint.release(mcp.token, from: tools) }
      if let terminal { continuation.yield(terminal) }
      continuation.finish()
    }
    continuation.onTermination = { _ in task.cancel() }
    return stream
  }

  private func execute(_ input: DriverTurnInput, emit: @escaping @Sendable (DriverEvent) -> Void) async
    -> DriverEvent?
  {
    // Pasta vazia só deste turno, quando não há projeto: a temporária tem coisas de outros apps.
    var scratch: URL?
    if input.workingDirectory == nil {
      let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("HeyChompAgente-\(UUID().uuidString)", isDirectory: true)
      try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
      scratch = url
    }
    defer { if let scratch { try? FileManager.default.removeItem(at: scratch) } }
    let work = Self.realPath(input.workingDirectory ?? scratch?.path ?? "/")
    let handle: any EngineProcessHandle
    do {
      handle = try process.start(
        executable: "/usr/bin/sandbox-exec",
        arguments: Self.arguments(
          executable: executable, home: parentEnvironment["HOME"] ?? NSHomeDirectory(), work: work),
        environment: Self.environment(parent: parentEnvironment), workingDirectory: work)
    } catch {
      return Task.isCancelled ? nil : .failed(Self.failure("Falha ao iniciar o Antigravity."))
    }
    let id = live.add(handle)
    defer { live.remove(id) }
    let outcome = await withTaskCancellationHandler {
      await converse(handle, input: input, work: work, emit: emit)
    } onCancel: {
      Task { await handle.terminate() }
    }
    await handle.terminate()
    return Task.isCancelled ? nil : outcome
  }

  private func converse(
    _ handle: any EngineProcessHandle, input: DriverTurnInput, work: String,
    emit: @escaping @Sendable (DriverEvent) -> Void
  ) async -> DriverEvent {
    var turn = Turn(handle: handle, lines: handle.lines.makeAsyncIterator(), emit: emit)
    do {
      _ = try await turn.call("initialize", Self.initializeParams)
      let session = try await turn.call(
        "session/new", .object(["cwd": .string(work), "mcpServers": .array(servers)]))
      guard let sessionID = session["sessionId"].string else {
        return .failed(Self.failure(tr("Resposta inválida do Antigravity ao abrir a conversa.", "Invalid response from Antigravity when opening the conversation.")))
      }
      if let mode = session["modes"]["currentModeId"].string, mode != "default" {
        // O modo pessoal pode aprovar comandos sozinho; aqui vale sempre o que pergunta.
        _ = try await turn.call(
          "session/set_mode", .object(["sessionId": .string(sessionID), "modeId": .string("default")]))
      }
      let chosen = Self.model(for: input.model.model, session: session["models"])
      if let model = chosen {
        _ = try await turn.call(
          "session/set_model", .object(["sessionId": .string(sessionID), "modelId": .string(model)]))
      }
      if let model = chosen ?? session["models"]["currentModelId"].string { emit(.model(model)) }
      var images: [AgentJSON] = []
      for image in input.attached.images {
        guard let data = image.base64 else {
          return .failed(ProviderFailure(cause: .unknown, message: tr("A imagem anexada não pôde ser lida. Anexe de novo.", "The attached image couldn't be read. Attach it again."), resetsAt: nil))
        }
        images.append(.object(["type": .string("image"), "mimeType": .string(image.mime), "data": .string(data)]))
      }
      let prompt: AgentJSON = .object(["type": .string("text"), "text": .string(Self.prompt(input))])
      let result = try await turn.call(
        "session/prompt", .object(["sessionId": .string(sessionID), "prompt": .array(images + [prompt])]))
      // Vale também para o turno recusado ou cortado: os tokens foram usados.
      if let spend = TurnSpend.antigravity(result["usage"], model: chosen ?? session["models"]["currentModelId"].string) { emit(.spent(spend)) }
      if let notice = turn.settle() { return .failed(notice) }
      switch result["stopReason"].string {
      case "refusal":
        return .failed(ProviderFailure(cause: .refusal, message: "O Antigravity recusou o pedido.", resetsAt: nil))
      case "max_tokens":
        return .failed(ProviderFailure(cause: .outputLimit, message: tr("O Antigravity chegou ao limite de saída.", "Antigravity reached its output limit."), resetsAt: nil))
      case "cancelled":
        return .failed(Self.failure(tr("O turno do Antigravity foi interrompido.", "Antigravity's turn was interrupted.")))
      default: break
      }
      guard !turn.text.isEmpty else {
        // Recusada uma ferramenta própria, ele encerra calado: outro modelo assume.
        return .failed(
          ProviderFailure(cause: .unknown, message: "O Antigravity encerrou sem responder.", resetsAt: nil))
      }
      return .finished(turn.text)
    } catch let error as Failure {
      return .failed(error.failure)
    } catch {
      return .failed(Self.failure(tr("Falha de rede ao escrever no Antigravity.", "Network error while writing to Antigravity.")))
    }
  }

  static let initializeParams: AgentJSON = .object([
    "protocolVersion": .number(1),
    "clientCapabilities": .object([
      "fs": .object(["readTextFile": .bool(false), "writeTextFile": .bool(false)]),
      "terminal": .bool(false),
    ]),
  ])

  private var servers: [AgentJSON] {
    guard let mcp else { return [] }
    return [
      .object([
        "type": .string("http"), "name": .string(MCPLink.serverName),
        "url": .string(mcp.url.absoluteString),
        "headers": .array([
          .object(["name": .string("Authorization"), "value": .string("Bearer \(mcp.token)")])
        ]),
      ])
    ]
  }

  /// `"default"`: o modelo atual na versão rápida, porque a conversa não precisa de raciocínio
  /// longo. `nil` quando não há o que trocar.
  static func model(for wanted: String, session: AgentJSON) -> String? {
    let current = session["currentModelId"].string
    if wanted != "default" { return wanted == current ? nil : wanted }
    let known = session["availableModels"].array.compactMap { $0["modelId"].string }
    guard let current, let dash = current.lastIndex(of: "-") else { return nil }
    let fast = current[..<dash] + "-low"
    return fast != current && known.contains(String(fast)) ? String(fast) : nil
  }

  private static func prompt(_ input: DriverTurnInput) -> String {
    let rule =
      "Para agir no Mac, use apenas as ferramentas do servidor \(MCPLink.serverName). Comandos de terminal e leitura direta de arquivos estão bloqueados."
    return [rule, input.instructions, input.handoff ?? "", ConversationWindow.block(input.history), input.fullText]
      .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
      .joined(separator: "\n\n")
  }

  /// "Resets in 2h18m17s": a hora em que a conta volta.
  static func reset(_ notice: String, now: Date = Date()) -> Date? {
    guard let found = notice.firstMatch(of: /(?i)resets in ((?:\d+[dhms]\s*)+)/) else { return nil }
    let seconds = found.1.matches(of: /(\d+)([dhms])/).reduce(0.0) { sum, part in
      sum + (Double(part.1) ?? 0) * (["d": 86_400, "h": 3_600, "m": 60, "s": 1][part.2] ?? 0)
    }
    return seconds > 0 ? now.addingTimeInterval(seconds) : nil
  }

  private static func failure(_ message: String) -> ProviderFailure {
    FailureClassifier.classify(statusCode: nil, message: message, resetsAt: nil)
  }

  // MARK: Protocolo

  /// Conversa JSON-RPC de um turno: um pedido por vez, tratando o que chega no meio.
  private struct Turn {
    let handle: any EngineProcessHandle
    var lines: AsyncStream<String>.Iterator
    let emit: @Sendable (DriverEvent) -> Void
    var text = ""
    private var message: String?
    private var nextID = 0
    /// Trecho que pode ser aviso do programa, à espera do fim do turno.
    private var held: String?
    /// Falta a linha em branco entre a mensagem anterior e a que está chegando.
    private var gap = false

    init(
      handle: any EngineProcessHandle, lines: AsyncStream<String>.Iterator,
      emit: @escaping @Sendable (DriverEvent) -> Void
    ) {
      self.handle = handle
      self.lines = lines
      self.emit = emit
    }

    private func send(_ packet: [String: AgentJSON]) async throws {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.withoutEscapingSlashes]
      let whole = packet.merging(["jsonrpc": .string("2.0")]) { own, _ in own }
      try await handle.write(String(decoding: try encoder.encode(AgentJSON.object(whole)), as: UTF8.self))
    }

    mutating func call(_ method: String, _ params: AgentJSON) async throws -> AgentJSON {
      nextID += 1
      let id = AgentJSON.number(Double(nextID))
      try await send(["id": id, "method": .string(method), "params": params])
      while let line = await lines.next() {
        guard let packet = try? JSONDecoder().decode(AgentJSON.self, from: Data(line.utf8)) else {
          emit(.activity)
          continue
        }
        if let incoming = packet["method"].string {
          try await receive(incoming, packet)
        } else if packet["id"] == id {
          guard packet["error"] == .null else { throw Failure(failure: Self.failure(packet["error"])) }
          return packet["result"]
        }
      }
      throw Failure(
        failure: ProviderFailure(
          cause: text.isEmpty ? .startFailure : .network,
          message: tr("O Antigravity parou no meio do turno.", "Antigravity stopped midway."), resetsAt: nil))
    }

    private mutating func receive(_ method: String, _ packet: AgentJSON) async throws {
      let params = packet["params"]
      switch method {
      case "session/update":
        let update = params["update"]
        guard update["sessionUpdate"].string == "agent_message_chunk",
          let piece = update["content"]["text"].string, !piece.isEmpty
        else { return emit(.activity) }
        let id = update["messageId"].string
        if id != message { release(); gap = !text.isEmpty }
        message = id
        // O programa escreve o próprio erro como fala ("\n⚠ Individual quota reached\n") e encerra como se
        // tivesse dado certo. Segura o trecho enquanto couber num aviso: só o fim do turno diz o que era.
        held = (held ?? "") + piece
        if Self.notice(held ?? "") == nil { release() } else { emit(.activity) }
      case "session/request_permission":
        emit(.activity)
        let own = AntigravityDriver.isOwnTool(params["toolCall"])
        let options = params["options"].array
        let wanted = own ? "allow_once" : "reject_once"
        let choice = options.first { $0["kind"].string == wanted }?["optionId"].string
        let outcome: AgentJSON =
          choice.map { .object(["outcome": .string("selected"), "optionId": .string($0)]) }
          ?? .object(["outcome": .string("cancelled")])
        try await send(["id": packet["id"], "result": .object(["outcome": outcome])])
      default:
        emit(.activity)
        guard packet["id"] != .null else { return }
        try await send([
          "id": packet["id"],
          "error": .object(["code": .number(-32601), "message": .string("Not supported by HeyChomp.")]),
        ])
      }
    }

    private mutating func release() {
      guard let waiting = held else { return }
      held = nil
      if gap { gap = false; append("\n\n") }
      append(waiting)
    }

    /// Fim do turno: o aviso de que a conta parou vira falha, para outra IA assumir. O resto era resposta.
    mutating func settle() -> ProviderFailure? {
      guard let waiting = held else { return nil }
      if let notice = Self.notice(waiting) {
        let failure = FailureClassifier.classify(statusCode: nil, message: SecretRedactor.redact(notice), resetsAt: AntigravityDriver.reset(notice))
        if [.usageLimit, .noCredit, .rateLimit, .overloaded, .authentication].contains(failure.cause) { held = nil; return failure }
      }
      release()
      return nil
    }

    /// O texto do aviso, se tudo que chegou até aqui ainda pode ser um: uma linha só, começada por "⚠".
    private static func notice(_ piece: String) -> String? {
      let line = piece.trimmingCharacters(in: .whitespacesAndNewlines)
      guard line.isEmpty || line.hasPrefix("⚠"), line.count < 500, !line.contains(where: \.isNewline) else { return nil }
      return line.dropFirst().trimmingCharacters(in: .whitespaces)
    }

    private mutating func append(_ piece: String) {
      text += piece
      emit(.text(piece))
    }

    private static func failure(_ error: AgentJSON) -> ProviderFailure {
      let message = String(
        SecretRedactor.redact(error["message"].string ?? "O Antigravity rejeitou o pedido.").prefix(500))
      var failure = FailureClassifier.classify(statusCode: nil, message: message, resetsAt: nil)
      // -32000 é "Authentication required" no protocolo.
      if error["code"].number == -32000, failure.cause == .unknown { failure.cause = .authentication }
      return failure
    }
  }

  /// Só as ferramentas do próprio app passam: a permissão de verdade é pedida pela
  /// `ToolSession`. Comandos, edições e outros servidores são negados.
  static func isOwnTool(_ call: AgentJSON) -> Bool {
    call["name"].string == "call_mcp_tool"
      && call["rawInput"]["ServerName"].string == MCPLink.serverName
  }
}
