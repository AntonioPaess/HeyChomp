import Foundation

/// Em "Liberado", comando de trabalho roda sem perguntar. Aqui fica a lista do que ainda pergunta: o que
/// apaga sem volta, publica, envia para fora, gasta, mexe em conta ou manda no Mac inteiro.
/// Olha o comando que vai rodar, e não palavras soltas: `grep push` não é `git push`. Não é uma cerca
/// perfeita: um script do próprio projeto pode fazer qualquer uma dessas coisas sem aparecer aqui.
enum CommandGuard {
  static func asks(_ command: String) -> Bool {
    let text = command.trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty || asks(text, depth: 0)
  }

  private static func asks(_ text: String, depth: Int) -> Bool {
    // Fundo demais para entender: pergunta.
    guard depth < 5 else { return true }
    let (parts, inner) = split(text)
    if inner.contains(where: { asks($0, depth: depth + 1) }) { return true }
    return parts.contains { risky($0.words, piped: $0.piped, depth: depth) }
  }

  private static let always: Set<String> = [
    "sudo", "su", "doas", "dd", "mkfs", "launchctl", "shutdown", "reboot", "halt", "security", "srm", "shred", "killall", "pkill",
    "osascript", "nc", "ncat", "telnet", "ftp", "sftp", "ssh", "scp", "mail", "sendmail", "fastlane", "twine", "tccutil", "systemsetup",
    "networksetup", "spctl", "csrutil", "dscl", "passwd", "chown", "stripe", "paypal", "op", "aws", "gcloud", "az", "terraform", "kubectl",
    "vercel", "netlify", "firebase", "heroku", "fly", "wrangler",
  ]
  private static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh"]
  /// O comando de verdade vem depois destes.
  private static let wrappers: Set<String> = ["env", "nohup", "time", "command", "exec", "nice", "caffeinate", "builtin", "noglob", "then", "do", "else", "if", "while", "until", "!"]
  private static let sharedBranches: Set<String> = ["main", "master", "production", "release", "develop", "staging", "trunk"]

  private static func risky(_ given: [String], piped: Bool, depth: Int) -> Bool {
    var words = given[...]
    while let first = words.first {
      let isValue = first.range(of: "^[A-Za-z_][A-Za-z0-9_]*=", options: .regularExpression) != nil
      guard isValue || wrappers.contains(first) else { break }
      words = words.dropFirst()
      if first == "env" || first == "nice" || first == "caffeinate" { while words.first?.hasPrefix("-") == true { words = words.dropFirst() } }
    }
    guard let head = words.first.map({ ($0 as NSString).lastPathComponent }) else { return false }
    let rest = Array(words.dropFirst()), plain = rest.filter { !$0.hasPrefix("-") }, verb = plain.first ?? "", next = plain.dropFirst().first ?? ""
    func has(_ flags: String...) -> Bool { rest.contains { word in flags.contains { word == $0 || word.hasPrefix($0 + "=") } } }
    /// `-rf` contém o `f`.
    func short(_ letter: Character) -> Bool { rest.contains { $0.hasPrefix("-") && !$0.hasPrefix("--") && $0.contains(letter) } }

    if always.contains(head) || head.hasPrefix("mkfs") { return true }
    switch head {
    case let shell where shells.contains(shell):
      if let at = rest.firstIndex(where: { $0.hasPrefix("-") && !$0.hasPrefix("--") && $0.contains("c") }) { return rest.dropFirst(at + 1).first.map { asks($0, depth: depth + 1) } ?? true }
      // `curl … | sh` roda o que veio da internet.
      return piped && plain.isEmpty
    case "eval": return asks(rest.joined(separator: " "), depth: depth + 1)
    case "xargs":
      var tail = rest[...]
      while let word = tail.first, word.hasPrefix("-") { tail = tail.dropFirst(["-I", "-n", "-P", "-L", "-s", "-J", "-R", "-E"].contains(word) ? 2 : 1) }
      // O que chega pelo cano não aparece no comando: apagar assim sempre pergunta.
      return tail.first == "rm" || risky(Array(tail), piped: false, depth: depth)
    case "rm", "rmdir", "unlink": return !plain.allSatisfy(isDisposable)
    case "find":
      if has("-delete") { return !plain.prefix(1).allSatisfy(isDisposable) || plain.isEmpty }
      return rest.firstIndex { $0 == "-exec" || $0 == "-execdir" }.map { at in rest.dropFirst(at + 1).first == "rm" || risky(Array(rest.dropFirst(at + 1)), piped: false, depth: depth) } ?? false
    case "mv", "cp", "ditto", "rsync", "ln", "tee", "install":
      return plain.contains { $0.hasPrefix("/Applications") || $0.hasPrefix("/Library") || $0.hasPrefix("/System") || $0.hasPrefix("/usr") }
        || (head == "rsync" && plain.contains { $0.range(of: "^[^/]+:", options: .regularExpression) != nil })
    case "diskutil": return !["list", "info"].contains(verb)
    case "pmset": return !has("-g")
    case "defaults": return !["read", "read-type", "domains", "find"].contains(verb)
    case "git": return git(rest)
    case "gh": return github(verb, next, rest)
    case "curl": return curl(rest)
    case "wget": return has("--post-data", "--post-file", "--method", "--body-data", "--body-file")
    case "npm", "yarn", "pnpm", "bun", "cargo", "gem", "pod", "docker", "swift":
      return ["publish", "unpublish", "login", "logout", "adduser", "token", "owner", "push", "yank", "trunk"].contains(verb)
    case "xcrun": return ["altool", "notarytool"].contains(verb) || (verb == "devicectl" && plain.contains { ["install", "uninstall"].contains($0) })
    default: return false
    }
  }

  private static func git(_ all: [String]) -> Bool {
    var rest = all[...]
    while let word = rest.first, word.hasPrefix("-") { rest = rest.dropFirst(["-C", "-c", "--git-dir", "--work-tree"].contains(word) ? 2 : 1) }
    guard let verb = rest.first else { return false }
    let tail = Array(rest.dropFirst()), plain = tail.filter { !$0.hasPrefix("-") }
    func has(_ flags: String...) -> Bool { tail.contains { word in flags.contains { word == $0 || word.hasPrefix($0 + "=") } } }
    switch verb {
    case "push":
      // Só a branch escrita no comando, que não é de todos, sai sem perguntar.
      let refs = plain.dropFirst()
      return refs.isEmpty || has("-f", "--force", "--force-with-lease", "--delete", "-d", "--mirror", "--all", "--tags") || refs.contains { ref in
        let to = String(ref.split(separator: ":", omittingEmptySubsequences: false).last ?? "").replacingOccurrences(of: "refs/heads/", with: "")
        return ref.hasPrefix(":") || ref.hasPrefix("+") || to.isEmpty || to == "HEAD" || to.hasPrefix("refs/") || sharedBranches.contains(to.lowercased())
      }
    case "reset": return has("--hard", "--merge")
    case "clean": return !has("-n", "--dry-run")
    case "restore": return !has("--staged") || has("--worktree")
    case "checkout": return has("--", "-f", "--force") || plain.contains(".")
    case "switch": return has("-f", "--force", "--discard-changes")
    case "branch": return has("-D", "-d", "--delete")
    case "tag": return has("-d", "--delete")
    case "stash": return ["drop", "clear"].contains(plain.first ?? "")
    case "config": return has("--global", "--system")
    case "remote": return ["set-url", "remove", "rm"].contains(plain.first ?? "")
    case "credential", "filter-branch", "send-email": return true
    default: return false
    }
  }

  private static func github(_ area: String, _ verb: String, _ rest: [String]) -> Bool {
    if area == "api" {
      if let at = rest.firstIndex(where: { $0 == "-X" || $0 == "--method" }) { return rest.dropFirst(at + 1).first?.uppercased() != "GET" }
      return rest.contains { ["-f", "-F", "--field", "--raw-field", "--input"].contains($0) || $0.hasPrefix("--method=") || $0.hasPrefix("-X") }
    }
    if area == "auth" { return verb != "status" }
    if area == "pr", ["create", "ready", "checkout"].contains(verb) { return false }
    return !["", "status", "search", "browse"].contains(area) && !["", "list", "view", "status", "diff", "checks", "watch", "download", "clone"].contains(verb)
  }

  private static func curl(_ rest: [String]) -> Bool {
    for (at, word) in rest.enumerated() {
      if word == "-X" || word == "--request" { if !["GET", "HEAD"].contains((rest.dropFirst(at + 1).first ?? "").uppercased()) { return true } }
      else if word.hasPrefix("-X"), !["-XGET", "-XHEAD"].contains(word) { return true }
      else if word.hasPrefix("--data") || word.hasPrefix("--form") || word.hasPrefix("--upload-file") || word.hasPrefix("--json") { return true }
      else if word.hasPrefix("-"), !word.hasPrefix("--"), word.contains(where: { "dFT".contains($0) }), !["-o", "-H", "-A", "-u", "-e"].contains(String(word.prefix(2))) { return true }
    }
    return false
  }

  /// O que um comando refaz sozinho: temporário e saída de compilação.
  private static func isDisposable(_ path: String) -> Bool {
    guard !path.contains("..") else { return false }
    let parts = path.split(separator: "/").map(String.init)
    if path.hasPrefix("/tmp/") || path.hasPrefix("$TMPDIR/") || path.hasPrefix("${TMPDIR}/") { return parts.count > 1 && parts[1] != "*" }
    if path.hasPrefix("/private/tmp/") || path.hasPrefix("/var/folders/") || path.hasPrefix("/private/var/folders/") { return parts.count > 2 && parts[2] != "*" }
    return !path.hasPrefix("/") && !path.hasPrefix("~") && !path.hasPrefix("$")
      && parts.contains { [".build", "build", "DerivedData", "node_modules", ".next", "dist", "__pycache__"].contains($0) }
  }

  private struct Part { var words: [String]; var piped: Bool }

  /// Separa os comandos de uma linha respeitando as aspas. `inner` traz o que está em `$(…)` ou crases dentro de aspas.
  private static func split(_ text: String) -> (parts: [Part], inner: [String]) {
    var parts: [Part] = [], inner: [String] = [], words: [String] = [], word = "", isOpen = false, piped = false
    var quote: Character?
    let all = Array(text)
    var at = 0
    func endWord() { if isOpen { words.append(word); word = ""; isOpen = false } }
    func endPart(pipe: Bool) { endWord(); if !words.isEmpty { parts.append(Part(words: words, piped: piped)) }; words = []; piped = pipe }
    /// O comando de dentro de `$(` ou de uma crase, a partir de `start`.
    func nested(_ start: Int, tick: Bool) -> Int {
      var depth = 1, end = start
      while end < all.count {
        if tick { if all[end] == "`" { break } } else if all[end] == "(" { depth += 1 } else if all[end] == ")" { depth -= 1; if depth == 0 { break } }
        end += 1
      }
      inner.append(String(all[start..<min(end, all.count)]))
      return end + 1
    }
    while at < all.count {
      let mark = all[at], after = at + 1 < all.count ? all[at + 1] : nil
      if quote == "'" { if mark == "'" { quote = nil } else { word.append(mark) }; at += 1; continue }
      if mark == "\\" { if let after, after != "\n" { word.append(after); isOpen = true }; at += 2; continue }
      if mark == "$", after == "(" { isOpen = true; word += "$"; at = nested(at + 2, tick: false); continue }
      if mark == "`" { isOpen = true; word += "$"; at = nested(at + 1, tick: true); continue }
      if quote == "\"" { if mark == "\"" { quote = nil } else { word.append(mark) }; at += 1; continue }
      switch mark {
      case "'", "\"": quote = mark; isOpen = true
      case ";", "\n", "(", ")": endPart(pipe: false)
      case "{" where !isOpen, "}" where !isOpen: endPart(pipe: false)
      case "&":
        // `2>&1` e `&>` são saída, não outro comando.
        if word.hasSuffix(">") || after == ">" { word.append(mark); isOpen = true } else { endPart(pipe: false); if after == "&" { at += 1 } }
      case "|": let isOr = after == "|"; endPart(pipe: !isOr); if isOr { at += 1 }
      case " ", "\t", "\r": endWord()
      case "#" where !isOpen: while at < all.count, all[at] != "\n" { at += 1 }; continue
      default: word.append(mark); isOpen = true
      }
      at += 1
    }
    endPart(pipe: false)
    return (parts, inner)
  }
}
