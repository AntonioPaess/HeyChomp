import Combine
import Darwin
import Foundation

/// Dono do motor no app: detecta provedores, monta os drivers dos que estão prontos,
/// roteia o pedido e guarda em disco o registro de descanso e as permissões.
@MainActor final class EngineHost: ObservableObject {
  static let ledgerFile = "engine-ledger.json"
  static let gateFile = "engine-gate.json"
  /// Prazo da leitura de uso do Codex no início do turno.
  static let usageFetchTimeout: TimeInterval = 4
  /// Provedor que segue pronto tem o descanso de autenticação liberado depois deste
  /// tempo (o arquivo de login pode continuar lá com o token vencido e ser refeito).
  static let authenticationRetry: TimeInterval = 600

  private let environment: any EngineEnvironment
  private let process: any EngineProcess
  private let http: any EngineHTTP
  private let secrets: KeychainEngineSecrets
  private let apple: any AppleTextGenerating
  private let applePCC: any AppleTextGenerating
  private let usage: GatedUsage?
  private let stateDirectory: URL
  private let clock: @Sendable () -> Date
  private let keyPresence: EngineKeyPresence?
  /// Última detecção completa; `nil` obriga a próxima a rodar.
  private var refreshedAt: Date?
  /// Validade da detecção automática antes de cada turno.
  static let refreshCacheDuration: TimeInterval = 30
  private let sleep: @Sendable (Duration) async -> Void
  private let gate: ActionGate
  private var runner: TurnRunner
  /// Provedores prontos que têm driver.
  private var providers: [DetectedProvider] = []
  /// Última detecção, com os que ainda não estão prontos (tela Provedores).
  private(set) var detected: [DetectedProvider] = []
  /// Provedores com driver neste app; os outros chegam no plano 4 e não aparecem na tela.
  static let supported: Set<ProviderID> = [
    .codex, .claudeCode, .antigravity, .openAI, .xai, .openRouter, .ollama, .lmStudio, .appleOnDevice,
    .applePCC,
  ]
  /// Drivers vivos entre detecções, por provedor; `key` muda quando o executável muda.
  private var drivers: [ProviderID: (key: String, driver: any ProviderDriver)] = [:]
  private var activeTurns = 0
  private var refreshing: Task<Void, Never>?
  private var refreshAgain = false
  private var shutdownGeneration = 0
  /// Provedores com chave trocada: o descanso por chave recusada acaba na próxima detecção.
  private var newKeys: Set<ProviderID> = []
  private let tools: (any ToolProvider)?
  /// Servidor MCP local que leva as ferramentas às CLIs; `nil` sem ferramentas para elas.
  private let mcpServer: LocalMCPServer?
  private let mcpEndpoint: MCPToolEndpoint?
  /// Ajustes do usuário (provedores desligados, modelos, níveis de acesso), em disco.
  private(set) var settings: EngineSettings
  private let catalog: ModelCatalog
  private var modelCache: (at: Date, models: [ProviderID: [String]], duration: TimeInterval)?
  /// Validade da lista de modelos de cada provedor.
  static let modelCacheDuration: TimeInterval = 300
  /// Com algum provedor sem resposta, a lista vale menos: consulta de novo logo.
  static let failedModelCacheDuration: TimeInterval = 30
  private let screenRelay = ScreenShareRelay()
  private var screenGeneration = 0

  /// Provedor de fora que leu a tela neste turno; vale por `screenNoticeDuration` (spec §9.5).
  @Published private(set) var screenSharedWith: ProviderID?
  static let screenNoticeDuration: Duration = .seconds(10)

  /// Ponte entre o runner (fora do ator principal) e o host, criada antes do `self`.
  private final class ScreenShareRelay: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@Sendable (ProviderID) -> Void)?
    func set(_ handler: @escaping @Sendable (ProviderID) -> Void) { lock.withLock { self.handler = handler } }
    func fire(_ provider: ProviderID) { lock.withLock { handler }?(provider) }
  }

  init(
    environment: any EngineEnvironment, process: any EngineProcess, http: any EngineHTTP,
    secrets: KeychainEngineSecrets, apple: any AppleTextGenerating, usage: (any UsageSource)?,
    stateDirectory: URL, clock: @Sendable @escaping () -> Date = Date.init,
    sleep: @Sendable @escaping (Duration) async -> Void, tools: (any ToolProvider)? = nil,
    mcp: MCPToolEndpoint? = nil, keyPresence: EngineKeyPresence? = nil,
    applePCC: any AppleTextGenerating = SystemAppleTextGenerator(cloud: true)
  ) {
    self.applePCC = applePCC
    self.keyPresence = keyPresence
    self.tools = tools
    mcpEndpoint = mcp
    mcpServer = mcp.map { LocalMCPServer(endpoint: $0) }
    let settings = EngineSettings.load(from: stateDirectory)
    self.settings = settings
    catalog = ModelCatalog(http: http, secrets: secrets, process: process)
    self.environment = environment
    self.process = process
    self.http = http
    self.secrets = secrets
    self.apple = apple
    self.usage = usage.map { GatedUsage(source: $0, clock: clock) }
    self.stateDirectory = stateDirectory
    ClaudeCodeDriver.removeLeftoverConfigs(in: stateDirectory)
    self.clock = clock
    self.sleep = sleep
    var ledger = Self.load(RestLedger.self, from: stateDirectory.appendingPathComponent(Self.ledgerFile))
      ?? RestLedger()
    ledger.dropIndefiniteRests()
    var state = Self.load(GateState.self, from: stateDirectory.appendingPathComponent(Self.gateFile))
      ?? GateState(levels: [:], standingGrants: [], completedKeys: [])
    // Os níveis de acesso vêm dos ajustes (tela Provedores).
    state.levels = settings.accessLevels
    gate = ActionGate(policy: SimpleActionPolicy(), state: state, now: clock)
    let relay = screenRelay
    runner = Self.makeRunner(
      drivers: [:], gate: gate, usage: self.usage, ledger: ledger, providers: [], clock: clock,
      sleep: sleep, tools: tools, relay: relay)
    relay.set { [weak self] provider in
      Task { @MainActor in self?.noteScreenShared(provider) }
    }
  }

  /// Publica o aviso de tela vista por modelo de fora e o apaga depois do prazo.
  func noteScreenShared(_ provider: ProviderID) {
    screenGeneration += 1
    let generation = screenGeneration
    screenSharedWith = provider
    Task { [weak self, sleep] in
      await sleep(Self.screenNoticeDuration)
      guard let self, self.screenGeneration == generation else { return }
      self.screenSharedWith = nil
    }
  }

  /// Detecta os provedores e remonta o executor com os drivers dos prontos. Driver de
  /// provedor que continua pronto (mesmo executável) é reaproveitado; o que sai é
  /// encerrado. Com um turno em andamento não faz nada (o turno segue com o executor
  /// que já tem).
  ///
  /// Chamadas simultâneas viram uma só execução por vez; a que chega no meio pede mais uma
  /// rodada, porque o estado pode ter mudado depois da leitura.
  func refresh() async {
    keyPresence?.invalidate()
    refreshedAt = nil
    if let refreshing {
      refreshAgain = true
      await refreshing.value
      return
    }
    let task = Task {
      let generation = shutdownGeneration
      repeat {
        refreshAgain = false
        await detectAndBuild()
      } while refreshAgain && generation == shutdownGeneration
      refreshing = nil
    }
    refreshing = task
    await task.value
  }

  private func detectAndBuild() async {
    let generation = shutdownGeneration
    // A tela Provedores vê o estado novo mesmo com um turno em andamento.
    let detected = await ProviderCatalog(environment: environment).detect()
    self.detected = detected.filter { Self.supported.contains($0.id) }
    guard activeTurns == 0 else { return }
    var next: [ProviderID: (key: String, driver: any ProviderDriver)] = [:]
    var usable: [DetectedProvider] = []
    for provider in detected where provider.availability == .ready {
      let key = provider.executable ?? ""
      if let kept = drivers[provider.id], kept.key == key {
        next[provider.id] = kept
      } else if let driver = await makeDriver(provider) {
        next[provider.id] = (key, driver)
      } else {
        continue
      }
      usable.append(provider)
    }
    var ledger = await runner.ledger
    // Um turno pode ter começado durante a espera: não troca o executor debaixo dele.
    // Os drivers novos ainda não iniciaram nada: são descartados (e os tokens, revogados).
    // O mesmo vale se o host foi encerrado no meio.
    guard activeTurns == 0, generation == shutdownGeneration else {
      for (id, entry) in next where drivers[id]?.key != entry.key { await entry.driver.shutdown() }
      return
    }
    let wasReady = Set(providers.map(\.id))
    if Set(usable.map(\.id)) != wasReady { modelCache = nil }
    let cutoff = clock().addingTimeInterval(-Self.authenticationRetry)
    for provider in usable {
      // Voltou a ficar pronto (login refeito): libera já; seguiu pronto: depois de um tempo.
      ledger.releaseAuthentication(
        for: provider.id,
        startedBefore: wasReady.contains(provider.id) && !newKeys.contains(provider.id) ? cutoff : nil)
    }
    newKeys = []
    let dropped = drivers.filter { id, old in next[id].map { $0.key != old.key } ?? true }
    drivers = next
    providers = usable
    refreshedAt = clock()
    runner = Self.makeRunner(
      drivers: next.mapValues(\.driver), gate: gate, usage: usage, ledger: ledger,
      providers: usable, clock: clock, sleep: sleep, tools: tools, relay: screenRelay)
    for (_, old) in dropped { await old.driver.shutdown() }
  }

  /// Modelos de cada provedor pronto, com cache de 5 min.
  func models() async -> [ProviderID: [String]] {
    if let cache = modelCache, clock().timeIntervalSince(cache.at) < cache.duration {
      return cache.models
    }
    var result: [ProviderID: [String]] = [:]
    let listed = providers
    await withTaskGroup(of: (ProviderID, [String]).self) { [catalog] group in
      for provider in listed { group.addTask { (provider.id, await catalog.models(for: provider)) } }
      for await (id, names) in group { result[id] = names }
    }
    // Provedores trocados no meio: consulta de novo depois.
    if listed == providers {
      let failed = result.values.contains(where: \.isEmpty)
      modelCache = (clock(), result, failed ? Self.failedModelCacheDuration : Self.modelCacheDuration)
    }
    return result
  }

  /// Opções do seletor da conversa: provedores ligados e prontos, com os modelos de cada um.
  func modelOptions() async -> [ModelRef] {
    if providers.isEmpty { await refresh() }
    let known = await models()
    return providers.filter { !settings.disabledProviders.contains($0.id) }.flatMap { provider in
      (known[provider.id] ?? []).map { ModelRef(provider: provider.id, model: $0, account: nil) }
    }
  }

  /// O que o seletor mostra apagado, com o motivo. APIs sem chave ficam só em Ajustes.
  func unavailableModels() -> [UnavailableModel] {
    let apis: Set<ProviderID> = [.openAI, .xai, .openRouter]
    return detected.filter { !apis.contains($0.id) }.compactMap { provider in
      let reason: UnavailableModel.Reason
      switch provider.availability {
      case .ready where !settings.disabledProviders.contains(provider.id): return nil
      case .ready: reason = .off
      case .needsLogin, .needsKey: reason = .login
      case .notInstalled: reason = .missing
      case .unavailable(let message): reason = .other(message)
      }
      return UnavailableModel(provider: provider.id, reason: reason)
    }
  }

  /// Grava os ajustes, aplica os níveis de acesso e força uma nova detecção.
  func update(_ settings: EngineSettings) async {
    self.settings = settings
    settings.save(to: stateDirectory)
    await gate.setLevels(settings.accessLevels)
    save(await gate.snapshot(), to: Self.gateFile)
    modelCache = nil
    await refresh()
  }

  /// Chave de API salva ou removida: vale já, mesmo que a anterior tenha sido recusada.
  func keyChanged(_ provider: ProviderID) async {
    newKeys.insert(provider)
    modelCache = nil
    await refresh()
  }

  /// "Procurar de novo": pergunta outra vez às ferramentas se há login.
  func recheck() async {
    for provider in detected { provider.executable.map(environment.forgetLogin) }
    await refresh()
  }

  /// Abre o login do provedor no navegador e confere, no fim, se valeu.
  func signIn(_ provider: ProviderID) async -> Bool {
    guard let executable = detected.first(where: { $0.id == provider })?.executable else { return false }
    await ProviderSignIn(process: process).run(provider, executable: executable)
    environment.forgetLogin(executable: executable)
    newKeys.insert(provider)
    await refresh()
    return detected.contains { $0.id == provider && $0.availability == .ready }
  }

  /// Permissões "Sempre para este bot", por agente.
  func standingGrants() async -> [String: [String]] { await gate.standingGrants() }

  func revokeGrants(_ agentID: String) async {
    await gate.revokeGrants(agentID)
    save(await gate.snapshot(), to: Self.gateFile)
  }

  /// Algum provedor pronto precisa da lista de modelos para resolver `"default"`.
  private var needsModelList: Bool {
    providers.contains {
      ModelRouter.needsConcreteModel.contains($0.id)
        && !ModelRouter.needsChosenModel.contains($0.id) && settings.defaultModel[$0.id] == nil
        && !settings.disabledProviders.contains($0.id)
    }
  }

  /// Detecção antes de um turno: pula se a última tem menos de 30 s e achou algum provedor.
  private func refreshIfStale() async {
    if let refreshedAt, !providers.isEmpty,
      clock().timeIntervalSince(refreshedAt) < Self.refreshCacheDuration
    { return }
    // Uma detecção em andamento já serve.
    if let refreshing { return await refreshing.value }
    await refresh()
  }

  /// Há provedor pronto e ligado. Antes da primeira detecção responde que sim: quem decide
  /// é o turno.
  var hasReadyProvider: Bool {
    detected.isEmpty
      || providers.contains {
        !settings.disabledProviders.contains($0.id)
          && (!ModelRouter.needsChosenModel.contains($0.id) || settings.defaultModel[$0.id] != nil)
      }
  }

  func refreshProviders() async { await refresh() }

  /// Encerra todos os drivers (o app-server do Codex). Chamado ao fechar o app.
  func shutdown() async {
    shutdownGeneration += 1
    refreshedAt = nil
    let all = drivers
    drivers = [:]
    providers = []
    let ledger = await runner.ledger
    runner = Self.makeRunner(
      drivers: [:], gate: gate, usage: usage, ledger: ledger, providers: [], clock: clock,
      sleep: sleep, tools: tools, relay: screenRelay)
    for (_, entry) in all { await entry.driver.shutdown() }
    mcpServer?.stop()
    ClaudeCodeDriver.removeLeftoverConfigs(in: stateDirectory)
  }

  /// Registro de descanso atual (para os testes).
  var currentLedger: RestLedger {
    get async { await runner.ledger }
  }

  /// Liga o servidor MCP (se ainda não estiver) e cria um token só deste driver.
  /// `nil` sem ferramentas ou se o servidor não subir: a CLI roda sem as ferramentas do Mac.
  private func makeMCPLink() async -> MCPLink? {
    guard tools != nil, let mcpServer, let mcpEndpoint else { return nil }
    await mcpServer.start()
    guard let url = mcpServer.url else { return nil }
    return MCPLink(url: url, token: await mcpEndpoint.newToken(), endpoint: mcpEndpoint)
  }

  private func makeDriver(_ provider: DetectedProvider) async -> (any ProviderDriver)? {
    switch provider.id {
    case .codex:
      guard let executable = provider.executable else { return nil }
      return CodexDriver(
        executable: executable, process: process, clock: clock, sleep: sleep,
        mcp: await makeMCPLink())
    case .claudeCode:
      guard let executable = provider.executable else { return nil }
      return ClaudeCodeDriver(
        executable: executable, process: process, clock: clock, mcp: await makeMCPLink(),
        stateDirectory: stateDirectory)
    case .antigravity:
      guard let executable = provider.executable else { return nil }
      return AntigravityDriver(executable: executable, process: process, mcp: await makeMCPLink())
    case .openAI, .xai, .openRouter, .ollama, .lmStudio:
      guard let base = OpenAICompatibleDriver.baseURL(for: provider.id) else { return nil }
      return OpenAICompatibleDriver(
        provider: provider.id, baseURL: base, http: http, secrets: secrets, clock: clock)
    case .appleOnDevice:
      return AppleEngineDriver(generator: apple)
    case .applePCC:
      return AppleEngineDriver(generator: applePCC, provider: .applePCC)
    default:
      // Gemini, Grok, Cursor, OpenCode, Anthropic e Google chegam nos próximos planos.
      return nil
    }
  }

  private static func makeRunner(
    drivers: [ProviderID: any ProviderDriver], gate: ActionGate, usage: GatedUsage?,
    ledger: RestLedger, providers: [DetectedProvider], clock: @Sendable @escaping () -> Date,
    sleep: @Sendable @escaping (Duration) async -> Void, tools: (any ToolProvider)?,
    relay: ScreenShareRelay
  ) -> TurnRunner {
    let windows = Dictionary(
      providers.map { ($0.id, $0.capabilities.contextWindowTokens) }, uniquingKeysWith: { first, _ in first })
    return TurnRunner(
      drivers: drivers, gate: gate, judge: nil, clock: clock, sleep: sleep,
      contextWindow: { windows[$0.provider] ?? 32_768 }, ledger: ledger, usage: usage,
      tools: tools, screenShared: { relay.fire($0) })
  }

  /// Monta o plano e roda o turno. O estado vai para o disco ao fim de cada turno.
  func send(
    _ text: String, agent: AgentRef, transcript: [TranscriptEntry], instructions: String = "",
    conversationID: String? = nil, userChoice: ModelRef?
  ) -> AsyncStream<EngineEvent> {
    let runner = runner
    let available = providers, known = detected
    let request = RouteRequest(
      text: text, agent: agent, isVoice: false, online: true, userChoice: userChoice)
    var router = ModelRouter(
      table: .default, triage: KeywordTriage(), overrides: [:], settings: settings)
    let fetchModels = needsModelList
    activeTurns += 1
    return AsyncStream { continuation in
      let task = Task { [weak self] in
        if fetchModels, let models = await self?.models() { router.models = models }
        if let plan = await router.plan(for: request, available: available) {
          for await event in runner.run(
            request, plan: plan, transcript: transcript, instructions: instructions,
            conversationID: conversationID) {
            continuation.yield(event)
          }
        } else {
          continuation.yield(.failed(Self.noPlanMessage(choice: userChoice, known: known)))
        }
        await self?.finishTurn(runner)
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  /// Modelo privado escolhido à mão e fora do ar: diz o motivo dele, não o geral.
  static func noPlanMessage(choice: ModelRef?, known: [DetectedProvider]) -> String {
    guard let choice, ModelRouter.privateProviders.contains(choice.provider) else { return noProviderMessage }
    var reason = "Ele não está pronto ou está desligado em Modelos de IA."
    if case .unavailable(let message)? = known.first(where: { $0.id == choice.provider })?.availability { reason = message }
    return "\(TurnRunner.name(choice)) não respondeu. \(reason) \(TurnRunner.stayedPrivate)"
  }

  static let noProviderMessage =
    "Nenhum provedor pronto para este pedido. Entre em uma conta em Ajustes, Modelos de IA, inicie o Ollama ou ative o Apple Intelligence."

  private func finishTurn(_ finished: TurnRunner) async {
    activeTurns -= 1
    let ledger = await finished.ledger
    let state = await gate.snapshot()
    save(ledger, to: Self.ledgerFile)
    save(state, to: Self.gateFile)
  }

  func respond(_ key: String, allow: Bool, always: Bool) async {
    await runner.respond(key, allow: allow, always: always)
  }

  func release(_ model: ModelRef) async {
    await runner.release(model)
  }

  // MARK: Estado em disco

  private static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(type, from: data)
  }

  /// Escrita atômica: arquivo temporário 0600 na mesma pasta e `rename`.
  private func save<T: Encodable>(_ value: T, to name: String) {
    guard let data = try? JSONEncoder().encode(value) else { return }
    let manager = FileManager.default
    try? manager.createDirectory(
      at: stateDirectory, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let destination = stateDirectory.appendingPathComponent(name)
    let temporary = stateDirectory.appendingPathComponent(".\(name).\(UUID().uuidString).tmp")
    guard
      manager.createFile(
        atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600])
    else { return }
    if rename(temporary.path, destination.path) != 0 { try? manager.removeItem(at: temporary) }
  }
}

extension EngineHost: EngineChatHosting {
  func turn(
    _ text: String, agent: AgentRef, transcript: [TranscriptEntry], instructions: String,
    conversationID: String?, userChoice: ModelRef?
  ) async -> AsyncStream<EngineEvent> {
    await refreshIfStale()
    return send(
      text, agent: agent, transcript: transcript, instructions: instructions,
      conversationID: conversationID, userChoice: userChoice)
  }
}

extension EngineHost {
  private static var created: EngineHost?

  /// O host do app, criado no primeiro uso: processos e rede reais, chaves no Keychain,
  /// Codex como fonte de uso. Chat, tela Provedores e encerramento usam este mesmo host.
  static var shared: EngineHost {
    if let created { return created }
    let host = makeProduction()
    created = host
    return host
  }

  /// O host do app já existe (há o que encerrar).
  static var isRunning: Bool { created != nil }

  /// Encerra os drivers do host do app, se ele chegou a ser criado (ao fechar o app).
  static func shutdownAll() async {
    await created?.shutdown()
  }

  private static func makeProduction() -> EngineHost {
    let secrets = KeychainEngineSecrets()
    let keyPresence = EngineKeyPresence { secrets.hasKey(for: $0) }
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return EngineHost(
      environment: SystemEngineEnvironment(
        hasKey: { keyPresence.hasKey($0) },
        apple: AppleModelProbe(
          pccEntitled: { AppleChatEligibility.ownSignatureHasPCCEntitlement() },
          modelProblem: { AppleModelStatus.modelProblem() },
          pccProblem: { AppleModelStatus.pccProblem() })),
      process: SystemEngineProcess(), http: SystemEngineHTTP(), secrets: secrets,
      apple: SystemAppleTextGenerator(),
      usage: CodexEngineUsage(timeout: usageFetchTimeout),
      stateDirectory: base.appendingPathComponent("Sieghart/Engine"),
      sleep: { try? await Task.sleep(for: $0) }, tools: MacToolCatalog.production(),
      mcp: MCPToolEndpoint(), keyPresence: keyPresence)
  }
}
