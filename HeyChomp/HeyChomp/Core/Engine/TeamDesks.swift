import Foundation

/// Quando dois bots trabalham ao mesmo tempo, cada um ganha uma cópia da pasta (worktree do Git). No
/// fim o app junta as partes na pasta do projeto. Nada é apagado antes de estar junto ou guardado.
struct TeamDesks: Codable, Sendable {
  struct Seat: Codable, Sendable { var bot: String; var name: String; var path: String }
  struct Part: Sendable { var bot: String; var name: String; var commit: String; var files: [String] }
  struct Report: Sendable {
    /// A pasta no começo, e a pasta antes e depois de juntar.
    var base: String
    var before: String
    var after: String
    var parts: [Part]
    /// Arquivos que os dois mudaram no mesmo lugar: estão na pasta com as marcas do Git.
    var conflicts: [String] = []
    /// Não coube na pasta, porque ela mudou no mesmo lugar enquanto trabalhavam: ficou guardado aqui.
    var kept: String?
    var clash: [String] = []
  }
  var home: String
  var folder: String
  var base: String
  var seats: [Seat]

  private static let list = "mesas.json"
  private static let originals = "originais"
  private static func place(_ project: String, in root: URL) -> URL { root.appendingPathComponent(slug(project), isDirectory: true) }
  static func slug(_ text: String) -> String {
    let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    let slug = plain.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? String($0) : "-" }.joined().split(separator: "-").joined(separator: "-")
    return slug.isEmpty ? "bot" : String(slug.prefix(40))
  }

  /// A pasta do projeto dentro da cópia deste bot.
  func desk(_ bot: String) -> String? {
    guard let seat = seats.first(where: { $0.bot == bot }), let history = FolderHistory.find(folder) else { return nil }
    return Self.inside(seat, history).path
  }
  private static func inside(_ seat: Seat, _ history: FolderHistory) -> URL {
    URL(fileURLWithPath: seat.path, isDirectory: true).appendingPathComponent(history.prefix, isDirectory: true).standardizedFileURL
  }

  static func open(_ history: FolderHistory, project: String, bots: [(id: String, name: String)], in root: URL, base: String? = nil) throws -> TeamDesks {
    let files = FileManager.default, home = place(project, in: root)
    guard !files.fileExists(atPath: home.path) else { throw FolderHistory.Failure(text: tr("Ainda há trabalho de antes para juntar.", "There is earlier work still to be merged.")) }
    var desks = TeamDesks(home: home.path, folder: history.folder.path, base: try base ?? history.snapshot(), seats: [])
    try files.createDirectory(at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    do {
      let papers = try papers(history, in: history.folder)
      for paper in papers { try copy(history.folder.appendingPathComponent(paper), to: home.appendingPathComponent(originals).appendingPathComponent(paper)) }
      for bot in bots {
        var name = slug(bot.name)
        while files.fileExists(atPath: home.appendingPathComponent(name).path) { name += "-2" }
        let seat = Seat(bot: bot.id, name: bot.name, path: home.appendingPathComponent(name, isDirectory: true).path)
        try history.run(["worktree", "add", "--detach", seat.path, desks.base], seconds: 300)
        desks.seats.append(seat)
        for paper in papers { try copy(history.folder.appendingPathComponent(paper), to: inside(seat, history).appendingPathComponent(paper)) }
      }
      try JSONEncoder().encode(desks).write(to: home.appendingPathComponent(list), options: .atomic)
      return desks
    } catch {
      // Ninguém trabalhou ainda: as cópias podem sair.
      desks.close(history)
      throw error
    }
  }

  /// O app fechou com gente trabalhando: as cópias continuam no lugar.
  static func leftover(_ project: String, in root: URL) -> TeamDesks? {
    (try? Data(contentsOf: place(project, in: root).appendingPathComponent(list))).flatMap { try? JSONDecoder().decode(TeamDesks.self, from: $0) }
  }

  func finish() throws -> Report {
    guard let history = FolderHistory.find(folder) else { throw FolderHistory.Failure(text: tr("A pasta do projeto não está mais no lugar.", "The project folder is no longer there.")) }
    var parts: [Part] = [], together = base, conflicts: Set<String> = []
    // Primeiro guarda todos: só depois mexe na pasta.
    for (at, seat) in seats.enumerated() {
      let commit = try history.snapshot(in: Self.inside(seat, history))
      try history.hold(commit, as: "mesas/\(URL(fileURLWithPath: home).lastPathComponent)/\(at)")
      parts.append(Part(bot: seat.bot, name: seat.name, commit: commit, files: try history.changes(from: base, to: commit).map(\.path)))
    }
    for part in parts where !part.files.isEmpty {
      if try history.same(together, base) { together = part.commit; continue }
      let merged = try history.merge(together, part.commit, base: base)
      together = merged.commit; conflicts.formUnion(merged.conflicts)
    }
    let before = try history.snapshot()
    var report = Report(base: base, before: before, after: before, parts: parts, conflicts: conflicts.sorted())
    let final = try history.same(before, base) ? (commit: together, conflicts: [String]()) : try history.merge(before, together, base: base)
    if final.conflicts.isEmpty {
      do { try history.apply(from: before, to: final.commit); report.after = final.commit } catch { report.kept = FolderHistory.names }
    } else { report.clash = final.conflicts; report.kept = FolderHistory.names }
    if report.kept != nil {
      let name = "guardado/\(Int(Date().timeIntervalSince1970))"
      try history.hold(together, as: name)
      report.kept = FolderHistory.names + name; report.conflicts = []
    }
    for at in parts.indices { parts[at].files += try bring(from: seats[at], history) }
    report.parts = parts
    close(history)
    return report
  }

  private func close(_ history: FolderHistory) {
    for seat in seats { _ = try? history.run(["worktree", "remove", "--force", seat.path]) }
    try? FileManager.default.removeItem(atPath: home)
    _ = try? history.run(["worktree", "prune"])
    history.release("mesas/\(URL(fileURLWithPath: home).lastPathComponent)/")
  }

  // MARK: Textos que o Git ignora

  private static let kinds: Set<String> = ["md", "txt", "csv", "srt"]
  private static let built: Set<String> = ["node_modules", "build", "dist", "DerivedData", "Pods", "vendor", "venv", "target"]
  /// Notas e roteiros que a pessoa deixou fora do Git: sem eles o bot começaria sem as instruções.
  static func papers(_ history: FolderHistory, in place: URL) throws -> [String] {
    let found = try history.call(["ls-files", "-o", "-i", "--exclude-standard", "-z", "--", "."], in: place).items.filter { path in
      guard kinds.contains((path as NSString).pathExtension.lowercased()) else { return false }
      guard !path.split(separator: "/").dropLast().contains(where: { $0.hasPrefix(".") || built.contains(String($0)) }) else { return false }
      let values = try? place.appendingPathComponent(path).resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
      return values?.isRegularFile == true && (values?.fileSize ?? .max) <= 1_000_000
    }
    return Array(found.sorted().prefix(1_000))
  }
  private static func copy(_ from: URL, to: URL) throws {
    try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(contentsOf: from).write(to: to, options: .atomic)
  }
  /// Traz os que o bot mudou. Se outro também mudou o mesmo, ficam as linhas dos dois.
  private func bring(from seat: Seat, _ history: FolderHistory) throws -> [String] {
    let place = Self.inside(seat, history), kept = URL(fileURLWithPath: home).appendingPathComponent(Self.originals)
    var brought: [String] = []
    for paper in try Self.papers(history, in: place) {
      let mine = place.appendingPathComponent(paper), old = kept.appendingPathComponent(paper), now = history.folder.appendingPathComponent(paper)
      let text = try Data(contentsOf: mine), before = try? Data(contentsOf: old), current = try? Data(contentsOf: now)
      if text == before || text == current { continue }
      if current == nil || current == before { try Self.copy(mine, to: now) } else {
        if before == nil { try FileManager.default.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true); try Data().write(to: old) }
        let both = try history.call(["merge-file", "-p", "--union", now.path, old.path, mine.path])
        guard both.code == 0 else { throw FolderHistory.Failure(text: tr("Não consegui juntar \(paper).", "Could not merge \(paper).")) }
        try both.data.write(to: now, options: .atomic)
      }
      brought.append(paper)
    }
    return brought
  }
}
