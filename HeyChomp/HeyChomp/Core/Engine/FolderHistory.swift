import Foundation

/// A pasta de um projeto vista pelo Git, para fotografar, comparar, juntar e desfazer. As fotos são
/// commits soltos, fora de qualquer branch: o índice, a branch e o histórico da pessoa não mudam.
struct FolderHistory: Sendable {
  struct Failure: Error, LocalizedError { let text: String; var errorDescription: String? { text } }
  let git: String
  /// A pasta do projeto, que pode estar dentro de um repositório maior.
  let folder: URL
  /// O caminho da pasta dentro do repositório, com barra no fim; vazio na raiz.
  let prefix: String

  /// O `git` de verdade. O atalho do macOS em `/usr/bin` abriria uma janela de instalação em quem não tem.
  static let installed: String? = [
    "/opt/homebrew/bin/git", "/usr/local/bin/git", "/Library/Developer/CommandLineTools/usr/bin/git",
    "/Applications/Xcode.app/Contents/Developer/usr/bin/git",
  ].first { FileManager.default.isExecutableFile(atPath: $0) }

  /// `nil` sem Git, fora de um repositório ou num repositório ainda sem commit.
  static func find(_ folder: String, git: String? = installed) -> FolderHistory? {
    guard let git else { return nil }
    let url = URL(fileURLWithPath: folder, isDirectory: true)
    let probe = FolderHistory(git: git, folder: url, prefix: "")
    guard (try? probe.run(["rev-parse", "--verify", "-q", "HEAD"]))?.isEmpty == false,
      let prefix = try? probe.run(["rev-parse", "--show-prefix"]) else { return nil }
    return FolderHistory(git: git, folder: url, prefix: prefix)
  }

  /// Fora da tela: o Git pode demorar em pasta grande.
  static func off<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
    try await withCheckedThrowingContinuation { done in
      DispatchQueue.global(qos: .userInitiated).async { done.resume(with: Result(catching: work)) }
    }
  }

  // MARK: Processo

  struct Output { var code: Int32; var data: Data; var error: String
    var text: String { String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines) }
    var items: [String] { data.split(separator: 0).map { String(decoding: $0, as: UTF8.self) } }
  }
  /// `own` são as contas do app: sem ganchos nem monitor do repositório, que rodariam programas à toa.
  func call(_ arguments: [String], in place: URL? = nil, index: URL? = nil, input: Data? = nil, own: Bool = true, seconds: Double = 90) throws -> Output {
    try launch(["-c", "core.quotepath=off"] + (own ? ["-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false", "-c", "gc.auto=0"] : []) + arguments, in: place, index: index, input: input, own: own, seconds: seconds)
  }
  func launch(_ arguments: [String], in place: URL? = nil, index: URL? = nil, input: Data? = nil, own: Bool = false, seconds: Double = 90) throws -> Output {
    let files = FileManager.default
    let box = files.temporaryDirectory.appendingPathComponent("heychomp-git-\(UUID().uuidString)", isDirectory: true)
    try files.createDirectory(at: box, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    defer { try? files.removeItem(at: box) }
    func file(_ name: String, _ data: Data = Data()) throws -> URL { let url = box.appendingPathComponent(name); try data.write(to: url); return url }
    let out = try file("out"), err = try file("err"), into = try file("in", input ?? Data())
    var extra = ["GIT_TERMINAL_PROMPT": "0", "LC_ALL": "C"]
    if own { extra.merge(["GIT_AUTHOR_NAME": "HeyChomp", "GIT_AUTHOR_EMAIL": "app@heychomp.invalid", "GIT_COMMITTER_NAME": "HeyChomp", "GIT_COMMITTER_EMAIL": "app@heychomp.invalid"]) { $1 } }
    if let index { extra["GIT_INDEX_FILE"] = index.path }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: git)
    process.arguments = arguments
    process.environment = ChildEnvironment.build(parent: ProcessInfo.processInfo.environment, allow: ["SSH_AUTH_SOCK", "GH_CONFIG_DIR"], adding: extra)
    process.currentDirectoryURL = place ?? folder
    process.standardInput = try FileHandle(forReadingFrom: into)
    process.standardOutput = try FileHandle(forWritingTo: out)
    process.standardError = try FileHandle(forWritingTo: err)
    let ended = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in ended.signal() }
    try process.run()
    if ended.wait(timeout: .now() + seconds) == .timedOut {
      process.terminate(); _ = ended.wait(timeout: .now() + 5)
      throw Failure(text: tr("O Git demorou demais e foi parado.", "Git took too long and was stopped."))
    }
    return Output(code: process.terminationStatus, data: try Data(contentsOf: out), error: String(decoding: try Data(contentsOf: err), as: UTF8.self))
  }
  @discardableResult func run(_ arguments: [String], in place: URL? = nil, index: URL? = nil, own: Bool = true, seconds: Double = 90) throws -> String {
    let result = try call(arguments, in: place, index: index, own: own, seconds: seconds)
    guard result.code == 0 else { throw Failure(text: String(result.error.trimmingCharacters(in: .whitespacesAndNewlines).suffix(600))) }
    return result.text
  }

  // MARK: Fotos

  /// Um índice só do app, a partir do que a pasta já tem: o da pessoa não é tocado.
  private func borrowed<Value>(in place: URL, _ work: (URL) throws -> Value) throws -> Value {
    let copy = FileManager.default.temporaryDirectory.appendingPathComponent("heychomp-index-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: copy) }
    let path = try run(["rev-parse", "--git-path", "index"], in: place)
    let real = path.hasPrefix("/") ? URL(fileURLWithPath: path) : place.appendingPathComponent(path)
    if FileManager.default.fileExists(atPath: real.path) { try FileManager.default.copyItem(at: real, to: copy) }
    return try work(copy)
  }

  /// Tudo o que está na pasta agora, salvo ou não. O que o Git ignora fica de fora.
  func snapshot(in place: URL? = nil) throws -> String {
    let place = place ?? folder
    guard try run(["ls-files", "-u"], in: place).isEmpty else {
      throw Failure(text: tr("A pasta tem um conflito do Git em aberto.", "The folder has an open Git conflict."))
    }
    return try borrowed(in: place) { index in
      try run(["add", "-A", "--", "."], in: place, index: index)
      let tree = try run(["write-tree"], in: place, index: index), head = try run(["rev-parse", "HEAD"], in: place)
      return try commit(tree, parent: head)
    }
  }
  private func commit(_ tree: String, parent: String) throws -> String {
    try run(["commit-tree", tree, "-p", parent, "-m", "HeyChomp: foto da pasta"])
  }
  func tree(_ commit: String) throws -> String { try run(["rev-parse", "--verify", commit + "^{tree}"]) }
  func same(_ one: String, _ other: String) throws -> Bool { try tree(one) == tree(other) }

  /// Junta duas fotos que saíram da mesma. Com conflito, o resultado traz as marcas do Git nos arquivos citados.
  func merge(_ one: String, _ other: String, base: String) throws -> (commit: String, conflicts: [String]) {
    let mine = try commit(tree(one), parent: base), theirs = try commit(tree(other), parent: base)
    let result = try call(["merge-tree", "--write-tree", "--name-only", "-z", mine, theirs])
    guard result.code == 0 || result.code == 1 else { throw Failure(text: String(result.error.suffix(600))) }
    // árvore, arquivos em conflito, um vazio, e as explicações do Git.
    let parts = result.data.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
    guard let tree = parts.first, !tree.isEmpty else { throw Failure(text: "merge-tree") }
    let conflicts = result.code == 1 ? Array(Set(parts.dropFirst().prefix { !$0.isEmpty })).sorted() : []
    return (try commit(tree, parent: base), conflicts)
  }

  /// Leva a pasta de uma foto a outra, mudando só os arquivos diferentes. Se a pasta já não está como
  /// na primeira, o Git recusa e nada muda. O que o Git ignora não aparece na foto e ele gravaria por
  /// cima sem avisar: por isso o app olha o disco antes, e com `Occupied` nada muda também.
  func apply(from: String, to: String) throws {
    guard try !same(from, to) else { return }
    let top = URL(fileURLWithPath: try run(["rev-parse", "--show-toplevel"]), isDirectory: true)
    try borrowed(in: top) { index in
      try run(["read-tree", from], in: top, index: index)
      _ = try call(["update-index", "-q", "--refresh"], in: top, index: index)
      let taken = try occupied(from: from, to: to, in: top)
      guard taken.isEmpty else { throw Occupied(files: taken) }
      try run(["read-tree", "-m", "-u", from, to], in: top, index: index)
    }
  }

  /// Arquivos que estão no disco, fora da foto, no lugar de outros que voltariam.
  struct Occupied: Error, LocalizedError {
    let files: [String]
    var errorDescription: String? { tr("Já existe outro arquivo no lugar: ", "Another file is already there: ") + files.joined(separator: ", ") }
  }
  /// Os caminhos que só existem em `to` e que o disco já ocupa com algo que `from` não conhece.
  /// Mesmo com o mesmo conteúdo ou destino, um arquivo ou atalho reaparecido pertence à pessoa.
  private func occupied(from: String, to: String, in top: URL) throws -> [String] {
    func list(_ arguments: [String]) throws -> Output {
      let result = try call(arguments, in: top, seconds: 300)
      guard result.code == 0 else { throw Failure(text: String(result.error.suffix(600))) }
      return result
    }
    func full(_ path: String) -> String { top.path + "/" + path }
    // Sem seguir atalhos: um atalho quebrado também é da pessoa.
    func look(_ path: String) throws -> stat? {
      var info = stat()
      if lstat(full(path), &info) == 0 { return info }
      let code = errno
      guard code == ENOENT || code == ENOTDIR else { throw Failure(text: path + ": " + String(cString: strerror(code))) }
      return nil
    }
    func kind(_ info: stat) -> mode_t { info.st_mode & S_IFMT }
    var tracked: [String: [String]]?
    /// O próprio arquivo da foto, mesmo que só a maiúscula do nome seja outra: desse o Git cuida.
    func known(_ path: String, _ info: stat) throws -> Bool {
      if tracked == nil { tracked = Dictionary(grouping: try list(["ls-tree", "-r", "-z", "--name-only", from]).items) { $0.lowercased() } }
      return try (tracked?[path.lowercased()] ?? []).contains { try look($0).map { $0.st_ino == info.st_ino && $0.st_dev == info.st_dev } == true }
    }
    func holdsStranger(_ path: String) throws -> Bool {
      guard let items = FileManager.default.enumerator(atPath: full(path)) else { return true }
      for case let item as String in items {
        let inside = path + "/" + item
        if let info = try look(inside), kind(info) != S_IFDIR, try !known(inside, info) { return true }
      }
      return false
    }

    var taken: Set<String> = []
    // ":modo modo hash hash letra", e o caminho no item seguinte.
    let parts = try list(["diff-tree", "-r", "-z", "--no-renames", from, to]).items
    for at in stride(from: 0, to: parts.count - 1, by: 2) {
      let about = parts[at].split(separator: " ").map(String.init), path = parts[at + 1]
      guard about.count == 5, about[4] == "A" else { continue }
      let steps = path.split(separator: "/"), isModule = about[1] == "160000"
      for count in 1...max(steps.count, 1) {
        let place = steps.prefix(count).joined(separator: "/"), isLast = count == steps.count
        guard let info = try look(place) else { break }
        if kind(info) == S_IFDIR {
          if isLast, !isModule, try holdsStranger(place) { taken.insert(place) }
          continue
        }
        if try known(place, info) { break }
        taken.insert(place)
        break
      }
    }
    return taken.sorted()
  }

  static let names = "refs/heychomp/"
  /// Guarda a foto da limpeza do Git enquanto o app precisar dela.
  func hold(_ commit: String, as name: String) throws { try run(["update-ref", Self.names + name, commit]) }
  func release(_ name: String) {
    for ref in (try? run(["for-each-ref", "--format=%(refname)", Self.names + name]))?.split(separator: "\n") ?? [] { _ = try? run(["update-ref", "-d", String(ref)]) }
  }

  // MARK: O que mudou

  func changes(from: String, to: String, only path: String? = nil) throws -> [FileChange] {
    let place = ["--", path.map { ":(top,literal)" + $0 } ?? "."]
    let common = ["diff", "--no-ext-diff", "--no-textconv", "--no-color", "-M"]
    let list = FileChange.list(try call(common + ["--raw", "-z", from, to] + place).items)
    let patch = try call(common + ["--src-prefix=a/", "--dst-prefix=b/", "-U3", from, to] + place).data
    let parts = FileChange.split(patch)
    // Um arquivo que virou atalho sai em dois pedaços: aí cada um é lido em separado.
    guard parts.count == list.count else {
      guard path == nil else { return list }
      return try list.map { try $0.kind == .moved ? $0 : changes(from: from, to: to, only: $0.path).first ?? $0 }
    }
    return zip(list, parts).map { $0.reading($1) }
  }
}

/// Um arquivo que mudou entre duas fotos.
struct FileChange: Identifiable, Equatable, Sendable {
  enum Kind: String, Codable, Sendable { case added, deleted, modified, moved }
  struct Line: Identifiable, Equatable, Sendable {
    enum Kind: Sendable { case same, out, into }
    var id: Int
    var kind: Kind
    var old: Int?
    var new: Int?
    var text: String
  }
  struct Hunk: Identifiable, Equatable, Sendable { var id: Int; var lines: [Line] }
  var path: String
  var oldPath: String?
  var kind: Kind
  var binary = false
  var hunks: [Hunk] = []
  var added = 0
  var removed = 0
  var id: String { path }

  /// A lista de `git diff --raw -z`: ":modos e estado", caminho e, em arquivo movido, o caminho novo.
  static func list(_ items: [String]) -> [FileChange] {
    var found: [FileChange] = [], at = 0
    while at + 1 < items.count {
      let state = items[at].split(separator: " ").last?.first ?? "M"
      if state == "R" || state == "C", at + 2 < items.count {
        found.append(FileChange(path: items[at + 2], oldPath: items[at + 1], kind: .moved)); at += 3
      } else {
        found.append(FileChange(path: items[at + 1], kind: state == "A" ? .added : state == "D" ? .deleted : .modified)); at += 2
      }
    }
    return found
  }
  /// Um pedaço por arquivo. As linhas do conteúdo sempre começam com espaço, + ou -.
  static func split(_ patch: Data) -> [[String]] {
    var parts: [[String]] = []
    for raw in patch.split(separator: 10, omittingEmptySubsequences: false) {
      let line = String(decoding: raw, as: UTF8.self)
      if line.hasPrefix("diff --git ") { parts.append([]) } else if !parts.isEmpty { parts[parts.count - 1].append(line) }
    }
    return parts
  }
  func reading(_ patch: [String]) -> FileChange {
    var file = self, old = 0, new = 0, id = 0
    for line in patch {
      if let match = line.firstMatch(of: /^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@/) {
        old = Int(match.1) ?? 0; new = Int(match.2) ?? 0
        file.hunks.append(Hunk(id: file.hunks.count, lines: []))
        continue
      }
      guard !file.hunks.isEmpty else { if line.hasPrefix("Binary files ") { file.binary = true }; continue }
      guard let mark = line.utf8.first, mark != UInt8(ascii: "\\") else { continue }
      var text = String(decoding: line.utf8.dropFirst(), as: UTF8.self)
      if text.utf8.last == 13 { text = String(decoding: text.utf8.dropLast(), as: UTF8.self) }
      id += 1
      let at = file.hunks.count - 1
      switch mark {
      case UInt8(ascii: "+"): file.hunks[at].lines.append(Line(id: id, kind: .into, new: new, text: text)); new += 1; file.added += 1
      case UInt8(ascii: "-"): file.hunks[at].lines.append(Line(id: id, kind: .out, old: old, text: text)); old += 1; file.removed += 1
      default: file.hunks[at].lines.append(Line(id: id, kind: .same, old: old, new: new, text: text)); old += 1; new += 1
      }
    }
    return file
  }
}
