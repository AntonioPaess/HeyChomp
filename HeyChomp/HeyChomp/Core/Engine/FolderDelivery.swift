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
    var isTrunk: Bool { branch.map(holds) ?? true }
    /// `bases` traz também a principal do repositório quando o PR vai para a develop.
    func holds(_ name: String) -> Bool { (["main", "master", "develop", "dev", "trunk", base] + bases).contains { FolderHistory.sameBranch($0, name) } }
  }
  /// Em disco que ignora maiúsculas, `Production` e `production` podem ser a mesma branch no servidor. Ir a minúsculas, maiúsculas e minúsculas junta também `ſ` com `s`, e `ẞ` e `ß` com `ss`.
  static func sameBranch(_ one: String, _ other: String) -> Bool {
    func plain(_ name: String) -> String { name.lowercased().uppercased().lowercased() }
    return plain(one) == plain(other)
  }

  func spot() throws -> Spot {
    let branch = try run(["branch", "--show-current"]), remote = (try? run(["remote", "get-url", "origin"])) ?? ""
    let known = ((try? run(["for-each-ref", "--format=%(refname:lstrip=3)", "refs/remotes/origin"])) ?? "").split(separator: "\n").map(String.init).filter { $0 != "HEAD" }
    let main = (try? run(["symbolic-ref", "--short", "refs/remotes/origin/HEAD"])).map { String($0.dropFirst("origin/".count)) }
    // O nome como está no servidor; o exato vem antes do que só muda em maiúsculas.
    func find(_ name: String) -> String? { known.first { $0 == name } ?? known.first { Self.sameBranch($0, name) } }
    let base = find("develop") ?? main.map { find($0) ?? $0 } ?? find("main") ?? find("master") ?? "main"
    let order = [base, main, "main", "master"].compactMap { $0.flatMap(find) }
    return Spot(branch: branch.isEmpty ? nil : branch, repository: Self.repository(remote), bases: order.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }, base: base)
  }
  static func repository(_ remote: String) -> String? {
    remote.firstMatch(of: /^(?:https:\/\/(?:[^@\/]+@)?github\.com\/|(?:ssh:\/\/)?git@github\.com[:\/])([\w.-]+\/[\w.-]+?)(?:\.git)?\/?$/).map { String($0.1) }
  }
  /// O nome de branch sugerido, que a pessoa pode trocar.
  static func branch(for title: String) -> String { "tarefa/" + TeamDesks.slug(title).split(separator: "-").prefix(6).joined(separator: "-") }

  // MARK: Edições de fora da tarefa

  /// As fotos da tarefa: `TeamTask.before` e `TeamTask.after`.
  struct Photos: Equatable, Sendable { var before: String; var after: String }
  /// O commit levaria algo que a tarefa não fez. A pessoa vê os caminhos e, se quiser, devolve este mesmo valor em `confirmed`.
  struct ForeignEdits: Error, LocalizedError, Equatable, Sendable {
    let paths: [String]
    /// Falta uma foto da tarefa: não dá para saber o que é de quem, e todos os arquivos entram no aviso.
    let isUnknown: Bool
    /// O que o commit levaria na hora do aviso. Mudou depois, a confirmação não vale mais.
    fileprivate let version: [String]
    var errorDescription: String? {
      (isUnknown ? tr("Não dá para conferir se estes arquivos têm edições suas: ", "Could not check whether these files have edits of yours: ")
        : tr("Estes arquivos têm mudanças que não são desta tarefa: ", "These files have changes that are not from this task: ")) + paths.joined(separator: ", ")
    }
  }
  /// A branch aberta não é mais a que a pessoa viu na tela.
  struct BranchChanged: Error, LocalizedError, Equatable, Sendable {
    let seen: String?, now: String?
    var errorDescription: String? {
      let none = tr("nenhuma", "none")
      return tr("A branch da pasta mudou de \(seen ?? none) para \(now ?? none). Nada foi feito: abra Entregar de novo.", "The folder's branch changed from \(seen ?? none) to \(now ?? none). Nothing was done: open Deliver again.")
    }
  }

  /// `nil` quando o commit levaria só o que a tarefa fez. O que a pessoa editou durante a tarefa fica junto na foto de depois e não aparece aqui.
  func foreignEdits(_ paths: [String], photos: Photos) throws -> ForeignEdits? {
    let waiting = try waiting(paths)
    return waiting.isEmpty ? nil : try review(paths, waiting: waiting, photos: photos).edits
  }
  private func staged(against commit: String, _ specs: [String]) throws -> [(state: String, path: String)] {
    let result = try call(["diff-index", "--cached", "-z", "--no-renames", commit, "--"] + specs)
    guard result.code == 0 else { throw Failure(text: String(result.error.suffix(600))) }
    let parts = result.items
    return stride(from: 0, to: parts.count - 1, by: 2).map { (parts[$0], parts[$0 + 1]) }
  }
  private func review(_ paths: [String], waiting: [String], photos: Photos) throws -> (edits: ForeignEdits?, now: String, index: [String]) {
    let now = try snapshot(), top = try run(["rev-parse", "--show-toplevel"])
    // Um arquivo que a pessoa nunca salvou e a tarefa moveu some do nome antigo sem ficar à espera de commit.
    let files = Set(waiting + paths.filter { !FileManager.default.fileExists(atPath: top + "/" + $0) })
    let specs = files.sorted().map { ":(top,literal)" + $0 }
    /// Pares de estado e caminho, como em `occupied`.
    func compare(_ one: String, _ other: String) throws -> [(state: String, path: String)] {
      let result = try call(["diff-tree", "-r", "-z", "--no-renames", one, other, "--"] + specs)
      guard result.code == 0 else { throw Failure(text: String(result.error.suffix(600))) }
      let parts = result.items
      return stride(from: 0, to: parts.count - 1, by: 2).map { (parts[$0], parts[$0 + 1]) }.filter { files.contains($0.1) }
    }
    let inIndex = try staged(against: "HEAD", specs).filter { files.contains($0.path) }
    let indexState = inIndex.map { $0.state + " " + $0.path }
    let version = try compare("HEAD", now).map { $0.state + " " + $0.path } + indexState.map { "index " + $0 }
    guard (try? tree(photos.before)) != nil, (try? tree(photos.after)) != nil else {
      return (ForeignEdits(paths: waiting.sorted(), isUnknown: true, version: version), now, indexState)
    }
    // Antes da tarefa: o que já diferia do último commit. Depois: o que não está mais como ela deixou.
    // Só no índice: versão preparada diferente do último commit e do disco, que o `git add` substituiria.
    let indexOnly = Set(inIndex.map(\.path)).intersection(try staged(against: now, specs).filter { files.contains($0.path) }.map(\.path))
    let found = Set(try (compare("HEAD", photos.before) + compare(photos.after, now)).map(\.path)).union(indexOnly)
    return (found.isEmpty ? nil : ForeignEdits(paths: found.sorted(), isUnknown: false, version: version), now, indexState)
  }

  /// Os que ainda não estão em um commit; em arquivo movido, contam os dois nomes.
  private func waiting(_ paths: [String]) throws -> [String] {
    guard !paths.isEmpty else { return [] }
    let result = try call(["status", "--porcelain", "-z", "--no-renames", "--untracked-files=all", "--"] + paths.map { ":(top,literal)" + $0 })
    guard result.code == 0 else { throw Failure(text: String(result.error.suffix(600))) }
    return Array(Set(result.items.map { String($0.dropFirst(3)) })).sorted()
  }
  private func current() throws -> String? { let name = try run(["branch", "--show-current"]); return name.isEmpty ? nil : name }
  private func check(_ seen: Spot?) throws {
    guard let seen else { return }
    let now = try current()
    guard now == seen.branch else { throw BranchChanged(seen: seen.branch, now: now) }
  }

  /// Se `work` falhar, a branch e o que a pessoa tinha separado voltam como estavam, sem tocar nos arquivos.
  private func undoing(_ newBranch: String?, _ work: () throws -> String?) throws -> String? {
    let files = FileManager.default, start = try run(["rev-parse", "HEAD"]), old = try current()
    let existed = try newBranch.map { try call(["show-ref", "--verify", "--quiet", "refs/heads/" + $0]).code == 0 } ?? true
    let path = try run(["rev-parse", "--git-path", "index"])
    let index = path.hasPrefix("/") ? URL(fileURLWithPath: path) : folder.appendingPathComponent(path)
    let copy = files.temporaryDirectory.appendingPathComponent("heychomp-index-\(UUID().uuidString)")
    defer { try? files.removeItem(at: copy) }
    let hasIndex = files.fileExists(atPath: index.path)
    if hasIndex { try files.copyItem(at: index, to: copy) }
    func restore() throws {
      let now = try current()
      // Outro programa mexeu no meio: voltar por cima apagaria o trabalho dele.
      guard try run(["rev-parse", "HEAD"]) == start, now == old || now == newBranch else { throw Failure(text: "HEAD") }
      if hasIndex, !files.contentsEqual(atPath: copy.path, andPath: index.path) {
        // Do jeito do Git: quem cria o `.lock` é o único a escrever. A cópia mantém a data, que o Git usa para achar mudanças.
        let lock = URL(fileURLWithPath: index.path + ".lock")
        try files.copyItem(at: copy, to: lock)
        guard rename(lock.path, index.path) == 0 else { try? files.removeItem(at: lock); throw Failure(text: "index") }
      }
      if now != old {
        if let old { try run(["symbolic-ref", "HEAD", "refs/heads/" + old]) } else { try run(["update-ref", "--no-deref", "HEAD", start]) }
      }
      if !existed, let newBranch, (try? run(["rev-parse", "--verify", "-q", "refs/heads/" + newBranch])) == start { try run(["branch", "-q", "-D", newBranch]) }
    }
    do { return try work() } catch {
      do { try restore() } catch let second {
        throw Failure(text: error.localizedDescription + "\n" + tr("A pasta não voltou sozinha ao que era: confira a branch aberta. ", "The folder did not go back on its own: check the open branch. ") + second.localizedDescription)
      }
      throw error
    }
  }

  /// Só os arquivos da tarefa entram; o que mais houver na pasta fica como está. `nil` quando já estava tudo salvo.
  /// `seen` é o que a tela mostrou e `photos` são as da tarefa: sem eles, a branch e as edições da pessoa não são conferidas.
  /// Lança `BranchChanged` ou `ForeignEdits` antes de mexer no Git; o segundo volta em `confirmed` se a pessoa aceitar.
  func save(_ paths: [String], message: String, newBranch: String?, seen: Spot? = nil, photos: Photos? = nil, confirmed: ForeignEdits? = nil) throws -> String? {
    let message = message.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !message.isEmpty else { throw Failure(text: tr("Escreva o que mudou.", "Write what changed.")) }
    try check(seen)
    let top = URL(fileURLWithPath: try run(["rev-parse", "--show-toplevel"]), isDirectory: true)
    let waiting = try waiting(paths)
    for path in waiting where path != "" {
      let url = top.appendingPathComponent(path)
      if let data = try? Data(contentsOf: url), data.count < 5_000_000, data.starts(with: Data("<<<<<<< ".utf8)) || data.range(of: Data("\n<<<<<<< ".utf8)) != nil, data.range(of: Data("\n>>>>>>> ".utf8)) != nil {
        throw Failure(text: tr("\(path) ainda tem as marcas de conflito.", "\(path) still has conflict marks."))
      }
    }
    if let newBranch {
      guard (try? run(["check-ref-format", "--branch", newBranch])) != nil else { throw Failure(text: tr("Esse nome de branch não vale: use letras, números, - e /.", "That branch name is not valid: use letters, numbers, - and /.")) }
    }
    var reviewed: (now: String, index: [String])?
    if let photos, !waiting.isEmpty {
      let checked = try review(paths, waiting: waiting, photos: photos)
      if let edits = checked.edits, edits != confirmed { throw edits }
      reviewed = (checked.now, checked.index)
    }
    // A foto pode demorar em pasta grande.
    try check(seen)
    struct Changed: Error {}
    do {
      return try undoing(newBranch) {
        if let newBranch { try run(["switch", "-c", newBranch], own: false) }
        guard !waiting.isEmpty else { return nil }
        let ready = waiting.sorted().map { ":(top,literal)" + $0 }
        // O índice pode mudar entre a conferência e o `git add`: não sobrescrever calado.
        if let reviewed, try staged(against: "HEAD", ready).filter({ waiting.contains($0.path) }).map({ $0.state + " " + $0.path }) != reviewed.index {
          throw Changed()
        }
        try run(["add", "-A", "--"] + ready, own: false)
        // Um arquivo salvo entre a conferência e aqui não entra calado.
        if let reviewed, try call(["diff-index", "--cached", "--quiet", reviewed.now, "--"] + ready).code != 0 {
          throw Changed()
        }
        // Os ganchos do repositório da pessoa valem para o commit dela.
        let result = try call(["commit", "-q", "-F", "-", "--"] + ready, input: Data(message.utf8), own: false, seconds: 600)
        guard result.code == 0 else { throw Failure(text: tr("O commit não saiu: ", "The commit failed: ") + String((result.text + "\n" + result.error).trimmingCharacters(in: .whitespacesAndNewlines).suffix(500))) }
        return try run(["rev-parse", "HEAD"])
      }
    } catch is Changed {
      if let photos {
        throw try review(paths, waiting: waiting, photos: photos).edits ?? Failure(text: tr("Os arquivos mudaram agora. Tente de novo.", "The files just changed. Try again."))
      }
      throw Failure(text: tr("Os arquivos mudaram agora. Tente de novo.", "The files just changed. Try again."))
    }
  }

  /// `seen` é a branch que a tela mostra, já com a nova depois do commit; se a pasta estiver em outra, nada sai.
  func send(_ branch: String, seen: Spot? = nil) throws {
    try check(seen)
    func failed(_ result: Output) -> Failure { Failure(text: tr("O envio não saiu: ", "The push failed: ") + SecretRedactor.redact(String(result.error.trimmingCharacters(in: .whitespacesAndNewlines).suffix(500)))) }
    // Um nome com `*` ou `:` levaria outras branches junto.
    guard try call(["check-ref-format", "refs/heads/\(branch)"]).code == 0 else { throw Failure(text: tr("Esse nome de branch não vale: use letras, números, - e /.", "That branch name is not valid: use letters, numbers, - and /.")) }
    let trunk = Failure(text: tr("O app não envia direto para a branch principal.", "The app does not push straight to the main branch.")), spot = try spot()
    guard !spot.isTrunk, !spot.holds(branch) else { throw trunk }
    // A principal vem do servidor: o que a pasta lembra pode estar velho ou faltar. Vale cada endereço que recebe o envio, que pode não ser o de leitura.
    let unknown = Failure(text: tr("O envio não saiu: não deu para confirmar qual é a branch principal do servidor.", "The push failed: could not confirm the server's main branch."))
    let targets = try call(["remote", "get-url", "--push", "--all", "origin"], own: false)
    guard targets.code == 0 else { throw failed(targets) }
    let addresses = targets.text.split(separator: "\n").map(String.init)
    guard !addresses.isEmpty else { throw unknown }
    for address in addresses {
      // Um atalho de endereço do Git (`insteadOf`) poderia levar a pergunta a outro servidor.
      guard try call(["ls-remote", "--get-url", "--", address], own: false).text == address else { throw unknown }
      let head = try call(["ls-remote", "--symref", "--", address, "HEAD"], own: false)
      guard head.code == 0 else { throw failed(head) }
      // O Git também responde com sucesso sem dizer a principal: aí nada sai.
      guard let main = head.text.split(separator: "\n").first(where: { $0.hasPrefix("ref: refs/heads/") && $0.hasSuffix("\tHEAD") }) else { throw unknown }
      guard !Self.sameBranch(String(main), "ref: refs/heads/\(branch)\tHEAD") else { throw trunk }
    }
    let result = try call(["push", "-u", "origin", "refs/heads/\(branch):refs/heads/\(branch)"], own: false, seconds: 600)
    guard result.code == 0 else { throw failed(result) }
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
