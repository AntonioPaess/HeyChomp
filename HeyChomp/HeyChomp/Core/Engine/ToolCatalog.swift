import Foundation

/// JSON mínimo da fronteira com as ferramentas (esquemas e argumentos).
indirect enum JSONValue: Codable, Sendable, Equatable {
  case string(String)
  case number(Double)
  case bool(Bool)
  case object([String: JSONValue])
  case array([JSONValue])
  case null

  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      self = .null
    } else if let value = try? container.decode(Bool.self) {
      self = .bool(value)
    } else if let value = try? container.decode(Double.self) {
      self = .number(value)
    } else if let value = try? container.decode(String.self) {
      self = .string(value)
    } else if let value = try? container.decode([JSONValue].self) {
      self = .array(value)
    } else {
      self = .object(try container.decode([String: JSONValue].self))
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .string(let value): try container.encode(value)
    case .number(let value): try container.encode(value)
    case .bool(let value): try container.encode(value)
    case .object(let value): try container.encode(value)
    case .array(let value): try container.encode(value)
    case .null: try container.encodeNil()
    }
  }

  /// Texto JSON com as chaves ordenadas: a mesma entrada dá sempre o mesmo texto.
  var canonical: String {
    switch self {
    case .string(let value):
      guard let data = try? JSONEncoder().encode(value), let text = String(data: data, encoding: .utf8)
      else { return "\"\"" }
      return text
    case .number(let value):
      if value.isFinite, value == value.rounded(), abs(value) < 1e15 { return String(Int64(value)) }
      return String(value)
    case .bool(let value): return value ? "true" : "false"
    case .null: return "null"
    case .array(let values): return "[" + values.map(\.canonical).joined(separator: ",") + "]"
    case .object(let values):
      return "{"
        + values.keys.sorted().map { JSONValue.string($0).canonical + ":" + values[$0]!.canonical }
        .joined(separator: ",") + "}"
    }
  }

  /// Texto simples: o conteúdo de uma string, ou o JSON dos demais.
  var plainText: String {
    if case .string(let value) = self { return value }
    return canonical
  }
}

/// Uma ferramenta oferecida ao modelo. `effect == nil`: sem efeito fora do app.
struct EngineToolSpec: Codable, Sendable, Equatable {
  var name: String
  var description: String
  /// JSON Schema de objeto.
  var parameters: JSONValue
  var effect: ActionKind?
}

struct ToolOutcome: Sendable, Equatable {
  var text: String
  /// `false`: a ação não aconteceu (não conta como feita). `nil`: sem informação.
  var confirmed: Bool?
}

protocol ToolExecutor: Sendable {
  func execute(
    _ name: String, arguments: [String: JSONValue], agent: AgentRef, userText: String
  ) async -> ToolOutcome
}

protocol ToolProvider: Sendable {
  func specs(for agent: AgentRef) async -> [EngineToolSpec]
  var executor: any ToolExecutor { get }
  /// Executor de um turno, que pode depender do pedido (por exemplo, do modelo escolhido).
  func executor(for request: RouteRequest) -> any ToolExecutor
  /// Diz se o pedido do usuário pede esta ferramenta de forma explícita (vale como permissão no turno).
  var userInitiated: @Sendable (EngineToolSpec, String) -> Bool { get }
  /// O último bilhete de quem está no turno: vai para a IA que assumir.
  func workNote() async -> String?
}

extension ToolProvider {
  func executor(for request: RouteRequest) -> any ToolExecutor { executor }
  var userInitiated: @Sendable (EngineToolSpec, String) -> Bool { { _, _ in false } }
  func workNote() async -> String? { nil }
}

/// Ferramentas de um turno: limite de chamadas, permissão, redação de segredos e registro
/// dos passos. A mesma sessão serve a todas as tentativas e trocas de modelo do turno.
actor ToolSession {
  static let maxCalls = 40
  static let limitReached = "Limite de ferramentas deste turno atingido."
  static let denied = "Negado pelo usuário."
  static let alreadyDone = "Ação já executada."
  static let alreadyAnswered = "O especialista já respondeu isto neste pedido; nada foi repetido.\n"
  static let inProgress = "Ação igual já em andamento."
  static let cancelled = "Cancelado: nada foi executado."
  private static let maxOutput = 5_000

  nonisolated let specs: [EngineToolSpec]
  nonisolated let turnID: String

  private let agent: AgentRef
  private let userText: String
  private let history: [TranscriptEntry]
  private let executor: any ToolExecutor
  private let authorize: @Sendable (ActionRequest) async -> Bool
  private let record: @Sendable (CompletedStep) async -> Void
  private let userInitiated: @Sendable (EngineToolSpec, String) -> Bool
  private let currentProvider: @Sendable () async -> ProviderID?
  private let screenShared: @Sendable (ProviderID) async -> Void
  private var calls = 0
  private var executedKeys: Set<String> = []
  /// Pedidos iguais em paralelo: só o primeiro segue (a chave é reservada antes da permissão).
  private var runningKeys: Set<String> = []
  /// Leituras já feitas no turno: outro modelo da sessão recebe o mesmo resultado.
  private var readResults: [String: String] = [:]
  /// Respostas dos especialistas neste turno, e o modelo que pediu cada uma.
  private var delegated: [String: (by: ProviderID?, text: String)] = [:]
  private var closed = false
  /// Sobe a cada mudança feita: uma leitura repetida depois dela é feita de novo.
  private var changes = 0

  init(
    turnID: String, specs: [EngineToolSpec], agent: AgentRef, userText: String,
    history: [TranscriptEntry], executor: any ToolExecutor,
    authorize: @Sendable @escaping (ActionRequest) async -> Bool,
    record: @Sendable @escaping (CompletedStep) async -> Void,
    userInitiated: @Sendable @escaping (EngineToolSpec, String) -> Bool = { _, _ in false },
    currentProvider: @Sendable @escaping () async -> ProviderID? = { nil },
    screenShared: @Sendable @escaping (ProviderID) async -> Void = { _ in }
  ) {
    self.turnID = turnID
    let internalNames = Set(Self.internalSpecs.map(\.name))
    self.specs = specs.filter { !internalNames.contains($0.name) } + Self.internalSpecs
    self.agent = agent
    self.userText = userText
    self.history = history
    self.executor = executor
    self.authorize = authorize
    self.record = record
    self.userInitiated = userInitiated
    self.currentProvider = currentProvider
    self.screenShared = screenShared
  }

  /// Modelos que rodam no Mac: a tela lida por eles não sai da máquina.
  private static let localProviders: Set<ProviderID> = [.appleOnDevice, .ollama, .lmStudio]

  private static let internalSpecs: [EngineToolSpec] = [
    EngineToolSpec(
      name: "history_search",
      description: "Procura um termo na conversa (até 5 entradas, sem diferenciar maiúsculas e acentos).",
      parameters: .object([
        "type": .string("object"),
        "properties": .object(["query": .object(["type": .string("string")])]),
        "required": .array([.string("query")]),
      ]),
      effect: nil),
    EngineToolSpec(
      name: "history_read",
      description: "Lê o texto completo de uma entrada da conversa pelo id.",
      parameters: .object([
        "type": .string("object"),
        "properties": .object(["id": .object(["type": .string("string")])]),
        "required": .array([.string("id")]),
      ]),
      effect: nil),
  ]

  /// Fim do turno: nenhuma chamada nova, e a que esperava permissão não executa mais.
  func close() { closed = true }

  func call(_ name: String, argumentsJSON: String) async -> String {
    guard !closed, !Task.isCancelled else { return Self.cancelled }
    calls += 1
    if calls > Self.maxCalls { return Self.limitReached }
    guard let spec = specs.first(where: { $0.name == name }) else {
      return "Ferramenta desconhecida: \(name)."
    }
    guard let arguments = Self.parse(argumentsJSON) else {
      return "Argumentos inválidos para \(name)."
    }
    // Um campo esquecido não vira texto vazio: numa edição, isso apagaria o trecho.
    if let missing = Self.required(spec).first(where: { arguments[$0] == nil || arguments[$0] == .null }) {
      return "Falta o campo \(missing) em \(name). Nada foi feito."
    }
    // O cartão precisa dizer o porquê a quem não programa: sem motivo, nem chega à pessoa.
    if name == "run_command", FolderTools.reason(arguments) == nil {
      return "Falta explicar o motivo em reason, em uma frase simples para quem não programa. Nada foi feito."
    }
    // Outro modelo assumiu e repete o mesmo pedido: o especialista já agiu.
    let asked = name == "ask_agent" ? "\(arguments["agent"]?.plainText ?? "")|\(arguments["query"]?.plainText ?? "")" : nil
    let asker = asked == nil ? nil : await currentProvider()
    if let asked, let done = delegated[asked], done.by != asker { return Self.alreadyAnswered + done.text }

    var key: String?
    defer { if let key { runningKeys.remove(key) } }
    if let effect = CalendarTools.effect(name, arguments) ?? spec.effect {
      // O mesmo arquivo pedido com outro motivo é o mesmo pedido. Um comando pode rodar de novo.
      let canonical = JSONValue.object(name == "run_command" ? arguments : arguments.filter { $0.key != "reason" }).canonical
      let text = ActionRequest.describe(
        SecretRedactor.redact(FolderTools.summary(name, arguments) ?? GitHubTools.summary(name, arguments) ?? CalendarTools.summary(name, arguments) ?? MacToolCatalog.summary(name, arguments) ?? "\(name) \(canonical)"), limit: 200)
      let begins = ["new_start", "start", "date", "when"].lazy.compactMap { arguments[$0].flatMap { MacToolCatalog.date($0.plainText) } }.first
      let ends = (arguments["new_end"] ?? arguments["end"]).flatMap { MacToolCatalog.date($0.plainText) }
      let request = ActionRequest(
        agent: agent, tool: name, kind: effect,
        // O Cofre decide pelo dado pedido: um "target" a mais não pode escondê-lo.
        target: ((name == "specialist_context" ? arguments["query"] : nil) ?? arguments["target"] ?? arguments["repository"] ?? arguments["path"] ?? arguments["command"] ?? arguments["query"] ?? (CalendarTools.names.contains(name) ? arguments["title"] : nil))?.plainText ?? name,
        summary: text.summary,
        idempotencyKey: "tool|\(turnID)|\(name)|\(Self.stableHash(canonical))"
          + (changes > 0 && (effect == .read || effect == .screenRead) ? "|\(changes)" : ""),
        userInitiated: userInitiated(spec, userText), background: false, requestedAt: Date(),
        detail: text.detail, reason: FolderTools.names.contains(name) ? FolderTools.reason(arguments) : nil,
        start: begins, minutes: arguments["minutes"].flatMap { Int($0.plainText) } ?? begins.flatMap { from in ends.map { max(0, Int($0.timeIntervalSince(from) / 60)) } })
      // Já feita neste turno (inclusive por outro modelo da mesma sessão): não repete.
      if executedKeys.contains(request.idempotencyKey) {
        return readResults[request.idempotencyKey] ?? Self.alreadyDone
      }
      guard runningKeys.insert(request.idempotencyKey).inserted else { return Self.inProgress }
      key = request.idempotencyKey
      let allowed = await authorize(request)
      // O turno acabou ou quem chamou desistiu enquanto o cartão esperava.
      guard !closed, !Task.isCancelled else { return Self.cancelled }
      guard allowed else { return Self.denied }
    }

    let outcome = await run(name, arguments: arguments)
    let hadEffect = spec.effect != nil && outcome.confirmed != false
    if hadEffect, let key { executedKeys.insert(key) }
    if name == "ask_agent" || (hadEffect && spec.effect != .read && spec.effect != .screenRead) { changes += 1 }
    if spec.effect == .screenRead, outcome.confirmed != false, let provider = await currentProvider(),
      !Self.localProviders.contains(provider)
    {
      await screenShared(provider)
    }
    let summary = String(SecretRedactor.redact("\(name) \(JSONValue.object(arguments).canonical)").prefix(200))
    await record(
      CompletedStep(
        tool: name, summary: summary,
        idempotencyKey: key ?? "tool|\(turnID)|\(name)|\(calls)", hadEffect: hadEffect,
        result: asked == nil ? nil : String(SecretRedactor.redact(outcome.text).prefix(Self.maxOutput)),
        target: hadEffect ? (arguments["command"] ?? arguments["path"]).map { String(SecretRedactor.redact($0.plainText).prefix(240)) } : nil))
    let output = String(SecretRedactor.redact(outcome.text).prefix(Self.maxOutput))
    if let asked { delegated[asked] = (asker, output) }
    if hadEffect, spec.effect == .read, let key { readResults[key] = output }
    return output
  }

  private func run(_ name: String, arguments: [String: JSONValue]) async -> ToolOutcome {
    switch name {
    case "history_search":
      return ToolOutcome(text: searchHistory(arguments["query"]?.plainText ?? ""), confirmed: nil)
    case "history_read":
      let id = arguments["id"]?.plainText ?? ""
      let text = history.first { $0.id == id }?.text ?? "Entrada não encontrada."
      return ToolOutcome(text: text, confirmed: nil)
    default:
      return await executor.execute(name, arguments: arguments, agent: agent, userText: userText)
    }
  }

  private func searchHistory(_ query: String) -> String {
    let needle = Self.fold(query)
    guard !needle.isEmpty else { return "Nenhuma entrada encontrada." }
    let found = history.filter { Self.fold($0.text).contains(needle) }.prefix(5)
    if found.isEmpty { return "Nenhuma entrada encontrada." }
    return found.map { "[\($0.id)] \($0.role): \($0.text.prefix(400))" }.joined(separator: "\n")
  }

  private static func fold(_ text: String) -> String {
    text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
  }

  private static func required(_ spec: EngineToolSpec) -> [String] {
    guard case .object(let schema) = spec.parameters, case .array(let names)? = schema["required"] else { return [] }
    return names.compactMap { if case .string(let name) = $0 { name } else { nil } }
  }

  private static func parse(_ json: String) -> [String: JSONValue]? {
    let trimmed = json.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return [:] }
    guard let data = trimmed.data(using: .utf8),
      case .object(let object)? = try? JSONDecoder().decode(JSONValue.self, from: data)
    else { return nil }
    return object
  }

  /// FNV-1a de 64 bits: estável entre execuções (o `hashValue` do Swift não é).
  private static func stableHash(_ text: String) -> String {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in text.utf8 {
      hash ^= UInt64(byte)
      hash = hash &* 0x0000_0100_0000_01b3
    }
    return String(hash, radix: 16)
  }
}
