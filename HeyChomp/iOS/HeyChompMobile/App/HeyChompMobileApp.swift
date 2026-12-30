import AuthenticationServices
import BackgroundTasks
import SwiftUI
import UserNotifications

@main
struct HeyChompMobileApp: App {
    @UIApplicationDelegateAdaptor private var pushes: PushDelegate
    @State private var app: AppModel
    @State private var router: AppRouter
    @State private var account: AccountViewModel
    private let notifications: NotificationHandler

    init() {
        #if DEBUG
        let app = ReviewMac.isOn ? AppModel(folder: "ensaio-", store: ReviewMac()) : AppModel(), router = AppRouter()
        #else
        let app = AppModel(), router = AppRouter()
        #endif
        var account = AccountViewModel(erase: { try await app.eraseEverything() })
        #if DEBUG
        LaunchOptions.apply(to: app, router: router)
        if let state = LaunchOptions.reviewAccount { account = ReviewAccount.viewModel(state) }
        #endif
        if app.userName.isEmpty, let name = account.account?.givenName, !name.isEmpty { app.userName = name }
        notifications = NotificationHandler(app: app, router: router)
        UNUserNotificationCenter.current().delegate = notifications
        _app = State(initialValue: app)
        _router = State(initialValue: router)
        _account = State(initialValue: account)
        Alerts.register()
        PushDelegate.onPush = { [weak app] rang in await app?.takePush(rang: rang) ?? false }
        app.start()
    }

    @AppStorage(Look.key) private var look = Look.dark.rawValue

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(router)
                .environment(account)
                .task { await account.refresh() }
                .onReceive(NotificationCenter.default.publisher(for: ASAuthorizationAppleIDProvider.credentialRevokedNotification)) { _ in
                    Task { await account.refresh() }
                }
                // A apresentação e a aula são escuras por desenho.
                .preferredColorScheme(app.profile.finishedOnboarding ? (Look(rawValue: look) ?? .dark).scheme : .dark)
                .foregroundStyle(Palette.ink)
                .tint(Palette.accent)
                .buttonStyle(.haptic)
        }
        // Sem isto o widget só mudava com o app aberto. A hora exata quem escolhe é o iOS.
        .backgroundTask(.appRefresh(AwayRefresh.id)) {
            await AwayRefresh.run()
        }
    }
}

/// Pede ao iOS para acordar o app de tempos em tempos e buscar no iCloud o que o Mac contou.
enum AwayRefresh {
    static let id = "com.heychomp.ios.atualizar"
    static let interval: TimeInterval = 15 * 60
    @MainActor static func run() async { plan(); _ = await PushDelegate.onPush(false) }
    @MainActor static func plan() {
        let request = BGAppRefreshTaskRequest(identifier: id)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        try? BGTaskScheduler.shared.submit(request)
    }
}

/// Recebe da Apple o aviso de que o Mac respondeu ou precisa da pessoa.
@MainActor
final class PushDelegate: NSObject, UIApplicationDelegate {
    static var onPush: (_ rang: Bool) async -> Bool = { _ in false }
    func application(_ application: UIApplication, didReceiveRemoteNotification info: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        await Self.onPush((info["aps"] as? [String: Any])?["alert"] != nil) ? .newData : .noData
    }
}

/// Toques nos avisos, com o app aberto ou fechado.
@MainActor
final class NotificationHandler: NSObject, UNUserNotificationCenterDelegate {
    private let app: AppModel
    private let router: AppRouter

    init(app: AppModel, router: AppRouter) { self.app = app; self.router = router }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // Com o app na tela, a própria conversa mostra a resposta do Mac.
        notification.request.trigger is UNPushNotificationTrigger ? [] : [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier, id = response.notification.request.identifier
        if response.notification.request.trigger is UNPushNotificationTrigger { return await openPush() }
        if let permit = response.notification.request.content.userInfo[Alerts.permitKey] as? String {
            let talk = response.notification.request.content.userInfo["conversa"] as? String ?? ""
            return await permitTapped(permit, talk, action)
        }
        await handle(action: action, id: id)
    }

    private func permitTapped(_ id: String, _ talk: String, _ action: String) async {
        if action == Alerts.allowAction || action == Alerts.denyAction { return await app.answerNotice(id, allow: action == Alerts.allowAction) }
        guard action == UNNotificationDefaultActionIdentifier else { return }
        router.popToRoot(); router.tab = .today
        if let kind = AppModel.kind(at: talk) { router.push(.chat(kind)) }
    }

    private func openPush() async {
        router.popToRoot(); router.tab = .today
        if let kind = await app.openPush() { router.push(.chat(kind)) }
    }

    private func handle(action: String, id: String) {
        if action == Alerts.stoodAction { app.archive.stands.append(.now); return }
        router.popToRoot(); router.tab = .today
        if id.hasPrefix("mac-"), let kind = AppModel.kind(at: String(id.dropFirst(4))) { router.push(.chat(kind)); return }
        if id == "foco" || id.hasPrefix("levantar-") || id.hasPrefix("repete-") { router.push(.agent(.rita)) }
        if id.hasPrefix("evento-") { router.push(.agent(.gantt)) }
    }
}
