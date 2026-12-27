import Observation
import SwiftUI
import WatchKit

/// Uma fala no pulso: ouve enquanto a pessoa segura, o iPhone transcreve, e o texto é entregue no fim.
@MainActor
@Observable
final class WatchTalk {
    enum Phase: Equatable { case idle, listening, finishing }

    private(set) var phase = Phase.idle
    private(set) var text = ""
    private(set) var level = 0.0
    var hint: String?

    /// Uma fala sem fim gastaria a bateria à toa.
    private static let longest: Duration = .seconds(60)
    @ObservationIgnored private let microphone = WristMicrophone()
    @ObservationIgnored private var run: Task<Void, Never>?
    @ObservationIgnored private var session = UUID()
    @ObservationIgnored private var released = false

    func start(send: @escaping @MainActor (WatchCommand) async -> WatchReply?, done: @escaping @MainActor (String) -> Void) {
        guard phase == .idle else { return }
        hint = nil; text = ""
        if WristMicrophone.isUndecided {
            // O sistema pergunta por cima da tela e o dedo sai do botão: a fala começa no próximo toque.
            Task { hint = await WristMicrophone.requestAccess() ? tr("Pronto. Segure e fale.", "Ready. Hold and talk.") : Self.denied }
            return
        }
        guard WristMicrophone.isAllowed else { hint = Self.denied; return }
        do { try microphone.start() } catch {
            microphone.stop()
            hint = tr("Não consegui abrir o microfone.", "I couldn't open the microphone.")
            return
        }
        WKInterfaceDevice.current().play(.start)
        phase = .listening; released = false; session = UUID()
        let id = session
        run = Task {
            let end = ContinuousClock.now + Self.longest
            var isFirst = true
            // Uma parte por vez, na ordem: a próxima leva tudo o que foi dito enquanto a anterior ia e voltava.
            while !Task.isCancelled {
                if !released { try? await Task.sleep(for: .milliseconds(250)) }
                if ContinuousClock.now > end { release() }
                guard !Task.isCancelled else { return }
                level = microphone.level
                let audio = microphone.take(), isLast = released && !microphone.hasMore
                guard !audio.isEmpty || isLast else { continue }
                let reply = await send(.hear(WatchSound(session: id, audio: audio, isFirst: isFirst, isLast: isLast)))
                guard !Task.isCancelled, session == id else { return }
                isFirst = false
                if let problem = reply == nil ? tr("Não alcancei o iPhone. Toque em escrever para usar o ditado do relógio.", "I couldn't reach your iPhone. Tap write to use the watch's dictation.") : reply?.failure {
                    cancel(); hint = problem; WKInterfaceDevice.current().play(.failure)
                    return
                }
                if let heard = reply?.text, !heard.isEmpty { text = heard }
                if isLast { break }
            }
            guard !Task.isCancelled else { return }
            let said = text
            phase = .idle; text = ""; level = 0
            if said.isEmpty { hint = tr("Não ouvi nada. Segure e fale.", "I didn't hear anything. Hold and talk.") } else { done(said) }
        }
    }

    /// Soltou: manda o que falta e espera o texto final.
    func release() {
        guard phase == .listening else { return }
        microphone.stop()
        released = true; phase = .finishing; level = 0
        WKInterfaceDevice.current().play(.stop)
    }

    /// A tela fechou ou o pulso baixou: nada é enviado.
    func cancel() {
        guard phase != .idle else { return }
        run?.cancel(); run = nil; session = UUID()
        microphone.stop()
        phase = .idle; text = ""; level = 0
    }

    private static var denied: String { tr("Libere o Microfone em Ajustes do relógio, HeyChomp.", "Allow the Microphone in the watch's Settings, HeyChomp.") }

    #if DEBUG
    /// Só para ver a tela, sem abrir o microfone.
    func pretend() { phase = .listening; level = 0.6 }
    #endif
}

/// A bola: segure, fale e solte. Um toque curto também vale, e outro toque envia.
struct TalkBall: View {
    let agent: Agent
    let talk: WatchTalk
    @Environment(WatchModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressedAt: Date?
    /// O toque que encerra uma fala não começa outra ao soltar.
    @State private var isClosing = false

    private var isListening: Bool { talk.phase == .listening }
    private var isWaiting: Bool { talk.phase == .finishing || model.isAsking }

    @State private var waitingSince = Date.now

    var body: some View {
        VStack(spacing: 4) {
            if isWaiting { WorkPhraseText(step: talk.phase == .finishing ? tr("ouvindo o que você disse", "reading what you said") : tr("pensando", "thinking"), since: waitingSince).font(.caption2).onAppear { waitingSince = .now }.transition(.opacity) }
            controls
        }
    }

    private var controls: some View {
        ZStack {
            ball
            if talk.phase == .idle, !model.isBusy {
                TextFieldLink(prompt: Text(agent.askPrompt)) { Image(systemName: "pencil").font(.footnote).frame(width: 34, height: 34).background(Circle().fill(Palette.raised)) } onSubmit: { ask($0) }
                    .buttonStyle(.plain).accessibilityLabel(tr("Escrever", "Write"))
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 14).padding(.bottom, 8)
        // O que passa por baixo some antes de chegar à bola.
        .background { LinearGradient(stops: [.init(color: .black.opacity(0), location: 0), .init(color: .black, location: 0.4)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false) }
    }

    private var ball: some View {
        ZStack {
            Circle().fill(Palette.accent.opacity(0.25)).frame(width: 54, height: 54).scaleEffect(isListening ? 1.15 + talk.level * 0.6 : 1).opacity(isListening ? 1 : 0)
            Circle().fill(Palette.accent).frame(width: 54, height: 54)
            if isWaiting { ProgressView().tint(Palette.onAccent).frame(width: 24, height: 24) }
            else { Image(systemName: isListening ? "waveform" : "mic.fill").font(.title3).foregroundStyle(Palette.onAccent) }
        }
        .scaleEffect(isListening && !reduceMotion ? 1.12 : 1)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isListening)
        .animation(reduceMotion ? nil : .linear(duration: 0.25), value: talk.level)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { _ in press() }.onEnded { _ in lift() })
        .accessibilityElement(children: .ignore).accessibilityLabel(isListening ? tr("Enviar", "Send") : tr("Falar", "Talk")).accessibilityAddTraits(.isButton)
        .accessibilityAction { if isListening { talk.release() } else if !model.isBusy { begin() } }
    }

    private func press() {
        guard pressedAt == nil, !model.isBusy else { return }
        pressedAt = .now
        if talk.phase == .listening { isClosing = true; talk.release() } else { isClosing = false; begin() }
    }

    private func lift() {
        let held = pressedAt.map { Date.now.timeIntervalSince($0) } ?? 0
        pressedAt = nil
        // Um toque curto deixa ouvindo até o próximo.
        if !isClosing, held > 0.4 { talk.release() }
    }

    private func begin() {
        guard model.isReachable else { return dictate() }
        talk.start(send: { await model.send($0, quietly: true) }, done: ask)
    }

    /// Sem o iPhone por perto, quem transcreve é o ditado do próprio relógio.
    private func dictate() {
        guard let screen = WKApplication.shared().visibleInterfaceController else {
            talk.hint = tr("O iPhone está longe. Toque em escrever para usar o ditado do relógio.", "Your iPhone is away. Tap write to use the watch's dictation.")
            return
        }
        screen.presentTextInputController(withSuggestions: nil, allowedInputMode: .plain) { results in
            guard let text = results?.first as? String else { return }
            Task { @MainActor in ask(text) }
        }
    }

    private func ask(_ text: String) { Task { await model.ask(agent, text) } }
}
