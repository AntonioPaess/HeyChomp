import AppKit
import Combine
import Foundation

/// A etapa em que a pessoa lê três frases. O microfone só abre depois do clique em "Começar"
/// e fecha ao fim de cada frase; o que fica guardado é o texto das correções.
@MainActor final class VoiceLesson: ObservableObject {
    enum Phase: Equatable { case intro, preparing, listening, passed, unclear, silent, blocked(String), done }

    @Published private(set) var phase = Phase.intro
    @Published private(set) var index = 0
    @Published private(set) var heard = ""
    @Published private(set) var phrases: [VoicePhrase] = []
    @Published private(set) var learned: [VoiceCorrection]
    private(set) var settings: URL?
    let meter = VoiceLevelMeter()
    var busy: () -> Bool = { false }

    /// `settle`: silêncio que encerra a frase; `wait`: quanto espera alguém começar a falar.
    struct Pace { var settle: Duration = .milliseconds(1400), wait: Duration = .seconds(10), drain: Duration = .seconds(3), between: Duration = .milliseconds(900) }
    private let pace: Pace
    private let defaults: UserDefaults
    private let makeCapture: @MainActor () -> any VoiceCapturing
    private let isCommon: (String, Bool) -> Bool
    private var capture: (any VoiceCapturing)?
    private var clock: Task<Void, Never>?
    private var run = 0
    private var fresh: [VoiceCorrection] = []
    private var en = false

    init(defaults: UserDefaults = .standard, pace: Pace = Pace(), isCommon: @escaping (String, Bool) -> Bool = VoiceLesson.inDictionary,
         makeCapture: @escaping @MainActor () -> any VoiceCapturing = { NativeVoiceCapture() }) {
        self.defaults = defaults; self.pace = pace; self.isCommon = isCommon; self.makeCapture = makeCapture
        learned = VoiceVocabulary.load(defaults)
    }

    var phrase: VoicePhrase? { phrases.indices.contains(index) ? phrases[index] : nil }
    var isRunning: Bool { phase == .preparing || phase == .listening || phase == .passed }

    func begin(name: String, en: Bool) {
        self.en = en; phrases = VoiceVocabulary.phrases(name: name, en: en); index = 0; fresh = []
        listen()
    }
    func retry() { listen() }
    func skipPhrase() { advance() }

    /// Sai da etapa ou interrompe: solta o microfone na hora e não guarda pela metade.
    func stop() {
        release()
        if phase != .done { phase = .intro; index = 0; heard = ""; fresh = [] }
    }
    func forget() { learned = []; VoiceVocabulary.save([], defaults); if phase == .done { phase = .intro; index = 0 } }

    private func release() { run += 1; clock?.cancel(); clock = nil; capture?.cancel(); capture = nil; meter.reset() }

    private func listen() {
        release(); heard = ""; settings = nil
        guard !busy() else { phase = .blocked("Finish the voice conversation before dictating."); return }
        phase = .preparing
        let token = run, capture = makeCapture()
        self.capture = capture
        Task {
            do {
                try await capture.prepareAccess()
                guard token == run else { return }
                try capture.start(language: en ? "en-US" : "pt-BR") { [weak self] in self?.receive($0, token: token) }
                phase = .listening
                after(pace.wait, token) { [weak self] in self?.release(); self?.phase = .silent }
            } catch {
                guard token == run else { return }
                release(); settings = (error as? VoiceCaptureFailure)?.permissionSettingsURL
                phase = .blocked(error.localizedDescription)
            }
        }
    }

    private func after(_ delay: Duration, _ token: Int, _ act: @escaping @MainActor () -> Void) {
        clock?.cancel()
        clock = Task { try? await Task.sleep(for: delay); if !Task.isCancelled, token == run { act() } }
    }

    private func receive(_ event: VoiceCaptureEvent, token: Int) {
        guard token == run, phase == .listening else { return }
        switch event {
        case .level(let level): meter.push(decibels: level.decibels, at: level.time)
        case .inputChanged: listen()
        case .failure(let message):
            if heard.isEmpty { release(); phase = message.isEmpty ? .silent : .unclear } else { judge() }
        case .recognition(let text, let final):
            let changed = text != heard && !text.isEmpty
            if changed { heard = text }
            if final { heard.isEmpty ? { release(); phase = .silent }() : judge() }
            else if changed { after(pace.settle, token) { [weak self] in self?.close(token) } }
        }
    }
    private func close(_ token: Int) {
        capture?.finish()
        after(pace.drain, token) { [weak self] in self?.judge() }
    }

    private func judge() {
        release()
        guard let phrase, phrase.accepts(heard) else { phase = .unclear; return }
        fresh += phrase.corrections(heard) { isCommon($0, en) }
        phase = .passed
        after(pace.between, run) { [weak self] in self?.advance() }
    }
    private func advance() {
        release()
        if index + 1 < phrases.count { index += 1; listen(); return }
        learned = fresh.reduce(into: []) { list, word in if !list.contains(where: { VoicePhrase.fold($0.heard) == VoicePhrase.fold(word.heard) }) { list.append(word) } }
        VoiceVocabulary.save(learned, defaults)
        phase = .done
    }

    /// Sem dicionário para o idioma, trata como palavra comum: o caminho que corrige menos.
    nonisolated static func inDictionary(_ word: String, _ en: Bool) -> Bool {
        MainActor.assumeIsolated {
            let checker = NSSpellChecker.shared, wanted = en ? "en" : "pt"
            guard let language = checker.availableLanguages.first(where: { $0 == wanted + "_BR" }) ?? checker.availableLanguages.first(where: { $0.hasPrefix(wanted) }) else { return true }
            return checker.checkSpelling(of: word.lowercased(), startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
        }
    }
}
