import Combine
import Foundation

struct LocalChatMessageFocus: Equatable {
    let chatID: String
    let messageID: String
    let token = UUID()
}

@MainActor final class LocalChatViewModel: ObservableObject {
    @Published private(set) var conversations: [LocalChatConversation] = []
    @Published private(set) var selectedID: String?
    @Published private(set) var readiness: LocalChatReadiness = .unavailable("Checking the Apple model…")
    @Published private(set) var configuration: AppleChatConfiguration
    @Published private(set) var modelName: String
    let github: AdaGitHubViewModel
    @Published private(set) var loading = false
    @Published private(set) var generatingID: String? {
        didSet { if generatingID == nil, let done = oldValue, !waiting.isEmpty { Task { [weak self] in self?.sendWaiting(after: done) } } }
    }
    /// O que a pessoa escreveu com uma resposta em andamento: vai na ordem, assim que ela termina.
    @Published private(set) var waiting: [String: [String]] = [:]
    @Published private(set) var generationStartedAt: Date?
    /// O que o agente da resposta em andamento está fazendo.
    @Published private(set) var gesture = WorkGesture.thinking
    private lazy var gestureHold = GestureHold { [weak self] next in if self?.gesture != next { self?.gesture = next } }
    @Published private(set) var states: [String: CodingAgentState] = [:]
    @Published private(set) var submitted: [String: UUID] = [:]
    @Published private(set) var failures: [String: UUID] = [:]
    @Published private(set) var attachments: [String: [CompanionDocument]] = [:]
    /// Os arquivos do pedido em andamento: voltam para o campo se a resposta não vier.
    private var flying: [String: [CompanionDocument]] = [:]
    /// Os arquivos de cada mensagem que espera a vez, na ordem de `waiting`.
    private var parked: [String: [[CompanionDocument]]] = [:]
    func waitingFiles(_ index: Int, in id: String) -> String? {
        guard let files = parked[id], files.indices.contains(index), !files[index].isEmpty else { return nil }
        return files[index].map(\.name).joined(separator: " · ")
    }
    private func land(_ id: String) { if let back = flying.removeValue(forKey: id), !back.isEmpty { attachments[id] = back + (attachments[id] ?? []) } }
    /// Arquivos ainda sendo lidos ou transcritos, por conversa.
    @Published private(set) var attaching: [String: Int] = [:]
    private let files: AttachmentStore
    private let documentEngine: any DocumentAnswering = AppleDocumentAnswerService()
    @Published var drafts: [String: String] = [:]
    /// Modelo escolhido por conversa no motor de agentes; sem entrada, o motor escolhe ("Automático").
    @Published private(set) var engineChoice: [String: ModelRef] = [:]
    @Published private(set) var engineModels: [ModelRef] = []
    @Published private(set) var unavailableModels: [UnavailableModel] = []
    static let engineChoiceKey = "engine.chatModels"
    @Published var notice: String? { didSet { noticeDetail = nil } }
    @Published private(set) var noticeDetail: String?
    @Published private(set) var messageFocus: LocalChatMessageFocus?
    var artifactLibrary: CompanionArtifactLibrary?
    private var generator: any LocalChatGenerating
    /// Refaz o gerador quando a preferência do motor muda; `nil` mantém sempre o mesmo.
    private let makeGenerator: (@MainActor () -> any LocalChatGenerating)?
    private var engineEnabled = false
    private var preferenceObserver: AnyCancellable?
    private let store: any LocalChatStoring
    private let defaults: UserDefaults?
    private var loaded = false
    private var canPersist = false
    private var preparation: Task<Void, Never>?
    private var generation: Task<Void, Never>?
    private var deadlineTask: Task<Void, Never>?
    private var responseTimeout: Duration?
    private var pendingTurn: (chat: String, user: LocalChatMessage, reply: LocalChatMessage, previousReply: LocalChatMessage?)?
    var awakeStatusProvider: (@MainActor () -> KeepAwakeViewModel?)?
    var screenRetryHandler: (@MainActor (String, String, ScreenSelection?) async -> String?)?
    var spatialCancellationHandler: (@MainActor (String, UUID) -> Void)?
    var generationIdentifier: UUID? { runID }
    private var screenSelections: [String: ScreenSelection] = [:]
    private var runID: UUID?
    private var snapshotTask: Task<Void, Never>?
    private var pendingSnapshot: (chat: String, message: String, text: String)?

    init(generator: any LocalChatGenerating, store: any LocalChatStoring = MemoryLocalChatStore(),
         configuration: AppleChatConfiguration = .init(), github: AdaGitHubViewModel? = nil, defaults: UserDefaults? = nil,
         responseTimeout: Duration? = .seconds(45), makeGenerator: (@MainActor () -> any LocalChatGenerating)? = nil,
         files: AttachmentStore = .shared) {
        self.files = files
        self.makeGenerator = makeGenerator
        self.generator = generator; self.store = store
        self.responseTimeout = responseTimeout
        self.github = github ?? AdaGitHubViewModel(); self.defaults = defaults
        let mode = defaults?.string(forKey: "ada.apple.mode").flatMap(AppleChatMode.init(rawValue:)) ?? configuration.mode
        let reasoning = defaults?.string(forKey: "ada.apple.reasoning").flatMap(AppleChatReasoning.init(rawValue:)) ?? configuration.reasoning
        let selection = AppleChatConfiguration(mode: mode, reasoning: reasoning)
        self.configuration = selection
        generator.configure(selection); modelName = generator.modelName
        if let saved = defaults?.data(forKey: Self.engineChoiceKey) {
            engineChoice = (try? JSONDecoder().decode([String: ModelRef].self, from: saved)) ?? [:]
        }
        connectEngine()
        guard makeGenerator != nil, let defaults else { return }
        engineEnabled = defaults.bool(forKey: CompanionPreferences.useAgentEngineKey)
        preferenceObserver = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .sink { [weak self] _ in Task { @MainActor in self?.followEnginePreference() } }
    }
    /// A preferência vale sem reabrir o app. Um turno em andamento termina no gerador antigo.
    private func followEnginePreference() {
        guard let makeGenerator, let defaults, generatingID == nil else { return }
        let enabled = defaults.bool(forKey: CompanionPreferences.useAgentEngineKey)
        guard enabled != engineEnabled else { return }
        engineEnabled = enabled
        generator = makeGenerator(); responseTimeout = Self.responseTimeout(for: generator)
        generator.configure(configuration); connectEngine()
        readiness = generator.readiness; modelName = generator.modelName
        if usesEngine { Task { await refreshEngine() } }
    }
    /// Detecta os provedores do motor e atualiza a prontidão mostrada.
    private func refreshEngine() async {
        guard let engine = generator as? EngineChatGenerator else { return }
        await engine.refreshProviders()
        guard engine === generator else { return }
        readiness = engine.readiness
        // A primeira lista leva segundos: já fica pronta para quando o menu abrir.
        unavailableModels = engine.unavailableModels()
        engineModels = await engine.modelOptions()
    }
    var usesEngine: Bool { generator is EngineChatGenerator }
    private func connectEngine() {
        (generator as? EngineChatGenerator)?.userChoice = { [weak self] chatID in self?.engineChoice[chatID] }
        (generator as? EngineChatGenerator)?.onGesture = { [weak self] next in if self?.generatingID != nil { self?.gestureHold.set(next) } }
    }
    func chooseEngineModel(_ model: ModelRef?, for id: String) { engineChoice[id] = model; saveEngineChoice() }
    private func saveEngineChoice() {
        defaults?.set(try? JSONEncoder().encode(engineChoice), forKey: Self.engineChoiceKey)
    }
    func loadEngineModels() async {
        guard let engine = generator as? EngineChatGenerator else { return }
        // Detecta de novo: a pessoa pode ter aberto o Ollama ou entrado numa conta.
        await engine.refreshProviders()
        unavailableModels = engine.unavailableModels()
        engineModels = await engine.modelOptions()
    }
    static func production(defaults: UserDefaults = .standard) -> LocalChatViewModel {
        let service = AdaGitHubContext()
        GitHubTools.live = service
        let make: @MainActor () -> any LocalChatGenerating = { makeGenerator(github: service, defaults: defaults) }
        let generator = make()
        return LocalChatViewModel(generator: generator, store: JSONLocalChatStore(),
            github: AdaGitHubViewModel(service: service), defaults: defaults, responseTimeout: responseTimeout(for: generator), makeGenerator: make)
    }
    /// Com `useAgentEngine` desligado (padrão) devolve o gerador de sempre; ligado, o do motor de agentes.
    static func makeGenerator(github: AdaGitHubContext?, defaults: UserDefaults,
                              engine: () -> any LocalChatGenerating = { EngineChatGenerator.production() }) -> any LocalChatGenerating {
        defaults.bool(forKey: CompanionPreferences.useAgentEngineKey) ? engine() : AppleLocalChatEngine(github: github)
    }
    /// 45 s como sempre; o motor de agentes (esperas de reset, CLIs lentas) fica sem prazo fixo e só para pelo usuário.
    static func responseTimeout(for generator: any LocalChatGenerating) -> Duration? {
        generator is EngineChatGenerator ? nil : .seconds(45)
    }
    static func isolated() -> LocalChatViewModel { LocalChatViewModel(generator: UnavailableLocalChatEngine()) }
    var selected: LocalChatConversation? { conversations.first { $0.id == selectedID } }
    var state: CodingAgentState { selectedID.flatMap { states[$0] } ?? .ready }
    var draft: String {
        get { selectedID.flatMap { drafts[$0] } ?? "" }
        set { if let selectedID { drafts[selectedID] = newValue } }
    }
    var canSend: Bool { selectedID != nil && readiness.available && generatingID == nil && attaching[selectedID ?? ""] == nil && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || bareFiles(selectedID ?? "")) }
    /// Com o motor, dá para mandar só os arquivos.
    private func bareFiles(_ id: String) -> Bool { usesEngine && attachments[id]?.isEmpty == false }
    func prepare() async {
        followEnginePreference()
        readiness = generator.readiness; modelName = generator.modelName
        if usesEngine { Task { await refreshEngine() } }
        guard !loaded else { return }
        if let preparation { await preparation.value; return }
        loading = true
        let task = Task { [weak self] in
            guard let self else { return }
            do {
                conversations = try await store.load(); canPersist = true
                // Older builds put all requests in Ada's room. Preserve those
                // histories while correcting chats started with a Chomp utility.
                for index in conversations.indices where conversations[index].persona == .ada {
                    let questions = conversations[index].messages.filter { $0.role == .user }
                    if let first = questions.first, CompanionConversationRouting.isGeneralUtility(first.text) {
                        conversations[index].persona = .sig
                    }
                }
                selectedID = conversations.first?.id
            } catch {
                showNotice("Local history could not be read. The original file is preserved.", detail: error.localizedDescription)
            }
            loaded = true; loading = false
        }
        preparation = task; await task.value; preparation = nil
        // Opening Ada restores only a previously saved Chomp connection. New
        // credentials still require the explicit GitHub settings action.
        await github.restore()
    }
    func configure(mode: AppleChatMode? = nil, reasoning: AppleChatReasoning? = nil) {
        guard generatingID == nil else { notice = "Stop the current reply before changing Ada's model."; return }
        var next = configuration
        if let mode { next.mode = mode }; if let reasoning { next.reasoning = reasoning }
        configuration = next; generator.configure(next)
        defaults?.set(next.mode.rawValue, forKey: "ada.apple.mode")
        defaults?.set(next.reasoning.rawValue, forKey: "ada.apple.reasoning")
        readiness = generator.readiness; modelName = generator.modelName
    }
    @discardableResult func create(_ persona: LocalChatPersona = .sig) async -> String? {
        await prepare()
        guard conversations.count < JSONLocalChatStore.maximumConversations else { notice = "You have too many local chats. Delete a chat before creating another."; return nil }
        let chat = LocalChatConversation(persona: persona, title: "Chat with " + persona.title)
        conversations.insert(chat, at: 0); selectedID = chat.id; states[chat.id] = .ready
        await persist(); return chat.id
    }
    /// Uma conversa nova com tudo até esta mensagem. A original fica como está.
    @discardableResult func fork(_ id: String, at messageID: String) async -> String? {
        guard conversations.count < JSONLocalChatStore.maximumConversations else { notice = "You have too many local chats. Delete a chat before creating another."; return nil }
        guard let source = conversations.first(where: { $0.id == id }), let end = source.messages.firstIndex(where: { $0.id == messageID }) else { return nil }
        var chat = LocalChatConversation(persona: source.persona, title: source.title)
        // Nome novo em cada fala, para as duas conversas não se misturarem no iCloud. O que é de saúde continua só neste Mac.
        chat.messages = source.messages[...end].map { var line = $0; line.id = UUID().uuidString; line.handoff = nil; line.utilityReceipt = nil; return line }
        conversations.insert(chat, at: 0); selectedID = chat.id; messageFocus = nil; states[chat.id] = .ready
        if let choice = engineChoice[id] { chooseEngineModel(choice, for: chat.id) }
        await persist(); return chat.id
    }
    func select(_ id: String) { if conversations.contains(where: { $0.id == id }) { messageFocus = nil; selectedID = id } }
    func canSaveReply(_ messageID: String, in chatID: String) -> Bool {
        guard artifactLibrary != nil, let conversation = conversations.first(where: { $0.id == chatID }),
              let message = conversation.messages.first(where: { $0.id == messageID }), message.role == .assistant,
              !(conversation.messages.last?.id == messageID && (generatingID == chatID || states[chatID] == .failed || states[chatID] == .interrupted)) else { return false }
        return !CompanionArtifactLibrary.replyText(message.text).isEmpty
    }
    @discardableResult func saveReply(_ messageID: String, in chatID: String, codeBlock: Int? = nil) -> CompanionArtifact? {
        guard canSaveReply(messageID, in: chatID), let library = artifactLibrary,
              let conversation = conversations.first(where: { $0.id == chatID }),
              let message = conversation.messages.first(where: { $0.id == messageID }) else { return nil }
        let result = library.saveReply(message, in: conversation, codeBlock: codeBlock)
        notice = result != nil ? "Saved to your library." : (library.issue ?? "This reply could not be saved.")
        return result
    }
    @discardableResult func revealSource(of artifact: CompanionArtifact) -> Bool {
        guard let chatID = artifact.sourceChatID, let messageID = artifact.sourceMessageID,
              let conversation = conversations.first(where: { $0.id == chatID }),
              conversation.messages.contains(where: { $0.id == messageID && $0.role == .assistant }) else {
            notice = "The original chat is no longer available. Your saved result is preserved."
            return false
        }
        selectedID = chatID; messageFocus = .init(chatID: chatID, messageID: messageID)
        return true
    }
    func matchingConversations(_ query: String = "", archived: Bool = false, persona: LocalChatPersona? = nil) -> [LocalChatConversation] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return conversations.filter { chat in
            (chat.archived == true) == archived && (persona == nil || chat.persona == persona) &&
            (term.isEmpty || ([chat.title] + chat.messages.map(\.text)).contains { $0.localizedStandardContains(term) })
        }.sorted { a, b in
            if (a.pinned == true) != (b.pinned == true) { return a.pinned == true }
            return a.updatedAt > b.updatedAt
        }
    }
    func setPinned(_ id: String, _ value: Bool) async {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].pinned = value; await persist()
    }
    func setArchived(_ id: String, _ value: Bool) async {
        guard generatingID != id, let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].archived = value; await persist()
    }
    @discardableResult func openPersona(_ persona: LocalChatPersona) async -> String? {
        await prepare()
        if let chat = matchingConversations(persona: persona).first { select(chat.id); return chat.id }
        return await create(persona)
    }
    // MARK: iCloud

    /// A pessoa apagou estas conversas aqui; ligado ao iCloud.
    var onDelete: (@MainActor ([LocalChatConversation]) -> Void)?
    /// A pergunta a quem pode usar a saúde só sai daqui depois da resposta, quando dá para saber se usou.
    private func mayUseHealth(_ persona: LocalChatPersona) -> Bool { persona == .rita || (persona == .sig && HealthViewModel.shared.teamUses) }
    /// O pedido que está sendo respondido agora em uma conversa particular com alguém da equipe.
    var workNow: MacNow.Work? {
        guard let id = generatingID, let talk = conversations.first(where: { $0.id == id }) else { return nil }
        return MacNow.Work(who: talk.persona.rawValue, name: talk.persona.title, talk: "agent/\(TalkCloud.name(talk.persona.rawValue))/\(id)", text: talk.messages.last { $0.role == .user }?.text, step: nil, since: .now)
    }
    var workHoldsHealth: Bool { conversations.first { $0.id == generatingID }?.messages.contains { $0.stays == true } == true }
    /// As conversas sem a resposta que ainda está sendo escrita. `nil` enquanto o histórico não abriu.
    var settled: [LocalChatConversation]? { loaded && canPersist ? conversations.map(finished) : nil }
    private func finished(_ chat: LocalChatConversation) -> LocalChatConversation {
        var value = chat
        if states[chat.id] == .working, value.messages.last?.role == .assistant { value.messages.removeLast(); if mayUseHealth(chat.persona), value.messages.last?.role == .user { value.messages.removeLast() } }
        return value
    }
    /// Falas que chegaram de outro aparelho, no lugar delas pela hora. Devolve as que ficaram guardadas aqui.
    func take(_ new: [CloudLine], removing gone: Set<String>) -> Set<String>? {
        guard loaded, canPersist else { return new.isEmpty && gone.isEmpty ? [] : nil }
        var taken: Set<String> = [], touched = false, ended: [LocalChatConversation] = [], droppedAttachments: [ChatAttachment] = []
        for index in conversations.indices where conversations[index].id != generatingID && conversations[index].messages.contains(where: { gone.contains($0.id) }) {
            let before = conversations[index]
            droppedAttachments += before.messages.filter { gone.contains($0.id) }.flatMap { $0.attachments ?? [] }
            conversations[index].messages.removeAll { gone.contains($0.id) }
            if conversations[index].messages.isEmpty { ended.append(before) }
            touched = true
        }
        for line in new {
            let parts = line.talk.split(separator: "/", maxSplits: 2).map(String.init)
            guard parts.count == 3, let persona = GroupWorker.persona(parts[1]), parts[2] != generatingID else { continue }
            var index = conversations.firstIndex { $0.id == parts[2] }
            if index == nil {
                guard conversations.count < JSONLocalChatStore.maximumConversations else { continue }
                conversations.insert(LocalChatConversation(id: parts[2], persona: persona, title: "Chat with " + persona.title, createdAt: line.date, updatedAt: line.date), at: 0)
                states[parts[2]] = .ready; index = 0
            }
            guard let index else { continue }
            taken.insert(line.id)
            guard !conversations[index].messages.contains(where: { $0.id == line.id }) else { continue }
            var text = line.text
            while text.utf8.count > 16_384 { text = String(text.prefix(text.count * 9 / 10)) }
            var message = LocalChatMessage(id: line.id, role: line.who == CloudLine.you ? .user : .assistant, text: text, date: line.date)
            message.answeredBy = line.by
            if ReadAloud.isPrivateSource(line.by) { message.stays = true }
            let place = (conversations[index].messages.lastIndex { $0.date <= line.date } ?? -1) + 1
            conversations[index].messages.insert(message, at: place)
            // Deixa lugar para continuar por aqui.
            let extra = conversations[index].messages.count - (JSONLocalChatStore.maximumMessages - 40)
            if extra > 0 {
                droppedAttachments += conversations[index].messages.prefix(extra).flatMap { $0.attachments ?? [] }
                conversations[index].messages.removeFirst(extra)
            }
            if conversations[index].title == "Chat with " + persona.title, let first = conversations[index].messages.first(where: { $0.role == .user }) { conversations[index].title = String(first.text.prefix(70)) }
            conversations[index].updatedAt = max(conversations[index].updatedAt, line.date)
            touched = true
        }
        removeUnreferencedAttachments(droppedAttachments)
        if !ended.isEmpty { Self.deleted?(ended); Task { await remove(Set(ended.map(\.id))) } }
        else if touched { Task { await persist() } }
        return taken
    }

    func delete(_ id: String) async { await delete([id]) }
    /// Quem guarda um resumo das conversas apaga o seu; ligado pelo app.
    static var deleted: (@MainActor ([LocalChatConversation]) -> Void)?
    /// Apaga várias de uma vez, com uma só gravação.
    func delete(_ ids: Set<String>) async {
        guard !ids.isEmpty else { return }
        if let generatingID, ids.contains(generatingID) { stop() }
        onDelete?(conversations.filter { ids.contains($0.id) })
        Self.deleted?(conversations.filter { ids.contains($0.id) })
        await remove(ids)
    }
    private func remove(_ ids: Set<String>) async {
        let removedAttachments = conversations
            .filter { ids.contains($0.id) }
            .flatMap { $0.messages.flatMap { $0.attachments ?? [] } }
        conversations.removeAll { ids.contains($0.id) }
        removeUnreferencedAttachments(removedAttachments)
        for id in ids {
            drafts[id] = nil; attachments[id] = nil; flying[id] = nil; parked[id] = nil; waiting[id] = nil; submitted[id] = nil; failures[id] = nil; states[id] = nil
            screenSelections[id] = nil; engineChoice[id] = nil
        }
        saveEngineChoice()
        if let selectedID, ids.contains(selectedID) { self.selectedID = matchingConversations().first?.id }
        await persist()
    }
    /// Remove do `AttachmentStore` apenas anexos cujo `file` não permanece referenciado por nenhuma conversa restante.
    private func removeUnreferencedAttachments(_ candidates: [ChatAttachment]) {
        guard !candidates.isEmpty else { return }
        let keptFiles = Set(conversations.flatMap { $0.messages.flatMap { ($0.attachments ?? []).map(\.file) } })
        var seen: Set<String> = []
        let unreferenced = candidates.filter { !keptFiles.contains($0.file) && seen.insert($0.file).inserted }
        if !unreferenced.isEmpty { files.remove(unreferenced) }
    }
    func attach(_ url: URL, to id: String) async {
        await attach(to: id) { try await CompanionDocument.load(url, language: SpatialAssistantCoordinator.activeInstance?.responseLanguage ?? "pt-BR") }
    }
    func attach(to id: String, _ load: () async throws -> CompanionDocument) async {
        let limit = usesEngine ? CompanionDocument.limit : 2
        guard conversations.contains(where: { $0.id == id }) else { return }
        guard (attachments[id]?.count ?? 0) + (attaching[id] ?? 0) < limit else { notice = AttachmentFailure.tooMany(limit).localizedDescription; return }
        attaching[id, default: 0] += 1
        defer { attaching[id] = (attaching[id] ?? 1) > 1 ? attaching[id]! - 1 : nil }
        do {
            let document = try await load()
            guard conversations.contains(where: { $0.id == id }) else { return }
            guard document.kind == .document || usesEngine else { throw AttachmentFailure.needsEngine }
            attachments[id, default: []].append(document)
            if document.kind == .document { SpatialAssistantCoordinator.activeInstance?.artifacts.saveDocument(document) }
        } catch let error as AttachmentFailure { notice = error.localizedDescription } catch { showNotice("This document could not be read. Try a different file.", detail: error.localizedDescription) }
    }
    func removeAttachment(at index: Int, from id: String) {
        guard attachments[id]?.indices.contains(index) == true else { return }
        attachments[id]?.remove(at: index)
    }
    func rememberScreenSelection(_ selection: ScreenSelection?, for id: String) {
        guard conversations.contains(where: { $0.id == id }) else { return }
        screenSelections[id] = selection
    }
    func retryScreenRequest(in id: String) {
        guard generatingID == nil, let chat = conversations.first(where: { $0.id == id }),
              let reply = chat.messages.last, reply.role == .assistant,
              [false, true].contains(where: { reply.text == ScreenInspectionFailure.permission.message(english: $0) }),
              let question = chat.messages.last(where: { $0.role == .user })?.text,
              ScreenSemanticInspector.isScreenInspectionIntent(question) || CanvasRequest.parse(question) != nil else { return }
        if screenRetryHandler == nil { SpatialAssistantCoordinator.activeInstance?.registerResearchChat(self, id: id) }
        guard screenRetryHandler != nil else { notice = "Screen reading could not be resumed. Ask again."; return }
        send(to: id, screenRetry: question)
    }
    func send(to id: String) { if generatingID == nil { send(to: id, screenRetry: nil) } else { wait(to: id) } }
    var canWait: Bool { generatingID != nil && selectedID.map { (!(drafts[$0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || bareFiles($0)) && attaching[$0] == nil } ?? false }
    private func wait(to id: String) {
        var text = (drafts[id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty, bareFiles(id) { text = CompanionDocument.bareRequest }
        guard id == selectedID, !text.isEmpty, attaching[id] == nil else { return }
        guard text.utf8.count <= LocalChatContext.maximumPromptBytes else { notice = LocalChatError.inputTooLong.localizedDescription; return }
        waiting[id, default: []].append(text); parked[id, default: []].append(attachments.removeValue(forKey: id) ?? []); drafts[id] = ""; submitted[id] = UUID()
    }
    /// Volta para o campo o que ainda não foi.
    func takeBack(_ index: Int, in id: String) {
        guard waiting[id]?.indices.contains(index) == true, let text = waiting[id]?.remove(at: index) else { return }
        if waiting[id]?.isEmpty == true { waiting[id] = nil }
        let files = unpark(index, in: id)
        if !files.isEmpty { attachments[id, default: []] += files }
        if text == CompanionDocument.bareRequest, !files.isEmpty { return }
        drafts[id] = [drafts[id] ?? "", text].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
    private func unpark(_ index: Int, in id: String) -> [CompanionDocument] {
        guard parked[id]?.indices.contains(index) == true, let files = parked[id]?.remove(at: index) else { return [] }
        if parked[id]?.isEmpty == true { parked[id] = nil }
        return files
    }
    private func sendWaiting(after done: String) {
        guard generatingID == nil else { return }
        // Parada ou com erro: a próxima não parte sozinha em cima de uma resposta que não veio.
        if states[done] != .completed { while waiting[done] != nil { takeBack(0, in: done) } }
        guard let id = waiting[done] == nil ? waiting.keys.sorted().first : done, let text = waiting[id]?.first else { return }
        waiting[id]?.removeFirst()
        if waiting[id]?.isEmpty == true { waiting[id] = nil }
        let files = unpark(0, in: id)
        if !send(to: id, screenRetry: nil, forwarded: (text, files)) { if !files.isEmpty { attachments[id, default: []] += files }; drafts[id] = [drafts[id] ?? "", text].filter { !$0.isEmpty }.joined(separator: "\n\n") }
    }
    /// `forwarded`: pedido que veio de outra conversa. Não passa pelo rascunho nem pelos anexos daqui.
    @discardableResult
    private func send(to id: String, screenRetry: String?, forwarded: (text: String, documents: [CompanionDocument])? = nil) -> Bool {
        followEnginePreference()
        guard screenRetry != nil || forwarded != nil || id == selectedID, let index = conversations.firstIndex(where: { $0.id == id }) else { return false }
        readiness = generator.readiness
        guard readiness.available || screenRetry != nil else { notice = readiness.reason; return false }
        guard generatingID == nil else { notice = LocalChatError.busy.localizedDescription; return false }
        guard forwarded != nil || attaching[id] == nil else { return false }
        var text = (screenRetry ?? forwarded?.text ?? drafts[id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty, bareFiles(id) { text = CompanionDocument.bareRequest }
        guard !text.isEmpty else { return false }
        guard text.utf8.count <= LocalChatContext.maximumPromptBytes else { notice = LocalChatError.inputTooLong.localizedDescription; return false }
        guard screenRetry != nil || conversations[index].messages.count <= JSONLocalChatStore.maximumMessages - 2 else { notice = "This chat has reached its local history limit. Start a new chat to continue."; return false }
        let destination = screenRetry == nil && forwarded == nil ? CompanionConversationRouting.destination(for: text, current: conversations[index].persona, history: conversations[index].messages) : conversations[index].persona
        if destination != conversations[index].persona {
            route(text, from: id, to: destination)
            return true
        }
        let documents = screenRetry == nil ? forwarded?.documents ?? attachments[id] ?? [] : []
        let previousReply = screenRetry == nil ? nil : conversations[index].messages.last
        var user = LocalChatMessage(role: .user, text: text)
        if screenRetry != nil {
            guard let originalUser = conversations[index].messages.last(where: { $0.role == .user }) else { return false }
            user = originalUser
        }
        let engine = usesEngine
        if screenRetry == nil, !documents.isEmpty {
            if engine {
                do { user.attachments = try files.save(documents) } catch { showNotice("The attached files could not be saved. Try again.", detail: error.localizedDescription); return false }
                if keepsPrivate(id) { user.attachments = user.attachments?.map { var item = $0; item.onlyPrivate = true; return item } }
            } else { user.attachedFiles = documents.map(\.name) }
        }
        let reply = LocalChatMessage(role: .assistant, text: "")
        SpatialAssistantCoordinator.activeInstance?.registerResearchChat(self, id: id)
        let retryHandler = screenRetryHandler, retrySelection = screenSelections[id]
        if screenRetry == nil { conversations[index].messages.append(user) }
        else { conversations[index].messages.removeLast() }
        let history = conversations[index].messages, persona = conversations[index].persona
        conversations[index].messages.append(reply); conversations[index].updatedAt = .now
        if screenRetry == nil {
            if history.count == 1 { conversations[index].title = String((text == CompanionDocument.bareRequest ? documents.first?.name ?? text : text).prefix(70)) }
            flying[id] = documents
            if forwarded == nil { drafts[id] = ""; attachments[id] = nil }
            submitted[id] = UUID()
        }
        notice = nil; states[id] = .working; generatingID = id; gestureHold.begin()
        let run = UUID(), began = Date.now; runID = run
        generationStartedAt = .now; pendingTurn = (id, user, reply, previousReply)
        deadlineTask?.cancel(); deadlineTask = nil
        if let responseTimeout {
            deadlineTask = Task { [weak self] in
                guard let self else { return }
                do { try await Task.sleep(for: responseTimeout) } catch { return }
                guard runID == run else { return }
                abortGeneration(timedOut: true)
            }
        }
        generation = Task { [weak self] in
            guard let self else { return }
            defer { if runID == run { generatingID = nil; runID = nil; generation = nil; generationStartedAt = nil; pendingTurn = nil; deadlineTask?.cancel(); deadlineTask = nil } }
            do {
                try Task.checkCancellation()
                let final = try await LocalChatExecutionContext.$owner.withValue(.init(chatID: id, generationID: run)) {
                    if screenRetry != nil {
                        guard let retryHandler, let result = await retryHandler(text, id, retrySelection) else { throw CancellationError() }
                        return result
                    } else if documents.isEmpty || engine {
                        return try await generator.generate(history: history, persona: persona) { [weak self] snapshot in
                            guard let self, runID == run, !Task.isCancelled, snapshot.utf8.count <= 16_384 else { return }
                            pendingSnapshot = (id, reply.id, snapshot)
                            if snapshotTask == nil { snapshotTask = Task { [weak self] in
                                try? await Task.sleep(for: .milliseconds(67)); guard !Task.isCancelled else { return }; self?.flush()
                            } }
                        }
                    } else {
                        return try await documentEngine.answer(question: text, documents: documents, persona: persona,
                            language: SpatialAssistantCoordinator.activeInstance?.responseLanguage ?? "pt-BR")
                    }
                }
                try Task.checkCancellation()
                guard runID == run else { return }
                flying[id] = nil
                guard !final.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, final.utf8.count <= 16_384 else { throw LocalChatError.emptyResponse }
                flush(); replace(reply.id, in: id, text: final)
                if documents.isEmpty || engine, screenRetry == nil, let author = (generator as? EngineChatGenerator)?.answeredBy,
                   let chatIndex = conversations.firstIndex(where: { $0.id == id }), let messageIndex = conversations[chatIndex].messages.firstIndex(where: { $0.id == reply.id }) {
                    conversations[chatIndex].messages[messageIndex].answeredBy = author
                }
                keepHere(reply.id, in: id, since: began)
                states[id] = .completed
                if case .appAction(.keepAwake) = FocusVoiceParser.parse(VoiceAppCommand.resolvedChatRequest(text, history: Array(history.dropLast()))), let awake = awakeStatusProvider?(), awake.enabled,
                   let chatIndex = conversations.firstIndex(where: { $0.id == id }), let messageIndex = conversations[chatIndex].messages.firstIndex(where: { $0.id == reply.id }) {
                    conversations[chatIndex].messages[messageIndex].utilityReceipt = .init(kind: .keepAwake, startedAt: .now, deadline: awake.request.end)
                }
                SpatialAssistantCoordinator.activeInstance?.remember(prompt: text, reply: AdaThoughtDisclosure.parse(final).visibleReply)
            } catch {
                guard runID == run else { return }
                spatialCancellationHandler?(id, run)
                snapshotTask?.cancel(); snapshotTask = nil; pendingSnapshot = nil
                // Failed/cancelled output is not saved as a completed answer.
                if let index = conversations.firstIndex(where: { $0.id == id }) {
                    if let previousReply {
                        if let item = conversations[index].messages.firstIndex(where: { $0.id == reply.id }) { conversations[index].messages[item] = previousReply }
                    } else {
                        conversations[index].messages.removeAll { $0.id == reply.id || $0.id == user.id }
                        if (drafts[id] ?? "").isEmpty { drafts[id] = text }
                        land(id)
                    }
                    states[id] = Task.isCancelled || error is CancellationError ? .interrupted : .failed
                    if states[id] == .failed { failures[id] = UUID() }
                    notice = states[id] == .interrupted ? "Reply stopped. Your request has been preserved." : error.localizedDescription
                }
                if previousReply == nil { removeUnreferencedAttachments(user.attachments ?? []) }
            }
            await persist()
        }
        return true
    }
    /// Um pedido falado na chamada: entra na conversa como mensagem, vai para o especialista do
    /// assunto e devolve a resposta e a conversa onde ela ficou. Sem resposta, o motivo fica na tela.
    func ask(_ text: String, in id: String, byCall: Bool = false) async -> (chat: String, text: String?) {
        while generatingID != nil { try? await Task.sleep(for: .milliseconds(150)); if Task.isCancelled { return (id, nil) } }
        guard let chat = conversations.first(where: { $0.id == id }) else { return (id, nil) }
        let person = CompanionConversationRouting.destination(for: text, current: chat.persona, history: chat.messages)
        var target = id
        if person != chat.persona { route(text, from: id, to: person); target = selectedID ?? id }
        else if !send(to: id, screenRetry: nil, forwarded: (text, [])) { return (id, nil) }
        if byCall { for place in Set([id, target]) { markCall(text, in: place) } }
        guard generatingID == target, let run = runID else { return (target, nil) }
        while runID == run { try? await Task.sleep(for: .milliseconds(100)); if Task.isCancelled { return (target, nil) } }
        guard states[target] == .completed, let last = conversations.first(where: { $0.id == target })?.messages.last, last.role == .assistant else { return (target, nil) }
        return (target, AdaThoughtDisclosure.parse(last.text).visibleReply)
    }
    private func markCall(_ text: String, in id: String) {
        guard let chat = conversations.firstIndex(where: { $0.id == id }), let item = conversations[chat].messages.lastIndex(where: { $0.role == .user }), conversations[chat].messages[item].text == text else { return }
        conversations[chat].messages[item].byCall = true
    }
    /// A conversa mais recente com alguém, ou uma nova, sem mudar a que está na tela.
    func home(for persona: LocalChatPersona) async -> String? {
        await prepare()
        if let chat = matchingConversations(persona: persona).first { return chat.id }
        let shown = selectedID, id = await create(persona)
        if let shown { selectedID = shown }
        return id
    }
    /// A conversa que o iPhone abriu e que ainda não tem falas aqui.
    func keep(_ id: String, _ persona: LocalChatPersona) async -> Bool {
        await prepare()
        guard !conversations.contains(where: { $0.id == id }) else { return true }
        guard conversations.count < JSONLocalChatStore.maximumConversations else { return false }
        conversations.insert(LocalChatConversation(id: id, persona: persona, title: "Chat with " + persona.title), at: 0); states[id] = .ready
        await persist(); return true
    }
    func keepsPrivate(_ id: String) -> Bool { engineChoice[id].map { ModelRouter.privateProviders.contains($0.provider) } ?? false }
    private func route(_ text: String, from sourceID: String, to persona: LocalChatPersona) {
        guard let source = conversations.firstIndex(where: { $0.id == sourceID }) else { return }
        var destination = conversations.first { $0.persona == persona && $0.sourceConversationID == sourceID && $0.archived != true }
        if destination == nil {
            if conversations.count >= JSONLocalChatStore.maximumConversations { destination = matchingConversations(persona: persona).first }
            else {
                var chat = LocalChatConversation(persona: persona, title: String(text.prefix(70)))
                chat.sourceConversationID = sourceID; conversations.append(chat); destination = chat
            }
        }
        guard let destination else { notice = "There is no room for a specialist chat. Delete a chat and try again."; return }
        let en = SpatialAssistantCoordinator.activeInstance?.responseLanguage.hasPrefix("en") == true
        var receipt = LocalChatMessage(role: .assistant, text: en ? "Continuing with \(persona.title)." : "Vamos continuar com \(persona.title).")
        receipt.handoff = .init(conversationID: destination.id, persona: persona)
        conversations[source].messages += [.init(role: .user, text: text), receipt]
        conversations[source].updatedAt = .now
        drafts[sourceID] = nil
        let documents = attachments.removeValue(forKey: sourceID) ?? []
        // Quem escolheu uma IA privada continua nela: o especialista não leva o pedido para fora.
        if keepsPrivate(sourceID), !keepsPrivate(destination.id) { engineChoice[destination.id] = engineChoice[sourceID]; saveEngineChoice() }
        selectedID = destination.id
        guard !send(to: destination.id, screenRetry: nil, forwarded: (text, documents)) else { return }
        // Não foi: o pedido espera no campo, depois do que já estava escrito lá.
        drafts[destination.id] = [drafts[destination.id] ?? "", text].filter { !$0.isEmpty }.joined(separator: "\n\n")
        if !documents.isEmpty { attachments[destination.id, default: []] += documents }
    }
    private func abortGeneration(timedOut: Bool) {
        guard let turn = pendingTurn else { generation?.cancel(); return }
        let generationID = runID
        runID = nil; generation?.cancel(); generation = nil; deadlineTask?.cancel(); deadlineTask = nil
        if let generationID { spatialCancellationHandler?(turn.chat, generationID) }
        snapshotTask?.cancel(); snapshotTask = nil; pendingSnapshot = nil
        generatingID = nil; generationStartedAt = nil; pendingTurn = nil
        if let index = conversations.firstIndex(where: { $0.id == turn.chat }) {
            if let previousReply = turn.previousReply {
                if let item = conversations[index].messages.firstIndex(where: { $0.id == turn.reply.id }) { conversations[index].messages[item] = previousReply }
            } else {
                conversations[index].messages.removeAll { $0.id == turn.user.id || $0.id == turn.reply.id }
                removeUnreferencedAttachments(turn.user.attachments ?? []); land(turn.chat)
                if (drafts[turn.chat] ?? "").isEmpty { drafts[turn.chat] = turn.user.text }
            }
            states[turn.chat] = timedOut ? .failed : .interrupted
            if timedOut { failures[turn.chat] = UUID() }
        }
        notice = timedOut ? "The reply took too long. Your request has been preserved; you can try again." : "Reply stopped. Your request has been preserved."
        Task { [weak self] in await self?.persist() }
    }
    func stop() { abortGeneration(timedOut: false) }
    /// A resposta leu a saúde, usou IA privada ou seguiu uma fala que ficava: fica só neste Mac.
    /// Quando não há risco e a origem é comprovadamente externa, marca `stays = false`.
    private func keepHere(_ message: String, in id: String, since date: Date) {
        guard let index = conversations.firstIndex(where: { $0.id == id }),
              let item = conversations[index].messages.firstIndex(where: { $0.id == message }) else { return }
        let source = conversations[index].messages[item].answeredBy
        let staysPrivate = HealthViewModel.wasShared(since: date)
            || conversations[index].messages[..<item].contains(where: { $0.stays == true })
            || keepsPrivate(id)
            || !usesEngine
            || ReadAloud.isPrivateSource(source)
        if staysPrivate {
            conversations[index].messages[item].stays = true
        } else if ReadAloud.isPublicSource(source) {
            conversations[index].messages[item].stays = false
        }
    }
    /// Quanto dura, no máximo, uma resposta que começou fora daqui.
    private static let outside: TimeInterval = 600
    func appendExternalReply(_ text: String, to id: String) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].messages.append(.init(role: .assistant, text: String(text.prefix(16_000))))
        keepHere(conversations[index].messages.last!.id, in: id, since: .now.addingTimeInterval(-Self.outside))
        conversations[index].updatedAt = .now
        Task { [weak self] in await self?.persist() }
    }
    func recordVoiceExchange(question: String, reply: String, persona: LocalChatPersona) async {
        await prepare()
        let previousSelection = selectedID
        let existing = matchingConversations(persona: persona).first { $0.id != generatingID && $0.messages.count <= 56 }
        let id: String?
        if let existing { id = existing.id }
        else { id = await create(persona); selectedID = previousSelection }
        guard let id, let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        if conversations[index].messages.count >= 2, conversations[index].messages[conversations[index].messages.count-2].text == question { return }
        conversations[index].messages += [.init(role: .user, text: question), .init(role: .assistant, text: String(reply.prefix(16000)))]
        keepHere(conversations[index].messages.last!.id, in: id, since: .now.addingTimeInterval(-Self.outside))
        if conversations[index].messages.count == 2 { conversations[index].title = String(question.prefix(70)) }
        conversations[index].updatedAt = .now; await persist()
    }
    func shutdown() { stop(); deadlineTask?.cancel(); snapshotTask?.cancel(); snapshotTask = nil }
    private func replace(_ message: String, in chat: String, text: String) {
        guard let index = conversations.firstIndex(where: { $0.id == chat }), let item = conversations[index].messages.firstIndex(where: { $0.id == message }) else { return }
        conversations[index].messages[item].text = text
    }
    private func flush() {
        snapshotTask?.cancel(); snapshotTask = nil
        if let pendingSnapshot { replace(pendingSnapshot.message, in: pendingSnapshot.chat, text: pendingSnapshot.text) }
        pendingSnapshot = nil
    }
    private func showNotice(_ message: String, detail: String) {
        notice = message
        noticeDetail = detail
    }
    private func persist() async {
        guard canPersist else { return }
        // Never write token snapshots or unfinished turns on each display tick.
        let snapshot = conversations.map(finished)
        do { try await store.save(snapshot) }
        catch { showNotice("This chat is available in memory, but local history could not be saved.", detail: error.localizedDescription) }
    }
}
