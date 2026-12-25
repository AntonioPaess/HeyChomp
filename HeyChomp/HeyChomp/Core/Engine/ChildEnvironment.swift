import Foundation

/// Ambiente mínimo para processos filhos das CLIs: PATH fixo e só variáveis não secretas
/// da lista. O ambiente passado ao processo SUBSTITUI o do pai; tokens e chaves de API
/// nunca são copiados. `adding` entra por cima, com valores do próprio app (o token do
/// servidor MCP local, só para o driver que o usa).
enum ChildEnvironment {
  static let baseKeys = ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "LC_ALL", "SHELL"]

  static func build(
    parent: [String: String], allow extra: [String], adding values: [String: String] = [:]
  ) -> [String: String] {
    let home = parent["HOME"] ?? NSHomeDirectory()
    var result = [
      "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:"
        + "\(home)/.local/bin:\(home)/.npm-global/bin:\(home)/.bun/bin"
    ]
    for key in baseKeys + extra {
      if let value = parent[key] { result[key] = value }
    }
    result.merge(values) { _, own in own }
    return result
  }
}
