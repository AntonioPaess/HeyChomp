import Foundation

/// Commit, envio e PR de uma tarefa, pedidos por botão. Nada aqui força, apaga ou envia direto para a branch principal.
extension FolderHistory {
  struct Spot: Equatable, Sendable {
    /// `nil` quando a pasta não está em branch nenhuma.
    var branch: String?
    /// dono/nome no GitHub; `nil` sem endereço do GitHub.
    var repository: String?
    /// As branches que já existem no GitHub e podem receber o PR.
    var bases: [String] = []
    /// Para onde o PR vai se a pessoa não escolher.
    var base = "main"
    /// Branch em que ninguém trabalha direto.
    var isTrunk: Bool { branch.map { ["main", "master", "develop", "dev", "trunk"].contains($0) || $0 == base } ?? true }
  }

  func spot() throws -> Spot {
    let branch = try run(["branch", "--show-current"]), remote = (try? run(["remote", "get-url", "origin"])) ?? ""
    let known = ((try? run(["for-each-ref", "--format=%(refname:lstrip=3)", "refs/remotes/origin"])) ?? "").split(separator: "\n").map(String.init).filter { $0 != "HEAD" }
    let main = (try? run(["symbolic-ref", "--short", "refs/remotes/origin/HEAD"])).map { String($0.dropFirst("origin/".count)) }
    let base = known.contains("develop") ? "develop" : main ?? known.first { $0 == "main" || $0 == "master" } ?? "main"
    let order = [base, main, "main", "master"].compactMap { $0 }.filter(known.contains)
    return Spot(branch: branch.isEmpty ? nil : branch, repository: Self.repository(remote), bases: order.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }, base: base)
  }
  static func repository(_ remote: String) -> String? {
    remote.firstMatch(of: /^(?:https:\/\/(?:[^@\/]+@)?github\.com\/|(?:ssh:\/\/)?git@github\.com[:\/])([\w.-]+\/[\w.-]+?)(?:\.git)?\/?$/).map { String($0.1) }
  }
  /// O nome de branch sugerido, que a pessoa pode trocar.
  static func branch(for title: String) -> String { "tarefa/" + TeamDesks.slug(title).split(separator: "-").prefix(6).joined(separator: "-") }

  /// Só os arquivos da tarefa entram; o que mais houver na pasta fica como está. `nil` quando já estava tudo salvo.
  func save(_ paths: [String], message: String, newBranch: String?) throws -> String? {
    let message = message.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !message.isEmpty else { throw Failure(text: tr("Escreva o que mudou.", "Write what changed.")) }
    let top = URL(fileURLWithPath: try run(["rev-parse", "--show-toplevel"]), isDirectory: true)
    let specs = paths.map { ":(top,literal)" + $0 }
    // Os que ainda não estão em um commit; em arquivo movido, contam os dois nomes.
    let waiting = specs.isEmpty ? [] : try call(["status", "--porcelain", "-z", "--no-renames", "--untracked-files=all", "--"] + specs).items.map { String($0.dropFirst(3)) }
    for path in waiting where path != "" {
      let url = top.appendingPathComponent(path)
      if let data = try? Data(contentsOf: url), data.count < 5_000_000, data.starts(with: Data("<<<<<<< ".utf8)) || data.range(of: Data("\n<<<<<<< ".utf8)) != nil, data.range(of: Data("\n>>>>>>> ".utf8)) != nil {
        throw Failure(text: tr("\(path) ainda tem as marcas de conflito.", "\(path) still has conflict marks."))
      }
    }
    if let newBranch {
      guard (try? run(["check-ref-format", "--branch", newBranch])) != nil else { throw Failure(text: tr("Esse nome de branch não vale: use letras, números, - e /.", "That branch name is not valid: use letters, numbers, - and /.")) }
      try run(["switch", "-c", newBranch], own: false)
    }
    guard !waiting.isEmpty else { return nil }
    let ready = waiting.map { ":(top,literal)" + $0 }
    try run(["add", "-A", "--"] + ready, own: false)
    // Os ganchos do repositório da pessoa valem para o commit dela.
    let result = try call(["commit", "-q", "-F", "-", "--"] + ready, input: Data(message.utf8), own: false, seconds: 600)
    guard result.code == 0 else { throw Failure(text: tr("O commit não saiu: ", "The commit failed: ") + String((result.text + "\n" + result.error).trimmingCharacters(in: .whitespacesAndNewlines).suffix(500))) }
    return try run(["rev-parse", "HEAD"])
  }

  func send(_ branch: String) throws {
    guard try !spot().isTrunk else { throw Failure(text: tr("O app não envia direto para a branch principal.", "The app does not push straight to the main branch.")) }
    let result = try call(["push", "-u", "origin", "refs/heads/\(branch):refs/heads/\(branch)"], own: false, seconds: 600)
    guard result.code == 0 else { throw Failure(text: tr("O envio não saiu: ", "The push failed: ") + SecretRedactor.redact(String(result.error.trimmingCharacters(in: .whitespacesAndNewlines).suffix(500)))) }
  }

  /// O PR pela conta em que a pessoa já entrou no `gh`; `nil` quando não dá e ela termina no navegador.
  func openPull(gh: String?, repository: String, head: String, base: String, title: String, body: String) throws -> PullRequestLink? {
    guard let gh else { return nil }
    let tool = FolderHistory(git: gh, folder: folder, prefix: prefix)
    let result = try tool.launch(["pr", "create", "--repo", repository, "--head", head, "--base", base, "--title", title, "--body-file", "-"], input: Data(body.utf8), seconds: 120)
    // PR que já existia volta no erro, com o endereço.
    return PullRequestLink.all(in: result.text + "\n" + result.error).last { $0.repository.caseInsensitiveCompare(repository) == .orderedSame }
  }
  /// A página do GitHub com tudo preenchido, para quem não tem o `gh`.
  static func page(repository: String, head: String, base: String, title: String, body: String) -> URL? {
    var parts = URLComponents(string: "https://github.com/\(repository)/compare/\(base)...\(head)")
    parts?.queryItems = [.init(name: "expand", value: "1"), .init(name: "title", value: title), .init(name: "body", value: String(body.prefix(4_000)))]
    return parts?.url
  }
}
