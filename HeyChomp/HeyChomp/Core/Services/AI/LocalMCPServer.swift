import Foundation
import Network

/// Servidor MCP local das CLIs: HTTP/1.1 mínimo (só `POST /mcp`) num `NWListener` preso a
/// `127.0.0.1`, numa porta efêmera. Cada pedido abre uma conexão, recebe uma resposta e
/// fecha. O token vem de `Authorization: Bearer …` e quem decide é o `MCPToolEndpoint`.
final class LocalMCPServer: @unchecked Sendable {
  /// Resultado da leitura de um pedido HTTP (função pura, testada sem rede).
  enum Parsed: Equatable {
    case incomplete
    case request(token: String?, body: Data)
    case reject(Int)
  }

  static let maxBody = 8 * 1_048_576
  static let maxHeader = 16_384
  static let path = "/mcp"

  private let endpoint: MCPToolEndpoint
  private let queue = DispatchQueue(label: "com.heychomp.mcp-server")
  private let lock = NSLock()
  private var listener: NWListener?
  private var _url: URL?
  /// Início em andamento: chamadas simultâneas esperam o mesmo.
  private var starting: Task<Void, Never>?

  init(endpoint: MCPToolEndpoint) {
    self.endpoint = endpoint
  }

  /// Endereço do servidor quando está escutando; `nil` parado.
  var url: URL? { lock.withLock { _url } }

  /// Começa a escutar (se ainda não estiver) e espera a porta ficar pronta.
  func start() async {
    let task = lock.withLock { () -> Task<Void, Never>? in
      if _url != nil { return nil }
      if let starting { return starting }
      let task = Task { await self.open() }
      starting = task
      return task
    }
    await task?.value
  }

  private func open() async {
    defer { lock.withLock { starting = nil } }
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    parameters.allowLocalEndpointReuse = true
    guard let listener = try? NWListener(using: parameters) else { return }
    listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
    lock.withLock { self.listener = listener }
    let port: UInt16? = await withCheckedContinuation { continuation in
      let once = OnceFlag()
      listener.stateUpdateHandler = { state in
        switch state {
        case .ready:
          if once.claim() { continuation.resume(returning: listener.port?.rawValue) }
        case .failed, .cancelled:
          if once.claim() { continuation.resume(returning: nil) }
        default:
          break
        }
      }
      listener.start(queue: queue)
    }
    lock.withLock {
      guard self.listener === listener else { return }
      if let port, port > 0 {
        _url = URL(string: "http://127.0.0.1:\(port)\(Self.path)")
      } else {
        self.listener = nil
      }
    }
    if port == nil { listener.cancel() }
  }

  /// Para de escutar. Conexões em andamento terminam sozinhas.
  func stop() {
    let current = lock.withLock { () -> NWListener? in
      let current = listener
      listener = nil
      _url = nil
      return current
    }
    current?.cancel()
  }

  // MARK: Conexões

  private func accept(_ connection: NWConnection) {
    connection.start(queue: queue)
    receive(on: connection, buffer: Data())
  }

  private func receive(on connection: NWConnection, buffer: Data) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) {
      [weak self] data, _, isComplete, error in
      guard let self else { return connection.cancel() }
      var buffer = buffer
      if let data { buffer.append(data) }
      switch Self.parse(buffer) {
      case .incomplete:
        if isComplete || error != nil { return connection.cancel() }
        self.receive(on: connection, buffer: buffer)
      case .reject(let status):
        Self.respond(on: connection, status: status, body: nil)
      case .request(let token, let body):
        let endpoint = self.endpoint
        let task = Task {
          let reply = await endpoint.handle(token: token, body: body)
          Self.respond(on: connection, status: reply.status, body: reply.body)
        }
        Self.watch(connection, task)
      }
    }
  }

  /// Cliente que fecha a conexão desistiu da chamada: ela é cancelada, para não agir depois.
  private static func watch(_ connection: NWConnection, _ task: Task<Void, Never>) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { _, _, isComplete, error in
      if isComplete || error != nil { return task.cancel() }
      watch(connection, task)
    }
  }

  private static func respond(on connection: NWConnection, status: Int, body: Data?) {
    var head = "HTTP/1.1 \(status) \(reason(status))\r\nConnection: close\r\n"
    if let body {
      head += "Content-Type: application/json\r\nContent-Length: \(body.count)\r\n\r\n"
    } else {
      head += "Content-Length: 0\r\n\r\n"
    }
    var data = Data(head.utf8)
    if let body { data.append(body) }
    connection.send(content: data, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
  }

  private static func reason(_ status: Int) -> String {
    switch status {
    case 200: "OK"
    case 202: "Accepted"
    case 400: "Bad Request"
    case 401: "Unauthorized"
    case 403: "Forbidden"
    case 404: "Not Found"
    case 405: "Method Not Allowed"
    case 411: "Length Required"
    case 413: "Payload Too Large"
    case 431: "Request Header Fields Too Large"
    default: "Error"
    }
  }

  // MARK: Leitura do HTTP

  /// Lê um pedido HTTP/1.1. Só `POST /mcp` com `Content-Length` (sem chunked); corpo até
  /// 1 MiB; cabeçalho até 16 KiB.
  static func parse(_ data: Data) -> Parsed {
    let separator = Data("\r\n\r\n".utf8)
    guard let end = data.range(of: separator) else {
      return data.count > maxHeader ? .reject(431) : .incomplete
    }
    guard end.lowerBound <= maxHeader,
      let head = String(data: data[data.startIndex..<end.lowerBound], encoding: .utf8)
    else { return .reject(431) }
    let lines = head.components(separatedBy: "\r\n")
    let requestLine = lines.first?.split(separator: " ", omittingEmptySubsequences: true) ?? []
    guard requestLine.count == 3 else { return .reject(400) }
    let target = requestLine[1].split(separator: "?", maxSplits: 1).first.map(String.init) ?? ""
    guard target == path else { return .reject(404) }
    guard requestLine[0] == "POST" else { return .reject(405) }

    var length: Int?
    var token: String?
    for line in lines.dropFirst() {
      guard let colon = line.firstIndex(of: ":") else { continue }
      let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
      let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
      switch name {
      case "content-length":
        guard let parsed = Int(value), parsed >= 0 else { return .reject(400) }
        length = parsed
      case "origin":
        // Só navegadores mandam Origin; as CLIs, não.
        return .reject(403)
      case "transfer-encoding":
        return .reject(411)
      case "authorization":
        let parts = value.split(separator: " ", maxSplits: 1)
        if parts.count == 2, parts[0].lowercased() == "bearer" {
          token = parts[1].trimmingCharacters(in: .whitespaces)
        }
      default:
        break
      }
    }
    guard let length else { return .reject(411) }
    guard length <= maxBody else { return .reject(413) }
    let bodyStart = end.upperBound
    guard data.count - bodyStart >= length else { return .incomplete }
    let body = Data(data[bodyStart..<(bodyStart + length)])
    return .request(token: token, body: body)
  }
}

/// Garante que a continuação seja retomada uma só vez.
private final class OnceFlag: @unchecked Sendable {
  private let lock = NSLock()
  private var done = false
  func claim() -> Bool {
    lock.withLock {
      if done { return false }
      done = true
      return true
    }
  }
}
