import AppKit

/// As ferramentas de arquivo de um projeto, presas à pasta que a pessoa escolheu. Só existem no
/// turno em que a pasta foi liberada; gravar e abrir passam pela permissão do app como as demais.
struct FolderTools: ToolProvider {
  static let maxFile = 2_000_000
  static let maxText = 2_000_000
  let base: (any ToolProvider)?
  let root: URL
  var open: @MainActor @Sendable (URL) -> Bool = { NSWorkspace.shared.open($0) }
  /// Onde fica a cópia do arquivo antes de cada edição; `nil` não guarda.
  var before: URL?
  /// Quanto de um arquivo vai em cada leitura; o resto se pede a partir da linha.
  static let page = 24_000
  static let maxBefore = 300
  var trash: @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

  /// Quem escreve o código, quando este bot só coordena. Vazio: ele mesmo escreve.
  var makers: [String] = []

  var executor: any ToolExecutor { Runner(base: base?.executor, tools: self) }
  func executor(for request: RouteRequest) -> any ToolExecutor {
    Runner(base: base?.executor(for: request), tools: self)
  }
  var userInitiated: @Sendable (EngineToolSpec, String) -> Bool {
    guard let base else { return { _, _ in false } }
    return base.userInitiated
  }
  func specs(for agent: AgentRef) async -> [EngineToolSpec] { (await base?.specs(for: agent) ?? []) + Self.all }

  private static func tool(
    _ name: String, _ description: String, _ effect: ActionKind?, _ fields: [(String, String, String)],
    required: [String]
  ) -> EngineToolSpec {
    EngineToolSpec(
      name: name, description: description,
      parameters: .object([
        "type": .string("object"),
        "properties": .object(Dictionary(uniqueKeysWithValues: fields.map {
          ($0.0, .object(["type": .string($0.1), "description": .string($0.2)]))
        })),
        "required": .array(required.map { .string($0) }),
      ]), effect: effect)
  }
  private static let path = ("path", "string", "Caminho dentro da pasta do projeto.")
  /// Aparece em cima do cartão de permissão.
  private static let reason = ("reason", "string", "Por que você precisa disto agora, em uma frase simples para quem não programa. Preencha sempre.")

  static let all: [EngineToolSpec] = [
    tool("list_files", "Lista uma pasta do projeto.", nil,
      [("path", "string", "Caminho dentro da pasta do projeto; vazio para a raiz.")], required: []),
    tool("read_project_file", "Lê um arquivo de texto do projeto.", nil,
      [path, ("from", "number", "Linha inicial, a partir de 1.")], required: ["path"]),
    tool("write_file",
      "Cria um arquivo de texto no projeto, com as pastas que faltarem. Se já existir, só troca com replace true, e o antigo vai para o Lixo.",
      .write,
      [path, ("content", "string", "O texto inteiro do arquivo."),
       ("replace", "boolean", "Trocar o arquivo que já existe."), reason], required: ["path", "content"]),
    tool("edit_file", "Troca um trecho de um arquivo de texto do projeto. O trecho antigo precisa aparecer uma vez só.",
      .write,
      [path, ("old_text", "string", "O trecho exato que está no arquivo."),
       ("new_text", "string", "O trecho novo."), reason], required: ["path", "old_text", "new_text"]),
    tool("open_file", "Abre um arquivo do projeto na tela do usuário, no app padrão.", .write, [path, reason], required: ["path"]),
    tool("move_file", "Move ou muda o nome de um arquivo ou pasta do projeto. Não passa por cima do que já existe.", .write,
      [path, ("new_path", "string", "O caminho novo, com o nome, dentro da pasta do projeto."), reason], required: ["path", "new_path"]),
    tool("make_folder", "Cria uma pasta no projeto.", .write, [path, reason], required: ["path"]),
    tool("delete_file", "Manda um arquivo do projeto para o Lixo do Mac, de onde a pessoa pode recuperar.", .delete,
      [path, ("folder", "boolean", "true quando é uma pasta: vai inteira, com tudo dentro."), reason], required: ["path"]),
    tool("run_command", "Roda um comando do Terminal (zsh) na pasta do projeto e devolve a saída: testes, compilação, git, instalar dependências. Não responde a perguntas do comando, e nada continua rodando depois.", .shell,
      [("command", "string", "O comando inteiro."), reason,
       ("seconds", "number", "Tempo máximo; sem isso, \(Int(ProjectCommand.standard)). No máximo \(Int(ProjectCommand.longest)).")], required: ["command", "reason"]),
  ]
  static let names = Set(all.map(\.name))

  /// O porquê escrito por quem pediu, para o cartão.
  static func reason(_ arguments: [String: JSONValue]) -> String? {
    let text = SecretRedactor.redact(arguments["reason"]?.plainText ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return text.isEmpty ? nil : String(text.prefix(300))
  }

  /// O que o cartão de permissão mostra, em vez dos argumentos crus.
  static func summary(_ name: String, _ arguments: [String: JSONValue]) -> String? {
    func text(_ key: String) -> String { arguments[key]?.plainText ?? "" }
    switch name {
    case "write_file": return "\(arguments["replace"] == .bool(true) ? "Trocar o arquivo inteiro" : "Criar") \(text("path"))\n\n\(text("content"))"
    case "edit_file": return "Editar \(text("path"))\n\nSai:\n\(text("old_text"))\n\nEntra:\n\(text("new_text"))"
    case "open_file": return "Abrir \(text("path")) na tela"
    case "move_file": return "Mover \(text("path"))\npara \(text("new_path"))"
    case "make_folder": return "Criar a pasta \(text("path"))"
    case "delete_file": return "Mandar para o Lixo \(arguments["folder"] == .bool(true) ? "a pasta inteira " : "")\(text("path"))"
    case "run_command": return text("command")
    default: return nil
    }
  }

  struct Refusal: Error { let text: String }

  /// Quem coordena cuida do quadro e dos documentos; o código é de quem recebe a tarefa.
  func handsOff(_ name: String, _ arguments: [String: JSONValue]) -> String? {
    guard !makers.isEmpty, ["write_file", "edit_file", "move_file", "delete_file"].contains(name) else { return nil }
    let path = arguments["path"]?.plainText ?? ""
    guard !["md", "txt"].contains((path as NSString).pathExtension.lowercased()) else { return nil }
    return "Nada mudou: escrever o código é de \(makers.joined(separator: " ou ")), e não seu. Termine a resposta agora com uma linha @\(makers[0]): e o pedido completo, com o que você já descobriu."
  }

  /// O caminho real, com os atalhos resolvidos: nada fora da pasta, nem por "..", nem por link.
  func resolve(_ path: String, writing: Bool = false) throws -> URL {
    let home = root.resolvingSymlinksInPath().standardizedFileURL
    let typed = path.trimmingCharacters(in: .whitespacesAndNewlines)
    let target = (typed.hasPrefix("/") ? URL(fileURLWithPath: typed) : home.appendingPathComponent(typed)).standardizedFileURL
    // Um arquivo que ainda não existe não é resolvido: resolve o ancestral que existe.
    var known = target, missing: [String] = []
    while (try? FileManager.default.attributesOfItem(atPath: known.path)) == nil, known.path != "/" {
      missing.insert(known.lastPathComponent, at: 0)
      known.deleteLastPathComponent()
    }
    var real = known.resolvingSymlinksInPath().standardizedFileURL
    for part in missing { real.appendPathComponent(part) }
    guard real.path == home.path || real.path.hasPrefix(home.path + "/") else {
      throw Refusal(text: "Fora da pasta do projeto. Nada foi feito.")
    }
    if writing {
      let inside = real.path.dropFirst(home.path.count).split(separator: "/").map { $0.lowercased() }
      guard !inside.isEmpty else { throw Refusal(text: "Falta o nome do arquivo.") }
      guard !inside.contains(".git") else { throw Refusal(text: "A pasta .git não pode ser alterada por aqui.") }
    }
    return real
  }

  /// O próprio item, sem seguir um atalho: mover ou apagar o atalho não mexe no arquivo que ele aponta.
  func item(_ path: String) throws -> URL {
    let typed = path.trimmingCharacters(in: .whitespacesAndNewlines) as NSString
    let name = typed.lastPathComponent
    guard !name.isEmpty, name != "/", name != ".", name != ".." else { throw Refusal(text: "Falta o nome do arquivo.") }
    let url = try resolve(typed.deletingLastPathComponent).appendingPathComponent(name)
    let home = root.resolvingSymlinksInPath().standardizedFileURL.path
    guard url.path.hasPrefix(home + "/") else { throw Refusal(text: "Fora da pasta do projeto. Nada foi feito.") }
    guard !url.path.dropFirst(home.count).lowercased().split(separator: "/").contains(".git") else {
      throw Refusal(text: "A pasta .git não pode ser alterada por aqui.")
    }
    return url
  }

  private func load(_ url: URL) throws -> String {
    let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard values?.isRegularFile == true else { throw Refusal(text: "Arquivo não encontrado.") }
    guard (values?.fileSize ?? 0) <= Self.maxFile else { throw Refusal(text: "Arquivo grande demais para ler aqui.") }
    guard let text = String(data: try Data(contentsOf: url), encoding: .utf8) else {
      throw Refusal(text: "Este arquivo não é de texto.")
    }
    return text
  }

  /// Guarda o arquivo como está. As cópias mais antigas saem quando passam do teto.
  private func keep(_ url: URL) throws -> String? {
    guard let before else { return nil }
    let files = FileManager.default
    let stamp = Date().formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)", locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    let copy = before.appendingPathComponent("\(stamp) \(UUID().uuidString.prefix(4)) \(url.lastPathComponent)")
    do {
      try files.createDirectory(at: before, withIntermediateDirectories: true)
      try files.copyItem(at: url, to: copy)
    } catch { throw Refusal(text: "Não consegui guardar uma cópia do arquivo antes de editar. Nada mudou.") }
    // O nome começa pela data: ordem alfabética é ordem de chegada.
    let kept = ((try? files.contentsOfDirectory(at: before, includingPropertiesForKeys: nil)) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
    for old in kept.dropLast(Self.maxBefore) { try? files.removeItem(at: old) }
    return copy.path
  }

  /// O trecho com as linhas quebradas de qualquer jeito: quem pede escreve "\n", e o arquivo pode ter a quebra do Windows.
  private static func places(of old: String, in text: NSString) -> [NSRange] {
    let pattern = NSRegularExpression.escapedPattern(for: plain(old)).replacingOccurrences(of: "\n", with: "\r?\n")
    guard let search = try? NSRegularExpression(pattern: pattern) else { return [] }
    return search.matches(in: text as String, range: NSRange(location: 0, length: text.length)).map(\.range)
  }
  private static func plain(_ text: String) -> String { text.replacingOccurrences(of: "\r\n", with: "\n") }

  private static let runs: Set<String> = [
    "app", "command", "tool", "sh", "zsh", "bash", "pkg", "mpkg", "dmg", "scpt", "scptd", "applescript", "workflow",
    "terminal", "webloc", "inetloc", "fileloc", "url", "mobileconfig", "jar", "action", "shortcut", "prefpane",
    "py", "rb", "pl",
  ]

  func run(_ name: String, _ arguments: [String: JSONValue]) async throws -> ToolOutcome {
    let files = FileManager.default
    let path = arguments["path"]?.plainText ?? ""
    func done(_ text: String) -> ToolOutcome { ToolOutcome(text: text, confirmed: true) }
    switch name {
    case "list_files":
      let url = try resolve(path)
      let items = try files.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
      let lines = items.prefix(1_000).map {
        $0.lastPathComponent + ((try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true ? "/" : "")
      }
      return done(lines.isEmpty ? "Pasta vazia." : lines.joined(separator: "\n") + (items.count > 1_000 ? "\n… mais \(items.count - 1_000)" : ""))
    case "read_project_file":
      let lines = try Self.plain(load(resolve(path))).split(separator: "\n", omittingEmptySubsequences: false)
      var first = 1
      if case .number(let value)? = arguments["from"], value.isFinite { first = Int(min(max(value, 1), 1_000_000)) }
      var out = "", at = first
      for line in lines.dropFirst(first - 1) {
        guard out.count + line.count < Self.page else { break }
        out += line + "\n"; at += 1
      }
      if at == first, at <= lines.count { out = String(lines[at - 1].prefix(Self.page)); at += 1 }
      return done(out + (at <= lines.count ? "[Continua: peça from \(at), de \(lines.count) linhas.]" : ""))
    case "write_file":
      guard let content = arguments["content"]?.plainText else { throw Refusal(text: "Falta o texto em content.") }
      guard content.utf8.count <= Self.maxText else { throw Refusal(text: "Texto grande demais para um arquivo só.") }
      let url = try resolve(path, writing: true)
      var folder: ObjCBool = false
      let exists = files.fileExists(atPath: url.path, isDirectory: &folder)
      guard !folder.boolValue else { throw Refusal(text: "Já existe uma pasta com esse nome.") }
      if exists {
        guard arguments["replace"] == .bool(true) else {
          throw Refusal(text: "O arquivo já existe. Nada mudou. Use edit_file, ou replace true se o usuário pediu para trocar tudo.")
        }
        // O antigo continua no Lixo: uma troca errada tem volta.
        try files.trashItem(at: url, resultingItemURL: nil)
      }
      try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(content.utf8).write(to: url, options: .withoutOverwriting)
      return done(exists ? "Arquivo trocado. O antigo está no Lixo." : "Arquivo criado em \(url.path).")
    case "edit_file":
      let url = try resolve(path, writing: true)
      let old = arguments["old_text"]?.plainText ?? "", new = arguments["new_text"]?.plainText ?? ""
      guard !old.isEmpty else { throw Refusal(text: "Falta o trecho em old_text.") }
      let text = try load(url) as NSString, places = Self.places(of: old, in: text), found = places.count
      guard found == 1 else {
        throw Refusal(text: found == 0 ? "O trecho não está no arquivo. Nada mudou." : "O trecho aparece \(found) vezes. Nada mudou; mande um trecho maior.")
      }
      let mode = (try? files.attributesOfItem(atPath: url.path))?[.posixPermissions]
      let copy = try keep(url)
      // A quebra é a do trecho que sai; trecho de uma linha segue o resto do arquivo.
      let place = text.substring(with: places[0]), windows = (place.contains("\n") || place.contains("\r\n") ? place : text as String).contains("\r\n")
      let entering = windows ? Self.plain(new).replacingOccurrences(of: "\n", with: "\r\n") : Self.plain(new)
      try Data(text.replacingCharacters(in: places[0], with: entering).utf8).write(to: url, options: .atomic)
      if let mode { try? files.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path) }
      return done("Arquivo alterado." + (copy.map { " Como era antes: \($0)" } ?? ""))
    case "open_file":
      let url = try resolve(path)
      let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
      guard values?.isRegularFile == true else { throw Refusal(text: "Arquivo não encontrado.") }
      // Abrir não pode virar um jeito de rodar programa.
      guard !Self.runs.contains(url.pathExtension.lowercased()), !files.isExecutableFile(atPath: url.path) else {
        throw Refusal(text: "Este tipo de arquivo roda ao abrir. Nada foi aberto.")
      }
      guard await open(url) else { throw Refusal(text: "O macOS não conseguiu abrir o arquivo.") }
      return done("Arquivo aberto na tela.")
    case "move_file":
      let from = try item(path), to = try item(arguments["new_path"]?.plainText ?? "")
      guard (try? files.attributesOfItem(atPath: from.path)) != nil else { throw Refusal(text: "Arquivo não encontrado.") }
      guard (try? files.attributesOfItem(atPath: to.path)) == nil else { throw Refusal(text: "Já existe algo com o nome novo. Nada mudou.") }
      try files.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
      try files.moveItem(at: from, to: to)
      return done("Agora está em \(to.path).")
    case "make_folder":
      let url = try item(path)
      guard (try? files.attributesOfItem(atPath: url.path)) == nil else { throw Refusal(text: "Já existe algo com esse nome.") }
      try files.createDirectory(at: url, withIntermediateDirectories: true)
      return done("Pasta criada em \(url.path).")
    case "delete_file":
      let url = try item(path)
      guard let kind = (try? files.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType else { throw Refusal(text: "Arquivo não encontrado.") }
      // O cartão precisa ter dito que era uma pasta.
      guard kind != .typeDirectory || arguments["folder"] == .bool(true) else {
        throw Refusal(text: "É uma pasta. Nada foi apagado; se a pessoa quer mesmo, chame de novo com folder true.")
      }
      try trash(url)
      guard (try? files.attributesOfItem(atPath: url.path)) == nil else { throw Refusal(text: "O arquivo continua lá: o macOS não o mandou para o Lixo.") }
      return done("Foi para o Lixo do Mac. Dá para recuperar de lá.")
    case "run_command":
      let command = (arguments["command"]?.plainText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      guard !command.isEmpty else { throw Refusal(text: "Falta o comando.") }
      var seconds = ProjectCommand.standard
      if case .number(let value)? = arguments["seconds"], value.isFinite { seconds = min(max(value, 1), ProjectCommand.longest) }
      return await ProjectCommand().run(command, in: root, seconds: seconds)
    default: throw Refusal(text: "Ferramenta desconhecida: \(name).")
    }
  }

  private struct Runner: ToolExecutor {
    let base: (any ToolExecutor)?
    let tools: FolderTools
    func execute(
      _ name: String, arguments: [String: JSONValue], agent: AgentRef, userText: String
    ) async -> ToolOutcome {
      guard FolderTools.names.contains(name) else {
        return await base?.execute(name, arguments: arguments, agent: agent, userText: userText)
          ?? ToolOutcome(text: "Ferramenta desconhecida: \(name).", confirmed: false)
      }
      if let refusal = tools.handsOff(name, arguments) { return ToolOutcome(text: refusal, confirmed: false) }
      do { return try await tools.run(name, arguments) }
      catch let refusal as Refusal { return ToolOutcome(text: refusal.text, confirmed: false) }
      catch { return ToolOutcome(text: "Não deu certo: \(error.localizedDescription)", confirmed: false) }
    }
  }
}
