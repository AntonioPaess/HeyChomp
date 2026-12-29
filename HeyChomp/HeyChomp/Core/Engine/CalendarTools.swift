import Foundation

/// Agenda do Mac para o Gantt: ver um período, criar, editar e apagar eventos.
/// Mudar ou apagar exige o nome e o início atuais: é o que aparece no cartão, e o app
/// confere com o evento de verdade antes de mexer.
struct CalendarTools: ToolProvider {
  typealias Agenda = @MainActor @Sendable () -> CalendarViewModel?
  let base: any ToolProvider
  let agenda: Agenda
  /// A agenda do app aberto.
  @MainActor static weak var live: CalendarViewModel?

  static let names: Set<String> = ["list_events", "create_event", "update_event", "delete_event"]

  func specs(for agent: AgentRef) async -> [EngineToolSpec] {
    let others = await base.specs(for: agent)
    return agent.role == .gantt ? others + Self.all : others
  }
  var executor: any ToolExecutor { Executor(base: base.executor, agenda: agenda) }
  func executor(for request: RouteRequest) -> any ToolExecutor {
    Executor(base: base.executor(for: request), agenda: agenda)
  }
  var userInitiated: @Sendable (EngineToolSpec, String) -> Bool { base.userInitiated }

  /// Mudar um evento com convidados avisa outras pessoas: vale como envio, que sempre pergunta.
  static func effect(_ name: String, _ arguments: [String: JSONValue]) -> ActionKind? {
    name == "update_event" && arguments["notify_guests"] == .bool(true) ? .send : nil
  }

  /// Texto do cartão, em linguagem comum.
  static func summary(_ name: String, _ arguments: [String: JSONValue], locale: Locale = .current) -> String? {
    guard names.contains(name) else { return nil }
    let english = locale.language.languageCode?.identifier == "en"
    func text(_ key: String) -> String? {
      arguments[key].map(\.plainText).flatMap { $0.isEmpty || $0 == "null" ? nil : $0 }
    }
    func moment(_ key: String) -> String? {
      guard let raw = text(key) else { return nil }
      guard let date = MacToolCatalog.date(raw) else { return raw }
      var style = Date.FormatStyle(date: .abbreviated, time: raw.count > 10 ? .shortened : .omitted)
      style.locale = locale
      return date.formatted(style)
    }
    if name == "list_events" {
      return (english ? "See your calendar" : "Ver a sua agenda") + ": \(moment("from") ?? "?") – \(moment("to") ?? "?")"
    }
    let verb = switch name {
    case "create_event": english ? "Create event" : "Criar evento"
    case "update_event": english ? "Change event" : "Mudar evento"
    default: english ? "Delete event" : "Apagar evento"
    }
    var lines = ["\(verb): \(text("title") ?? "?")", moment("start") ?? "?"]
    if name == "create_event", let end = moment("end") { lines[1] += " – \(end)" }
    let fields = [
      ("new_title", english ? "New name" : "Novo nome"), ("new_start", english ? "New start" : "Novo início"),
      ("new_end", english ? "New end" : "Novo fim"), ("location", english ? "Place" : "Local"),
      ("notes", english ? "Notes" : "Notas"), ("calendar", english ? "Calendar" : "Calendário"),
    ]
    for (key, label) in fields {
      let value = key == "new_start" || key == "new_end" ? moment(key) : text(key)
      if let value { lines.append("\(label): \(value)") }
    }
    if name != "delete_event", let minutes = minutes(arguments) { lines.append((english ? "Alert: " : "Aviso: ") + ahead(minutes, english)) }
    if name != "delete_event", arguments["all_day"] == .bool(true) { lines.append(english ? "All day" : "Dia inteiro") }
    if name == "update_event", arguments["all_day"] == .bool(false) { lines.append(english ? "No longer all day" : "Deixa de ser dia inteiro") }
    if arguments["following"] == .bool(true) { lines.append(english ? "This and all the next ones in the series" : "Este e todos os próximos da série") }
    if arguments["notify_guests"] == .bool(true) { lines.append(english ? "The guests may be told" : "Os convidados podem ser avisados") }
    if name == "delete_event" { lines.append(english ? "This can't be undone" : "Não dá para desfazer") }
    return lines.joined(separator: "\n")
  }

  private static func tool(
    _ name: String, _ description: String, _ effect: ActionKind,
    _ properties: [(String, String, String)], required: [String]
  ) -> EngineToolSpec {
    var fields: [String: JSONValue] = [:]
    for (key, type, text) in properties { fields[key] = .object(["type": .string(type), "description": .string(text)]) }
    return EngineToolSpec(
      name: name, description: description,
      parameters: .object([
        "type": .string("object"), "properties": .object(fields), "required": .array(required.map { .string($0) }),
      ]), effect: effect)
  }
  private static let when = "Hora local, no formato 2026-12-31T09:00; para dia inteiro, 2026-12-31."
  private static let current: [(String, String, String)] = [
    ("id", "string", "Id devolvido por list_events."),
    ("title", "string", "Nome atual do evento, exatamente como em list_events."),
    ("start", "string", "Início atual do evento, exatamente como em list_events."),
    ("following", "boolean", "Em evento que se repete: true muda também os próximos. Sem isso, só este."),
    ("notify_guests", "boolean", "Obrigatório como true quando o evento tem convidados, que podem ser avisados."),
  ]

  private static let alert = ("alert_minutes", "number", "Aviso do Calendário, em minutos antes do início (120 = 2 horas antes). Toca também no iPhone.")

  static let all: [EngineToolSpec] = [
    tool("list_events", "Eventos do calendário do usuário num período, com o id de cada um.", .read,
      [("from", "string", "Começo do período. \(when)"), ("to", "string", "Fim do período. \(when)")],
      required: ["from", "to"]),
    tool("create_event", "Cria um evento no calendário do usuário. Aviso antes do evento vai aqui, em alert_minutes; para um lembrete sem evento, use add_reminder.", .write,
      [("title", "string", "Nome do evento."), ("start", "string", "Início. \(when)"),
       ("end", "string", "Fim. \(when) Sem isso, dura uma hora."), ("all_day", "boolean", "Dia inteiro."),
       ("location", "string", "Local."), ("notes", "string", "Notas."),
       alert, ("calendar", "string", "Nome do calendário; sem isso, o padrão do usuário.")],
      required: ["title", "start"]),
    tool("update_event", "Muda um evento do calendário. Chame list_events antes. Mande só o que muda.", .write,
      current + [("new_title", "string", "Novo nome."), ("new_start", "string", "Novo início; sem new_end, a duração fica igual."),
       ("new_end", "string", "Novo fim."), ("all_day", "boolean", "true vira dia inteiro; false passa a ter hora, dada em new_start e new_end."), ("location", "string", "Novo local."), ("notes", "string", "Novas notas."), alert],
      required: ["id", "title", "start"]),
    tool("delete_event", "Apaga um evento do calendário. Chame list_events antes.", .delete,
      current, required: ["id", "title", "start"]),
  ]

  private struct Executor: ToolExecutor {
    let base: any ToolExecutor
    let agenda: Agenda

    func execute(_ name: String, arguments: [String: JSONValue], agent: AgentRef, userText: String) async -> ToolOutcome {
      guard CalendarTools.names.contains(name) else {
        return await base.execute(name, arguments: arguments, agent: agent, userText: userText)
      }
      guard agent.role == .gantt else { return ToolOutcome(text: "Só o Gantt mexe na agenda.", confirmed: false) }
      return await MainActor.run {
        guard let calendar = agenda() else { return ToolOutcome(text: MacToolCatalog.appStarting, confirmed: false) }
        do { return ToolOutcome(text: try CalendarTools.run(name, arguments, calendar), confirmed: name == "list_events" ? nil : true) }
        catch { return ToolOutcome(text: "Nada mudou na agenda: \(error.localizedDescription)", confirmed: false) }
      }
    }
  }

  /// Minutos do aviso, de zero a quatro semanas; fora disso é erro de quem chamou.
  static func minutes(_ arguments: [String: JSONValue]) -> Int? {
    guard let raw = arguments["alert_minutes"]?.plainText, let value = Double(raw), (0...40_320).contains(value) else { return nil }
    return Int(value.rounded())
  }

  static func ahead(_ minutes: Int, _ english: Bool) -> String {
    if minutes == 0 { return english ? "at the start" : "na hora" }
    let (days, hours, rest) = (minutes / 1_440, minutes % 1_440 / 60, minutes % 60)
    let parts = [days > 0 ? "\(days) d" : nil, hours > 0 ? "\(hours) h" : nil, rest > 0 ? "\(rest) min" : nil].compactMap { $0 }
    return parts.joined(separator: " ") + (english ? " before" : " antes")
  }

  @MainActor private static func run(
    _ name: String, _ arguments: [String: JSONValue], _ calendar: CalendarViewModel
  ) throws -> String {
    func text(_ key: String) -> String? {
      guard case .string(let value)? = arguments[key] else { return nil }
      return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    func date(_ key: String) throws -> Date? {
      guard let raw = text(key), !raw.isEmpty else { return nil }
      guard let date = MacToolCatalog.date(raw) else { throw CalendarProblem.date(key) }
      return date
    }
    func needed(_ key: String) throws -> Date {
      guard let date = try date(key) else { throw CalendarProblem.date(key) }
      return date
    }
    if name == "list_events" { return try calendar.listing(from: needed("from"), to: needed("to")) }
    guard let title = text("title"), !title.isEmpty else { throw CalendarProblem.title }
    let start = try needed("start")
    if name == "create_event" {
      let whole = arguments["all_day"] == .bool(true)
      let draft = CalendarDraft(
        title: String(title.prefix(300)), start: start, end: try date("end") ?? (whole ? start : start.addingTimeInterval(3_600)),
        isAllDay: whole, location: text("location"), notes: text("notes"), alert: minutes(arguments))
      return "Evento criado e conferido na agenda: " + calendar.line(try calendar.create(draft, in: text("calendar")))
    }
    let target = CalendarTarget(
      id: text("id") ?? "", title: title, start: start, following: arguments["following"] == .bool(true),
      notifiesGuests: arguments["notify_guests"] == .bool(true))
    if name == "delete_event" {
      return "Evento apagado: " + calendar.line(try calendar.delete(target))
    }
    let change = CalendarChange(
      title: text("new_title").flatMap { $0.isEmpty ? nil : String($0.prefix(300)) }, start: try date("new_start"),
      end: try date("new_end"), location: text("location"), notes: text("notes"),
      isAllDay: { if case .bool(let value)? = arguments["all_day"] { return value } else { return nil } }(), alert: minutes(arguments),
      startIsDay: text("new_start")?.count == 10)
    return "Evento mudado e conferido na agenda: " + calendar.line(try calendar.edit(target, change))
  }
}
