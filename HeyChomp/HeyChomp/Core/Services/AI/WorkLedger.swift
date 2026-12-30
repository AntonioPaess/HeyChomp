import Combine
import Foundation

/// O que um pedido mudou na pasta do projeto: as fotos de antes e de depois, e quem mexeu em quê.
struct TeamTask: Codable, Identifiable, Equatable, Sendable {
  /// Um pedaço do trabalho: quem fez e os arquivos.
  struct Step: Codable, Equatable, Sendable { var bot: String?; var files: [String] }
  struct Swap: Codable, Equatable, Sendable { var from: String; var to: String }
  /// Um comentário da pessoa numa linha, ainda não enviado.
  struct Comment: Codable, Identifiable, Equatable, Sendable { var id = UUID().uuidString; var file: String; var line: Int; var removed = false; var quote: String; var text: String }
  /// O PR desta tarefa e o que já se viu nele.
  struct Pull: Codable, Equatable, Sendable {
    struct Issue: Codable, Equatable, Sendable { enum Kind: String, Codable, Sendable { case check, comment }; var kind: Kind; var who: String; var text: String; var link: String? }
    var repository: String
    var number: Int
    var branch: String?
    var open = true
    var passing: Bool?
    var tries = 0
    var seen: [String] = []
    /// O que apareceu e espera a pessoa decidir.
    var waiting: [Issue] = []
    var url: String { PullRequestLink(repository: repository, number: number).url }
    static let maxTries = 3
  }
  var id = UUID().uuidString
  var project: String
  var group: String
  var title: String
  var began: Date
  var ended: Date?
  var folder: String
  var before: String
  var after: String
  var steps: [Step] = []
  var files = 0
  var added = 0
  var removed = 0
  /// Desfeita: de onde a pasta saiu e para onde foi, para poder refazer.
  var undone: Swap?
  var explained: String?
  var explainedBy: String?
  /// Quem explicou é do mesmo fabricante de quem fez.
  var sameMaker: Bool?
  var comments: [Comment] = []
  var pull: Pull?
  /// Quem mexeu por último no arquivo.
  func author(of file: String) -> String? { steps.last { $0.bot != nil && $0.files.contains(file) }?.bot }
}

/// As tarefas de cada projeto, guardadas neste Mac. As fotos ficam no Git do projeto, presas por uma referência própria.
@MainActor final class WorkLedger: ObservableObject {
  static let shared = WorkLedger()
  static let kept = 30
  @Published private(set) var tasks: [TeamTask] = []
  private var file: GuardedFile

  init(url: URL = PersonalData.directory.appendingPathComponent("Projects/tasks.json")) {
    file = GuardedFile(url: url)
    tasks = file.load([TeamTask].self) ?? []
  }

  /// As tarefas do projeto que mudaram alguma coisa, da mais nova para a mais antiga.
  func list(_ project: String) -> [TeamTask] { tasks.filter { $0.project == project && $0.files > 0 }.sorted { $0.began > $1.began } }
  func latest(in group: String) -> TeamTask? { tasks.filter { $0.group == group && $0.files > 0 }.max { $0.began < $1.began } }
  func task(_ id: String) -> TeamTask? { tasks.first { $0.id == id } }

  func save(_ task: TeamTask) {
    if let at = tasks.firstIndex(where: { $0.id == task.id }) { tasks[at] = task } else { tasks.append(task) }
    let old = tasks.filter { $0.project == task.project && $0.pull?.open != true }.sorted { $0.began > $1.began }.dropFirst(Self.kept)
    if old.isEmpty { _ = file.save(tasks) } else { forget(Array(old)) }
  }
  func change(_ id: String, _ edit: (inout TeamTask) -> Void) {
    guard let at = tasks.firstIndex(where: { $0.id == id }) else { return }
    var task = tasks[at]; edit(&task)
    if task != tasks[at] { tasks[at] = task; _ = file.save(tasks) }
  }
  func forget(project: String) { forget(tasks.filter { $0.project == project }) }
  private func forget(_ old: [TeamTask]) {
    guard !old.isEmpty else { return }
    let ids = Set(old.map(\.id))
    tasks.removeAll { ids.contains($0.id) }
    _ = file.save(tasks)
    Task.detached { for task in old { FolderHistory.find(task.folder)?.release("tarefas/\(task.id)/") } }
  }

  // MARK: Desfazer

  enum Undo: Equatable { case done, clash([String]) }
  /// Tira da pasta o que a tarefa mudou, ou põe de volta. O que veio depois fica; onde as duas coisas
  /// mexem no mesmo lugar, nada muda.
  func toggle(_ id: String) async throws -> Undo {
    guard let task = task(id) else { return .done }
    let swap = task.undone ?? .init(from: task.before, to: task.after)
    let now = swap.to, then = swap.from, stamp = "tarefas/\(id)/desfazer-\(Int(Date().timeIntervalSince1970 * 1000))"
    let result = try await FolderHistory.off { () throws -> (Undo, TeamTask.Swap?) in
      guard let history = FolderHistory.find(task.folder) else { throw FolderHistory.Failure(text: tr("A pasta do projeto não está mais no lugar.", "The project folder is no longer there.")) }
      let current = try history.snapshot(), merged = try history.merge(current, then, base: now)
      guard merged.conflicts.isEmpty else { return (.clash(merged.conflicts), nil) }
      try history.hold(current, as: stamp + "-de"); try history.hold(merged.commit, as: stamp + "-para")
      do { try history.apply(from: current, to: merged.commit) } catch let occupied as FolderHistory.Occupied {
        // Nada mudou na pasta: as fotos desta tentativa não servem mais.
        history.release(stamp + "-de"); history.release(stamp + "-para")
        return (.clash(occupied.files), nil)
      }
      return (.done, .init(from: current, to: merged.commit))
    }
    if let swap = result.1 { change(id) { $0.undone = task.undone == nil ? swap : nil; if task.undone != nil { $0.before = swap.from; $0.after = swap.to } } }
    return result.0
  }

  // MARK: Comentários

  /// Um pedido só, com cada comentário no nome de quem mexeu no arquivo.
  static func request(_ task: TeamTask, names: [String: String], fallback: String?) -> String? {
    guard !task.comments.isEmpty else { return nil }
    let grouped = Dictionary(grouping: task.comments) { task.author(of: $0.file).flatMap { names[$0] } ?? fallback ?? "" }
    let who = grouped.keys.sorted()
    let parts = who.map { name in
      (name.isEmpty ? "" : "\(name):\n") + grouped[name]!.sorted { ($0.file, $0.line) < ($1.file, $1.line) }.map {
        "- \($0.file):\($0.line)\($0.removed ? tr(" (linha que saiu)", " (removed line)") : "") `\($0.quote.trimmingCharacters(in: .whitespaces).prefix(160))`\n  \($0.text)"
      }.joined(separator: "\n")
    }
    let calls = who.filter { !$0.isEmpty }.map { "@" + $0 }.joined(separator: " ")
    return (calls.isEmpty ? "" : calls + " ") + tr("comentários no que mudou em “\(task.title)”.", "comments on what changed in “\(task.title)”.") + (who.count > 1 ? tr(" Cada um cuida só dos seus.", " Each of you handles only your own.") : "") + "\n\n" + parts.joined(separator: "\n\n")
  }
}

/// A tarefa em andamento: uma foto depois de cada vez de alguém.
@MainActor final class TaskRecorder {
  let history: FolderHistory
  private let ledger: WorkLedger
  private(set) var task: TeamTask
  private var last: String
  private var count = 0

  static func start(_ folder: String?, project: String, group: String, title: String, ledger: WorkLedger) async -> TaskRecorder? {
    guard let folder, let found = try? await FolderHistory.off({ () throws -> (FolderHistory, String)? in
      guard let history = FolderHistory.find(folder) else { return nil }
      return (history, try history.snapshot())
    }) else { return nil }
    let line = SecretRedactor.redact(title).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    let task = TeamTask(project: project, group: group, title: line.count > 80 ? line.prefix(80) + "…" : line, began: .now, folder: folder, before: found.1, after: found.1)
    let recorder = TaskRecorder(history: found.0, ledger: ledger, task: task)
    await recorder.hold(found.1)
    return recorder
  }
  private init(history: FolderHistory, ledger: WorkLedger, task: TeamTask) { self.history = history; self.ledger = ledger; self.task = task; last = task.before }

  private func hold(_ commit: String) async {
    let history = history, name = "tarefas/\(task.id)/\(count)"; count += 1
    _ = try? await FolderHistory.off { try history.hold(commit, as: name) }
  }
  /// Depois da vez de um bot. `parts` diz quem fez o quê quando dois trabalharam juntos.
  func mark(_ bot: String?, parts: [TeamDesks.Part]? = nil) async {
    let history = history, before = last, start = task.before
    guard let now = try? await FolderHistory.off({ () throws -> (String, [String], [FileChange])? in
      let now = try history.snapshot()
      guard try !history.same(before, now) else { return nil }
      return (now, try history.changes(from: before, to: now).map(\.path), try history.changes(from: start, to: now))
    }) else { return }
    last = now.0; task.after = now.0
    if let parts { task.steps += parts.map { .init(bot: $0.bot, files: $0.files) } } else { task.steps.append(.init(bot: bot, files: now.1)) }
    task.files = now.2.count; task.added = now.2.reduce(0) { $0 + $1.added }; task.removed = now.2.reduce(0) { $0 + $1.removed }
    await hold(now.0)
    save()
  }
  func opened(_ link: PullRequestLink) {
    task.pull = .init(repository: link.repository, number: link.number)
    if task.files > 0 { save() }
  }
  private func save() {
    // Explicação, comentários e PR podem ter mudado na tela enquanto trabalhavam.
    if let shown = ledger.task(task.id) { task.explained = shown.explained; task.comments = shown.comments; if let known = shown.pull, task.pull == nil || task.pull?.url == known.url { task.pull = known } }
    ledger.save(task)
  }
  func end() {
    if task.files > 0 { task.ended = .now; save(); return }
    // Quem só abriu o PR não mudou arquivo: o PR é do trabalho que veio antes.
    if let pull = task.pull, let work = ledger.latest(in: task.group), work.pull?.open != true { ledger.change(work.id) { $0.pull = pull } }
    let history = history, name = "tarefas/\(task.id)/"
    Task.detached { history.release(name) }
  }
}
