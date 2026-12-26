import AuthenticationServices
import SafariServices
import SwiftUI

/// Ajustes › Conta. Mostra só o que funciona: o botão da Apple aparece quando
/// `AppleSignInSetup` estiver pronto, e os documentos quando tiverem endereço.
struct AccountView: View {
    @Environment(AppModel.self) private var app
    @Environment(AccountViewModel.self) private var account
    @Environment(AppRouter.self) private var router
    @State private var openDocument: LegalDocument?
    @State private var export: URL?
    @State private var exportFailed = false

    var body: some View {
        @Bindable var app = app
        Form {
            Section {
                HStack(spacing: 14) {
                    PersonBadge(name: app.userName, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        TextField("Seu nome", text: $app.userName).textContentType(.givenName).submitLabel(.done)
                        Text(account.account?.summary(english: false) ?? "Sem conta, só neste iPhone").font(.footnote).foregroundStyle(Palette.muted)
                    }
                }
                .padding(.vertical, 4)
                if account.isAvailable, account.account == nil { AppleButton().padding(.vertical, 6) }
            } footer: {
                if let issue = account.issue {
                    Text(issue.message(english: false)).foregroundStyle(Palette.destructive)
                } else if account.account == nil {
                    Text(account.isAvailable
                         ? "Pedimos só nome e e-mail, e você pode ocultar o e-mail pela Apple. O app funciona sem conta, e entrar ainda não sincroniza nada."
                         : "O app funciona sem conta. Entrar com a Apple ainda não está disponível.")
                        .foregroundStyle(Palette.muted)
                }
            }

            Section {
                if let export {
                    ShareLink(item: export) { Text("Salvar ou enviar o arquivo").foregroundStyle(Palette.accent) }
                } else {
                    Button("Baixar meus dados") {
                        do { export = try app.exportFile() } catch { exportFailed = true }
                    }
                    .foregroundStyle(Palette.ink)
                }
            } header: { Text("Privacidade e dados") } footer: {
                Text(exportFailed ? "Não consegui criar o arquivo. Confira o espaço livre." : "Conversas, projetos, diário, finanças e foco, num arquivo JSON. Os dados da Saúde não são copiados pelo app.")
                    .foregroundStyle(exportFailed ? Palette.destructive : Palette.muted)
            }

            Section("Documentos") {
                ForEach(LegalDocument.allCases) { document in
                    if document.url != nil {
                        Button { openDocument = document } label: { ValueRow(title: document.title(english: false), opens: true) }.buttonStyle(.hapticPlain)
                    } else {
                        LabeledContent(document.title(english: false)) { Text("Ainda indisponível").foregroundStyle(Palette.muted) }
                    }
                }
            }

            Section {
                if account.account != nil { Button("Sair desta conta") { account.signOut() }.foregroundStyle(Palette.accent) }
                Button(account.account == nil ? "Apagar tudo deste iPhone" : "Apagar conta", role: .destructive) { router.push(.deleteAccount) }.foregroundStyle(Palette.destructive)
            } footer: { Text(Bundle.main.versionLabel).foregroundStyle(Palette.muted).frame(maxWidth: .infinity).padding(.top, 12) }
        }
        .scrollContentBackground(.hidden)
        .screen()
        .navigationTitle("Conta").navigationBarTitleDisplayMode(.inline)
        .onAppear { account.issue = nil }
        .sheet(item: $openDocument) { document in
            if let url = document.url { SafariPage(url: url).ignoresSafeArea() }
        }
    }
}

/// Botão do sistema: a Apple não aceita um desenhado à mão.
struct AppleButton: View {
    var onSignIn: () -> Void = {}
    @Environment(AppModel.self) private var app
    @Environment(AccountViewModel.self) private var account

    var body: some View {
        SignInWithAppleButton(.continue) { request in
            request.requestedScopes = [.fullName, .email]
        } onCompletion: { result in
            guard account.finishSignIn(result) else { return }
            if app.userName.isEmpty, let name = account.account?.givenName { app.userName = name }
            Haptics.success()
            onSignIn()
        }
        .signInWithAppleButtonStyle(.white)
        .frame(height: 50)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct SafariPage: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

private extension Bundle {
    /// "HeyChomp 0.1 (1)", lido do pacote.
    var versionLabel: String {
        let version = object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return "HeyChomp \(version) (\(build))"
    }
}
