import Foundation

/// Ferramentas do Mac oferecidas a todos os provedores do motor. A execução é a mesma do chat
/// por voz e do `SiegDesktopBridge`: o coordenador aplica as regras de pedido explícito.
struct MacToolCatalog: ToolProvider {
  /// `(operação, query, minutos, pedido original) -> resultado`.
  typealias Run = @MainActor @Sendable (String, String, Int, String) async -> String

  static let specialists = ["ada", "rita", "gantt", "elinor", "toni"]
  static let maxQuery = 300
  static let maxDelegated = 4_000
  static let maxMinutes = 1440
  static let appStarting = "O HeyChomp ainda está abrindo."

  /// `(especialista, pedido, tipo de trabalho, turno de quem pediu) -> resposta do especialista`.
  typealias Consult = @MainActor @Sendable (String, String, WorkKind?, RouteRequest) async -> String
  /// Ação com os dados já estruturados; a permissão foi pedida antes, pelo motor.
  typealias Act = @MainActor @Sendable (SpecialistAppAction) async -> String

  /// Abre um app, um endereço, ou o endereço no app.
  typealias Launch = @MainActor @Sendable (String?, URL?) async throws -> String

  private let runner: Run
  private let launch: Launch
  private let consult: Consult?
  private let act: Act?
  /// Turno pedido por outro agente: não passa adiante, e o texto dele não vale como pedido
  /// explícito do usuário para ler a tela.
  private let delegated: Bool

  init(
    delegated: Bool = false, consult: Consult? = nil, act: Act? = nil,
    launch: @escaping Launch = { app, link in
      if let link { return try await LocalAppLauncher.open(link, in: app) }
      return try await LocalAppLauncher.open(app ?? "")
    },
    run: @MainActor @Sendable @escaping (String, String, Int, String) async -> String
  ) {
    self.delegated = delegated
    self.consult = consult
    self.act = act
    self.runner = run
    self.launch = launch
  }

  /// Produção: o coordenador espacial. Chat digitado não tem áudio.
  static func production(delegated: Bool = false, consult: Consult? = nil) -> MacToolCatalog {
    MacToolCatalog(
      delegated: delegated, consult: consult,
      act: { action in
        guard let coordinator = SpatialAssistantCoordinator.activeInstance else { return appStarting }
        return coordinator.executeApproved(action)
      }
    ) { operation, query, minutes, original in
      guard let coordinator = SpatialAssistantCoordinator.activeInstance else { return appStarting }
      return await coordinator.executeModelTool(
        operation, query: query, minutes: minutes, original: original, usesAudio: false,
        reusesReceipts: false)
    }
  }

  /// Um executor por turno: os recibos das ações não passam para o turno seguinte.
  var executor: any ToolExecutor { MacToolExecutor(run: runner, receipts: MacToolReceipts(), launch: launch, act: act) }

  func executor(for request: RouteRequest) -> any ToolExecutor {
    var result = MacToolExecutor(run: runner, receipts: MacToolReceipts(), launch: launch, act: act)
    if let consult { result.consult = { await consult($0, $1, $2, request) } }
    return result
  }

  /// Só a leitura da tela precisa de pedido explícito; o detector é o mesmo da voz.
  var userInitiated: @Sendable (EngineToolSpec, String) -> Bool {
    { [delegated] spec, text in
      guard !delegated, spec.name == "read_screen" || spec.name == "screen_controls" else { return false }
      return Self.asksToLookAtScreen(text)
    }
  }

  static func asksToLookAtScreen(_ text: String) -> Bool {
    // Só o pedido, não o texto colado depois dele; e só quando ele fala da tela. "Traduza o texto
    // abaixo" ou "explica isso" podem ser sobre a conversa: aí a leitura pede o cartão.
    let request = String((text.split(whereSeparator: { $0.isNewline || $0 == ":" }).first ?? "").prefix(200))
    return request.range(of: #"\b(tela|screen|display|cursor)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
      && ScreenSemanticInspector.isScreenInspectionIntent(request)
  }

  /// Só o Chomp (e os bots) passam trabalho adiante: especialista chamando especialista
  /// poderia girar sem fim.
  func specs(for agent: AgentRef) async -> [EngineToolSpec] {
    let isSpecialist = Self.specialists.contains(agent.role.rawValue)
    return delegated || isSpecialist ? Self.all.filter { $0.name != "ask_agent" } : Self.all
  }

  /// O que o cartão mostra antes de abrir: o endereço inteiro, porque é ele que a pessoa está aceitando.
  static func summary(_ name: String, _ arguments: [String: JSONValue]) -> String? {
    guard name == "open_app" else { return nil }
    let app = arguments["query"]?.plainText ?? "", link = arguments["link"]?.plainText ?? ""
    if link.isEmpty { return tr("Abrir \(app)", "Open \(app)") }
    return app.isEmpty ? tr("Abrir \(link)", "Open \(link)") : tr("Abrir \(link) em \(app)", "Open \(link) in \(app)")
  }

  /// Hora local sem fuso, como o modelo a escreve; com fuso, vale o fuso.
  static func date(_ text: String) -> Date? {
    if let zoned = try? Date(text, strategy: .iso8601) { return zoned }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    for format in ["yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
      formatter.dateFormat = format
      if let date = formatter.date(from: text) { return date }
    }
    return nil
  }

  private static func tool(
    _ name: String, _ description: String, _ effect: ActionKind?,
    _ properties: [(String, String, String)] = [], required: [String] = []
  ) -> EngineToolSpec {
    var props: [String: JSONValue] = [:]
    for (key, type, text) in properties {
      props[key] = .object(["type": .string(type), "description": .string(text)])
    }
    return EngineToolSpec(
      name: name, description: description,
      parameters: .object([
        "type": .string("object"), "properties": .object(props),
        "required": .array(required.map { .string($0) }),
      ]), effect: effect)
  }

  static let all: [EngineToolSpec] = [
    tool("app_info", "Informações do Mac e do app (bateria, rede, espaço, versão).", nil,
      [("query", "string", "O que consultar.")], required: ["query"]),
    tool("weather", "Clima atual de uma cidade.", nil,
      [("query", "string", "Cidade.")], required: ["query"]),
    tool("specialist_context", "Dados reais do app para um agente (ada, rita, gantt, elinor, toni).", .read,
      [("query", "string", "Agente.")], required: ["query"]),
    // Sem permissão própria: o especialista pede a dele para cada dado que ler.
    tool("ask_agent",
      "Passa um trabalho a um especialista e devolve a resposta dele: gantt (agenda: ver, criar, mudar e apagar eventos; lembretes, diário, arquivos), rita (foco, pausas, saúde), elinor (dinheiro), toni (mensagens, ligações, lugares), ada (código). Ele não vê esta conversa. Pode ser chamada mais de uma vez.",
      nil,
      [("agent", "string", "ada, rita, gantt, elinor ou toni."),
       ("query", "string", "Pedido completo, com nomes, datas e o que devolver."),
       ("work", "string", "Tipo de trabalho, que define o modelo usado: \(WorkKind.allCases.map(\.rawValue).joined(separator: ", ")). Use rapido para só consultar um dado e dificil só quando precisar.")],
      required: ["agent", "query"]),
    tool("read_screen", "Lê o texto e o conteúdo visível da tela do usuário.", .screenRead),
    tool("screen_controls", "Lista os controles da tela com seus ids.", .screenRead),
    tool("read_file", "Lê um arquivo que o usuário escolheu, pelo nome exato.", .read,
      [("query", "string", "Nome exato do arquivo.")], required: ["query"]),
    tool("draw", "Desenha um diagrama ou rascunho na tela.", .screenControl,
      [("query", "string", "O que desenhar.")], required: ["query"]),
    tool("screen_action", "Aciona um controle da tela pelo id devolvido em screen_controls.", .screenControl,
      [("query", "string", "Id do controle.")], required: ["query"]),
    tool("open_app",
      "Abre um app instalado neste Mac, um site, ou um site dentro de um navegador. Use sempre isto para abrir algo, e nunca um comando do Terminal: de lá os apps não abrem. Para procurar num site, monte o endereço da busca em link (no YouTube, https://www.youtube.com/results?search_query=termos).",
      .screenControl,
      [("query", "string", "Nome do app, como Safari. Vazio usa o navegador padrão."),
       ("link", "string", "Endereço completo, só quando for abrir um site.")]),
    tool("keep_awake", "Mantém o Mac acordado pelos minutos pedidos.", .write,
      [("minutes", "number", "Minutos, de 0 a 1440.")], required: ["minutes"]),
    tool("stop_keep_awake", "Desliga o Keep Awake.", .write),
    tool("start_break", "Começa uma pausa.", .write,
      [("minutes", "number", "Duração em minutos.")]),
    tool("add_reminder", "Cria um lembrete local.", .write,
      [("query", "string", "Texto do lembrete."),
       ("when", "string", "Data e hora locais, no formato 2026-12-31T09:00.")],
      required: ["query", "when"]),
  ]
}

/// Ações já confirmadas neste turno. O coordenador tira a ação do pedido original; o modelo
/// repetir a chamada com outros argumentos não pode repetir a ação.
@MainActor private final class MacToolReceipts {
  private var stored: [String: String] = [:]
  nonisolated init() {}

  func run(
    _ operation: String, _ query: String, _ minutes: Int, _ original: String, with run: MacToolCatalog.Run
  ) async -> String {
    let key: String
    switch operation {
    case "keep_awake": key = "\(operation):\(minutes)"
    case "stop_keep_awake", "start_break", "add_reminder": key = operation
    default: return await run(operation, query, minutes, original)
    }
    if let receipt = stored[key] { return receipt }
    let text = await run(operation, query, minutes, original)
    if text.hasPrefix("Verified result") { stored[key] = text }
    return text
  }
}

private struct MacToolExecutor: ToolExecutor {
  let run: MacToolCatalog.Run
  let receipts: MacToolReceipts
  let launch: MacToolCatalog.Launch
  var act: MacToolCatalog.Act?
  var consult: (@Sendable (String, String, WorkKind?) async -> String)?

  private func structured(_ name: String, _ arguments: [String: JSONValue], minutes: Int) async -> String? {
    guard let act else { return nil }
    switch name {
    case "add_reminder":
      let title = String((arguments["query"]?.plainText ?? "").prefix(MacToolCatalog.maxQuery))
      guard let due = MacToolCatalog.date(arguments["when"]?.plainText ?? ""), due > Date() else {
        return "Nada foi criado: falta uma data futura em when. Agora é \(Date().formatted(.iso8601.timeZone(separator: .colon))), fuso \(TimeZone.current.identifier)."
      }
      return await act(.addReminder(title: title, due: due))
    case "start_break":
      guard (1...180).contains(minutes) else { return "Nada foi iniciado: informe de 1 a 180 minutos." }
      return await act(.startBreak(minutes: minutes))
    default: return nil
    }
  }

  private func open(_ arguments: [String: JSONValue]) async -> ToolOutcome {
    let app = (arguments["query"]?.plainText ?? "").trimmingCharacters(in: .whitespacesAndNewlines), text = arguments["link"]?.plainText ?? ""
    let link = LocalAppLauncher.link(text)
    guard text.isEmpty || link != nil else { return ToolOutcome(text: "Nada foi aberto: link precisa ser um endereço da web, começando com https://.", confirmed: false) }
    guard !app.isEmpty || link != nil else { return ToolOutcome(text: "Nada foi aberto: informe o app em query ou o endereço em link.", confirmed: false) }
    do { return ToolOutcome(text: "Verified result: aberto \(try await launch(app.isEmpty ? nil : app, link)).", confirmed: true) }
    catch { return ToolOutcome(text: "Nada foi aberto: \(error.localizedDescription)", confirmed: false) }
  }

  func execute(
    _ name: String, arguments: [String: JSONValue], agent: AgentRef, userText: String
  ) async -> ToolOutcome {
    let query = String((arguments["query"]?.plainText ?? "").prefix(MacToolCatalog.maxQuery))
    var operation = name
    if name == "ask_agent" {
      let who = (arguments["agent"]?.plainText ?? "").lowercased()
      guard MacToolCatalog.specialists.contains(who) else {
        return ToolOutcome(text: "Agente desconhecido. Use ada, rita, gantt, elinor ou toni.", confirmed: false)
      }
      if TeamField.isRitas(arguments["query"]?.plainText ?? "", askedTo: who) {
        return ToolOutcome(
          text: "Nada foi perguntado: saúde, sono e treinos são da Rita, e \(LocalChatPersona(rawValue: who)?.title ?? who) não alcança esses dados. Pergunte à Rita e diga ao usuário, em uma frase, que quem cuida disso é ela.",
          confirmed: false)
      }
      if let consult {
        let request = String((arguments["query"]?.plainText ?? "").prefix(MacToolCatalog.maxDelegated))
        guard !request.isEmpty else { return ToolOutcome(text: "Falta o pedido em query.", confirmed: false) }
        return ToolOutcome(text: await consult(who, request, WorkKind(rawValue: arguments["work"]?.plainText ?? "")), confirmed: nil)
      }
      operation = "ask_\(who)"
    } else if !MacToolCatalog.all.contains(where: { $0.name == name }) {
      return ToolOutcome(text: "Ferramenta desconhecida: \(name).", confirmed: false)
    }
    var minutes = 0
    if case .number(let value)? = arguments["minutes"], value.isFinite {
      minutes = Int(min(max(value, 0), Double(MacToolCatalog.maxMinutes)))
    }
    if name == "open_app" { return await open(arguments) }
    if let text = await structured(name, arguments, minutes: minutes) {
      return ToolOutcome(text: text, confirmed: text.hasPrefix("Verified result"))
    }
    let text = await receipts.run(operation, query, minutes, userText, with: run)
    // Confirmar o efeito fica para quando os recibos do coordenador forem estruturados.
    return ToolOutcome(text: text, confirmed: nil)
  }
}
