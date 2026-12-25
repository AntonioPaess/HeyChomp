import Foundation

/// Janela da conversa que vai ao modelo junto com o pedido: as mensagens mais novas que
/// cabem no limite, sem segredos.
enum ConversationWindow {
  /// Teto da janela, em caracteres, qualquer que seja o modelo.
  static let maximumChars = 24_000

  /// Limite para um modelo com esta janela de contexto.
  static func limit(contextTokens: Int) -> Int {
    min(maximumChars, HandoffPack.budget(contextTokens: contextTokens))
  }

  /// As entradas mais novas que cabem em `limitChars`, na ordem original e redigidas.
  static func recent(_ entries: [TranscriptEntry], limitChars: Int) -> [TranscriptEntry] {
    var kept: [TranscriptEntry] = []
    var used = 0
    for entry in entries.reversed() {
      var item = entry
      item.text = SecretRedactor.redact(entry.text)
      used += item.text.count
      if used > limitChars { break }
      kept.append(item)
    }
    return kept.reversed()
  }

  /// "Conversa até agora:" seguido de uma linha por mensagem; vazio sem entradas.
  static func block(_ entries: [TranscriptEntry]) -> String {
    guard !entries.isEmpty else { return "" }
    let lines = entries.map { "\($0.role == "user" ? "Usuário" : "Assistente"): \($0.text)" }
    return (["Conversa até agora:"] + lines).joined(separator: "\n")
  }
}
