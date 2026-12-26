import AVFoundation
import os

/// O microfone do relógio. Junta o som em 16 bits, mono, até alguém buscar.
final class WristMicrophone {
    private let engine = AVAudioEngine()
    private let store = SoundStore()

    static var isAllowed: Bool { AVAudioApplication.shared.recordPermission == .granted }
    static var isUndecided: Bool { AVAudioApplication.shared.recordPermission == .undetermined }
    static func requestAccess() async -> Bool { await AVAudioApplication.requestRecordPermission() }

    func start() throws {
        store.clear()
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .measurement)
        try audio.setActive(true)
        let input = engine.inputNode, format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
        Self.tap(input, format: format, store: store)
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func take() -> Data { store.take(WatchSound.maximumBytes) }
    var hasMore: Bool { store.hasMore }
    var level: Double { store.level }

    /// Roda na fila de áudio.
    private static func tap(_ input: AVAudioInputNode, format: AVAudioFormat, store: SoundStore) {
        let step = format.sampleRate / WatchSound.rate
        nonisolated(unsafe) var position = 0.0
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { @Sendable buffer, _ in
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            let count = Int(buffer.frameLength)
            var bytes = Data(capacity: Int(Double(count) / step) * 2 + 2), sum: Float = 0
            for index in 0..<count { sum += samples[index] * samples[index] }
            // Média de cada trecho: reduz a taxa sem o chiado de pular amostras.
            while position < Double(count) {
                let from = Int(position), to = min(count, max(from + 1, Int(position + step)))
                var value: Float = 0
                for index in from..<to { value += samples[index] }
                value = max(-1, min(1, value / Float(to - from)))
                withUnsafeBytes(of: Int16(value * 32_767).littleEndian) { bytes.append(contentsOf: $0) }
                position += step
            }
            position -= Double(count)
            store.add(bytes, level: min(1, Double((sum / Float(count)).squareRoot()) * 8))
        }
    }
}

private final class SoundStore: Sendable {
    private struct State { var audio = Data(); var level = 0.0 }
    private let lock = OSAllocatedUnfairLock(initialState: State())

    func clear() { lock.withLock { $0 = State() } }
    func add(_ data: Data, level: Double) { lock.withLock { $0.audio.append(data); $0.level = level } }
    func take(_ most: Int) -> Data {
        lock.withLock { state in
            let part = Data(state.audio.prefix(most))
            state.audio = Data(state.audio.dropFirst(part.count))
            return part
        }
    }
    var hasMore: Bool { lock.withLock { !$0.audio.isEmpty } }
    var level: Double { lock.withLock { $0.level } }
}
