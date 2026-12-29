import SwiftUI

enum Route: Hashable {
    case agent(Agent)
    case chat(Conversation.Kind)
    case spending, commitments, accounts
    case project(UUID)
    case bot(UUID)
    case account, deleteAccount, appIcon, mac, usage, vault, awake
    case usageGroup(String)
}

enum Sheet: Identifiable, Hashable {
    case newProject
    case editProject(UUID)
    case newBot(project: UUID)
    case editBot(UUID, project: UUID)
    case request(UUID)

    var id: Self { self }
}

/// Navegação do app num único lugar.
@MainActor
@Observable
final class AppRouter {
    enum Tab: String, CaseIterable {
        case today, chats, projects, settings
        var title: String {
            switch self {
            case .today: tr("Hoje", "Today")
            case .chats: tr("Conversas", "Chats")
            case .projects: tr("Projetos", "Projects")
            case .settings: tr("Ajustes", "Settings")
            }
        }
    }

    var tab = Tab.today
    var path: [Route] = []
    var sheet: Sheet?
    /// Conversa por voz em tela cheia.
    var voice: Conversation.Kind? { didSet { if voice == nil { dictates = false } } }
    /// A pessoa preferiu falar sem ligação desta vez.
    var dictates = false
    /// Um texto para a próxima conversa abrir já escrito. A pessoa ainda revisa e envia.
    @ObservationIgnored var draft: String?

    func push(_ route: Route) { path.append(route) }
    func popToRoot() { path.removeAll() }

    /// Endereços dos widgets: heychomp://agente/rita e heychomp://hoje.
    func open(_ url: URL) {
        guard url.scheme == "heychomp" else { return }
        sheet = nil; voice = nil; path = []; tab = .today
        if url.host() == "agente", let agent = Agent(rawValue: url.lastPathComponent) { path = [.agent(agent)] }
        if url.host() == "conversa", let agent = Agent(rawValue: url.lastPathComponent) { path = [.chat(.agent(agent))] }
        if url.host() == "projeto", let id = UUID(uuidString: url.lastPathComponent) { path = [.project(id)] }
        if url.host() == "uso" { path = [.usage] }
    }
}

extension Conversation.Kind: Identifiable { var id: Self { self } }
