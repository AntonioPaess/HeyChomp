import Combine
import Foundation

/// O que a tela Provedores precisa do host do motor (e o que os testes simulam).
@MainActor protocol EngineHostControlling: AnyObject {
  /// Provedores que o app sabe usar, prontos ou não, na última detecção.
  var detected: [DetectedProvider] { get }
  var settings: EngineSettings { get }
  func refresh() async
  func models() async -> [ProviderID: [String]]
  /// `false` quando a mudança vale agora mas não foi para o disco.
  @discardableResult func update(_ settings: EngineSettings) async -> Bool
  func keyChanged(_ provider: ProviderID) async
  func signIn(_ provider: ProviderID) async -> Bool
  /// Detecta de novo sem usar respostas guardadas.
  func recheck() async
  /// Ferramentas liberadas para sempre, por agente.
  func standingGrants() async -> [String: [String]]
  @discardableResult func revokeGrants(_ agentID: String) async -> Bool
  /// Memória de qual modelo é melhor para cada trabalho.
  var guide: ModelGuide { get }
  var canResearch: Bool { get }
  var researching: Bool { get }
  var researchProblem: String? { get }
  func research() async -> Bool
  /// Ensaio: o próximo modelo chamado falha como se tivesse chegado ao limite.
  var rehearsingLimit: Bool { get }
  func rehearseLimit(_ on: Bool)
}

/// Escrita das chaves de API. Não há leitura: a chave nunca volta para a tela.
protocol EngineSecretsWriting: Sendable {
  func hasKey(for provider: ProviderID) -> Bool
  func save(_ key: String, for provider: ProviderID) throws
  func remove(for provider: ProviderID) throws
}

extension EngineHostControlling {
  func recheck() async { await refresh() }
  var rehearsingLimit: Bool { false }
  func rehearseLimit(_ on: Bool) {}
}

extension KeychainEngineSecrets: EngineSecretsWriting {}
extension EngineHost: EngineHostControlling {}

/// O modelo que o Chomp usa hoje em um tipo de trabalho, e por quê.
struct ModelGuideRow: Identifiable, Equatable {
  let work: WorkKind
  let model: String
  let reason: String
  let source: URL?
  var id: WorkKind { work }

  static func title(_ work: WorkKind) -> String {
    switch work {
    case .quick: tr("Pedido rápido", "Quick request")
    case .everyday: tr("Dia a dia", "Everyday")
    case .hard: tr("Raciocínio difícil", "Hard reasoning")
    case .code: tr("Código", "Code")
    case .research: tr("Pesquisa", "Research")
    case .writing: tr("Escrita", "Writing")
    }
  }
}

/// Quem paga pelo uso; agrupa a lista de provedores e o menu de modelos.
enum ProviderCost: CaseIterable {
  case subscription, apiKey, appleCloud, onDevice

  static func of(_ id: ProviderID) -> Self {
    switch id {
    case .openAI, .anthropic, .google, .xai, .openRouter: .apiKey
    case .applePCC: .appleCloud
    case .ollama, .lmStudio, .appleOnDevice: .onDevice
    default: .subscription
    }
  }
}

struct ProviderRow: Identifiable, Equatable {
  let id: ProviderID
  let title: String
  let state: String
  let enabled: Bool
  let needsKey: Bool
  let hasKey: Bool
  let models: [String]
  let defaultModel: String?
  var canSignIn = false
}

@MainActor final class ProvidersViewModel: ObservableObject {
  static let keyProviders: Set<ProviderID> = [.openAI, .xai, .openRouter]
  static var chooseModel: String { tr("Escolha um modelo", "Choose a model") }
  static var emptyKeyMessage: String { tr("A chave está vazia.", "The key is empty.") }
  static var keychainMessage: String { tr("Não foi possível acessar o Keychain.", "Couldn't access the Keychain.") }

  @Published private(set) var rows: [ProviderRow] = []
  @Published private(set) var accessLevels: [String: AccessLevel] = [:]
  @Published private(set) var grants: [String: [String]] = [:]
  /// A última mudança de acesso não foi para o disco: ao reabrir, voltaria a anterior.
  @Published private(set) var accessNotSaved = false
  @Published private(set) var loading = false
  @Published private(set) var guideRows: [ModelGuideRow] = []
  @Published private(set) var guideDate: Date?
  @Published private(set) var researching = false
  @Published private(set) var researchProblem: String?
  @Published private(set) var canResearch = false
  @Published private(set) var rehearsing = false
  /// Provedor com a página de login aberta no navegador.
  @Published private(set) var signingIn: ProviderID?
  @Published private(set) var signInMessage: [ProviderID: String] = [:]
  private var signInTask: Task<Bool, Never>?
  static var signInFailed: String { tr("Não deu para confirmar a entrada. Tente de novo.", "Couldn't confirm the sign-in. Try again.") }
  @Published var engineOn: Bool {
    didSet { defaults.set(engineOn, forKey: CompanionPreferences.useAgentEngineKey); if defaults === UserDefaults.standard { GroupWorker.connect() } }
  }

  private let host: any EngineHostControlling
  private let secrets: any EngineSecretsWriting
  private let defaults: UserDefaults

  init(host: any EngineHostControlling, secrets: any EngineSecretsWriting, defaults: UserDefaults) {
    self.host = host
    self.secrets = secrets
    self.defaults = defaults
    engineOn = defaults.bool(forKey: CompanionPreferences.useAgentEngineKey)
    accessLevels = host.settings.accessLevels
  }

  static func production() -> ProvidersViewModel {
    ProvidersViewModel(host: EngineHost.shared, secrets: KeychainEngineSecrets(), defaults: .standard)
  }

  /// Detecta de novo e remonta a lista.
  func load(again: Bool = false) async {
    loading = true
    rehearsing = host.rehearsingLimit
    if again { await host.recheck() } else { await host.refresh() }
    // Quem está conectado aparece logo; a lista de modelos vem depois, pela rede.
    if rows.isEmpty { show([:]) }
    await rebuild()
    loading = false
  }

  func rehearseLimit() {
    host.rehearseLimit(!host.rehearsingLimit)
    rehearsing = host.rehearsingLimit
  }

  /// Um login por vez; cancelar fecha a espera sem mensagem de erro.
  func signIn(_ id: ProviderID) async {
    guard signingIn == nil else { return }
    signingIn = id
    signInMessage[id] = nil
    let task = Task { [host] in await host.signIn(id) }
    signInTask = task
    let entered = await task.value
    if !entered, !task.isCancelled { signInMessage[id] = Self.signInFailed }
    signInTask = nil
    signingIn = nil
    await rebuild()
  }

  func cancelSignIn() { signInTask?.cancel() }

  func setEnabled(_ id: ProviderID, _ on: Bool) async {
    var settings = host.settings
    if on { settings.disabledProviders.remove(id) } else { settings.disabledProviders.insert(id) }
    await apply(settings)
  }

  /// Grava a chave no Keychain. Devolve a mensagem de erro, ou `nil` se deu certo.
  func saveKey(_ id: ProviderID, _ key: String) async -> String? {
    let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return Self.emptyKeyMessage }
    do { try secrets.save(trimmed, for: id) } catch { return Self.keychainMessage }
    await keyChanged(id)
    return nil
  }

  @discardableResult
  func removeKey(_ id: ProviderID) async -> String? {
    do { try secrets.remove(for: id) } catch { return Self.keychainMessage }
    await keyChanged(id)
    return nil
  }

  private func keyChanged(_ id: ProviderID) async {
    loading = true
    await host.keyChanged(id)
    await rebuild()
    loading = false
  }

  /// Retira o "Sempre para este bot" de todas as ferramentas do agente.
  func revokeGrants(_ agent: LocalChatPersona) async {
    accessNotSaved = !(await host.revokeGrants(agent.rawValue))
    grants = await host.standingGrants()
  }

  func setDefaultModel(_ id: ProviderID, _ model: String) async {
    var settings = host.settings
    // Vazio volta ao padrão da conta.
    settings.defaultModel[id] = model.isEmpty ? nil : model
    await apply(settings)
  }

  func access(_ agent: LocalChatPersona) -> AccessLevel { accessLevels[agent.rawValue] ?? .askAlways }

  func setAccess(_ agent: LocalChatPersona, _ level: AccessLevel) async {
    var settings = host.settings
    settings.accessLevels[agent.rawValue] = level
    await apply(settings)
  }

  private func apply(_ settings: EngineSettings) async {
    accessNotSaved = !(await host.update(settings))
    await rebuild()
  }

  /// Refaz a pesquisa agora, sem esperar a semana.
  func research() async {
    guard !researching else { return }
    researching = true
    _ = await host.research()
    showGuide()
  }

  /// Mostra só quem pode responder agora: provedor desligado ou fora do ar não aparece como escolhido.
  private func showGuide() {
    let guide = host.guide
    let usable = Set(host.detected.filter { $0.availability == .ready }.map(\.id))
      .subtracting(host.settings.disabledProviders)
    guideRows = WorkKind.allCases.compactMap { work in
      guard let model = guide.order(for: work).first(where: { usable.contains($0.provider) }),
        let pick = guide.picks[work]?.first(where: { $0.model == model })
      else { return nil }
      return ModelGuideRow(
        work: work, model: "\(TurnRunner.providerName(model.provider)), \(ModelName.title(model))",
        reason: tr(pick.reason, pick.english ?? pick.reason), source: pick.source.flatMap(URL.init(string:)))
    }
    guideDate = guide.updatedAt
    researching = host.researching
    researchProblem = host.researchProblem
    canResearch = host.canResearch
  }

  private func rebuild() async {
    showGuide()
    let models = await host.models()
    accessLevels = host.settings.accessLevels
    grants = await host.standingGrants()
    show(models)
  }

  private func show(_ models: [ProviderID: [String]]) {
    let settings = host.settings
    rows = host.detected.map { provider in
      // "default" é o padrão da conta: a tela o mostra como opção vazia.
      let choices = (models[provider.id] ?? []).filter { $0 != "default" }
      return ProviderRow(
        id: provider.id, title: TurnRunner.providerName(provider.id),
        state: provider.availability == .ready && Self.keyProviders.contains(provider.id)
          && settings.defaultModel[provider.id] == nil
          ? Self.chooseModel : Self.state(provider.availability),
        enabled: !settings.disabledProviders.contains(provider.id),
        needsKey: Self.keyProviders.contains(provider.id),
        hasKey: Self.keyProviders.contains(provider.id) && secrets.hasKey(for: provider.id),
        models: choices, defaultModel: settings.defaultModel[provider.id],
        canSignIn: provider.availability == .needsLogin
          && ProviderSignIn.supported.contains(provider.id))
    }
  }

  static func state(_ availability: ProviderAvailability) -> String {
    switch availability {
    case .ready: tr("Pronto", "Ready")
    case .needsLogin: tr("Falta entrar na conta", "Needs sign-in")
    case .needsKey: tr("Falta a chave", "Needs a key")
    case .notInstalled: tr("Não instalado", "Not installed")
    case .unavailable(let message): message
    }
  }

  static func explanation(_ level: AccessLevel, _ en: Bool = false) -> String {
    switch level {
    case .askAlways: en ? "asks before everything, even reading" : "pede antes de tudo, até de ler"
    case .readAllowed: en ? "reads alone, asks before changing" : "lê sozinho, pede para mudar"
    case .allowed: en ? "works alone, except as noted below" : "age sozinho, com a exceção abaixo"
    }
  }

  static func title(_ level: AccessLevel, _ en: Bool = false) -> String {
    switch level {
    case .askAlways: en ? "Always ask" : "Só perguntar"
    case .readAllowed: en ? "Can read" : "Liberado para leitura"
    case .allowed: en ? "Allowed" : "Liberado"
    }
  }
}
