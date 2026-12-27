import AuthenticationServices
import SwiftUI
import UserNotifications

@main
struct HeyChompMobileApp: App {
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
        var account = AccountViewModel(erase: { try app.eraseEverything() })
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
        app.start()
    }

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
                .preferredColorScheme(.dark)
                .foregroundStyle(Palette.ink)
                .tint(Palette.accent)
                .buttonStyle(.haptic)
        }
    }
}

/// Toques nos avisos, com o app aberto ou fechado.
@MainActor
final class NotificationHandler: NSObject, UNUserNotificationCenterDelegate {
    private let app: AppModel
    private let router: AppRouter

    init(app: AppModel, router: AppRouter) { self.app = app; self.router = router }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier, id = response.notification.request.identifier
        await handle(action: action, id: id)
    }

    private func handle(action: String, id: String) {
        if action == Alerts.stoodAction { app.archive.stands.append(.now); return }
        router.popToRoot(); router.tab = .today
        if id.hasPrefix("mac-"), let kind = AppModel.kind(at: String(id.dropFirst(4))) { router.push(.chat(kind)); return }
        if id == "foco" || id.hasPrefix("levantar-") || id.hasPrefix("repete-") { router.push(.agent(.rita)) }
        if id.hasPrefix("evento-") { router.push(.agent(.gantt)) }
    }
}
