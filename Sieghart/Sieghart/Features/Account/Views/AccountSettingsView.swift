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
    var height: CGFloat = 0
    @AppStorage("companion.userName") private var userName = ""
    @Environment(AccountViewModel.self) private var model: AccountViewModel?
    @State private var about = AboutPerson()
    @State private var editingAbout = false
    @State private var confirmingDeletion = false
    @State private var exporting = false
    @State private var exportStatus: String?
    @Environment(\.openURL) private var openURL

    var body: some View {
        PageRow(height: height) {
            PageCard(title: en ? "You" : "Você") {
                HStack(spacing: 14) {
                    badge
                    VStack(alignment: .leading, spacing: 3) {
                        Text(displayName.isEmpty ? (en ? "No name yet" : "Ainda sem nome") : displayName).font(.system(size: 16, weight: .medium)).lineLimit(1)
                        Text(status).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
                        if let issue = model?.issue, !confirmingDeletion {
                            Text(issue.message(english: en)).font(.system(size: 12)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                        }
                    }.accessibilityElement(children: .combine)
                }
                PageSetting(title: en ? "What to call you" : "Como te chamar") { TextField(en ? "Your name" : "Seu nome", text: $userName, prompt: Text(en ? "Your name" : "Seu nome").foregroundStyle(CompanionStyle.muted)).textFieldStyle(.plain).padding(.horizontal, 10).frame(width: 160, height: 28).background(Color.white.opacity(0.06), in: SoftRect()) }
                PageSetting(title: en ? "What the team knows about you" : "O que a equipe sabe de você") {
                    Button(en ? "Change…" : "Mudar…") { about = AboutPerson(.standard); editingAbout = true }.buttonStyle(IslandActionStyle(height: 28))
                        .popover(isPresented: $editingAbout, arrowEdge: .bottom) {
                            VStack(alignment: .leading, spacing: 14) {
                                AboutPersonPicker(about: $about, en: en)
                                Text(en ? "Goes along in your conversations, to the AI you use." : "Vai junto nas conversas, para a IA que você usa.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                            }.padding(20).frame(width: 420)
                                .onChange(of: about) { _, now in var now = now; now.name = userName; now.save(.standard) }
                        }
                }
                Spacer(minLength: 0)
                if let model, model.account != nil {
                    HStack(spacing: 8) {
                        Button(en ? "Sign out" : "Sair") { model.signOut() }.buttonStyle(IslandActionStyle())
                        Button(en ? "Delete account…" : "Apagar conta…") { model.issue = nil; confirmingDeletion = true }.buttonStyle(IslandActionStyle())
                    }.sheet(isPresented: $confirmingDeletion) { DeleteAccountSheet(en: en, model: model) }
                } else if let model, model.isAvailable {
                    SignInWithAppleButton(.continue) { $0.requestedScopes = [.fullName, .email] } onCompletion: { model.finishSignIn($0) }
                        .signInWithAppleButtonStyle(.white).frame(width: 210, height: 32)
                }
            }
            PageCard(title: en ? "Privacy and data" : "Privacidade e dados", spacing: 8) { VStack(spacing: 0) {
                PageSetting(title: en ? "Download my data" : "Baixar meus dados", detail: exportStatus ?? (en ? "A .zip with what is saved on this Mac. Passwords and keys stay out." : "Um .zip com o que está salvo neste Mac. Senhas e chaves ficam de fora.")) {
                    Button(exporting ? (en ? "Preparing…" : "Preparando…") : (en ? "Download…" : "Baixar…"), action: export).buttonStyle(IslandActionStyle(height: 28)).disabled(exporting)
                }.pageLine(first: true)
                ForEach(LegalDocument.allCases) { document in
                    PageSetting(title: document.title(english: en)) {
                        if let url = document.url { Button(en ? "Open" : "Abrir") { openURL(url) }.buttonStyle(IslandActionStyle(height: 28)) }
                        else { Text(en ? "Not available yet" : "Ainda indisponível").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
                    }.pageLine()
                }
            } }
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
