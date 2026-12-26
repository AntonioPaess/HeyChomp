import Foundation

#if DEBUG

/// Abre uma tela direto, para revisar e capturar. Só em Debug; não cria nenhum dado.
///
///     xcrun simctl launch booted com.heychomp.ios -startScreen rita
///
/// `-startScreen`: today, chats, projects, settings, account, deleteAccount, icon, mac, spending,
/// commitments, accounts, chat, team, voice, talk (a hora de falar do primeiro uso) ou o nome de um agente.
/// `-reviewAccount`: signedOut, signedIn, revokeFails. Ver `ReviewAccount`.
@MainActor
enum LaunchOptions {
    static var reviewAccount: String? { UserDefaults.standard.string(forKey: "reviewAccount") }

    static var opensTalk: Bool { UserDefaults.standard.string(forKey: "startScreen") == "talk" }

    /// `-startScreen mac -scan YES`: abre o leitor do código direto.
    static var scans: Bool { UserDefaults.standard.bool(forKey: "scan") }

    static func apply(to app: AppModel, router: AppRouter) {
        guard let screen = UserDefaults.standard.string(forKey: "startScreen") else { return }
        app.profile.finishedOnboarding = !opensTalk
        // `-ask "texto"` manda um pedido de verdade para a conversa de `-askTo` (agente ou team).
        if let text = UserDefaults.standard.string(forKey: "ask") {
            let target = Agent(rawValue: UserDefaults.standard.string(forKey: "askTo") ?? "chomp")
            app.send(text, to: target.map { .agent($0) } ?? .team)
        }
        if let agent = Agent(rawValue: screen) { router.path = [.agent(agent)]; return }
        switch screen {
        case "chats": router.tab = .chats
        case "projects": router.tab = .projects
        case "settings": router.tab = .settings
        case "account": router.tab = .settings; router.path = [.account]
        case "deleteAccount": router.tab = .settings; router.path = [.account, .deleteAccount]
        case "icon": router.tab = .settings; router.path = [.appIcon]
        case "mac": router.tab = .settings; router.path = [.mac]
        case "usage": router.path = [.usage]
        case "usageProject": router.path = [.usage, .usageGroup("p")]
        case "spending": router.path = [.agent(.elinor), .spending]
        case "commitments": router.path = [.agent(.elinor), .commitments]
        case "accounts": router.path = [.agent(.elinor), .accounts]
        case "chat": router.path = [.chat(.agent(.chomp))]
        case "team": router.path = [.chat(.team)]
        default: break
        }
    }
}
#else
enum LaunchOptions { static let scans = false }
#endif
