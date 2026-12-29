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
        case "project": router.tab = .projects; router.path = [.project(UUID(uuidString: ReviewMac.project)!)]
        case "bot": router.tab = .projects; router.path = [.bot(UUID(uuidString: ReviewMac.dev)!)]
        case "settings": router.tab = .settings
        case "account": router.tab = .settings; router.path = [.account]
        case "deleteAccount": router.tab = .settings; router.path = [.account, .deleteAccount]
        case "icon": router.tab = .settings; router.path = [.appIcon]
        case "mac": router.tab = .settings; router.path = [.mac]
        case "usage": router.path = [.usage]
        case "vault": router.tab = .settings; router.path = [.vault]
        // `-awakeAct start|stop` pede sozinho, para ver o Mac de ensaio responder.
        case "awake":
            router.tab = .settings; router.path = [.awake]
            if let act = UserDefaults.standard.string(forKey: "awakeAct").flatMap(PowerWish.Act.init(rawValue:)) {
                Task { while app.macPower == nil { try? await Task.sleep(for: .milliseconds(200)) }; app.wantPower(act, .init(minutes: 120)) }
            }
        case "usageProject": router.path = [.usage, .usageGroup("p")]
        case "spending": router.path = [.agent(.elinor), .spending]
        case "commitments": router.path = [.agent(.elinor), .commitments]
        case "accounts": router.path = [.agent(.elinor), .accounts]
        case "chat": router.path = [.chat(.agent(.chomp))]
        case "callTeam", "callAgent":
            Task { while !app.canCall(.team) { try? await Task.sleep(for: .milliseconds(200)) }; router.voice = screen == "callTeam" ? .team : .agent(.gantt) }
        case "newChat": router.path = [.chat(.chat(Agent(rawValue: UserDefaults.standard.string(forKey: "who") ?? "") ?? .toni, UUID()))]
        case "team": router.path = [.chat(.team)]
        // Com `-reviewMac YES`. `-askMac "texto"` pede e permite sozinho, para ver a conversa andar.
        case "macBot", "macAgent":
            let who = UserDefaults.standard.string(forKey: "who") ?? ""
            let kind = screen == "macBot" ? Conversation.Kind.bot(UUID(uuidString: ReviewMac.dev)!) : Agent(rawValue: who).map { .agent($0) } ?? .team
            router.path = [.chat(kind)]
            if let text = UserDefaults.standard.string(forKey: "askMac") {
                Task {
                    while !app.runsOnMac(kind) { try? await Task.sleep(for: .milliseconds(200)) }
                    try? await Task.sleep(for: .seconds(2))
                    app.send(text, to: kind)
                    while app.isBusy(kind) {
                        if !UserDefaults.standard.bool(forKey: "holdMac"), let permit = app.macWork[kind]?.permits.first { app.answerMac(permit.id, in: kind, allow: true) }
                        try? await Task.sleep(for: .milliseconds(200))
                    }
                }
            }
        case "macGroup": router.path = [.chat(.project(UUID(uuidString: ReviewMac.project)!))]
        default: break
        }
    }
}
#else
enum LaunchOptions { static let scans = false }
#endif
