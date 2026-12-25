import AppKit
import Combine
import SwiftUI

struct NotchWidgetView: View {
    @EnvironmentObject private var notch: NotchWidgetViewModel
    @EnvironmentObject private var assistant: AssistantViewModel
    @EnvironmentObject private var activation: ActivationController
    @EnvironmentObject private var preferences: CompanionPreferences
    @EnvironmentObject private var aiActivity: AIUsageViewModel
    @StateObject private var reactions = CompanionReactions()
    @Environment(\.accessibilityReduceMotion) private var systemReducedMotion
    private var scrollable: Bool

    init(reactions: CompanionReactions = CompanionReactions(), scrollable: Bool = true) {
        _reactions = StateObject(wrappedValue: reactions)
        self.scrollable = scrollable
    }

    private var panelScale: CGFloat { notch.presentation == .island ? 1 : preferences.widgetSize.scale }

    @Environment(\.nativeIslandCanvas) private var nativeCanvas
    @Environment(\.islandPreview) private var staticPreview
    private var compact: Bool { notch.presentation == .island }
    var body: some View {
        surface
        .frame(width: notch.geometry.width, height: notch.geometry.height, alignment: .top)
        .foregroundStyle(CompanionStyle.ink)
        .tint(CompanionStyle.accent)
        .preferredColorScheme(.dark)
        .environment(\.surfaceGlassEnabled, preferences.islandGlass)
        .environment(\.locale, Locale(identifier: activation.voiceLanguage))
        .environment(\.islandGlass, !compact)
        .environment(\.islandReduceMotion, preferences.usesReducedMotion)
        .environment(\.companionMotionEnabled, preferences.characterMotion)
        .onHover { notch.setPointerInsidePanel($0) }
        .overlay { if !staticPreview { IslandFileDropOverlay(notch: notch) } }
        .focusEffectDisabled()
        .onExitCommand { if notch.welcomeStartedAt != nil { notch.finishWelcome() } else { notch.hide() } }
        .onChange(of: notch.utilityReaction) { _, _ in reactions.utility(notch.utilitySucceeded) }
        .onChange(of: preferences.avatar) { _, _ in reactions.reset() }
        .onChange(of: notch.presentation) { _, presentation in if presentation != .home { reactions.reset(); notch.finishWelcome(); notch.fileReceiverPageDidChange() } }
    }

    private var surface: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: notch.geometry.contentTop).allowsHitTesting(false)
            Group {
                switch notch.presentation {
                case .home: home
                case .island: IslandClosedView(notch: notch)
                case .completion: completion
                case .celebration: celebration
                default: VStack(spacing: 12) { pageHeader; page }.padding(.horizontal, 26).padding(.top, 12).padding(.bottom, 18)
                }
            }
            .frame(width: notch.geometry.width / panelScale, height: notch.geometry.bodyHeight / panelScale, alignment: .top)
            .scaleEffect(panelScale, anchor: .top)
            .frame(width: notch.geometry.width, height: notch.geometry.bodyHeight, alignment: .top)
        }
        .background {
            if !nativeCanvas { IslandBackdrop(compact: compact, stripHeight: notch.geometry.cutoutHeight, glassEnabled: preferences.islandGlass || notch.geometry.floating) }
        }
        .clipShape(shape)
        .contentShape(shape)
        .overlay { if !nativeCanvas, !compact { shape.stroke(Color.white.opacity(0.13), lineWidth: 1) } }
        .animation(preferences.usesReducedMotion ? nil : .easeOut(duration: 0.15), value: notch.isPointerHovering)
    }
    private var shape: AnyShape { notch.geometry.floating ? AnyShape(FloatingPanelShape()) : AnyShape(NotchPanelShape()) }

    @ViewBuilder private var page: some View {
        switch notch.presentation {
        case .focusSetup, .timer: pageScroll { TimerToolsView(onStart: { notch.showIsland() }) }
        case .tools: tools
                case .calendar: pageScroll { CalendarView(model: notch.calendar, events: notch.events, compact: true, island: true) }
                case .files: pageScroll { FilesView(model: notch.files) }
                case .capture: pageScroll { CaptureToolsView(model: notch.capture) }
                case .clipboard: ClipboardHistoryView(clipboard: notch.clipboard, showsTitle: false, listHeight: 160, dismiss: { notch.hide() })
                case .system: pageScroll { SystemMonitorView(monitor: notch.monitor, compact: true) }
                case .keepAwake: pageScroll { KeepAwakeView(controller: notch.keepAwake, compact: true) }
                case .displayPower: pageScroll { DisplayPowerView(controller: notch.displayPower) }
                case .audio: pageScroll { AudioControlsView().environmentObject(notch.audio) }
                case .avatars: CompanionTeamGallery(animates: animates, compact: true, onAda: { notch.showAgentRoom() })
                case .aiLimits:
                    pageScroll { AIUsageView(showsHeader: false, onOpenRoom: { notch.showAgentRoom() }) }
                case .agentRoom: AgentRoomView(model: notch.agentRoom, compact: true, observesActivity: notch.isVisible)
        default: EmptyView()
        }
    }

    @ViewBuilder private func pageScroll<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if scrollable { ScrollView(.vertical) { content() }.scrollIndicators(.hidden) }
        else { content().fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).clipped() }
    }

    /// Voltar, de quem é a página, o menu e fechar. Nada além disso.
    private var pageHeader: some View {
        HStack(spacing: 10) {
            IslandIconButton(symbol: "chevron.left", label: en ? "Back" : "Voltar") { notch.show() }
            AgentRingAvatar(persona: pageOwner, size: 24)
            Text(pageTitle).font(.system(size: 15, weight: .medium)).lineLimit(1)
            Spacer(minLength: 8)
            if notch.presentation != .tools { IslandIconButton(symbol: "square.grid.2x2", label: "All tools") { notch.showTools() } }
            IslandMenuButton(notch: notch, en: en)
            IslandIconButton(symbol: "xmark", label: "Close") { notch.hide() }
        }.frame(height: 28)
    }
    private var en: Bool { activation.voiceLanguage.hasPrefix("en") }

    /// Who looks after the open island page (same owners as the main window's sidebar).
    private var pageOwner: LocalChatPersona {
        switch notch.presentation {
        case .focusSetup, .timer, .completion, .celebration: .rita
        case .audio, .clipboard, .files, .capture: .toni
        case .aiLimits: .ada
        case .calendar: .gantt
        case .agentRoom: notch.agentRoom.localChat.selected?.persona ?? .sig
        default: .sig
        }
    }

    private var pageTitle: String {
        if activation.voiceLanguage.hasPrefix("en") { return englishPageTitle }
        if notch.presentation == .agentRoom { return notch.agentRoom.page == .chat ? "Conversa com " + (notch.agentRoom.localChat.selected?.persona.title ?? "Chomp") : "Conversas" }
        return ["Companion": "Chomp", "Timers": "Timers", "AI agents": "Uso de IA", "Your tools": "Suas ferramentas", "System": "Sistema", "Keep awake": "Keep Awake", "Display & power": "Tela e energia", "Audio": "Áudio", "Clipboard": "Área de transferência", "Calendar": "Agenda", "Files": "Arquivos", "Capture": "Captura", "Your team": "Sua equipe", "Session complete": "Sessão concluída"][englishPageTitle] ?? englishPageTitle
    }
    private var englishPageTitle: String {
        switch notch.presentation {
        case .home: "Companion"
        case .focusSetup, .timer: "Timers"
        case .aiLimits: "AI agents"
        case .agentRoom: notch.agentRoom.page == .chat ? "Chat with " + (notch.agentRoom.localChat.selected?.persona.title ?? "Chomp") : "Conversations"
        case .tools: "Your tools"
        case .system: "System"
        case .keepAwake: "Keep awake"
        case .displayPower: "Display & power"
        case .audio: "Audio"
        case .clipboard: "Clipboard"
        case .calendar: "Calendar"
        case .files: "Files"
        case .capture: "Capture"
        case .avatars: "Your team"
        case .completion, .celebration: "Session complete"
        case .island: ""
        }
    }

    private func activateRail(_ action: IslandRailAction) {
        switch action {
        case .tools: notch.showTools()
        case .timer: notch.showTimer()
        case .clipboard: notch.showClipboard()
        case .calendar: notch.showCalendar()
        case .files: notch.showFiles()
        case .downloads: notch.showFiles(downloads: true)
        case .capture: notch.showCapture()
        case .preferences: notch.focusMainWindow()
        case .system: notch.showSystem()
        case .keepAwake: notch.showKeepAwake()
        case .displayPower: notch.showDisplayPower()
        case .audio: notch.showAudio()
        case .ai: notch.showAILimits()
        case .avatars: notch.showAvatars()
        case .voice: activation.toggleListening()
        case .companion: notch.show()
        case .none: break
        }
    }

    private var animates: Bool { preferences.characterMotion && !preferences.usesReducedMotion && notch.isVisible }

    @ViewBuilder private var home: some View {
        if notch.fileReceptionPhase != .idle {
            VStack(spacing: 8) {
                CompanionFileReceiver(model: notch.fileReception, animates: animates)
                if notch.fileReceptionPhase == .ready || notch.fileReceptionPhase == .failed {
                    CompanionFileAttachment(model: notch.fileReception, onFiles: { notch.showFiles() }, onPreview: { ref in
                        notch.showFiles(); Task { await notch.files.open(ref, preview: true) }
                    })
                }
            }.padding(.horizontal, 26).padding(.vertical, 14)
        } else if let start = notch.welcomeStartedAt {
            VStack(spacing: 8) {
            HStack { Spacer(); Button(en ? "Skip introduction" : "Pular apresentação") { notch.finishWelcome() }.buttonStyle(IslandActionStyle(height: 26)) }
            CompanionTeamArrival(animates: animates, started: start, language: preferences.introductionLanguage)
                .frame(height: CompanionHomeLayout.height)
                .contentShape(Rectangle()).onTapGesture { notch.finishWelcome() }
            }.padding(.horizontal, 26).padding(.vertical, 12)
        } else { companionHome }
    }

    @ViewBuilder private var companionHome: some View {
        if let observation = notch.spatialAssistant.weatherObservation {
            CompanionWeatherScene(observation: observation, language: notch.spatialAssistant.responseLanguage, animates: animates,
                stop: notch.spatialAssistant.overlay.voiceSynthesizer.isSpeaking ? { notch.spatialAssistant.overlay.voiceSynthesizer.stop(); notch.spatialAssistant.screenInteraction.finishResponse() } : nil)
                .padding(.horizontal, 26).padding(.vertical, 16)
        } else {
            switch notch.homeForm {
            case .listening: IslandListeningView(notch: notch, activation: activation, assistant: assistant, animates: animates)
            case .answer: answer
            default: IslandHomePanel(notch: notch, reactions: reactions, animates: animates, quick: activateRail)
            }
        }
    }

    /// A resposta falada: o texto inteiro, copiar, parar a voz e um campo para continuar.
    @ViewBuilder private var answer: some View {
        if let response = notch.spatialAssistant.response {
            VStack(spacing: 0) {
                CompanionResponseCard(needsScreenPermission: notch.spatialAssistant.screenAccessIssue == .permission, retryScreen: { notch.spatialAssistant.retryScreenReading() }, isRetryingScreen: notch.spatialAssistant.isRetryingScreenReading, response: response, language: notch.spatialAssistant.responseLanguage,
                    speaks: notch.spatialAssistant.overlay.voiceSynthesizer.isSpeaking,
                    stop: { notch.spatialAssistant.overlay.voiceSynthesizer.stop(); notch.spatialAssistant.screenInteraction.finishResponse() },
                    dismiss: { notch.spatialAssistant.dismissResponse() },
                    clearContext: { notch.spatialAssistant.clearConversationContext(); notch.spatialAssistant.dismissResponse() },
                    reviewSummary: notch.spatialAssistant.screenControls.pendingReview?.summary,
                    confirmReview: { notch.spatialAssistant.confirmScreenReview() },
                    cancelReview: { notch.spatialAssistant.screenControls.cancelReview() }, flat: true, drawing: drawing)
                IslandAskField(notch: notch, activation: activation, en: en).padding(.horizontal, 16)
            }.padding(.horizontal, notch.geometry.floating ? 0 : 10).padding(.top, 2)
        }
    }
    /// Um desenho na tela pode ser copiado (código) ou fechado daqui.
    private var drawing: CompanionResponseCard.Drawing? {
        let overlay = notch.spatialAssistant.overlay
        let code = overlay.generatedCanvas.flatMap { $0.isCode ? $0.code : nil }
        guard code != nil || overlay.isPresentingOverlay else { return nil }
        return .init(code: code, close: overlay.isPresentingOverlay ? { overlay.dismiss() } : nil)
    }

    private var tools: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
            ForEach(preferences.toolActions) { action in IslandToolTile(action: action) { activateTool(action) } }
        }
    }

    private func activateTool(_ action: IslandToolAction) {
        switch action {
        case .companion: notch.show()
        case .audio: notch.showAudio()
        case .ai: notch.showAILimits()
        case .timer: notch.showTimer()
        case .clipboard: notch.showClipboard()
        case .calendar: notch.showCalendar()
        case .files: notch.showFiles()
        case .downloads: notch.showFiles(downloads: true)
        case .capture: notch.showCapture()
        case .avatars: notch.showAvatars()
        case .system: notch.showSystem()
        case .keepAwake: notch.showKeepAwake()
        case .displayPower: notch.showDisplayPower()
        case .preferences: notch.focusMainWindow()
        }
    }

    // MARK: Foco terminou

    private var celebration: some View {
        let focus = notch.latestCompletion?.interval == .focus
        return notice(title: focus ? "Focus complete!" : "Break complete!", message: completionMessage) {
            if assistant.hasActiveSession {
                Text(assistant.pomodoroTimeLabel).font(.system(size: 22, weight: .thin)).monospacedDigit()
                Button("Back to your break") { notch.hide() }.buttonStyle(IslandActionStyle())
            } else {
                Button(focus ? "Start break" : "Choose next focus") {
                    if focus { assistant.startBreak(); notch.showIsland() } else { notch.showFocusSetup() }
                }.buttonStyle(IslandActionStyle(primary: true))
            }
        }
    }
    private var completionMessage: LocalizedStringKey {
        if let minutes = notch.latestCompletion?.automaticBreakMinutes { return "You did it. Your \(minutes)-minute break has started." }
        return notch.latestCompletion?.interval == .focus ? "One thing done. Take a breath, you earned a break." : "Rested and ready. Start your next session whenever you like."
    }
    private var completion: some View {
        notice(title: LocalizedStringKey(assistant.activityTitle), message: assistant.interval == .focus ? "\(assistant.completedSessions) sessions done. Time for a break." : "Come back ready.") {
            Button {
                if assistant.interval == .focus { assistant.startBreak() } else { assistant.startFocusSession() }
                notch.showCurrentTask()
            } label: { Text(assistant.interval == .focus ? "Start \(assistant.nextBreakMinutes) min break" : "Start focus") }.buttonStyle(IslandActionStyle(primary: true))
        }
    }
    private func notice<A: View>(title: LocalizedStringKey, message: LocalizedStringKey, @ViewBuilder actions: () -> A) -> some View {
        HStack(spacing: 14) {
            IslandActor(persona: .rita, animation: .completed, size: 84, animates: animates)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 15, weight: .medium)).lineLimit(1)
                Text(message).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) { actions() }
            }.frame(maxWidth: .infinity, alignment: .leading)
            IslandIconButton(symbol: "xmark", label: "Hide widget") { notch.hide() }
        }.padding(.leading, 16).padding(.trailing, 20).frame(maxHeight: .infinity)
    }
}

/// Uma ferramenta na grade: símbolo e nome, preto e vidro, sem cor de enfeite.
private struct IslandToolTile: View {
    let action: IslandToolAction
    let run: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: run) {
            VStack(spacing: 9) {
                if action == .companion { AgentPortrait(persona: .sig, size: 30).frame(height: 26) }
                else { Image(systemName: action.symbol).font(.system(size: 19, weight: .light)).frame(height: 26) }
                Text(LocalizedStringKey(action.rawValue)).font(.system(size: 11)).lineLimit(2).multilineTextAlignment(.center).frame(height: 28, alignment: .top).foregroundStyle(hovering ? CompanionStyle.ink : CompanionStyle.muted)
            }
            .frame(maxWidth: .infinity).frame(height: 90).padding(.horizontal, 4)
            .background(Color.white.opacity(hovering ? 0.12 : 0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovering = $0 }
            .help(Text(LocalizedStringKey(action.subtitle)))
            .accessibilityLabel(Text(LocalizedStringKey(action.rawValue)))
    }
}

/// Compact action used inside the companion's stage.
struct ChompPill: ViewModifier {
    var primary = false
    func body(content: Content) -> some View {
        content.font(.system(size: 11, weight: .semibold))
            .foregroundStyle(primary ? CompanionStyle.accentOnFill : CompanionStyle.ink)
            .padding(.horizontal, 10).frame(height: 24)
            .background(primary ? AnyShapeStyle(CompanionStyle.accent) : AnyShapeStyle(CompanionStyle.edge.opacity(0.08)), in: SoftRect())
            .contentShape(SoftRect())
    }
}
