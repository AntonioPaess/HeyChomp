import SwiftUI
import WebKit

/// Falar com alguém: a chamada ao vivo quando o Mac atende, ou a fala que vira texto quando não.
struct TalkView: View {
    let kind: Conversation.Kind
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    var body: some View {
        if app.canCall(kind), !router.dictates { CallView(kind: kind) } else { VoiceView(kind: kind) }
    }
}

struct CallView: View {
    let kind: Conversation.Kind
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PhoneCall.understoodKey) private var understood = false
    private var call: PhoneCall { app.call }
    /// Uma permissão esperando toma a tela: os botões dela não podem ficar escondidos.
    private var asks: Bool { !app.macNeeds.isEmpty }
    private var members: [AppModel.Member] { switch kind { case .team, .project: app.members(of: kind); default: [] } }

    var body: some View {
        Group { if understood { room } else { consent } }
            .padding(24).frame(maxWidth: .infinity).screen()
            .task(id: understood) { if understood, !call.isOn { await app.startCall(kind) } }
            .onChange(of: call.stage) { old, now in if now == .open { Haptics.press() }; if now == .idle, old != .idle { dismiss() } }
            .onDisappear { call.end() }
    }

    private var room: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            if members.isEmpty {
                SpeakerFace(kind: call.who.flatMap { app.kind(who: $0) } ?? kind, size: asks ? 72 : 170)
                Text(call.who.flatMap { app.kind(who: $0) }.map { app.title(of: $0) } ?? kind.agent?.name ?? app.title(of: kind)).font(.title.weight(.light))
            } else if !asks {
                Text(app.title(of: kind)).font(.title.weight(.light))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: members.count == 2 || members.count == 4 ? 2 : 3), spacing: 18) { ForEach(members) { seat($0) } }
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in Text(status(context.date)).font(.body).monospacedDigit().foregroundStyle(Palette.muted).multilineTextAlignment(.center) }
            if !asks {
            wave
            Text(call.caption.isEmpty ? " " : call.caption.trimmingCharacters(in: .whitespacesAndNewlines)).font(.title3).multilineTextAlignment(.center)
                .foregroundStyle(call.captionIsPerson ? Palette.muted : Palette.ink).lineLimit(4).truncationMode(.head).frame(minHeight: 60, alignment: .top)
            }
            if let need = app.macNeeds.first { ScrollView { MacPermitCard(permit: need.permit, kind: kind, isSealed: need.sealed == true).id(need.id) }.scrollBounceBehavior(.basedOnSize).layoutPriority(1) }
            Spacer(minLength: 0)
            controls
        }
        .background(alignment: .bottomTrailing) { if let sound = call.sound as? LiveCallAudio { CallPage(view: sound.view).frame(width: 2, height: 2).opacity(0.02).accessibilityHidden(true) } }
    }

    private func seat(_ member: AppModel.Member) -> some View {
        let speaks = call.who.map { $0.caseInsensitiveCompare(member.id) == .orderedSame } == true
        return VStack(spacing: 8) {
            WhoFace(who: member.id, size: 76)
                .overlay { Circle().strokeBorder(Palette.accent, lineWidth: 3).padding(-5).opacity(speaks ? 1 : 0) }
                .scaleEffect(speaks ? 1.06 : 1).animation(Motion.feedback, value: speaks)
            Text(member.name).font(.footnote.weight(speaks ? .semibold : .regular)).foregroundStyle(speaks ? Palette.ink : Palette.muted).lineLimit(1)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(member.name).accessibilityValue(speaks ? tr("falando", "speaking") : "")
    }

    private var wave: some View {
        let speaking = call.voice > call.person, level = speaking ? call.voice : call.person
        return HStack(spacing: 7) {
            ForEach(Array([0.3, 0.45, 0.6, 0.8, 0.95, 1, 0.95, 0.8, 0.6, 0.45, 0.3].enumerated()), id: \.offset) { _, shape in
                Capsule().fill(speaking ? Palette.accent : Palette.muted).frame(width: 5, height: 6 + 44 * min(1, level * 1.4) * shape)
            }
        }
        .frame(height: 54).opacity(call.stage == .open ? 1 : 0.25).animation(.easeOut(duration: 0.1), value: level).accessibilityHidden(true)
    }

    @ViewBuilder private var controls: some View {
        if case .failed = call.stage {
            VStack(spacing: 10) {
                Button(tr("Ligar de novo", "Call again")) { Task { await app.startCall(kind) } }.buttonStyle(.chompPrimary)
                Button(tr("Falar sem ligação", "Talk without a call")) { router.dictates = true }.buttonStyle(.chompSecondary)
                Button(tr("Fechar", "Close")) { dismiss() }.font(.subheadline).foregroundStyle(Palette.muted).frame(minHeight: 44)
            }
        } else {
            HStack(spacing: 34) {
                control(call.muted ? "mic.slash.fill" : "mic.fill", call.muted ? tr("Ligar microfone", "Unmute") : tr("Mudo", "Mute"), Palette.raised, Palette.ink) { call.toggleMute() }.disabled(call.stage != .open)
                control("phone.down.fill", tr("Desligar", "Hang up"), Palette.destructive, Palette.page) { call.end(); dismiss() }
            }
        }
    }

    private func status(_ now: Date) -> String {
        switch call.stage {
        case .failed(let reason): return reason
        case .idle, .calling: return tr("Chamando pelo seu Mac", "Calling through your Mac")
        case .open:
            let doing = !app.macNeeds.isEmpty ? tr("Esperando sua resposta", "Waiting for your answer") : call.isSpeaking ? tr("Falando", "Speaking") : call.isWorking ? tr("Vendo isso", "Looking into it")
                : call.muted ? tr("Microfone desligado", "Microphone off") : call.caption.isEmpty ? tr("Pode falar", "You can talk") : tr("Ouvindo", "Listening")
            let seconds = Int(max(0, now.timeIntervalSince(call.startedAt ?? now)))
            return doing + " · \(seconds / 60):" + String(format: "%02d", seconds % 60)
        }
    }

    private var consent: some View {
        VStack(spacing: 18) {
            Spacer()
            SpeakerFace(kind: kind, size: 120)
            Text(tr("Chamada ao vivo", "Live call")).font(.title.weight(.light))
            Text(tr("Sua voz e as respostas faladas passam pelo ChatGPT, na sua conta, e gastam do seu plano enquanto a chamada estiver aberta. Se você liberou a saúde para a Rita no Mac, ela também pode falar disso.",
                    "Your voice and the spoken answers go through ChatGPT, on your account, and count against your plan while the call is open. If you let Rita use your health data on the Mac, she can talk about it too."))
            Text(tr("Quem pensa é a equipe, no seu Mac: ele precisa estar ligado, com o HeyChomp aberto. As permissões continuam na tela, nunca por voz.",
                    "The team does the thinking, on your Mac: it must be on, with HeyChomp open. Permissions stay on screen, never by voice.")).foregroundStyle(Palette.muted)
            Spacer()
            Button(tr("Ligar", "Call")) { understood = true }.buttonStyle(.chompPrimary)
            Button(tr("Falar sem ligação", "Talk without a call")) { router.dictates = true }.buttonStyle(.chompSecondary)
            Button(tr("Agora não", "Not now")) { dismiss() }.font(.subheadline).foregroundStyle(Palette.muted).frame(minHeight: 44)
        }
        .font(.callout).multilineTextAlignment(.center)
    }

    private func control(_ symbol: String, _ label: String, _ fill: Color, _ ink: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.title2).foregroundStyle(ink).frame(width: 66, height: 66).background(Circle().fill(fill))
                Text(label).font(.footnote).foregroundStyle(Palette.muted)
            }
        }
        .buttonStyle(.hapticPlain)
    }
}

/// A página que carrega o som. Precisa estar na tela para o iOS manter o microfone.
private struct CallPage: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView { view.isUserInteractionEnabled = false; return view }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
