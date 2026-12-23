#if DEBUG
import Foundation

/// Conta de mentira para revisar as telas no simulador e nas prévias. Não fala com a
/// Apple, não toca no Keychain e não existe no app publicado.
@MainActor
enum ReviewAccount {
    /// `signedOut`, `signedIn` ou `revokeFails` (apaga, mas a revogação falha).
    static func viewModel(_ state: String) -> AccountViewModel {
        let store = Store()
        if state != "signedOut" {
            store.value = AppleAccount(userID: "review", name: "Alex Lima", email: "abc@privaterelay.appleid.com")
        }
        return AccountViewModel(isAvailable: true, store: store, authorizer: Authorizer(),
                                revoker: Revoker(fails: state == "revokeFails"), erase: {})
    }

    private final class Store: AppleAccountStoring, @unchecked Sendable {
        var value: AppleAccount?
        func load() -> AppleAccount? { value }
        func save(_ account: AppleAccount) { value = account }
        func clear() { value = nil }
    }

    private final class Authorizer: AppleAuthorizing {
        func confirm(userID: String) async throws -> AppleAuthorization { AppleAuthorization(userID: userID, code: "review") }
        func isStillAuthorized(userID: String) async -> Bool { true }
    }

    private struct Revoker: AppleLoginRevoking {
        let fails: Bool
        func revoke(code: String) async throws { if fails { throw URLError(.notConnectedToInternet) } }
    }
}
#endif
