import Foundation

/// O que o agente faz neste instante, lido dos avisos do motor. O gesto sai daqui: ninguém finge trabalhar.
enum WorkGesture: Equatable, Sendable {
    case thinking, researching, files, acting, drawing, asking, answering
    /// Um colega faz esta parte do pedido.
    case teammate(LocalChatPersona)

    /// O gesto de cada ferramenta. Ferramenta sem gesto próprio conta como ação.
    init(tool: String, agent: String?) {
        switch tool {
        case "ask_agent": self = agent.flatMap(LocalChatPersona.init(rawValue:)).map(Self.teammate) ?? .thinking
        case "specialist_context", "history_search", "history_read", "github_context", "github_read", "list_events", "app_info", "weather",
             "read_screen", "screen_controls": self = .researching
        case "read_file", "list_files", "read_project_file", "write_file", "edit_file", "open_file", "move_file", "make_folder", "delete_file": self = .files
        case "draw": self = .drawing
        default: self = .acting
        }
    }

    /// `persona` só muda o jeito de pensar; o resto é igual para a equipe toda.
    func animation(_ persona: LocalChatPersona) -> CompanionAnimation {
        switch self {
        case .thinking: PersonaChatMotion.thinking(persona)
        case .researching: .searching
        case .files: .fileProcessing
        case .acting, .drawing: .working
        case .asking: .approval
        case .answering: .speaking
        case .teammate: .listening
        }
    }

    func title(_ en: Bool) -> String {
        switch self {
        case .thinking: en ? "thinking" : "pensando"
        case .researching: en ? "looking it up" : "pesquisando"
        case .files: en ? "working on files" : "mexendo em arquivos"
        case .acting: en ? "getting it done" : "executando"
        case .drawing: en ? "drawing" : "desenhando"
        case .asking: en ? "waiting for you" : "esperando você"
        case .answering: en ? "writing the answer" : "escrevendo a resposta"
        case .teammate(let person): en ? "waiting for \(person.title)" : "esperando \(person.title)"
        }
    }
}

/// Segura cada gesto o bastante para ser visto: uma ferramenta de 50 ms não pisca o personagem.
@MainActor final class GestureHold {
    static let shortest = 0.9
    private let show: (WorkGesture) -> Void
    private var wanted: WorkGesture = .thinking
    private var shownAt = Date.distantPast
    private var waiting: Task<Void, Never>?
    init(_ show: @escaping (WorkGesture) -> Void) { self.show = show }
    func begin() { waiting?.cancel(); waiting = nil; wanted = .thinking; shownAt = .distantPast; show(.thinking) }
    func set(_ next: WorkGesture) {
        wanted = next
        guard waiting == nil else { return }
        let left = Self.shortest - Date().timeIntervalSince(shownAt)
        guard left > 0 else { apply(); return }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(left))
            guard !Task.isCancelled, let self else { return }
            waiting = nil; apply()
        }
    }
    func end() { waiting?.cancel(); waiting = nil }
    private func apply() { shownAt = Date(); show(wanted) }
}
