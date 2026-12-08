import Darwin
import Foundation

/// Erros da camada de processo e HTTP do motor. Nunca carregam stderr nem corpo bruto.
enum EngineIOError: Error, Sendable, Equatable {
  case startFailed
  case writeFailed
  case closed
  case notHTTP
  case lineTooLong
}

/// Inicia processos de CLI. Injetável: testes usam um processo simulado.
protocol EngineProcess: Sendable {
  func start(
    executable: String, arguments: [String], environment: [String: String], workingDirectory: String?
  ) throws -> any EngineProcessHandle
}

/// Processo em execução. `lines` é o stdout dividido em linhas (stderr é descartado e
/// nunca exposto); o stream termina quando o processo sai.
protocol EngineProcessHandle: Sendable {
  var lines: AsyncStream<String> { get }
  func write(_ line: String) async throws
  /// Fecha o stdin (EOF) depois das escritas pendentes. Repetir ou chamar depois de
  /// `terminate` não faz nada. Só para CLIs que leem o prompt até o EOF.
  func closeInput() async
  func terminate() async
}

/// Faz pedidos HTTP com resposta em linhas (SSE, NDJSON). Injetável.
protocol EngineHTTP: Sendable {
  func stream(_ request: URLRequest) async throws -> (
    status: Int, headers: [String: String], lines: AsyncThrowingStream<String, Error>
  )
}

/// Divide bytes em linhas (`\n`, tirando `\r` final). Linhas vazias são mantidas
/// (separadores de SSE). Uma linha acima de `maxLineBytes` marca `overflowed`.
struct EngineLineSplitter: Sendable {
  let maxLineBytes: Int
  private var buffer = Data()
  private(set) var overflowed = false

  init(maxLineBytes: Int) { self.maxLineBytes = maxLineBytes }

  mutating func append(_ data: Data) -> [String] {
    guard !overflowed else { return [] }
    buffer.append(data)
    var lines: [String] = []
    while let newline = buffer.firstIndex(of: 10) {
      var line = buffer[buffer.startIndex..<newline]
      buffer.removeSubrange(buffer.startIndex...newline)
      guard line.count <= maxLineBytes else { return overflow() }
      if line.last == 13 { line = line.dropLast() }
      lines.append(String(decoding: line, as: UTF8.self))
    }
    if buffer.count > maxLineBytes { return overflow() }
    return lines
  }

  /// Resto sem `\n` final, quando houver.
  mutating func flush() -> String? {
    guard !overflowed, !buffer.isEmpty else { return nil }
    var line = buffer
    buffer = Data()
    if line.last == 13 { line = line.dropLast() }
    return String(decoding: line, as: UTF8.self)
  }

  private mutating func overflow() -> [String] {
    overflowed = true
    buffer = Data()
    return []
  }
}

/// Entrega as linhas do stdout em ordem e fecha o stream uma vez só. Linhas e fim
/// passam pela mesma trava: uma linha aceita antes do fim (inclusive o fim de reserva
/// de 0,5 s depois da saída do processo) sempre chega antes de o stream fechar.
final class EngineLinePump: @unchecked Sendable {
  private let continuation: AsyncStream<String>.Continuation
  private let lock = NSLock()
  private var splitter: EngineLineSplitter
  private var finished = false

  init(continuation: AsyncStream<String>.Continuation, maxLineBytes: Int) {
    self.continuation = continuation
    splitter = EngineLineSplitter(maxLineBytes: maxLineBytes)
  }

  /// Divide e entrega os bytes. Devolve `accepted` = falso se o stream já terminou.
  @discardableResult
  func consume(_ data: Data) -> (accepted: Bool, overflowed: Bool) {
    lock.withLock {
      guard !finished else { return (false, false) }
      // `yield` com buffer ilimitado não bloqueia nem chama de volta: seguro sob a trava.
      for line in splitter.append(data) { continuation.yield(line) }
      return (true, splitter.overflowed)
    }
  }

  /// Entrega o resto e fecha o stream. Devolve se foi esta chamada que fechou.
  @discardableResult
  func finish() -> Bool {
    let first = lock.withLock { () -> Bool in
      guard !finished else { return false }
      finished = true
      if let rest = splitter.flush() { continuation.yield(rest) }
      return true
    }
    // Fora da trava: `finish` chama `onTermination`, que pode voltar aqui.
    if first { continuation.finish() }
    return first
  }
}

// MARK: Processo real

struct SystemEngineProcess: EngineProcess {
  static let maxLineBytes = 8 * 1024 * 1024

  init() {}

  func start(
    executable: String, arguments: [String], environment: [String: String], workingDirectory: String?
  ) throws -> any EngineProcessHandle {
    try SystemEngineProcessHandle(
      executable: executable, arguments: arguments, environment: environment,
      workingDirectory: workingDirectory)
  }
}

/// `Foundation.Process` com stdout em linhas, escrita não bloqueante e término
/// SIGTERM → SIGKILL (1 s). Mesma ideia de `AgentRPCProcess`, sem `@MainActor`.
final class SystemEngineProcessHandle: EngineProcessHandle, @unchecked Sendable {
  let lines: AsyncStream<String>
  private let process = Process()
  private let writer: EngineInputWriter
  private let stdout: FileHandle
  private let stderr: FileHandle
  private let pump: EngineLinePump

  init(
    executable: String, arguments: [String], environment: [String: String], workingDirectory: String?
  ) throws {
    let (stream, continuation) = AsyncStream<String>.makeStream(bufferingPolicy: .unbounded)
    lines = stream
    pump = EngineLinePump(continuation: continuation, maxLineBytes: SystemEngineProcess.maxLineBytes)
    let input = Pipe(), output = Pipe(), errors = Pipe()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.environment = environment
    process.currentDirectoryURL = URL(
      fileURLWithPath: workingDirectory ?? FileManager.default.temporaryDirectory.path)
    process.standardInput = input
    process.standardOutput = output
    process.standardError = errors
    writer = try EngineInputWriter(input.fileHandleForWriting)
    stdout = output.fileHandleForReading
    stderr = errors.fileHandleForReading

    stdout.readabilityHandler = { [weak self] handle in self?.consume(handle.availableData) }
    // Descarta stderr: pode conter credenciais ou diagnóstico arbitrário.
    stderr.readabilityHandler = { handle in _ = handle.availableData }
    process.terminationHandler = { [weak self] _ in
      // Um neto pode segurar o stdout aberto: depois de um respiro, encerra mesmo assim.
      guard let handle = self else { return }
      DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { handle.finish() }
    }
    continuation.onTermination = { [weak self] _ in self?.stop() }
    do {
      try process.run()
    } catch {
      finish()
      writer.close()
      throw EngineIOError.startFailed
    }
  }

  func write(_ line: String) async throws {
    var data = Data(line.utf8)
    data.append(10)
    let payload = data
    try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
      writer.send(payload) { ok in
        if ok { done.resume() } else { done.resume(throwing: EngineIOError.writeFailed) }
      }
    }
  }

  func closeInput() async {
    writer.closeAfterWrites()
  }

  func terminate() async {
    stop()
  }

  private func consume(_ data: Data) {
    guard !data.isEmpty else {
      finish()
      return
    }
    if pump.consume(data).overflowed { stop() }
  }

  /// Entrega o resto e fecha o stream de linhas (uma vez só).
  private func finish() {
    guard pump.finish() else { return }
    stdout.readabilityHandler = nil
    stderr.readabilityHandler = nil
  }

  /// SIGTERM agora, SIGKILL 1 s depois se ainda estiver vivo.
  private func stop() {
    writer.close()
    let child = process
    if child.isRunning {
      child.terminate()
      DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
        if child.isRunning { kill(child.processIdentifier, SIGKILL) }
      }
    }
    finish()
  }
}

/// Uma fila cuida de todas as escritas e do fechamento. Escrita não bloqueante:
/// `close` interrompe um pipe cheio sem travar ninguém.
private final class EngineInputWriter: @unchecked Sendable {
  private let handle: FileHandle
  private let queue = DispatchQueue(label: "sieg.engine-process.write", qos: .utility)
  private let lock = NSLock()
  private var stopped = false

  init(_ handle: FileHandle) throws {
    self.handle = handle
    let fd = handle.fileDescriptor
    guard fcntl(fd, F_SETNOSIGPIPE, 1) != -1,
      fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK) != -1
    else {
      try? handle.close()
      throw EngineIOError.startFailed
    }
  }

  private var isStopped: Bool { lock.withLock { stopped } }

  func send(_ payload: Data, completion: @escaping @Sendable (Bool) -> Void) {
    queue.async { [self] in
      guard !isStopped else { return completion(false) }
      let fd = handle.fileDescriptor
      let success = payload.withUnsafeBytes { bytes -> Bool in
        guard let base = bytes.baseAddress else { return true }
        var offset = 0
        while offset < bytes.count {
          guard !isStopped else { return false }
          let count = Darwin.write(fd, base.advanced(by: offset), bytes.count - offset)
          if count > 0 {
            offset += count
            continue
          }
          if count < 0 && errno == EINTR { continue }
          guard count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) else { return false }
          var descriptor = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
          _ = poll(&descriptor, 1, 50)
        }
        return true
      }
      completion(success)
    }
  }

  /// Fecha na mesma fila, depois das escritas já enfileiradas. Idempotente.
  func closeAfterWrites() {
    queue.async { [self] in
      let first = lock.withLock { () -> Bool in
        let first = !stopped
        stopped = true
        return first
      }
      if first { try? handle.close() }
    }
  }

  func close() {
    let first = lock.withLock { () -> Bool in
      let first = !stopped
      stopped = true
      return first
    }
    guard first else { return }
    queue.async { [self] in try? handle.close() }
  }
}

// MARK: HTTP real

struct SystemEngineHTTP: EngineHTTP {
  private let session: URLSession

  init(session: URLSession = .shared) { self.session = session }

  /// Cabeçalhos com nomes em minúsculas. Linhas vazias são mantidas.
  func stream(_ request: URLRequest) async throws -> (
    status: Int, headers: [String: String], lines: AsyncThrowingStream<String, Error>
  ) {
    let (bytes, response) = try await session.bytes(for: request)
    guard let http = response as? HTTPURLResponse else {
      bytes.task.cancel()
      throw EngineIOError.notHTTP
    }
    var headers: [String: String] = [:]
    for (key, value) in http.allHeaderFields {
      headers[String(describing: key).lowercased()] = String(describing: value)
    }
    let lines = AsyncThrowingStream<String, Error> { continuation in
      let reader = Task {
        var splitter = EngineLineSplitter(maxLineBytes: SystemEngineProcess.maxLineBytes)
        var chunk = Data()
        do {
          for try await byte in bytes {
            chunk.append(byte)
            guard byte == 10 || chunk.count >= 16_384 else { continue }
            for line in splitter.append(chunk) { continuation.yield(line) }
            chunk.removeAll(keepingCapacity: true)
            if splitter.overflowed { throw EngineIOError.lineTooLong }
          }
          for line in splitter.append(chunk) { continuation.yield(line) }
          if splitter.overflowed { throw EngineIOError.lineTooLong }
          if let rest = splitter.flush() { continuation.yield(rest) }
          continuation.finish()
        } catch {
          bytes.task.cancel()
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in
        reader.cancel()
        bytes.task.cancel()
      }
    }
    return (http.statusCode, headers, lines)
  }
}
