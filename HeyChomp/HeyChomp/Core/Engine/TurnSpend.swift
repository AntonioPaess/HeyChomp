import Foundation

/// O que uma resposta consumiu, como a própria IA informou. Nada é estimado aqui.
struct TurnSpend: Codable, Sendable, Equatable {
  /// O modelo que respondeu de fato, quando a IA diz.
  var model: String?
  /// Tudo o que entrou, com o que veio do cache.
  var input = 0
  var cached = 0
  var written = 0
  var output = 0
  /// Preço de tabela em dólar, quando a IA informa. Em assinatura não é cobrança.
  var usd: Double?

  var tokens: Int { input + output }

  /// O `result` do Claude Code: um item por modelo usado no turno.
  static func claude(_ packet: AgentJSON) -> TurnSpend? {
    guard case .object(let models) = packet["modelUsage"], !models.isEmpty else { return nil }
    func count(_ value: AgentJSON) -> Int { max(0, Int(value.number ?? 0)) }
    var total = TurnSpend()
    var most = -1
    for (name, use) in models.sorted(by: { $0.key < $1.key }) {
      let cached = count(use["cacheReadInputTokens"]), written = count(use["cacheCreationInputTokens"]), output = count(use["outputTokens"])
      total.input += count(use["inputTokens"]) + cached + written
      total.cached += cached
      total.written += written
      total.output += output
      if output > most { (most, total.model) = (output, name) }
    }
    total.usd = packet["total_cost_usd"].number.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
    return total.tokens > 0 ? total : nil
  }

  /// O total da thread do Codex; `input` já inclui o cache.
  static func codex(_ total: AgentJSON, model: String?) -> TurnSpend {
    func count(_ name: String) -> Int { max(0, Int(total[name].number ?? 0)) }
    return TurnSpend(model: model, input: count("inputTokens"), cached: count("cachedInputTokens"), written: count("cacheWriteInputTokens"), output: count("outputTokens"))
  }

  /// O fim do turno do Antigravity. O total diz se o cache já está dentro de `inputTokens`.
  static func antigravity(_ usage: AgentJSON, model: String?) -> TurnSpend? {
    func count(_ name: String) -> Int { max(0, Int(usage[name].number ?? 0)) }
    let fresh = count("inputTokens"), cached = count("cachedReadTokens"), written = count("cachedWriteTokens"), output = count("outputTokens")
    let apart = cached + written > fresh || count("totalTokens") >= fresh + output + cached + written
    let spend = TurnSpend(model: model, input: apart ? fresh + cached + written : fresh, cached: cached, written: written, output: output)
    return spend.tokens > 0 ? spend : nil
  }

  func since(_ before: TurnSpend?) -> TurnSpend {
    guard let before else { return self }
    var turn = self
    turn.input = max(0, input - before.input)
    turn.cached = max(0, cached - before.cached)
    turn.written = max(0, written - before.written)
    turn.output = max(0, output - before.output)
    return turn
  }
}
