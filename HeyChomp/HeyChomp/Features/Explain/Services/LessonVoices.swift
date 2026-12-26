import AVFoundation

/// As falas de uma aula, já gravadas na memória: 24 kHz, um canal, sem silêncio nas pontas.
struct LessonTake: Sendable {
    static let rate = 24_000.0
    var lines: [[Float]]
    /// O grito de cada um ao ser sugado. Falta de grito não atrapalha a aula.
    var shouts: [LocalChatPersona: [Float]] = [:]
    var online = false
    var durations: [Double] { lines.map { Double($0.count) / Self.rate } }

    static func trimmed(_ samples: [Float]) -> [Float] {
        guard let first = samples.firstIndex(where: { abs($0) > 0.008 }), let last = samples.lastIndex(where: { abs($0) > 0.008 }) else { return [] }
        return Array(samples[max(0, first - 480)...min(samples.count - 1, last + 1200)])
    }
    static func resampled(_ samples: [Float], from rate: Double) -> [Float] {
        guard rate != Self.rate, rate > 0, samples.count > 1 else { return samples }
        let step = rate / Self.rate
        return (0..<Int(Double(samples.count - 1) / step)).map { i in
            let at = Double(i) * step, k = Int(at), f = Float(at - Double(k))
            return samples[k] * (1 - f) + samples[k + 1] * f
        }
    }
}

/// Grava as falas antes de a aula começar. Nada toca aqui.
@MainActor enum LessonVoices {
    nonisolated static let limit: Duration = .seconds(14)
    /// A voz online é a mesma que o app usa para falar; sem internet, entram as vozes do Mac.
    static func record(_ lesson: Lesson, english: Bool, voice: SigVoiceConfiguration, service: any NeuralSpeechProviding = EdgeNeuralSpeechService()) async -> LessonTake? {
        guard voice.enabled else { return nil }
        let language = english ? "en-US" : "pt-BR", rate = Int((voice.rate / AVSpeechUtteranceDefaultSpeechRate - 1) * 100)
        if voice.voiceIdentifier == SigVoiceCatalog.antonio {
            let lines = await online(lesson.lines, english, language, rate, service, all: true), all = lines.compactMap { $0 }
            // Meia aula com uma voz e meia com outra soa pior que tudo na voz do Mac.
            if all.count == lesson.lines.count {
                // Grito esticado: precisa durar o voo.
                let shouts = await online(lesson.shouts, english, language, -38, service, all: false)
                var take = LessonTake(lines: all, online: true)
                for (line, clip) in zip(lesson.shouts, shouts) { take.shouts[line.speaker] = clip }
                return take
            }
        }
        guard !Task.isCancelled else { return nil }
        var lines: [[Float]] = [], shouts: [LocalChatPersona: [Float]] = [:]
        for line in lesson.lines { lines.append(await system(line, english, language, voice)) }
        guard lines.contains(where: { !$0.isEmpty }) else { return nil }
        for line in lesson.shouts { shouts[line.speaker] = await system(line, english, language, voice, slower: 0.7) }
        return LessonTake(lines: lines, shouts: shouts)
    }

    private nonisolated static func online(_ lines: [LessonLine], _ english: Bool, _ language: String, _ rate: Int, _ service: any NeuralSpeechProviding, all: Bool) async -> [[Float]?] {
        // Sem falas, nada termina antes do prazo: sairia daqui só 14 segundos depois.
        guard !lines.isEmpty else { return [] }
        // Poucos pedidos por vez: muitos juntos fazem o serviço recusar alguns.
        return await withTaskGroup(of: (Int, [Float]?).self) { group in
            var waiting = Array(lines.enumerated())[...]
            func next() {
                guard let (i, line) = waiting.popFirst() else { return }
                group.addTask {
                    for attempt in 0..<3 {
                        if Task.isCancelled { break }
                        if attempt > 0 { try? await Task.sleep(for: .milliseconds(300 * attempt)) }
                        if let data = try? await service.audio(for: line.text(english), language: language, rate: rate, speaker: line.speaker),
                           let clip = decoded(data), !clip.isEmpty { return (i, clip) }
                    }
                    return (i, nil)
                }
            }
            var clips = [[Float]?](repeating: nil, count: lines.count)
            for _ in 0..<4 { next() }
            // Internet ruim não segura a aula: passou do prazo, ou faltou uma fala, entra a voz do Mac.
            group.addTask { try? await Task.sleep(for: limit); return (-1, nil) }
            var left = lines.count
            for await (i, clip) in group {
                guard i >= 0 else { break }
                clips[i] = clip; left -= 1
                if left == 0 || (all && clip == nil) { break }
                next()
            }
            group.cancelAll()
            return clips
        }
    }

    /// O leitor de áudio do sistema só abre arquivo: grava um temporário e apaga em seguida.
    nonisolated static func decoded(_ audio: Data) -> [Float]? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("heychomp-aula-\(UUID()).mp3")
        defer { try? FileManager.default.removeItem(at: url) }
        guard (try? audio.write(to: url)) != nil, let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil, let samples = buffer.floatChannelData else { return nil }
        let mono = Array(UnsafeBufferPointer(start: samples[0], count: Int(buffer.frameLength)))
        return LessonTake.trimmed(LessonTake.resampled(mono, from: file.processingFormat.sampleRate))
    }

    private static func system(_ line: LessonLine, _ english: Bool, _ language: String, _ settings: SigVoiceConfiguration, slower: Float = 1) async -> [Float] {
        guard let voice = SigVoiceCatalog.resolve(identifier: settings.voiceIdentifier, language: language) else { return [] }
        let utterance = AVSpeechUtterance(string: line.text(english)), synthesizer = AVSpeechSynthesizer()
        utterance.voice = voice; utterance.rate = settings.rate * slower
        // Uma voz só para todos: o tom separa quem fala.
        utterance.pitchMultiplier = switch line.speaker { case .sig: 0.95; case .rita: 1.3; case .ada: 1.2; case .gantt: 0.78; case .elinor: 1.1; case .toni: 1.05 }
        let (stream, continuation) = AsyncStream<SigVoicePCMChunk>.makeStream()
        synthesizer.write(utterance) { @Sendable buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer, let chunk = SigVoicePCMChunk(copying: pcm) else { continuation.finish(); return }
            continuation.yield(chunk)
        }
        let deadline = Task { try? await Task.sleep(for: .seconds(6)); continuation.finish() }
        defer { deadline.cancel() }
        var samples: [Float] = [], rate = LessonTake.rate
        for await chunk in stream {
            guard let buffer = chunk.makeBuffer() else { continue }
            rate = chunk.sampleRate
            let n = Int(buffer.frameLength)
            if let data = buffer.floatChannelData { samples += UnsafeBufferPointer(start: data[0], count: n) }
            else if let data = buffer.int16ChannelData { samples += UnsafeBufferPointer(start: data[0], count: n).map { Float($0) / 32768 } }
        }
        withExtendedLifetime(synthesizer) {}
        return LessonTake.trimmed(LessonTake.resampled(samples, from: rate))
    }
}
