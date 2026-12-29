import AuthenticationServices
import SwiftUI

@main
struct HeyChompApp: App {
    @NSApplicationDelegateAdaptor(ResidentAppDelegate.self) private var appDelegate
    @StateObject private var sensor: SensorViewModel
    @StateObject private var assistant: AssistantViewModel
    @StateObject private var notch: NotchWidgetViewModel
    @StateObject private var gestures: ImpactGestureCoordinator
    @StateObject private var activation: ActivationController
    @StateObject private var preferences: CompanionPreferences
    @StateObject private var codexUsage: CodexUsageViewModel
    @StateObject private var aiUsage: AIUsageViewModel
    @State private var account = AccountViewModel(erase: {
        try await PersonalDataEraser().schedule(credentials: KeychainAdaGitHubCredentials(), engineKeys: KeychainEngineSecrets())
        await PhoneLinkViewModel.shared.unlink()
    })

    init() {
        // Antes de qualquer tela ler preferências ou arquivos.
        LegacyName.run()
        // Apagar conta termina aqui, antes de qualquer tela carregar os dados.
        PersonalDataEraser().finishBeforeOpening()
        let preferences = CompanionPreferences()
        AppLanguage.followInBundle()
        let codexUsage = CodexUsageViewModel()
        let aiUsage = AIUsageViewModel()
        let assistant = AssistantViewModel()
        let sensor = SensorViewModel()
        let notch = NotchWidgetViewModel(assistant: assistant, preferences: preferences)
        let gestures = ImpactGestureCoordinator(assistant: assistant, notch: notch)
        let activation = ActivationController(assistant: assistant, notch: notch)
        notch.activation = activation
        notch.codexUsage = codexUsage
        notch.aiUsage = aiUsage
        aiUsage.startMonitoring(codex: codexUsage)
        ProjectsViewModel.shared.price = { aiUsage.price($0, $1) }
        Connection.start()
        LessonPlayer.shared.calms = { !preferences.characterMotion || preferences.usesReducedMotion }
        EngineChatGenerator.record = { use, persona, request, answer, failed, from, conversation in
            ProjectsViewModel.shared.record(use, bot: persona.rawValue, request: request, answer: answer, failed: failed, in: ProjectBook.board, from: from, conversation: conversation)
        }
        LocalChatViewModel.deleted = { ProjectsViewModel.shared.forget($0) }
        ProjectsViewModel.shared.recovery = aiUsage.$analytics.receive(on: RunLoop.main).sink { found in MainActor.assumeIsolated { ProjectsViewModel.shared.recover(found.points) } }
        ProjectsViewModel.shared.refreshPrices = { await aiUsage.refreshPricing(providers: [.codex, .claude], force: true) }
        PhoneLinkViewModel.shared.usage = { MacUsage.now(projects: .shared, ai: aiUsage, codex: codexUsage) }
        notch.observeAIActivity()
        notch.restoreSessionPresence()
        notch.clipboard.start()
        notch.middleClick.start()
        sensor.onImpact = { impact in
            guard preferences.impactsEnabled else { return }
            assistant.registerImpact(impact)
            gestures.receive(impact)
        }
        if preferences.impactsEnabled { sensor.startIfNeeded() }
        _sensor = StateObject(wrappedValue: sensor)
        _assistant = StateObject(wrappedValue: assistant)
        _notch = StateObject(wrappedValue: notch)
        _gestures = StateObject(wrappedValue: gestures)
        _activation = StateObject(wrappedValue: activation)
        _preferences = StateObject(wrappedValue: preferences)
        _codexUsage = StateObject(wrappedValue: codexUsage)
        _aiUsage = StateObject(wrappedValue: aiUsage)
        appDelegate.activation = activation
        appDelegate.clipboard = notch.clipboard
        appDelegate.calendar = notch.calendar
        appDelegate.files = notch.files
        appDelegate.capture = notch.capture
        appDelegate.notch = notch
        activation.endCall = { LiveCall.shared.giveWay() }
        appDelegate.onLaunch = {
            notch.startUtilities()
            Task { await LiveCall.shared.check() }
            PhoneLinkViewModel.shared.start()
            if let cloud = CloudSync.mac {
                TalkCloud.serve(cloud, projects: .shared, chat: notch.agentRoom.localChat)
                LifeCloud.serve(cloud, focus: assistant, github: notch.agentRoom.localChat.github) { .now(notch, projects: .shared, usage: MacUsage.now(projects: .shared, ai: aiUsage, codex: codexUsage)) }
                PhoneDesk.shared?.talking = { notch.agentRoom.localChat.workNow }
                PhoneDesk.shared?.calls = PhoneCalls(chat: notch.agentRoom.localChat)
                PhoneDesk.shared?.power = notch.keepAwake
                PhoneDesk.shared?.talkHoldsHealth = { notch.agentRoom.localChat.workHoldsHealth }
                cloud.serve(.shared) { notch.agentRoom.localChat.engineModels }
            }
        }
        appDelegate.onTerminate = { notch.stopUtilities() }
    }

    var body: some Scene {
        WindowGroup("HeyChomp", id: "main") {
            ContentView()
                .modifier(FullScreenWindow())
                .environmentObject(sensor)
                .environmentObject(assistant)
                .environmentObject(notch)
                .environmentObject(gestures)
                .environmentObject(activation)
                .environmentObject(preferences)
                .environmentObject(codexUsage)
                .environmentObject(aiUsage)
                .environmentObject(notch.audio)
                .environment(account)
                .task { await account.refresh() }
                .onReceive(NotificationCenter.default.publisher(for: ASAuthorizationAppleIDProvider.credentialRevokedNotification)) { _ in
                    Task { await account.refresh() }
                }
        }
        .defaultSize(width: 1240, height: 800)
        // Black floor edge to edge: no title bar, the traffic lights float over the sidebar.
        .windowStyle(.hiddenTitleBar)
        .commands {
            // Settings live inside the main window (Ferramentas > Ajustes); ⌘, opens that page.
            CommandGroup(replacing: .appSettings) {
                Button(tr("Ajustes…", "Settings…")) { NotificationCenter.default.post(name: .openWorkspaceSettings, object: nil) }
                    .keyboardShortcut(",")
            }
        }

        MenuBarExtra {
            MenuBarView()
                .environmentObject(assistant)
                .environmentObject(notch)
                .environmentObject(activation)
                .environmentObject(preferences)
                .environmentObject(codexUsage)
                .environmentObject(aiUsage)
                .environmentObject(notch.audio)
        } label: {
            MenuBarIcon(notch: notch, avatar: preferences.avatar)
        }
        .menuBarExtraStyle(.window)
    }
}

/// O app vive na barra de menus, e nesse modo o macOS só deixa o botão verde aumentar a janela.
private struct FullScreenWindow: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) { content.windowFullScreenBehavior(.enabled) } else { content }
    }
}
