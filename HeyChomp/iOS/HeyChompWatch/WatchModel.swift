import Observation
import SwiftUI
import WatchConnectivity
import WatchKit

/// Guarda o último resumo do iPhone e manda os pedidos do pulso para ele.
@MainActor
@Observable
final class WatchModel {
    struct Line: Identifiable, Equatable {
        let id = UUID()
        /// `nil`: a pessoa.
        var speaker: Agent?
        var text: String
        var isFailure = false
        /// Quem ajudou na resposta. Com a Rita, o texto pode citar saúde e não vai para a nuvem.
        var helper: Agent?
    }

    private(set) var snapshot: TeamSnapshot
    private(set) var hasSnapshot: Bool
    private(set) var isReachable = false
    private(set) var isBusy = false
    private(set) var chats: [Agent: [Line]] = [:]
    var problem: String?
    var path: [Agent] = []

    /// Muda quando a pessoa apaga tudo: uma resposta pedida antes disso não volta para a tela.
    @ObservationIgnored private var era = 0
    @ObservationIgnored private let file = JSONFile<TeamSnapshot>("resumo")
    @ObservationIgnored private var link: PhoneLink?

    init() {
        let saved = file.load()
        snapshot = saved ?? TeamSnapshot()
        hasSnapshot = saved != nil
        link = PhoneLink { [weak self] event in Task { @MainActor in self?.receive(event) } }
    }

    private func receive(_ event: PhoneLink.Event) {
        switch event {
        case .reachable(let value): isReachable = value; if value { Task { await send(.refresh, quietly: true) } }
        case .snapshot(let value): store(value)
        }
    }

    private func store(_ value: TeamSnapshot) {
        // O contexto do sistema pode chegar depois de uma resposta mais nova.
        guard value.updatedAt >= snapshot.updatedAt || value.updatedAt == .distantPast else { return }
        if let erased = value.erasedAt, erased != snapshot.erasedAt { chats = [:]; path = []; problem = nil; era += 1 }
        snapshot = value; hasSnapshot = value.updatedAt != .distantPast
        try? file.save(value)
    }

    @discardableResult
    func send(_ command: WatchCommand, quietly: Bool = false) async -> WatchReply? {
        if !quietly { isBusy = true }
        defer { if !quietly { isBusy = false } }
        guard let reply = await link?.send(command) else {
            if !quietly { problem = tr("Não alcancei o iPhone. Deixe-o por perto e tente de novo.", "I couldn't reach your iPhone. Keep it nearby and try again."); WKInterfaceDevice.current().play(.failure) }
            return nil
        }
        if let snapshot = reply.snapshot { store(snapshot) }
        if !quietly {
            problem = reply.failure
            WKInterfaceDevice.current().play(reply.failure == nil ? .success : .failure)
        }
        return reply
    }

    func ask(_ agent: Agent, _ raw: String) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isBusy else { return }
        chats[agent, default: []].append(Line(text: text))
        let earlier = Array((chats[agent] ?? []).dropLast())
        let reply: WatchReply?, asked = era
        // Sem o iPhone por perto, ou sem modelo nele, o Watch responde sozinho.
        if WatchBrain.isReady, !isReachable || !snapshot.canChat {
            isBusy = true
            reply = await WatchBrain.answer(text, as: agent, snapshot: snapshot, history: earlier)
            isBusy = false
            WKInterfaceDevice.current().play(reply?.failure == nil ? .success : .failure)
        } else { reply = await send(.ask(agent: agent, text: text)) }
        guard asked == era else { return }
        problem = nil
        if let answer = reply?.text { chats[agent, default: []].append(Line(speaker: reply?.speaker ?? agent, text: answer, helper: reply?.helper)) }
        else { chats[agent, default: []].append(Line(speaker: agent, text: reply?.failure ?? tr("Não alcancei o iPhone. Deixe-o por perto e tente de novo.", "I couldn't reach your iPhone. Keep it nearby and try again."), isFailure: true)) }
    }
}

/// `WCSession` fora do ator principal.
final class PhoneLink: NSObject, WCSessionDelegate, Sendable {
    enum Event: Sendable { case reachable(Bool), snapshot(TeamSnapshot) }

    private let onEvent: @Sendable (Event) -> Void

    init(onEvent: @escaping @Sendable (Event) -> Void) {
        self.onEvent = onEvent
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// `nil` quando o iPhone não respondeu.
    func send(_ command: WatchCommand) async -> WatchReply? {
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable, let data = try? JSONEncoder().encode(command) else { return nil }
        return await withCheckedContinuation { continuation in
            WCSession.default.sendMessageData(data, replyHandler: { @Sendable in continuation.resume(returning: try? JSONDecoder().decode(WatchReply.self, from: $0)) },
                                              errorHandler: { @Sendable _ in continuation.resume(returning: nil) })
        }
    }

    private func read(_ context: [String: Any]) {
        if let data = context["snapshot"] as? Data, let value = try? JSONDecoder().decode(TeamSnapshot.self, from: data) { onEvent(.snapshot(value)) }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        read(session.receivedApplicationContext)
        onEvent(.reachable(session.isReachable))
    }
    func sessionReachabilityDidChange(_ session: WCSession) { onEvent(.reachable(session.isReachable)) }
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) { read(applicationContext) }
}
