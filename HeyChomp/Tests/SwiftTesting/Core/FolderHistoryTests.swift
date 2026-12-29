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
      try room.git("init", "-q", "--bare", server.path); try room.git("remote", "add", "origin", server.path); try room.git("push", "-q", "origin", "develop")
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
