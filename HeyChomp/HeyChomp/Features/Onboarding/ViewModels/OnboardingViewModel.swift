import SwiftUI

/// A apresentação em catorze passos. A IA e as permissões vêm antes de "Fale comigo":
/// sem elas não há resposta de verdade para mostrar.
enum OnboardingStep: Int, CaseIterable, Sendable {
    case welcome, name, team, place, likes, connect, access, voice, talk, explain, approval, autonomy, project, ready
}

@MainActor
final class OnboardingViewModel: ObservableObject {
    /// O macOS pode pedir para reabrir o app no meio das permissões; a apresentação volta ao mesmo passo.
    nonisolated static let stepKey = "onboarding.step"
    @Published private(set) var step: OnboardingStep
    @Published var about: AboutPerson
    @Published var detected: Set<AIProvider> = []
    @Published var allowUsage = true
    @Published var allowClipboard = false
    /// `nil`: cada agente já tem o seu nível e a pessoa ainda não escolheu um só para todos.
    @Published var level: AccessLevel? = .readAllowed
    @Published var projectName = ""
    /// Funções em que a pessoa mudou a sugestão: tirou uma marcada ou pôs uma desmarcada.
    @Published var toggled: Set<BotJob> = []
    func takes(_ bot: BotSuggestion) -> Bool { bot.starts != toggled.contains(bot.job) }
    @Published private(set) var createdProject: String?
    enum NameOrigin: Equatable { case apple, mac }
    private var suggested: (name: String, origin: NameOrigin)?
    /// De onde veio o nome que está no campo; `nil` quando a pessoa escreveu.
    var nameOrigin: NameOrigin? { suggested.flatMap { $0.name == about.name ? $0.origin : nil } }
    /// Preenche o nome sem passar por cima do que a pessoa escreveu. O da Apple vale mais que o do Mac.
    func suggestName(apple: String, mac: String) {
        guard AboutPerson.clean(about.name).isEmpty || nameOrigin == .mac else { return }
        let apple = AboutPerson.clean(apple), mac = AboutPerson.clean(mac)
        if !apple.isEmpty { suggested = (apple, .apple) } else if !mac.isEmpty { suggested = (mac, .mac) } else { return }
        about.name = suggested?.name ?? ""
    }
    private let defaults: UserDefaults
    private var levelSet = false

    init(defaults: UserDefaults, initialStep: OnboardingStep? = nil) {
        self.defaults = defaults
        about = AboutPerson(defaults)
        step = initialStep ?? OnboardingStep(rawValue: defaults.integer(forKey: Self.stepKey)) ?? .welcome
    }
    /// Ligada, com a conta entrada e sem custo à parte.
    static func answers(_ row: ProviderRow) -> Bool {
        row.enabled && ProviderCost.of(row.id) == .subscription && row.state == ProvidersViewModel.state(.ready)
    }
    func loadTools(usage: AIUsageViewModel, clipboard: ClipboardViewModel?) {
        detected = InstalledAIProviders.detect()
        allowUsage = usage.automaticDetection
        allowClipboard = clipboard?.isEnabled ?? false
    }
    func go(_ target: OnboardingStep) {
        about.save(defaults)
        step = target
        defaults.set(target.rawValue, forKey: Self.stepKey)
    }
    func next() { if let target = OnboardingStep(rawValue: step.rawValue + 1) { go(target) } }
    func back() { if let target = OnboardingStep(rawValue: step.rawValue - 1) { go(target) } }

    /// Sem nada guardado, sugere o do meio. Com um nível só, mostra esse. Com níveis diferentes, não mexe.
    func readLevel(_ saved: [String: AccessLevel]) {
        guard !levelSet else { return }
        let levels = Set(LocalChatPersona.allCases.map { saved[$0.rawValue] ?? .askAlways })
        level = saved.isEmpty ? .readAllowed : levels.count == 1 ? levels.first : nil
    }
    func choose(_ value: AccessLevel) { level = value; levelSet = true }
    func applyLevel(_ providers: ProvidersViewModel) async {
        guard let level else { return }
        levelSet = true
        for persona in LocalChatPersona.allCases where providers.access(persona) != level { await providers.setAccess(persona, level) }
    }

    func suggestions(_ en: Bool) -> [BotSuggestion] { BotSuggestion.of(about.likes, en: en) }
    var cleanProject: String { String(projectName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)) }
    func createProject(in projects: ProjectsViewModel, en: Bool) {
        guard !cleanProject.isEmpty, createdProject == nil else { return }
        let access = level ?? .askAlways
        projects.save(Project(name: cleanProject, bots: suggestions(en).filter(takes).map { $0.bot(access: access) }, access: access))
        createdProject = cleanProject
    }

    func complete(preferences: CompanionPreferences, usage: AIUsageViewModel, codex: CodexUsageViewModel, clipboard: ClipboardViewModel?) {
        about.save(defaults)
        // Ao rever: quem ligou um a um tem a escolha geral desligada. Sem mexer nela, nada muda.
        let picked = !usage.automaticDetection && (codex.enabled || usage.claudeEnabled || usage.antigravityEnabled)
        if allowUsage || !picked {
            usage.automaticDetection = allowUsage
            codex.enabled = allowUsage && detected.contains(.codex)
            usage.claudeEnabled = allowUsage && detected.contains(.claude)
            usage.antigravityEnabled = allowUsage && detected.contains(.antigravity)
        }
        clipboard?.isEnabled = allowClipboard
        defaults.removeObject(forKey: Self.stepKey)
        preferences.onboardingComplete = true
    }
}
