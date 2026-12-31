import Foundation
import Testing

/// Executor simulado do servidor MCP: grava as chamadas.
private final class MCPExecutor: ToolExecutor, @unchecked Sendable {
  private let lock = NSLock()
  private var _calls: [String] = []
  var calls: [String] { lock.withLock { _calls } }

  func execute(
    _ name: String, arguments: [String: JSONValue], agent: AgentRef, userText: String
  ) async -> ToolOutcome {
    lock.withLock { _calls.append(name) }
    return ToolOutcome(text: "feito: \(name)", confirmed: true)
  }
}

private final class MCPBox<T: Sendable>: @unchecked Sendable {
  private let lock = NSLock()
  private var _items: [T] = []
  var items: [T] { lock.withLock { _items } }
  func add(_ item: T) { lock.withLock { _items.append(item) } }
}

private let mcpAgent = AgentRef(role: .chomp, id: "chomp", project: nil)

private func mcpSpec(_ name: String, effect: ActionKind?) -> EngineToolSpec {
  EngineToolSpec(
    name: name, description: "Ferramenta \(name)",
    parameters: .object(["type": .string("object"), "properties": .object([:])]), effect: effect)
}

private func mcpSession(
  executor: MCPExecutor = MCPExecutor(), requests: MCPBox<ActionRequest> = MCPBox()
) -> ToolSession {
  ToolSession(
    turnID: "turno-mcp",
    specs: [mcpSpec("note.read", effect: nil), mcpSpec("mail.send", effect: .send)],
    agent: mcpAgent, userText: "pedido", history: [], executor: executor,
    authorize: { request in
      requests.add(request)
      return true
    },
    record: { _ in })
}

private func rpc(_ id: Int?, _ method: String, _ params: JSONValue = .object([:])) -> Data {
  var object: [String: JSONValue] = [
    "jsonrpc": .string("2.0"), "method": .string(method), "params": params,
  ]
  if let id { object["id"] = .number(Double(id)) }
  return try! JSONEncoder().encode(JSONValue.object(object))
}

private func decode(_ body: Data?) -> JSONValue? {
  guard let body else { return nil }
  return try? JSONDecoder().decode(JSONValue.self, from: body)
}

private func field(_ value: JSONValue?, _ path: String...) -> JSONValue? {
  var current = value
  for key in path {
    guard case .object(let object)? = current else { return nil }
    current = object[key]
  }
  return current
}

private func toolNames(_ endpoint: MCPToolEndpoint, token: String) async -> [String] {
  let response = await endpoint.handle(token: token, body: rpc(9, "tools/list"))
  guard case .array(let tools)? = field(decode(response.body), "result", "tools") else { return [] }
  return tools.compactMap { field($0, "name")?.plainText }
}

private func callText(_ response: (status: Int, body: Data?)) -> String? {
  guard case .array(let content)? = field(decode(response.body), "result", "content") else { return nil }
  return content.first.flatMap { field($0, "text")?.plainText }
}

private func mcpInput(_ provider: ProviderID, tools: ToolSession?) -> DriverTurnInput {
  DriverTurnInput(
    model: ModelRef(provider: provider, model: "default", account: nil), agent: mcpAgent,
    instructions: "Seja breve.", handoff: nil, userText: "oi", workingDirectory: "/tmp/projeto",
    tools: tools)
}

private func mcpJSON(_ value: AgentJSON) -> String {
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
  return String(decoding: try! encoder.encode(value), as: UTF8.self)
}

/// Roteiro do app-server: handshake, thread t1 e turno u1 que só termina quando o teste quiser.
private let codexHandshake: ScriptedCodexProcess.Script = { packet in
  func reply(_ result: AgentJSON) -> String { mcpJSON(.object(["id": packet["id"], "result": result])) }
  switch packet["method"].string {
  case "initialize": return [reply(.object(["userAgent": .string("codex")]))]
  case "account/read": return [reply(.object(["account": .object(["type": .string("chatgpt")])]))]
  case "thread/start": return [reply(.object(["thread": .object(["id": .string("t1")])]))]
  case "turn/start":
    return [reply(.object(["turn": .object(["id": .string("u1"), "status": .string("inProgress")])]))]
  default: return []
  }
}

private let codexCompleted = mcpJSON(
  .object([
    "method": .string("turn/completed"),
    "params": .object([
      "threadId": .string("t1"), "turn": .object(["id": .string("u1"), "status": .string("completed")]),
    ]),
  ]))

/// Processo do Claude Code simulado que, ao iniciar, inspeciona o arquivo de `--mcp-config`
/// e, ao receber o prompt, pergunta ao servidor quais ferramentas o token enxerga.
private final class ConfigInspectingProcess: EngineProcess, @unchecked Sendable {
  struct Seen {
    var path: String
    var filePermissions: Int?
    var directoryPermissions: Int?
    var contents: String
  }

  final class Handle: EngineProcessHandle, @unchecked Sendable {
    let lines: AsyncStream<String>
    private let continuation: AsyncStream<String>.Continuation
    private let onWrite: @Sendable () async -> Void

    init(hold: Bool, onWrite: @escaping @Sendable () async -> Void) {
      (lines, continuation) = AsyncStream<String>.makeStream(bufferingPolicy: .unbounded)
      self.onWrite = onWrite
      if !hold {
        continuation.yield(#"{"type":"result","subtype":"success","is_error":false,"result":"Oi"}"#)
        continuation.finish()
      }
    }

    func write(_ line: String) async throws { await onWrite() }
    func closeInput() async {}
    func terminate() async { continuation.finish() }
  }

  private let lock = NSLock()
  private let fail: Bool
  private let hold: Bool
  private let onWrite: @Sendable () async -> Void
  private var _args: [[String]] = []
  private var _seen: [Seen] = []

  init(fail: Bool = false, hold: Bool = false, onWrite: @escaping @Sendable () async -> Void = {}) {
    self.fail = fail
    self.hold = hold
    self.onWrite = onWrite
  }

  var args: [[String]] { lock.withLock { _args } }
  var seen: [Seen] { lock.withLock { _seen } }

  func start(
    executable: String, arguments: [String], environment: [String: String], workingDirectory: String?
  ) throws -> any EngineProcessHandle {
    var seen: Seen?
    if let index = arguments.firstIndex(of: "--mcp-config"), index + 1 < arguments.count {
      let path = arguments[index + 1]
      let manager = FileManager.default
      seen = Seen(
        path: path,
        filePermissions: (try? manager.attributesOfItem(atPath: path))?[.posixPermissions] as? Int,
        directoryPermissions: (try? manager.attributesOfItem(
          atPath: (path as NSString).deletingLastPathComponent))?[.posixPermissions] as? Int,
        contents: (try? String(contentsOfFile: path, encoding: .utf8)) ?? "")
    }
    lock.withLock {
      _args.append(arguments)
      if let seen { _seen.append(seen) }
    }
    if fail { throw EngineIOError.startFailed }
    return Handle(hold: hold, onWrite: onWrite)
  }
}

private final class NamesBox: @unchecked Sendable {
  private let lock = NSLock()
  private var _names: [String]?
  var names: [String]? { lock.withLock { _names } }
  func set(_ names: [String]) { lock.withLock { _names = names } }
}

extension LogicTests {
  @Suite(.tags(.engine))
  struct EngineMCPTests {
    @Test("G33.24 initialize e tools/list com token ligado")
    func initializeAndList() async throws {
      let endpoint = MCPToolEndpoint()
      let token = await endpoint.newToken()
      #expect(token.count == 64)
      #expect(token.allSatisfy { $0.isHexDigit })
      #expect(await endpoint.newToken() != token)
      await endpoint.bind(token, to: mcpSession())

      let initialize = await endpoint.handle(
        token: token,
        body: rpc(1, "initialize", .object(["protocolVersion": .string("2025-06-18")])))
      #expect(initialize.status == 200)
      let result = field(decode(initialize.body), "result")
      #expect(field(decode(initialize.body), "id") == .number(1))
      #expect(field(decode(initialize.body), "jsonrpc") == .string("2.0"))
      #expect(field(result, "protocolVersion") == .string("2025-06-18"))
      #expect(field(result, "capabilities", "tools") == .object([:]))
      #expect(field(result, "serverInfo", "name") == .string("heychomp"))

      let list = await endpoint.handle(token: token, body: rpc(2, "tools/list"))
      #expect(list.status == 200)
      guard case .array(let tools)? = field(decode(list.body), "result", "tools") else {
        Issue.record("tools/list sem lista")
        return
      }
      let names = tools.compactMap { field($0, "name")?.plainText }
      #expect(names.contains("note.read") && names.contains("mail.send"))
      let send = try #require(tools.first { field($0, "name") == .string("mail.send") })
      #expect(field(send, "description") == .string("Ferramenta mail.send"))
      #expect(field(send, "inputSchema", "type") == .string("object"))

      let ping = await endpoint.handle(token: token, body: rpc(3, "ping"))
      #expect(field(decode(ping.body), "result") == .object([:]))
      // Notificação (sem id): 202 sem corpo.
      let notification = await endpoint.handle(token: token, body: rpc(nil, "notifications/initialized"))
      #expect(notification.status == 202)
      #expect(notification.body == nil)
      // Método desconhecido: erro JSON-RPC.
      let unknown = await endpoint.handle(token: token, body: rpc(4, "resources/list"))
      #expect(field(decode(unknown.body), "error", "code") == .number(-32601))
      // Corpo que não é JSON.
      let garbage = await endpoint.handle(token: token, body: Data("nada".utf8))
      #expect(garbage.status == 400)
    }

    @Test("G33.25 sem token ou com token errado responde 401 e não executa")
    func unauthorized() async {
      let endpoint = MCPToolEndpoint()
      let executor = MCPExecutor()
      let token = await endpoint.newToken()
      await endpoint.bind(token, to: mcpSession(executor: executor))
      let call = rpc(
        1, "tools/call", .object(["name": .string("note.read"), "arguments": .object([:])]))

      for wrong: String? in [nil, "", String(repeating: "0", count: 64), token + "0", String(token.dropLast())] {
        let response = await endpoint.handle(token: wrong, body: call)
        #expect(response.status == 401)
        #expect(response.body == nil)
      }
      // Token de um driver sem turno ativo: lista vazia e nenhuma execução.
      let other = await endpoint.newToken()
      #expect(await toolNames(endpoint, token: other).isEmpty)
      let idle = await endpoint.handle(token: other, body: call)
      #expect(idle.status == 200)
      #expect(callText(idle) == "Nenhum turno ativo.")
      // Turno encerrado: o token perde a sessão.
      await endpoint.bind(token, to: nil)
      #expect(callText(await endpoint.handle(token: token, body: call)) == "Nenhum turno ativo.")
      // Token revogado (driver encerrado): 401.
      await endpoint.revoke(other)
      #expect(await endpoint.handle(token: other, body: call).status == 401)
      #expect(executor.calls.isEmpty)
    }

    @Test("G33.26 tools/call executa pela sessão e passa pela tomada")
    func callThroughGate() async {
      let endpoint = MCPToolEndpoint()
      let executor = MCPExecutor()
      let requests = MCPBox<ActionRequest>()
      let token = await endpoint.newToken()
      await endpoint.bind(token, to: mcpSession(executor: executor, requests: requests))

      let response = await endpoint.handle(
        token: token,
        body: rpc(
          7, "tools/call",
          .object(["name": .string("mail.send"), "arguments": .object(["target": .string("ana")])])))
      #expect(response.status == 200)
      #expect(field(decode(response.body), "id") == .number(7))
      #expect(callText(response) == "feito: mail.send")
      #expect(field(decode(response.body), "result", "isError") == .bool(false))
      if case .array(let content)? = field(decode(response.body), "result", "content") {
        #expect(field(content.first, "type") == .string("text"))
      }
      #expect(executor.calls == ["mail.send"])
      #expect(requests.items.map(\.tool) == ["mail.send"])
      #expect(requests.items.first?.kind == .send)
    }

    @Test("G33.27 Codex sobe com o servidor MCP e o token só no ambiente")
    func codexLaunch() async throws {
      let endpoint = MCPToolEndpoint()
      let token = await endpoint.newToken()
      let url = URL(string: "http://127.0.0.1:4242/mcp")!
      let process = ScriptedCodexProcess(script: codexHandshake)
      let parent = ["HOME": "/Users/teste", "HEYCHOMP_MCP_TOKEN": "vazou-do-pai"]
      let driver = CodexDriver(
        executable: "/opt/homebrew/bin/codex", process: process, parentEnvironment: parent,
        mcp: MCPLink(url: url, token: token, endpoint: endpoint))

      let turn = Task { () -> [DriverEvent] in
        var events: [DriverEvent] = []
        for await event in driver.run(mcpInput(.codex, tools: mcpSession())) { events.append(event) }
        return events
      }
      // Durante o turno o token enxerga as ferramentas da sessão.
      var bound = false
      for _ in 0..<5000 {
        if await !toolNames(endpoint, token: token).isEmpty, process.handles.first?.written.count ?? 0 >= 5 {
          bound = true
          break
        }
        try? await Task.sleep(for: .milliseconds(1))
      }
      #expect(bound)
      try #require(process.handles.first).emit(codexCompleted)
      #expect(await turn.value.last == .finished(""))
      // Fim do turno: a sessão é solta.
      #expect(await toolNames(endpoint, token: token).isEmpty)

      let args = try #require(process.started.first).1
      #expect(Array(args.prefix(3)) == ["app-server", "--listen", "stdio://"])
      #expect(args.contains(#"mcp_servers.heychomp.url="http://127.0.0.1:4242/mcp""#))
      #expect(args.contains(#"mcp_servers.heychomp.bearer_token_env_var="HEYCHOMP_MCP_TOKEN""#))
      #expect(args.contains("mcp_servers.heychomp.tool_timeout_sec=46860"))
      #expect(args.filter { $0 == "-c" }.count == 3 + CodexDriver.noScreen.count / 2)
      // Nada que mexa na tela ou no navegador por fora do cartão de permissão.
      for name in ["cua_repl", "node_repl", "computer-use", "computer_use"] { #expect(args.contains("mcp_servers.\(name).enabled=false")) }
      #expect(args.contains("features.plugins=false") && args.contains("features.computer_use=false"))
      #expect(!args.contains { $0.contains(token) })
      let environment = try #require(process.environments.first)
      #expect(environment["HEYCHOMP_MCP_TOKEN"] == token)

      // Sem MCP: nem flags nem a variável (mesmo que o pai a tenha).
      let plain = ScriptedCodexProcess(script: codexHandshake)
      let other = CodexDriver(
        executable: "/opt/homebrew/bin/codex", process: plain, parentEnvironment: parent)
      let plainTurn = Task { () -> [DriverEvent] in
        var events: [DriverEvent] = []
        for await event in other.run(mcpInput(.codex, tools: nil)) { events.append(event) }
        return events
      }
      for _ in 0..<5000 where (plain.handles.first?.written.count ?? 0) < 5 { try? await Task.sleep(for: .milliseconds(1)) }
      try #require(plain.handles.first).emit(codexCompleted)
      _ = await plainTurn.value
      #expect(plain.started.first?.1 == ["app-server", "--listen", "stdio://"] + CodexDriver.noScreen)
      #expect(plain.environments.first?["HEYCHOMP_MCP_TOKEN"] == nil)
    }

    @Test("G33.28 Claude Code recebe o arquivo de configuração e ele some no fim")
    func claudeConfigFile() async throws {
      let endpoint = MCPToolEndpoint()
      let token = await endpoint.newToken()
      let url = URL(string: "http://127.0.0.1:4243/mcp")!
      let state = FileManager.default.temporaryDirectory
        .appendingPathComponent("engine-mcp-\(UUID().uuidString)")
      defer { try? FileManager.default.removeItem(at: state) }
      let link = MCPLink(url: url, token: token, endpoint: endpoint)
      let names = NamesBox()
      let process = ConfigInspectingProcess(onWrite: {
        names.set(await toolNames(endpoint, token: token))
      })
      let driver = ClaudeCodeDriver(
        executable: "/bin/claude", process: process, mcp: link, stateDirectory: state)

      var events: [DriverEvent] = []
      for await event in driver.run(mcpInput(.claudeCode, tools: mcpSession())) { events.append(event) }
      #expect(events.last == .finished("Oi"))

      let args = try #require(process.args.first)
      let seen = try #require(process.seen.first)
      #expect(args.contains("--allowedTools") && args.contains { $0.hasSuffix("WebSearch,mcp__heychomp") })
      #expect(!args.contains { $0.contains(token) })
      #expect(seen.path.hasPrefix(state.appendingPathComponent("tmp").path))
      #expect((seen.path as NSString).lastPathComponent.hasPrefix("mcp-"))
      #expect(seen.filePermissions == 0o600)
      #expect(seen.directoryPermissions == 0o700)
      let config = try #require(
        try? JSONDecoder().decode(JSONValue.self, from: Data(seen.contents.utf8)))
      let server = field(config, "mcpServers", "heychomp")
      #expect(field(server, "type") == .string("http"))
      #expect(field(server, "url") == .string("http://127.0.0.1:4243/mcp"))
      #expect(field(server, "headers", "Authorization") == .string("Bearer \(token)"))
      // Durante o turno o token enxergava a sessão; depois, não mais.
      #expect(names.names?.contains("mail.send") == true)
      #expect(await toolNames(endpoint, token: token).isEmpty)
      #expect(!FileManager.default.fileExists(atPath: seen.path))

      // Falha ao iniciar: o arquivo também some.
      let failing = ConfigInspectingProcess(fail: true)
      let broken = ClaudeCodeDriver(
        executable: "/bin/claude", process: failing, mcp: link, stateDirectory: state)
      for await _ in broken.run(mcpInput(.claudeCode, tools: mcpSession())) {}
      let failedPath = try #require(failing.seen.first).path
      #expect(!FileManager.default.fileExists(atPath: failedPath))

      // Turno cancelado pelo consumidor: o arquivo também some.
      let holding = ConfigInspectingProcess(hold: true)
      let cancelled = ClaudeCodeDriver(
        executable: "/bin/claude", process: holding, mcp: link, stateDirectory: state)
      let stream = cancelled.run(mcpInput(.claudeCode, tools: mcpSession()))
      let consumer = Task { for await _ in stream {} }
      let limit = ContinuousClock.now + .seconds(20)
      while holding.seen.isEmpty, ContinuousClock.now < limit { try? await Task.sleep(for: .milliseconds(1)) }
      let heldPath = try #require(holding.seen.first).path
      consumer.cancel()
      _ = await consumer.value
      var gone = false
      while !gone, ContinuousClock.now < limit {
        gone = !FileManager.default.fileExists(atPath: heldPath)
        if !gone { try? await Task.sleep(for: .milliseconds(1)) }
      }
      #expect(gone)
      #expect(await toolNames(endpoint, token: token).isEmpty)

      // Sem MCP: nenhuma flag nova.
      let plain = ConfigInspectingProcess()
      let noMCP = ClaudeCodeDriver(executable: "/bin/claude", process: plain)
      for await _ in noMCP.run(mcpInput(.claudeCode, tools: nil)) {}
      #expect(plain.args.first?.contains("--mcp-config") == false)
      #expect(plain.args.first?.contains { $0.contains("mcp__") } == false)
    }

    @Test("G33.29 servidor real escuta só em localhost")
    func localListener() async throws {
      let server = LocalMCPServer(endpoint: MCPToolEndpoint())
      await server.start()
      defer { server.stop() }
      let url = try #require(server.url)
      #expect(url.host == "127.0.0.1")
      #expect(url.path == "/mcp")
      #expect((url.port ?? 0) > 0)
      server.stop()
      #expect(server.url == nil)
    }

    @Test("G33.51 inícios simultâneos usam o mesmo servidor")
    func concurrentStart() async {
      let server = LocalMCPServer(endpoint: MCPToolEndpoint())
      defer { server.stop() }
      let urls = await withTaskGroup(of: URL?.self) { group in
        for _ in 0..<8 {
          group.addTask {
            await server.start()
            return server.url
          }
        }
        return await group.reduce(into: [URL?]()) { $0.append($1) }
      }
      #expect(urls.allSatisfy { $0 != nil } && Set(urls).count == 1)
    }

    /// Sessão cuja permissão só chega quando o teste quer ou quando a chamada é cancelada.
    private func waitingSession(_ executor: MCPExecutor, _ asked: MCPBox<ActionRequest>) -> ToolSession {
      ToolSession(
        turnID: "turno-espera", specs: [mcpSpec("mail.send", effect: .send)], agent: mcpAgent,
        userText: "pedido", history: [], executor: executor,
        authorize: { request in
          asked.add(request)
          while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
          return true
        }, record: { _ in })
    }

    @Test("G33.52 turno que solta a sessão cancela a chamada que esperava permissão")
    func releaseCancelsWaitingCall() async {
      let endpoint = MCPToolEndpoint()
      let token = await endpoint.newToken()
      let executor = MCPExecutor(), asked = MCPBox<ActionRequest>()
      let session = waitingSession(executor, asked)
      await endpoint.bind(token, to: session)
      let call = Task {
        await endpoint.handle(token: token, body: rpc(1, "tools/call", .object(["name": .string("mail.send")])))
      }
      while asked.items.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
      await endpoint.release(token, from: session)
      #expect(callText(await call.value) == ToolSession.cancelled)
      #expect(executor.calls.isEmpty)
    }

    @Test("G33.53 cliente que fecha a conexão não deixa a ação para depois")
    func clientDisconnectCancels() async throws {
      let endpoint = MCPToolEndpoint()
      let token = await endpoint.newToken()
      let executor = MCPExecutor(), asked = MCPBox<ActionRequest>()
      let session = waitingSession(executor, asked)
      await endpoint.bind(token, to: session)
      let server = LocalMCPServer(endpoint: endpoint)
      await server.start()
      defer { server.stop() }
      var request = URLRequest(url: try #require(server.url))
      request.httpMethod = "POST"
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
      request.httpBody = rpc(1, "tools/call", .object(["name": .string("mail.send")]))
      let sent = request
      let client = URLSession(configuration: .ephemeral)
      let call = Task { try await client.data(for: sent) }
      while asked.items.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
      call.cancel()
      client.invalidateAndCancel()
      for _ in 0..<400 {
        if await endpoint.activeCalls == 0 { break }
        try await Task.sleep(for: .milliseconds(5))
      }
      #expect(await endpoint.activeCalls == 0)
      #expect(executor.calls.isEmpty)
    }

    @Test("G33.29b HTTP mínimo: só POST /mcp, token do Bearer e corpo até 8 MiB")
    func httpParsing() {
      func request(_ head: String, body: String = "") -> Data { Data((head + "\r\n\r\n" + body).utf8) }

      let ok = request(
        "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\nauthorization: Bearer abc123\r\nContent-Length: 2",
        body: "{}")
      #expect(LocalMCPServer.parse(ok) == .request(token: "abc123", body: Data("{}".utf8)))
      let partial = request("POST /mcp HTTP/1.1\r\nContent-Length: 10", body: "{}")
      #expect(LocalMCPServer.parse(partial) == .incomplete)
      #expect(LocalMCPServer.parse(Data("POST /mcp HTTP/1.1\r\n".utf8)) == .incomplete)
      let noToken = request("POST /mcp HTTP/1.1\r\nContent-Length: 0")
      #expect(LocalMCPServer.parse(noToken) == .request(token: nil, body: Data()))
      #expect(LocalMCPServer.parse(request("GET /mcp HTTP/1.1")) == .reject(405))
      #expect(LocalMCPServer.parse(request("POST /outro HTTP/1.1\r\nContent-Length: 0")) == .reject(404))
      let huge = request("POST /mcp HTTP/1.1\r\nContent-Length: \(LocalMCPServer.maxBody + 1)")
      #expect(LocalMCPServer.parse(huge) == .reject(413))
      #expect(LocalMCPServer.parse(request("POST /mcp HTTP/1.1")) == .reject(411))
      let browser = request("POST /mcp HTTP/1.1\r\nOrigin: http://exemplo.com\r\nContent-Length: 0")
      #expect(LocalMCPServer.parse(browser) == .reject(403))
      #expect(LocalMCPServer.parse(Data(repeating: 65, count: 20_000)) == .reject(431))
    }
  }
}
