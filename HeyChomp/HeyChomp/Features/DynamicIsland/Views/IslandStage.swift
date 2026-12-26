import SwiftUI

/// O personagem inteiro, com o acessório, dentro do próprio quadro: a caixa saiu da medida de
/// oito poses de cada um, então nada corta na borda nem encosta no texto. Todos pisam na mesma linha.
struct IslandActor: View {
    let persona: LocalChatPersona
    let animation: CompanionAnimation
    var size: CGFloat = 96
    var animates = true
    var gaze = CGSize.zero
    /// Onde o corpo parado termina no desenho original.
    private var floor: CGFloat {
        switch persona { case .sig: 0.92; case .rita: 0.85; case .ada: 0.83; case .gantt: 0.80; case .elinor: 0.82; case .toni: 0.78 }
    }
    static func height(_ size: CGFloat) -> CGFloat { size * 0.92 }
    var body: some View {
        CompanionCharacter(size: size, avatar: persona.avatar, animates: animates, gaze: gaze, animation: animation == .idle ? nil : animation)
            .offset(x: persona == .ada ? -size * 0.03 : 0, y: size * (0.89 - floor))
            .frame(width: size * 0.9, height: Self.height(size))
            .id(persona)
            .transition(.opacity.combined(with: .scale(scale: 0.92)))
            .animation(animates ? .spring(duration: 0.4, bounce: 0.2) : nil, value: persona)
    }
}

/// A página "Agora": quem importa neste momento, uma frase e uma ação.
struct IslandStage: View {
    static let height: CGFloat = 148
    /// Uns 60% da altura do cartão, com o acessório.
    static let actor: CGFloat = 106
    @ObservedObject var notch: NotchWidgetViewModel
    @ObservedObject var reactions: CompanionReactions
    let animates: Bool
    let en: Bool
    let open: (IslandWork) -> Void
    @EnvironmentObject private var assistant: AssistantViewModel
    @EnvironmentObject private var activation: ActivationController
    @EnvironmentObject private var preferences: CompanionPreferences
    private var state: IslandSnapshot { notch.snapshot }
    private var scene: IslandScene {
        state.scene(companion: LocalChatPersona(rawValue: preferences.avatar.rawValue) ?? .sig, quiet: notch.isQuiet, timerRunning: assistant.isRunning)
    }

    var body: some View {
        let scene = scene
        HStack(alignment: .center, spacing: 14) {
            actor(scene).padding(.leading, 12)
            words(scene).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).padding(.vertical, 14).padding(.trailing, 16)
        }
        .frame(height: Self.height)
        .background(Color.white.opacity(0.055))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1) }
        .animation(animates ? .spring(duration: 0.5, bounce: 0.2) : nil, value: scene)
    }

    @ViewBuilder private func actor(_ scene: IslandScene) -> some View {
        if scene.act == .resting {
            CompanionInteraction(action: { reactions.touch() }) {
                FollowingPointer(enabled: animates) { pointer in
                    IslandActor(persona: scene.persona, animation: CompanionAnimation.resolve(voice: activation.companionVoicePhase, mood: activation.commandAcknowledged ? .understood : reactions.mood), size: Self.actor, animates: animates, gaze: pointer)
                }
            }.frame(width: Self.actor * 0.9, height: IslandActor.height(Self.actor)).accessibilityLabel("Interact with Chomp")
        } else { IslandActor(persona: scene.persona, animation: scene.animation, size: Self.actor, animates: animates) }
    }

    @ViewBuilder private func words(_ scene: IslandScene) -> some View {
        switch scene.act {
        case .asking:
            if let approval = state.approvals.first { IslandApprovalWords(approval: approval, more: state.approvals.count - 1, en: en, notch: notch) }
        case .working, .researching:
            if let work = state.works.first {
                Button { open(work) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        caption(work.persona, work.gesture?.title(en) ?? (scene.act == .researching ? (en ? "researching" : "pesquisando") : (en ? "working" : "trabalhando")))
                        Text(verbatim: work.title).font(.system(size: 20, weight: .light)).lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        IslandWorkMeter(work: work, en: en)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        case .focusing, .paused:
            VStack(alignment: .leading, spacing: 2) {
                caption(.rita, en ? assistant.activityTitle : NSLocalizedString(assistant.activityTitle, comment: ""))
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: assistant.compactTimeLabel).font(.system(size: 44, weight: .thin)).monospacedDigit().contentTransition(.numericText(countsDown: true))
                        .lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1)
                    Spacer(minLength: 4)
                    // Na gaveta, mais estreita, o tempo fica inteiro e o botão vira ícone.
                    ViewThatFits(in: .horizontal) {
                        Button(en ? "Controls" : "Controles") { notch.showTimer() }.buttonStyle(IslandActionStyle()).fixedSize()
                        Button { notch.showTimer() } label: { Image(systemName: "slider.horizontal.3") }.buttonStyle(IslandActionStyle()).fixedSize()
                            .accessibilityLabel(en ? "Controls" : "Controles").help(en ? "Controls" : "Controles")
                    }
                }
                Spacer(minLength: 0)
                if assistant.activeTimerMode == .pomodoro { IslandBar(progress: assistant.pomodoroProgress).padding(.bottom, 4) }
            }
        case .sleeping:
            let until = (notch.quietUntil ?? .now).formatted(.dateTime.hour(.twoDigits(amPM: .abbreviated)).minute().locale(Locale(identifier: en ? "en_US" : "pt_BR")))
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: en ? "Quiet until \(until)" : "Silêncio até \(until)").font(.system(size: 22, weight: .light)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
                Text(en ? "Nothing pops up on its own until then." : "Nada aparece sozinho até lá.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                Button(en ? "Turn notices back on" : "Voltar a avisar") { notch.endQuiet() }.buttonStyle(IslandActionStyle()).padding(.top, 9)
            }
        default:
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: IslandVoiceCopy.headline(activation: activation, notch: notch, assistant: assistant, mood: reactions.mood, en: en))
                    .font(.system(size: 22, weight: .light)).lineLimit(2).minimumScaleFactor(0.85)
                Text(en ? "Nobody is working right now." : "Ninguém está trabalhando agora.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            }
        }
    }
    private func caption(_ persona: LocalChatPersona, _ doing: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(CompanionStyle.agent(persona)).frame(width: 6, height: 6)
            (Text(verbatim: persona.title).foregroundStyle(CompanionStyle.ink) + Text(verbatim: " · " + doing).foregroundStyle(CompanionStyle.muted)).font(.system(size: 12, weight: .medium)).lineLimit(1)
        }
    }
}

/// Etapas contadas viram barra; sem etapas, só o tempo de verdade.
struct IslandWorkMeter: View {
    let work: IslandWork
    let en: Bool
    var body: some View {
        if let progress = work.progress, let step = work.step, let steps = work.steps {
            VStack(alignment: .leading, spacing: 7) {
                Text(verbatim: en ? "\(step) of \(steps) steps done" : "\(step) de \(steps) etapas prontas").font(.system(size: 11.5)).monospacedDigit().foregroundStyle(CompanionStyle.muted)
                IslandBar(progress: progress)
            }.animation(.spring(duration: 0.6, bounce: 0.1), value: progress)
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(verbatim: work.trailing(at: context.date)).font(.system(size: 26, weight: .thin)).monospacedDigit()
            }
        }
    }
}

/// O pedido por inteiro: quem, o quê, para quem, e as respostas. Igual no aviso e no palco.
struct IslandApprovalWords: View {
    let approval: IslandApproval
    var more = 0
    let en: Bool
    let notch: NotchWidgetViewModel
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: approval.headline(en)).font(.system(size: 17, weight: .light)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if more > 0 { Text(verbatim: "+\(more)").font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted) }
            }
            if !approval.detail(en).isEmpty {
                Text(verbatim: approval.detail(en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 2)
            HStack(spacing: 8) {
                if approval.needsReading { Button(en ? "Read and decide" : "Ler e decidir") { notch.reviewApprovals() }.buttonStyle(IslandActionStyle(primary: true, wide: true)) }
                else {
                    Button(en ? "Allow" : "Permitir") { notch.answer(approval, allow: true) }.buttonStyle(IslandActionStyle(primary: true, wide: true))
                    Button(en ? "View" : "Ver") { notch.reviewApprovals() }.buttonStyle(IslandActionStyle(wide: true))
                }
                Button(en ? "Deny" : "Negar") { notch.answer(approval, allow: false) }.buttonStyle(IslandActionStyle(wide: true))
            }
        }.accessibilityElement(children: .contain)
    }
}
