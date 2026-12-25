import Foundation

/// A conta em que a pessoa já entrou neste Mac pela ferramenta oficial do GitHub (`gh`).
/// Só é lida quando ela clica em Conectar.
struct GitHubAccount: Sendable {
  var process: any EngineProcess = SystemEngineProcess()
  var parentEnvironment: [String: String] = ProcessInfo.processInfo.environment
  var locate: @Sendable () -> String? = { Self.installed() }

  static func installed() -> String? {
    SystemEngineEnvironment.mergedSearchPath(environmentPATH: "", home: NSHomeDirectory())
      .map { $0 + "/gh" }.first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  func token() async -> String? {
    guard let executable = locate(),
      let handle = try? process.start(
        executable: executable, arguments: ["auth", "token", "--hostname", "github.com"],
        environment: ChildEnvironment.build(parent: parentEnvironment, allow: ["GH_CONFIG_DIR"]), workingDirectory: nil)
    else { return nil }
    let timer = Task { try? await Task.sleep(for: .seconds(10)); if !Task.isCancelled { await handle.terminate() } }
    defer { timer.cancel() }
    var token: String?
    for await line in handle.lines where token == nil && !line.isEmpty { token = line }
    await handle.terminate()
    return token
  }
}
