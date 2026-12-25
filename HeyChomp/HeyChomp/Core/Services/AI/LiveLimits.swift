import Foundation

/// Limites ao vivo perguntados às próprias ferramentas (`/usage`): não abre turno nem gasta
/// tokens. O app nunca vê o login; só lê a resposta.
struct LiveLimits: Sendable {
  static let claudeSource = "claude-cli-usage"
  static let antigravitySource = "antigravity-cli-usage"

  var process: any EngineProcess = SystemEngineProcess()
  var timeout: Duration = .seconds(20)
  var locate: @Sendable (String) -> String? = { binary in
    SystemEngineEnvironment().searchPath.map { $0 + "/" + binary }.first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  func claude(now: Date = .now) async -> ClaudeLimitsReport? {
    guard
      let packet = await ask(
        "claude", ["-p", "/usage", "--output-format", "json", "--no-session-persistence", "--strict-mcp-config"],
        environment: ClaudeCodeDriver.environment(parent: ProcessInfo.processInfo.environment)),
      packet["is_error"].bool != true, let text = packet["result"].string
    else { return nil }
    return Self.claude(text, now: now)
  }

  func antigravity(now: Date = .now) async -> ClaudeLimitsReport? {
    guard
      let packet = await ask(
        "agy", ["-p", "/usage", "--output-format", "json", "--no-server"],
        environment: AntigravityDriver.environment(parent: ProcessInfo.processInfo.environment))
    else { return nil }
    return Self.antigravity(packet, now: now)
  }

  private func ask(_ binary: String, _ arguments: [String], environment: [String: String]) async -> AgentJSON? {
    guard let executable = locate(binary),
      let handle = try? process.start(
        executable: executable, arguments: arguments, environment: environment,
        workingDirectory: FileManager.default.temporaryDirectory.path)
    else { return nil }
    await handle.closeInput()
    let timer = Task { [timeout] in
      try? await Task.sleep(for: timeout)
      if !Task.isCancelled { await handle.terminate() }
    }
    let lines = await withTaskCancellationHandler {
      var lines: [String] = [], size = 0
      for await line in handle.lines {
        size += line.utf8.count
        if size > 1_048_576 { break }
        lines.append(line)
      }
      return lines
    } onCancel: { Task { await handle.terminate() } }
    timer.cancel()
    await handle.terminate()
    return try? JSONDecoder().decode(AgentJSON.self, from: Data(lines.joined(separator: "\n").utf8))
  }

  // MARK: Claude

  /// "Current session: 99% used · … · resets Dec 25 at 7pm (America/Recife)".
  static func claude(_ text: String, now: Date) -> ClaudeLimitsReport? {
    var primary: ClaudeLimitsReport.ReportWindow?, secondary: ClaudeLimitsReport.ReportWindow?
    var scoped: [ClaudeLimitsReport.ReportWindow] = []
    for line in text.split(separator: "\n") {
      guard let match = line.wholeMatch(of: /Current (session|week \(([^)]+)\)): (\d{1,3})% used(.*)/), let used = Double(match.3), used <= 100
      else { continue }
      let resets = renewal(String(match.4), now: now)?.timeIntervalSince1970
      if match.1 == "session" {
        primary = .init(usedPercent: used, windowDurationMins: 300, resetsAt: resets)
      } else if match.2 == "all models" {
        secondary = .init(usedPercent: used, windowDurationMins: 10080, resetsAt: resets)
      } else if let scope = match.2 {
        scoped.append(.init(usedPercent: used, windowDurationMins: 10080, resetsAt: resets, scope: String(scope)))
      }
    }
    guard primary != nil || secondary != nil else { return nil }
    return ClaudeLimitsReport(capturedAt: now, primary: primary, secondary: secondary, scoped: scoped, source: claudeSource)
  }

  /// Sem dia escrito, a próxima vez que o relógio marcar essa hora. Formato novo dá `nil`: a
  /// porcentagem continua valendo, só fica sem a hora.
  static func renewal(_ text: String, now: Date) -> Date? {
    guard
      let match = text.firstMatch(of: /resets (?:([A-Z][a-z]{2}) (\d{1,2}) at )?(\d{1,2})(?::(\d{2}))?(am|pm) \(([^)]+)\)/),
      let zone = TimeZone(identifier: String(match.6)), let clock = Int(match.3), (1...12).contains(clock)
    else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    var parts = DateComponents()
    parts.hour = clock % 12 + (match.5 == "pm" ? 12 : 0)
    parts.minute = match.4.flatMap { Int($0) } ?? 0
    if let name = match.1, let day = match.2.flatMap({ Int($0) }) {
      let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
      guard let month = months.firstIndex(of: String(name)) else { return nil }
      parts.month = month + 1
      parts.day = day
    }
    return calendar.nextDate(after: now, matching: parts, matchingPolicy: .nextTime)
      .flatMap { $0.timeIntervalSince(now) < 8 * 86_400 ? $0 : nil }
  }

  // MARK: Antigravity

  static func antigravity(_ packet: AgentJSON, now: Date) -> ClaudeLimitsReport? {
    var gemini: [Int: ClaudeLimitsReport.ReportWindow] = [:], all: [ClaudeLimitsReport.ReportWindow] = []
    for group in packet["command"]["data"]["groups"].array.prefix(20) {
      let name = group["name"].string ?? "Antigravity"
      for bucket in group["buckets"].array.prefix(10) {
        guard let left = bucket["remaining_fraction"].number, (0...1).contains(left),
          let minutes = ["5h": 300, "weekly": 10080][bucket["window"].string ?? ""]
        else { continue }
        let window = ClaudeLimitsReport.ReportWindow(
          usedPercent: (1 - left) * 100, windowDurationMins: minutes,
          resetsAt: bucket["reset_time"].string.flatMap { AIActivityParser.parseDate($0) }?.timeIntervalSince1970,
          scope: name.replacingOccurrences(of: " Models", with: "").replacingOccurrences(of: " models", with: "") + (minutes == 300 ? " · 5 h" : " · 7 d"),
          durationKnown: true)
        all.append(window)
        // O modelo padrão do Antigravity é Gemini: é essa cota que para o trabalho.
        if name.hasPrefix("Gemini") { gemini[minutes] = window }
      }
    }
    guard !all.isEmpty else { return nil }
    return ClaudeLimitsReport(
      capturedAt: now, primary: gemini[300] ?? all.first, secondary: gemini[10080], scoped: all, source: antigravitySource)
  }
}
