import AuthenticationServices
import Foundation

/// What has to exist outside the app before it may offer an account.
enum AppleSignInSetup {
    /// Address of the function in `Sieghart/Cloud/revoke-apple-login`. Fill it in last: after the
    /// function is published AND Sign in with Apple is enabled for this app in Apple's portal.
    /// While it is empty the app offers no account, because it could not delete one.
    static let revocationAddress = ""

    static var revocationURL: URL? { LegalDocument.publicPage(revocationAddress) }

    static var isReady: Bool { revocationURL != nil && hasCapability }

    /// Only macOS lets an app read its own entitlements. A Developer ID build has none for
    /// Sign in with Apple, so there the account stays off even with an address.
    private static var hasCapability: Bool {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        return SecTaskCopyValueForEntitlement(task, "com.apple.developer.applesignin" as CFString, nil) != nil
        #else
        return true
        #endif
    }
}

/// One confirmation by the person. `code` is single use and valid for five minutes.
struct AppleAuthorization: Sendable {
    var userID: String
    var name: String?
    var email: String?
    var code: String?

    init(userID: String, name: String? = nil, email: String? = nil, code: String? = nil) {
        self.userID = userID; self.name = name; self.email = email; self.code = code
    }

    init?(_ authorization: ASAuthorization) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else { return nil }
        let formatted = credential.fullName.map { PersonNameComponentsFormatter.localizedString(from: $0, style: .default) }
        self.init(userID: credential.user, name: formatted.flatMap { $0.isEmpty ? nil : $0 }, email: credential.email,
                  code: credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) })
    }
}

@MainActor
protocol AppleAuthorizing: AnyObject {
    /// Shows Apple's sheet again for someone who already signed in. Throws `CancellationError` when closed.
    func confirm(userID: String) async throws -> AppleAuthorization
    /// False only when Apple says the login no longer exists. No answer counts as still valid.
    func isStillAuthorized(userID: String) async -> Bool
}

@MainActor
final class SystemAppleAuthorizer: NSObject, AppleAuthorizing {
    private var continuation: CheckedContinuation<AppleAuthorization, Error>?
    private var controller: ASAuthorizationController?

    func confirm(userID: String) async throws -> AppleAuthorization {
        guard continuation == nil else { throw CancellationError() }
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.user = userID
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        self.controller = controller
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            controller.performRequests()
        }
    }

    func isStillAuthorized(userID: String) async -> Bool {
        guard let state = try? await ASAuthorizationAppleIDProvider().credentialState(forUserID: userID) else { return true }
        return state != .revoked && state != .notFound
    }

    private func finish(_ result: Result<AppleAuthorization, Error>) {
        let waiting = continuation
        continuation = nil; controller = nil
        waiting?.resume(with: result)
    }
}

extension SystemAppleAuthorizer: ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        finish(AppleAuthorization(authorization).map(Result.success) ?? .failure(ASAuthorizationError(.invalidResponse)))
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        finish(.failure((error as? ASAuthorizationError)?.code == .canceled ? CancellationError() : error))
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        #if os(macOS)
        return NSApp.keyWindow ?? NSApp.mainWindow ?? ASPresentationAnchor()
        #else
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive }?.keyWindow ?? scenes.first?.keyWindow ?? ASPresentationAnchor()
        #endif
    }
}

protocol AppleLoginRevoking: Sendable {
    func revoke(code: String) async throws
}

/// Asks our function to revoke the login; the app cannot, because Apple requires a secret key.
struct AppleLoginRevoker: AppleLoginRevoking {
    struct Rejected: Error { let status: Int }

    var endpoint: URL?
    var client: String
    var session: URLSession

    init(endpoint: URL? = AppleSignInSetup.revocationURL, client: String = Bundle.main.bundleIdentifier ?? "",
         session: URLSession = URLSession(configuration: .ephemeral)) {
        self.endpoint = endpoint; self.client = client; self.session = session
    }

    static func request(to endpoint: URL, client: String, code: String) throws -> URLRequest {
        var request = URLRequest(url: endpoint, timeoutInterval: 25)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["client": client, "code": code])
        return request
    }

    func revoke(code: String) async throws {
        guard let endpoint else { throw URLError(.badURL) }
        let (_, response) = try await session.data(for: Self.request(to: endpoint, client: client, code: code))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // Exactly 204: any other page answering at that address must not count as revoked.
        guard status == 204 else { throw Rejected(status: status) }
    }
}
