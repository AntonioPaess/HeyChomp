import Foundation
import Testing

/// Processo da CLI simulado: entrega linhas fixas e grava argumentos, ambiente, pasta e stdin.
/// Com `hold`, o stdout fica aberto até `terminate`.
private final class RecordingProcess: EngineProcess, @unchecked Sendable {
  final class Handle: EngineProcessHandle, @unchecked Sendable {
    let lines: AsyncStream<String>
    private let continuation: AsyncStream<String>.Continuation
    private let lock = NSLock()
    private var _written: [String] = []
    private var _terminated = false
    private var _events: [String] = []

    init(lines output: [String], hold: Bool) {
      (lines, continuation) = AsyncStream<String>.makeStream(bufferingPolicy: .unbounded)
      for line in output { continuation.yield(line) }
      if !hold { continuation.finish() }
    }

    var written: [String] { lock.withLock { _written } }
    var terminated: Bool { lock.withLock { _terminated } }
    /// Ordem de `write` e `closeInput`.
    var events: [String] { lock.withLock { _events } }
    func write(_ line: String) async throws {
      lock.withLock {
        _written.append(line)
        _events.append("write")
      }
    }
    func closeInput() async { lock.withLock { _events.append("close") } }
    func terminate() async {
      lock.withLock { _terminated = true }
      continuation.finish()
    }
  }

  private let output: [String]
  private let hold: Bool
  private let lock = NSLock()
  private var _args: [[String]] = []
  private var _environments: [[String: String]] = []
  private var _cwds: [String?] = []
  private var _handles: [Handle] = []

  init(lines: [String], hold: Bool = false) {
    output = lines
    self.hold = hold
  }

  var args: [[String]] { lock.withLock { _args } }
  var environments: [[String: String]] { lock.withLock { _environments } }
  var cwds: [String?] { lock.withLock { _cwds } }
  var handles: [Handle] { lock.withLock { _handles } }

  func start(
    executable: String, arguments: [String], environment: [String: String], workingDirectory: String?
  ) throws -> any EngineProcessHandle {
    let handle = Handle(lines: output, hold: hold)
    lock.withLock {
      _args.append(arguments)
      _environments.append(environment)
      _cwds.append(workingDirectory)
      _handles.append(handle)
    }
    return handle
  }
}

private struct FailingProcess: EngineProcess {
  func start(
    executable: String, arguments: [String], environment: [String: String], workingDirectory: String?
  ) throws -> any EngineProcessHandle { throw EngineIOError.startFailed }
}

private func input(model: String = "sonnet", cwd: String? = nil) -> DriverTurnInput {
  DriverTurnInput(
    model: ModelRef(provider: .claudeCode, model: model, account: nil),
    agent: AgentRef(role: .chomp, id: "chomp", project: nil),
    instructions: "Seja breve.", handoff: nil, userText: "oi", workingDirectory: cwd)
}

private func collect(_ driver: ClaudeCodeDriver, _ turn: DriverTurnInput) async -> [DriverEvent] {
  var events: [DriverEvent] = []
  for await event in driver.run(turn) { events.append(event) }
  return events
}

private let initLine = #"{"type":"system","subtype":"init","session_id":"s1"}"#
private let assistantOi =
  #"{"type":"assistant","message":{"content":[{"type":"text","text":"Oi"}]}}"#

extension LogicTests {
  @Suite(.tags(.engine))
  struct EngineClaudeDriverTests {
    @Test("G33.117 com imagem, a pergunta vai em JSON com a imagem; sem imagem, nada muda")
    func sendsImages() async throws {
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).jpg")
      try Data("foto".utf8).write(to: url)
      defer { try? FileManager.default.removeItem(at: url) }
      let done = #"{"type":"result","subtype":"success","result":"Oi","is_error":false}"#
      let process = RecordingProcess(lines: [initLine, assistantOi, done])
      let driver = ClaudeCodeDriver(executable: "/bin/claude", process: process)
      var turn = input()
      _ = await collect(driver, turn)
      turn.attached = TurnAttachments(images: [TurnImage(path: url.path)])
      _ = await collect(driver, turn)
      #expect(!process.args[0].contains("--input-format"))
      let format = try #require(process.args[1].firstIndex(of: "--input-format"))
      #expect(process.args[1][format + 1] == "stream-json")
      let line = try #require(process.handles[1].written.first)
      let packet = try JSONDecoder().decode(AgentJSON.self, from: Data(line.utf8))
      let content = packet["message"]["content"].array
      #expect(content.count == 2 && content[0]["source"]["data"].string == Data("foto".utf8).base64EncodedString())
      #expect(content[1]["text"].string?.contains("oi") == true && !line.contains("\n"))
      turn.attached = TurnAttachments(images: [TurnImage(path: "/nao/existe.jpg")])
      #expect(await collect(driver, turn).contains { if case .failed = $0 { true } else { false } })
    }

    @Test("Cada leitura do Claude vira um passo com o arquivo, e o resultado só diz que acabou")
    func steps() async throws {
      let process = RecordingProcess(lines: [
        initLine,
        #"{"type":"assistant","message":{"model":"claude-opus-5-6","content":[{"type":"tool_use","id":"t1","name":"Read","input":{"file_path":"/x/Core/A.swift"}},{"type":"tool_use","id":"t2","name":"mcp__heychomp__edit_file","input":{"path":"B.swift"}}]}}"#,
        #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"segredo do arquivo"}]}}"#,
        assistantOi, #"{"type":"result","subtype":"success","is_error":false,"result":"Oi"}"#,
      ])
      let events = await collect(ClaudeCodeDriver(executable: "/bin/claude", process: process), input(cwd: "/tmp/projeto"))
      // A ferramenta do app não repete aqui: quem a executa é que avisa.
      #expect(events == [.activity, .model("claude-opus-5-6"), .step(WorkStep(id: "t1", kind: .read, targets: ["A.swift"])), .activity, .stepEnded("t1", failed: false), .text("Oi"), .finished("Oi")])
    }

    @Test("G32.17 stream-json vira texto e finished")
    func streamJSON() async throws {
      let process = RecordingProcess(lines: [
        initLine, "linha que não é json", #"{"type":"desconhecido"}"#, assistantOi,
        #"{"type":"result","subtype":"success","is_error":false,"result":"Oi"}"#,
      ])
      let driver = ClaudeCodeDriver(executable: "/bin/claude", process: process)
      let events = await collect(driver, input(cwd: "/tmp/projeto"))
      // init, linha que não é json e tipo desconhecido: sinais de vida.
      #expect(events == [.activity, .activity, .activity, .text("Oi"), .finished("Oi")])
      let args = try #require(process.args.first)
      for expected in ["-p", "--output-format", "stream-json", "--permission-mode", "dontAsk", "--restricted", "--strict-mcp-config", "Read,Glob,Grep,WebSearch"] {
        #expect(args.contains(expected))
      }
      #expect(args.contains("--model") && args.contains("sonnet"))
      #expect(process.cwds == ["/tmp/projeto"])
      let handle = try #require(process.handles.first)
      #expect(handle.written.count == 1)
      #expect(handle.written[0].contains("Seja breve.") && handle.written[0].contains("oi"))
      #expect(handle.events == ["write", "close"])
      #expect(handle.terminated)
    }

    @Test("G32.17b modelo default omite --model")
    func defaultModel() async {
      let process = RecordingProcess(lines: [
        #"{"type":"result","subtype":"success","result":"ok"}"#
      ])
      let driver = ClaudeCodeDriver(executable: "claude", process: process)
      _ = await collect(driver, input(model: "default"))
      #expect(process.args.first?.contains("--model") == false)
      // Sem pasta de trabalho, a CLI não lê arquivos do Mac.
      #expect(process.args.first?.contains { $0.contains("Read") } == false)
    }

    @Test("G32.18 resultado de erro de limite vira usageLimit com horário")
    func usageLimit() async {
      let process = RecordingProcess(lines: [
        #"{"type":"result","is_error":true,"result":"Claude AI usage limit reached|1765213200"}"#
      ])
      let driver = ClaudeCodeDriver(executable: "claude", process: process)
      let events = await collect(driver, input())
      guard events.count == 1, case .failed(let failure) = events[0] else {
        Issue.record("esperava uma falha")
        return
      }
      #expect(failure.cause == .usageLimit)
      #expect(failure.resetsAt == Date(timeIntervalSince1970: 1_765_213_200))
      #expect(!failure.message.contains("|"))
    }

    @Test("G32.18c o limite de sessão do Claude é limite, com a hora em que volta, e não falha desconhecida")
    func sessionLimit() async {
      let ended = #"{"type":"result","subtype":"success","is_error":true,"result":"You've hit your session limit · resets 8:10pm"}"#
      let warned = #"{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":1798603800}}"#
      for (lines, reset) in [([ended], nil), ([warned, ended], Date(timeIntervalSince1970: 1_798_603_800))] as [([String], Date?)] {
        let events = await collect(ClaudeCodeDriver(executable: "claude", process: RecordingProcess(lines: lines)), input())
        guard case .failed(let failure)? = events.last else { Issue.record("esperava uma falha"); return }
        #expect(failure.cause == .usageLimit && failure.resetsAt == reset)
      }
    }

    @Test("G32.18b erro de autenticação e outros erros são classificados pelo texto")
    func otherErrors() async {
      let auth = RecordingProcess(lines: [
        #"{"type":"result","subtype":"success","is_error":true,"result":"Invalid API key · Please run /login"}"#
      ])
      let events = await collect(ClaudeCodeDriver(executable: "claude", process: auth), input())
      if case .failed(let failure)? = events.first { #expect(failure.cause == .authentication) }
      else { Issue.record("esperava falha de autenticação") }

      let maxTurns = RecordingProcess(lines: [#"{"type":"result","subtype":"error_max_turns"}"#])
      let second = await collect(ClaudeCodeDriver(executable: "claude", process: maxTurns), input())
      #expect(second.count == 1)
      if case .failed? = second.first {} else { Issue.record("esperava falha") }
    }

    @Test("G33.78 aviso de login da CLI não aparece como resposta")
    func loginNoticeIsNotAnswer() async {
      let process = RecordingProcess(lines: [
        initLine,
        #"{"type":"assistant","message":{"content":[{"type":"text","text":"Not logged in · Please run /login"}]},"error":"authentication_failed"}"#,
        #"{"type":"result","subtype":"success","is_error":true,"result":"Not logged in · Please run /login"}"#,
      ])
      let events = await collect(ClaudeCodeDriver(executable: "claude", process: process), input())
      #expect(events.prefix(2) == [.activity, .activity] && events.count == 3)
      if case .failed(let failure)? = events.last { #expect(failure.cause == .authentication) }
      else { Issue.record("esperava falha de autenticação") }
    }

    @Test("G33.82 texto em pedaços não se repete quando chega inteiro")
    func partialText() async {
      func delta(_ text: String) -> String { #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"\#(text)"}}}"# }
      let process = RecordingProcess(lines: [
        delta("O"), delta("i"), assistantOi, #"{"type":"result","subtype":"success","result":"Oi"}"#,
      ])
      let events = await collect(ClaudeCodeDriver(executable: "claude", process: process), input())
      #expect(events == [.text("O"), .text("i"), .activity, .finished("Oi")])
    }

    @Test("G33.79 login do Claude Code vem da própria CLI")
    func loginStatus() async {
      let out = RecordingProcess(lines: ["{", #""loggedIn": false,"#, #""authMethod": "none""#, "}"])
      #expect(await SystemEngineEnvironment(process: out).confirmsLogin(.claudeCode, executable: "c") == false)
      #expect(out.args.first == ["auth", "status"])
      let logged = RecordingProcess(lines: [#"{"loggedIn":true}"#])
      let environment = SystemEngineEnvironment(process: logged)
      // Segunda pergunta logo em seguida: responde de memória, sem outro processo.
      for _ in 0..<2 { #expect(await environment.confirmsLogin(.claudeCode, executable: "c") == true) }
      #expect(logged.args.count == 1)
      let odd = RecordingProcess(lines: ["unknown command"])
      #expect(await SystemEngineEnvironment(process: odd).confirmsLogin(.claudeCode, executable: "c") == nil)
      let models = RecordingProcess(lines: ["gemini-low\tGemini (Low)"])
      #expect(await SystemEngineEnvironment(process: models).confirmsLogin(.antigravity, executable: "a") == true)
      let signedOut = RecordingProcess(lines: ["Fetching available models..."])
      #expect(await SystemEngineEnvironment(process: signedOut).confirmsLogin(.antigravity, executable: "a") == false)
      #expect(await SystemEngineEnvironment(process: out).confirmsLogin(.codex, executable: "c") == nil)
    }

    @Test("G32.19 ambiente sem tokens herdados")
    func environment() async throws {
      let process = RecordingProcess(lines: [#"{"type":"result","subtype":"success","result":"x"}"#])
      let parent = [
        "ANTHROPIC_API_KEY": "sk-secret", "CLAUDE_CODE_OAUTH_TOKEN": "tok", "OPENAI_API_KEY": "k",
        "HOME": "/Users/x", "CLAUDE_CONFIG_DIR": "/Users/x/.claude-alt", "PATH": "/evil",
      ]
      let driver = ClaudeCodeDriver(
        executable: "claude", process: process, parentEnvironment: parent)
      _ = await collect(driver, input())
      let env = try #require(process.environments.first)
      #expect(env["ANTHROPIC_API_KEY"] == nil)
      #expect(env["CLAUDE_CODE_OAUTH_TOKEN"] == nil)
      #expect(env["OPENAI_API_KEY"] == nil)
      #expect(env["HOME"] == "/Users/x")
      #expect(env["CLAUDE_CONFIG_DIR"] == "/Users/x/.claude-alt")
      #expect(env["PATH"]?.hasPrefix("/opt/homebrew/bin:") == true)
      #expect(env["PATH"]?.contains("/Users/x/.local/bin") == true)
    }

    @Test("G32.20 saída sem result: startFailure sem texto, network com texto")
    func exitWithoutResult() async {
      let silent = RecordingProcess(lines: [initLine])
      let first = await collect(ClaudeCodeDriver(executable: "claude", process: silent), input())
      // A linha init é só sinal de vida.
      #expect(first.count == 2)
      #expect(first.first == .activity)
      if case .failed(let failure)? = first.last { #expect(failure.cause == .startFailure) }
      else { Issue.record("esperava falha") }

      let partial = RecordingProcess(lines: [initLine, assistantOi])
      let second = await collect(ClaudeCodeDriver(executable: "claude", process: partial), input())
      #expect(second.count == 3)
      #expect(second.prefix(2) == [.activity, .text("Oi")])
      if case .failed(let failure)? = second.last { #expect(failure.cause == .network) }
      else { Issue.record("esperava falha") }
    }

    @Test("G32.20b falha ao iniciar o processo vira startFailure")
    func startError() async {
      let events = await collect(ClaudeCodeDriver(executable: "claude", process: FailingProcess()), input())
      #expect(events.count == 1)
      if case .failed(let failure)? = events.first { #expect(failure.cause == .startFailure) }
      else { Issue.record("esperava falha") }
    }

    @Test("G32.20c cancelar o consumidor derruba o processo sem evento de falha")
    func cancelTerminates() async throws {
      let process = RecordingProcess(lines: [initLine, assistantOi], hold: true)
      let driver = ClaudeCodeDriver(executable: "claude", process: process)
      let task = Task { () -> [DriverEvent] in
        var events: [DriverEvent] = []
        for await event in driver.run(input()) {
          events.append(event)
          if case .text = event { break }
        }
        return events
      }
      let events = await task.value
      #expect(events == [.activity, .text("Oi")])
      let handle = try #require(process.handles.first)
      for _ in 0..<200 where !handle.terminated { try await Task.sleep(for: .milliseconds(10)) }
      #expect(handle.terminated)
    }

    @Test("G32.20d um processo por turno")
    func processPerTurn() async {
      let process = RecordingProcess(lines: [#"{"type":"result","subtype":"success","result":"a"}"#])
      let driver = ClaudeCodeDriver(executable: "claude", process: process)
      _ = await collect(driver, input())
      _ = await collect(driver, input())
      #expect(process.handles.count == 2)
      #expect(process.handles.allSatisfy { $0.terminated })
    }
    @Test("G32.45 mensagem só com tool_use vira passo, não texto")
    func toolUseIsActivity() async {
      let toolUse =
        #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"x","name":"Read","input":{}}]}}"#
      let process = RecordingProcess(lines: [
        toolUse, #"{"type":"user","message":{"content":[{"type":"tool_result"}]}}"#, assistantOi,
        #"{"type":"result","subtype":"success","result":"Oi"}"#,
      ])
      let events = await collect(ClaudeCodeDriver(executable: "claude", process: process), input())
      #expect(events == [.step(WorkStep(id: "x", kind: .read)), .activity, .text("Oi"), .finished("Oi")])
    }
  }
}
