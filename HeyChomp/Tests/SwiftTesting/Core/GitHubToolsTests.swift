import Foundation
import Testing

private actor GitHubStub: AdaGitHubTransport, AdaGitHubCredentialStoring {
  var token: String?
  private(set) var requests: [URLRequest] = []
  init(token: String?) { self.token = token }
  func load() -> String? { token }
  func save(_ token: String) { self.token = token }
  func clear() { token = nil }
  func send(_ request: URLRequest, maximumBytes: Int) throws -> AdaGitHubResponse {
    requests.append(request)
    let url = request.url!, file = Data((1...900).map { "let linha\($0) = \($0)" }.joined(separator: "\n").utf8).base64EncodedString()
    let body: Any? = switch url.path {
    case "/user": ["login": "fulano", "public_repos": 2]
    case "/repos/fulano/app/commits": [["sha": "abcdef123456", "commit": ["message": "corrige a tela\n\ndetalhe", "author": ["name": "Fulano", "date": "2026-12-25T10:00:00Z"]]]]
    case "/repos/fulano/app/contents/Sources/App.swift": ["encoding": "base64", "content": file]
    case "/repos/fulano/app/pulls/3": ["title": "Nova tela", "state": "open", "head": ["ref": "tela"], "base": ["ref": "main"], "additions": 1, "deletions": 0, "changed_files": 1, "body": "texto"]
    case "/repos/fulano/app/pulls/3/files": [["filename": "a.swift", "status": "modified", "additions": 1, "deletions": 0, "patch": "+let a = 1"]]
    default: nil
    }
    return AdaGitHubResponse(statusCode: body == nil ? 404 : 200, data: try JSONSerialization.data(withJSONObject: body ?? [:]), url: url)
  }
}
private struct EmptyTools: ToolProvider, ToolExecutor {
  func specs(for agent: AgentRef) async -> [EngineToolSpec] { [] }
  var executor: any ToolExecutor { self }
  func execute(_ name: String, arguments: [String: JSONValue], agent: AgentRef, userText: String) async -> ToolOutcome { ToolOutcome(text: "base", confirmed: nil) }
}

extension LogicTests {
  @Suite struct GitHubToolsTests {
    private let secret = "gho_" + String(repeating: "a", count: 36)
    private func agent(_ role: AgentRole) -> AgentRef { AgentRef(role: role, id: role.rawValue, project: nil) }

    @Test("G18.20 a Ada e os bots recebem o GitHub em qualquer modelo; os outros não")
    func who() async {
      let tools = GitHubTools(base: EmptyTools(), source: { nil })
      for role in [AgentRole.ada, .bot] { #expect(Set(await tools.specs(for: agent(role)).map(\.name)) == GitHubTools.names) }
      for role in [AgentRole.chomp, .rita, .gantt, .elinor, .toni] { #expect(await tools.specs(for: agent(role)).isEmpty) }
      #expect(GitHubTools.all.allSatisfy { $0.effect == .read })
      let off = await tools.executor.execute("github_read", arguments: [:], agent: agent(.ada), userText: "")
      #expect(off.text == GitHubTools.disconnected && off.confirmed == false)
      #expect(await tools.executor.execute("github_read", arguments: [:], agent: agent(.rita), userText: "").confirmed == false)
      #expect(await tools.executor.execute("outra", arguments: [:], agent: agent(.ada), userText: "").text == "base")
    }

    @Test("G18.21 lê commits, PR e arquivo em pedaços, só com GET, sem mostrar o token")
    func reads() async throws {
      let stub = GitHubStub(token: secret), context = AdaGitHubContext(transport: stub, credentials: stub)
      let tools = GitHubTools(base: EmptyTools(), source: { context })
      func read(_ fields: [String: JSONValue]) async -> String {
        await tools.executor.execute("github_read", arguments: fields, agent: agent(.ada), userText: "").text
      }
      let commits = await read(["repository": .string("app"), "what": .string("commits")])
      #expect(commits.contains("abcdef1") && commits.contains("corrige a tela") && !commits.contains("detalhe"))
      let pull = await read(["repository": .string("fulano/app"), "what": .string("pr"), "number": .number(3)])
      #expect(pull.contains("tela → main") && pull.contains("+let a = 1"))
      let file: [String: JSONValue] = ["repository": .string("fulano/app"), "what": .string("file"), "path": .string("Sources/App.swift")]
      let first = await read(file)
      #expect(first.contains("let linha1 = 1") && first.utf8.count < 5_000)
      let next = try #require(first.range(of: #"line=\d+"#, options: .regularExpression)).lowerBound
      let line = try #require(Int(first[next...].dropFirst(5).prefix { $0.isNumber }))
      let second = await read(file.merging(["line": .number(Double(line))]) { $1 })
      #expect(second.contains("let linha\(line) = \(line)\n") && !second.contains("let linha\(line - 1) = "))
      #expect(await read(["repository": .string("fulano/nada"), "what": .string("commits")]).contains("não tem acesso"))
      for bad in ["../../user", "a/../b", "a//b"] {
        #expect(await read(["repository": .string("fulano/app"), "what": .string("file"), "path": .string(bad)]) == "Caminho inválido.")
      }
      let sent = await stub.requests
      #expect(sent.allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil && $0.url?.host == "api.github.com" })
      #expect(![commits, pull, first, second].contains { $0.contains(secret) })
    }

    @Test("G18.22 o transporte só aceita leituras conhecidas de repositório")
    func allowed() {
      for path in ["/repos/a/b/commits", "/repos/a/b/issues", "/repos/a/b/contents", "/repos/a/b/contents/x/y.swift", "/repos/a/b/pulls/7", "/repos/a/b/pulls/7/files"] {
        #expect(AdaGitHubContext.isRepositoryRead(path), "\(path)")
      }
      for path in ["/repos/a/b", "/repos/a/b/", "/repos/a/b/hooks", "/repos/a/b/pulls/7/merge", "/repos/a/b/pulls/x", "/repos/a/b/contents/../../../user", "/repos/a/../contents", "/user/keys"] {
        #expect(!AdaGitHubContext.isRepositoryRead(path), "\(path)")
      }
    }

    @Test("G18.23 conectar com a conta deste Mac guarda a conexão e não deixa o token na tela")
    @MainActor func account() async {
      let stub = GitHubStub(token: nil), context = AdaGitHubContext(transport: stub, credentials: stub)
      let model = AdaGitHubViewModel(service: context, account: GitHubAccount(process: OneLine(text: secret), locate: { "/gh" }))
      #expect(model.hasAccount && !model.status.connected)
      await model.connectAccount()
      #expect(model.status.connected && model.status.login == "fulano" && model.token.isEmpty && model.error == nil)
      let none = AdaGitHubViewModel(service: context, account: GitHubAccount(process: OneLine(text: nil), locate: { "/gh" }))
      await none.connectAccount()
      #expect(none.error == AdaGitHubViewModel.accountProblem)
      #expect(!AdaGitHubViewModel(service: context, account: GitHubAccount(locate: { nil })).hasAccount)
    }
  }
}
private struct OneLine: EngineProcess {
  let text: String?
  func start(executable: String, arguments: [String], environment: [String: String], workingDirectory: String?) throws -> any EngineProcessHandle {
    #expect(arguments == ["auth", "token", "--hostname", "github.com"])
    return Handle(lines: AsyncStream { if let text { $0.yield(text) }; $0.finish() })
  }
  struct Handle: EngineProcessHandle {
    let lines: AsyncStream<String>
    func write(_ line: String) async throws {}
    func closeInput() async {}
    func terminate() async {}
  }
}
