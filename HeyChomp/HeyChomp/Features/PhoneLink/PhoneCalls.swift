import Combine
import Foundation

/// Atende no Mac a ligação que veio do iPhone. O Mac não ouve nem toca nada: o som vai direto entre o iPhone e o
/// ChatGPT. Aqui a equipe recebe os pedidos e devolve as respostas à voz, como numa chamada feita no Mac.
@MainActor final class PhoneCalls {
    /// O outro lado da linha é o iPhone: a oferta já veio com o pedido, e a resposta volta pelo iCloud.
    @MainActor final class Sound: CallSound {
        var onLevel: ((_ person: Double, _ voice: Double) -> Void)?
        var onDrop: (() -> Void)?
        private let given: String, answered: (String) -> Void
        init(_ offer: String, answered: @escaping (String) -> Void) { given = offer; self.answered = answered }
        func offer() async throws -> String { given }
        func accept(_ answer: String) async throws { answered(answer) }
        func mute(_ on: Bool) {}
        func close() { onLevel = nil; onDrop = nil }
    }

    private let chat: LocalChatViewModel, live: LiveCall
    /// Uma ligação esquecida no iCloud não toca depois.
    static let oldest: TimeInterval = 45
    private var current: String?, tone: CloudTone?, seen: Set<String> = []
    private var watching: Set<AnyCancellable> = []
    private weak var desk: CloudDesk?
    var isBusy: Bool { current != nil }

    init(chat: LocalChatViewModel, live: LiveCall = .shared) { self.chat = chat; self.live = live }

    func look(_ desk: CloudDesk, _ me: String) {
        self.desk = desk
        if let id = current {
            // O iPhone desligou, ou outro Mac atendeu antes.
            if desk.calls[id] == nil || desk.tones[id].map({ $0.mac != me }) == true { finish(hangingUp: true) }
        }
        for call in desk.calls.values.sorted(by: { $0.date < $1.date }) where call.id != current && !seen.contains(call.id) {
            if let tone = desk.tones[call.id] {
                // Sobrou de quando o app fechou.
                if tone.mac == me, tone.state != .over { seen.insert(call.id); put(CloudTone(mac: me, state: .over), call.id) }
                continue
            }
            seen.insert(call.id)
            guard Date.now.timeIntervalSince(call.date) < Self.oldest else { desk.dropCall(call.id); continue }
            take(call, me)
        }
        // O iPhone sumiu sem tirar a resposta.
        for (id, tone) in desk.tones where desk.calls[id] == nil && tone.mac == me && id != current { desk.dropCall(id) }
    }

    func stop() { finish(hangingUp: true) }

    private func take(_ call: CloudCall, _ me: String) {
        func refuse(_ pt: String, _ en: String) { put(CloudTone(mac: me, state: .over, problem: call.english ? en : pt), call.id) }
        guard !live.isOn, current == nil else { return refuse("O Mac já está em outra chamada. Desligue lá primeiro.", "Your Mac is already on a call. Hang up there first.") }
        let place = Self.place(call.talk)
        guard let place else { return refuse("Esta conversa não está no Mac.", "This conversation isn't on the Mac.") }
        current = call.id; tone = CloudTone(mac: me)
        put(tone!, call.id)
        let sound = Sound(call.offer) { [weak self] sdp in self?.change { $0.answer = sdp } }
        Task { [weak self] in
            guard let self, current == call.id else { return }
            switch place {
            case .chat(let persona, let id):
                guard await chat.keep(id, persona), current == call.id else { return end(call.english ? "There is no room for another chat on the Mac." : "Não cabe outra conversa no Mac.") }
                guard live.answer(call.id, sound, chat: chat, in: id, persona: persona, group: nil) else { return end(nil) }
            case .group(let id):
                guard live.answer(call.id, sound, chat: chat, in: nil, persona: .sig, group: id) else { return end(nil) }
            }
            watch(call.id)
        }
    }

    enum Place: Equatable { case chat(LocalChatPersona, String), group(String) }
    static func place(_ talk: String) -> Place? {
        if talk == CloudLine.team { return .group(ProjectBook.board) }
        let parts = talk.split(separator: "/", maxSplits: 2).map(String.init)
        if parts.count == 3, parts[0] == "agent", let persona = GroupWorker.persona(parts[1]) { return .chat(persona, parts[2]) }
        if parts.count == 2, parts[0] == "project" { return .group(parts[1]) }
        return nil
    }

    private func watch(_ id: String) {
        watching = []
        live.$stage.sink { [weak self] stage in Task { @MainActor [weak self] in
            guard let self, current == id else { return }
            switch stage {
            case .open: change { $0.state = .open }
            case .failed(let reason): end(reason)
            case .idle: end(nil)
            case .asking, .calling: break
            }
        } }.store(in: &watching)
        live.$persona.combineLatest(live.$speaker).sink { [weak self] persona, speaker in Task { @MainActor [weak self] in
            guard let self, current == id else { return }
            let who: String? = switch speaker { case .bot(let id): id; case .team(let person): TalkCloud.name(person.rawValue); case .you, nil: self.live.group == nil ? TalkCloud.name(persona.rawValue) : nil }
            change { $0.who = who }
        } }.store(in: &watching)
    }

    private func change(_ edit: (inout CloudTone) -> Void) {
        guard let id = current, var new = tone else { return }
        edit(&new)
        guard new != tone else { return }
        tone = new; put(new, id)
    }
    private func put(_ tone: CloudTone, _ id: String) { guard let desk else { return }; desk.put(tone, for: id); Task { await desk.round() } }
    private func end(_ problem: String?) { change { $0.state = .over; $0.problem = problem }; finish(hangingUp: true) }
    private func finish(hangingUp: Bool) {
        guard let id = current else { return }
        current = nil; tone = nil; watching = []
        if hangingUp, live.phone == id { live.hangUp() }
    }
}
