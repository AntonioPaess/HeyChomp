import Foundation

#if canImport(Darwin)
  import Darwin
#else
  import Glibc
#endif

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

/// Processo filho no próprio grupo, com stdout em linhas e escrita não bloqueante.
/// Encerrar manda SIGTERM ao grupo inteiro e, 1 s depois, SIGKILL: os netos das CLIs
/// (shells, servidores) não ficam órfãos.
final class SystemEngineProcessHandle: EngineProcessHandle, @unchecked Sendable {
  let lines: AsyncStream<String>
  private let group: EngineProcessGroup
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
    writer = try EngineInputWriter(input.fileHandleForWriting)
    stdout = output.fileHandleForReading
    stderr = errors.fileHandleForReading
    do {
      group = try EngineProcessGroup.spawn(
        executable: executable, arguments: arguments, environment: environment,
        workingDirectory: workingDirectory ?? FileManager.default.temporaryDirectory.path,
        stdin: input.fileHandleForReading.fileDescriptor,
        stdout: output.fileHandleForWriting.fileDescriptor,
        stderr: errors.fileHandleForWriting.fileDescriptor,
        parentEnds: [
          input.fileHandleForWriting.fileDescriptor, output.fileHandleForReading.fileDescriptor,
          errors.fileHandleForReading.fileDescriptor,
        ])
    } catch {
      pump.finish()
      writer.close()
      throw EngineIOError.startFailed
    }
    // As pontas do filho fecham aqui; senão o stdout nunca chegaria ao fim.
    try? input.fileHandleForReading.close()
    try? output.fileHandleForWriting.close()
    try? errors.fileHandleForWriting.close()

    stdout.readabilityHandler = { [weak self] handle in self?.consume(handle.availableData) }
    // Descarta stderr: pode conter credenciais ou diagnóstico arbitrário.
    stderr.readabilityHandler = { handle in
      if handle.availableData.isEmpty { handle.readabilityHandler = nil }
    }
    continuation.onTermination = { [weak self] _ in self?.stop() }
    // Um neto pode segurar o stdout aberto: depois de um respiro, encerra mesmo assim.
    group.watch { [weak self] in self?.finish() }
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

  /// Volta quando o grupo saiu ou recebeu SIGKILL (no máximo pouco mais de 1 s): ao fechar
  /// o app ninguém mais estaria aqui para mandar o segundo sinal.
  func terminate() async {
    stop()
    await group.waitUntilStopped()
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

  private func stop() {
    writer.close()
    group.stop()
    finish()
  }
}

/// Filho líder do próprio grupo. O líder só é recolhido (`waitpid`) depois do último sinal:
/// enquanto não for, o número do grupo não pode ser reaproveitado por outro processo.
private final class EngineProcessGroup: @unchecked Sendable {
  static let graceSeconds = 1.0
  /// Tempo entre a saída do líder e o fim forçado do stream.
  static let drainSeconds = 0.5

  private let pid: pid_t
  private let lock = NSLock()
  private var stopping = false
  private var stopped = false
  private var reaped = false

  private init(pid: pid_t) { self.pid = pid }

  static func spawn(
    executable: String, arguments: [String], environment: [String: String], workingDirectory: String,
    stdin: Int32, stdout: Int32, stderr: Int32, parentEnds: [Int32]
  ) throws -> EngineProcessGroup {
    #if canImport(Darwin)
      var actions: posix_spawn_file_actions_t?
      var attributes: posix_spawnattr_t?
      // Só os três descritores abaixo passam ao filho (nada de sockets ou pipes de outro filho).
      let closeOthers = Int16(POSIX_SPAWN_CLOEXEC_DEFAULT)
    #else
      var actions = posix_spawn_file_actions_t()
      var attributes = posix_spawnattr_t()
      let closeOthers: Int16 = 0
    #endif
    for descriptor in parentEnds { _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC) }
    guard posix_spawn_file_actions_init(&actions) == 0 else { throw EngineIOError.startFailed }
    defer { posix_spawn_file_actions_destroy(&actions) }
    guard posix_spawnattr_init(&attributes) == 0 else { throw EngineIOError.startFailed }
    defer { posix_spawnattr_destroy(&attributes) }

    // Sinais no padrão: o filho não herda o que o app ignora ou bloqueia.
    var defaults = sigset_t(), mask = sigset_t()
    sigfillset(&defaults)
    sigdelset(&defaults, SIGKILL)
    sigdelset(&defaults, SIGSTOP)
    sigemptyset(&mask)
    let flags =
      Int16(POSIX_SPAWN_SETPGROUP) | Int16(POSIX_SPAWN_SETSIGDEF) | Int16(POSIX_SPAWN_SETSIGMASK)
      | closeOthers
    guard posix_spawnattr_setflags(&attributes, flags) == 0,
      posix_spawnattr_setpgroup(&attributes, 0) == 0,
      posix_spawnattr_setsigdefault(&attributes, &defaults) == 0,
      posix_spawnattr_setsigmask(&attributes, &mask) == 0,
      posix_spawn_file_actions_adddup2(&actions, stdin, 0) == 0,
      posix_spawn_file_actions_adddup2(&actions, stdout, 1) == 0,
      posix_spawn_file_actions_adddup2(&actions, stderr, 2) == 0,
      posix_spawn_file_actions_addchdir_np(&actions, workingDirectory) == 0
    else { throw EngineIOError.startFailed }

    var argv: [UnsafeMutablePointer<CChar>?] = ([executable] + arguments).map { strdup($0) }
    var envp: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") }
    defer { for pointer in argv + envp { free(pointer) } }
    argv.append(nil)
    envp.append(nil)
    var pid: pid_t = 0
    guard posix_spawn(&pid, executable, &actions, &attributes, argv, envp) == 0, pid > 0 else {
      throw EngineIOError.startFailed
    }
    return EngineProcessGroup(pid: pid)
  }

  /// Espera a saída do líder numa thread própria (o Codex fica vivo por horas), avisa e o
  /// recolhe quando não houver mais sinal a mandar.
  func watch(_ onExit: @escaping @Sendable () -> Void) {
    Thread.detachNewThread { [self] in
      var info = siginfo_t()
      while waitid(P_PID, id_t(pid), &info, WEXITED | WNOWAIT) == -1 && errno == EINTR {}
      Thread.sleep(forTimeInterval: Self.drainSeconds)
      onExit()
      while !reap() { Thread.sleep(forTimeInterval: 0.05) }
    }
  }

  private func reap() -> Bool {
    lock.withLock {
      guard !stopping || stopped else { return false }
      var status: Int32 = 0
      while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
      reaped = true
      return true
    }
  }

  /// SIGTERM ao grupo agora, SIGKILL 1 s depois ao que sobrar. Repetir não faz nada.
  func stop() {
    let first = lock.withLock { () -> Bool in
      guard !stopping, !reaped else { return false }
      stopping = true
      _ = kill(-pid, SIGTERM)
      return true
    }
    guard first else { return }
    DispatchQueue.global().asyncAfter(deadline: .now() + Self.graceSeconds) { [self] in
      lock.withLock {
        _ = kill(-pid, SIGKILL)
        stopped = true
      }
    }
  }

  func waitUntilStopped() async {
    while lock.withLock({ stopping && !stopped && kill(-pid, 0) == 0 }) {
      // Tarefa cancelada não encurta a espera: `sleep` voltaria na hora e giraria em falso.
      await withCheckedContinuation { done in
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.02) { done.resume() }
      }
    }
  }
}

/// `write` do sistema (o nome também existe nos tipos daqui).
private func systemWrite(_ fd: Int32, _ bytes: UnsafeRawPointer, _ count: Int) -> Int {
  write(fd, bytes, count)
}

/// Uma fila cuida de todas as escritas e do fechamento. Escrita não bloqueante:
/// `close` interrompe um pipe cheio sem travar ninguém.
private final class EngineInputWriter: @unchecked Sendable {
  private let handle: FileHandle
  private let queue = DispatchQueue(label: "heychomp.engine-process.write", qos: .utility)
  private let lock = NSLock()
  private var stopped = false

  init(_ handle: FileHandle) throws {
    self.handle = handle
    let fd = handle.fileDescriptor
    #if canImport(Darwin)
      let quiet = fcntl(fd, F_SETNOSIGPIPE, 1) != -1
    #else
      // Sem opção por descritor no Linux: o sinal é ignorado no processo e `write` dá EPIPE.
      let quiet = signal(SIGPIPE, SIG_IGN) != SIG_ERR
    #endif
    guard quiet,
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
          let count = systemWrite(fd, base.advanced(by: offset), bytes.count - offset)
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
