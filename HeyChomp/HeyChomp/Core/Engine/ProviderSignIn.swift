import Foundation

/// Entrar na conta de um provedor sem terminal: a própria ferramenta abre a página de login
/// no navegador e guarda o resultado. O app nunca vê senha, código nem token.
struct ProviderSignIn: Sendable {
  static let supported: Set<ProviderID> = [.codex, .claudeCode, .antigravity]
  /// Tempo para a pessoa concluir no navegador.
  static let timeout: Duration = .seconds(300)

  let process: any EngineProcess
  var parentEnvironment: [String: String] = ProcessInfo.processInfo.environment
  var sleep: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }

  static func arguments(for provider: ProviderID) -> [String]? {
    switch provider {
    case .codex: ["login"]
    case .claudeCode: ["auth", "login"]
    case .antigravity: ["acp"]
    default: nil
    }
  }

  /// Volta quando a ferramenta termina, no prazo ou no cancelamento. Quem chama confere
  /// depois se o login valeu: a saída da ferramenta não é prova.
  func run(_ provider: ProviderID, executable: String) async {
    guard let arguments = Self.arguments(for: provider),
      let handle = try? process.start(
        executable: executable, arguments: arguments,
        environment: ChildEnvironment.build(
          parent: parentEnvironment, allow: ["CLAUDE_CONFIG_DIR", "CODEX_HOME"]),
        workingDirectory: nil)
    else { return }
    let timer = Task { [sleep] in
      await sleep(Self.timeout)
      if !Task.isCancelled { await handle.terminate() }
    }
    await withTaskCancellationHandler {
      if provider == .antigravity {
        await authenticate(handle)
      } else {
        for await _ in handle.lines {}
      }
    } onCancel: {
      Task { await handle.terminate() }
    }
    timer.cancel()
    await handle.terminate()
  }

  private func authenticate(_ handle: any EngineProcessHandle) async {
    let encoder = JSONEncoder()
    func send(_ id: Int, _ method: String, _ params: AgentJSON) async -> Bool {
      let packet: AgentJSON = .object([
        "jsonrpc": .string("2.0"), "id": .number(Double(id)), "method": .string(method), "params": params,
      ])
      guard let data = try? encoder.encode(packet) else { return false }
      return (try? await handle.write(String(decoding: data, as: UTF8.self))) != nil
    }
    guard await send(1, "initialize", AntigravityDriver.initializeParams) else { return }
    for await line in handle.lines {
      guard let packet = try? JSONDecoder().decode(AgentJSON.self, from: Data(line.utf8)),
        packet["method"].string == nil
      else { continue }
      if packet["id"] == .number(2) { return }
      if packet["id"] == .number(1) {
        guard await send(2, "authenticate", .object(["methodId": .string("oauth-personal")])) else { return }
      }
    }
  }
}
