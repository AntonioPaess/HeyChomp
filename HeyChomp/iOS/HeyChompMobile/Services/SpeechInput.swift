import AVFoundation
import Observation
import Speech

/// Fala em texto. Só ouve entre `start` e `stop`, e usa o reconhecimento do aparelho quando ele existe.
@MainActor
@Observable
final class SpeechInput {
    enum Phase: Equatable {
        case idle
        /// Abrindo o microfone: ainda não vale falar.
        case opening
        case listening
        /// A pessoa soltou; faltam as últimas palavras.
        case closing
        case failed(String)
    }

    private(set) var phase = Phase.idle
    private(set) var transcript = ""
    /// Volume de 0 a 1, para a onda.
    private(set) var level: Double = 0
    private(set) var startedAt: Date?

    /// Um por fala, criado só depois de abrir o som: o antigo guarda o formato de antes e pode ficar mudo.
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var problem: String?
    @ObservationIgnored private var preparing: UUID?
    @ObservationIgnored private var sound: HeardSound?
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    @ObservationIgnored private var attempt = UUID()
    @ObservationIgnored private var isOver = false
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
        guard ![.opening, .listening, .closing].contains(phase) else { return }
        let run = UUID()
        preparing = run; phase = .opening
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
            try audio.setCategory(.playAndRecord, mode: .default, options: [.duckOthers, .defaultToSpeaker])
            // Sem isto o iPhone cala a vibração enquanto o microfone está aberto.
            try? audio.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
            let sound = HeardSound(), engine = AVAudioEngine()
            self.sound = sound; self.engine = engine; problem = nil
            transcript = ""; level = 0
            let input = engine.inputNode, format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0 else { throw CocoaError(.featureUnsupported) }
            Self.tap(input, format: format, sound: sound) { [weak self] value in Task { @MainActor in self?.level = value } }
            engine.prepare()
            try engine.start()
            startedAt = .now
            phase = .listening
            self.recognizer = recognizer
            recognize(onDevice: recognizer.supportsOnDeviceRecognition)
        } catch {
            finish()
            phase = .failed(tr("Não consegui abrir o microfone.", "I couldn't open the microphone."))
        }
    }

    /// Primeiro o reconhecedor do aparelho. Se ele cair, vale o da Apple pela internet, já dito no
    /// pedido de permissão, com o som desde o começo.
    private func recognize(onDevice: Bool) {
        guard let recognizer else { return }
        let request = SFSpeechAudioBufferRecognitionRequest(), run = UUID()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = onDevice
        request.addsPunctuation = true
        attempt = run; isOver = false
        sound?.feed(request)
        task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let code = (error as NSError?).map { "\($0.domain) \($0.code)" }
            let text = result?.bestTranscription.formattedString, failed = error != nil, ended = failed || result?.isFinal == true
            Task { @MainActor in
                guard let self, self.attempt == run, self.phase == .listening || self.phase == .closing else { return }
                if let text, !text.isEmpty { self.transcript = text }
                if failed, self.transcript.isEmpty, onDevice { self.recognize(onDevice: false); return }
                if ended { self.isOver = true }
                if failed { self.problem = code }
            }
        }
    }

    /// A pessoa soltou: fecha o microfone e espera as últimas palavras, que chegam um pouco depois.
    func finishListening() async -> String {
        guard phase == .listening, let sound else { return stop() }
        phase = .closing; level = 0; startedAt = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        sound.end()
        let peak = sound.peak
        for _ in 0..<100 where !isOver && phase == .closing { try? await Task.sleep(for: .milliseconds(60)) }
        guard phase == .closing else { return "" }
        let said = stop()
        if said.isEmpty { phase = .failed(Self.explain(peak: peak, problem: problem)) }
        return said
    }

    /// Cada motivo tem um conserto diferente, então cada um tem a sua frase.
    static func explain(peak: Float, problem: String?) -> String {
        // Um microfone aberto numa sala calada ainda passa disto; abaixo, outro app está com ele.
        if peak < 0.0008 { return tr("O iPhone não me passou som nenhum. Encerre chamada ou compartilhamento de tela e tente de novo.", "The iPhone gave me no sound at all. End any call or screen sharing and try again.") }
        if peak < 0.01 { return tr("Ouvi muito baixo. Chegue mais perto, segure e fale.", "That was too quiet. Get closer, hold and talk.") }
        // 1110: o reconhecedor não achou fala no som.
        if let problem, !problem.hasSuffix(" 1110") { return tr("O reconhecimento de fala do iPhone falhou (\(problem)). Tente de novo.", "The iPhone's speech recognition failed (\(problem)). Try again.") }
        return tr("Ouvi, mas não entendi. Segure até vibrar e fale de novo.", "I heard you but didn't understand. Hold until it vibrates and say it again.")
    }

    /// Para de ouvir na hora e devolve o que foi dito até aqui.
    @discardableResult
    func stop() -> String {
        preparing = nil
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        finish()
        phase = .idle
        return text
    }

    private func finish() {
        // Sem isto, fechar uma tela que nunca ouviu cortaria o som de outra.
        let wasOpen = engine != nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop(); engine = nil
        sound?.end(); sound = nil
        task?.cancel(); task = nil; attempt = UUID()
        level = 0; startedAt = nil
        if wasOpen { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    /// Roda na fila de áudio, fora do ator principal.
    private nonisolated static func tap(_ input: AVAudioInputNode, format: AVAudioFormat, sound: HeardSound, level: @escaping @Sendable (Double) -> Void) {
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { @Sendable buffer, _ in
            sound.append(buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var sum: Float = 0
            for index in 0..<Int(buffer.frameLength) { sum += samples[index] * samples[index] }
            level(min(1, Double((sum / Float(buffer.frameLength)).squareRoot()) * 8))
        }
    }
}

/// O que o microfone ouviu nesta fala, na memória: se um reconhecedor cair, o outro recomeça do início.
private final class HeardSound: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var buffers: [AVAudioPCMBuffer] = []
    private var isClosed = false
    private var loudest: Float = 0

    var peak: Float { lock.withLock { loudest } }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard let copy = buffer.copy() as? AVAudioPCMBuffer else { return }
        var top: Float = 0
        if let samples = copy.floatChannelData?[0] { for index in 0..<Int(copy.frameLength) { top = max(top, abs(samples[index])) } }
        lock.withLock {
            loudest = max(loudest, top)
            // Dois minutos bastam para recomeçar.
            if buffers.count < 3000 { buffers.append(copy) }
            request?.append(copy)
        }
    }

    func feed(_ new: SFSpeechAudioBufferRecognitionRequest) {
        nonisolated(unsafe) let new = new
        lock.withLock {
            request = new
            for buffer in buffers { new.append(buffer) }
            if isClosed { new.endAudio() }
        }
    }

    func end() { lock.withLock { isClosed = true; request?.endAudio() } }
}

/// Lê a resposta em voz alta, só quando o pedido veio pela voz.
@MainActor
final class SpeechOutput {
    private let synthesizer = AVSpeechSynthesizer()

    /// A melhor voz que a pessoa tem instalada no idioma do app.
    static var voice: AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice.speechVoices().filter { $0.language == AppLanguage.speech && $0.quality != .default }.max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: AppLanguage.speech)
    }

    func say(_ text: String) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        let speech = AVSpeechUtterance(string: text)
        speech.voice = Self.voice
        synthesizer.speak(speech)
    }

    func stop() { synthesizer.stopSpeaking(at: .immediate) }
}
