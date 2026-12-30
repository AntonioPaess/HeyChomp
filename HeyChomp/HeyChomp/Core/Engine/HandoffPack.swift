import Foundation

struct TranscriptEntry: Codable, Sendable, Equatable {
  var id: String
  var role: String
  var text: String
  var date: Date
}

struct CompletedStep: Codable, Sendable, Equatable {
  var tool: String
  var summary: String
  var idempotencyKey: String
  var hadEffect: Bool
  /// O que o especialista devolveu: quem assume não pode pedir de novo o que já foi feito.
  var result: String? = nil
  /// O arquivo ou o comando, inteiro: no resumo ele pode ficar depois do corte.
  var target: String? = nil
}

extension [CompletedStep] {
  /// Os arquivos em que o turno mexeu, sem repetir e na ordem da última mudança.
  var changedFiles: [String] { targets { $0 != "run_command" && $0 != "open_file" } }
  var commands: [String] { targets { $0 == "run_command" } }
  private func targets(_ keep: (String) -> Bool) -> [String] {
    var seen: Set<String> = []
    var last: [String] = []
    for step in reversed() where keep(step.tool) {
      if let target = step.target, seen.insert(target).inserted { last.append(target) }
    }
    return [String](last.prefix(20).reversed())
  }
}

struct HandoffInput: Sendable {
  var summary: String?
  var entries: [TranscriptEntry]
  var openPlan: [String]
  /// O bilhete que o próprio modelo foi escrevendo, e o texto que ele não terminou.
  var note: String? = nil
  var unfinished: String? = nil
  var changedFiles: [String]
  var commands: [String]
  var steps: [CompletedStep]
  var interrupted: (model: ModelRef, failure: ProviderFailure)?
  var targetContextTokens: Int
}

enum SecretRedactor {
  private static let patterns: [NSRegularExpression] = [
    // `sk-or-` vem antes do `sk-` genérico, que não pega o hífen de `sk-or-v1-…`.
    "sk-ant-[A-Za-z0-9_-]+", "sk-proj-[A-Za-z0-9_-]+", "sk-or-[A-Za-z0-9_-]+", "sk-[A-Za-z0-9]{20,}",
    "ghp_[A-Za-z0-9]{20,}", "github_pat_[A-Za-z0-9_]{20,}", "xox[bpas]-[A-Za-z0-9-]+",
    "AKIA[0-9A-Z]{16}", "AIza[0-9A-Za-z_-]{30,}", "xai-[A-Za-z0-9]{20,}",
    "(?i)bearer [A-Za-z0-9._~+/=-]{10,}",
  ].compactMap { try? NSRegularExpression(pattern: $0) }

  static func redact(_ text: String) -> String {
    var result = text
    for regex in patterns {
      let range = NSRange(result.startIndex..., in: result)
      result = regex.stringByReplacingMatches(
        in: result, range: range, withTemplate: "[segredo removido]")
    }
    return result
  }
}

enum HandoffPack {
  private static let fullBudget = 32_000
  private static let noRepeat = "Não repita passos com efeito; confira o estado antes de continuar"

  static func budget(contextTokens: Int) -> Int {
    max(0, min(fullBudget, contextTokens * 4 / 10))
  }

  /// Monta o pacote. Com `interrupted`, a linha da troca, a frase "Não repita…" e
  /// todo passo com efeito (resumo até 160 caracteres, chave inteira) são reservados
  /// e nunca cortados; só as mensagens recentes e os trechos antigos encolhem.
  /// Se a parte reservada sozinha passar do teto, o pacote a devolve mesmo assim
  /// (é o único caso em que ele excede o teto).
  static func build(_ input: HandoffInput) -> String {
    let total = budget(contextTokens: input.targetContextTokens)
    let scale = Double(total) / Double(fullBudget)
    func part(_ base: Int) -> Int { Int(Double(base) * scale) }

    let head = headSections(input, limit: part(2_000))
    let steps = stepsSection(input, limit: part(2_000))
    let fixed = [head, steps].filter { !$0.isEmpty }

    var recentLimit = part(24_000)
    var olderLimit = part(4_000)
    for _ in 0..<4 {
      let result = assemble(fixed, input.entries, recentLimit: recentLimit, olderLimit: olderLimit)
      let over = result.count - total
      if over <= 0 { return result }
      let fromOlder = min(over, olderLimit)
      olderLimit -= fromOlder
      recentLimit = max(0, recentLimit - (over - fromOlder))
    }
    return fixed.joined(separator: "\n\n")
  }

  // MARK: Sections

  private static func headSections(_ input: HandoffInput, limit: Int) -> String {
    var first: String
    if let interrupted = input.interrupted {
      let model = "\(interrupted.model.provider.rawValue)/\(interrupted.model.model)"
      first =
        "Troca de modelo: \(model) parou por \(interrupted.failure.cause.rawValue) no meio do turno. \(noRepeat)."
    } else {
      first = "Troca de modelo: continue a conversa a partir do contexto abaixo."
    }
    var blocks: [String] = []
    // Vem primeiro: o cabeçalho é cortado pelo fim.
    if let note = input.note, !note.isEmpty { blocks.append("Bilhete de quem estava fazendo:\n\(cut(SecretRedactor.redact(note), limit: limit / 2, marker: "[…]"))") }
    if let summary = input.summary, !summary.isEmpty {
      blocks.append("Resumo:\n\(SecretRedactor.redact(summary))")
    }
    if !input.openPlan.isEmpty {
      blocks.append("Plano em aberto:\n" + input.openPlan.map { "- \(SecretRedactor.redact($0))" }.joined(separator: "\n"))
    }
    if !input.changedFiles.isEmpty || !input.commands.isEmpty {
      var lines = ["Arquivos e comandos:"]
      lines += input.changedFiles.map { "- arquivo: \(SecretRedactor.redact($0))" }
      lines += input.commands.map { "- comando: \(SecretRedactor.redact($0))" }
      blocks.append(lines.joined(separator: "\n"))
    }
    if let text = input.unfinished?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
      blocks.append("O que ele já tinha escrito, sem terminar:\n\(SecretRedactor.redact(text).suffix(600))")
    }
    let rest = cut(blocks.joined(separator: "\n\n"), limit: limit, marker: "[… cabeçalho cortado …]")
    return rest.isEmpty ? first : first + "\n\n" + rest
  }

  private static func stepLine(_ step: CompletedStep, summaryLimit: Int?) -> String {
    let effect = step.hadEffect ? "com efeito" : "sem efeito"
    var summary = SecretRedactor.redact(step.summary)
    if let summaryLimit { summary = cut(summary, limit: summaryLimit, marker: "[…]") }
    return "- \(SecretRedactor.redact(step.tool)) (\(effect)): \(summary) [chave: \(SecretRedactor.redact(step.idempotencyKey))]"
      + (step.result.map { "\n  Já respondido, não peça de novo: " + cut(SecretRedactor.redact($0), limit: 600, marker: "[…]") } ?? "")
  }

  private static func stepsSection(_ input: HandoffInput, limit: Int) -> String {
    let steps = input.steps
    guard !steps.isEmpty else { return "" }
    let title = "Passos concluídos:\n"
    if input.interrupted == nil {
      return cut(
        title + steps.map { stepLine($0, summaryLimit: nil) }.joined(separator: "\n"),
        limit: limit, marker: "[… passos cortados …]")
    }
    var lines = steps.filter { $0.hadEffect || $0.result != nil }.map { stepLine($0, summaryLimit: 160) }
    var size = title.count + lines.joined(separator: "\n").count
    for step in steps where !step.hadEffect && step.result == nil {
      let line = stepLine(step, summaryLimit: 80)
      if size + 1 + line.count > limit { continue }
      lines.append(line)
      size += 1 + line.count
    }
    return title + lines.joined(separator: "\n")
  }

  private static func format(_ entry: TranscriptEntry) -> String {
    "[id: \(entry.id)] \(entry.role): \(SecretRedactor.redact(entry.text))"
  }

  private static func assemble(
    _ fixed: [String], _ entries: [TranscriptEntry], recentLimit: Int, olderLimit: Int
  ) -> String {
    var recent: [String] = []
    var remaining = recentLimit
    var firstRecent = entries.count
    for index in entries.indices.reversed() {
      let entry = entries[index]
      let text = format(entry)
      let marker = omitted(entry.id)
      if text.count <= remaining {
        recent.append(text)
        remaining -= text.count
        firstRecent = index
      } else {
        if remaining > marker.count + 20 {
          recent.append(cut(text, limit: remaining, marker: marker))
          firstRecent = index
        }
        break
      }
    }
    recent.reverse()

    var older: [String] = []
    var olderRemaining = olderLimit
    for entry in entries[..<firstRecent] {
      let marker = omitted(entry.id)
      let allowance = min(400, olderRemaining)
      if allowance <= marker.count + 20 { break }
      let text = cut(format(entry), limit: allowance, marker: marker)
      older.append(text)
      olderRemaining -= text.count
    }

    var blocks = fixed
    if !older.isEmpty { blocks.append("Trechos antigos:\n" + older.joined(separator: "\n")) }
    if !recent.isEmpty { blocks.append("Mensagens recentes:\n" + recent.joined(separator: "\n")) }
    return blocks.joined(separator: "\n\n")
  }

  // MARK: Cutting

  private static func omitted(_ id: String) -> String {
    "[… omitido; use history_read com o id \(id) …]"
  }

  /// Corta no meio por `Character`, nunca partindo um grafema composto.
  private static func cut(_ text: String, limit: Int, marker: String) -> String {
    if text.count <= limit { return text }
    let keep = limit - marker.count
    if keep <= 0 { return String(marker.prefix(max(0, limit))) }
    let headCount = keep / 2
    return String(text.prefix(headCount)) + marker + String(text.suffix(keep - headCount))
  }
}
