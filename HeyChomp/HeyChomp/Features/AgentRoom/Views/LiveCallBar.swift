import SwiftUI

/// O botão de ligar, ao lado do ditado.
struct LiveCallButton: View {
    @ObservedObject private var call = LiveCall.shared
    let name: String
    let en: Bool
    /// A chamada aberta é com quem está nesta tela. Com outro, o telefone continua o de ligar.
    let isHere: (LiveCall) -> Bool
    let press: (LiveCall) -> Void
    var body: some View {
        let on = isHere(call), title = on ? (en ? "Hang up" : "Desligar") : (en ? "Call \(name)" : "Ligar para \(name)")
        Button { press(call) } label: {
            Image(systemName: on ? "phone.down.fill" : "phone").font(.system(size: 13, weight: .semibold))
                .foregroundStyle(on ? CompanionStyle.negative : CompanionStyle.ink)
                .frame(width: 30, height: 30).background(CompanionStyle.edge.opacity(0.07), in: Circle()).contentShape(Circle())
        }.buttonStyle(PressScale()).help(title).accessibilityLabel(title)
    }
}

/// A chamada, no alto da janela, em qualquer página: quem fala, o que está acontecendo e como sair.
struct LiveCallBar: View {
    @ObservedObject var call = LiveCall.shared
    @ObservedObject private var projects = ProjectsViewModel.shared
    let en: Bool
    var animates = true

    var body: some View {
        Group {
            switch call.stage {
            case .idle: EmptyView()
            case .asking: consent
            case .failed(let reason): trouble(reason)
            case .calling, .open:
                LiveCallStrip(persona: call.persona, name: call.name, members: call.group.map { projects.members(of: $0) } ?? [], speaker: call.speaker, writer: call.group.flatMap { projects.writing[$0] },
                              onPhone: call.phone != nil, notice: call.notice, open: call.stage == .open, mood: call.mood, startedAt: call.startedAt, muted: call.muted,
                              meter: call.meter, caption: call.caption, captionIsPerson: call.captionIsPerson, en: en, animates: animates,
                              mute: { call.toggleMute() }, hangUp: { call.hangUp() })
            }
        }
        .frame(maxWidth: WorkspaceMetrics.chatWidth).frame(maxWidth: .infinity)
        .animation(animates ? InterfaceMotion.panel : nil, value: call.stage)
    }

    private var consent: some View {
        LiveCallConsent(persona: call.persona, group: call.group != nil, en: en, agree: { call.agree() }, cancel: { call.dismiss() })
    }
    private func trouble(_ reason: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "phone.down").foregroundStyle(CompanionStyle.negative)
            Text(verbatim: reason).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            Spacer(minLength: 12)
            Button(en ? "Close" : "Fechar") { call.dismiss() }.buttonStyle(CompanionButtonStyle(compact: true))
        }.padding(14).glassPanel(radius: 18)
    }
}

struct LiveCallConsent: View {
    let persona: LocalChatPersona
    var group = false
    let en: Bool
    let agree: () -> Void
    let cancel: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            CompanionCharacter(size: 44, avatar: persona.avatar, animates: false).frame(width: 60, height: 48)
            VStack(alignment: .leading, spacing: 8) {
                Text(en ? "Live call with the team" : "Chamada ao vivo com a equipe").font(.system(size: 15, weight: .semibold))
                Text(en ? "Your voice, and the answers read aloud, go through ChatGPT on your account and count against your plan while the call is open. If Rita may use your health data, she can talk about it in the call too."
                     : "Sua voz e as respostas em voz alta passam pelo ChatGPT, na sua conta, e gastam do seu plano enquanto a chamada estiver aberta. Se você liberou a saúde para a Rita, ela também pode falar disso na chamada.")
                Text(en ? "The team does the thinking and permissions are still decided on screen, never by voice. This is an experimental ChatGPT feature and may stop working."
                     : "Quem pensa é a equipe, e as permissões continuam na tela, nunca por voz. É um recurso experimental do ChatGPT e pode parar de funcionar.").foregroundStyle(CompanionStyle.muted)
                HStack(spacing: 8) {
                    Button(en ? "Call" : "Ligar", action: agree).buttonStyle(CompanionButtonStyle(primary: true, compact: true))
                    Button(en ? "Not now" : "Agora não", action: cancel).buttonStyle(CompanionButtonStyle(compact: true))
                }.padding(.top, 2)
            }.font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.padding(16).glassPanel(radius: 20)
    }
}

struct LiveCallStrip: View {
    let persona: LocalChatPersona
    let name: String
    var members: [ProjectsViewModel.Member] = []
    var speaker: GroupMessage.Author? = nil
    var writer: GroupMessage.Author? = nil
    /// O som está no iPhone: aqui não há microfone para desligar nem onda para mostrar.
    var onPhone = false
    var notice: String? = nil
    let open: Bool
    let mood: LiveCall.Mood
    let startedAt: Date?
    let muted: Bool
    let meter: LiveCallMeter
    let caption: String
    let captionIsPerson: Bool
    let en: Bool
    var animates = true
    let mute: () -> Void
    let hangUp: () -> Void

    private var status: String {
        if onPhone, open, mood == .listening { return en ? "On your iPhone" : "No seu iPhone" }
        guard open else { return en ? "Calling…" : "Chamando…" }
        return switch mood {
        case .permission: en ? "Waiting for your answer on screen" : "Esperando sua resposta na tela"
        case .working: en ? "Looking into it" : "Vendo isso"
        case .speaking: en ? "Speaking" : "Falando"
        case .listening: muted ? (en ? "Microphone off" : "Microfone desligado") : (en ? "Listening" : "Ouvindo")
        }
    }
    private var motion: CompanionAnimation {
        if !open { return .hello }
        return switch mood { case .permission: .question; case .working: .searching; case .speaking: .proud; case .listening: .listening }
    }

    var body: some View {
        VStack(spacing: 14) {
            if !members.isEmpty { room }
            line
        }
        .padding(.horizontal, 16).padding(.vertical, 12).glassPanel(radius: 22)
        .accessibilityElement(children: .contain)
    }
    /// Todos na chamada, lado a lado. Quem fala cresce e ganha o anel; quem pensa mostra os pontos.
    private var room: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(members) { member in
                    let speaks = speaker == member.author, works = writer == member.author
                    VStack(spacing: 7) {
                        Group {
                            switch member.author {
                            case .team(let person): AgentRingAvatar(persona: person, size: 58)
                            default: BotRingAvatar(look: member.look ?? BotLook(), size: 58, animates: animates && speaks)
                            }
                        }
                        .overlay { Circle().strokeBorder(CompanionStyle.accent, lineWidth: 3).padding(-5).opacity(speaks ? 1 : 0) }
                        .overlay(alignment: .bottomTrailing) {
                            if works, !speaks { Image(systemName: "ellipsis").font(.system(size: 10, weight: .bold)).foregroundStyle(CompanionStyle.accentOnFill).frame(width: 20, height: 20).background(CompanionStyle.accent, in: Circle()) }
                        }
                        .scaleEffect(speaks ? 1.06 : 1)
                        Text(verbatim: member.name).font(.system(size: 12, weight: speaks ? .semibold : .regular)).foregroundStyle(speaks ? CompanionStyle.ink : CompanionStyle.muted).lineLimit(1)
                    }
                    .frame(width: 84).padding(.top, 10)
                    .accessibilityElement(children: .ignore).accessibilityLabel(member.name).accessibilityValue(speaks ? (en ? "speaking" : "falando") : works ? (en ? "thinking" : "pensando") : "")
                }
            }.frame(maxWidth: .infinity).animation(animates ? InterfaceMotion.panel : nil, value: speaker)
        }.scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
    }
    private var line: some View {
        HStack(spacing: 14) {
            if members.isEmpty { CompanionCharacter(size: 44, avatar: persona.avatar, animates: animates, animation: animates ? motion : nil).frame(width: 60, height: 48) }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(verbatim: name).font(.system(size: 14, weight: .semibold))
                    Text(verbatim: status).foregroundStyle(CompanionStyle.muted)
                    if let startedAt { Text(startedAt, style: .timer).monospacedDigit().foregroundStyle(CompanionStyle.muted) }
                }.font(.system(size: 13)).lineLimit(1)
                Text(verbatim: notice ?? (caption.isEmpty ? " " : caption.trimmingCharacters(in: .whitespacesAndNewlines)))
                    .font(.system(size: 13)).foregroundStyle(notice != nil ? CompanionStyle.accent : captionIsPerson ? CompanionStyle.muted : CompanionStyle.ink)
                    .lineLimit(2).truncationMode(.head).frame(maxWidth: .infinity, alignment: .leading)
            }
            if !onPhone {
            CallWave(meter: meter, bright: mood == .speaking, still: !animates)
            button(muted ? "mic.slash.fill" : "mic.fill", muted ? (en ? "Turn the microphone on" : "Ligar o microfone") : (en ? "Mute" : "Desligar o microfone"), fill: CompanionStyle.edge.opacity(0.09), ink: CompanionStyle.ink, mute)
            }
            button("phone.down.fill", en ? "Hang up" : "Desligar", fill: CompanionStyle.negative, ink: CompanionStyle.background, hangUp)
        }
    }
    private func button(_ symbol: String, _ title: String, fill: Color, ink: Color, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(ink).frame(width: 38, height: 38).background(fill, in: Circle()).contentShape(Circle())
        }.buttonStyle(PressScale()).help(title).accessibilityLabel(title)
    }
}

/// O som de verdade de quem está falando, em sete traços.
struct CallWave: View {
    @ObservedObject var meter: LiveCallMeter
    let bright: Bool
    let still: Bool
    private static let shape: [Double] = [0.35, 0.6, 0.85, 1, 0.8, 0.55, 0.3]
    var body: some View {
        let level = bright ? meter.voice : meter.person
        HStack(spacing: 3) {
            ForEach(Self.shape.indices, id: \.self) { index in
                Capsule().fill(bright ? CompanionStyle.accent : CompanionStyle.muted).frame(width: 3, height: 4 + 24 * min(1, level * 1.4) * Self.shape[index])
            }
        }.frame(width: 40, height: 30).animation(still ? nil : .easeOut(duration: 0.1), value: level).accessibilityHidden(true)
    }
}
