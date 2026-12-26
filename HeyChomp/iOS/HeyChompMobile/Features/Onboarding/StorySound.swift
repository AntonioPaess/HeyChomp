import AVFoundation

/// A trilha do buraco negro usa a mesma mesa de som da aula do Mac, com a equipe do iPhone.
typealias LocalChatPersona = Agent

/// O som da história: falas, gritos e efeitos numa gravação só, feita no aparelho. Nada toca aqui.
@MainActor
enum StorySound {
    private static var made: [String: Task<Data?, Never>] = [:]

    /// Adianta a gravação, para a história começar na hora.
    static func prepare(calm: Bool) { _ = task(calm: calm) }

    static func track(calm: Bool) async -> Data? { await task(calm: calm).value }

    private static func task(calm: Bool) -> Task<Data?, Never> {
        let key = AppLanguage.speech + (calm ? "-calma" : "")
        if let task = made[key] { return task }
        let task = Task { () -> Data? in
            let cues = cues(calm: calm), take = await record(calm: calm)
            return await Task.detached(priority: .userInitiated) { LessonSoundtrack.wav(LessonSoundtrack.render(cues, take)) }.value
        }
        made[key] = task
        return task
    }

    /// Os mesmos segundos do desenho.
    static func cues(calm: Bool) -> LessonCues {
        let shown = calm ? 3 : BlackHoleStory.lines.count
        var cues = LessonCues(length: calm ? BlackHoleStory.starts[3] : BlackHoleStory.starts[7], lines: BlackHoleStory.lines.prefix(shown).enumerated().map { index, line in
            LessonCues.Cue(at: BlackHoleStory.speaks(index), who: line.who, side: side(line.who))
        })
        guard !calm else { return cues }
        cues.escapes = BlackHoleStory.starts[3] + 2.4; cues.sucks = BlackHoleStory.sucks; cues.returns = BlackHoleStory.back
        cues.flights = BlackHoleStory.falls.map { LessonCues.Cue(at: BlackHoleStory.sucks + $0.leaves, who: $0.who, side: side($0.who)) }
        cues.landings = zip(BlackHoleStory.crew + [.chomp], BlackHoleStory.landings).map { LessonCues.Cue(at: BlackHoleStory.back + 1.3 + $1, who: $0, side: side($0)) }
        return cues
    }

    private static func side(_ who: Agent) -> Double { BlackHoleStory.crew.firstIndex(of: who).map { -0.76 + 0.38 * Double($0) } ?? 0 }

    static func record(calm: Bool) async -> LessonTake {
        var take = LessonTake(lines: [])
        for (index, line) in BlackHoleStory.lines.prefix(calm ? 3 : BlackHoleStory.lines.count).enumerated() {
            take.lines.append(await clip(line.text, who: line.who, fits: BlackHoleStory.room(index)))
        }
        if !calm { for fall in BlackHoleStory.falls { take.shouts[fall.who] = await clip(fall.shout, who: fall.who, fits: 3, rate: 0.72) } }
        return take
    }

    /// Uma fala que não cabe no tempo dela sai um pouco mais rápida, em vez de atropelar a seguinte.
    private static func clip(_ text: String, who: Agent, fits: Double, rate: Float = 1) async -> [Float] {
        let first = await speak(text, who: who, rate: rate), lasts = Double(first.count) / LessonTake.rate
        guard lasts > fits else { return first }
        let again = await speak(text, who: who, rate: rate * Float(min(1.35, lasts / fits * 1.05)))
        return again.isEmpty ? first : again
    }

    private static func speak(_ text: String, who: Agent, rate: Float) async -> [Float] {
        let words = AVSpeechUtterance(string: text), synthesizer = AVSpeechSynthesizer()
        // Só escreve em memória: não pode tomar o som do app enquanto a pessoa fala.
        synthesizer.usesApplicationAudioSession = false
        words.voice = SpeechOutput.voice
        words.rate = min(AVSpeechUtteranceMaximumSpeechRate, AVSpeechUtteranceDefaultSpeechRate * rate)
        // Uma voz só para todos: o tom separa quem fala.
        words.pitchMultiplier = switch who { case .chomp: 0.95; case .rita: 1.3; case .ada: 1.2; case .gantt: 0.78; case .elinor: 1.1; case .toni: 1.05 }
        let (stream, pieces) = AsyncStream<Piece>.makeStream()
        synthesizer.write(words) { @Sendable buffer in
            guard let piece = Piece(buffer) else { pieces.finish(); return }
            pieces.yield(piece)
        }
        let deadline = Task { try? await Task.sleep(for: .seconds(4)); pieces.finish() }
        defer { deadline.cancel() }
        var samples: [Float] = [], hz = LessonTake.rate
        for await piece in stream { samples += piece.samples; hz = piece.rate }
        withExtendedLifetime(synthesizer) {}
        return LessonTake.trimmed(LessonTake.resampled(samples, from: hz))
    }

    /// Um pedaço da voz do sistema, que vem em inteiro ou em decimal conforme a voz.
    private struct Piece: Sendable {
        let samples: [Float], rate: Double

        init?(_ buffer: AVAudioBuffer) {
            guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else { return nil }
            let count = Int(pcm.frameLength), step = pcm.stride
            if let data = pcm.floatChannelData?[0] { samples = (0..<count).map { data[$0 * step] } }
            else if let data = pcm.int16ChannelData?[0] { samples = (0..<count).map { Float(data[$0 * step]) / 32_768 } }
            else if let data = pcm.int32ChannelData?[0] { samples = (0..<count).map { Float(data[$0 * step]) / 2_147_483_648 } }
            else { return nil }
            rate = pcm.format.sampleRate
        }
    }
}

extension BlackHoleStory {
    /// Quando cada fala começa. A última espera a equipe cair.
    static func speaks(_ index: Int) -> Double { starts[index] + (index == 6 ? 1.7 : 0.3) }
    /// Quanto tempo ela tem até a próxima fala ou o primeiro grito.
    static func room(_ index: Int) -> Double { index == 5 ? 1.6 : index == 6 ? starts[7] - speaks(6) - 0.2 : starts[index + 1] - speaks(index) + 0.1 }
}
