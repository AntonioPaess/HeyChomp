import Foundation

/// Ajustes do motor escolhidos pelo usuário (tela Provedores e conversa). Ficam em
/// `<estado>/engine-settings.json`, com escrita atômica e permissão 0600.
struct EngineSettings: Codable, Sendable, Equatable {
  static let fileName = "engine-settings.json"

  /// Provedores que o usuário desligou: não entram no plano.
  var disabledProviders: Set<ProviderID> = []
  /// Modelo padrão de cada provedor de API ou local (no lugar de `"default"`).
  var defaultModel: [ProviderID: String] = [:]
  /// Modelo escolhido para cada agente (id do agente), usado quando o pedido não traz escolha.
  var agentModel: [String: ModelRef] = [:]
  /// Para qual modelo ir quando a conta de um provedor acabar. Opcional: arquivo antigo não tem o
  /// campo, e sem isso a leitura falharia e apagaria os outros ajustes.
  var afterLimit: [ProviderID: ModelRef]?
  /// Nível de acesso de cada agente; copiado para `GateState.levels`.
  var accessLevels: [String: AccessLevel] = [:]
  /// Quem alcança cada dado, escolhido no Cofre. Opcional para abrir arquivos antigos.
  var reach: [String: TeamReach]?

  init(
    disabledProviders: Set<ProviderID> = [], defaultModel: [ProviderID: String] = [:],
    agentModel: [String: ModelRef] = [:], accessLevels: [String: AccessLevel] = [:]
  ) {
    self.disabledProviders = disabledProviders
    self.defaultModel = defaultModel
    self.agentModel = agentModel
    self.accessLevels = accessLevels
  }

  /// Lê da pasta de estado; arquivo ausente ou ilegível dá os ajustes vazios.
  static func load(from directory: URL) -> EngineSettings {
    let url = directory.appendingPathComponent(fileName)
    guard let data = try? Data(contentsOf: url),
      let settings = try? JSONDecoder().decode(EngineSettings.self, from: data)
    else { return EngineSettings() }
    return settings
  }

  /// Grava de forma atômica: arquivo temporário 0600 na mesma pasta (0700) e `rename`.
  @discardableResult
  func save(to directory: URL) -> Bool {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(self) else { return false }
    return EngineFiles.writeAtomically(data, to: directory.appendingPathComponent(Self.fileName))
  }
}

/// Escrita atômica e privada dos arquivos de estado do motor (só Foundation e POSIX).
enum EngineFiles {
  static func writeAtomically(_ data: Data, to destination: URL) -> Bool {
    let manager = FileManager.default
    let directory = destination.deletingLastPathComponent()
    do {
      try manager.createDirectory(
        at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    } catch {
      return false
    }
    let temporary = directory.appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString)")
    guard manager.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600])
    else { return false }
    guard rename(temporary.path, destination.path) == 0 else {
      try? manager.removeItem(at: temporary)
      return false
    }
    return true
  }
}
