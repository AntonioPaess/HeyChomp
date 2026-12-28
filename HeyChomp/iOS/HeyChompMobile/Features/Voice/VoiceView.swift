import SwiftUI

/// Falar com alguém da equipe. A fala vira texto no iPhone, a pessoa envia e ouve a resposta.
struct VoiceView: View {
    let kind: Conversation.Kind
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isSceneCaptured) private var isShared
    @State private var speech = SpeechInput()
    @State private var output = SpeechOutput()
    @State private var answer: String?
    @State private var levels = Array(repeating: 0.05, count: 15)

    private var isBusy: Bool { app.isBusy(kind) }

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            SpeakerFace(kind: kind, size: 170)
            Text(app.title(of: kind)).font(.title.weight(.light))
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(status(now: context.date)).font(.body).monospacedDigit().foregroundStyle(Palette.muted)
            }
            HStack(spacing: 7) {
                ForEach(levels.indices, id: \.self) { index in
                    Capsule().fill(Palette.accent).frame(width: 5, height: 6 + 44 * levels[index])
                }
            }
            .frame(height: 54).opacity(speech.phase == .listening ? 1 : 0.25).accessibilityHidden(true)
            ScrollView {
                Text(answer ?? (!speech.transcript.isEmpty ? "“\(speech.transcript)”" : speech.phase == .listening ? tr("Fale e toque em Enviar.", "Speak, then tap Send.") : " ")).font(.title3).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
            .frame(maxHeight: 170)
            if case .failed(let reason) = speech.phase { Text(reason).font(.subheadline).foregroundStyle(Palette.destructive).multilineTextAlignment(.center) }
            else if isShared, answer == nil, speech.transcript.isEmpty { Text(SpeechInput.sharedNotice).font(.subheadline).foregroundStyle(Palette.warning).multilineTextAlignment(.center) }
            Spacer()
            HStack(spacing: 34) {
                if speech.phase == .listening {
                    // Sempre ligado: em português o texto só chega depois que o som fecha, então esperar por ele travava o envio.
                    control("arrow.up", tr("Enviar", "Send"), Palette.accent, Palette.onAccent, action: send)
                } else {
                    control("mic", tr("Falar", "Talk"), Palette.raised, Palette.ink) { answer = nil; output.stop(); Task { await speech.start() } }.disabled(isBusy || speech.phase == .opening || speech.phase == .closing)
                }
                control("xmark", tr("Encerrar", "End"), Palette.destructive, Palette.page) { dismiss() }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .screen()
        .task { await speech.start() }
        .onChange(of: speech.phase) { _, phase in if phase == .listening { Haptics.press() } }
        .onChange(of: speech.level) { _, level in levels.removeFirst(); levels.append(level) }
        .onDisappear { speech.stop(); output.stop() }
    }

    private func status(now: Date) -> String {
        if speech.phase == .opening { return tr("Abrindo o microfone", "Opening the microphone") }
        if speech.phase == .closing { return tr("Entendendo", "Understanding") }
        if app.macWork[kind]?.permits.isEmpty == false { return tr("Precisa da sua permissão na conversa", "Needs your permission in the chat") }
        if isBusy { return app.macWork[kind] == nil ? tr("Pensando", "Thinking") : tr("Trabalhando no Mac", "Working on your Mac") }
        if let start = speech.startedAt { return tr("Ouvindo", "Listening") + " · \(Int(now.timeIntervalSince(start)) / 60):\(String(format: "%02d", max(0, Int(now.timeIntervalSince(start))) % 60))" }
        return answer == nil ? tr("Microfone fechado", "Microphone off") : tr("Resposta", "Reply")
    }

    private func send() {
        Haptics.tap()
        Task {
            let text = await speech.finishListening()
            guard !text.isEmpty else { return }
            let replies = await app.respond(to: text, in: kind)
            let spoken = replies.map(\.text).joined(separator: " ")
            guard !spoken.isEmpty else { return }
            answer = spoken + (replies.contains { $0.actions.contains { action in app.waiting.contains { $0.id == action.id } } } ? tr("\nAbra a conversa para permitir.", "\nOpen the chat to allow it.") : "")
            output.say(spoken)
        }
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
