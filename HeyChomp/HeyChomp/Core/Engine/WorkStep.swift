import Foundation

/// Um passo que o bot deu de verdade: a ferramenta que ele chamou, em palavras simples. Vem do aviso de quem executou,
/// nunca de um texto do modelo dizendo que fez. Vive só enquanto ele trabalha: não vai para o disco nem para o iCloud.
struct WorkStep: Codable, Sendable, Equatable, Identifiable {
  enum Kind: String, Codable, Sendable { case read, list, search, web, lookup, write, edit, move, trash, folder, open, tests, build, git, command, action }
  enum State: String, Codable, Sendable { case going, done, failed }
  /// A cena de cada passo: conferir, mudar ou rodar.
  enum Act: Sendable { case checking, changing, running }

  var id: String
  var kind: Kind
  /// Arquivos em que mexeu, ou o comando. Sempre sem segredos.
  var targets: [String] = []
  /// O motivo que o próprio bot escreveu para o cartão de permissão.
  var note = ""
  var state = State.going
  var times = 1

  var act: Act {
    switch kind {
    case .read, .list, .search, .web, .lookup: .checking
    case .write, .edit, .move, .trash, .folder, .open: .changing
    case .tests, .build, .git, .command, .action: .running
    }
  }

  /// Uma ferramenta do app. As que já aparecem na conversa (fala, chamada de colega) não viram passo.
  init?(tool: String, arguments: [String: JSONValue], id: String) {
    func text(_ key: String) -> String { arguments[key]?.plainText ?? "" }
    let path = Self.file(text("path"))
    self.init(id: id, kind: .action)
    switch tool {
    case "team_message", "work_note", "ask_agent", "draw": return nil
    case "read_project_file", "read_file": kind = .read; targets = [path.isEmpty ? Self.file(text("name")) : path]
    case "list_files": kind = .list; targets = [path]
    case "write_file": kind = .write; targets = [path]
    case "edit_file": kind = .edit; targets = [path]
    case "move_file": kind = .move; targets = [path]
    case "delete_file": kind = .trash; targets = [path]
    case "make_folder": kind = .folder; targets = [path]
    case "open_file": kind = .open; targets = [path]
    case "run_command": (kind, targets) = Self.command(text("command")); note = FolderTools.reason(arguments) ?? ""
    default: if WorkGesture(tool: tool, agent: nil) == .researching { kind = .lookup }
    }
    targets.removeAll(where: \.isEmpty)
  }
  init(id: String, kind: Kind, targets: [String] = [], state: State = .going) {
    self.id = id; self.kind = kind; self.targets = targets.filter { !$0.isEmpty }; self.state = state
  }

  /// Ferramentas que o Claude Code usa sozinho. As do app chegam por quem as executa.
  static func claude(_ block: AgentJSON) -> WorkStep? {
    guard let id = block["id"].string, let name = block["name"].string else { return nil }
    let input = block["input"]
    switch name {
    case "Read": return .init(id: id, kind: .read, targets: [file(input["file_path"].string ?? "")])
    case "Glob", "Grep": return .init(id: id, kind: .search, targets: [clean(input["pattern"].string ?? "")])
    case "WebSearch": return .init(id: id, kind: .web, targets: [clean(input["query"].string ?? "")])
    default: return nil
    }
  }
  /// O que o Codex faz por conta própria. `nil` para o que não é passo e para as ferramentas do app.
  static func codex(_ item: AgentJSON, done: Bool) -> WorkStep? {
    guard let id = item["id"].string, let type = item["type"].string else { return nil }
    let failed = done && ["failed", "declined"].contains(item["status"].string ?? "")
    var step: WorkStep
    switch type {
    case "commandExecution":
      let action = item["commandActions"].array.first
      switch action?["type"].string {
      case "read": step = .init(id: id, kind: .read, targets: item["commandActions"].array.compactMap { $0["name"].string.map(file) })
      case "listFiles": step = .init(id: id, kind: .list, targets: [file(action?["path"].string ?? "")])
      case "search": step = .init(id: id, kind: .search, targets: [clean(action?["query"].string ?? "")])
      default:
        guard let command = action?["command"].string ?? item["command"].string else { return nil }
        let (kind, targets) = Self.command(command)
        step = .init(id: id, kind: kind, targets: targets)
      }
    case "fileChange": step = .init(id: id, kind: .edit, targets: item["changes"].array.compactMap { $0["path"].string.map(file) })
    case "webSearch": step = .init(id: id, kind: .web, targets: [clean(item["query"].string ?? "")])
    default: return nil
    }
    // Uma busca que não acha nada sai com código de erro, e isso não é falha.
    step.state = !done ? .going : failed && step.act != .checking ? .failed : .done
    return step
  }

  static func file(_ path: String) -> String { clean((path as NSString).lastPathComponent, 80) }

  /// O tipo do comando e como ele aparece na tela: a primeira linha, curta e sem segredos.
  static func command(_ raw: String) -> (Kind, [String]) {
    var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    // Entrar na pasta e preparar variáveis não é o que ele foi fazer.
    while let lead = text.range(of: #"^(cd\s+("[^"]*"|'[^']*'|\S+)\s*(&&|;|\n)\s*|(export\s+)?[A-Za-z_][A-Za-z0-9_]*=("[^"]*"|'[^']*'|[^\s;&|"']*)\s*(&&|;)?\s+)"#, options: .regularExpression) {
      text.removeSubrange(lead)
    }
    func has(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
    let tests = has(#"(^|[\s;&|])(xcodebuild\s[^;|&]*\btest(-without-building)?\b|swift test|pytest|python3? -m (pytest|unittest)|(npm|pnpm|yarn|bun)( run)? test|cargo test|go test|npx (vitest|jest)|vitest|jest)\b"#)
    let build = has(#"(^|[\s;&|])(xcodebuild\s[^;|&]*\b(build|archive|build-for-testing)\b|swift build|(npm|pnpm|yarn|bun) run build|cargo build|npx tsc|tsc|make)\b"#)
    let kind: Kind = tests ? .tests : build ? .build : has(#"^git\s"#) ? .git : .command
    if kind == .git { text = text.split(separator: " ").dropFirst().first { !$0.hasPrefix("-") }.map(String.init) ?? "" }
    return (kind, tests || build ? [] : [clean(text)])
  }

  private static let secrets = [
    #"(?i)((?<![A-Z0-9_-])[A-Z0-9_-]*(token|secret|passw(or)?d|senha|api[ _-]?key|credential)[A-Z0-9_-]*["'`*]*\s*[=:][\s*]*|--?(token|secret|passw(or)?d|senha|api-?key)\s+)(\[segredo removido\]\S*|"[^"]*"|'[^']*'|`[^`]*`|\S+)"#,
    #"(?i)(authorization:\s*)[^"'\n]+"#, #"(://)[^/\s:@]+:[^@\s]+(?=@)"#,
  ].compactMap { try? NSRegularExpression(pattern: $0) }
  /// O texto inteiro sem segredos. Vem sempre antes de cortar: um segredo pela metade não seria mais reconhecido.
  static func hide(_ text: String) -> String {
    var text = SecretRedactor.redact(text)
    for regex in secrets { text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1[segredo removido]") }
    return text
  }
  static func clean(_ text: String, _ most: Int = 60) -> String {
    let line = hide(text).split(whereSeparator: \.isNewline).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
    return line.count > most ? line.prefix(most).trimmingCharacters(in: .whitespaces) + "…" : line
  }

  /// "Lendo X" enquanto faz, "Leu X" depois.
  func title(_ en: Bool) -> String {
    let going = state == .going, one = targets.count == 1 ? targets[0] : "", n = max(targets.count, 1)
    func say(_ ptNow: String, _ pt: String, _ enNow: String, _ enDone: String, _ rest: String = "") -> String {
      let verb = en ? (going ? enNow : enDone) : (going ? ptNow : pt)
      return rest.isEmpty ? verb : verb + " " + rest
    }
    let files = !one.isEmpty ? one : n > 1 ? "\(n) " + (en ? "files" : "arquivos") : en ? "a file" : "um arquivo"
    let again = times > 1 && !one.isEmpty ? (en ? ", \(times) times" : ", \(times) vezes") : ""
    let broke = state == .failed
    switch kind {
    case .read: return say("Lendo", "Leu", "Reading", "Read", files)
    case .list: return say("Olhando", "Olhou", "Looking at", "Looked at", n > 1 ? (en ? "\(n) folders" : "\(n) pastas") : one.isEmpty ? (en ? "the project folder" : "a pasta do projeto") : (en ? "the folder " : "a pasta ") + one)
    case .search: return times > 1 ? say("Procurando", "Procurou", "Searching", "Searched", (en ? "\(times) times in the project" : "\(times) vezes no projeto")) : say("Procurando", "Procurou", "Searching for", "Searched for", one.isEmpty ? (en ? "files in the project" : "arquivos no projeto") : one)
    case .web: return times > 1 ? say("Pesquisando", "Pesquisou", "Searching", "Searched", (en ? "the web \(times) times" : "\(times) vezes na internet")) : say("Pesquisando na internet", "Pesquisou na internet", "Searching the web", "Searched the web") + (one.isEmpty ? "" : ": " + one)
    case .lookup: return say("Consultando", "Consultou", "Looking up", "Looked up", en ? "information" : "informações")
    case .write: return broke ? (en ? "Could not create " : "Não conseguiu criar ") + files : say("Criando", "Criou", "Creating", "Created", files) + again
    case .edit: return broke ? (en ? "Could not change " : "Não conseguiu mudar ") + files : say("Mudando", "Mudou", "Changing", "Changed", files) + again
    case .move: return broke ? (en ? "Could not move " : "Não conseguiu mover ") + files : say("Movendo", "Moveu", "Moving", "Moved", files)
    case .trash: return broke ? (en ? "Could not delete " : "Não conseguiu apagar ") + files : say("Mandando para o Lixo:", "Mandou para o Lixo:", "Moving to the Trash:", "Moved to the Trash:", files)
    case .folder: return say("Criando a pasta", "Criou a pasta", "Creating the folder", "Created the folder", one)
    case .open: return say("Abrindo", "Abriu", "Opening", "Opened", files)
    case .tests: return broke ? (en ? "The tests ended with an error" : "Os testes terminaram com erro") : say("Rodando os testes", "Rodou os testes", "Running the tests", "Ran the tests")
    case .build: return broke ? (en ? "The build ended with an error" : "A compilação terminou com erro") : say("Compilando o projeto", "Compilou o projeto", "Building the project", "Built the project")
    case .git: return say("Usando o Git", "Usou o Git", "Using Git", "Used Git") + (one.isEmpty ? "" : ": " + one) + (broke ? (en ? ", with an error" : ", com erro") : "")
    case .command: return say("Rodando", "Rodou", "Running", "Ran", one.isEmpty ? (en ? "a command" : "um comando") : one) + (broke ? (en ? ", with an error" : ", com erro") : "")
    case .action: return broke ? (en ? "An action did not work" : "Uma ação não deu certo") : say("Executando", "Executou", "Doing", "Did", en ? "an action" : "uma ação")
    }
  }

  /// Leituras seguidas viram uma linha só, e o mesmo arquivo mudado várias vezes também.
  func joins(_ next: WorkStep) -> WorkStep? {
    guard kind == next.kind, state == .done, next.state == .done, act == .checking || (kind == .edit && targets == next.targets) else { return nil }
    var one = self
    one.targets += next.targets.filter { !targets.contains($0) }; one.times += next.times
    return one
  }
}
