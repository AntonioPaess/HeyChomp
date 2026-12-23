import AppKit
import AuthenticationServices
import SwiftUI
import UniformTypeIdentifiers

/// Settings › Account (screen MacConta).
///
/// Shows only what works. Signing in appears once `AppleSignInSetup` is ready, "Sign out" and
/// "Delete account" once someone is signed in. The Vault row waits for the Vault.
struct AccountSettingsView: View {
    let en: Bool
    @AppStorage("companion.userName") private var userName = ""
    @Environment(AccountViewModel.self) private var model: AccountViewModel?
    @State private var confirmingDeletion = false
    @State private var exporting = false
    @State private var exportStatus: String?
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 14) {
            badge
            VStack(alignment: .leading, spacing: 3) {
                Text(displayName.isEmpty ? (en ? "You" : "Você") : displayName).font(.system(size: 16))
                Text(status).font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
                if let issue = model?.issue, !confirmingDeletion {
                    Text(issue.message(english: en)).font(WorkspaceTypography.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if let model, model.account != nil {
                Button(en ? "Sign out" : "Sair") { model.signOut() }.buttonStyle(CompanionButtonStyle(compact: true))
            } else if let model, model.isAvailable {
                SignInWithAppleButton(.continue) { $0.requestedScopes = [.fullName, .email] } onCompletion: { model.finishSignIn($0) }
                    .signInWithAppleButtonStyle(.white).frame(width: 210, height: 32)
            }
        }
        .companionCard()

        VStack(alignment: .leading, spacing: 12) {
            Text(en ? "Privacy and data" : "Privacidade e dados").font(.system(size: 16, weight: .light))
            row(en ? "Download my data" : "Baixar meus dados",
                detail: exportStatus ?? (en ? "A .zip with conversations, results, tasks, reminders, clipboard history and the shelf list saved on this Mac. Passwords and keys stay out."
                                            : "Um .zip com conversas, resultados, tarefas, lembretes, histórico da área de transferência e a lista da estante, salvos neste Mac. Senhas e chaves ficam de fora.")) {
                Button(exporting ? (en ? "Preparing…" : "Preparando…") : (en ? "Download…" : "Baixar…"), action: export)
                    .buttonStyle(CompanionButtonStyle(compact: true)).disabled(exporting)
            }
            ForEach(LegalDocument.allCases) { document in
                Divider()
                row(document.title(english: en)) {
                    if let url = document.url {
                        Button(en ? "Open" : "Abrir") { openURL(url) }.buttonStyle(CompanionButtonStyle(compact: true))
                    } else {
                        Text(en ? "Not available yet" : "Ainda indisponível").font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted)
                    }
                }
            }
        }
        .companionCard()

        if let model, model.account != nil {
            row(en ? "Delete account" : "Apagar conta",
                detail: en ? "Deletes what HeyChomp saved on this Mac and revokes the login with Apple."
                           : "Apaga o que o HeyChomp salvou neste Mac e revoga o login com a Apple.") {
                Button(en ? "Delete account…" : "Apagar conta…") { model.issue = nil; confirmingDeletion = true }
                    .buttonStyle(CompanionButtonStyle(compact: true))
            }
            .companionCard()
            .sheet(isPresented: $confirmingDeletion) { DeleteAccountSheet(en: en, model: model) }
        }
    }

    private var displayName: String {
        let account = model?.account?.name ?? ""
        return account.isEmpty ? userName : account
    }

    private var status: String {
        if let account = model?.account { return account.summary(english: en) }
        if model?.isAvailable == true {
            return en ? "No account. We ask only for your name and e-mail, and you can hide the e-mail through Apple. Signing in does not sync conversations yet."
                      : "Sem conta. Pedimos só nome e e-mail, e você pode ocultar o e-mail pela Apple. Entrar ainda não sincroniza conversas."
        }
        return en ? "No account. The app works without one, and Sign in with Apple is not available yet."
                  : "Sem conta. O app funciona sem ela, e entrar com a Apple ainda não está disponível."
    }

    private var badge: some View {
        Circle().fill(Color(.sRGB, red: 232 / 255, green: 245 / 255, blue: 238 / 255))
            .frame(width: 48, height: 48)
            .overlay {
                Group {
                    if let initials = PersonInitials.text(displayName) { Text(initials).font(.system(size: 16, weight: .semibold)) }
                    else { Image(systemName: "person.fill").font(.system(size: 19)) }
                }
                .foregroundStyle(Color(.sRGB, red: 11 / 255, green: 26 / 255, blue: 18 / 255))
            }
            .accessibilityHidden(true)
    }

    private func row<Control: View>(_ title: String, detail: String? = nil, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13, weight: .medium))
                if let detail {
                    Text(detail).font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            control().fixedSize()
        }
        .frame(minHeight: 28)
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.zip]
        panel.nameFieldStringValue = PersonalDataExport.suggestedName()
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        exporting = true; exportStatus = nil
        Task {
            let result = await Task.detached { Result { try PersonalDataExport.write(to: destination) } }.value
            exporting = false
            switch result {
            case .success:
                exportStatus = en ? "Saved as \(destination.lastPathComponent)." : "Salvo como \(destination.lastPathComponent)."
            case .failure(PersonalDataExport.Failure.nothingSaved):
                exportStatus = en ? "There is nothing saved on this Mac yet." : "Ainda não há nada salvo neste Mac."
            case .failure:
                exportStatus = en ? "The file could not be saved. Try another folder." : "Não foi possível salvar o arquivo. Tente outra pasta."
            }
        }
    }
}
