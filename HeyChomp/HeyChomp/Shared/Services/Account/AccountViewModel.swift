import AuthenticationServices
import Observation

/// The person's account on this device: sign in, sign out and delete.
@MainActor
@Observable
final class AccountViewModel {
    enum Issue: Equatable {
        case signIn, storage, confirmation, differentAccount, erase

        func message(english: Bool) -> String {
            switch self {
            case .signIn: english ? "Could not sign in with Apple. Check that this device has an Apple Account and try again."
                                  : "Não foi possível entrar com a Apple. Confira se há uma conta Apple neste aparelho e tente de novo."
            case .storage: english ? "Could not update the account on this device. Try again."
                                   : "Não foi possível atualizar a conta neste aparelho. Tente de novo."
            case .confirmation: english ? "Apple did not confirm it was you. Nothing was deleted."
                                        : "A Apple não confirmou que é você. Nada foi apagado."
            case .differentAccount: english ? "That is a different Apple Account. Nothing was deleted."
                                            : "Essa é outra conta Apple. Nada foi apagado."
            case .erase: english ? "Your data could not be deleted. Your account is still active. Try again."
                                 : "Não foi possível apagar seus dados. Sua conta continua ativa. Tente de novo."
            }
        }
    }

    enum Deletion: Equatable {
        case deleted
        /// Data is gone, but Apple still lists the app; the person can remove it in Settings.
        case deletedWithoutRevoking

        func message(english: Bool) -> String? {
            switch self {
            case .deleted: nil
            case .deletedWithoutRevoking:
                english ? "The login could not be revoked from here. To finish, open Settings, tap your name, then Sign in with Apple, and remove HeyChomp."
                        : "Não deu para revogar o login daqui. Para concluir, abra os Ajustes do aparelho, toque no seu nome, depois em Iniciar sessão com a Apple, e remova o HeyChomp."
            }
        }
    }

    private(set) var account: AppleAccount?
    private(set) var isDeleting = false
    private(set) var deletion: Deletion?
    var issue: Issue?
    /// The person closed Apple's sheet. Not an error: nothing changed.
    private(set) var signInCancelled = false
    /// False until sign-in and its deletion both work for real; the screens then offer no account.
    let isAvailable: Bool

    private let store: any AppleAccountStoring
    private let authorizer: any AppleAuthorizing
    private let revoker: any AppleLoginRevoking
    private let erase: @MainActor () async throws -> Void

    /// `erase` removes what this device keeps besides the account record. It runs before the login
    /// is revoked, so a failure leaves the account whole and the person can try again.
    init(isAvailable: Bool = AppleSignInSetup.isReady, store: any AppleAccountStoring = KeychainAppleAccountStore(),
         authorizer: any AppleAuthorizing = SystemAppleAuthorizer(), revoker: any AppleLoginRevoking = AppleLoginRevoker(),
         erase: @escaping @MainActor () async throws -> Void) {
        self.isAvailable = isAvailable
        self.store = store; self.authorizer = authorizer; self.revoker = revoker; self.erase = erase
        if isAvailable { account = try? store.load() }
    }

    static func confirms(_ typed: String, english: Bool) -> Bool {
        typed.trimmingCharacters(in: .whitespacesAndNewlines) == confirmationWord(english: english)
    }

    static func confirmationWord(english: Bool) -> String { english ? "DELETE" : "APAGAR" }

    // MARK: Sign in

    /// Result of Apple's own button. Returns true when the person is signed in.
    @discardableResult
    func finishSignIn(_ result: Result<ASAuthorization, any Error>) -> Bool {
        signInCancelled = false
        switch result {
        case .success(let authorization):
            guard let authorization = AppleAuthorization(authorization) else { issue = .signIn; return false }
            return signIn(authorization)
        case .failure(let error):
            signInCancelled = (error as? ASAuthorizationError)?.code == .canceled
            issue = signInCancelled ? nil : .signIn
            return false
        }
    }

    @discardableResult
    func signIn(_ authorization: AppleAuthorization) -> Bool {
        guard isAvailable, !isDeleting else { return false }
        let known = account?.userID == authorization.userID ? account : nil
        let next = AppleAccount(userID: authorization.userID, name: authorization.name ?? known?.name ?? "",
                                email: authorization.email ?? known?.email)
        do { try store.save(next) } catch { issue = .storage; return false }
        account = next; issue = nil; deletion = nil; signInCancelled = false
        return true
    }

    /// The line under Apple's button on the first screen: what is asked, or what just happened.
    func signInNote(english: Bool) -> String {
        if let issue { return issue.message(english: english) }
        if signInCancelled { return english ? "Sign-in cancelled. Try again or go on without an account." : "Login cancelado. Tente de novo ou siga sem conta." }
        return english ? "Optional. We ask only for your name and e-mail, and you can hide the e-mail. Your projects and bots are kept in your own iCloud: the free plan has 5 GB, shared with photos and backup, and we store only text." : "Opcional. Pedimos só nome e e-mail, e você pode ocultar o e-mail. Projetos e bots ficam no seu próprio iCloud: o plano grátis tem 5 GB, divididos com fotos e backup, e nós guardamos só texto."
    }

    /// Leaves what is saved on the device where it is.
    func signOut() {
        guard !isDeleting else { return }
        do { try store.clear(); account = nil; issue = nil } catch { issue = .storage }
    }

    /// Call at launch and when Apple announces a revoked credential.
    func refresh() async {
        guard let checked = account, !isDeleting else { return }
        let valid = await authorizer.isStillAuthorized(userID: checked.userID)
        if !valid, account == checked { signOut() }
    }

    // MARK: Delete

    func delete() async {
        guard let account, !isDeleting else { return }
        isDeleting = true; issue = nil
        defer { isDeleting = false }

        let confirmation: AppleAuthorization
        do { confirmation = try await authorizer.confirm(userID: account.userID) }
        catch is CancellationError { return }
        catch { issue = .confirmation; return }
        guard confirmation.userID == account.userID else { issue = .differentAccount; return }

        do { try await erase() } catch { issue = .erase; return }

        // Apple asks that the data go even when revoking fails; the person is then told how to finish.
        var revoked = false
        if let code = confirmation.code { revoked = (try? await revoker.revoke(code: code)) != nil }
        do { try store.clear() } catch { issue = .storage; return }
        self.account = nil
        deletion = revoked ? .deleted : .deletedWithoutRevoking
    }

    func acknowledgeDeletion() { deletion = nil }
}
