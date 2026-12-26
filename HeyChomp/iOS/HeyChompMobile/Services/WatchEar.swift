import AVFoundation

/// Transcreve o que o Watch ouve. O watchOS não tem reconhecimento de fala para apps: o relógio manda
/// o som em partes e recebe o texto de volta. Nada é gravado em arquivo.
@MainActor
final class WatchEar {
    private var session: UUID?
    private var ear: SpeechText?
    private var expiry: Task<Void, Never>?

    func hear(_ sound: WatchSound) async -> WatchReply {
        if session != sound.session {
            // A última parte de uma fala já encerrada não abre outra.
            guard sound.isFirst else { return WatchReply(failure: Self.lost) }
            close()
            session = sound.session; ear = SpeechText()
            ear?.start()
        }
        guard let ear else { return WatchReply(failure: Self.lost) }
        if let buffer = Self.buffer(sound.audio) { ear.sound.append(buffer) }
        if ear.isOver, ear.problem != nil { close(); return WatchReply(failure: Self.unavailable) }
        expiry?.cancel()
        guard sound.isLast else {
            // O relógio sumiu no meio: não deixa a escuta aberta.
            expiry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(12))
                if !Task.isCancelled { self?.close() }
            }
            return WatchReply(text: ear.text)
        }
        let said = await ear.finish(within: .seconds(8))
        guard self.ear === ear else { return WatchReply(failure: Self.lost) }
        let failure = !said.isEmpty ? nil : ear.isInstalling ? SpeechInput.installing : ear.problem != nil ? Self.unavailable : nil
        close()
        return failure.map { WatchReply(failure: $0) } ?? WatchReply(text: said)
    }

    private static var lost: String { tr("A escuta parou no meio. Tente de novo.", "Listening stopped halfway. Try again.") }

    private static var unavailable: String { tr("O iPhone não consegue transcrever agora.", "Your iPhone can't transcribe right now.") }

    private func close() {
        expiry?.cancel(); expiry = nil
        ear?.cancel(); ear = nil; session = nil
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
