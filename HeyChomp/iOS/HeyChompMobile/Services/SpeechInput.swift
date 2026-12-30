import AVFoundation
import CallKit
import Observation
import UIKit

/// Fala em texto. Só ouve entre `start` e `stop`; quem transcreve é o `SpeechText`, no aparelho.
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
    @ObservationIgnored private var reopened = 0
    @ObservationIgnored private var preparing: UUID?
    @ObservationIgnored private var ear: SpeechText?

    static var isAllowed: Bool { AVAudioApplication.shared.recordPermission == .granted }
    static var wasDenied: Bool { AVAudioApplication.shared.recordPermission == .denied }

    static func requestAccess() async -> Bool { await AVAudioApplication.requestRecordPermission() }

    func start() async {
        guard ![.opening, .listening, .closing].contains(phase) else { return }
        let run = UUID()
        preparing = run; phase = .opening
        let allowed = await Self.requestAccess()
        // A tela fechou, ou outro pedido começou, enquanto o sistema perguntava.
        guard preparing == run, !Task.isCancelled else { return }
        preparing = nil
        guard allowed else {
            phase = .failed(tr("Sem permissão para ouvir. Libere o Microfone em Ajustes do iPhone, HeyChomp.", "No permission to listen. Allow the Microphone in iPhone Settings, HeyChomp."))
            return
        }
        do {
            transcript = ""; level = 0; reopened = 0
            let ear = SpeechText { [weak self] in self?.transcript = $0 }
            self.ear = ear
            try openMicrophone(ear.sound)
            startedAt = .now
            phase = .listening
            ear.start()
            watchSilence(ear.sound)
        } catch {
            finish()
            phase = .failed(tr("Não consegui abrir o microfone.", "I couldn't open the microphone."))
        }
    }

    /// Só gravação, como no exemplo da Apple: pedir também o alto-falante troca a saída no meio da abertura
    /// e o motor fica ligado sem entregar som.
    private func openMicrophone(_ sound: HeardSound, category: AVAudioSession.Category = .record, mode: AVAudioSession.Mode = .measurement) throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(category, mode: mode, options: category == .record ? .duckOthers : [.duckOthers, .defaultToSpeaker])
        // O botão de mudo do sistema (chamada, AirPods) também zera o som do app.
        if AVAudioApplication.shared.isInputMuted { try? AVAudioApplication.shared.setInputMuted(false) }
        // Sem isto o iPhone cala a vibração enquanto o microfone está aberto.
        try? audio.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try audio.setActive(true, options: .notifyOthersOnDeactivation)
        let engine = AVAudioEngine(), input = engine.inputNode, format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
        Self.tap(input, format: format, sound: sound) { [weak self] value in Task { @MainActor in self?.level = value } }
        engine.prepare()
        try engine.start()
        self.engine = engine
    }

    /// O sistema às vezes troca a entrada e para o motor sem avisar o app. Reabre até duas vezes, cada uma de
    /// um jeito, e, se nada trouxer som, diz na hora em vez de deixar a pessoa falando sozinha.
    private func watchSilence(_ sound: HeardSound) {
        Task { [weak self] in
            for (category, mode) in [(AVAudioSession.Category.record, AVAudioSession.Mode.default), (.playAndRecord, .voiceChat)] {
                try? await Task.sleep(for: .milliseconds(700))
                guard let self, phase == .listening, ear?.sound === sound, sound.peak < Self.silence else { return }
                engine?.inputNode.removeTap(onBus: 0); engine?.stop(); engine = nil
                reopened += 1
                try? openMicrophone(sound, category: category, mode: mode)
            }
            try? await Task.sleep(for: .milliseconds(900))
            guard let self, phase == .listening, ear?.sound === sound, sound.peak < Self.silence else { return }
            let shared = Self.isShared
            keepNote(sound)
            stop()
            phase = .failed(Self.explain(peak: 0, problem: nil, isShared: shared))
        }
    }

    /// Um microfone aberto numa sala calada ainda passa disto; abaixo, não chegou som nenhum.
    private static let silence: Float = 0.0008

    /// A pessoa soltou: fecha o microfone e espera as últimas palavras, que chegam um pouco depois.
    func finishListening() async -> String {
        guard phase == .listening, let ear else { return stop() }
        let sound = ear.sound
        phase = .closing; level = 0; startedAt = nil
        keepNote(sound)
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        sound.end()
        let peak = sound.peak, shared = Self.isShared
        let said = await ear.finish()
        guard phase == .closing, self.ear === ear else { return "" }
        let problem = ear.problem, isInstalling = ear.isInstalling
        transcript = said
        stop()
        if said.isEmpty { phase = .failed(isInstalling && peak >= Self.silence ? Self.installing : Self.explain(peak: peak, problem: problem, isShared: shared)) }
        return said
    }

    static var installing: String { tr("O iPhone está baixando o português para entender a sua voz. Tente de novo em um minuto.", "Your iPhone is downloading English to understand your voice. Try again in a minute.") }

    private static var isShared: Bool { UIApplication.shared.connectedScenes.contains { ($0 as? UIWindowScene)?.screen.isCaptured == true } }

    /// Números das últimas tentativas, sem som nem palavras, para achar o defeito no aparelho.
    private func keepNote(_ sound: HeardSound) {
        let audio = AVAudioSession.sharedInstance(), inputs = audio.currentRoute.inputs.map { "\($0.portType.rawValue)/\($0.selectedDataSource?.dataSourceName ?? "-")" }.joined(separator: "+")
        let calls = CXCallObserver().calls.filter { !$0.hasEnded }.count
        let note = "\(Date.now.formatted(.iso8601)) pico \(sound.peak), pedaços \(sound.count), motor \(engine?.isRunning == true), reaberto \(reopened)x, tela compartilhada \(Self.isShared), mudo \(AVAudioApplication.shared.isInputMuted), chamadas \(calls), entrada \(inputs.isEmpty ? "nenhuma" : inputs), ganho \(audio.inputGain), \(Int(audio.sampleRate)) Hz, outro som \(audio.isOtherAudioPlaying), \(audio.category.rawValue) \(audio.mode.rawValue)"
        guard let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("fala.txt") else { return }
        let before = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").suffix(9).map(String.init)
        try? Data((before + [note]).joined(separator: "\n").utf8).write(to: file)
    }

    /// Medido no aparelho: com a tela espelhada no Mac, o microfone abre e só chega zero.
    static var sharedNotice: String {
        tr("A tela deste iPhone está sendo espelhada ou gravada, e assim o microfone costuma chegar mudo. No Mac, feche o Device Hub, o Espelhamento do iPhone ou a gravação do QuickTime.", "This iPhone's screen is being mirrored or recorded, and the microphone usually comes in silent then. On your Mac, close Device Hub, iPhone Mirroring or the QuickTime recording.")
    }

    /// Cada motivo tem um conserto diferente, então cada um tem a sua frase.
    static func explain(peak: Float, problem: String?, isShared: Bool = false) -> String {
        if peak < silence {
            return isShared ? sharedNotice
                : tr("O microfone abriu, mas não chegou som nenhum. Se outro app estiver ouvindo, feche-o e tente de novo.", "The microphone opened, but no sound at all came in. If another app is listening, close it and try again.")
        }
        if peak < 0.01 { return tr("Ouvi muito baixo. Chegue mais perto, segure e fale.", "That was too quiet. Get closer, hold and talk.") }
        if let problem { return tr("O reconhecimento de fala do iPhone falhou (\(problem)). Tente de novo.", "The iPhone's speech recognition failed (\(problem)). Try again.") }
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
        ear?.cancel(); ear = nil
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
