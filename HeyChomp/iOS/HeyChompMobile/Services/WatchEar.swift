import AVFoundation
import Speech

/// Transcreve o que o Watch ouve. O watchOS não tem reconhecimento de fala para apps: o relógio manda
/// o som em partes e recebe o texto de volta. Nada é gravado em arquivo.
@MainActor
final class WatchEar {
    private var session: UUID?
    private var recognizer: SFSpeechRecognizer?
    /// Tudo o que já chegou desta fala: se o reconhecedor cair, outro recomeça daqui.
    private var sound: [AVAudioPCMBuffer] = []
    private var attempts = 0
    /// Muda a cada reconhecedor: o aviso atrasado de um que caiu não vale para o seguinte.
    private var attempt = UUID()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var text = ""
    private var isDone = false
    private var isClosing = false
    /// O reconhecedor caiu antes de a pessoa terminar.
    private var broke = false
    private var expiry: Task<Void, Never>?

    func hear(_ sound: WatchSound) async -> WatchReply {
        if session != sound.session {
            // A última parte de uma fala já encerrada não abre outra.
            guard sound.isFirst else { return WatchReply(failure: Self.lost) }
            if let problem = open(sound.session) { return WatchReply(failure: problem) }
        }
        if let buffer = Self.buffer(sound.audio) { self.sound.append(buffer); request?.append(buffer) }
        if broke, !retry() { close(); return WatchReply(failure: Self.unavailable) }
        expiry?.cancel()
        guard sound.isLast else {
            // O relógio sumiu no meio: não deixa a escuta aberta.
            expiry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(12))
                if !Task.isCancelled { self?.close() }
            }
            return WatchReply(text: text)
        }
        isClosing = true
        request?.endAudio()
        for _ in 0..<110 where session == sound.session {
            if broke, text.isEmpty, retry() { request?.endAudio() }
            if isDone { break }
            try? await Task.sleep(for: .milliseconds(75))
        }
        guard session == sound.session else { return WatchReply(failure: Self.lost) }
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        close()
        return WatchReply(text: said)
    }

    private static var lost: String { tr("A escuta parou no meio. Tente de novo.", "Listening stopped halfway. Try again.") }

    private static var unavailable: String { tr("O iPhone não consegue transcrever agora.", "Your iPhone can't transcribe right now.") }

    private func open(_ id: UUID) -> String? {
        close()
        session = id; attempts = 0; sound = []; isClosing = false
        let problem = listen()
        if problem != nil { close() }
        return problem
    }

    /// Recomeça com o som já recebido, até duas vezes.
    private func retry() -> Bool {
        guard attempts < 3, listen() == nil else { return false }
        for buffer in sound { request?.append(buffer) }
        return true
    }

    private func listen() -> String? {
        task?.cancel()
        attempts += 1
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            return tr("Libere Reconhecimento de Fala em Ajustes do iPhone, HeyChomp.", "Allow Speech Recognition in iPhone Settings, HeyChomp.")
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: AppLanguage.speech)), recognizer.isAvailable else {
            return Self.unavailable
        }
        self.recognizer = recognizer
        let run = UUID(); attempt = run
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        // Primeiro o do aparelho. Se ele não abrir, vale o da Apple pela internet, já dito no pedido de permissão.
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition && attempts == 1
        request.addsPunctuation = true
        self.request = request; text = ""; isDone = false; broke = false
        task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let heard = result?.bestTranscription.formattedString, failed = error != nil, ended = failed || result?.isFinal == true
            #if DEBUG
            if let error { print("REAL erro: \(error)") }
            #endif
            Task { @MainActor in
                guard let self, self.attempt == run else { return }
                if let heard, !heard.isEmpty { self.text = heard }
                if ended { self.isDone = true }
                if failed, self.text.isEmpty || !self.isClosing { self.broke = true }
            }
        }
        return nil
    }

    private func close() {
        expiry?.cancel(); expiry = nil
        task?.cancel(); task = nil
        request = nil; session = nil; recognizer = nil; sound = []; attempt = UUID()
    }

    /// PCM de 16 bits, mono, na taxa combinada, para o formato do reconhecedor.
    nonisolated static func buffer(_ audio: Data) -> AVAudioPCMBuffer? {
        let count = audio.count / 2
        guard count > 0, let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: WatchSound.rate, channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)), let out = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        audio.withUnsafeBytes { raw in
            for index in 0..<count { out[index] = Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: index * 2, as: Int16.self))) / 32_768 }
        }
        return buffer
    }
}
