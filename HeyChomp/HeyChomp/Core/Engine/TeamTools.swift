import Foundation

/// O que alguém da equipe diz no meio do trabalho, sem esperar o turno acabar.
enum TeamWord: Sendable, Equatable {
  case group(String), colleague(String, String), user(String), privately(String)
  /// O bilhete de trabalho: quem assumir depois começa por ele.
  case note(String)
}

/// As ferramentas de conversa de quem trabalha em grupo: falar no grupo, marcar um colega ou a
/// pessoa, chamá-la em particular e guardar o bilhete da passagem. Só falam dentro do app, por isso
/// não pedem permissão.
struct TeamTools: ToolProvider {
  /// Falas por turno: sem teto, um bot em laço enche a conversa.
  static let maxWords = 60
  static let maxText = 4_000
  static let messageName = "team_message", noteName = "work_note"

  let base: (any ToolProvider)?
  let colleagues: [String]
  /// Conversa particular só existe com bot de projeto.
  var canGoPrivate = false
  let say: @MainActor @Sendable (TeamWord) -> Void
  /// O que o usuário escreveu desde o último passo. Entregue junto do resultado de cada ferramenta.
  var hear: @MainActor @Sendable () -> String? = { nil }
  private let desk = Desk()

  init(base: (any ToolProvider)?, colleagues: [String], canGoPrivate: Bool = false, hear: @escaping @MainActor @Sendable () -> String? = { nil }, say: @escaping @MainActor @Sendable (TeamWord) -> Void) {
    self.hear = hear; self.base = base; self.colleagues = colleagues; self.canGoPrivate = canGoPrivate; self.say = say
  }

  var executor: any ToolExecutor { Runner(base: base?.executor, tools: self) }
  func executor(for request: RouteRequest) -> any ToolExecutor { Runner(base: base?.executor(for: request), tools: self) }
  var userInitiated: @Sendable (EngineToolSpec, String) -> Bool {
    guard let base else { return { _, _ in false } }
    return base.userInitiated
  }
  func workNote() async -> String? { await desk.note }

  func specs(for agent: AgentRef) async -> [EngineToolSpec] { (await base?.specs(for: agent) ?? []) + own }

  private static func tool(_ name: String, _ description: String, _ fields: [(String, String)]) -> EngineToolSpec {
    var properties: [String: JSONValue] = [:]
    for field in fields { properties[field.0] = .object(["type": .string("string"), "description": .string(field.1)]) }
    let required = fields.map { JSONValue.string($0.0) }
    return EngineToolSpec(
      name: name, description: description,
      parameters: .object(["type": .string("object"), "properties": .object(properties), "required": .array(required)]), effect: nil)
  }

  var own: [EngineToolSpec] {
    let note = Self.tool(Self.noteName,
      "Guarda o seu bilhete de trabalho, que substitui o anterior. Se a sua IA cair ou trocar no meio, quem assumir começa por ele. Atualize ao terminar cada parte.",
      [("done", "O que já está feito e onde, com os nomes dos arquivos."), ("next", "O próximo passo e o que falta."), ("decisions", "O que foi decidido e o que não deu certo. Vazio se nada.")])
    guard !colleagues.isEmpty else { return [note] }
    var places = "\"grupo\" para todos; o nome de um colega (\(colleagues.joined(separator: ", "))) para marcar; \"usuario\" para marcar o usuário, que recebe um aviso"
    if canGoPrivate { places += "; \"particular\" para falar só com o usuário" }
    return [
      Self.tool(Self.messageName,
        "Escreve na conversa agora, no meio do seu trabalho, como em um chat de equipe. Não passa tarefa nem espera resposta: para isso use as linhas @Nome: e @Nome? no fim da resposta.",
        [("to", places + "."), ("text", "Uma ou duas frases, direto ao ponto, no idioma do usuário.")]),
      note,
    ]
  }

  private actor Desk {
    var words = 0
    var note: String?
    func speak() -> Bool { words += 1; return words <= TeamTools.maxWords }
    func keep(_ text: String) { note = text }
  }

  private struct Runner: ToolExecutor {
    let base: (any ToolExecutor)?
    let tools: TeamTools
    func execute(
      _ name: String, arguments: [String: JSONValue], agent: AgentRef, userText: String
    ) async -> ToolOutcome {
      var outcome = await run(name, arguments: arguments, agent: agent, userText: userText)
      if let news = await tools.hear() { outcome.text += "\n\n" + news }
      return outcome
    }
    private func run(
      _ name: String, arguments: [String: JSONValue], agent: AgentRef, userText: String
    ) async -> ToolOutcome {
      func text(_ key: String) -> String {
        String(SecretRedactor.redact(arguments[key]?.plainText ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(TeamTools.maxText))
      }
      switch name {
      case TeamTools.noteName:
        let parts = [("Feito", text("done")), ("Falta", text("next")), ("Decisões", text("decisions"))].filter { !$0.1.isEmpty }
        guard !parts.isEmpty else { return ToolOutcome(text: "O bilhete veio vazio. O anterior continua.", confirmed: false) }
        let note = parts.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
        await tools.desk.keep(note)
        await tools.say(.note(note))
        return ToolOutcome(text: "Bilhete guardado.", confirmed: true)
      case TeamTools.messageName where !tools.colleagues.isEmpty:
        let words = text("text")
        guard !words.isEmpty else { return ToolOutcome(text: "A mensagem veio vazia. Nada foi escrito.", confirmed: false) }
        let to = text("to").trimmingCharacters(in: CharacterSet(charactersIn: "@ "))
        func same(_ name: String) -> Bool { to.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        let word: TeamWord
        if let colleague = tools.colleagues.first(where: same) { word = .colleague(colleague, words) }
        else if same("grupo") { word = .group(words) }
        else if same("usuario") || same("você") { word = .user(words) }
        else if same("particular"), tools.canGoPrivate { word = .privately(words) }
        else { return ToolOutcome(text: "Não há \"\(to)\" nesta conversa. Nada foi escrito.", confirmed: false) }
        guard await tools.desk.speak() else { return ToolOutcome(text: "Você já escreveu \(TeamTools.maxWords) vezes neste pedido. Diga o resto na resposta.", confirmed: false) }
        await tools.say(word)
        return ToolOutcome(text: "Escrito na conversa. Continue o seu trabalho.", confirmed: true)
      default:
        return await base?.execute(name, arguments: arguments, agent: agent, userText: userText) ?? ToolOutcome(text: "Ferramenta desconhecida: \(name).", confirmed: false)
      }
    }
  }
}
