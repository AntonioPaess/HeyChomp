import Foundation
import WatchConnectivity

/// Conversa com o app do Watch: entrega o resumo e atende os pedidos do pulso.
final class WatchLink: NSObject, WCSessionDelegate, Sendable {
    private let handle: @Sendable (WatchCommand) async -> WatchReply

    init(handle: @escaping @Sendable (WatchCommand) async -> WatchReply) {
        self.handle = handle
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    static var isPaired: Bool { WCSession.isSupported() && WCSession.default.activationState == .activated && WCSession.default.isPaired }
    static var isInstalled: Bool { isPaired && WCSession.default.isWatchAppInstalled }

    func push(_ snapshot: TeamSnapshot) {
        guard Self.isInstalled, let data = try? JSONEncoder().encode(snapshot) else { return }
        try? WCSession.default.updateApplicationContext(["snapshot": data])
    }

    func session(_ session: WCSession, didReceiveMessageData messageData: Data, replyHandler: @escaping (Data) -> Void) {
        nonisolated(unsafe) let reply = replyHandler
        guard let command = try? JSONDecoder().decode(WatchCommand.self, from: messageData) else {
            reply(Self.encode(WatchReply(failure: tr("Atualize o HeyChomp no iPhone e no Watch.", "Update HeyChomp on your iPhone and Watch."))))
            return
        }
        Task { reply(Self.encode(await handle(command))) }
    }

    private static func encode(_ value: WatchReply) -> Data { (try? JSONEncoder().encode(value)) ?? Data() }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        Task { _ = await handle(.refresh) }
    }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    func sessionWatchStateDidChange(_ session: WCSession) { Task { _ = await handle(.refresh) } }
}
