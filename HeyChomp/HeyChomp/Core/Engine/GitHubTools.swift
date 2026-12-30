import Foundation

/// GitHub só para leitura, para a Ada e os bots de projeto, em qualquer modelo.
/// O token fica no app: o modelo recebe apenas o texto já lido.
struct GitHubTools: ToolProvider {
  typealias Source = @MainActor @Sendable () -> AdaGitHubContext?
  let base: any ToolProvider
  let source: Source
  /// A conexão do app aberto. Em testes fica vazia.
  @MainActor static var live: AdaGitHubContext?

  static let names: Set<String> = ["github_context", "github_read"]
  static let disconnected =
    "O GitHub não está conectado. Diga ao usuário para abrir a página da Ada e clicar em Conectar GitHub. Nunca peça o token na conversa."

  /// Agentes que a pessoa liberou no Cofre além da Ada.
  @MainActor static var open: Set<String> = []
  private static func serves(_ agent: AgentRef) async -> Bool {
    if agent.role == .ada || agent.role == .bot { return true }
    return await open.contains(agent.id)
  }

  func specs(for agent: AgentRef) async -> [EngineToolSpec] {
    let others = await base.specs(for: agent)
    return await Self.serves(agent) ? others + Self.all : others
  }
  var executor: any ToolExecutor { Executor(base: base.executor, source: source) }
  func executor(for request: RouteRequest) -> any ToolExecutor {
    Executor(base: base.executor(for: request), source: source)
  }
  var userInitiated: @Sendable (EngineToolSpec, String) -> Bool { base.userInitiated }

  /// Texto do cartão, em linguagem comum.
  static func summary(_ name: String, _ arguments: [String: JSONValue], english: Bool = AppLanguage.english) -> String? {
    guard names.contains(name) else { return nil }
    let title = english ? "Read from GitHub" : "Ler no GitHub"
    guard name == "github_read" else { return title + (english ? ": your account overview" : ": resumo da sua conta") }
    let parts = ["repository", "what", "path", "number"].compactMap { arguments[$0]?.plainText }.filter { !$0.isEmpty && $0 != "null" }
    return title + ": " + parts.joined(separator: " · ")
  }

  static let all: [EngineToolSpec] = [
    EngineToolSpec(
      name: "github_context",
      description: "Resumo da conta do GitHub conectada no app: repositórios, estrelas, PRs abertos, revisões pedidas e CI. Só leitura.",
      parameters: .object([
        "type": .string("object"),
        "properties": .object(["topic": .object([
          "type": .string("string"), "description": .string("github (tudo), repositories, stars, prs, reviews ou ci."),
        ])]),
        "required": .array([.string("topic")]),
      ]), effect: .read),
    EngineToolSpec(
      name: "github_read",
      description: "Lê um repositório do GitHub que a conta conectada enxerga: commits, issues, um PR com as mudanças, ou um arquivo ou pasta. Só leitura.",
      parameters: .object([
        "type": .string("object"),
        "properties": .object([
          "repository": .object(["type": .string("string"), "description": .string("dono/nome. Só o nome vale para repositórios da própria conta.")]),
          "what": .object(["type": .string("string"), "description": .string("commits, issues, pr ou file.")]),
          "number": .object(["type": .string("integer"), "description": .string("Número do PR, com what=pr.")]),
          "path": .object(["type": .string("string"), "description": .string("Caminho do arquivo ou da pasta, com what=file. Vazio lista a raiz.")]),
          "ref": .object(["type": .string("string"), "description": .string("Branch, tag ou commit. Vazio usa a branch padrão.")]),
          "line": .object(["type": .string("integer"), "description": .string("Continua a leitura a partir desta linha do resultado.")]),
        ]),
        "required": .array([.string("repository"), .string("what")]),
      ]), effect: .read),
  ]

  private struct Executor: ToolExecutor {
    let base: any ToolExecutor
    let source: Source

    private static func whole(_ text: String) -> Int? { Double(text).flatMap { abs($0) < 1_000_000_000 ? Int($0) : nil } }

    func execute(_ name: String, arguments: [String: JSONValue], agent: AgentRef, userText: String) async -> ToolOutcome {
      guard GitHubTools.names.contains(name) else {
        return await base.execute(name, arguments: arguments, agent: agent, userText: userText)
      }
      guard await GitHubTools.serves(agent) else { return ToolOutcome(text: "O GitHub é com a Ada.", confirmed: false) }
      guard let github = await source(), await github.ready() else {
        return ToolOutcome(text: GitHubTools.disconnected, confirmed: false)
      }
      func text(_ key: String) -> String {
        let value = arguments[key]?.plainText.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value == "null" ? "" : value
      }
      if name == "github_context" { return ToolOutcome(text: await github.answer(topic: text("topic")), confirmed: nil) }
      let answer = await github.read(
        text("what"), repository: text("repository"), number: Self.whole(text("number")), path: text("path"), ref: text("ref"),
        line: Self.whole(text("line")) ?? 1)
      return ToolOutcome(text: answer, confirmed: nil)
    }
  }
}
