import AVFoundation
import Observation
import Speech

/// Fala em texto. Só ouve entre `start` e `stop`, e usa o reconhecimento do aparelho quando ele existe.
@MainActor
@Observable
final class SpeechInput {
    enum Phase: Equatable { case idle, listening, failed(String) }

    private(set) var phase = Phase.idle
    private(set) var transcript = ""
    /// Volume de 0 a 1, para a onda.
    private(set) var level: Double = 0
    private(set) var startedAt: Date?

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var preparing: UUID?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?

    static var isAllowed: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized && AVAudioApplication.shared.recordPermission == .granted
    }

    static var wasDenied: Bool {
        [.denied, .restricted].contains(SFSpeechRecognizer.authorizationStatus()) || AVAudioApplication.shared.recordPermission == .denied
    }

    static func requestAccess() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { @Sendable in continuation.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    func start() async {
        guard phase != .listening else { return }
        let run = UUID()
        preparing = run
        let allowed = await Self.requestAccess()
        // A tela fechou, ou outro pedido começou, enquanto o sistema perguntava.
        guard preparing == run, !Task.isCancelled else { return }
        preparing = nil
        guard allowed else {
            phase = .failed(tr("Sem permissão para ouvir. Libere Microfone e Reconhecimento de Fala em Ajustes do iPhone, HeyChomp.", "No permission to listen. Allow Microphone and Speech Recognition in iPhone Settings, HeyChomp."))
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: AppLanguage.speech)), recognizer.isAvailable else {
            phase = .failed(tr("O reconhecimento de fala em português não está disponível agora.", "Speech recognition in English isn't available right now."))
            return
        }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
            request.addsPunctuation = true
            self.request = request
            transcript = ""; level = 0
            let input = engine.inputNode, format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0 else { throw CocoaError(.featureUnsupported) }
            Self.tap(input, format: format, request: request) { [weak self] value in Task { @MainActor in self?.level = value } }
            engine.prepare()
            try engine.start()
            startedAt = .now
            phase = .listening
            task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
                let text = result?.bestTranscription.formattedString, failed = error != nil
                Task { @MainActor in
                    guard let self, self.phase == .listening else { return }
                    if let text { self.transcript = text }
                    if failed, self.transcript.isEmpty { self.finish(); self.phase = .failed(tr("Não ouvi nada. Tente de novo.", "I didn't hear anything. Try again.")) }
                }
            }
        } catch {
            finish()
            phase = .failed(tr("Não consegui abrir o microfone.", "I couldn't open the microphone."))
        }
    }

    /// Para de ouvir e devolve o que foi dito.
    @discardableResult
    func stop() -> String {
        preparing = nil
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        finish()
        phase = .idle
        return text
    }

    private func finish() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        request?.endAudio(); request = nil
        task?.cancel(); task = nil
        level = 0; startedAt = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Roda na fila de áudio, fora do ator principal.
    private nonisolated static func tap(_ input: AVAudioInputNode, format: AVAudioFormat, request: SFSpeechAudioBufferRecognitionRequest, level: @escaping @Sendable (Double) -> Void) {
        nonisolated(unsafe) let request = request
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { @Sendable buffer, _ in
            request.append(buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var sum: Float = 0
            for index in 0..<Int(buffer.frameLength) { sum += samples[index] * samples[index] }
            level(min(1, Double((sum / Float(buffer.frameLength)).squareRoot()) * 8))
        }
    }
}

/// Lê a resposta em voz alta, só quando o pedido veio pela voz.
@MainActor
final class SpeechOutput {
    private let synthesizer = AVSpeechSynthesizer()

    func say(_ text: String) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        let speech = AVSpeechUtterance(string: text)
        speech.voice = AVSpeechSynthesisVoice(language: AppLanguage.speech)
        synthesizer.speak(speech)
    }

    func stop() { synthesizer.stopSpeaking(at: .immediate) }
}
