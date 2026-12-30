import Foundation

/// Driver do Codex pelo `codex app-server` (JSON-RPC em linhas no stdio). Mesmo
/// protocolo de `CodexCodingAgent`. Um processo por driver, reaproveitado entre turnos
/// e reiniciado se cair. Cada turno abre uma thread nova; o contexto vem no handoff.
actor CodexDriver: ProviderDriver {
  nonisolated let provider: ProviderID = .codex

  private struct Failure: Error {
    let failure: ProviderFailure
  }

  private struct Approval {
    let wireID: AgentJSON
    let method: String
    let threadID: String
    let permissions: AgentJSON
  }

  private static let approvalMethods: [String: (kind: ActionKind, tool: String)] = [
    "item/commandExecution/requestApproval": (.shell, "codex.commandExecution"),
    "item/fileChange/requestApproval": (.write, "codex.fileChange"),
    "item/permissions/requestApproval": (.shell, "codex.permissions"),
  ]

  private let executable: String
  private let process: any EngineProcess
  private let clock: @Sendable () -> Date
  private let calendar: Calendar
  private let sleep: @Sendable (Duration) async -> Void
  private let parentEnvironment: [String: String]
  /// Servidor MCP local com as ferramentas do Mac; `nil` sem ferramentas.
  private let mcp: MCPLink?

  /// Prazo para cada resposta de pedido (handshake, thread/start, turn/start).
  static let replyTimeout: Duration = .seconds(30)

  private var handle: (any EngineProcessHandle)?
  private var generation = 0
  private var connected = false
  private var connecting: Task<Void, Error>?
  private var nextID = 0
  private var pending: [String: CheckedContinuation<AgentJSON, Error>] = [:]
  private var timers: [String: Task<Void, Never>] = [:]
  private var sinks: [String: AsyncStream<AgentJSON>.Continuation] = [:]
  private var approvals: [String: Approval] = [:]
  /// Modelo e consumo já contado por thread: o total do Codex acumula entre turnos.
  private var counted: [String: TurnSpend] = [:]
  /// Identifica o processo atual nas chaves de idempotência.
  private var session = UUID().uuidString
  /// Thread aberta por conversa (e o modelo dela), para reaproveitar entre turnos.
  /// No máximo `maxConversations`; a mais antiga sai primeiro. Cai junto com o processo.
  private var conversations: [String: Conversation] = [:]
  private var conversationOrder: [String] = []
  static let maxConversations = 32

  /// O que a thread já viu: a conversa até `lastID` (nil: começou vazia), mais o pedido e a
  /// resposta do último turno concluído. `nil` até o primeiro turno concluir.
  private struct Seen {
    var lastID: String?
    var user: String
    var answer: String
  }

  private struct Conversation {
    var threadID: String
    var model: ModelRef
    var seen: Seen?
  }

  init(
    executable: String, process: any EngineProcess,
    clock: @Sendable @escaping () -> Date = Date.init, calendar: Calendar = .current,
    sleep: @Sendable @escaping (Duration) async -> Void = { try? await Task.sleep(for: $0) },
    parentEnvironment: [String: String] = ProcessInfo.processInfo.environment,
    mcp: MCPLink? = nil
  ) {
    self.executable = executable
    self.process = process
    self.clock = clock
    self.calendar = calendar
    self.sleep = sleep
    self.parentEnvironment = parentEnvironment
    self.mcp = mcp
  }

  /// Ambiente do app-server: PATH fixo e só variáveis não secretas da lista.
  /// Tokens e chaves de API do pai nunca são copiados; com MCP, entra só o token do
  /// servidor local, criado pelo app para este driver.
  static func environment(parent: [String: String], mcp: MCPLink? = nil) -> [String: String] {
    ChildEnvironment.build(
      parent: parent, allow: ["CODEX_HOME"],
      adding: mcp.map { [MCPLink.tokenEnvironmentKey: $0.token] } ?? [:])
  }

  /// O Codex herda os plugins de quem usa o Mac, e alguns mexem na tela e no navegador sem
  /// passar pelo cartão do HeyChomp. Aqui eles saem, só neste processo: o arquivo de
  /// configuração da pessoa não muda. O `command` deixa valer também onde o servidor não existe.
  static let noScreen: [String] =
    (["plugins", "computer_use", "browser_use", "browser_use_external", "in_app_browser"].map { "features.\($0)=false" }
      + ["cua_repl", "node_repl", "computer-use", "computer_use"].flatMap {
        ["mcp_servers.\($0).command=\"true\"", "mcp_servers.\($0).enabled=false"]
      }).flatMap { ["-c", $0] }

  /// Argumentos do app-server. Com MCP, o servidor local entra por `-c` (valores TOML); o
  /// token fica fora dos argumentos: o Codex o lê da variável de ambiente.
  /// Conferido com o codex-cli 0.179 do ChatGPT.app em 24/12/2026.
  static func arguments(mcp: MCPLink?) -> [String] {
    var args = ["app-server", "--listen", "stdio://"] + noScreen
    if let mcp {
      args += [
        "-c", "mcp_servers.\(MCPLink.serverName).url=\"\(mcp.url.absoluteString)\"",
        "-c",
        "mcp_servers.\(MCPLink.serverName).bearer_token_env_var=\"\(MCPLink.tokenEnvironmentKey)\"",
        // O cartão de permissão pode demorar: o padrão do Codex (60 s) desistiria antes.
        "-c", "mcp_servers.\(MCPLink.serverName).tool_timeout_sec=\(MCPLink.toolTimeoutSeconds)",
      ]
    }
    return args
  }

  // MARK: ProviderDriver

  nonisolated func run(_ input: DriverTurnInput) -> AsyncStream<DriverEvent> {
    let (stream, continuation) = AsyncStream<DriverEvent>.makeStream(bufferingPolicy: .unbounded)
    let task = Task {
      // A sessão do turno fica ligada ao token do driver enquanto o turno roda.
      if let mcp, let tools = input.tools { await mcp.endpoint.bind(mcp.token, to: tools) }
      // `nil` = turno cancelado pelo consumidor: termina sem falha espúria.
      let terminal = await self.execute(input, emit: { continuation.yield($0) })
      if let mcp, let tools = input.tools { await mcp.endpoint.release(mcp.token, from: tools) }
      if let terminal { continuation.yield(terminal) }
      continuation.finish()
    }
    continuation.onTermination = { _ in task.cancel() }
    return stream
  }

  func toolResult(_ key: String, allowed: Bool) async {
    guard let approval = approvals.removeValue(forKey: key) else { return }
    let result: AgentJSON
    if approval.method == "item/permissions/requestApproval" {
      // Formato de concessão (eco das permissões pedidas, escopo do turno) NÃO verificado
      // contra um Codex real; a recusa repete o formato de `CodexCodingAgent`.
      result = .object([
        "permissions": allowed ? approval.permissions : .object([:]), "scope": .string("turn"),
      ])
    } else {
      result = .object(["decision": .string(allowed ? "accept" : "decline")])
    }
    try? await send(.object(["id": approval.wireID, "result": result]))
  }

  /// Encerra o app-server (ao fechar o app) e revoga o token do servidor MCP.
  func shutdown() async {
    await abandon()
    if let mcp { await mcp.endpoint.revoke(mcp.token) }
  }

  // MARK: Turno

  private func execute(_ input: DriverTurnInput, emit: @Sendable (DriverEvent) -> Void) async
    -> DriverEvent?
  {
    let threadID: String
    var reused = false
    let (packets, sink) = AsyncStream<AgentJSON>.makeStream(bufferingPolicy: .unbounded)
    // Processo (geração) que este turno usa; `nil` enquanto conecta, quando a própria
    // conexão já se desfaz ao ser cancelada.
    var turnGeneration: Int?
    do {
      try await ensureConnected()
      turnGeneration = generation
      if let id = input.conversationID, let known = conversations[id], Self.canReuse(known, input) {
        threadID = known.threadID
        reused = true
      } else {
        let thread = try await request("thread/start", Self.threadParams(input))
        guard let id = thread["thread"]["id"].string else {
          return .failed(Self.failure(tr("Resposta inválida do Codex ao abrir a conversa.", "Invalid response from Codex when opening the conversation.")))
        }
        threadID = id
        counted[id] = TurnSpend(model: thread["model"].string)
        remember(conversation: input.conversationID, threadID: id, model: input.model)
      }
    } catch let error as Failure {
      return await cancelledOr(.failed(error.failure), generation: turnGeneration, threadID: nil)
    } catch {
      return await cancelledOr(
        .failed(Self.failure(tr("Falha de rede com o Codex.", "Network error with Codex."))), generation: turnGeneration,
        threadID: nil)
    }
    if Task.isCancelled {
      return await cancelledOr(nil, generation: turnGeneration, threadID: nil)
    }

    if let model = counted[threadID]?.model { emit(.model(model)) }
    // Registra antes do turn/start: as notificações do turno podem vir logo atrás da resposta.
    sinks[threadID] = sink
    defer { closeThread(threadID) }
    var turnID: String?
    do {
      let turn = try await request(
        "turn/start",
        .object([
          "threadId": .string(threadID),
          "input": .array(
            input.attached.images.map { .object(["type": .string("localImage"), "path": .string($0.path)]) }
              + [.object(["type": .string("text"), "text": .string(Self.prompt(input, reusingThread: reused))])]),
          "approvalPolicy": .string("untrusted"), "approvalsReviewer": .string("user"),
        ]))
      turnID = turn["turn"]["id"].string
    } catch let error as Failure {
      forget(conversation: input.conversationID, threadID: threadID)
      return await cancelledOr(.failed(error.failure), generation: turnGeneration, threadID: threadID)
    } catch {
      forget(conversation: input.conversationID, threadID: threadID)
      return await cancelledOr(
        .failed(Self.failure(tr("Falha de rede com o Codex.", "Network error with Codex."))), generation: turnGeneration,
        threadID: threadID)
    }

    var text = TurnText()
    for await packet in packets {
      if Task.isCancelled { break }
      if let terminal = handle(packet, threadID: threadID, input: input, text: &text, emit: emit) {
        // Só um turno concluído deixa a thread reaproveitável; qualquer outro desfecho a esquece.
        if case .finished(let answer) = terminal {
          markSeen(input, threadID: threadID, answer: answer)
        } else {
          forget(conversation: input.conversationID, threadID: threadID)
        }
        return terminal
      }
    }
    // Sem desfecho, a thread pode ter ficado com meio turno: a próxima mensagem abre outra.
    forget(conversation: input.conversationID, threadID: threadID)
    if Task.isCancelled {
      if let turnID { await interrupt(threadID: threadID, turnID: turnID) }
      return nil
    }
    return .failed(Self.failure(tr("O Codex parou no meio do turno (falha de rede).", "Codex stopped midway (network error).")))
  }

  /// Parâmetros de `thread/start`. Modelo "default" (tabela de rotas) fica de fora:
  /// o Codex usa o modelo configurado nele.
  static func threadParams(_ input: DriverTurnInput) -> AgentJSON {
    var params: [String: AgentJSON] = [
      "cwd": .string(input.workingDirectory ?? FileManager.default.temporaryDirectory.path),
      // Quem decide é a pessoa: em algumas contas o padrão do Codex é um revisor automático dele.
      "approvalPolicy": .string("untrusted"), "approvalsReviewer": .string("user"), "sandbox": .string("workspace-write"),
    ]
    if input.model.model != "default" { params["model"] = .string(input.model.model) }
    return .object(params)
  }

  private struct TurnText {
    /// Total da thread até agora, como o Codex informa.
    var usage: AgentJSON?
    var full = ""
    var messages: [String: String] = [:]
    var lastItem: String?
    private var filter = CodexDirectives()

    /// O que ficou retido no fim da mensagem e não era instrução interna.
    mutating func flush(emit: (DriverEvent) -> Void) {
      let rest = filter.flush()
      guard !rest.isEmpty, let lastItem else { return }
      full += rest
      messages[lastItem, default: ""] += rest
      emit(.text(rest))
    }

    mutating func append(_ raw: String, item: String, emit: (DriverEvent) -> Void) {
      if lastItem != item { flush(emit: emit) }
      let delta = filter.feed(raw)
      guard !delta.isEmpty else { return emit(.activity) }
      if let lastItem, lastItem != item, !full.isEmpty, messages[item] == nil {
        full += "\n\n"
        emit(.text("\n\n"))
      }
      full += delta
      messages[item, default: ""] += delta
      lastItem = item
      emit(.text(delta))
    }

    var final: String { lastItem.flatMap { messages[$0] } ?? "" }
  }

  /// Trata um pacote da thread; devolve o evento terminal quando o turno acaba.
  private func handle(
    _ packet: AgentJSON, threadID: String, input: DriverTurnInput, text: inout TurnText,
    emit: (DriverEvent) -> Void
  ) -> DriverEvent? {
    let method = packet["method"].string ?? ""
    let params = packet["params"]
    if packet["id"] != .null {
      approval(packet, method: method, threadID: threadID, agent: input.agent, said: text.final, emit: emit)
      return nil
    }
    switch method {
    case "item/agentMessage/delta":
      if let delta = params["delta"].string, !delta.isEmpty {
        text.append(delta, item: params["itemId"].string ?? "", emit: emit)
      } else {
        emit(.activity)
      }
    case "item/completed":
      let item = params["item"]
      guard item["type"].string == "agentMessage", let id = item["id"].string else {
        emit(WorkStep.codex(item, done: true).map(DriverEvent.step) ?? .activity)
        break
      }
      let body = item["text"].string ?? ""
      if text.messages[id] == nil, !body.isEmpty {
        text.append(body, item: id, emit: emit)
      } else {
        if text.messages[id] != nil {
          text.messages[id] = CodexDirectives.clean(body)
          text.lastItem = id
        }
        emit(.activity)
      }
    case "item/started":
      emit(WorkStep.codex(params["item"], done: false).map(DriverEvent.step) ?? .activity)
    case "error":
      guard params["willRetry"].bool != true else {
        emit(.activity)
        break
      }
      return .failed(turnFailure(params["error"]))
    case "thread/tokenUsage/updated":
      text.usage = params["tokenUsage"]["total"]
      emit(.activity)
    case "turn/completed":
      text.flush(emit: emit)
      if let usage = text.usage {
        let total = TurnSpend.codex(usage, model: counted[threadID]?.model), turn = total.since(counted[threadID])
        counted[threadID] = total
        if turn.tokens > 0 { emit(.spent(turn)) }
      }
      let turn = params["turn"]
      switch turn["status"].string {
      case "completed":
        if let limit = limitFailure(text.final) { return .failed(limit) }
        return .finished(text.full)
      case "interrupted":
        return .failed(Self.failure(tr("O turno do Codex foi interrompido.", "Codex's turn was interrupted.")))
      default:
        return .failed(turnFailure(turn["error"]))
      }
    default:
      // Raciocínio, saída de comando, item iniciado…: o turno está vivo.
      emit(.activity)
    }
    return nil
  }

  private func approval(
    _ packet: AgentJSON, method: String, threadID: String, agent: AgentRef, said: String = "",
    emit: (DriverEvent) -> Void
  ) {
    let wireID = packet["id"]
    guard let spec = Self.approvalMethods[method] else {
      if method == "mcpServer/elicitation/request" {
        let accept = mcp != nil && Self.isOwnToolApproval(packet["params"])
        Task { await self.answerElicitation(wireID, accept: accept) }
        return
      }
      Task { await self.unsupported(wireID) }
      return
    }
    let params = packet["params"]
    let key = approvalKey(params, wireID: wireID, threadID: threadID)
    approvals[key] = Approval(
      wireID: wireID, method: method, threadID: threadID, permissions: params["permissions"])
    let command = Self.command(params["command"])
    let cwd = params["cwd"].string
    // Sem motivo no pedido, vale o que ele acabou de dizer na conversa.
    let reason = params["reason"].string ?? (params["command"] == .null || said.isEmpty ? nil : said)
    let target: String
    let summary: String
    switch spec.kind {
    case .write:
      target = params["grantRoot"].string ?? cwd ?? "arquivos"
      summary = reason ?? "Alterar arquivos"
    default:
      if method == "item/permissions/requestApproval" {
        target = cwd ?? "permissões"
        summary = reason ?? tr("Ampliar permissões do Codex", "Extend Codex's permissions")
      } else {
        target = cwd ?? Self.clip(SecretRedactor.redact(command ?? "comando"), 120)
        summary = command.map { "Executar: \($0)" } ?? reason ?? "Executar comando"
      }
    }
    let text = ActionRequest.describe(SecretRedactor.redact(summary), limit: 300)
    emit(
      .toolRequest(
        ActionRequest(
          agent: agent, tool: spec.tool, kind: spec.kind,
          target: Self.clip(SecretRedactor.redact(target), 300),
          summary: text.summary,
          idempotencyKey: key, userInitiated: false, background: false, requestedAt: clock(),
          detail: text.detail, reason: command == nil ? nil : reason.map { Self.clip(SecretRedactor.redact($0), 300) })))
  }

  /// Chave de idempotência com espaço de nomes (provedor + thread). O id do JSON-RPC
  /// recomeça a cada processo; por isso, sem item nem aprovação, entra também a sessão
  /// (UUID por processo). As chaves concluídas ficam guardadas em disco.
  private func approvalKey(_ params: AgentJSON, wireID: AgentJSON, threadID: String) -> String {
    let local =
      params["itemId"].string ?? params["approvalId"].string
      ?? "rpc-\(session)-\(Self.idText(wireID))"
    return "codex|\(threadID)|\(local)"
  }

  /// O Codex pergunta antes de chamar uma ferramenta MCP. Para o servidor do próprio
  /// HeyChomp a resposta é sim: a permissão de verdade é pedida pela `ToolSession`, com o
  /// cartão do app. Qualquer outro servidor ou formulário é recusado.
  static func isOwnToolApproval(_ params: AgentJSON) -> Bool {
    params["serverName"].string == MCPLink.serverName
      && params["_meta"]["codex_approval_kind"].string == "mcp_tool_call"
  }

  private func answerElicitation(_ wireID: AgentJSON, accept: Bool) async {
    try? await send(
      .object([
        "id": wireID,
        "result": .object([
          "action": .string(accept ? "accept" : "decline"),
          "content": accept ? .object([:]) : .null,
        ]),
      ]))
  }

  private func unsupported(_ wireID: AgentJSON) async {
    try? await send(
      .object([
        "id": wireID,
        "error": .object([
          "code": .number(-32601), "message": .string("This request is not supported by HeyChomp."),
        ]),
      ]))
  }

  private func interrupt(threadID: String, turnID: String) async {
    nextID += 1
    let packet: AgentJSON = .object([
      "id": .string("engine-\(nextID)"), "method": .string("turn/interrupt"),
      "params": .object(["threadId": .string(threadID), "turnId": .string(turnID)]),
    ])
    try? await send(packet)
  }

  private func remember(conversation: String?, threadID: String, model: ModelRef) {
    guard let conversation else { return }
    conversationOrder.removeAll { $0 == conversation }
    conversationOrder.append(conversation)
    conversations[conversation] = Conversation(threadID: threadID, model: model, seen: nil)
    while conversationOrder.count > Self.maxConversations {
      conversations.removeValue(forKey: conversationOrder.removeFirst())
    }
  }

  private func markSeen(_ input: DriverTurnInput, threadID: String, answer: String) {
    guard let id = input.conversationID, conversations[id]?.threadID == threadID else { return }
    conversations[id]?.seen = Seen(lastID: input.history.last?.id, user: input.userText, answer: answer)
  }

  /// A thread só serve se tiver visto a conversa toda: o histórico novo é o que ela viu
  /// mais o pedido e a resposta dela mesma (nada respondido por outro modelo, nada editado).
  private static func canReuse(_ known: Conversation, _ input: DriverTurnInput) -> Bool {
    guard known.model == input.model, let seen = known.seen else { return false }
    let history = input.history
    var start = 0
    if let last = seen.lastID {
      guard let index = history.lastIndex(where: { $0.id == last }) else { return false }
      start = index + 1
    }
    guard history.count - start == 2 else { return false }
    let user = history[start]
    let assistant = history[start + 1]
    return user.role == "user" && user.text == SecretRedactor.redact(seen.user)
      && assistant.role != "user" && assistant.text.hasPrefix(SecretRedactor.redact(seen.answer))
  }

  /// Esquece a thread de uma conversa (turno que não começou); só se ainda for a mesma.
  private func forget(conversation: String?, threadID: String) {
    counted[threadID] = nil
    guard let conversation, conversations[conversation]?.threadID == threadID else { return }
    conversations.removeValue(forKey: conversation)
    conversationOrder.removeAll { $0 == conversation }
  }

  /// Quantas conversas têm thread guardada (para os testes).
  var knownConversations: Int { conversations.count }

  private func closeThread(_ threadID: String) {
    sinks.removeValue(forKey: threadID)?.finish()
    approvals = approvals.filter { $0.value.threadID != threadID }
  }

  /// Cancelado antes de existir um turno no servidor (handshake, thread/start, turn/start).
  private func cancelledOr(_ event: DriverEvent?, generation: Int?, threadID: String?) async
    -> DriverEvent?
  {
    guard Task.isCancelled else { return event }
    await releaseCancelled(generation: generation, threadID: threadID)
    return nil
  }

  /// Libera o que um turno cancelado segurava. Só derruba o processo (que pode estar
  /// travado) se ainda for o mesmo que o turno usava e ninguém mais o estiver usando;
  /// com outro turno ativo, um processo travado cai pelo prazo de 30 s de cada resposta.
  /// Interno para os testes.
  func releaseCancelled(generation turnGeneration: Int?, threadID: String?) async {
    // O pedido do próprio turno já saiu de `pending` pelo cancelamento.
    if let threadID { closeThread(threadID) }
    guard let turnGeneration, turnGeneration == generation, handle != nil,
      sinks.isEmpty, pending.isEmpty
    else { return }
    await abandon()
  }

  /// Geração do processo atual (muda a cada início ou queda). Para os testes.
  var processGeneration: Int { generation }

  /// Esquece o processo atual e o encerra.
  private func abandon() async {
    let current = handle
    reset()
    await current?.terminate()
  }

  // MARK: Conexão

  private func ensureConnected() async throws {
    while true {
      if connected, handle != nil { return }
      let task: Task<Void, Error>
      if let connecting {
        task = connecting
      } else {
        task = Task { try await self.connect() }
        connecting = task
      }
      do {
        // O cancelamento de quem espera chega à conexão (que derruba o processo).
        try await withTaskCancellationHandler {
          try await task.value
        } onCancel: {
          task.cancel()
        }
        if connecting == task { connecting = nil }
        return
      } catch {
        if connecting == task { connecting = nil }
        // Conexão compartilhada cancelada por outro turno: este tenta de novo.
        guard error is CancellationError, !Task.isCancelled else { throw error }
      }
    }
  }

  private func connect() async throws {
    let started: any EngineProcessHandle
    do {
      started = try process.start(
        executable: executable, arguments: Self.arguments(mcp: mcp),
        environment: Self.environment(parent: parentEnvironment, mcp: mcp), workingDirectory: nil)
    } catch {
      throw Failure(failure: Self.failure("Falha ao iniciar o Codex."))
    }
    generation += 1
    let current = generation
    session = UUID().uuidString
    handle = started
    Task { [lines = started.lines] in
      for await line in lines { self.receive(line, generation: current) }
      self.closed(generation: current)
    }
    do {
      _ = try await request(
        "initialize",
        .object([
          "clientInfo": .object([
            "name": .string("heychomp_engine"), "title": .string("HeyChomp"),
            "version": .string("0.1.0"),
          ]),
          "capabilities": .object(["experimentalApi": .bool(true)]),
        ]))
      try await send(.object(["method": .string("initialized"), "params": .object([:])]))
      let account = try await request("account/read", .object(["refreshToken": .bool(false)]))
      guard account["account"] != .null else {
        throw Failure(
          failure: ProviderFailure(
            cause: .authentication, message: tr("Codex sem login. Entre pelo Codex e tente de novo.", "Codex is not logged in. Log in and try again."),
            resetsAt: nil))
      }
      connected = true
    } catch {
      if generation == current {
        reset()
        await started.terminate()
      }
      throw error
    }
  }

  private func receive(_ line: String, generation current: Int) {
    guard current == generation,
      let packet = try? JSONDecoder().decode(AgentJSON.self, from: Data(line.utf8))
    else { return }
    let method = packet["method"].string
    if method == nil {
      // Resposta a um pedido nosso.
      let id = Self.idText(packet["id"])
      guard let waiter = resolve(id) else { return }
      if packet["error"] != .null {
        let message = Self.clip(
          SecretRedactor.redact(packet["error"]["message"].string ?? "O Codex rejeitou o pedido."), 500)
        waiter.resume(throwing: Failure(failure: Self.failure(message)))
      } else {
        waiter.resume(returning: packet["result"])
      }
      return
    }
    let params = packet["params"]
    if method == "serverRequest/resolved" {
      let resolved = params["requestId"]
      approvals = approvals.filter { $0.value.wireID != resolved }
      return
    }
    if let thread = params["threadId"].string, let sink = sinks[thread] {
      sink.yield(packet)
      return
    }
    if packet["id"] != .null {
      Task { await self.unsupported(packet["id"]) }
    }
  }

  private func closed(generation current: Int) {
    guard current == generation else { return }
    reset()
  }

  /// Esquece o processo atual: pedidos pendentes falham e as threads abertas terminam.
  private func reset() {
    generation += 1
    handle = nil
    connected = false
    let waiters = pending
    pending.removeAll()
    for timer in timers.values { timer.cancel() }
    timers.removeAll()
    for waiter in waiters.values {
      waiter.resume(throwing: Failure(failure: Self.failure(tr("O Codex fechou a conexão (falha de rede).", "Codex closed the connection (network error)."))))
    }
    let open = sinks
    sinks.removeAll()
    for sink in open.values { sink.finish() }
    approvals.removeAll()
    // As threads moram no processo: sem ele, a conversa recomeça com o bloco de contexto.
    conversations.removeAll()
    conversationOrder.removeAll()
  }

  private func request(_ method: String, _ params: AgentJSON) async throws -> AgentJSON {
    guard handle != nil else {
      throw Failure(failure: Self.failure(tr("O Codex fechou a conexão (falha de rede).", "Codex closed the connection (network error).")))
    }
    nextID += 1
    let id = "engine-\(nextID)"
    let packet: AgentJSON = .object([
      "id": .string(id), "method": .string(method), "params": params,
    ])
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { waiter in
        pending[id] = waiter
        if Task.isCancelled {
          resolve(id)?.resume(throwing: CancellationError())
          return
        }
        timers[id] = Task { [sleep] in
          await sleep(Self.replyTimeout)
          guard !Task.isCancelled else { return }
          await self.timedOut(id)
        }
        Task { await self.deliver(packet, id: id) }
      }
    } onCancel: {
      Task { await self.cancelRequest(id) }
    }
  }

  /// Tira o pedido da espera e para o seu cronômetro.
  @discardableResult
  private func resolve(_ id: String) -> CheckedContinuation<AgentJSON, Error>? {
    timers.removeValue(forKey: id)?.cancel()
    return pending.removeValue(forKey: id)
  }

  private func cancelRequest(_ id: String) {
    resolve(id)?.resume(throwing: CancellationError())
  }

  /// Sem resposta no prazo: o app-server é considerado travado e é derrubado.
  private func timedOut(_ id: String) async {
    guard let waiter = resolve(id) else { return }
    waiter.resume(
      throwing: Failure(failure: Self.failure(tr("Tempo esgotado esperando resposta do Codex.", "Timed out waiting for Codex."))))
    await abandon()
  }

  private func deliver(_ packet: AgentJSON, id: String) async {
    do {
      try await send(packet)
    } catch {
      resolve(id)?.resume(
        throwing: Failure(failure: Self.failure(tr("Falha de rede ao escrever no Codex.", "Network error while writing to Codex."))))
    }
  }

  private func send(_ packet: AgentJSON) async throws {
    guard let handle else { throw EngineIOError.closed }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    let line = String(decoding: try encoder.encode(packet), as: UTF8.self)
    try await handle.write(line)
  }

  // MARK: Falhas

  private func turnFailure(_ error: AgentJSON) -> ProviderFailure {
    let message = Self.clip(
      SecretRedactor.redact(error["message"].string ?? tr("O Codex informou falha no turno.", "Codex reported a failure.")), 500)
    let info = error["codexErrorInfo"]
    let code = info.string ?? info.object.keys.first ?? ""
    let mapped: FailureCause? =
      switch code {
      case "usageLimitExceeded": .usageLimit
      case "unauthorized": .authentication
      case "serverOverloaded": .overloaded
      case "httpConnectionFailed", "responseStreamConnectionFailed", "responseStreamDisconnected":
        .network
      default: nil
      }
    var failure = FailureClassifier.classify(statusCode: nil, message: message, resetsAt: nil)
    if let mapped { failure.cause = mapped }
    if failure.cause == .usageLimit || failure.cause == .rateLimit {
      failure.resetsAt = resetTime(in: message)
    }
    return failure
  }

  /// Limite que chega como resposta comum (spec §7.3): só a mensagem final conta.
  private func limitFailure(_ final: String) -> ProviderFailure? {
    // Resposta longa é conversa normal, não aviso de limite.
    guard final.count <= 400 else { return nil }
    let lower = final.lowercased()
    let cause: FailureCause
    if lower.contains("usage limit") {
      cause = .usageLimit
    } else if lower.contains("rate limit") {
      cause = .rateLimit
    } else {
      return nil
    }
    return ProviderFailure(
      cause: cause, message: Self.clip(SecretRedactor.redact(final), 500),
      resetsAt: resetTime(in: final))
  }

  private static let resetPattern = try? NSRegularExpression(
    pattern: #"try again at\s+(\d{1,2}):(\d{2})(?:\s*([ap])\.?\s*m\b\.?)?"#,
    options: [.caseInsensitive])

  /// "try again at H:MM AM/PM" ou "HH:MM", no fuso local; hora já passada = amanhã.
  private func resetTime(in text: String) -> Date? {
    guard let regex = Self.resetPattern,
      let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
      let hourRange = Range(match.range(at: 1), in: text),
      let minuteRange = Range(match.range(at: 2), in: text),
      var hour = Int(text[hourRange]), let minute = Int(text[minuteRange]), minute < 60
    else { return nil }
    if let meridiemRange = Range(match.range(at: 3), in: text) {
      guard (1...12).contains(hour) else { return nil }
      let pm = text[meridiemRange].lowercased() == "p"
      hour = hour % 12 + (pm ? 12 : 0)
    }
    guard hour < 24 else { return nil }
    let now = clock()
    guard let today = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now)
    else { return nil }
    return today > now ? today : calendar.date(byAdding: .day, value: 1, to: today)
  }

  // MARK: Utilidades

  private static func failure(_ message: String) -> ProviderFailure {
    FailureClassifier.classify(statusCode: nil, message: message, resetsAt: nil)
  }

  /// Thread nova leva instruções, pacote e conversa até agora; thread reaproveitada já tem
  /// a conversa e as instruções, e leva só o pacote (se houver) e o pedido.
  private static func prompt(_ input: DriverTurnInput, reusingThread: Bool) -> String {
    let parts =
      reusingThread
      ? [input.handoff ?? "", input.fullText]
      : [input.instructions, input.handoff ?? "", ConversationWindow.block(input.history), input.fullText]
    return parts
      .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
      .joined(separator: "\n\n")
  }

  private static func command(_ value: AgentJSON) -> String? {
    if let text = value.string { return text }
    let parts = value.array.compactMap(\.string)
    return parts.isEmpty ? nil : parts.joined(separator: " ")
  }

  private static func idText(_ id: AgentJSON) -> String {
    if let text = id.string { return text }
    if let number = id.number { return String(Int(number)) }
    return ""
  }

  private static func clip(_ text: String, _ limit: Int) -> String {
    text.count > limit ? String(text.prefix(limit)) + "…" : text
  }
}

/// O Codex escreve recados para o próprio aplicativo no meio da resposta, em linhas como
/// `::nome{...}`. Eles não são para a pessoa. Dentro de um bloco de código nada é tirado.
struct CodexDirectives {
  private var held = "", line = "", inCode = false

  mutating func feed(_ text: String) -> String {
    var out = ""
    for character in text {
      if character == "\n" {
        if held.isEmpty { out.append(character) } else if !Self.isWhole(held) { out += held + "\n" }
        if line.hasPrefix("```") { inCode.toggle() }
        held = ""; line = ""
        continue
      }
      let starts = line.isEmpty && character == ":" && !inCode
      if line.count < 3 { line.append(character) }
      if starts { held = ":" }
      else if held.isEmpty { out.append(character) }
      else {
        held.append(character)
        if !Self.mayBe(held) { out += held; held = "" }
      }
    }
    return out
  }
  mutating func flush() -> String {
    defer { self = CodexDirectives() }
    return Self.isWhole(held) ? "" : held
  }
  static func clean(_ text: String) -> String {
    var filter = CodexDirectives()
    let body = filter.feed(text)
    return body + filter.flush()
  }

  private static func mayBe(_ text: String) -> Bool { text.count < 4_000 && text.wholeMatch(of: /::?|::[a-z][\w-]*(?:\{.*)?/) != nil }
  private static func isWhole(_ text: String) -> Bool { text.wholeMatch(of: /::[a-z][\w-]*\{.*\}\s*/) != nil }
}
