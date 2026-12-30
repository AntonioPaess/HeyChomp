import Foundation

/// Um comando do Terminal pedido por um bot, na pasta do projeto. O shell é o do usuário,
/// a saída volta inteira até o limite, e nada continua rodando depois que ele termina.
struct ProjectCommand: Sendable {
  static let standard = 600.0
  static let longest = 3_600.0
  static let maxOutput = 24_000
  var process: any EngineProcess = SystemEngineProcess()

  /// O comando vai como argumento, nunca colado no texto do script.
  private static let script = #"exec 2>&1; (eval "$1"); printf '\n%s%d\n' "$2" $?"#

  func run(_ command: String, in folder: URL, seconds: Double) async -> ToolOutcome {
    let mark = "heychomp-\(UUID().uuidString)-"
    let handle: any EngineProcessHandle
    do {
      handle = try process.start(
        executable: "/bin/zsh", arguments: ["-lc", Self.script, "zsh", command, mark],
        environment: ChildEnvironment.build(parent: ProcessInfo.processInfo.environment, allow: []), workingDirectory: folder.path)
    } catch { return ToolOutcome(text: "O comando não começou.", confirmed: false) }
    await handle.closeInput()
    let expired = Flag()
    let clock = Task {
      try? await Task.sleep(for: .seconds(seconds))
      guard !Task.isCancelled else { return }
      expired.raise()
      await handle.terminate()
    }
    var head: [String] = [], tail: [String] = [], dropped = 0, size = 0, code: Int?
    for await line in handle.lines {
      if line.hasPrefix(mark) { code = Int(line.dropFirst(mark.count)); break }
      // O começo mostra o que rodou; o fim, onde deu errado.
      let line = String(line.prefix(1_000))
      if size < Self.maxOutput / 3 { head.append(line); size += line.count + 1; continue }
      tail.append(line)
      while tail.reduce(0, { $0 + $1.count + 1 }) > Self.maxOutput * 2 / 3, tail.count > 1 { tail.removeFirst(); dropped += 1 }
    }
    clock.cancel()
    // Um servidor deixado em segundo plano não fica escondido no Mac do usuário.
    await handle.terminate()
    var output = head.joined(separator: "\n")
    if !tail.isEmpty { output += "\n" + (dropped > 0 ? "[… \(dropped) linhas cortadas …]\n" : "") + tail.joined(separator: "\n") }
    output = output.trimmingCharacters(in: .newlines)
    let end: String
    if expired.isUp { end = "Parado: passou de \(Int(seconds)) segundos. O que já tinha sido feito continua feito." }
    else if let code { end = code == 0 ? "Terminou bem (código 0)." : "Terminou com erro (código \(code))." }
    else { end = "Interrompido antes de terminar. O que já tinha sido feito continua feito." }
    // Rodou, mesmo com erro: conta como feito, para não repetir sozinho.
    return ToolOutcome(text: end + "\n" + (output.isEmpty ? "Sem saída." : output), confirmed: true, clean: code == 0 && !expired.isUp)
  }

  private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var up = false
    func raise() { lock.withLock { up = true } }
    var isUp: Bool { lock.withLock { up } }
  }
}
