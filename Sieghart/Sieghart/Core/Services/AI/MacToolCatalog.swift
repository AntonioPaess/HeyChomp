import Foundation

/// Ferramentas do Mac oferecidas a todos os provedores do motor. A execução é a mesma do chat
/// por voz e do `SiegDesktopBridge`: o coordenador aplica as regras de pedido explícito.
struct MacToolCatalog: ToolProvider {
  /// `(operação, query, minutos, pedido original) -> resultado`.
  typealias Run = @MainActor @Sendable (String, String, Int, String) async -> String

  static let specialists = ["ada", "rita", "gantt", "elinor", "toni"]
  static let maxQuery = 300
  static let maxMinutes = 1440
  static let appStarting = "O HeyChomp ainda está abrindo."

  private let runner: Run

  init(run: @MainActor @Sendable @escaping (String, String, Int, String) async -> String) {
    self.runner = run
  }

  /// Produção: o coordenador espacial. Chat digitado não tem áudio.
  static func production() -> MacToolCatalog {
    MacToolCatalog { operation, query, minutes, original in
      guard let coordinator = SpatialAssistantCoordinator.activeInstance else { return appStarting }
      return await coordinator.executeModelTool(
        operation, query: query, minutes: minutes, original: original, usesAudio: false,
        reusesReceipts: false)
    }
  }

  /// Um executor por turno: os recibos das ações não passam para o turno seguinte.
  var executor: any ToolExecutor { MacToolExecutor(run: runner, receipts: MacToolReceipts()) }

  /// Só a leitura da tela precisa de pedido explícito; o detector é o mesmo da voz.
  var userInitiated: @Sendable (EngineToolSpec, String) -> Bool {
    { spec, text in
      guard spec.name == "read_screen" || spec.name == "screen_controls" else { return false }
      return Self.asksToLookAtScreen(text)
    }
  }

  static func asksToLookAtScreen(_ text: String) -> Bool {
    ScreenSemanticInspector.isScreenInspectionIntent(text)
  }

  func specs(for agent: AgentRef) async -> [EngineToolSpec] { Self.all }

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
    tool("ask_agent", "Delega a pergunta a um agente especialista (ada, rita, gantt, elinor, toni).", .read,
      [("agent", "string", "ada, rita, gantt, elinor ou toni."), ("query", "string", "Pergunta.")],
      required: ["agent", "query"]),
    tool("read_screen", "Lê o texto e o conteúdo visível da tela do usuário.", .screenRead),
    tool("screen_controls", "Lista os controles da tela com seus ids.", .screenRead),
    tool("read_file", "Lê um arquivo que o usuário escolheu, pelo nome exato.", .read,
      [("query", "string", "Nome exato do arquivo.")], required: ["query"]),
    tool("draw", "Desenha um diagrama ou rascunho na tela.", .screenControl,
      [("query", "string", "O que desenhar.")], required: ["query"]),
    tool("screen_action", "Aciona um controle da tela pelo id devolvido em screen_controls.", .screenControl,
      [("query", "string", "Id do controle.")], required: ["query"]),
    tool("keep_awake", "Mantém o Mac acordado pelos minutos pedidos.", .write,
      [("minutes", "number", "Minutos, de 0 a 1440.")], required: ["minutes"]),
    tool("stop_keep_awake", "Desliga o Keep Awake.", .write),
    tool("start_break", "Começa uma pausa.", .write,
      [("minutes", "number", "Duração em minutos.")]),
    tool("add_reminder", "Cria um lembrete local.", .write,
      [("query", "string", "Texto do lembrete.")], required: ["query"]),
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
      operation = "ask_\(who)"
    } else if !MacToolCatalog.all.contains(where: { $0.name == name }) {
      return ToolOutcome(text: "Ferramenta desconhecida: \(name).", confirmed: false)
    }
    var minutes = 0
    if case .number(let value)? = arguments["minutes"], value.isFinite {
      minutes = Int(min(max(value, 0), Double(MacToolCatalog.maxMinutes)))
    }
    let text = await receipts.run(operation, query, minutes, userText, with: run)
    // Confirmar o efeito fica para quando os recibos do coordenador forem estruturados.
    return ToolOutcome(text: text, confirmed: nil)
  }
}
