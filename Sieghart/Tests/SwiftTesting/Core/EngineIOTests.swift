import Foundation
import Testing

/// Processo simulado: entrega linhas fixas no stdout e grava o que recebeu.
final class FakeEngineProcess: EngineProcess, @unchecked Sendable {
  final class Handle: EngineProcessHandle, @unchecked Sendable {
    let lines: AsyncStream<String>
    private let lock = NSLock()
    private var _written: [String] = []
    private var _terminated = false

    init(lines output: [String]) {
      lines = AsyncStream { continuation in
        for line in output { continuation.yield(line) }
        continuation.finish()
      }
    }

    var written: [String] { lock.withLock { _written } }
    var terminated: Bool { lock.withLock { _terminated } }

    func write(_ line: String) async throws { lock.withLock { _written.append(line) } }
    func closeInput() async {}
    func terminate() async { lock.withLock { _terminated = true } }
  }

  private let output: [String]
  private let lock = NSLock()
  private var _started: [(String, [String])] = []

  init(lines: [String]) { output = lines }

  var started: [(String, [String])] { lock.withLock { _started } }

  func start(
    executable: String, arguments: [String], environment: [String: String], workingDirectory: String?
  ) throws -> any EngineProcessHandle {
    lock.withLock { _started.append((executable, arguments)) }
    return Handle(lines: output)
  }
}

extension LogicTests {
  @Suite(.tags(.engine))
  struct EngineIOTests {
    @Test("G33.46 terminate encerra o grupo inteiro", .timeLimit(.minutes(1)))
    func terminateKillsGroup() async throws {
      let handle = try SystemEngineProcess().start(
        executable: "/bin/sh", arguments: ["-c", "sleep 30 & echo $!; wait"], environment: [:],
        workingDirectory: nil)
      var lines = handle.lines.makeAsyncIterator()
      let grandchild = try #require(await lines.next().flatMap { pid_t($0) })
      #expect(kill(grandchild, 0) == 0)
      let started = ContinuousClock.now
      await handle.terminate()
      // O neto órfão é recolhido pelo launchd logo depois.
      for _ in 0..<100 where kill(grandchild, 0) == 0 { try await Task.sleep(for: .milliseconds(10)) }
      #expect(kill(grandchild, 0) == -1)
      #expect(ContinuousClock.now - started < .seconds(5))
      #expect(await lines.next() == nil)
    }

    @Test("G33.46b filho que ignora SIGTERM leva SIGKILL; entrada, ambiente e pasta chegam", .timeLimit(.minutes(1)))
    func stubbornChild() async throws {
      let handle = try SystemEngineProcess().start(
        executable: "/bin/sh",
        arguments: ["-c", "trap '' TERM; read x; echo \"$x $NOME $(pwd)\"; echo $$; while :; do sleep 1; done"],
        environment: ["NOME": "teste", "PATH": "/bin:/usr/bin"], workingDirectory: "/usr")
      var lines = handle.lines.makeAsyncIterator()
      try await handle.write("oi")
      #expect(await lines.next() == "oi teste /usr")
      let child = try #require(await lines.next().flatMap { pid_t($0) })
      await handle.terminate()
      for _ in 0..<200 where kill(child, 0) == 0 { try await Task.sleep(for: .milliseconds(10)) }
      #expect(kill(child, 0) == -1)
    }

    @Test("G33.46c executável ausente falha ao iniciar; saída normal fecha o stream", .timeLimit(.minutes(1)))
    func startFailureAndNormalExit() async throws {
      #expect(throws: EngineIOError.startFailed) {
        _ = try SystemEngineProcess().start(
          executable: "/nao/existe", arguments: [], environment: [:], workingDirectory: nil)
      }
      let handle = try SystemEngineProcess().start(
        executable: "/bin/sh", arguments: ["-c", "echo a; echo b"], environment: [:], workingDirectory: nil)
      var output: [String] = []
      for await line in handle.lines { output.append(line) }
      #expect(output == ["a", "b"])
    }

    @Test("G32.01 linhas do processo simulado chegam na ordem e o stream termina")
    func fakeProcessLines() async throws {
      let process: any EngineProcess = FakeEngineProcess(lines: ["a", "b"])
      let handle = try process.start(
        executable: "/usr/local/bin/codex", arguments: ["exec"], environment: [:], workingDirectory: nil)
      var received: [String] = []
      for await line in handle.lines { received.append(line) }
      #expect(received == ["a", "b"])
      try await handle.write("ping")
      await handle.terminate()
      let fake = try #require(handle as? FakeEngineProcess.Handle)
      #expect(fake.written == ["ping"])
      #expect(fake.terminated)
    }

    @Test("G32.01b divisor de linhas aceita CRLF, guarda linhas vazias e recusa linha grande demais")
    func lineSplitter() {
      var splitter = EngineLineSplitter(maxLineBytes: 8)
      #expect(splitter.append(Data("a\r\n\nb".utf8)) == ["a", ""])
      #expect(splitter.append(Data("c\n".utf8)) == ["bc"])
      #expect(splitter.flush() == nil)
      #expect(!splitter.overflowed)
      _ = splitter.append(Data("tail".utf8))
      #expect(splitter.flush() == "tail")
      #expect(splitter.append(Data("123456789".utf8)) == [])
      #expect(splitter.overflowed)
      #expect(SystemEngineProcess.maxLineBytes == 8 * 1024 * 1024)
    }
    @Test("G32.50 linha aceita antes do fim de reserva sempre chega antes de o stream fechar")
    func pumpOrdersLinesAndFinish() async {
      // Leitor do stdout e fim de reserva (0,5 s depois da saída) correm em filas diferentes.
      for round in 0..<300 {
        let (stream, continuation) = AsyncStream<String>.makeStream(bufferingPolicy: .unbounded)
        let pump = EngineLinePump(continuation: continuation, maxLineBytes: 1024)
        let accepted = LockedLines()
        let group = DispatchGroup()
        DispatchQueue.global().async(group: group) {
          for index in 0..<20 {
            let line = "r\(round)-\(index)"
            if pump.consume(Data((line + "\n").utf8)).accepted { accepted.append(line) }
          }
        }
        DispatchQueue.global().async(group: group) { pump.finish() }
        await withCheckedContinuation { done in group.notify(queue: .global()) { done.resume() } }
        var received: [String] = []
        for await line in stream { received.append(line) }
        #expect(received == accepted.lines, "rodada \(round)")
        if received != accepted.lines { break }
      }
    }
  }
}

private final class LockedLines: @unchecked Sendable {
  private let lock = NSLock()
  private var _lines: [String] = []
  var lines: [String] { lock.withLock { _lines } }
  func append(_ line: String) { lock.withLock { _lines.append(line) } }
}
