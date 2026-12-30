import Foundation

/// A linha da chamada ao vivo: um `codex app-server` só dela, com o login do ChatGPT da pessoa.
/// Aqui o Codex só ouve e fala. O que a pessoa pede sai em `.asked` e quem responde é a equipe do
/// HeyChomp, com as ferramentas e os pedidos de permissão de sempre: esta linha não tem ferramenta,
/// recusa qualquer pedido do Codex e interrompe o turno que ele abriria por conta própria.
/// Recurso experimental do Codex, conferido com o codex-cli 0.180 em 28/12/2026.
actor CodexVoiceLine {
  enum Event: Equatable, Sendable {
    case answer(String)
    case open
    /// Pedaço da fala, de quem chamou ou da voz.
    case words(String, person: Bool)
    case turn(person: Bool)
    case asked(String)
    case ended(String?)
  }

  enum Trouble: Error, Equatable { case start, login, refused(String) }

  nonisolated let events: AsyncStream<Event>
  private let sink: AsyncStream<Event>.Continuation
  private let executable: String
  private let process: any EngineProcess
  private let environment: [String: String]
  private var handle: (any EngineProcessHandle)?
  private var nextID = 0
  private var waiting: [String: CheckedContinuation<AgentJSON, Error>] = [:]
  private var thread: String?
  private var over = false
  static let patience: Duration = .seconds(20)

  init(executable: String, process: any EngineProcess, parentEnvironment: [String: String] = ProcessInfo.processInfo.environment) {
    self.executable = executable
    self.process = process
    environment = CodexDriver.environment(parent: parentEnvironment)
    (events, sink) = AsyncStream.makeStream(of: Event.self)
  }

  func call(offer: String, manner: String) async throws {
    guard let started = try? process.start(
      executable: executable, arguments: CodexDriver.arguments(mcp: nil) + ["-c", "features.apps=false"], environment: environment,
      workingDirectory: nil)
    else { throw Trouble.start }
    handle = started
    Task { [lines = started.lines] in
      for await line in lines { self.receive(line) }
      self.finish(nil)
    }
    _ = try await ask("initialize", .object([
      "clientInfo": .object(["name": .string("heychomp_voice"), "title": .string("HeyChomp"), "version": .string("0.1.0")]),
      "capabilities": .object(["experimentalApi": .bool(true)]),
    ]))
    await send(.object(["method": .string("initialized"), "params": .object([:])]))
    let account = try await ask("account/read", .object(["refreshToken": .bool(false)]))
    // Com chave de API a chamada seria cobrada por fora do plano: só vale o login do ChatGPT.
    guard account["account"]["type"].string == "chatgpt" else { throw Trouble.login }
    let made = try await ask("thread/start", .object([
      "cwd": .string(FileManager.default.temporaryDirectory.path), "approvalPolicy": .string("untrusted"),
      "approvalsReviewer": .string("user"), "sandbox": .string("read-only"), "ephemeral": .bool(true),
    ]))
    guard let id = made["thread"]["id"].string else { throw Trouble.start }
    thread = id
    _ = try await ask("thread/realtime/start", .object([
      "threadId": .string(id), "outputModality": .string("audio"), "version": .string("v3"),
      "transport": .object(["type": .string("webrtc"), "sdp": .string(offer)]),
      "clientManagedHandoffs": .bool(true), "includeStartupContext": .bool(false), "prompt": .string(manner),
    ]))
  }

  /// Entrega à voz algo para ela contar agora.
  func tell(_ text: String) async {
    guard let thread, !over else { return }
    _ = try? await ask("thread/realtime/appendText", .object([
      "threadId": .string(thread), "role": .string("developer"), "text": .string(text),
    ]))
  }

  func hangUp() async {
    let handle = handle
    if let thread, !over { await send(.object(["id": .string("bye"), "method": .string("thread/realtime/stop"), "params": .object(["threadId": .string(thread)])])) }
    finish(nil)
    await handle?.terminate()
  }

  private func finish(_ reason: String?) {
    guard !over else { return }
    over = true
    sink.yield(.ended(reason)); sink.finish()
    for waiter in waiting.values { waiter.resume(throwing: Trouble.start) }
    waiting = [:]
    handle = nil
  }

  private func ask(_ method: String, _ params: AgentJSON) async throws -> AgentJSON {
    guard !over else { throw Trouble.start }
    nextID += 1
    let id = "voice-\(nextID)"
    let clock = Task { [weak self] in
      try? await Task.sleep(for: Self.patience)
      if !Task.isCancelled { await self?.giveUp(id) }
    }
    defer { clock.cancel() }
    return try await withCheckedThrowingContinuation { next in
      waiting[id] = next
      Task { await self.send(.object(["id": .string(id), "method": .string(method), "params": params])) }
    }
  }
  private func giveUp(_ id: String) { waiting.removeValue(forKey: id)?.resume(throwing: Trouble.start) }

  private func send(_ packet: AgentJSON) async {
    guard let data = try? JSONEncoder().encode(packet), let handle else { return }
    try? await handle.write(String(decoding: data, as: UTF8.self))
  }

  private func receive(_ line: String) {
    guard let packet = try? JSONDecoder().decode(AgentJSON.self, from: Data(line.utf8)) else { return }
    guard let method = packet["method"].string else {
      guard let id = packet["id"].string, let waiter = waiting.removeValue(forKey: id) else { return }
      if packet["error"] != .null { waiter.resume(throwing: Trouble.refused(Self.clean(packet["error"]["message"].string))) }
      else { waiter.resume(returning: packet["result"]) }
      return
    }
    let params = packet["params"]
    if packet["id"] != .null {
      // Comando, arquivo, ferramenta: nada disso acontece por esta linha.
      let refusal: AgentJSON = method.hasSuffix("/requestApproval") && method != "item/permissions/requestApproval"
        ? .object(["id": packet["id"], "result": .object(["decision": .string("decline")])])
        : .object(["id": packet["id"], "error": .object(["code": .number(-32601), "message": .string("Not available in a call.")])])
      Task { await self.send(refusal) }
      return
    }
    guard params["threadId"].string == thread else { return }
    let person = params["role"].string == "user"
    switch method {
    case "thread/realtime/sdp": if let sdp = params["sdp"].string { sink.yield(.answer(sdp)) }
    case "thread/realtime/started": sink.yield(.open)
    case "thread/realtime/transcript/delta": if let words = params["delta"].string { sink.yield(.words(words, person: person)) }
    case "thread/realtime/transcript/done": sink.yield(.turn(person: person))
    case "thread/realtime/itemAdded":
      guard params["item"]["type"].string == "handoff_request" else { return }
      // Vale só o que a pessoa disse: a voz não pode inventar um pedido em nome dela.
      let said = params["item"]["active_transcript"].array.filter { $0["role"].string == "user" }.compactMap { $0["text"].string }
      let text = said.joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
      if !text.isEmpty { sink.yield(.asked(text)) }
    case "turn/started":
      guard let thread, let turn = params["turn"]["id"].string else { return }
      nextID += 1
      let stop: AgentJSON = .object(["id": .string("stop-\(nextID)"), "method": .string("turn/interrupt"), "params": .object(["threadId": .string(thread), "turnId": .string(turn)])])
      Task { await self.send(stop) }
    case "thread/realtime/error": finish(Self.clean(params["message"].string))
    case "thread/realtime/closed": finish(params["reason"].string == "requested" ? nil : Self.clean(params["reason"].string))
    default: break
    }
  }
  private static func clean(_ text: String?) -> String { String(SecretRedactor.redact(text ?? "").prefix(300)) }
}
