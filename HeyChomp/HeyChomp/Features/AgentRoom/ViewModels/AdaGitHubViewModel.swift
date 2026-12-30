import Combine
import Foundation

/// Connection controls share Ada's context service; construction never reads
/// credentials or contacts GitHub. Tests and previews default to no service.
@MainActor
final class AdaGitHubViewModel: ObservableObject {
    @Published private(set) var status = AdaGitHubStatus(
        connected: false, loading: false, login: nil,
        detail: "GitHub is not connected.", snapshot: nil)
    @Published var token = ""
    @Published private(set) var busy = false
    @Published private(set) var error: String?

    private let service: AdaGitHubContext?
    private var restored = false
    /// A conta já esteve ligada neste Mac: dá para reler sem a pessoa abrir a página.
    private static let knownKey = "ada.github.known"
    private let account: GitHubAccount
    /// A pessoa já entrou no GitHub neste Mac: dá para conectar com um clique.
    let hasAccount: Bool
    static var accountProblem: String { tr("Entre no GitHub neste Mac ou use um token.", "Sign in to GitHub on this Mac or use a token.") }

    init(service: AdaGitHubContext? = nil, account: GitHubAccount = GitHubAccount()) {
        self.service = service; self.account = account
        hasAccount = service != nil && account.locate() != nil
    }

    /// Usa a conta em que a pessoa já entrou pela ferramenta do GitHub. Só com um clique.
    func connectAccount() async {
        guard !busy, service != nil else { return }
        busy = true; error = nil
        let found = await account.token()
        busy = false
        guard let found else { error = Self.accountProblem; return }
        token = found
        await connect()
        token = ""
    }

    static func production() -> AdaGitHubViewModel {
        AdaGitHubViewModel(service: AdaGitHubContext())
    }

    var canConnect: Bool { !busy && !token.isEmpty && service != nil }
    var isIsolated: Bool { service == nil }

    /// Call only when the user opens Ada or the GitHub connection controls.
    func restore() async {
        guard !restored, !busy, let service else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await service.restore()
            restored = true
        } catch { self.error = Self.description(for: error) }
        status = await service.status()
        remember()
    }

    private func remember() { UserDefaults.standard.set(status.connected, forKey: Self.knownKey) }

    /// PRs em dia para a página da Ada e para o iPhone.
    func keepFresh() async {
        guard service != nil, status.connected || UserDefaults.standard.bool(forKey: Self.knownKey) else { return }
        if !status.connected { await restore() }
        await refresh()
    }

    func connect() async {
        guard canConnect, let service else { return }
        busy = true
        error = nil
        let candidate = token
        defer { busy = false }
        do {
            try await service.connect(token: candidate)
            token = ""
            restored = true
        } catch { self.error = Self.description(for: error) }
        status = await service.status()
        remember()
        if status.connected { Task { await refresh() } }
    }

    func disconnect() async {
        guard !busy, let service else { return }
        busy = true
        token = ""
        error = nil
        defer { busy = false }
        do {
            try await service.disconnect()
            restored = true
        } catch { self.error = Self.description(for: error) }
        status = await service.status()
        remember()
    }

    func refresh() async {
        guard !busy, status.connected, let service else { return }
        busy = true
        error = nil
        defer { busy = false }
        do { try await service.refresh() }
        catch { self.error = Self.description(for: error) }
        status = await service.status()
    }

    func clearToken() { token = "" }

    private static func description(for error: Error) -> String {
        if error is CancellationError { return "GitHub request cancelled." }
        // Arbitrary transport descriptions can contain a credential or request.
        return (error as? AdaGitHubError)?.localizedDescription
            ?? "Could not connect to GitHub. Check your connection and try again."
    }
}
