import CoreMotion

/// Pergunta ao chip de movimento do iPhone quando a pessoa andou por último. Funciona com a tela
/// bloqueada, quando o app Saúde não abre. Não segue ninguém: cada leitura é uma pergunta.
@MainActor
final class MotionService {
    private let manager = CMMotionActivityManager()

    static var isAsked: Bool { !CMMotionActivityManager.isActivityAvailable() || CMMotionActivityManager.authorizationStatus() != .notDetermined }

    /// Quando a última caminhada, corrida ou pedalada das últimas duas horas acabou; `now` se ainda dura.
    func lastMove(now: Date = .now, asks: Bool = false) async -> Date? {
        guard CMMotionActivityManager.isActivityAvailable(), asks || CMMotionActivityManager.authorizationStatus() == .authorized else { return nil }
        return await withCheckedContinuation { done in
            manager.queryActivityStarting(from: now.addingTimeInterval(-7200), to: now, to: .main) { @Sendable found, _ in
                done.resume(returning: Self.end(of: (found ?? []).map { ($0.startDate, ($0.walking || $0.running || $0.cycling) && $0.confidence != .low) }, now: now))
            }
        }
    }

    nonisolated static func end(of moves: [(start: Date, isMoving: Bool)], now: Date) -> Date? {
        guard let last = moves.lastIndex(where: \.isMoving) else { return nil }
        return last + 1 < moves.count ? moves[last + 1].start : now
    }
}
