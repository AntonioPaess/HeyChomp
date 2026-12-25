import AppKit

/// As ferramentas de arquivo de um projeto, presas à pasta que a pessoa escolheu. Só existem no
/// turno em que a pasta foi liberada; gravar e abrir passam pela permissão do app como as demais.
struct FolderTools: ToolProvider {
  static let maxFile = 2_000_000
  static let maxText = 200_000
  let base: (any ToolProvider)?
  let root: URL
  var open: @MainActor @Sendable (URL) -> Bool = { NSWorkspace.shared.open($0) }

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

  static let all: [EngineToolSpec] = [
    tool("list_files", "Lista uma pasta do projeto.", nil,
      [("path", "string", "Caminho dentro da pasta do projeto; vazio para a raiz.")], required: []),
    tool("read_project_file", "Lê um arquivo de texto do projeto.", nil,
      [path, ("from", "number", "Linha inicial, a partir de 1.")], required: ["path"]),
    tool("write_file",
      "Cria um arquivo de texto no projeto, com as pastas que faltarem. Se já existir, só troca com replace true, e o antigo vai para o Lixo.",
      .write,
      [path, ("content", "string", "O texto inteiro do arquivo."),
       ("replace", "boolean", "Trocar o arquivo que já existe.")], required: ["path", "content"]),
    tool("edit_file", "Troca um trecho de um arquivo de texto do projeto. O trecho antigo precisa aparecer uma vez só.",
      .write,
      [path, ("old_text", "string", "O trecho exato que está no arquivo."),
       ("new_text", "string", "O trecho novo.")], required: ["path", "old_text", "new_text"]),
    tool("open_file", "Abre um arquivo do projeto na tela do usuário, no app padrão.", .write, [path], required: ["path"]),
  ]
  static let names = Set(all.map(\.name))

  /// O que o cartão de permissão mostra, em vez dos argumentos crus.
  static func summary(_ name: String, _ arguments: [String: JSONValue]) -> String? {
    func text(_ key: String) -> String { arguments[key]?.plainText ?? "" }
    switch name {
    case "write_file": return "\(arguments["replace"] == .bool(true) ? "Trocar o arquivo inteiro" : "Criar") \(text("path"))\n\n\(text("content"))"
    case "edit_file": return "Editar \(text("path"))\n\nSai:\n\(text("old_text"))\n\nEntra:\n\(text("new_text"))"
    case "open_file": return "Abrir \(text("path")) na tela"
    default: return nil
    }
  }

  struct Refusal: Error { let text: String }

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

  private func load(_ url: URL) throws -> String {
    let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard values?.isRegularFile == true else { throw Refusal(text: "Arquivo não encontrado.") }
    guard (values?.fileSize ?? 0) <= Self.maxFile else { throw Refusal(text: "Arquivo grande demais para ler aqui.") }
    guard let text = String(data: try Data(contentsOf: url), encoding: .utf8) else {
      throw Refusal(text: "Este arquivo não é de texto.")
    }
    return text
  }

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
      let lines = items.prefix(200).map {
        $0.lastPathComponent + ((try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true ? "/" : "")
      }
      return done(lines.isEmpty ? "Pasta vazia." : lines.joined(separator: "\n") + (items.count > 200 ? "\n… mais \(items.count - 200)" : ""))
    case "read_project_file":
      let lines = try load(resolve(path)).split(separator: "\n", omittingEmptySubsequences: false)
      var first = 1
      if case .number(let value)? = arguments["from"], value.isFinite { first = Int(min(max(value, 1), 1_000_000)) }
      var out = "", at = first
      for line in lines.dropFirst(first - 1) {
        guard out.count + line.count < 4_500 else { break }
        out += line + "\n"; at += 1
      }
      if at == first, at <= lines.count { out = String(lines[at - 1].prefix(4_500)); at += 1 }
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
      let text = try load(url), found = text.components(separatedBy: old).count - 1
      guard found == 1 else {
        throw Refusal(text: found == 0 ? "O trecho não está no arquivo. Nada mudou." : "O trecho aparece \(found) vezes. Nada mudou; mande um trecho maior.")
      }
      let mode = (try? files.attributesOfItem(atPath: url.path))?[.posixPermissions]
      try Data(text.replacingOccurrences(of: old, with: new).utf8).write(to: url, options: .atomic)
      if let mode { try? files.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path) }
      return done("Arquivo alterado.")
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
      do { return try await tools.run(name, arguments) }
      catch let refusal as Refusal { return ToolOutcome(text: refusal.text, confirmed: false) }
      catch { return ToolOutcome(text: "Não deu certo: \(error.localizedDescription)", confirmed: false) }
    }
  }
}
