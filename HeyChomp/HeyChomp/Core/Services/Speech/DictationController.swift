import Combine
import Foundation
import Speech

/// Ditado na caixa de texto: escreve no rascunho enquanto a pessoa fala e nunca envia sozinho.
/// Só ouve entre o toque no microfone e o toque seguinte.
@MainActor final class DictationController: ObservableObject {
    enum Phase: Equatable { case idle, preparing, listening, finishing }

    static let shared = DictationController()

    @Published private(set) var phase = Phase.idle
    /// Conversa que está recebendo o texto.
    @Published private(set) var owner: String?
    /// A conversa por voz também usa o microfone; o ditado não começa por cima dela.
    var voiceBusy: () -> Bool = { false }

    private let makeCapture: @MainActor () -> any VoiceCapturing
    private let finishLimit: Duration
    /// Os nomes aprendidos na etapa de voz, lidos no começo de cada ditado.
    private let vocabulary: () -> [VoiceCorrection]
    private var words: [VoiceCorrection] = []
    private var capture: (any VoiceCapturing)?
    private var run = 0
    private var base = ""
    private var written = ""
    private var read: () -> String = { "" }
    private var write: (String) -> Void = { _ in }
    private var fail: (String) -> Void = { _ in }

    init(finishLimit: Duration = .seconds(3), vocabulary: @escaping () -> [VoiceCorrection] = { VoiceVocabulary.load() }, makeCapture: @escaping @MainActor () -> any VoiceCapturing = DictationController.systemCapture) {
        self.finishLimit = finishLimit; self.vocabulary = vocabulary
        self.makeCapture = makeCapture
    }

    /// Transcrição longa no aparelho (macOS 26); nos anteriores, o reconhecimento de sempre.
    static func systemCapture() -> any VoiceCapturing {
        if #available(macOS 26.0, *), SpeechTranscriber.isAvailable { return NativeVoiceCapture(prefersSpeechAnalyzer: true) }
        return NativeVoiceCapture()
    }

    func isActive(_ id: String) -> Bool { owner == id && phase != .idle }

    func toggle(_ id: String, language: String, read: @escaping () -> String, write: @escaping (String) -> Void, fail: @escaping (String) -> Void) {
        if isActive(id) { finish(); return }
        cancel()
        guard !voiceBusy() else { fail("Finish the voice conversation before dictating."); return }
        run += 1
        let token = run, capture = makeCapture()
        self.capture = capture; self.read = read; self.write = write; self.fail = fail
        owner = id; phase = .preparing; words = vocabulary()
        Task {
            do {
                try await capture.prepareAccess()
                guard token == run else { return }
                base = read(); written = base
                try capture.start(language: language) { [weak self] event in self?.receive(event, token: token) }
                phase = .listening
            } catch {
                guard token == run else { return }
                stop(with: error.localizedDescription)
            }
        }
    }

    /// Para de ouvir e espera as últimas palavras.
    func finish() {
        guard phase == .listening else { cancel(); return }
        phase = .finishing
        capture?.finish()
        let token = run
        Task {
            try? await Task.sleep(for: finishLimit)
            if token == run { cancel() }
        }
    }

    /// Solta o microfone na hora. O que já foi escrito fica no rascunho.
    func cancel() {
        run += 1
        capture?.cancel(); capture = nil
        owner = nil; phase = .idle
        read = { "" }; write = { _ in }; fail = { _ in }
    }

    /// Outra parte do app vai ouvir: um microfone, um dono.
    func release() { if phase != .idle { cancel() } }

    private func receive(_ event: VoiceCaptureEvent, token: Int) {
        guard token == run else { return }
        switch event {
        case .level: break
        case .inputChanged: finish()
        case .failure(let message): stop(with: message)
        case .recognition(let text, let final):
            // Enviou, apagou ou editou no meio: vale o que a pessoa escreveu.
            guard read() == written else { cancel(); return }
            written = Self.join(base, VoiceVocabulary.fix(text, words))
            write(written)
            if final { cancel() }
        }
    }

    private func stop(with message: String) {
        let fail = fail
        cancel()
        fail(message)
    }

    static func join(_ base: String, _ spoken: String) -> String {
        let spoken = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, !spoken.isEmpty else { return base.isEmpty ? spoken : base }
        return base.last?.isWhitespace == true ? base + spoken : base + " " + spoken
    }
}
