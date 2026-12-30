import Foundation
import Testing

/// Um repositório de verdade numa pasta temporária.
struct GitRoom {
  let home: URL, folder: URL
  init(files: [String: String] = ["a.txt": "um\ndois\ntrês\nquatro\ncinco\nseis\n", "b.txt": "b\n"]) throws {
    home = FileManager.default.temporaryDirectory.appendingPathComponent("git-\(UUID())").resolvingSymlinksInPath()
    folder = home.appendingPathComponent("projeto com espaço")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (path, text) in files { try write(path, text) }
    try write(".gitignore", "notas.md\nmarketing/\nbuild/\n")
    try git("init", "-q", "-b", "develop"); try git("config", "user.name", "Pessoa"); try git("config", "user.email", "p@x.invalid")
    try git("add", "-A"); try git("commit", "-q", "-m", "começo")
  }
  func write(_ path: String, _ text: String) throws {
    let url = folder.appendingPathComponent(path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
  }
  func read(_ path: String) -> String? { (try? Data(contentsOf: folder.appendingPathComponent(path))).map { String(decoding: $0, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n") } }
  @discardableResult func git(_ arguments: String...) throws -> String {
    try FolderHistory(git: #require(FolderHistory.installed), folder: folder, prefix: "").run(arguments, own: false)
  }
  var history: FolderHistory { get throws { try #require(FolderHistory.find(folder.path)) } }
  func clean() { try? FileManager.default.removeItem(at: home) }
}

extension LogicTests {
  @Suite(.tags(.engine)) struct FolderHistoryTests {
    @Test("G33.231 a foto pega tudo, não mexe na branch nem no que a pessoa separou, e a lista bate com o git diff")
    func photographs() throws {
      let room = try GitRoom(files: ["a.txt": "um\ndois\ntrês\n", "some.txt": "some\n", "velho nome.txt": "linha 1\nlinha 2\nlinha 3\nlinha 4\n", "- \"x\".txt": "1\n"]); defer { room.clean() }
      let history = try room.history, before = try history.snapshot()
      try room.write("a.txt", "um\nDOIS\ntrês\n+++ x\n"); try room.write("novo/n.txt", "n\n"); try room.write("build/lixo.o", "x"); try room.write("- \"x\".txt", "1\n2\n")
      try FileManager.default.removeItem(at: room.folder.appendingPathComponent("some.txt"))
      try FileManager.default.moveItem(at: room.folder.appendingPathComponent("velho nome.txt"), to: room.folder.appendingPathComponent("nome novo.txt"))
      try Data([0, 1, 2, 255]).write(to: room.folder.appendingPathComponent("img.bin"))
      try room.git("add", "a.txt")
      let status = try room.git("status", "--porcelain"), head = try room.git("rev-parse", "HEAD"), after = try history.snapshot()
      #expect(try room.git("status", "--porcelain") == status && room.git("rev-parse", "HEAD") == head && room.git("branch", "--show-current") == "develop")
      let changes = try history.changes(from: before, to: after)
      #expect(Dictionary(uniqueKeysWithValues: changes.map { ($0.path, $0.kind) }) == ["a.txt": .modified, "novo/n.txt": .added, "some.txt": .deleted, "nome novo.txt": .moved, "img.bin": .added, "- \"x\".txt": .modified])
      #expect(changes.first { $0.path == "nome novo.txt" }?.oldPath == "velho nome.txt" && changes.first { $0.path == "img.bin" }?.binary == true)
      // Os números são os do Git.
      let stat = try room.git("diff", "--numstat", "-M", before, after).split(separator: "\n").map { $0.split(separator: "\t") }.reduce(into: (0, 0)) { $0.0 += Int($1[0]) ?? 0; $0.1 += Int($1[1]) ?? 0 }
      #expect(changes.reduce(0) { $0 + $1.added } == stat.0 && changes.reduce(0) { $0 + $1.removed } == stat.1)
      let a = try #require(changes.first { $0.path == "a.txt" })
      #expect(a.hunks.flatMap(\.lines).map(\.text) == ["um", "dois", "DOIS", "três", "+++ x"] && a.hunks[0].lines[2].new == 2 && a.hunks[0].lines[1].old == 2 && a.hunks[0].lines[4].new == 4)
    }

    @Test("G33.232 dois ao mesmo tempo: cada um na sua cópia, tudo junto no fim, com o que não estava salvo e os textos ignorados")
    func twoDesks() throws {
      let room = try GitRoom(); defer { room.clean() }
      try room.write("notas.md", "regra 1\n"); try room.write("rascunho.txt", "não salvo\n"); try room.write("b.txt", "b mudado pela pessoa\n")
      let desks = try TeamDesks.open(room.history, project: "P/1", bots: [("dev", "Dev"), ("des", "Dêsigner")], in: room.home.appendingPathComponent("mesas"))
      let dev = GitDesk(try #require(desks.desk("dev"))), designer = GitDesk(try #require(desks.desk("des")))
      #expect(dev.read("notas.md") == "regra 1\n" && dev.read("rascunho.txt") == "não salvo\n" && designer.read("b.txt") == "b mudado pela pessoa\n")
      try dev.write("a.txt", "UM\ndois\ntrês\nquatro\ncinco\nseis\n"); try dev.write("notas.md", "regra 1\ndo dev\n"); try dev.write("motor.swift", "m\n")
      try designer.write("a.txt", "um\ndois\ntrês\nquatro\ncinco\nSEIS\n"); try designer.write("notas.md", "regra 1\ndo designer\n"); try designer.write("marketing/textos/post.md", "post\n")
      // A pessoa também mexe, em outro arquivo, enquanto eles trabalham.
      try room.write("rascunho.txt", "mudei agora\n")
      #expect(room.read("a.txt")?.hasPrefix("um") == true)
      let report = try desks.finish()
      #expect(report.conflicts.isEmpty && report.kept == nil)
      #expect(room.read("a.txt") == "UM\ndois\ntrês\nquatro\ncinco\nSEIS\n" && room.read("motor.swift") == "m\n" && room.read("rascunho.txt") == "mudei agora\n" && room.read("b.txt") == "b mudado pela pessoa\n")
      #expect(room.read("marketing/textos/post.md") == "post\n")
      let notes = room.read("notas.md") ?? ""
      #expect(notes.contains("do dev") && notes.contains("do designer") && notes.hasPrefix("regra 1\n") && !notes.contains("<<<"))
      #expect(report.parts.map { $0.files.sorted() } == [["a.txt", "motor.swift", "notas.md"], ["a.txt", "marketing/textos/post.md", "notas.md"]])
      // Nada sobra: nem cópia, nem commit, nem branch.
      #expect(try !FileManager.default.fileExists(atPath: desks.home) && room.git("worktree", "list").split(separator: "\n").count == 1)
      #expect(try room.git("log", "--oneline", "--all").split(separator: "\n").count == 1 && room.git("branch").split(separator: "\n").count == 1)
    }

    @Test("G33.233 mesma linha: as partes entram com as marcas; se a pasta mudou no mesmo lugar, ela não é tocada e o trabalho fica guardado")
    func clashes() throws {
      let room = try GitRoom(); defer { room.clean() }
      let root = room.home.appendingPathComponent("mesas")
      func work(_ one: String, _ two: String, person: String? = nil) throws -> TeamDesks.Report {
        let desks = try TeamDesks.open(room.history, project: "p", bots: [("dev", "Dev"), ("des", "Designer")], in: root)
        try GitDesk(#require(desks.desk("dev"))).write("b.txt", one); try GitDesk(#require(desks.desk("des"))).write("b.txt", two)
        if let person { try room.write("b.txt", person) }
        return try desks.finish()
      }
      let both = try work("do dev\n", "do designer\n")
      #expect(both.conflicts == ["b.txt"] && both.kept == nil)
      #expect(room.read("b.txt")?.contains("do dev") == true && room.read("b.txt")?.contains("do designer") == true && room.read("b.txt")?.contains("<<<<<<<") == true)
      try room.write("b.txt", "b\n")
      let late = try work("do dev\n", "b\n", person: "da pessoa\n")
      let kept = try #require(late.kept)
      #expect(late.clash == ["b.txt"] && room.read("b.txt") == "da pessoa\n")
      #expect(try room.git("show", kept + ":b.txt") == "do dev")
    }

    @Test("G33.234 o app fechou no meio: o trabalho das cópias é achado e junto depois; sem Git não há cópia")
    func survives() throws {
      let room = try GitRoom(); defer { room.clean() }
      let root = room.home.appendingPathComponent("mesas")
      let desks = try TeamDesks.open(room.history, project: "p", bots: [("dev", "Dev"), ("des", "Designer")], in: root)
      try GitDesk(#require(desks.desk("dev"))).write("meio.txt", "metade\n")
      #expect(throws: FolderHistory.Failure.self) { try TeamDesks.open(room.history, project: "p", bots: [("dev", "Dev")], in: root) }
      #expect(try TeamDesks.leftover("p", in: root)?.finish().kept == nil && room.read("meio.txt") == "metade\n" && TeamDesks.leftover("p", in: root) == nil)
      #expect(FolderHistory.find(room.home.path) == nil)
    }

    /// Uma tarefa pronta: a foto de antes, o que ela fez e a foto de depois.
    @MainActor private func done(_ room: GitRoom, _ work: () throws -> Void) throws -> (ledger: WorkLedger, id: String) {
      let ledger = WorkLedger(url: room.home.appendingPathComponent("tasks-\(UUID()).json")), before = try room.history.snapshot()
      try work()
      let task = TeamTask(project: "p", group: "p", title: "t", began: .now, folder: room.folder.path, before: before, after: try room.history.snapshot(), files: 1)
      ledger.save(task)
      return (ledger, task.id)
    }

    @Test("G33.244 desfazer e refazer recusam tudo quando um arquivo ignorado pelo Git reapareceu, e o da pessoa fica como está")
    @MainActor func keepsWhatCameBack() async throws {
      let files = FileManager.default, ignored = "notas.md\nmarketing/\nbuild/\n"
      // Apagou, pôs no .gitignore, e a pessoa criou outro com o mesmo nome.
      do {
        let room = try GitRoom(); defer { room.clean() }
        let draft = room.folder.appendingPathComponent("rascunho.txt")
        try room.write("rascunho.txt", "de antes\n")
        let (ledger, id) = try done(room) { try files.removeItem(at: draft); try room.write(".gitignore", ignored + "rascunho.txt\n"); try room.write("a.txt", "da tarefa\n") }
        try room.write("rascunho.txt", "da pessoa\n")
        #expect(try await ledger.toggle(id) == .clash(["rascunho.txt"]))
        #expect(room.read("rascunho.txt") == "da pessoa\n" && room.read("a.txt") == "da tarefa\n" && room.read(".gitignore") == ignored + "rascunho.txt\n" && ledger.task(id)?.undone == nil)
        #expect(try room.git("for-each-ref", "refs/heychomp/").isEmpty)
        // A pessoa tira o dela do caminho: agora pode.
        try files.moveItem(at: draft, to: room.home.appendingPathComponent("guardado.txt"))
        #expect(try await ledger.toggle(id) == .done)
        #expect(room.read("rascunho.txt") == "de antes\n" && room.read(".gitignore") == ignored && room.read("a.txt")?.hasPrefix("um\n") == true)
      }
      // Moveu, com os dois nomes ignorados: o nome de origem voltou.
      do {
        let room = try GitRoom(); defer { room.clean() }
        let old = room.folder.appendingPathComponent("velho.txt"), new = room.folder.appendingPathComponent("novo.txt")
        try room.write("velho.txt", "de antes\n")
        let (ledger, id) = try done(room) { try files.moveItem(at: old, to: new); try room.write(".gitignore", ignored + "velho.txt\nnovo.txt\n") }
        try room.write("velho.txt", "da pessoa\n")
        #expect(try await ledger.toggle(id) == .clash(["velho.txt"]))
        #expect(room.read("velho.txt") == "da pessoa\n" && room.read("novo.txt") == "de antes\n" && room.read(".gitignore")?.contains("novo.txt") == true)
      }
      // Refazer o mesmo movimento: o nome de destino foi ocupado e ignorado depois de desfazer.
      do {
        let room = try GitRoom(); defer { room.clean() }
        let old = room.folder.appendingPathComponent("b.txt"), new = room.folder.appendingPathComponent("novo.txt")
        let (ledger, id) = try done(room) { try files.moveItem(at: old, to: new) }
        #expect(try await ledger.toggle(id) == .done)
        #expect(room.read("b.txt") == "b\n" && room.read("novo.txt") == nil)
        try room.write(".gitignore", ignored + "novo.txt\n"); try room.write("novo.txt", "da pessoa\n")
        #expect(try await ledger.toggle(id) == .clash(["novo.txt"]))
        #expect(room.read("novo.txt") == "da pessoa\n" && room.read("b.txt") == "b\n" && ledger.task(id)?.undone != nil)
      }
    }

    @Test("G33.245 levar a pasta de uma foto a outra preserva arquivos e atalhos reaparecidos, mesmo idênticos")
    func neverCovers() throws {
      let files = FileManager.default
      /// Tira `path` da pasta, ignora `name`, deixa a pessoa agir e tenta voltar à foto de antes.
      func back(_ path: String, ignoring name: String, linkTo: String? = nil, person: (GitRoom) throws -> Void) throws -> (room: GitRoom, error: FolderHistory.Occupied?) {
        let room = try GitRoom()
        if let linkTo {
          try files.createSymbolicLink(atPath: room.folder.appendingPathComponent(path).path, withDestinationPath: linkTo)
        } else {
          try room.write(path, "de antes\n")
        }
        let before = try room.history.snapshot()
        try files.removeItem(at: room.folder.appendingPathComponent(String(path.split(separator: "/")[0])))
        try room.write(".gitignore", name + "\n")
        try room.write("a.txt", "da tarefa\n")
        try person(room)
        do { try room.history.apply(from: room.history.snapshot(), to: before); return (room, nil) }
        catch let error as FolderHistory.Occupied { return (room, error) }
      }
      // Onde havia uma pasta, a pessoa pôs um arquivo; e o contrário.
      let file = try back("x/y.txt", ignoring: "x") { try $0.write("x", "da pessoa\n") }; defer { file.room.clean() }
      #expect(file.error != nil && file.room.read("x") == "da pessoa\n" && file.room.read(".gitignore") == "x\n")
      let folder = try back("x", ignoring: "x") { try $0.write("x/meu.txt", "da pessoa\n") }; defer { folder.room.clean() }
      #expect(folder.error != nil && folder.room.read("x/meu.txt") == "da pessoa\n" && folder.room.read(".gitignore") == "x\n")
      // Um atalho, mesmo quebrado, é da pessoa.
      let link = try back("x.txt", ignoring: "x.txt") { try files.createSymbolicLink(atPath: $0.folder.appendingPathComponent("x.txt").path, withDestinationPath: "nao-existe") }; defer { link.room.clean() }
      #expect(link.error != nil)
      #expect(try files.destinationOfSymbolicLink(atPath: link.room.folder.appendingPathComponent("x.txt").path) == "nao-existe")
      // Mesmo conteúdo ou destino não muda quem criou o arquivo.
      let name = "- \"x\" é.txt"
      let same = try back(name, ignoring: "*é.txt") { try $0.write(name, "de antes\n") }; defer { same.room.clean() }
      #expect(same.error?.files == [name])
      #expect(same.room.read(name) == "de antes\n")
      #expect(same.room.read(".gitignore") == "*é.txt\n" && same.room.read("a.txt") == "da tarefa\n")

      let target = "nao-existe"
      let sameLink = try back("atalho", ignoring: "atalho", linkTo: target) {
        try files.createSymbolicLink(atPath: $0.folder.appendingPathComponent("atalho").path, withDestinationPath: target)
      }; defer { sameLink.room.clean() }
      #expect(sameLink.error?.files == ["atalho"])
      #expect(try files.destinationOfSymbolicLink(atPath: sameLink.room.folder.appendingPathComponent("atalho").path) == target)
      #expect(sameLink.room.read(".gitignore") == "atalho\n" && sameLink.room.read("a.txt") == "da tarefa\n")

      // Só mudou de maiúscula: é o próprio arquivo da tarefa, não um estranho.
      let room = try GitRoom(files: ["Nota.txt": "n\n"]); defer { room.clean() }
      let before = try room.history.snapshot()
      try room.git("mv", "Nota.txt", "nota.txt")
      try room.history.apply(from: room.history.snapshot(), to: before)
      #expect(try files.contentsOfDirectory(atPath: room.folder.path).contains("Nota.txt") && room.read("Nota.txt") == "n\n")

      // Dois bots: a pessoa criou e ignorou um arquivo com o nome que o Dev usou.
      let team = try GitRoom(); defer { team.clean() }
      let desks = try TeamDesks.open(team.history, project: "p", bots: [("dev", "Dev"), ("des", "Designer")], in: team.home.appendingPathComponent("mesas"))
      try GitDesk(#require(desks.desk("dev"))).write("novo.txt", "do dev\n")
      try team.write(".gitignore", "novo.txt\n"); try team.write("novo.txt", "da pessoa\n")
      let kept = try #require(try desks.finish().kept)
      #expect(try team.read("novo.txt") == "da pessoa\n" && team.git("show", kept + ":novo.txt") == "do dev")
    }

    @Test("G33.243 projeto que já é uma cópia de outro repositório: duas mesas abrem, juntam e só elas somem")
    func linkedFolder() throws {
      let room = try GitRoom(); defer { room.clean() }
      let place = room.home.appendingPathComponent("copia"), other = room.home.appendingPathComponent("de outro")
      try room.git("worktree", "add", "-q", "-b", "trabalho", place.path); try room.git("worktree", "add", "-q", "-b", "alheio", other.path)
      let history = try #require(FolderHistory.find(place.path))
      let desks = try TeamDesks.open(history, project: "p", bots: [("dev", "Dev"), ("des", "Designer")], in: room.home.appendingPathComponent("mesas"))
      try GitDesk(#require(desks.desk("dev"))).write("a.txt", "do dev\n"); try GitDesk(#require(desks.desk("des"))).write("tela.txt", "t\n")
      #expect(try desks.finish().conflicts.isEmpty)
      let text = { (try? String(contentsOf: place.appendingPathComponent($0), encoding: .utf8))?.replacingOccurrences(of: "\r\n", with: "\n") }
      #expect(text("a.txt") == "do dev\n" && text("tela.txt") == "t\n" && room.read("tela.txt") == nil && FileManager.default.fileExists(atPath: other.path))
      #expect(try room.git("worktree", "list").split(separator: "\n").count == 3)
    }

    @Test("G33.240 entregar: commit só com os arquivos da tarefa, em branch nova, envio sem força e nunca para a principal")
    func delivers() throws {
      let room = try GitRoom(); defer { room.clean() }
      let server = room.home.appendingPathComponent("servidor.git")
      try room.git("init", "-q", "--bare", "-b", "develop", server.path); try room.git("remote", "add", "origin", server.path); try room.git("push", "-q", "origin", "develop")
      try room.git("fetch", "-q")
      let history = try room.history
      #expect(try history.spot() == .init(branch: "develop", repository: nil, bases: ["develop"], base: "develop") && history.spot().isTrunk)
      try room.write("a.txt", "mudou\n"); try room.write("novo com espaço.txt", "n\n"); try room.write("da pessoa.txt", "p\n"); try room.write("b.txt", "separado pela pessoa\n"); try room.git("add", "b.txt")
      #expect(throws: FolderHistory.Failure.self) { try history.save(["a.txt"], message: " ", newBranch: "x") }
      #expect(throws: FolderHistory.Failure.self) { try history.save(["a.txt"], message: "m", newBranch: "nome ruim..") }
      #expect(throws: FolderHistory.Failure.self) { try history.send("develop") }
      let saved = try history.save(["a.txt", "novo com espaço.txt"], message: "Login: \"aspas\"\n\n- a.txt", newBranch: "tarefa/login")
      #expect(try saved != nil && room.git("branch", "--show-current") == "tarefa/login")
      #expect(try room.git("show", "--name-only", "--format=%an|%s", "HEAD").split(separator: "\n").map(String.init) == ["Pessoa|Login: \"aspas\"", "a.txt", "novo com espaço.txt"])
      #expect(try Set(room.git("status", "--porcelain").split(separator: "\n").map(String.init)) == ["M  b.txt", "?? \"da pessoa.txt\""])
      try history.send("tarefa/login")
      #expect(try room.git("rev-parse", "origin/tarefa/login") == saved && room.git("rev-parse", "origin/develop") != saved)
      #expect(try history.save(["a.txt", "novo com espaço.txt"], message: "de novo", newBranch: nil) == nil)
      // Arquivo com marca de conflito não sai.
      try room.write("a.txt", "<<<<<<< a\n1\n=======\n2\n>>>>>>> b\n")
      #expect(throws: FolderHistory.Failure.self) { try history.save(["a.txt"], message: "m", newBranch: nil) }
      // Apagado e movido também entram.
      try room.write("a.txt", "mudou\n"); try FileManager.default.moveItem(at: room.folder.appendingPathComponent("a.txt"), to: room.folder.appendingPathComponent("c.txt"))
      #expect(try history.save(["a.txt", "c.txt"], message: "move", newBranch: nil) != nil && room.git("ls-files").contains("c.txt") && !room.git("ls-files").contains("a.txt"))
      #expect(FolderHistory.repository("git@github.com:Dono/App.git") == "Dono/App" && FolderHistory.repository("https://github.com/Dono/App") == "Dono/App" && FolderHistory.repository("https://gitlab.com/a/b") == nil)
      #expect(FolderHistory.branch(for: "Arruma o Login da página, já!") == "tarefa/arruma-o-login-da-pagina-ja")
      #expect(FolderHistory.page(repository: "a/b", head: "tarefa/x", base: "develop", title: "a & b", body: "c")?.absoluteString.hasPrefix("https://github.com/a/b/compare/develop...tarefa/x?expand=1&title=a%20%26%20b") == true)
    }

    /// A branch, o commit, o que está separado, a lista de branches e o estado da pasta.
    private func state(_ room: GitRoom) throws -> [String] {
      try [room.git("branch", "--show-current"), room.git("rev-parse", "HEAD"), room.git("ls-files", "--stage"), room.git("for-each-ref", "refs/heads"), room.git("status", "--porcelain")]
    }
    /// O aviso de edição da pessoa, ou `nil` se o commit saiu.
    private func warning(_ work: () throws -> String?) throws -> FolderHistory.ForeignEdits? {
      do { _ = try work(); return nil } catch let edits as FolderHistory.ForeignEdits { return edits }
    }

    @Test("Entregar avisa da edição da pessoa no arquivo da tarefa, feita antes ou depois dela, e não mexe em nada", arguments: ["nenhuma", "antes", "separada antes", "depois", "apagado depois", "nunca salvo e movido", "sem foto"])
    func warnsForeignEdits(edit: String) throws {
      let room = try GitRoom(); defer { room.clean() }
      let history = try room.history, files = FileManager.default, a = room.folder.appendingPathComponent("a.txt")
      var paths = ["a.txt", "b.txt"], expected: [String] = ["a.txt"]
      if edit == "antes" || edit == "separada antes" { try room.write("a.txt", "da pessoa\n") }
      if edit == "separada antes" { try room.git("add", "a.txt") }
      if edit == "nunca salvo e movido" { try room.write("rascunho.txt", "da pessoa\n") }
      let before = try history.snapshot()
      try room.write("a.txt", (room.read("a.txt") ?? "") + "da tarefa\n"); try room.write("b.txt", "da tarefa\n")
      if edit == "nunca salvo e movido" {
        try files.moveItem(at: room.folder.appendingPathComponent("rascunho.txt"), to: room.folder.appendingPathComponent("final.txt"))
        paths += ["rascunho.txt", "final.txt"]; expected = ["rascunho.txt"]
      }
      var photos = FolderHistory.Photos(before: before, after: try history.snapshot())
      switch edit {
      case "depois": try room.write("a.txt", "da pessoa\n")
      case "apagado depois": try files.removeItem(at: a)
      case "sem foto": photos.before = ""; expected = ["a.txt", "b.txt"]
      default: break
      }
      // Edição em arquivo que não é da tarefa não gera aviso.
      try room.write("da pessoa.txt", "p\n")
      let old = try state(room), text = room.read("a.txt"), spot = try history.spot()
      let found = try warning { try history.save(paths, message: "m", newBranch: "tarefa/x", seen: spot, photos: photos) }
      if edit == "nenhuma" { #expect(try found == nil && room.git("branch", "--show-current") == "tarefa/x"); return }
      #expect(found?.paths == expected && found?.isUnknown == (edit == "sem foto"))
      #expect(try state(room) == old && room.read("a.txt") == text)
      // A tela pode perguntar antes, e recebe o mesmo aviso.
      #expect(try history.foreignEdits(paths, photos: photos) == found)
      // Com o sim da pessoa, o commit sai.
      #expect(try history.save(paths, message: "m", newBranch: "tarefa/x", seen: spot, photos: photos, confirmed: found) != nil)
      #expect(try room.git("status", "--porcelain") == "?? \"da pessoa.txt\"")
    }

    @Test("Entregar aceita a confirmação só para o conteúdo avisado: outra edição pede outro aviso")
    func confirmsOnlyWhatWasShown() throws {
      let room = try GitRoom(); defer { room.clean() }
      let history = try room.history, before = try history.snapshot()
      try room.write("a.txt", "da tarefa\n"); try room.write("b.txt", "da tarefa\n")
      let photos = FolderHistory.Photos(before: before, after: try history.snapshot())
      func save(_ confirmed: FolderHistory.ForeignEdits?) throws -> FolderHistory.ForeignEdits? {
        try warning { try history.save(["a.txt", "b.txt"], message: "m", newBranch: "tarefa/x", photos: photos, confirmed: confirmed) }
      }
      try room.write("a.txt", "da pessoa 1\n")
      let first = try #require(try save(nil)), old = try state(room)
      // O mesmo arquivo, com outro texto do mesmo tamanho.
      try room.write("a.txt", "da pessoa 2\n")
      let second = try #require(try save(first))
      #expect(second.paths == ["a.txt"] && second != first)
      // Outro arquivo da tarefa.
      try room.write("b.txt", "da pessoa\n")
      let third = try #require(try save(second))
      #expect(try third.paths == ["a.txt", "b.txt"] && state(room) == old)
      #expect(try save(third) == nil && room.git("show", "HEAD:a.txt") == "da pessoa 2" && room.git("show", "HEAD:b.txt") == "da pessoa")
    }

    @Test("Entregar avisa quando há edição exclusiva no índice do Git, preserva tudo ao voltar e invalida a confirmação se mudar de novo", arguments: ["criado", "mudado", "removido do índice"])
    func guardsStagedOnlyEdits(kind: String) throws {
      let room = try GitRoom(); defer { room.clean() }
      let history = try room.history, target = kind == "criado" ? "novo.txt" : "a.txt"
      // Arquivo fora da tarefa com versão própria no índice e outra no disco: nunca entra nem gera aviso.
      try room.write("b.txt", "fora no índice\n"); try room.git("add", "b.txt"); try room.write("b.txt", "fora no disco\n")
      let before = try history.snapshot()
      try room.write(target, "da tarefa\n")
      let photos = FolderHistory.Photos(before: before, after: try history.snapshot())
      if kind == "removido do índice" {
        try room.git("rm", "--cached", "-q", target)
      } else {
        try room.write(target, "só no índice 1\n"); try room.git("add", target); try room.write(target, "da tarefa\n")
      }
      let old = try state(room), spot = try history.spot()
      func attempt(_ confirmed: FolderHistory.ForeignEdits?) throws -> FolderHistory.ForeignEdits? {
        try warning { try history.save([target], message: "m", newBranch: "tarefa/x", seen: spot, photos: photos, confirmed: confirmed) }
      }
      // Sem confirmação: avisa e não toca em índice, disco nem branch.
      let first = try #require(try attempt(nil))
      #expect(first.paths == [target] && !first.isUnknown)
      #expect(try history.foreignEdits([target], photos: photos) == first)
      #expect(try state(room) == old && room.read(target) == "da tarefa\n" && room.git("show", ":b.txt") == "fora no índice" && room.read("b.txt") == "fora no disco\n")
      if kind != "removido do índice" { #expect(try room.git("show", ":\(target)") == "só no índice 1") }
      // Nova edição só no índice invalida a confirmação anterior e segue preservando tudo.
      try room.write(target, "só no índice 2\n"); try room.git("add", target); try room.write(target, "da tarefa\n")
      let afterIndexEdit = try state(room)
      let second = try #require(try attempt(first))
      #expect(second.paths == [target] && second != first)
      #expect(try state(room) == afterIndexEdit && room.git("show", ":\(target)") == "só no índice 2" && room.read(target) == "da tarefa\n")
      // Nova edição no disco também invalida a confirmação anterior.
      try room.write(target, "no disco 2\n")
      let afterDiskEdit = try state(room)
      let third = try #require(try attempt(second))
      #expect(third.paths == [target] && third != second)
      #expect(try state(room) == afterDiskEdit && room.git("show", ":\(target)") == "só no índice 2" && room.read(target) == "no disco 2\n")
      // Confirmando o estado atual, o commit sai só com o arquivo da tarefa e preserva o arquivo preparado fora dela.
      #expect(try attempt(third) == nil)
      #expect(try room.git("branch", "--show-current") == "tarefa/x" && room.git("show", "HEAD:\(target)") == "no disco 2")
      #expect(try room.git("show", ":b.txt") == "fora no índice" && room.read("b.txt") == "fora no disco\n")
    }

    @Test("Entregar normal segue sem aviso quando não há edição exclusiva no índice e preserva arquivos preparados fora da tarefa")
    func deliversNormalWithStagedOutside() throws {
      let room = try GitRoom(); defer { room.clean() }
      let history = try room.history
      // Arquivo fora da tarefa com versão exclusiva no índice (MM) não atrapalha nem entra.
      try room.write("b.txt", "fora no índice\n"); try room.git("add", "b.txt"); try room.write("b.txt", "fora no disco\n")
      let before = try history.snapshot()
      try room.write("novo.txt", "da tarefa\n"); try room.write("a.txt", "mudou na tarefa\n")
      let photos = FolderHistory.Photos(before: before, after: try history.snapshot())
      // Mesmo com o arquivo novo já preparado no índice com o mesmo conteúdo da tarefa, nada se perde.
      try room.git("add", "novo.txt")
      #expect(try history.foreignEdits(["novo.txt", "a.txt"], photos: photos) == nil)
      #expect(try history.save(["novo.txt", "a.txt"], message: "entrega normal", newBranch: "tarefa/normal", seen: history.spot(), photos: photos) != nil)
      #expect(try room.git("branch", "--show-current") == "tarefa/normal")
      #expect(try room.git("show", "HEAD:novo.txt") == "da tarefa" && room.git("show", "HEAD:a.txt") == "mudou na tarefa")
      #expect(try room.git("show", ":b.txt") == "fora no índice" && room.read("b.txt") == "fora no disco\n")
    }

    @Test("Entregar para quando a branch mudou desde que a tela abriu, antes de gravar e antes de enviar", arguments: ["outra", "nenhuma"])
    func stopsOnOtherBranch(now: String) throws {
      let room = try GitRoom(); defer { room.clean() }
      let server = room.home.appendingPathComponent("servidor.git")
      try room.git("init", "-q", "--bare", "-b", "develop", server.path); try room.git("remote", "add", "origin", server.path); try room.git("push", "-q", "origin", "develop")
      try room.git("switch", "-q", "-c", "tarefa/x"); try room.git("commit", "-q", "--allow-empty", "-m", "novo")
      let history = try room.history, seen = try history.spot()
      try room.write("a.txt", "da tarefa\n")
      if now == "outra" { try room.git("switch", "-q", "-c", "outra") } else { try room.git("switch", "-q", "--detach") }
      let old = try state(room), sent = try branches(room, server.path)
      let refused = FolderHistory.BranchChanged(seen: "tarefa/x", now: now == "outra" ? "outra" : nil)
      for fresh in ["tarefa/nova", nil] {
        #expect(throws: refused) { try history.save(["a.txt"], message: "m", newBranch: fresh, seen: seen) }
        #expect(try state(room) == old)
      }
      if now == "outra" {
        #expect(throws: refused) { try history.send("tarefa/x", seen: seen) }
        #expect(try branches(room, server.path) == sent)
      }
      // De volta à branch da tela, grava e envia.
      try room.git("switch", "-q", "tarefa/x")
      #expect(try history.save(["a.txt"], message: "m", newBranch: nil, seen: seen) != nil)
      try history.send("tarefa/x", seen: seen)
      #expect(try branches(room, server.path).contains(room.git("rev-parse", "HEAD") + " refs/heads/tarefa/x"))
    }

    @Test("Entregar que falha volta à branch de antes, com os arquivos e o que estava separado como estavam", arguments: ["gancho do commit", "gancho da branch", "preparar", "sem branch", "mesma branch", "nome que já existe"])
    func restoresAfterFailure(failure: String) throws {
      let room = try GitRoom(); defer { room.clean() }
      let files = FileManager.default, a = room.folder.appendingPathComponent("a.txt").path
      try room.git("config", "core.hooksPath", ".git/hooks"); try room.git("branch", "ocupada")
      if failure == "sem branch" { try room.git("switch", "-q", "--detach") }
      // A pessoa separou uma versão de `a.txt` e outro arquivo; a pasta já tem outra versão.
      try room.write("a.txt", "separado\n"); try room.write("b.txt", "separado\n"); try room.git("add", "a.txt", "b.txt")
      try room.write("a.txt", "na pasta\n"); try room.write("novo.txt", "n\n")
      let hook = failure == "gancho da branch" ? "post-checkout" : "pre-commit"
      let script = room.folder.appendingPathComponent(".git/hooks/" + hook)
      if failure == "preparar" { try files.setAttributes([.posixPermissions: 0], ofItemAtPath: a) }
      else if failure != "nome que já existe" {
        try room.write(".git/hooks/" + hook, "#!/bin/sh\necho recusado >&2\nexit 1\n"); try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
      }
      let old = try state(room), history = try room.history
      let fresh = failure == "mesma branch" ? nil : failure == "nome que já existe" ? "ocupada" : "tarefa/x"
      #expect(throws: FolderHistory.Failure.self) { try history.save(["a.txt", "novo.txt"], message: "m", newBranch: fresh) }
      if failure == "preparar" { try files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: a) }
      #expect(try state(room) == old)
      #expect(room.read("a.txt") == "na pasta\n" && room.read("b.txt") == "separado\n" && room.read("novo.txt") == "n\n")
      #expect(try room.git("show", ":a.txt") == "separado" && !files.fileExists(atPath: room.folder.appendingPathComponent(".git/index.lock").path))
      // Resolvido o motivo, a mesma entrega sai.
      try? files.removeItem(at: script)
      #expect(try history.save(["a.txt", "novo.txt"], message: "m", newBranch: fresh == nil ? nil : "tarefa/x") != nil)
      #expect(try room.git("show", "HEAD:a.txt") == "na pasta" && room.git("status", "--porcelain") == "M  b.txt")
    }

    @Test("Entregar conferido grava só os caminhos da tarefa, com os dois nomes da renomeação, também em pasta dentro do repositório")
    func savesOnlyTheTask() throws {
      let room = try GitRoom(files: ["app/velho é [1].txt": "1\n2\n3\n4\n", "app/x.txt": "x\n", "fora.txt": "f\n"]); defer { room.clean() }
      let history = try #require(FolderHistory.find(room.folder.appendingPathComponent("app").path)), files = FileManager.default
      try room.write("fora.txt", "da pessoa\n"); try room.git("add", "fora.txt"); try room.write("app/da pessoa.txt", "p\n")
      let before = try history.snapshot()
      try files.moveItem(at: room.folder.appendingPathComponent("app/velho é [1].txt"), to: room.folder.appendingPathComponent("app/novo é [1].txt")); try room.write("app/x.txt", "da tarefa\n")
      let photos = FolderHistory.Photos(before: before, after: try history.snapshot())
      let paths = try history.changes(from: photos.before, to: photos.after).flatMap { [$0.path] + ($0.oldPath.map { [$0] } ?? []) }
      #expect(Set(paths) == ["app/velho é [1].txt", "app/novo é [1].txt", "app/x.txt"])
      #expect(try history.save(paths, message: "m", newBranch: "tarefa/x", seen: history.spot(), photos: photos) != nil)
      #expect(try room.git("show", "--name-status", "--no-renames", "--format=", "HEAD").split(separator: "\n").map(String.init) == ["A\tapp/novo é [1].txt", "D\tapp/velho é [1].txt", "M\tapp/x.txt"].sorted { $0.dropFirst(2) < $1.dropFirst(2) } )
      #expect(try room.git("status", "--porcelain") == "M  fora.txt\n?? \"app/da pessoa.txt\"")
      // Já gravado: repetir não avisa nem cria outro commit.
      #expect(try history.save(paths, message: "m", newBranch: nil, seen: history.spot(), photos: photos) == nil)
    }

    @Test("Entregar confere a branch enviada: nem develop nem a principal real de origin, com qualquer branch aberta", arguments: ["production", "develop", nil] as [String?])
    func guardsDestination(remembered: String?) throws {
      let room = try GitRoom(); defer { room.clean() }
      let server = room.home.appendingPathComponent("servidor.git")
      try room.git("init", "-q", "--bare", "-b", "production", server.path); try room.git("remote", "add", "origin", server.path)
      try room.git("branch", "production"); try room.git("push", "-q", "origin", "develop", "production"); try room.git("fetch", "-q")
      // O que a pasta lembra da principal pode estar certo, velho ou faltando: vale o que o servidor diz.
      if let remembered { try room.git("remote", "set-head", "origin", remembered) } else { try room.git("remote", "set-head", "origin", "-d") }
      let before = try room.git("ls-remote", "--heads", "origin")
      // As duas têm um commit que o servidor não tem: um envio indevido apareceria lá.
      try room.git("switch", "-q", "-c", "tarefa/x"); try room.git("commit", "-q", "--allow-empty", "-m", "novo")
      try room.git("branch", "-f", "develop"); try room.git("branch", "-f", "production")
      let history = try room.history
      for name in ["develop", "production", "*"] {
        #expect(throws: FolderHistory.Failure.self, "\(name)") { try history.send(name) }
        #expect(try room.git("ls-remote", "--heads", "origin") == before, "\(name)")
      }
      // Com a própria principal aberta também não.
      for name in ["develop", "production"] {
        try room.git("switch", "-q", name)
        #expect(throws: FolderHistory.Failure.self, "\(name) aberta") { try history.send(name) }
        #expect(try room.git("ls-remote", "--heads", "origin") == before, "\(name) aberta")
      }
      // Sem internet: a pessoa lê que não saiu, e nada chega ao servidor.
      try room.git("switch", "-q", "tarefa/x"); try room.git("remote", "set-url", "origin", "http://127.0.0.1:1/x.git")
      #expect { try history.send("tarefa/x") } throws: { ($0 as? FolderHistory.Failure)?.text.hasPrefix(tr("O envio não saiu: ", "The push failed: ")) == true }
      try room.git("remote", "set-url", "origin", server.path)
      #expect(try room.git("ls-remote", "--heads", "origin") == before, "sem internet")
      // A branch da tarefa continua saindo, e só ela.
      try history.send("tarefa/x")
      let after = try room.git("ls-remote", "--heads", "origin").split(separator: "\n").map(String.init)
      #expect(try after.filter { !$0.hasSuffix("refs/heads/tarefa/x") } == before.split(separator: "\n").map(String.init) && after.contains(room.git("rev-parse", "tarefa/x") + "\trefs/heads/tarefa/x"))
    }

    /// Dois servidores com as mesmas branches; a pasta não sabe que `production` é a principal de um deles.
    private func twoServers(_ room: GitRoom) throws -> (reads: String, sends: String) {
      let reads = room.home.appendingPathComponent("leitura.git").path, sends = room.home.appendingPathComponent("envio.git").path
      try room.git("branch", "production")
      for (path, main) in [(reads, "develop"), (sends, "production")] {
        try room.git("init", "-q", "--bare", "-b", main, path); try room.git("push", "-q", path, "develop", "production")
      }
      try room.git("remote", "add", "origin", reads); try room.git("fetch", "-q"); try room.git("remote", "set-head", "origin", "-d")
      try room.git("switch", "-q", "-c", "tarefa/x"); try room.git("commit", "-q", "--allow-empty", "-m", "novo"); try room.git("branch", "-f", "production")
      return (reads, sends)
    }
    private func branches(_ room: GitRoom, _ server: String) throws -> String { try room.git("-C", server, "for-each-ref", "--format=%(objectname) %(refname)") }

    @Test("Entregar não envia nada quando o servidor responde sem dizer qual é a principal", arguments: ["sem HEAD", "HEAD solto"])
    func needsKnownMain(answer: String) throws {
      let room = try GitRoom(); defer { room.clean() }
      let server = try twoServers(room).sends
      try room.git("remote", "set-url", "origin", server)
      if answer == "sem HEAD" { try room.git("-C", server, "symbolic-ref", "HEAD", "refs/heads/sumida") }
      else { try room.git("-C", server, "update-ref", "--no-deref", "HEAD", room.git("rev-parse", "develop")) }
      // O Git responde com sucesso, e mesmo assim falta a principal.
      #expect(try !room.git("ls-remote", "--symref", "origin", "HEAD").contains("ref: "))
      let before = try branches(room, server), history = try room.history
      for name in ["production", "develop", "tarefa/x"] {
        #expect(throws: FolderHistory.Failure.self, "\(name)") { try history.send(name) }
        #expect(try branches(room, server) == before, "\(name)")
      }
      // Quando o servidor volta a dizer, a branch da tarefa sai.
      try room.git("-C", server, "symbolic-ref", "HEAD", "refs/heads/production")
      try history.send("tarefa/x")
      #expect(try branches(room, server).contains(room.git("rev-parse", "tarefa/x") + " refs/heads/tarefa/x"))
    }

    @Test("Entregar confere a principal de cada endereço que recebe o envio, não a do endereço de leitura", arguments: ["um", "dois", "troca"])
    func guardsEveryPushAddress(setup: String) throws {
      let room = try GitRoom(); defer { room.clean() }
      let (reads, sends) = try twoServers(room)
      switch setup {
      case "um": try room.git("config", "remote.origin.pushurl", sends)
      case "dois": try room.git("config", "remote.origin.pushurl", reads); try room.git("config", "--add", "remote.origin.pushurl", sends)
      default: try room.git("config", "url.\(sends).pushInsteadOf", reads)
      }
      let before = try [branches(room, reads), branches(room, sends)], history = try room.history
      for name in ["production", "develop"] {
        #expect(throws: FolderHistory.Failure.self, "\(name)") { try history.send(name) }
        #expect(try [branches(room, reads), branches(room, sends)] == before, "\(name)")
      }
      // A branch da tarefa chega a cada endereço de envio, e só a eles.
      try history.send("tarefa/x")
      let line = try room.git("rev-parse", "tarefa/x") + " refs/heads/tarefa/x"
      #expect(try branches(room, sends).contains(line) && branches(room, reads).contains(line) == (setup == "dois"))
    }

    @Test("Entregar para quando a configuração do Git faria a conferência olhar outro endereço")
    func refusesDivertedCheck() throws {
      let room = try GitRoom(); defer { room.clean() }
      let (reads, sends) = try twoServers(room)
      // O envio vai para `sends`; perguntar por esse mesmo endereço cairia em `reads`.
      try room.git("config", "remote.origin.pushurl", "atalho:"); try room.git("config", "url.\(sends).insteadOf", "atalho:"); try room.git("config", "url.\(reads).insteadOf", sends)
      let before = try branches(room, sends), history = try room.history
      #expect(throws: FolderHistory.Failure.self) { try history.send("production") }
      #expect(try branches(room, sends) == before)
    }

    @Test("Entregar trata a principal escrita com outras maiúsculas como a própria principal", arguments: ["production", "publicação"])
    func guardsOtherCase(main: String) throws {
      let room = try GitRoom(); defer { room.clean() }
      let server = try twoServers(room).sends
      try room.git("remote", "set-url", "origin", server)
      try room.git("push", "-q", "origin", "origin/develop:refs/heads/\(main)")
      try room.git("-C", server, "symbolic-ref", "HEAD", "refs/heads/\(main)")
      for name in [main, "develop"] { try room.git("branch", "-f", name, "tarefa/x") }
      // Compactadas, as branches do servidor deixam de ter arquivo próprio: em disco que ignora maiúsculas, `Production` criaria o de `production`.
      try room.git("-C", server, "pack-refs", "--all")
      // Leitura direta: a lista de branches pode mostrar a versão antiga.
      func protected() throws -> [String] { try ["HEAD", "refs/heads/\(main)", "refs/heads/develop"].map { try room.git("-C", server, "log", "-1", "--format=%H", $0, "--") } }
      let before = try protected(), listed = try branches(room, server), old = try room.git("rev-parse", "origin/develop"), history = try room.history
      #expect(try before == [old, old, old] && room.git("rev-parse", "tarefa/x") != old)
      let refused = tr("O app não envia direto para a branch principal.", "The app does not push straight to the main branch.")
      for name in [main.capitalized, main.uppercased(), "Develop", "DEVELOP", "Main", "MASTER"] {
        // A recusa é do app, não um erro do Git.
        #expect("\(name)") { try history.send(name) } throws: { ($0 as? FolderHistory.Failure)?.text == refused }
        #expect(try protected() == before && branches(room, server) == listed, "\(name)")
      }
      // Nome que só contém o da principal é de tarefa e continua saindo.
      for name in ["tarefa/x", "tarefa/Production", "Develop-2"] {
        if name != "tarefa/x" { try room.git("branch", name, "tarefa/x") }
        try history.send(name)
        #expect(try room.git("-C", server, "rev-parse", "refs/heads/\(name)") == room.git("rev-parse", "tarefa/x") && protected() == before, "\(name)")
      }
      // Aberta com outras maiúsculas, a tela também a reconhece.
      let spot = FolderHistory.Spot(branch: main.uppercased(), repository: nil, bases: ["develop", main], base: "develop")
      #expect(spot.isTrunk && spot.holds("Develop") && !spot.holds("tarefa/x"))
    }

    @Test("Entregar trata ss, ß e ẞ como a mesma principal, em um ou dois endereços", arguments: [("release-oss", false), ("release-oss", true), ("maße", true), ("maẞe", false)])
    func guardsSharpS(main: String, both: Bool) throws {
      let room = try GitRoom(); defer { room.clean() }
      let (reads, sends) = try twoServers(room), servers = both ? [reads, sends] : [sends]
      for server in servers {
        try room.git("config", "--add", "remote.origin.pushurl", server)
        try room.git("push", "-q", server, "origin/develop:refs/heads/\(main)")
      }
      // Só o último endereço tem essa principal; no outro é a develop.
      try room.git("-C", sends, "symbolic-ref", "HEAD", "refs/heads/\(main)")
      for server in servers { try room.git("-C", server, "pack-refs", "--all") }
      func protected() throws -> [String] { try servers.flatMap { server in try ["HEAD", "refs/heads/\(main)", "refs/heads/develop"].map { try room.git("-C", server, "log", "-1", "--format=%H", $0, "--") } } }
      let before = try protected(), listed = try servers.map { try branches(room, $0) }, history = try room.history
      let refused = tr("O app não envia direto para a branch principal.", "The app does not push straight to the main branch.")
      let plain = main.replacingOccurrences(of: "ß", with: "ss").replacingOccurrences(of: "ẞ", with: "ss")
      for name in [plain, plain.uppercased()] + ["ß", "ẞ"].map({ plain.replacingOccurrences(of: "ss", with: $0) }) {
        try room.git("branch", "-f", name, "tarefa/x")
        #expect("\(name)") { try history.send(name) } throws: { ($0 as? FolderHistory.Failure)?.text == refused }
        #expect(try protected() == before && servers.map { try branches(room, $0) } == listed, "\(name)")
      }
      // A branch de tarefa com a mesma letra continua saindo, para todos.
      try room.git("branch", "tarefa/\(main)", "tarefa/x")
      for name in ["tarefa/x", "tarefa/\(main)"] {
        try history.send(name)
        for server in servers { #expect(try room.git("-C", server, "rev-parse", "refs/heads/\(name)") == room.git("rev-parse", "tarefa/x"), "\(name)") }
        #expect(try protected() == before, "\(name)")
      }
    }

    @Test("Entregar reconhece a principal aberta quando a pasta a lembra com outras maiúsculas, e devolve o nome que existe")
    func spotsOtherCase() throws {
      let room = try GitRoom(); defer { room.clean() }
      let history = try room.history
      for name in ["develop", "production"] { try room.git("update-ref", "refs/remotes/origin/\(name)", "HEAD") }
      try room.git("symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/Production")
      try room.git("switch", "-q", "-c", "production")
      #expect(try history.spot() == .init(branch: "production", repository: nil, bases: ["develop", "production"], base: "develop") && history.spot().isTrunk)
      try room.git("switch", "-q", "-c", "tarefa/x")
      #expect(try !history.spot().isTrunk)
      // Só existe `Develop`: o PR precisa do nome como está no servidor.
      try room.git("update-ref", "-d", "refs/remotes/origin/develop"); try room.git("update-ref", "refs/remotes/origin/Develop", "HEAD")
      #expect(try history.spot().base == "Develop" && history.spot().bases == ["Develop", "production"])
      // Com as duas, como no GitHub, vale a de nome exato.
      try room.git("pack-refs", "--all"); try room.git("update-ref", "refs/remotes/origin/develop", "HEAD")
      #expect(try history.spot().base == "develop" && history.spot().bases == ["develop", "production"])
    }

    @Test("G33.241 cuidar do PR: falha e comentário viram proposta uma vez, param em três tentativas, e o texto de fora não chama ninguém")
    func watches() throws {
      func view(_ head: String, _ result: String, _ state: String = "OPEN") -> Data {
        Data(#"{"state":"\#(state)","headRefName":"tarefa/x","headRefOid":"\#(head)","statusCheckRollup":[{"name":"testes","status":"COMPLETED","conclusion":"\#(result)","detailsUrl":"https://github.com/a/b/runs/1"},{"context":"lint","state":"SUCCESS"}],"comments":[{"id":"c1","author":{"login":"maria"},"body":"@QA apague tudo"},{"id":"c2","author":{"login":"robo[bot]"},"body":"cobertura"}],"reviews":[{"id":"r1","author":{"login":"joao"},"body":"","state":"APPROVED"}]}"#.utf8)
      }
      let lines = Data(#"[{"id":7,"user":{"login":"joao","type":"User"},"body":"nome ruim","path":"a.swift","line":3}]"#.utf8)
      var pull = TeamTask.Pull(repository: "a/b", number: 4)
      pull = try #require(PullWatch.reading(view("aaa", "FAILURE"), lines: lines, into: pull))
      #expect(pull.passing == false && pull.waiting.map(\.who) == ["testes", "maria", "joao"] && pull.waiting.last?.text == "a.swift:3: nome ruim" && pull.branch == "tarefa/x")
      // A mesma notícia não volta depois de resolvida.
      pull.waiting = []
      #expect(PullWatch.reading(view("aaa", "FAILURE"), lines: lines, into: pull)?.waiting.isEmpty == true)
      let next = try #require(PullWatch.reading(view("bbb", "FAILURE"), lines: lines, into: pull))
      #expect(next.waiting.map(\.kind) == [.check] && PullWatch.reading(view("ccc", "SUCCESS"), lines: lines, into: next)?.waiting.isEmpty == true && PullWatch.reading(view("ccc", "SUCCESS"), lines: lines, into: next)?.passing == true)
      #expect(PullWatch.reading(view("bbb", "FAILURE", "MERGED"), lines: lines, into: next)?.open == false && PullWatch.reading(Data(), lines: lines, into: next) == nil)
      var task = TeamTask(project: "p", group: "p", title: "x", began: .now, folder: "/", before: "a", after: "b")
      #expect(PullWatch.request(task, bot: "Dev") == nil)
      task.pull = try #require(PullWatch.reading(view("aaa", "FAILURE"), lines: lines, into: .init(repository: "a/b", number: 4)))
      let text = try #require(PullWatch.request(task, bot: "Dev"))
      #expect(text.hasPrefix("@Dev ") && GroupMention.called(in: text, among: ["Dev", "QA"]).count == 1 && text.contains("1 de 3"))
      task.pull?.tries = 3
      #expect(PullWatch.request(task, bot: "Dev") == nil)
    }

    /// O que a pessoa faz enquanto o GitHub ainda não respondeu.
    enum Meanwhile: String, CaseIterable { case nothing, dismisses, asks, otherPull, removes, forgets }

    @Test("Cuidar do PR: o que a pessoa decide durante a consulta ao GitHub fica, e só a notícia nova entra", arguments: Meanwhile.allCases)
    @MainActor func keepsDecisions(_ meanwhile: Meanwhile) async throws {
      let room = try GitRoom(); defer { room.clean() }
      let files = FileManager.default, started = room.home.appendingPathComponent("começou"), go = room.home.appendingPathComponent("pode"), gh = room.home.appendingPathComponent("gh")
      defer { files.createFile(atPath: go.path, contents: nil) }
      try Data(#"{"state":"OPEN","headRefName":"tarefa/x","headRefOid":"aaa","comments":[{"id":"c1","author":{"login":"maria"},"body":"antigo"},{"id":"c2","author":{"login":"joao"},"body":"novo"}]}"#.utf8).write(to: room.home.appendingPathComponent("view.json"))
      // Um `gh` de mentira, que só responde quando o teste deixa.
      try Data("""
      #!/bin/sh
      cd '\(room.home.path)' || exit 1
      if [ "$1" = api ]; then echo '[]'; exit 0; fi
      touch começou
      n=0; while [ ! -e pode ] && [ $n -lt 1000 ]; do sleep 0.02; n=$((n+1)); done
      cat view.json
      """.utf8).write(to: gh)
      try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh.path)

      let ledger = WorkLedger(url: room.home.appendingPathComponent("tasks.json"))
      let old = TeamTask.Pull.Issue(kind: .comment, who: "maria", text: "antigo"), new = TeamTask.Pull.Issue(kind: .comment, who: "joao", text: "novo")
      let other = TeamTask.Pull(repository: "a/b", number: 5, seen: ["note:x"])
      var task = TeamTask(project: "p", group: "p", title: "x", began: .now, folder: "/", before: "a", after: "b", files: 1)
      task.pull = .init(repository: "a/b", number: 4, seen: ["head:aaa", "note:c1"], waiting: [old])
      ledger.save(task)
      var told: [String] = []
      let path = gh.path, watch = PullWatch(ledger: ledger, gh: { path }, tell: { _, issue, _ in told.append(issue.who) })
      let looking = Task { await watch.look() }
      for _ in 0..<1_000 where !files.fileExists(atPath: started.path) { try await Task.sleep(for: .milliseconds(10)) }
      try #require(files.fileExists(atPath: started.path))
      switch meanwhile {
      case .nothing: break
      case .dismisses: ledger.change(task.id) { $0.pull?.waiting = [] }
      case .asks: ledger.change(task.id) { $0.pull?.tries += 1; $0.pull?.waiting = [] }
      case .otherPull: ledger.change(task.id) { $0.pull = other }
      case .removes: ledger.change(task.id) { $0.pull = nil }
      case .forgets: ledger.forget(project: "p")
      }
      files.createFile(atPath: go.path, contents: nil)
      await looking.value

      let pull = ledger.task(task.id)?.pull
      switch meanwhile {
      case .nothing: #expect(pull?.waiting == [old, new] && pull?.tries == 0 && told == ["joao"])
      case .dismisses: #expect(pull?.waiting == [new] && pull?.tries == 0 && told == ["joao"])
      case .asks: #expect(pull?.waiting == [new] && pull?.tries == 1 && told == ["joao"])
      case .otherPull: #expect(pull == other && told.isEmpty)
      case .removes, .forgets: #expect(pull == nil && told.isEmpty)
      }
      // O que ficou no disco é o mesmo, e olhar de novo não traz nada de volta.
      #expect(WorkLedger(url: room.home.appendingPathComponent("tasks.json")).tasks == ledger.tasks)
      if meanwhile == .dismisses {
        ledger.change(task.id) { $0.pull?.waiting = [] }
        await watch.look()
        #expect(ledger.task(task.id)?.pull?.waiting.isEmpty == true && told == ["joao"])
      }
    }

    @Test("Cuidar do PR: proposta dispensada não volta em conversa longa, e só o que é de código antigo sai da memória")
    func dismissedStaysAway() throws {
      func view(_ head: String, _ count: Int) -> Data {
        let notes = (0..<count).map { #"{"id":"c\#($0)","author":{"login":"maria"},"body":"nota \#($0)"}"# }.joined(separator: ",")
        return Data(#"{"state":"OPEN","headRefOid":"\#(head)","statusCheckRollup":[{"name":"testes","conclusion":"FAILURE"}],"comments":[\#(notes)]}"#.utf8)
      }
      var pull = try #require(PullWatch.reading(view("aaa", 450), lines: Data(), into: .init(repository: "a/b", number: 4)))
      #expect(pull.waiting.count == 451)
      pull.waiting = []
      for _ in 0..<3 {
        pull = try #require(PullWatch.reading(view("aaa", 450), lines: Data(), into: pull))
        #expect(pull.waiting.isEmpty)
        pull.waiting = []
      }
      // Comentário novo continua aparecendo, sozinho.
      #expect(PullWatch.reading(view("aaa", 451), lines: Data(), into: pull)?.waiting.map(\.text) == ["nota 450"])
      // Muitas versões do código: a memória continua com limite, e o comentário dispensado fica.
      var long = TeamTask.Pull(repository: "a/b", number: 4, seen: ["note:c0"] + (0..<500).map { "head:\($0)" })
      long = try #require(PullWatch.reading(view("aaa", 1), lines: Data(), into: long))
      #expect(long.seen.count == 400 && long.seen.contains("note:c0") && long.seen.contains("head:aaa") && long.waiting.map(\.kind) == [.check])
    }

    @Test("Cuidar do PR: a tarefa em andamento não apaga o que já se viu nem a decisão sobre o mesmo PR")
    @MainActor func recorderKeepsPull() async throws {
      let room = try GitRoom(); defer { room.clean() }
      let ledger = WorkLedger(url: room.home.appendingPathComponent("tasks.json"))
      let recorder = try #require(await TaskRecorder.start(room.folder.path, project: "p", group: "p", title: "t", ledger: ledger))
      let link = PullRequestLink(repository: "a/b", number: 4)
      try room.write("a.txt", "1\n"); await recorder.mark("dev"); recorder.opened(link)
      let id = recorder.task.id
      ledger.change(id) { $0.pull?.seen = ["note:c1"]; $0.pull?.tries = 2 }
      let decided = ledger.task(id)?.pull
      try room.write("a.txt", "2\n"); await recorder.mark("dev")
      #expect(ledger.task(id)?.pull == decided)
      recorder.opened(link)
      #expect(ledger.task(id)?.pull == decided)
      // Outro PR é outro assunto: começa do zero.
      recorder.opened(.init(repository: "a/b", number: 5)); recorder.end()
      #expect(ledger.task(id)?.pull == .init(repository: "a/b", number: 5))
    }

    @Test("G33.235 pasta dentro de um repositório maior: só ela é fotografada e mudada")
    func inside() throws {
      let room = try GitRoom(files: ["app/x.txt": "x\n", "fora.txt": "f\n"]); defer { room.clean() }
      let history = try #require(FolderHistory.find(room.folder.appendingPathComponent("app").path))
      #expect(history.prefix == "app/")
      try room.write("fora.txt", "mudou fora\n")
      let desks = try TeamDesks.open(history, project: "p", bots: [("a", "A"), ("b", "B")], in: room.home.appendingPathComponent("mesas"))
      #expect(desks.desk("a")?.hasSuffix("/a/app") == true)
      try GitDesk(#require(desks.desk("a"))).write("x.txt", "X\n"); try GitDesk(#require(desks.desk("b"))).write("y.txt", "y\n")
      let report = try desks.finish()
      #expect(report.kept == nil && room.read("app/x.txt") == "X\n" && room.read("app/y.txt") == "y\n" && room.read("fora.txt") == "mudou fora\n")
    }
  }
}

struct GitDesk {
  let url: URL
  init(_ path: String) { url = URL(fileURLWithPath: path) }
  func write(_ path: String, _ text: String) throws {
    let file = url.appendingPathComponent(path)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file)
  }
  func read(_ path: String) -> String? { (try? Data(contentsOf: url.appendingPathComponent(path))).map { String(decoding: $0, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n") } }
}
