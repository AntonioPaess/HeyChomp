import AppKit
import SwiftUI

/// O painel aberto: abas, campo de pedido, o que está acontecendo agora e os atalhos escolhidos.
struct IslandHomePanel: View {
    @ObservedObject var notch: NotchWidgetViewModel
    @ObservedObject var reactions: CompanionReactions
    let animates: Bool
    let quick: (IslandRailAction) -> Void
    @EnvironmentObject private var assistant: AssistantViewModel
    @EnvironmentObject private var activation: ActivationController
    @EnvironmentObject private var preferences: CompanionPreferences
    @Environment(\.islandPreview) private var preview
    private var en: Bool { activation.voiceLanguage.hasPrefix("en") }
    private var state: IslandSnapshot { notch.snapshot }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if notch.homeTabs.count > 1 || notch.activeTab == .chat { tabs }
            if notch.activeTab == .chat { IslandQuickChat(notch: notch, chat: notch.agentRoom.localChat, en: en) }
            else if notch.placement == .side, notch.activeTab == .now {
                if notch.homeTabs.count == 1 { HStack(spacing: 4) { Text(en ? "Now" : "Agora").font(.system(size: 20, weight: .light)); Spacer(); corner } }
                now
                shortcuts
                Rectangle().fill(CompanionStyle.edge.opacity(0.08)).frame(height: 1)
                IslandQuickChat(notch: notch, chat: notch.agentRoom.localChat, en: en)
            }
            else {
                HStack(spacing: 8) {
                    IslandAskField(notch: notch, activation: activation, en: en)
                    if notch.homeTabs.count == 1 { corner }
                }
                switch notch.activeTab {
                case .approvals: ScrollView { ApprovalCards(notch: notch, en: en) }.scrollIndicators(.hidden)
                default: now
                }
                if notch.activeTab == .now { shortcuts }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, IslandMetrics.inset + (notch.geometry.floating ? 0 : 10)).padding(.top, 14).padding(.bottom, 16)
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(notch.homeTabs) { tab in
                let selected = tab == notch.activeTab
                Button { notch.homeTab = tab } label: {
                    HStack(spacing: 5) {
                        Text(title(tab)).font(.system(size: 12.5, weight: .medium)).foregroundStyle(selected ? CompanionStyle.ink : CompanionStyle.muted)
                        if tab == .approvals, !state.approvals.isEmpty { Text(verbatim: "\(state.approvals.count)").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(CompanionStyle.accent) }
                    }
                    .padding(.horizontal, 11).frame(height: 28)
                    .background(selected ? CompanionStyle.edge.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 0)
            corner
        }.frame(height: 28)
    }
    @ViewBuilder private var corner: some View {
            if notch.placement == .side {
                IslandIconButton(symbol: notch.pinned ? "pin.fill" : "pin", label: notch.pinned ? (en ? "Unpin panel" : "Soltar painel") : (en ? "Keep panel open" : "Manter painel aberto"), tint: notch.pinned ? CompanionStyle.accent : nil) { notch.pinned.toggle() }
            }
            IslandMenuButton(notch: notch, en: en)
    }
    private func title(_ tab: IslandHomeTab) -> String {
        switch tab {
        case .now: en ? "Now" : "Agora"
        case .chat: en ? "Chat" : "Conversa"
        case .approvals: en ? "Approvals" : "Aprovações"
        }
    }

    // MARK: Agora

    private var now: some View {
        VStack(alignment: .leading, spacing: 0) {
            IslandStage(notch: notch, reactions: reactions, animates: animates, en: en, open: open)
            let rows = VStack(alignment: .leading, spacing: 0) {
                if state.nudge { IslandNudgeRow(nudges: notch.ritaNudges, en: en).padding(.vertical, 4) }
                ForEach(state.supporting.prefix(IslandMetrics.maxRows)) { work in
                    Button { open(work) } label: {
                        IslandRow(face: work.persona, name: work.persona.title, detail: work.line(en)) { IslandProgressMark(work: work) }
                    }.buttonStyle(.plain)
                }
                if state.timerSupports {
                    Button { notch.showTimer() } label: {
                        IslandRow(face: .rita, name: "Rita", detail: en ? assistant.activityTitle : NSLocalizedString(assistant.activityTitle, comment: "")) {
                            Text(verbatim: assistant.compactTimeLabel).font(.system(size: 16, weight: .light)).monospacedDigit().contentTransition(.numericText(countsDown: true))
                        }
                    }.buttonStyle(.plain)
                }
                if state.awake { IslandAwakeRow(controller: notch.keepAwake, en: en) }
                if let event = state.nextEvent {
                    Button { notch.showCalendar() } label: { IslandRow(face: .gantt, name: "Gantt", detail: event) { EmptyView() } }.buttonStyle(.plain)
                }
            }
            if IslandMetrics.now(state) > IslandStage.height { rows.padding(.horizontal, 4).padding(.top, 8) }
        }
    }
    private func open(_ work: IslandWork) {
        switch work.source {
        case .chat(let id): notch.openChat(id)
        case .cli: notch.showAILimits()
        case .task: notch.showAgentRoom()
        }
    }

    /// Os botões que flutuavam em volta da ilha, agora numa linha discreta. Continuam configuráveis em Ajustes.
    @ViewBuilder private var shortcuts: some View {
        let actions = preferences.visibleRail
        if !actions.isEmpty {
            HStack(spacing: 8) {
                ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                    IslandShortcut(action: action) { quick(action) }
                }
            }.frame(height: 34)
        }
    }
}

struct IslandShortcut: View {
    let action: IslandRailAction
    let run: () -> Void
    @State private var hovering: Bool
    init(action: IslandRailAction, hovering: Bool = false, run: @escaping () -> Void) { self.action = action; self.run = run; _hovering = State(initialValue: hovering) }
    var body: some View {
        Button(action: run) {
            // O nome toma o lugar do ícone na hora em que o mouse chega, sem esperar a dica do sistema.
            ZStack {
                Image(systemName: action.symbol).font(.system(size: 14, weight: .regular)).symbolRenderingMode(.monochrome).foregroundStyle(CompanionStyle.ink.opacity(0.82)).opacity(hovering ? 0 : 1)
                Text(LocalizedStringKey(action.rawValue)).font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 4).opacity(hovering ? 1 : 0)
            }
                .frame(maxWidth: .infinity).frame(height: 34)
                .background(CompanionStyle.edge.opacity(hovering ? 0.12 : 0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous)).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovering = $0 }
            .help(Text(LocalizedStringKey(action.rawValue))).accessibilityLabel(Text(LocalizedStringKey(action.rawValue)))
    }
}

struct IslandRow<T: View>: View {
    let face: LocalChatPersona
    let name: String
    let detail: String
    @ViewBuilder let trailing: () -> T
    var body: some View {
        HStack(spacing: 10) {
            AgentRingAvatar(persona: face, size: 26)
            (Text(verbatim: name).font(.system(size: 13, weight: .medium)) + Text(verbatim: detail.isEmpty ? "" : " · " + detail).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)).lineLimit(1)
            Spacer(minLength: 8)
            trailing()
        }.frame(height: IslandMetrics.row).contentShape(Rectangle())
    }
}

private struct IslandAwakeRow: View {
    @ObservedObject var controller: KeepAwakeViewModel
    let en: Bool
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "cup.and.saucer").font(.system(size: 13)).frame(width: 26, height: 26).background(CompanionStyle.edge.opacity(0.08), in: Circle())
            Text(verbatim: "Keep Awake").font(.system(size: 13, weight: .medium))
            Spacer(minLength: 8)
            if !controller.missing.isEmpty { Text(verbatim: AwakeCondition.waiting(controller.missing, english: en)).font(.system(size: 12)).foregroundStyle(.orange).lineLimit(1) }
            else if let left = controller.remaining { Text(Duration.seconds(left).formatted(.time(pattern: .hourMinuteSecond))).font(.system(size: 13)).monospacedDigit().foregroundStyle(CompanionStyle.muted) }
            else { Text(en ? "no limit" : "sem limite").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
            Button("Stop") { controller.stop() }.buttonStyle(IslandActionStyle(height: 26))
        }.frame(height: IslandMetrics.row)
    }
}

struct IslandIconButton: View {
    let symbol: String
    let label: String
    var tint: Color? = nil
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint ?? (hovering ? CompanionStyle.ink : CompanionStyle.muted))
                .frame(width: 28, height: 28).background(CompanionStyle.edge.opacity(hovering ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous)).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovering = $0 }.help(Text(LocalizedStringKey(label))).accessibilityLabel(Text(LocalizedStringKey(label)))
    }
}

/// "···": silenciar, mudar de lugar, abrir o app, ajustes.
struct IslandMenuButton: View {
    let notch: NotchWidgetViewModel
    let en: Bool
    var body: some View {
        IslandIconButton(symbol: "ellipsis", label: en ? "Options" : "Opções") {
            notch.companionMenu().popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
    }
}

/// "Peça para a equipe…": texto vai para a conversa, sem áudio; o microfone fala com o Chomp.
struct IslandAskField: View {
    let notch: NotchWidgetViewModel
    @ObservedObject var activation: ActivationController
    let en: Bool
    @State private var text = ""
    @State private var focus = UUID().uuidString
    @Environment(\.islandPreview) private var preview
    private var placeholder: String { en ? "Ask the team for anything…" : "Peça para a equipe…" }
    var body: some View {
        HStack(spacing: 10) {
            AgentPortrait(persona: .sig, size: 24)
            if preview { Text(verbatim: placeholder).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).frame(maxWidth: .infinity, alignment: .leading) }
            else { AgentChatComposer(text: $text, focusID: focus, placeholder: placeholder, submit: send).frame(minHeight: 20, maxHeight: 52).fixedSize(horizontal: false, vertical: true) }
            if text.isEmpty { IslandIconButton(symbol: "mic", label: "Speak to your companion") { activation.toggleListening() } }
            else { Button(action: send) { Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold)).foregroundStyle(CompanionStyle.accentOnFill).frame(width: 26, height: 26).background(CompanionStyle.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous)) }.buttonStyle(.plain).accessibilityLabel(en ? "Send" : "Enviar") }
        }
        .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 7).frame(minHeight: 40)
        .background(CompanionStyle.edge.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
    private func send() { let value = text; text = ""; notch.ask(value) }
}

// MARK: Aprovações

/// Um pedido inteiro por vez, o mesmo na ilha e na página Hoje. Os outros esperam na linha de baixo.
struct ApprovalCards: View {
    @ObservedObject var notch: NotchWidgetViewModel
    let en: Bool
    var body: some View {
        let all = notch.snapshot.approvals, at = all.firstIndex { $0.id == notch.openApproval } ?? 0
        VStack(spacing: 8) {
            if all.indices.contains(at) {
                let approval = all[at]
                Group {
                switch approval {
                case .engine(let request):
                    EnginePermissionCard(request: request) { choice in
                        notch.permissions.answer(request.idempotencyKey, allow: choice != .deny, always: choice == .always)
                    }
                case .system(let pending):
                    VStack(alignment: .leading, spacing: 10) {
                        Text(verbatim: pending.title).font(.system(size: 14, weight: .medium))
                        Text(verbatim: pending.detail).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            Button(en ? "Confirm" : "Confirmar") { notch.answer(approval, allow: true) }.buttonStyle(IslandActionStyle(primary: true))
                            Button(en ? "Cancel" : "Cancelar") { notch.answer(approval, allow: false) }.buttonStyle(IslandActionStyle())
                        }
                    }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(CompanionStyle.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                }.id(approval.id)
                if all.count > 1 {
                    let next = all[(at + 1) % all.count]
                    Button { notch.openApproval = next.id } label: {
                        IslandRow(face: next.persona, name: en ? "\(all.count - 1) more" : "mais \(all.count - 1)", detail: next.headline(en)) {
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(CompanionStyle.muted)
                        }
                    }.buttonStyle(.plain).padding(.horizontal, 4).accessibilityHint(en ? "Shows the next request" : "Mostra o próximo pedido")
                }
            }
        }
    }
}

/// A conversa rápida da bolha e da gaveta: a mesma conversa do app, com troca de pessoa no topo.
struct IslandQuickChat: View {
    @ObservedObject var notch: NotchWidgetViewModel
    @ObservedObject var chat: LocalChatViewModel
    let en: Bool
    private static let order: [LocalChatPersona] = [.sig, .rita, .ada, .gantt, .elinor, .toni]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ForEach(Self.order, id: \.self) { persona in
                    let selected = chat.selected?.persona == persona
                    Button { notch.openPersona(persona) } label: {
                        AgentPortrait(persona: persona, size: 28).background(CompanionStyle.edge.opacity(0.06), in: Circle())
                            .overlay { Circle().strokeBorder(selected ? CompanionStyle.agent(persona) : .clear, lineWidth: 1.5) }.opacity(selected ? 1 : 0.6)
                    }.buttonStyle(.plain).help(persona.title).accessibilityLabel(persona.title)
                }
                Spacer(minLength: 4)
                Button { notch.focusMainWindow() } label: { Label(en ? "open in app" : "abrir no app", systemImage: "arrow.up.right").font(.system(size: 11.5)).foregroundStyle(CompanionStyle.muted).labelStyle(TrailingIcon()) }.buttonStyle(.plain)
            }
            if let selected = chat.selected { LocalChatPrompt(chat: chat, conversation: selected, compact: true, active: notch.isVisible).padding(.horizontal, -14).frame(maxHeight: .infinity) }
            else { Spacer(minLength: 0) }
        }
        .task { if chat.selected == nil { _ = await chat.openPersona(.sig) } }
    }
}

private struct TrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 4) { configuration.title; configuration.icon.imageScale(.small) } }
}

// MARK: Ouvindo e resposta

/// A chamada que começou no atalho.
struct IslandCall: View {
    @ObservedObject var call = LiveCall.shared
    let en: Bool
    let animates: Bool

    static func status(_ call: LiveCall, _ en: Bool) -> String {
        guard call.stage == .open else { return en ? "Calling…" : "Chamando…" }
        return switch call.mood {
        case .permission: en ? "Waiting for your answer on screen" : "Esperando sua resposta na tela"
        case .working: en ? "Looking into it" : "Vendo isso"
        case .speaking: en ? "Speaking" : "Falando"
        case .listening: call.phone != nil ? (en ? "On your iPhone" : "No seu iPhone") : call.muted ? (en ? "Microphone off" : "Microfone desligado") : call.caption.isEmpty ? (en ? "You can talk" : "Pode falar") : (en ? "Listening" : "Ouvindo")
        }
    }
    private var trouble: String? { if case .failed(let reason) = call.stage { reason } else { nil } }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            IslandActor(persona: call.persona, animation: call.stage != .open ? .hello : call.mood == .speaking ? .proud : call.mood == .working ? .searching : call.mood == .permission ? .question : .listening, size: 88, animates: animates)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(verbatim: trouble == nil ? "\(call.name) · \(Self.status(call, en))" : (en ? "The call ended" : "A chamada caiu")).font(.system(size: 15, weight: .medium)).lineLimit(1)
                    if trouble == nil { CallWave(meter: call.meter, bright: call.mood == .speaking, still: !animates).scaleEffect(0.8) }
                }.frame(height: 26)
                Text(verbatim: trouble ?? call.notice ?? (call.caption.isEmpty ? (call.stage == .open ? (en ? "Hang up when you're done." : "Desligue quando terminar.") : " ") : call.caption.trimmingCharacters(in: .whitespacesAndNewlines)))
                    .font(.system(size: 13)).foregroundStyle(trouble == nil && !call.captionIsPerson && !call.caption.isEmpty ? CompanionStyle.ink : CompanionStyle.muted)
                    .lineLimit(trouble == nil ? 2 : 4).truncationMode(.head).frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(spacing: 6) {
                if trouble == nil {
                    Button(en ? "Hang up" : "Desligar") { call.hangUp() }.buttonStyle(IslandActionStyle(primary: true))
                    if call.stage == .open { Button(call.muted ? (en ? "Unmute" : "Ligar mic") : (en ? "Mute" : "Mudo")) { call.toggleMute() }.buttonStyle(IslandActionStyle()) }
                } else { Button(en ? "Close" : "Fechar") { call.dismiss() }.buttonStyle(IslandActionStyle()) }
            }.fixedSize()
        }
    }
}

/// A ilha vira um microfone: a onda de verdade, o texto ao vivo e como terminar.
struct IslandListeningView: View {
    let notch: NotchWidgetViewModel
    @ObservedObject var activation: ActivationController
    @ObservedObject var assistant: AssistantViewModel
    let animates: Bool
    private var en: Bool { activation.voiceLanguage.hasPrefix("en") }
    private var speaking: Bool { notch.spatialAssistant.overlay.voiceSynthesizer.isSpeaking }
    var body: some View {
        if notch.callIsHere { IslandCall(en: en, animates: animates).padding(.horizontal, IslandMetrics.inset + 10).frame(maxHeight: .infinity) } else { listening }
    }
    private var listening: some View {
        HStack(alignment: .center, spacing: 12) {
            IslandActor(persona: .sig, animation: CompanionAnimation.resolve(voice: activation.companionVoicePhase, mood: activation.commandAcknowledged ? .understood : .idle, listening: activation.isListening), size: 88, animates: animates)
            VStack(alignment: .leading, spacing: 7) {
                if activation.isListening { IslandWave(meter: activation.meter) }
                else { Text(verbatim: IslandVoiceCopy.headline(activation: activation, notch: notch, assistant: assistant, mood: .idle, en: en)).font(.system(size: 15, weight: .medium)).frame(height: 24) }
                message.font(.system(size: 13)).foregroundStyle(activation.transcript.isEmpty ? CompanionStyle.muted : CompanionStyle.ink)
                    .lineLimit(activation.voicePermissionIssue == nil ? 2 : 4).frame(maxWidth: .infinity, alignment: .leading)
            }
            control
        }
        .padding(.horizontal, IslandMetrics.inset + 10).frame(maxHeight: .infinity)
    }
    private var message: Text {
        if activation.isConversing {
            return activation.conversation.transcript.isEmpty ? Text(en ? "Speak to interrupt." : "Fale para interromper.") : Text(verbatim: "“\(activation.conversation.transcript)”")
        }
        return activation.transcript.isEmpty ? Text(LocalizedStringKey(activation.voiceStatus)) : Text(verbatim: "“\(activation.transcript)”")
    }
    @ViewBuilder private var control: some View {
        if activation.isConversing {
            Button(en ? "End" : "Encerrar") { activation.cancelVoiceCommand(keepCompanionVisible: true) }.buttonStyle(IslandActionStyle())
        } else if activation.isListening, activation.isHeldToTalk {
            Text(en ? "release to send" : "solte para enviar").font(.system(size: 11.5)).foregroundStyle(CompanionStyle.muted)
        } else if activation.isListening {
            VStack(spacing: 6) {
                Button(en ? "Send" : "Enviar") { activation.finishListening() }.buttonStyle(IslandActionStyle(primary: true))
                Button(en ? "Cancel" : "Cancelar") { activation.cancelVoiceCommand(keepCompanionVisible: true) }.buttonStyle(IslandActionStyle())
            }.fixedSize()
        } else if activation.isVoiceBusy {
            Button(en ? "Cancel" : "Cancelar") { activation.cancelVoiceCommand(keepCompanionVisible: true) }.buttonStyle(IslandActionStyle())
        } else {
            VStack(spacing: 6) {
                if !activation.commandAcknowledged { Button(en ? "Try again" : "Tentar de novo") { activation.toggleListening() }.buttonStyle(IslandActionStyle(primary: true)) }
                Button(en ? "Close" : "Fechar") { activation.cancelVoiceCommand(keepCompanionVisible: true) }.buttonStyle(IslandActionStyle())
            }.fixedSize()
        }
    }
}

/// As falas curtas do Chomp conforme o estado real da voz, do foco e das brincadeiras.
@MainActor enum IslandVoiceCopy {
    static func headline(activation: ActivationController, notch: NotchWidgetViewModel, assistant: AssistantViewModel, mood: CompanionMood, en: Bool) -> String {
        let voice = notch.spatialAssistant.overlay.voiceSynthesizer
        if activation.isPreparing { return en ? "Getting ready…" : "Preparando…" }
        if activation.isListening { return en ? "I’m listening." : "Estou escutando." }
        if activation.isFinalizing { return en ? "Finishing your command…" : "Finalizando seu pedido…" }
        if voice.isPreparingAudio { return en ? "Preparing voice…" : "Preparando a voz…" }
        if voice.isSpeaking { return en ? "Speaking…" : "Falando…" }
        if activation.isExecutingVoiceCommand || activation.isPresentingVoiceProcessing { return en ? "On it." : "Cuidando disso." }
        if activation.isConversing { return activation.conversation.isPreparing ? (en ? "Getting ready…" : "Preparando…") : (en ? "I’m listening." : "Estou escutando.") }
        if activation.voicePresented && !activation.commandAcknowledged { return en ? "Let’s try that again." : "Vamos tentar de novo." }
        if activation.commandAcknowledged { return en ? "Got it." : "Pronto." }
        switch mood {
        case .happy: return en ? "Hey, that tickles!" : "Ei, faz cócegas!"
        case .annoyed: return en ? "Okay, okay. I’m here!" : "Tá bom, tô aqui!"
        case .asleep: return en ? "Tiny nap. Be right back." : "Um cochilo rápido. Já volto."
        case .waking: return en ? "I’m awake! What’s next?" : "Acordei! Qual é a próxima?"
        case .startled: return en ? "Oh! You surprised me." : "Opa! Você me surpreendeu."
        case .understood: return en ? "Got it." : "Entendido."
        case .celebrating: return en ? "One thing done!" : "Mais uma tarefa pronta!"
        case .idle: return en ? "Ready when you are." : "Pronto quando você estiver."
        }
    }
}
