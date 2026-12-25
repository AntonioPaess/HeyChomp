import Foundation

/// Modelos que cada ferramenta com assinatura oferece na conta da pessoa. Codex e Antigravity
/// respondem por si mesmos; o Claude Code não tem lista e aceita apelidos para o mais novo.
struct CLIModelList: Sendable {
  /// O Fable fica fora: pede créditos pagos à parte da assinatura (conferido em 25/12/2026).
  static let claude = ["opus", "sonnet", "haiku"]
  static let timeout: Duration = .seconds(15)

  let process: any EngineProcess
  var parentEnvironment: [String: String] = ProcessInfo.processInfo.environment
  var sleep: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }

  /// `[]` quando a ferramenta não respondeu.
  func models(_ provider: ProviderID, executable: String) async -> [String] {
    switch provider {
    case .claudeCode: return Self.claude
    case .codex:
      return await read(
        executable, CodexDriver.arguments(mcp: nil), CodexDriver.environment(parent: parentEnvironment)
      ) { await Self.askCodex($0) }
    case .antigravity:
      return await read(executable, ["models"], ChildEnvironment.build(parent: parentEnvironment, allow: [])) {
        handle in
        await handle.closeInput()
        var lines: [String] = []
        for await line in handle.lines { lines.append(line) }
        return Self.antigravity(lines)
      }
    default: return []
    }
  }

  private func read(
    _ executable: String, _ arguments: [String], _ environment: [String: String],
    _ body: (any EngineProcessHandle) async -> [String]
  ) async -> [String] {
    guard
      let handle = try? process.start(
        executable: executable, arguments: arguments, environment: environment, workingDirectory: nil)
    else { return [] }
    let timer = Task { [sleep] in
      await sleep(Self.timeout)
      if !Task.isCancelled { await handle.terminate() }
    }
    let result = await body(handle)
    timer.cancel()
    await handle.terminate()
    return result
  }

  private static func askCodex(_ handle: any EngineProcessHandle) async -> [String] {
    func send(_ packet: [String: AgentJSON]) async -> Bool {
      guard let data = try? JSONEncoder().encode(AgentJSON.object(packet)) else { return false }
      return (try? await handle.write(String(decoding: data, as: UTF8.self))) != nil
    }
    let client: AgentJSON = .object([
      "clientInfo": .object([
        "name": .string("heychomp_engine"), "title": .string("HeyChomp"), "version": .string("0.1.0"),
      ])
    ])
    guard await send(["id": .number(1), "method": .string("initialize"), "params": client]) else { return [] }
    for await line in handle.lines {
      guard let packet = try? JSONDecoder().decode(AgentJSON.self, from: Data(line.utf8)),
        packet["method"].string == nil
      else { continue }
      if packet["id"] == .number(2) { return codex(packet["result"]) }
      if packet["id"] == .number(1) {
        guard await send(["method": .string("initialized"), "params": .object([:])]),
          await send(["id": .number(2), "method": .string("model/list"), "params": .object([:])])
        else { return [] }
      }
    }
    return []
  }

  static func codex(_ result: AgentJSON) -> [String] {
    result["data"].array.filter { $0["hidden"].bool != true }.compactMap { $0["model"].string }
  }

  private static let levels = ["medium", "high", "low", "xhigh"]

  /// `id<TAB>nome` por linha. Cada modelo vem uma vez por nível de raciocínio: fica o médio.
  /// Os "orchestrator" criam outros agentes sozinhos, o que aqui é papel do Chomp.
  static func antigravity(_ lines: [String]) -> [String] {
    let ids = lines.compactMap { line -> String? in
      let parts = line.split(separator: "\t", maxSplits: 1)
      return parts.count == 2 && !parts[0].contains("orchestrator") ? String(parts[0]) : nil
    }
    var seen = Set<String>()
    return ids.compactMap { id in
      let base = ModelName.withoutLevel(id)
      guard seen.insert(base).inserted else { return nil }
      return levels.map { "\(base)-\($0)" }.first(where: ids.contains) ?? id
    }
  }
}

/// Nome de modelo para gente: "gpt-6.2-sol" vira "GPT-6.2 Sol".
enum ModelName {
  static func withoutLevel(_ id: String) -> String {
    for level in ["-xhigh", "-high", "-medium", "-low"] where id.hasSuffix(level) {
      return String(id.dropLast(level.count))
    }
    return id
  }

  /// Só para as ferramentas com assinatura; APIs e modelos locais mostram o nome que têm.
  static func title(_ model: ModelRef) -> String {
    guard [.codex, .claudeCode, .antigravity].contains(model.provider) else { return model.model }
    let id = model.provider == .antigravity ? withoutLevel(model.model) : model.model
    var words: [String] = []
    for part in id.split(separator: "-").map(String.init) {
      let number = part.first?.isNumber == true
      if number, let last = words.last, last.first?.isNumber == true {
        words[words.count - 1] = last + "." + part
      } else if number, words.last == "GPT" {
        words[words.count - 1] = "GPT-" + part
      } else {
        words.append(part == "gpt" ? "GPT" : number ? part : part.prefix(1).uppercased() + part.dropFirst())
      }
    }
    return words.joined(separator: " ")
  }

  /// Família em destaque e o resto como versão: ("Sol", "GPT-6.2"), ("Opus", "Claude 5.5").
  static func parts(_ model: ModelRef) -> (name: String, version: String?) {
    let full = title(model)
    guard [.codex, .claudeCode, .antigravity].contains(model.provider) else { return (full, nil) }
    var words = full.split(separator: " ").map(String.init)
    guard let index = words.lastIndex(where: { $0.first?.isNumber != true }) else { return (full, nil) }
    let name = words.remove(at: index)
    return (name, words.isEmpty ? nil : words.joined(separator: " "))
  }

  /// As listas vêm da mais nova para a mais antiga: a primeira de cada família fica à vista.
  static func newest(_ models: [ModelRef]) -> (newest: [ModelRef], older: [ModelRef]) {
    var seen = Set<String>()
    var result: (newest: [ModelRef], older: [ModelRef]) = ([], [])
    for model in models {
      if seen.insert("\(model.provider.rawValue) \(parts(model).name)").inserted { result.newest.append(model) }
      else { result.older.append(model) }
    }
    return result
  }
}
