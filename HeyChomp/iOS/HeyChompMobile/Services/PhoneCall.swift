import Foundation
import UIKit

/// A chamada ao vivo do iPhone. O som vai direto entre este aparelho e o ChatGPT da pessoa; o Mac faz o aperto de
/// mão da ligação, pelo iCloud, e a equipe dele responde aos pedidos. O texto do que se fala vem da própria ligação
/// e fica só na tela.
@MainActor @Observable
final class PhoneCall {
    enum Stage: Equatable { case idle, calling, open, failed(String) }
    private(set) var stage = Stage.idle
    private(set) var kind: Conversation.Kind?
    private(set) var startedAt: Date?
    private(set) var muted = false
    private(set) var person = 0.0
    private(set) var voice = 0.0
    private(set) var caption = ""
    private(set) var captionIsPerson = false
    /// A equipe está vendo um pedido.
    private(set) var isWorking = false
    /// Quem está sendo ouvido, contado pelo Mac.
    private(set) var who: String?
    private(set) var sound: (any CallSound)?

    @ObservationIgnored private var id: String?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var lastSide: Bool?
    @ObservationIgnored private var lastVoice = Date.distantPast
    @ObservationIgnored private weak var desk: CloudDesk?

    static let understoodKey = "chamada.entendida"
    /// O Mac confere o iCloud a cada poucos segundos, e a voz ainda precisa conectar.
    static let patience: TimeInterval = 40

    var isOn: Bool { stage == .calling || stage == .open }
    var isSpeaking: Bool { Date.now.timeIntervalSince(lastVoice) < 0.6 }

    func start(_ kind: Conversation.Kind, talk: String, desk: CloudDesk, sound: any CallSound) async {
        guard !isOn, !Task.isCancelled else { return }
        end(); self.kind = kind; self.desk = desk; self.sound = sound; stage = .calling
        let id = UUID().uuidString
        self.id = id
        sound.onLevel = { [weak self] person, voice in
            guard let self, self.id == id else { return }
            self.heard(person, voice)
        }
        sound.onDrop = { [weak self] in
            self?.fail(tr("A conexão caiu.", "The connection dropped."), for: id)
        }
        if let live = sound as? LiveCallAudio {
            live.onWords = { [weak self] words, person in
                guard let self, self.id == id else { return }
                self.said(words, person: person)
            }
            live.onAsked = { [weak self] in
                guard let self, self.id == id else { return }
                self.isWorking = true
            }
        }
        // A página do som precisa estar na tela antes de abrir o microfone.
        try? await Task.sleep(for: .milliseconds(250))
        if Task.isCancelled {
            end(for: id)
            return
        }
        guard self.id == id else { return }
        do {
            let offer = try await sound.offer()
            if Task.isCancelled {
                if self.id == id { end() } else { sound.close() }
                return
            }
            guard self.id == id else {
                sound.close()
                return
            }
            desk.put(CloudCall(id: id, from: AppModel.device, talk: talk, offer: offer, english: AppLanguage.english))
        } catch is CancellationError {
            end(for: id)
            return
        } catch LiveCallAudio.Trouble.microphone {
            if Task.isCancelled { end(for: id); return }
            fail(tr("A chamada precisa do microfone. Ligue o HeyChomp em Ajustes, Privacidade, Microfone.", "The call needs the microphone. Turn HeyChomp on in Settings, Privacy, Microphone."), for: id)
            return
        } catch {
            if Task.isCancelled { end(for: id); return }
            fail(tr("A chamada não abriu. Tente de novo.", "The call didn't open. Try again."), for: id)
            return
        }
        guard !Task.isCancelled, self.id == id else {
            end(for: id)
            return
        }
        let since = Date.now
        loop = Task { [weak self] in
            var accepted = false
            while !Task.isCancelled, let self, self.id == id {
                await desk.round()
                guard !Task.isCancelled, self.id == id else { return }
                if let tone = desk.tones[id] {
                    if tone.who != nil || self.who != nil { self.who = tone.who }
                    if !accepted, let answer = tone.answer {
                        accepted = true
                        do {
                            try await sound.accept(answer)
                        } catch {
                            if Task.isCancelled || error is CancellationError {
                                self.end(for: id)
                            } else {
                                self.fail(tr("A chamada não conectou. Tente de novo.", "The call didn't connect. Try again."), for: id)
                            }
                            return
                        }
                        guard !Task.isCancelled, self.id == id else {
                            sound.close()
                            return
                        }
                    }
                    if tone.state == .open, self.stage == .calling, accepted { self.stage = .open; self.startedAt = .now }
                    if tone.state == .over {
                        if let problem = tone.problem { self.fail(problem, for: id) } else { self.end(for: id) }
                        return
                    }
                }
                if self.stage == .calling, Date.now.timeIntervalSince(since) > Self.patience {
                    self.fail(tr("O Mac não atendeu. Veja se ele está ligado, com internet e com o HeyChomp aberto.", "Your Mac didn't answer. Check that it's on, online and running HeyChomp."), for: id)
                    return
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func toggleMute() { muted.toggle(); sound?.mute(muted) }

    func end() { close(); stage = .idle }
    private func end(for callID: String) {
        guard id == callID else { return }
        end()
    }
    private func fail(_ reason: String) { close(); stage = .failed(reason) }
    private func fail(_ reason: String, for callID: String) {
        guard id == callID else { return }
        fail(reason)
    }
    private func close() {
        loop?.cancel(); loop = nil
        let currentSound = sound, currentID = id, currentDesk = desk
        sound = nil; id = nil; desk = nil
        startedAt = nil; muted = false; person = 0; voice = 0; caption = ""; captionIsPerson = false; isWorking = false; who = nil; lastSide = nil; lastVoice = .distantPast
        UIApplication.shared.isIdleTimerDisabled = false
        if let currentSound {
            currentSound.onLevel = nil
            currentSound.onDrop = nil
            if let live = currentSound as? LiveCallAudio {
                live.onWords = nil
                live.onAsked = nil
            }
            currentSound.close()
        }
        if let currentID, let currentDesk { currentDesk.dropCall(currentID); Task { await currentDesk.round() } }
    }

    func said(_ words: String, person: Bool) {
        guard isOn else { return }
        if lastSide != person { caption = ""; lastSide = person; captionIsPerson = person }
        caption += words
        if !person { lastVoice = .now; isWorking = false }
    }
    private func heard(_ person: Double, _ voice: Double) {
        self.person = person; self.voice = voice
        if voice > 0.03 { lastVoice = .now; isWorking = false }
    }
}

extension AppModel {
    /// O Mac atende ligações, e esta conversa existe lá. Bot em particular ainda não.
    func canCall(_ kind: Conversation.Kind) -> Bool {
        guard canUseMac(kind), cloud.offer?.calls == true else { return false }
        if case .bot = kind { return false }
        return true
    }
    func startCall(_ kind: Conversation.Kind) async {
        if !archive.conversations.contains(where: { $0.kind == kind }) { archive.conversations.append(Conversation(kind: kind, thread: Self.newThread(kind))) }
        guard let talk = talk(of: kind) else { return }
        #if DEBUG
        if ReviewMac.isOn { return await call.start(kind, talk: talk, desk: desk, sound: ReviewSound(call)) }
        #endif
        await call.start(kind, talk: talk, desk: desk, sound: LiveCallAudio())
    }
}
