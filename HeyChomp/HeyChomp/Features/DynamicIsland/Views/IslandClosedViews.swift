import AppKit
import SwiftUI

/// Os olhos do Chomp: a ilha preta é o corpo dele. Piscam e acompanham o cursor de leve.
/// Lê o ponteiro poucas vezes por segundo, porque isto fica na tela o dia inteiro.
struct IslandEyes: View {
    var width: CGFloat = 6
    var height: CGFloat = 10
    var highlighted = false
    var animates = true
    @State private var closed = false
    @State private var gaze: CGFloat = 0
    var body: some View {
        HStack(spacing: width) {
            ForEach(0..<2, id: \.self) { _ in
                RoundedRectangle(cornerRadius: width / 2, style: .continuous).fill(IslandMetrics.eyes)
                    .frame(width: width, height: closed ? 1.5 : highlighted ? height * 0.55 : height)
            }
        }
        .frame(height: height)
        .offset(x: gaze)
        .animation(.easeOut(duration: 0.1), value: closed)
        .animation(.easeOut(duration: 0.35), value: gaze)
        .animation(.easeOut(duration: 0.15), value: highlighted)
        .task(id: animates) {
            closed = false; gaze = 0
            guard animates else { return }
            var beat = 0
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                beat += 1
                let next = Self.glance()
                if abs(next - gaze) > 0.4 { gaze = next }
                if beat % 15 == 0 {
                    closed = true
                    try? await Task.sleep(for: .milliseconds(110))
                    closed = false
                }
            }
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }
    @MainActor private static func glance() -> CGFloat {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) else { return 0 }
        return max(-3, min(3, (pointer.x - screen.frame.midX) / 220))
    }
}

/// Forma 1, repouso: desenhada na faixa de toque, então nunca bloqueia nada.
struct IslandRestView: View {
    @ObservedObject var notch: NotchWidgetViewModel
    @ObservedObject var preferences: CompanionPreferences
    var body: some View {
        GeometryReader { proxy in
            let wings = proxy.size.width > 220 || notch.geometry.cutoutWidth > 0
            ZStack {
                NotchPanelShape().fill(Color.black)
                HStack(spacing: 0) {
                    if wings {
                        eyes(width: 5, height: 9).frame(width: IslandMetrics.restWing + 6)
                        Spacer(minLength: 0)
                        quiet.frame(width: IslandMetrics.restWing + 6)
                    } else { eyes(width: 7, height: 11).frame(maxWidth: .infinity) }
                }
                if !wings { quiet.frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 20) }
            }
        }
        .environment(\.colorScheme, .dark)
    }
    private func eyes(width: CGFloat, height: CGFloat) -> some View {
        IslandEyes(width: width, height: notch.isQuiet ? 2 : height, animates: preferences.characterMotion && !preferences.usesReducedMotion && !notch.isQuiet)
    }
    @ViewBuilder private var quiet: some View {
        if notch.isQuiet { Image(systemName: "moon.fill").font(.system(size: 9)).foregroundStyle(CompanionStyle.muted).accessibilityLabel(Text("Muted")) }
    }
}

/// A onda do microfone, com as amostras de verdade.
struct IslandWave: View {
    @ObservedObject var meter: VoiceLevelMeter
    var bars = VoiceLevelMeter.count
    var height: CGFloat = 24
    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(meter.levels.suffix(bars).enumerated()), id: \.offset) { _, level in
                RoundedRectangle(cornerRadius: 1.5).fill(CompanionStyle.accent).frame(width: 3, height: max(3, height * level))
            }
        }
        .frame(height: height).animation(.linear(duration: 0.06), value: meter.levels).accessibilityHidden(true)
    }
}

/// Anel de etapas ou, quando não há etapas contadas, o tempo decorrido.
struct IslandProgressMark: View {
    let work: IslandWork
    var ring: CGFloat = 16
    var body: some View {
        if let progress = work.progress {
            Circle().stroke(Color.white.opacity(0.16), lineWidth: 2.5)
                .overlay { Circle().trim(from: 0, to: progress).stroke(CompanionStyle.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90)) }
                .frame(width: ring, height: ring)
                .accessibilityLabel(work.trailing(at: .now))
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(verbatim: work.trailing(at: context.date)).font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(CompanionStyle.accent)
            }
        }
    }
}

/// Os rostos de quem trabalha, em fila, sem repetir ninguém.
struct IslandFaces: View {
    let people: [LocalChatPersona]
    var size: CGFloat = 22
    var body: some View {
        HStack(spacing: -size * 0.28) {
            ForEach(Array(people.prefix(3)), id: \.self) { AgentRingAvatar(persona: $0, size: size) }
        }
    }
}

/// Botões da ilha: um principal em menta, os outros só com contorno. Cantos de 8, nunca pílula.
struct IslandActionStyle: ButtonStyle {
    var primary = false
    var height: CGFloat = 30
    var wide = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        configuration.label.font(.system(size: 12.5, weight: .medium)).lineLimit(1)
            .foregroundStyle(primary ? CompanionStyle.accentOnFill : CompanionStyle.ink)
            .padding(.horizontal, 14).frame(maxWidth: wide ? .infinity : nil).frame(height: height)
            .background(primary ? AnyShapeStyle(CompanionStyle.accent) : AnyShapeStyle(CompanionStyle.edge.opacity(configuration.isPressed ? 0.14 : 0)), in: shape)
            .overlay { if !primary { shape.strokeBorder(CompanionStyle.edge.opacity(0.18), lineWidth: 1) } }
            .opacity(enabled ? configuration.isPressed ? 0.8 : 1 : 0.4)
            .contentShape(shape)
    }
}

/// Formas 2 a 5 da ilha fechada: trabalhando, espiar, pedido e "terminou".
struct IslandClosedView: View {
    @ObservedObject private var call = LiveCall.shared
    @ObservedObject var notch: NotchWidgetViewModel
    @EnvironmentObject private var assistant: AssistantViewModel
    @EnvironmentObject private var activation: ActivationController
    @EnvironmentObject private var preferences: CompanionPreferences
    @Environment(\.islandPreview) private var preview
    private var en: Bool { activation.voiceLanguage.hasPrefix("en") }
    private var state: IslandSnapshot { notch.snapshot }
    private var animates: Bool { preferences.characterMotion && !preferences.usesReducedMotion && !preview }
    private var cutout: CGFloat { notch.geometry.cutoutWidth }

    var body: some View {
        form.overlay(alignment: .topTrailing) {
            if notch.placement.floats, notch.isNotice {
                Button { notch.dismissNotice() } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(CompanionStyle.muted).frame(width: 22, height: 22).background(Color.white.opacity(0.1), in: Circle()).contentShape(Circle()) }
                    .buttonStyle(PressScale()).padding(8).help(en ? "Close" : "Fechar").accessibilityLabel(en ? "Close" : "Fechar")
            }
        }
    }
    @ViewBuilder private var form: some View {
        switch notch.islandForm {
        case .rest: Button { notch.clickIsland() } label: { rest }.buttonStyle(.plain).accessibilityLabel("Open HeyChomp")
        case .working: Button { notch.clickIsland() } label: { strip }.buttonStyle(.plain).accessibilityLabel(stripLabel)
        case .peek: Button { notch.clickIsland() } label: { peek }.buttonStyle(.plain)
        case .approval: if let approval = state.approvals.first { approvalNotice(approval) }
        case .finished: if let finish = state.finish { finished(finish) }
        }
    }

    // MARK: Repouso e faixa

    private var rest: some View {
        row(left: { IslandEyes(width: cutout > 0 ? 5 : 7, height: cutout > 0 ? 9 : 11, highlighted: notch.isPointerHovering, animates: animates).offset(x: cutout > 0 ? 3 : 0) }, middle: { EmptyView() }, right: { EmptyView() }, centered: cutout == 0)
    }
    /// Com câmera, o conteúdo vai para as duas asas; sem câmera, vira uma linha só.
    private func row<L: View, M: View, R: View>(@ViewBuilder left: () -> L, @ViewBuilder middle: () -> M, @ViewBuilder right: () -> R, centered: Bool = false) -> some View {
        Group {
            if centered { left().frame(maxWidth: .infinity) }
            else if cutout > 0 {
                let wing = (notch.geometry.width - cutout) / 2
                HStack(spacing: 0) { left().frame(width: wing); Color.clear.frame(width: cutout); Color.clear.frame(width: wing).overlay { right() } }
            } else { HStack(spacing: 10) { left(); middle(); Spacer(minLength: 8); right() }.padding(.horizontal, 26) }
        }
        .frame(width: notch.geometry.width, height: notch.geometry.bodyHeight).contentShape(Rectangle())
    }

    @ViewBuilder private var strip: some View {
        if call.isOn {
            let member = call.speaker
            row {
                if case .bot = member { IslandEyes(width: 6, height: 10, animates: animates) }
                else { AgentRingAvatar(persona: { if case .team(let person) = member { person } else { call.persona } }(), size: 22) }
            } middle: {
                Text(verbatim: "\(call.name) · \(IslandCall.status(call, en))").font(.system(size: 13, weight: .medium)).lineLimit(1)
            } right: {
                if call.phone != nil { Image(systemName: "iphone").font(.system(size: 12, weight: .semibold)).foregroundStyle(CompanionStyle.accent) }
                else { CallWave(meter: call.meter, bright: call.mood == .speaking, still: !animates).scaleEffect(0.6).frame(width: 26, height: 18) }
            }
        } else if activation.voicePresented {
            row { IslandEyes(width: 6, height: 10, animates: animates) } middle: {
                Text(activation.isListening ? (en ? "Listening" : "Ouvindo") : activation.isVoiceBusy ? (en ? "Working on it" : "Cuidando disso") : (en ? "Reply ready" : "Resposta pronta")).font(.system(size: 13, weight: .medium))
            } right: {
                if activation.isListening { IslandWave(meter: activation.meter, bars: 8, height: 16) }
                else { Image(systemName: activation.commandAcknowledged ? "checkmark" : "ellipsis").font(.system(size: 12, weight: .semibold)).foregroundStyle(CompanionStyle.accent) }
            }
        } else if let work = state.works.first {
            let several = state.people.count > 1
            row { faces } middle: {
                Text(verbatim: several ? state.people.prefix(3).map(\.title).joined(separator: ", ") : "\(work.persona.title) · \(work.detail)").font(.system(size: 13, weight: .medium)).lineLimit(1)
            } right: {
                HStack(spacing: 8) { waiting; if several && state.approvals.isEmpty { count(state.works.count) } else { IslandProgressMark(work: work) } }
            }
        } else if !state.approvals.isEmpty {
            row { AgentRingAvatar(persona: state.approvals[0].persona, size: 22) } middle: { Text(verbatim: state.approvals[0].headline(en)).font(.system(size: 13, weight: .medium)).lineLimit(1) } right: { waiting }
        } else if assistant.hasTimerActivity {
            row { AgentRingAvatar(persona: .rita, size: 22) } middle: { Text(LocalizedStringKey(assistant.activityTitle)).font(.system(size: 13, weight: .medium)).lineLimit(1) } right: {
                HStack(spacing: 6) {
                    if assistant.activeTimerMode == .pomodoro { TimerRing(progress: assistant.pomodoroProgress, paused: !assistant.isRunning) }
                    Text(verbatim: assistant.compactTimeLabel).font(.system(size: 12.5, weight: .medium)).monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                }
            }
        } else if let nudge = notch.ritaNudges.nudge {
            row { AgentRingAvatar(persona: .rita, size: 22) } middle: { Text("\(nudge.minutes) min at the Mac without a break").font(.system(size: 13, weight: .medium)).lineLimit(1) } right: {
                if cutout > 0 { Text(verbatim: "\(nudge.minutes) min").font(.system(size: 11.5, weight: .medium)).monospacedDigit() }
            }
        } else { rest }
    }
    @ViewBuilder private var faces: some View {
        if preferences.showsWorkingFaces { IslandFaces(people: state.people) } else { IslandEyes(width: 6, height: 10, animates: animates) }
    }
    @ViewBuilder private var waiting: some View {
        if !state.approvals.isEmpty {
            Text(verbatim: "\(state.approvals.count)").font(.system(size: 10.5, weight: .bold)).monospacedDigit().foregroundStyle(CompanionStyle.accentOnFill)
                .frame(width: 18, height: 18).background(CompanionStyle.accent, in: Circle()).accessibilityLabel(en ? "waiting for you" : "esperando você")
        }
    }
    private func count(_ value: Int) -> some View {
        HStack(spacing: 5) { Circle().fill(CompanionStyle.accent).frame(width: 6, height: 6); Text(verbatim: "\(value)").font(.system(size: 12.5, weight: .medium)).monospacedDigit() }
    }
    private var stripLabel: Text {
        if let work = state.works.first { return Text(verbatim: "\(work.persona.title): \(work.detail)") }
        return assistant.hasTimerActivity ? Text("\(assistant.activityTitle), \(assistant.compactTimeLabel)") : Text("Open HeyChomp")
    }

    // MARK: Espiar

    private var peek: some View {
        let scene = state.scene(timerRunning: assistant.isRunning)
        return HStack(alignment: .center, spacing: 14) {
            IslandActor(persona: scene.persona, animation: scene.animation, size: 76, animates: animates)
            VStack(alignment: .leading, spacing: 0) {
                if !state.approvals.isEmpty {
                    peekRow(name: state.approvals.count == 1 ? state.approvals[0].headline(en) : (en ? "\(state.approvals.count) requests waiting for you" : "\(state.approvals.count) pedidos esperam você"), detail: nil) {
                        Text(en ? "review" : "ver").font(.system(size: 12, weight: .medium)).foregroundStyle(CompanionStyle.accent)
                    }
                }
                ForEach(state.works.prefix(3)) { work in
                    peekRow(name: work.persona.title, detail: work.line(en)) {
                        if work.progress != nil { Text(verbatim: work.trailing(at: .now)).font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted) } else { IslandProgressMark(work: work) }
                    }
                    if let progress = work.progress { IslandBar(progress: progress).padding(.bottom, 6) }
                }
                if assistant.hasTimerActivity {
                    peekRow(name: "Rita", detail: en ? assistant.activityTitle : NSLocalizedString(assistant.activityTitle, comment: "")) {
                        Text(verbatim: assistant.compactTimeLabel).font(.system(size: 12.5, weight: .medium)).monospacedDigit()
                    }
                }
                if notch.ritaNudges.nudge != nil { IslandNudgeRow(nudges: notch.ritaNudges, en: en) }
                Spacer(minLength: 0)
                Text(en ? "click to open everything" : "clique para abrir tudo").font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).frame(height: 28, alignment: .top)
            }.padding(.top, 8)
        }
        .padding(.leading, IslandMetrics.inset + 6).padding(.trailing, IslandMetrics.inset + 10).frame(height: notch.geometry.bodyHeight).contentShape(Rectangle())
    }
    private func peekRow<T: View>(name: String, detail: String?, @ViewBuilder trailing: () -> T) -> some View {
        HStack(spacing: 10) {
            (Text(verbatim: name).font(.system(size: 13, weight: .medium)) + Text(verbatim: detail.map { " · " + $0 } ?? "").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)).lineLimit(1)
            Spacer(minLength: 8)
            trailing()
        }.frame(height: 36)
    }

    private func approvalNotice(_ approval: IslandApproval) -> some View {
        HStack(alignment: .center, spacing: 14) {
            IslandActor(persona: approval.persona, animation: .approval, size: 92, animates: animates)
            IslandApprovalWords(approval: approval, more: state.approvals.count - 1, en: en, notch: notch).padding(.top, 14).padding(.bottom, 16)
        }.padding(.leading, IslandMetrics.inset + 6).padding(.trailing, IslandMetrics.inset + 10).frame(height: notch.geometry.bodyHeight)
    }

    // MARK: Terminou

    private func finished(_ finish: IslandFinish) -> some View {
        Button { notch.clickIsland() } label: {
            HStack(spacing: 14) {
                IslandActor(persona: finish.persona, animation: finish.failed ? .failure : .completed, size: 68, animates: animates)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: finish.failed ? (en ? "\(finish.persona.title) stopped" : "\(finish.persona.title) parou no meio") : (en ? "\(finish.persona.title) is done" : "\(finish.persona.title) terminou")).font(.system(size: 19, weight: .light)).lineLimit(1)
                    Text(verbatim: finish.text).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(en ? "see" : "ver").font(.system(size: 12.5, weight: .medium)).foregroundStyle(CompanionStyle.accent)
            }.padding(.horizontal, IslandMetrics.inset + 10).frame(height: notch.geometry.bodyHeight).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct IslandBar: View {
    let progress: Double
    /// Verde só no que está andando agora; medida parada fica em branco.
    var tint = CompanionStyle.accent
    var body: some View {
        GeometryReader { proxy in
            RoundedRectangle(cornerRadius: 1.5).fill(Color.white.opacity(0.14))
            RoundedRectangle(cornerRadius: 1.5).fill(tint).frame(width: proxy.size.width * progress)
        }.frame(height: 3).accessibilityHidden(true)
    }
}

struct TimerRing: View {
    let progress: Double
    let paused: Bool
    var body: some View {
        Circle().stroke(Color.white.opacity(0.16), lineWidth: 2.5)
            .overlay { Circle().trim(from: 0, to: progress).stroke(paused ? CompanionStyle.muted : CompanionStyle.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90)) }
            .frame(width: 14, height: 14).accessibilityHidden(true)
    }
}

/// O lembrete de levantar da Rita, em uma linha.
struct IslandNudgeRow: View {
    @ObservedObject var nudges: RitaStandNudges
    let en: Bool
    var body: some View {
        if let nudge = nudges.nudge {
            HStack(spacing: 10) {
                AgentRingAvatar(persona: .rita, size: 24)
                Text("\(nudge.minutes) min at the Mac without a break").font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Button("Stand up") { nudges.standUp() }.buttonStyle(IslandActionStyle(primary: true, height: 26))
                Button("Later") { nudges.later() }.buttonStyle(IslandActionStyle(height: 26))
            }.frame(height: 44)
        }
    }
}
