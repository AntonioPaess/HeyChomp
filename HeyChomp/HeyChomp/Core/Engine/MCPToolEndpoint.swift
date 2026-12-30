import Foundation

/// Como um driver de CLI chega ao servidor MCP local: endereço, token do driver e o
/// tratador onde o driver liga a sessão de ferramentas do turno.
/// O token é segredo da sessão do app: nunca vai para argumentos de processo, logs nem histórico.
struct MCPLink: Sendable, Equatable {
  var url: URL
  var token: String
  var endpoint: MCPToolEndpoint

  static func == (lhs: MCPLink, rhs: MCPLink) -> Bool {
    lhs.url == rhs.url && lhs.token == rhs.token && lhs.endpoint === rhs.endpoint
  }

  /// Variável de ambiente que leva o token ao Codex.
  static let tokenEnvironmentKey = "HEYCHOMP_MCP_TOKEN"
  /// Nome do servidor nas configurações das CLIs (ferramentas `mcp__heychomp__…`).
  static let serverName = "heychomp"
  /// Prazo de cada chamada de ferramenta no Codex. Passa do prazo da permissão: quem desiste
  /// primeiro é o pedido, que avisa, e não o Codex, que só daria erro.
  static let toolTimeoutSeconds = Int(ActionGate.backgroundTimeout + ProjectCommand.longest) + 60
}

/// Tratador das mensagens MCP (JSON-RPC 2.0) das CLIs, sem transporte: só Foundation, para
/// rodar também fora do Mac. Cada driver tem um token; o driver liga a `ToolSession` do
/// turno ao token no começo e a solta no fim. As chamadas passam pela sessão (tomada de
/// permissão, redação de segredos, limite de chamadas).
actor MCPToolEndpoint {
  static let noActiveTurn = "Nenhum turno ativo."
  static let defaultProtocolVersion = "2025-06-18"

  private var tokens: [String] = []
  private var sessions: [String: ToolSession] = [:]
  private struct Call {
    var token: String
    var session: ToolSession
    var task: Task<String, Never>
  }
  /// Chamadas em andamento: canceladas quando o turno solta a sessão.
  private var calls: [UUID: Call] = [:]

  init() {}

  /// Token novo (32 bytes aleatórios em hex), já registrado e sem sessão.
  func newToken() -> String {
    var generator = SystemRandomNumberGenerator()
    let token = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max, using: &generator)) }
      .joined()
    tokens.append(token)
    return token
  }

  /// Liga (ou solta, com `nil`) a sessão do turno ao token. Token desconhecido é ignorado.
  func bind(_ token: String, to session: ToolSession?) {
    guard let known = match(token) else { return }
    sessions[known] = session
  }

  /// Solta a sessão só se ainda for a mesma (outro turno do mesmo driver pode tê-la trocado).
  func release(_ token: String, from session: ToolSession) {
    guard let known = match(token) else { return }
    for call in calls.values where call.token == known && call.session === session { call.task.cancel() }
    if sessions[known] === session { sessions[known] = nil }
  }

  /// Esquece o token (driver encerrado): passa a responder 401.
  func revoke(_ token: String) {
    guard let known = match(token) else { return }
    sessions[known] = nil
    tokens.removeAll { $0 == known }
    for call in calls.values where call.token == known { call.task.cancel() }
  }

  /// Trata um corpo HTTP. 401 sem corpo para token ausente ou desconhecido; 202 sem corpo
  /// para notificações e respostas; 200 com a resposta JSON-RPC nos demais casos.
  func handle(token: String?, body: Data) async -> (status: Int, body: Data?) {
    guard let token, let known = match(token) else { return (401, nil) }
    guard case .object(let message)? = try? JSONDecoder().decode(JSONValue.self, from: body) else {
      return (400, Self.error(id: .null, code: -32700, message: "Parse error"))
    }
    guard let id = message["id"], id != .null else { return (202, nil) }
    guard case .string(let method)? = message["method"] else {
      // Resposta do cliente a um pedido nosso (não fazemos pedidos): nada a dizer.
      if message["result"] != nil || message["error"] != nil { return (202, nil) }
      return (200, Self.error(id: id, code: -32600, message: "Invalid Request"))
    }
    let params: [String: JSONValue]
    if case .object(let object)? = message["params"] { params = object } else { params = [:] }

    switch method {
    case "initialize":
      let version = params["protocolVersion"].flatMap { value -> String? in
        if case .string(let text) = value { return text }
        return nil
      } ?? Self.defaultProtocolVersion
      return (
        200,
        Self.result(
          id: id,
          .object([
            "protocolVersion": .string(version),
            "capabilities": .object(["tools": .object([:])]),
            "serverInfo": .object([
              "name": .string(MCPLink.serverName), "version": .string("0.1.0"),
            ]),
          ]))
      )
    case "ping":
      return (200, Self.result(id: id, .object([:])))
    case "tools/list":
      let tools = (sessions[known]?.specs ?? []).map { spec -> JSONValue in
        .object([
          "name": .string(spec.name), "description": .string(spec.description),
          "inputSchema": spec.parameters,
        ])
      }
      return (200, Self.result(id: id, .object(["tools": .array(tools)])))
    case "tools/call":
      guard case .string(let name)? = params["name"] else {
        return (200, Self.error(id: id, code: -32602, message: "Invalid params"))
      }
      guard let session = sessions[known] else {
        return (200, Self.result(id: id, Self.content(Self.noActiveTurn, isError: true)))
      }
      let arguments = params["arguments"].map(\.canonical) ?? "{}"
      let text = await run(session, token: known, name: name, arguments: arguments)
      return (200, Self.result(id: id, Self.content(text, isError: false)))
    default:
      return (200, Self.error(id: id, code: -32601, message: "Method not found"))
    }
  }

  /// Chamadas em andamento (para os testes).
  var activeCalls: Int { calls.count }

  /// Roda a chamada até ela acabar, o cliente desistir ou o turno terminar.
  private func run(_ session: ToolSession, token: String, name: String, arguments: String) async -> String {
    let id = UUID()
    let task = Task { await session.call(name, argumentsJSON: arguments) }
    calls[id] = Call(token: token, session: session, task: task)
    defer { calls[id] = nil }
    return await withTaskCancellationHandler {
      await task.value
    } onCancel: {
      task.cancel()
    }
  }

  /// Procura o token comparando todos em tempo constante (sem sair no primeiro acerto).
  private func match(_ candidate: String) -> String? {
    var found: String?
    for token in tokens where Self.constantTimeEquals(token, candidate) {
      found = token
    }
    return found
  }

  /// Igualdade de bytes sem atalho: o tempo não depende de onde está a diferença.
  static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
    let left = Array(lhs.utf8)
    let right = Array(rhs.utf8)
    var difference = UInt64(left.count ^ right.count)
    let length = max(left.count, right.count)
    for index in 0..<length {
      let a = index < left.count ? left[index] : 0
      let b = index < right.count ? right[index] : 0
      difference |= UInt64(a ^ b)
    }
    return difference == 0
  }

  private static func content(_ text: String, isError: Bool) -> JSONValue {
    .object([
      "content": .array([.object(["type": .string("text"), "text": .string(text)])]),
      "isError": .bool(isError),
    ])
  }

  private static func result(id: JSONValue, _ result: JSONValue) -> Data {
    encode(.object(["jsonrpc": .string("2.0"), "id": id, "result": result]))
  }

  private static func error(id: JSONValue, code: Int, message: String) -> Data {
    encode(
      .object([
        "jsonrpc": .string("2.0"), "id": id,
        "error": .object(["code": .number(Double(code)), "message": .string(message)]),
      ]))
  }

  private static func encode(_ value: JSONValue) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    return (try? encoder.encode(value)) ?? Data()
  }
}
