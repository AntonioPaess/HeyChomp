import Foundation

/// Quem está em cena no widget e o que faz. Sai sempre do estado real: ninguém finge trabalhar.
struct IslandScene: Equatable {
    enum Act: Equatable { case resting, sleeping, working, researching, asking, celebrating, stopped, focusing, paused }
    let persona: LocalChatPersona
    let act: Act
    var workID: String? = nil
    var gesture: WorkGesture? = nil

    var animation: CompanionAnimation {
        switch act {
        case .resting, .paused: .idle
        case .sleeping: .sleeping
        case .working: gesture?.animation(persona) ?? .working
        case .focusing: .working
        case .researching: .searching
        case .asking: .approval
        case .celebrating: .completed
        case .stopped: .failure
        }
    }
}

extension IslandSnapshot {
    /// Uma pessoa por vez: quem precisa do usuário, depois quem trabalha, depois o foco. Sem nada, o companheiro.
    func scene(companion: LocalChatPersona = .sig, quiet: Bool = false, timerRunning: Bool = true) -> IslandScene {
        if let approval = approvals.first { return IslandScene(persona: approval.persona, act: .asking) }
        if let work = works.first { return IslandScene(persona: work.persona, act: work.researching ? .researching : .working, workID: work.id, gesture: work.gesture) }
        if timer { return IslandScene(persona: .rita, act: timerRunning ? .focusing : .paused) }
        return IslandScene(persona: companion, act: quiet ? .sleeping : .resting)
    }
    /// O que continua em lista embaixo do palco.
    var supporting: [IslandWork] { approvals.isEmpty ? Array(works.dropFirst()) : works }
    var timerSupports: Bool { timer && !(approvals.isEmpty && works.isEmpty) }
}
