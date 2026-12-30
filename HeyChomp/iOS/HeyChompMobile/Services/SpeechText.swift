import AVFoundation
import Speech
import UIKit

/// Som em texto, no próprio aparelho, com o SpeechAnalyzer. Serve à fala no iPhone e ao som que vem do Watch.
/// O som pode chegar antes de o modelo abrir: nada se perde, ele começa do início.
@MainActor
final class SpeechText {
    /// O SpeechTranscriber é o melhor; o de ditado cobre os aparelhos e idiomas em que ele não existe.
    private enum Kind: CaseIterable { case transcriber, dictation }
    enum Failure: Error { case unavailable }

    let sound = HeardSound()
    private(set) var problem: String?
    private(set) var isOver = false
    /// O modelo do idioma ainda está sendo baixado da Apple.
    private(set) var isInstalling = false
    private var parts: [String] = [], draft = ""
    /// O que aparece durante a fala. Medido em português: o texto preciso só chega quando o som fecha, e pedir
    /// resultado rápido no mesmo analisador piora também o final. Por isso são dois.
    private var liveParts: [String] = [], liveDraft = ""
    private var liveWork: Task<Void, Never>?
    private var liveAnalyzer: SpeechAnalyzer?
    private var work: Task<Void, Never>?
    private var analyzer: SpeechAnalyzer?
    private let onText: @MainActor (String) -> Void

    init(onText: @escaping @MainActor (String) -> Void = { _ in }) { self.onText = onText }

    var text: String {
        let precise = (parts + [draft]).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        let live = (liveParts + [liveDraft]).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        return isOver ? (precise.isEmpty ? live : precise) : live.count > precise.count ? live : precise
    }

    /// Baixa o modelo do idioma antes da primeira fala, para ela não esperar.
    static func prepare() async {
        for kind in Kind.allCases {
            guard let module = await module(kind) else { continue }
            if (try? await install(module.module)) != nil { return }
        }
    }

    func start() {
        guard work == nil else { return }
        work = Task { [weak self] in
            for kind in Kind.allCases {
                guard let self, !Task.isCancelled else { return }
                do { try await hear(with: kind); problem = nil; break }
                catch {
                    isInstalling = false
                    if problem == nil || !(error is Failure) { problem = error is Failure ? "sem modelo" : "\((error as NSError).domain) \((error as NSError).code)" }
                    if !text.isEmpty { break }
                }
            }
            self?.isOver = true
        }
    }

    /// Fecha o som e espera as últimas palavras.
    func finish(within limit: Duration = .seconds(7)) async -> String {
        sound.end()
        let end = ContinuousClock.now + limit
        while !isOver, ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(50)) }
        return text
    }

    func cancel() {
        work?.cancel(); sound.end()
        liveWork?.cancel()
        if let liveAnalyzer { Task { await liveAnalyzer.cancelAndFinishNow() } }
        liveAnalyzer = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
    }

    private func hear(with kind: Kind) async throws {
        guard let (module, results) = await Self.module(kind) else { throw Failure.unavailable }
        isInstalling = true
        try await Self.install(module)
        isInstalling = false
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else { throw Failure.unavailable }
        let analyzer = SpeechAnalyzer(modules: [module])
        self.analyzer = analyzer
        parts = []; draft = ""
        if kind == .transcriber { showLive() }
        let reading = Task { [weak self] in try await results { [weak self] words, isFinal in self?.take(words, isFinal) } }
        defer { reading.cancel() }
        try await analyzer.prepareToAnalyze(in: format)
        if let last = try await analyzer.analyzeSequence(sound.open(in: format)) { try await analyzer.finalizeAndFinish(through: last) }
        else { await analyzer.cancelAndFinishNow() }
        try await reading.value
    }

    private func showLive() {
        liveWork = Task { [weak self] in
            guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: AppLanguage.speech)) else { return }
            let module = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
            guard let self, let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]), !Task.isCancelled else { return }
            let analyzer = SpeechAnalyzer(modules: [module])
            liveAnalyzer = analyzer
            do {
                try await analyzer.prepareToAnalyze(in: format)
                try await analyzer.start(inputSequence: sound.open(in: format, live: true))
                for try await result in module.results {
                    guard !isOver else { return }
                    let words = String(result.text.characters)
                    if result.isFinal { liveParts.append(words); liveDraft = "" } else { liveDraft = words }
                    if !text.isEmpty { onText(text) }
                }
            } catch {}
        }
    }

    private func take(_ words: String, _ isFinal: Bool) {
        if isFinal { parts.append(words); draft = "" } else { draft = words }
        if !text.isEmpty { onText(text) }
    }

    private typealias Results = @MainActor (@escaping @MainActor (String, Bool) -> Void) async throws -> Void

    private static func module(_ kind: Kind) async -> (module: any SpeechModule, results: Results)? {
        let wanted = Locale(identifier: AppLanguage.speech)
        switch kind {
        case .transcriber:
            guard SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: wanted) else { return nil }
            // Sem `.fastResults`: medido em português, ele erra concordância e pontuação para ganhar um décimo de segundo.
            let module = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
            return (module, { take in for try await result in module.results { take(String(result.text.characters), result.isFinal) } })
        case .dictation:
            guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: wanted) else { return nil }
            let module = DictationTranscriber(locale: locale, contentHints: [.shortForm], transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults], attributeOptions: [])
            return (module, { take in for try await result in module.results { take(String(result.text.characters), result.isFinal) } })
        }
    }

    private static func install(_ module: any SpeechModule) async throws {
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) { try await request.downloadAndInstall() }
    }
}

#if DEBUG
extension SpeechText {
    static func review(_ name: String) async {
        try? await Task.sleep(for: .seconds(2))
        let shared = UIApplication.shared.connectedScenes.contains { ($0 as? UIWindowScene)?.screen.isCaptured == true }
        print("REAL tela compartilhada \(shared), mudo \(AVAudioApplication.shared.isInputMuted), microfone liberado \(SpeechInput.isAllowed), transcriber \(SpeechTranscriber.isAvailable)")
        guard let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first, let audio = try? Data(contentsOf: folder.appendingPathComponent(name)).dropFirst(44) else { print("REAL sem arquivo"); return }
        let clock = ContinuousClock.now
        await prepare()
        print("REAL preparo \(ContinuousClock.now - clock)")
        let ear = WatchEar(), id = UUID(), size = 8_000
        let starts = Array(stride(from: audio.startIndex, to: audio.endIndex, by: size))
        for (index, start) in starts.enumerated() {
            let released = ContinuousClock.now
            let reply = await ear.hear(WatchSound(session: id, audio: Data(audio[start..<min(start + size, audio.endIndex)]), isFirst: index == 0, isLast: index == starts.count - 1))
            print("REAL \(index) \(ContinuousClock.now - released): \(reply.text ?? "") \(reply.failure ?? "")")
            try? await Task.sleep(for: .milliseconds(250))
        }
        print("REAL fim")
    }
}
#endif

/// O som de uma fala, só na memória, convertido para o formato que o modelo pede: em outro, o sistema derruba o app.
final class HeardSound: @unchecked Sendable {
    private let lock = NSLock()
    private var buffers: [AVAudioPCMBuffer] = []
    /// Quem está ouvindo: o texto preciso e o que aparece ao vivo, cada um no seu formato.
    private final class Outlet {
        let output: AsyncStream<AnalyzerInput>.Continuation, format: AVAudioFormat
        var converter: AVAudioConverter?
        init(_ output: AsyncStream<AnalyzerInput>.Continuation, _ format: AVAudioFormat) { self.output = output; self.format = format }
    }
    private var outlets: [Bool: Outlet] = [:]
    private var isClosed = false
    private var loudest: Float = 0

    var peak: Float { lock.withLock { loudest } }
    var count: Int { lock.withLock { buffers.count } }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard let copy = buffer.copy() as? AVAudioPCMBuffer else { return }
        var top: Float = 0
        if let samples = copy.floatChannelData?[0] { for index in 0..<Int(copy.frameLength) { top = max(top, abs(samples[index])) } }
        lock.withLock {
            guard !isClosed else { return }
            loudest = max(loudest, top)
            // Uns dois minutos bastam para recomeçar.
            if buffers.count < 3000 { buffers.append(copy) }
            for outlet in outlets.values { send(copy, to: outlet) }
        }
    }

    /// Entrega tudo desde o começo e segue ao vivo até `end`.
    func open(in format: AVAudioFormat, live: Bool = false) -> AsyncStream<AnalyzerInput> {
        let (stream, output) = AsyncStream<AnalyzerInput>.makeStream()
        lock.withLock {
            outlets[live]?.output.finish()
            let outlet = Outlet(output, format)
            outlets[live] = outlet
            for buffer in buffers { send(buffer, to: outlet) }
            if isClosed { output.finish() }
        }
        return stream
    }

    func end() { lock.withLock { isClosed = true; for outlet in outlets.values { outlet.output.finish() } } }

    private func send(_ buffer: AVAudioPCMBuffer, to outlet: Outlet) {
        guard buffer.frameLength > 0 else { return }
        let output = outlet.output, format = outlet.format
        if buffer.format == format { output.yield(AnalyzerInput(buffer: buffer)); return }
        // Reabrir o microfone pode trocar a taxa no meio da fala.
        if outlet.converter?.inputFormat != buffer.format { outlet.converter = AVAudioConverter(from: buffer.format, to: format); outlet.converter?.primeMethod = .none }
        let room = AVAudioFrameCount((Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate).rounded(.up)) + 16
        guard let converter = outlet.converter, let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return }
        nonisolated(unsafe) var given = false
        nonisolated(unsafe) let source = buffer
        var problem: NSError?
        converter.convert(to: copy, error: &problem) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true; status.pointee = .haveData
            return source
        }
        if problem == nil, copy.frameLength > 0 { output.yield(AnalyzerInput(buffer: copy)) }
    }
}
