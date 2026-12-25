import AppKit
import SwiftUI

@MainActor
final class CompanionPreferences: ObservableObject {
    @Published private(set) var railActions: [IslandRailAction]
    @Published private(set) var toolActions: [IslandToolAction]
    func setTool(_ action: IslandToolAction, at slot: Int) {
        guard action != .avatars, toolActions.indices.contains(slot) else { return }
        var next = toolActions
        if let other = next.firstIndex(of: action), other != slot { next.swapAt(other, slot) }
        else { next[slot] = action }
        toolActions = next
        defaults.set(next.map(\.rawValue), forKey: "island.tools")
    }
    func resetTools() {
        toolActions = IslandToolAction.defaultSelection
        defaults.set(toolActions.map(\.rawValue), forKey: "island.tools")
    }
    func moveTool(from source: Int, to destination: Int) {
        guard toolActions.indices.contains(source), toolActions.indices.contains(destination), source != destination else { return }
        var next = toolActions
        next.swapAt(source, destination)
        toolActions = next
        defaults.set(next.map(\.rawValue), forKey: "island.tools")
    }
    func setRail(_ action: IslandRailAction, at slot: Int) {
        guard railActions.indices.contains(slot) else { return }
        var next = railActions
        if action != .none, let other = next.firstIndex(of: action), other != slot { next[other] = next[slot] }
        next[slot] = action; railActions = next; defaults.set(next.map(\.rawValue), forKey: "island.rails")
    }
    /// O widget mostra no máximo quatro atalhos, os primeiros que existem de verdade.
    static let railLimit = 4
    var visibleRail: [IslandRailAction] { Array(railActions.filter { $0 != .none && !$0.isParked }.prefix(Self.railLimit)) }
    /// As quatro casas do editor: as que aparecem no widget e, se faltar, casas livres.
    var railSlots: [Int] {
        let shown = railActions.indices.filter { railActions[$0] != .none && !railActions[$0].isParked }.prefix(Self.railLimit)
        return (shown + railActions.indices.filter { !shown.contains($0) }.prefix(Self.railLimit - shown.count)).sorted()
    }
    /// Editar fixa as quatro casas: tirar um atalho não traz outro que estava escondido.
    func editRail(_ action: IslandRailAction, at slot: Int) {
        let kept = railSlots
        for other in railActions.indices where !kept.contains(other) || railActions[other].isParked { railActions[other] = .none }
        setRail(action, at: slot)
    }
    func applyRailPreset(_ preset: IslandRailPreset) {
        railActions = preset.actions; defaults.set(railActions.map(\.rawValue), forKey: "island.rails")
    }
    func moveRail(from source: Int, to destination: Int) {
        guard railActions.indices.contains(source), railActions.indices.contains(destination), source != destination,
              railActions[source] != .none else { return }
        setRail(railActions[source], at: destination)
    }
    @Published var appearance: AppAppearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance.theme") } }
    @Published var windowGlass: Bool { didSet { save(windowGlass, "windowGlass") } }
    @Published var islandGlass: Bool { didSet { save(islandGlass, "islandGlass") } }
    @Published var hoverEnabled: Bool { didSet { save(hoverEnabled, "hover") } }
    @Published var impactsEnabled: Bool { didSet { save(impactsEnabled, "impacts") } }
    @Published var compactTimer: Bool { didSet { save(compactTimer, "compactTimer") } }
    @Published var launchGreeting: Bool { didSet { save(launchGreeting, "launchGreeting") } }
    @Published var cursorCompanion: Bool { didSet { save(cursorCompanion, "cursorCompanion") } }
    /// Onde o companheiro fica; `nil` deixa o app escolher (notch, ou bolha em telas sem notch).
    @Published var savedPlacement: CompanionPlacement? { didSet { defaults.set(savedPlacement?.rawValue, forKey: "companion.placement") } }
    /// Aparecer sozinho quando alguém termina ou precisa de uma resposta.
    @Published var surfacesEvents: Bool { didSet { save(surfacesEvents, "surfacesEvents") } }
    @Published var showsWorkingFaces: Bool { didSet { save(showsWorkingFaces, "workingFaces") } }
    @Published var hidesInFullScreen: Bool { didSet { save(hidesInFullScreen, "hidesInFullScreen") } }
    @Published var introductionLanguage: CompanionIntroductionLanguage { didSet { defaults.set(introductionLanguage.rawValue, forKey: "appearance.introductionLanguage") } }
    @Published var characterMotion: Bool { didSet { save(characterMotion, "characterMotion") } }
    @Published var reduceMotion: Bool { didSet { save(reduceMotion, "reduceMotion") } }
    @Published var speechConfiguration: SigVoiceConfiguration {
        didSet { defaults.set(try? JSONEncoder().encode(speechConfiguration.normalized), forKey: "voice.output.configuration.v1") }
    }
    @Published var widgetSize: WidgetSize { didSet { defaults.set(widgetSize.rawValue, forKey: "appearance.widgetSize") } }
    var avatar: CompanionAvatar { .sig }
    /// Chat pelo motor de agentes (roteador, trocas e reserva). Desligado por padrão; vale a partir da próxima abertura do app.
    static let useAgentEngineKey = "engine.useAgentEngine"
    @Published var useAgentEngine: Bool { didSet { defaults.set(useAgentEngine, forKey: Self.useAgentEngineKey) } }
    @Published var onboardingComplete: Bool { didSet { defaults.set(onboardingComplete, forKey: "onboarding.completed.v1") } }
    private let defaults: UserDefaults
    var featureDefaults: UserDefaults { defaults }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var savedSpeech = defaults.data(forKey: "voice.output.configuration.v1")
            .flatMap { try? JSONDecoder().decode(SigVoiceConfiguration.self, from: $0) }?.normalized ?? .init()
        // Sieg has one voice identity; older experiments keep volume/on-off only.
        if savedSpeech.voiceIdentifier != SigVoiceConfiguration.sieg.voiceIdentifier {
            let savedVolume = savedSpeech.volume, savedEnabled = savedSpeech.enabled
            savedSpeech = .sieg
            savedSpeech.volume = savedVolume
            savedSpeech.enabled = savedEnabled
        }
        speechConfiguration = savedSpeech
        defaults.set(try? JSONEncoder().encode(savedSpeech.normalized), forKey: "voice.output.configuration.v1")
        let savedRails = defaults.stringArray(forKey: "island.rails")?.compactMap { IslandRailAction(rawValue: $0 == "Avatars" ? "Team" : $0) }
        railActions = savedRails?.count == 6 ? savedRails!.map { $0 == .avatars ? .companion : $0 } : IslandRailPreset.essentials.actions
        let savedTools = defaults.stringArray(forKey: "island.tools")?.compactMap { IslandToolAction(rawValue: $0 == "Avatars" ? "Team" : $0) }
        var migratedTools = savedTools ?? IslandToolAction.defaultSelection
        if let legacy = migratedTools.firstIndex(of: .avatars) {
            migratedTools[legacy] = [.files, .capture, .downloads].first { !migratedTools.contains($0) } ?? .files
        }
        let validTools = migratedTools.count == 10 && Set(migratedTools).count == 10 ? migratedTools : IslandToolAction.defaultSelection
        toolActions = validTools
        defaults.set(validTools.map(\.rawValue), forKey: "island.tools")
        appearance = defaults.string(forKey: "appearance.theme").flatMap(AppAppearance.init(rawValue:)) ?? .system
        windowGlass = defaults.object(forKey: "appearance.windowGlass") as? Bool ?? false
        islandGlass = defaults.object(forKey: "appearance.islandGlass") as? Bool ?? false
        widgetSize = defaults.string(forKey: "appearance.widgetSize").flatMap(WidgetSize.init(rawValue:)) ?? .medium
        onboardingComplete = defaults.bool(forKey: "onboarding.completed.v1")
        useAgentEngine = defaults.bool(forKey: Self.useAgentEngineKey)
        hoverEnabled = defaults.object(forKey: "appearance.hover") as? Bool ?? true
        impactsEnabled = defaults.object(forKey: "appearance.impacts") as? Bool ?? false
        compactTimer = defaults.object(forKey: "appearance.compactTimer") as? Bool ?? true
        launchGreeting = defaults.object(forKey: "appearance.launchGreeting") as? Bool ?? true
        cursorCompanion = defaults.object(forKey: "appearance.cursorCompanion") as? Bool ?? false
        savedPlacement = defaults.string(forKey: "companion.placement").flatMap(CompanionPlacement.init(rawValue:))
        surfacesEvents = defaults.object(forKey: "appearance.surfacesEvents") as? Bool ?? true
        showsWorkingFaces = defaults.object(forKey: "appearance.workingFaces") as? Bool ?? true
        hidesInFullScreen = defaults.object(forKey: "appearance.hidesInFullScreen") as? Bool ?? true
        introductionLanguage = defaults.string(forKey: "appearance.introductionLanguage").flatMap(CompanionIntroductionLanguage.init(rawValue:))
            ?? defaults.string(forKey: "activation.voiceLanguage").map { $0.hasPrefix("pt") ? .portuguese : .english } ?? .device()
        characterMotion = defaults.object(forKey: "appearance.characterMotion") as? Bool ?? true
        reduceMotion = defaults.object(forKey: "appearance.reduceMotion") as? Bool ?? false
        defaults.set(CompanionAvatar.sig.rawValue, forKey: "appearance.avatar")
    }

    var usesReducedMotion: Bool { reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private func save(_ value: Bool, _ name: String) { defaults.set(value, forKey: "appearance.\(name)") }
}

/// Migração única de `com.sieghart.app` para `com.heychomp.mac` (17/11/2026).
///
/// O UserDefaults é separado por identificador: sem isto, o app com o
/// identificador novo abriria como na primeira vez (primeiro uso, ajustes,
/// Keep Awake, ferramentas da ilha). Copia só as chaves que ainda não existem no
/// domínio novo e marca a migração como feita. Os arquivos em
/// Application Support/Sieghart não dependem do identificador e não mudam.
/// As permissões do macOS (microfone, Acessibilidade, gravação de tela,
/// Calendário) ficam presas ao identificador antigo e precisam ser concedidas
/// de novo; isso não tem como ser migrado pelo app.
enum LegacyIdentifierMigration {
    static let legacyIdentifier = "com.sieghart.app"
    static let doneKey = "migration.legacyIdentifier.done"

    static func run(defaults: UserDefaults = .standard, legacy: String = legacyIdentifier,
                    current: String? = Bundle.main.bundleIdentifier) {
        guard current != legacy, !defaults.bool(forKey: doneKey) else { return }
        if let old = defaults.persistentDomain(forName: legacy) {
            for (key, value) in old where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
        defaults.set(true, forKey: doneKey)
    }
}
