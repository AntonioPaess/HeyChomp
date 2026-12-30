import AVFoundation
import CoreMedia
import Foundation
import Speech

/// Snapshot emitted by the continuous `SpeechAnalyzer` pipeline (`AsyncSequence`).
/// Combines finalized segments with live volatile transcripts for real-time text morphing.
struct SpeechTranscriptSnapshot: Sendable, Equatable {
    let finalizedText: String
    let volatileText: String
    let isFinal: Bool
    let speechDetected: Bool
    let timestamp: TimeInterval

    var combinedText: String {
        let trimmedFinal = finalizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedVolatile = volatileText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedFinal.isEmpty { return trimmedVolatile }
        if trimmedVolatile.isEmpty { return trimmedFinal }
        return trimmedFinal + " " + trimmedVolatile
    }
}

/// Pure state reducer that reconciles volatile and finalized transcriber segments
/// alongside native `SpeechDetector` (VAD) state.
struct SpeechTranscriptAccumulator: Sendable, Equatable {
    private(set) var finalizedSegments: [String] = []
    private(set) var volatileSegment: String = ""
    private(set) var speechDetected: Bool = false

    mutating func ingestTranscriberSegment(
        text: String,
        isVolatile: Bool,
        at timestamp: TimeInterval
    ) -> SpeechTranscriptSnapshot {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if isVolatile {
            volatileSegment = cleaned
            if !cleaned.isEmpty { speechDetected = true }
        } else {
            if !cleaned.isEmpty {
                finalizedSegments.append(cleaned)
            }
            volatileSegment = ""
        }
        return snapshot(isFinal: !isVolatile && !cleaned.isEmpty, at: timestamp)
    }

    mutating func ingestVAD(speechDetected: Bool, at timestamp: TimeInterval) -> SpeechTranscriptSnapshot {
        self.speechDetected = speechDetected
        return snapshot(isFinal: false, at: timestamp)
    }

    mutating func finalizePendingVolatile(at timestamp: TimeInterval) -> SpeechTranscriptSnapshot {
        if !volatileSegment.isEmpty {
            finalizedSegments.append(volatileSegment)
            volatileSegment = ""
        }
        speechDetected = false
        return snapshot(isFinal: true, at: timestamp)
    }

    mutating func reset() {
        finalizedSegments.removeAll()
        volatileSegment = ""
        speechDetected = false
    }

    func snapshot(isFinal: Bool, at timestamp: TimeInterval) -> SpeechTranscriptSnapshot {
        SpeechTranscriptSnapshot(
            finalizedText: finalizedSegments.joined(separator: " "),
            volatileText: volatileSegment,
            isFinal: isFinal,
            speechDetected: speechDetected,
            timestamp: timestamp
        )
    }
}

// Thread-safe audio buffer bridge feeding `AnalyzerInput` to `SpeechAnalyzer`.
@available(macOS 26.0, *)
final class SpeechAnalyzerAudioFeed: @unchecked Sendable {
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private let converter: AVAudioConverter?
    private let targetFormat: AVAudioFormat?
    private let lock = NSLock()
    private var isOpen = true
    private let onLevel: @Sendable (SpeechAudioLevel) -> Void

    init(
        continuation: AsyncStream<AnalyzerInput>.Continuation,
        inputFormat: AVAudioFormat,
        targetFormat: AVAudioFormat?,
        onLevel: @escaping @Sendable (SpeechAudioLevel) -> Void
    ) {
        self.continuation = continuation
        self.targetFormat = targetFormat
        if let targetFormat, inputFormat != targetFormat {
            self.converter = AVAudioConverter(from: inputFormat, to: targetFormat)
        } else {
            self.converter = nil
        }
        self.onLevel = onLevel
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        guard isOpen else {
            lock.unlock()
            return
        }
        let level = SpeechAudioLevel.measure(buffer, at: ProcessInfo.processInfo.systemUptime)
        if let converter, let targetFormat {
            let ratio = targetFormat.sampleRate / max(1, buffer.format.sampleRate)
            let capacity = AVAudioFrameCount(max(1, ceil(Double(buffer.frameLength) * ratio)))
            if let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) {
                var error: NSError?
                var provided = false
                converter.convert(to: converted, error: &error) { _, outStatus in
                    if provided {
                        outStatus.pointee = .noDataNow
                        return nil
                    }
                    provided = true
                    outStatus.pointee = .haveData
                    return buffer
                }
                if error == nil, converted.frameLength > 0 {
                    continuation.yield(AnalyzerInput(buffer: converted))
                }
            }
        } else {
            continuation.yield(AnalyzerInput(buffer: buffer))
        }
        lock.unlock()
        if let level { onLevel(level) }
    }

    func finish() {
        lock.lock()
        defer { lock.unlock() }
        guard isOpen else { return }
        isOpen = false
        continuation.finish()
    }
}

/// O texto que aparece enquanto a pessoa fala. É um analisador à parte de propósito: medido em português, o
/// resultado rápido erra mais, e no mesmo analisador ele piora também o texto final.
@available(macOS 26.0, *)
@MainActor
final class LiveTranscript {
    let input: AsyncStream<AnalyzerInput>.Continuation
    var feed: SpeechAnalyzerAudioFeed?
    private(set) var text = ""
    private let stream: AsyncStream<AnalyzerInput>
    private let locale: Locale
    private let onText: @MainActor (String) -> Void
    private var words = SpeechTranscriptAccumulator()
    private var work: Task<Void, Never>?
    private var analyzer: SpeechAnalyzer?

    init(locale: Locale, onText: @escaping @MainActor (String) -> Void) {
        (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        self.locale = locale; self.onText = onText
    }

    /// Só usa o idioma que já está no Mac. Se algo falhar aqui, o ditado segue com o texto do fim.
    func start(in format: AVAudioFormat) {
        work = Task { [weak self, stream, locale] in
            guard let known = await SpeechTranscriber.supportedLocale(equivalentTo: locale),
                  await SpeechTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == known.identifier(.bcp47) }),
                  !Task.isCancelled else { return }
            let module = SpeechTranscriber(locale: known, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
            let analyzer = SpeechAnalyzer(modules: [module])
            self?.analyzer = analyzer
            do {
                try await analyzer.prepareToAnalyze(in: format)
                try await analyzer.start(inputSequence: stream)
                for try await result in module.results { self?.take(String(result.text.characters), isFinal: result.isFinal) }
            } catch {}
        }
    }

    private func take(_ piece: String, isFinal: Bool) {
        guard feed != nil else { return }
        text = words.ingestTranscriberSegment(text: piece, isVolatile: !isFinal, at: 0).combinedText
        if !text.isEmpty { onText(text) }
    }

    /// Fechou o som: daqui em diante vale o texto preciso.
    func finish() {
        feed?.finish(); feed = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
    }
    func cancel() { finish(); input.finish(); work?.cancel(); work = nil }
}

/// Native macOS 26+ continuous speech pipeline powered by `SpeechAnalyzer`,
/// `SpeechTranscriber` (long-form, on this Mac, with volatile real-time streaming).
@available(macOS 26.0, *)
@MainActor
final class SpeechAnalyzerPipeline: VoiceCapturing {
    private var engine: AVAudioEngine?
    private var engineObserver: NSObjectProtocol?
    private var feed: SpeechAnalyzerAudioFeed?
    private var analyzer: SpeechAnalyzer?
    private var transcriberTask: Task<Void, Never>?
    private var live: LiveTranscript?
    /// `SpeechAnalyzer` stops the process when it receives audio in any other format.
    private var targetFormat: AVAudioFormat?
    private var analyzerStartTask: Task<Void, Never>?
    private var hasTap = false
    private var generation = 0
    private var accumulator = SpeechTranscriptAccumulator()
    private var streamContinuation: AsyncStream<SpeechTranscriptSnapshot>.Continuation?
    private(set) var latestSnapshot = SpeechTranscriptSnapshot(
        finalizedText: "",
        volatileText: "",
        isFinal: false,
        speechDetected: false,
        timestamp: 0
    )

    /// Exposes a real-time `AsyncSequence` of volatile and finalized transcript snapshots.
    func makeTranscriptStream() -> AsyncStream<SpeechTranscriptSnapshot> {
        streamContinuation?.finish()
        return AsyncStream { [weak self] continuation in
            self?.streamContinuation = continuation
        }
    }

    private static func transcriber(_ locale: Locale) -> SpeechTranscriber {
        SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: [.volatileResults],
            attributeOptions: [.audioTimeRange]
        )
    }

    func prepareAccess() async throws {
        targetFormat = await SpeechAnalyzer.bestAvailableAudioFormat(
            compatibleWith: [Self.transcriber(Locale(identifier: "pt-BR"))])
        let speechStatus = SFSpeechRecognizer.authorizationStatus()
        if speechStatus == .notDetermined {
            guard try await SpeechAuthorizationBridge.request() == .authorized else {
                throw VoiceCaptureFailure.speechAccess
            }
        } else if speechStatus != .authorized {
            throw VoiceCaptureFailure.speechAccess
        }

        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        if micStatus == .notDetermined {
            guard try await MicrophoneAuthorizationBridge.request() else {
                throw VoiceCaptureFailure.microphoneAccess
            }
        } else if micStatus != .authorized {
            throw VoiceCaptureFailure.microphoneAccess
        }
    }

    func start(language: String, receive: @escaping @MainActor (VoiceCaptureEvent) -> Void) throws {
        cancel()
        let token = generation
        let requestedLocale = Locale(identifier: language)

        let engine = AVAudioEngine()
        self.engine = engine
        let input = engine.inputNode
        let hardware = input.inputFormat(forBus: 0)
        let naturalFormat = input.outputFormat(forBus: 0)
        guard hardware.sampleRate > 0, hardware.channelCount > 0,
              naturalFormat.sampleRate > 0, naturalFormat.channelCount > 0 else {
            cancel()
            throw VoiceCaptureFailure.inputUnavailable
        }

        guard let targetFormat else {
            cancel()
            throw VoiceCaptureFailure.unavailable
        }
        let transcriber = Self.transcriber(requestedLocale)
        let modules: [any SpeechModule] = [transcriber]
        let analyzer = SpeechAnalyzer(modules: modules)
        self.analyzer = analyzer
        self.accumulator.reset()

        let (inputStream, inputContinuation) = AsyncStream<AnalyzerInput>.makeStream()
        let live = LiveTranscript(locale: requestedLocale) { [weak self] text in
            guard self?.generation == token else { return }
            receive(.recognition(text: text, final: false))
        }
        self.live = live
        let liveFeed = SpeechAnalyzerAudioFeed(continuation: live.input, inputFormat: naturalFormat, targetFormat: targetFormat) { @Sendable _ in }
        live.feed = liveFeed
        live.start(in: targetFormat)
        let feed = SpeechAnalyzerAudioFeed(
            continuation: inputContinuation,
            inputFormat: naturalFormat,
            targetFormat: targetFormat
        ) { @Sendable [weak self] level in
            Task { @MainActor [weak self] in
                guard self?.generation == token else { return }
                receive(.level(level))
            }
        }
        self.feed = feed

        input.installTap(onBus: 0, bufferSize: 1024, format: naturalFormat) { @Sendable buffer, _ in
            feed.append(buffer)
            liveFeed.append(buffer)
        }
        hasTap = true

        engineObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard self?.generation == token else { return }
                receive(.inputChanged)
            }
        }

        do {
            engine.prepare()
            try engine.start()
        } catch {
            cancel()
            throw error
        }

        transcriberTask = Task { @MainActor [weak self] in
            do {
                for try await result in transcriber.results {
                    guard let self, self.generation == token, !Task.isCancelled else { return }
                    let rawText = String(result.text.characters)
                    let now = ProcessInfo.processInfo.systemUptime
                    let snapshot = self.accumulator.ingestTranscriberSegment(
                        text: rawText,
                        isVolatile: !result.isFinal,
                        at: now
                    )
                    self.latestSnapshot = snapshot
                    self.streamContinuation?.yield(snapshot)
                    let combined = snapshot.combinedText
                    // O preciso só fala no fim; enquanto isso a tela segue o texto ao vivo.
                    if !combined.isEmpty, live.text.isEmpty {
                        receive(.recognition(text: combined, final: false))
                    }
                }
                // The stream ends only after `finish()`: this is the complete transcript.
                guard let self, self.generation == token, !Task.isCancelled else { return }
                let precise = self.latestSnapshot.combinedText
                receive(.recognition(text: precise.isEmpty ? live.text : precise, final: true))
            } catch {
                guard let self, self.generation == token, !Task.isCancelled else { return }
                receive(.failure(error.localizedDescription))
            }
        }

        analyzerStartTask = Task { @MainActor [weak self] in
            do {
                let locale = await SpeechTranscriber.supportedLocale(equivalentTo: requestedLocale)
                guard let locale else { throw VoiceCaptureFailure.unavailable }
                let installed = await SpeechTranscriber.installedLocales
                if !installed.contains(where: { $0.identifier(.bcp47) == locale.identifier(.bcp47) }),
                   let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
                    try await request.downloadAndInstall()
                }
                try await analyzer.prepareToAnalyze(in: targetFormat)
                try await analyzer.start(inputSequence: inputStream)
            } catch {
                guard let self, self.generation == token, !Task.isCancelled else { return }
                receive(.failure(error.localizedDescription))
            }
        }
    }

    private func stopInput() {
        if let engineObserver {
            NotificationCenter.default.removeObserver(engineObserver)
        }
        engineObserver = nil
        engine?.stop()
        if hasTap {
            engine?.inputNode.removeTap(onBus: 0)
            hasTap = false
        }
    }

    func finish() {
        stopInput()
        feed?.finish()
        feed = nil
        live?.finish()
        let currentAnalyzer = analyzer
        let token = generation
        Task { @MainActor [weak self] in
            try? await currentAnalyzer?.finalizeAndFinishThroughEndOfInput()
            guard let self, self.generation == token else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let snapshot = self.accumulator.finalizePendingVolatile(at: now)
            self.latestSnapshot = snapshot
            self.streamContinuation?.yield(snapshot)
        }
    }

    func cancel() {
        generation += 1
        stopInput()
        feed?.finish()
        feed = nil
        live?.cancel(); live = nil
        transcriberTask?.cancel()
        transcriberTask = nil
        analyzerStartTask?.cancel()
        analyzerStartTask = nil
        let currentAnalyzer = analyzer
        analyzer = nil
        if let currentAnalyzer {
            Task { await currentAnalyzer.cancelAndFinishNow() }
        }
        accumulator.reset()
        streamContinuation?.finish()
        streamContinuation = nil
        engine = nil
    }
}
