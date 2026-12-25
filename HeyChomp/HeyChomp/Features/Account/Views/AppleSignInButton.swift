import AuthenticationServices
import SwiftUI

/// O botão oficial da Apple no tamanho dos outros botões da apresentação. O `SignInWithAppleButton`
/// do SwiftUI não passa de 30 pontos de altura no Mac; este é o mesmo botão, do AppKit, e cresce.
struct AppleSignInButton: NSViewRepresentable {
    var radius: CGFloat = 11
    let done: @MainActor (Result<ASAuthorization, any Error>) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }
    func makeNSView(context: Context) -> ASAuthorizationAppleIDButton {
        let button = ASAuthorizationAppleIDButton(type: .continue, style: .white)
        button.cornerRadius = radius
        button.target = context.coordinator; button.action = #selector(Coordinator.start(_:))
        return button
    }
    func updateNSView(_ button: ASAuthorizationAppleIDButton, context: Context) { context.coordinator.done = done }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ASAuthorizationAppleIDButton, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: nsView.intrinsicContentSize)
    }

    @MainActor final class Coordinator: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
        var done: @MainActor (Result<ASAuthorization, any Error>) -> Void
        private var controller: ASAuthorizationController?
        private weak var window: NSWindow?
        init(done: @escaping @MainActor (Result<ASAuthorization, any Error>) -> Void) { self.done = done }

        @objc func start(_ button: NSView) {
            // Um segundo clique com a janela da Apple aberta não abre outra.
            guard controller == nil, let window = button.window else { return }
            self.window = window
            let request = ASAuthorizationAppleIDProvider().createRequest()
            request.requestedScopes = [.fullName, .email]
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self; controller.presentationContextProvider = self
            self.controller = controller
            controller.performRequests()
        }
        func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor { window ?? ASPresentationAnchor() }
        func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
            self.controller = nil; done(.success(authorization))
        }
        func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: any Error) {
            self.controller = nil; done(.failure(error))
        }
    }
}
