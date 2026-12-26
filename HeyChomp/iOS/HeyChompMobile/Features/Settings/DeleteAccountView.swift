import SwiftUI

/// Apaga o que o app guarda, com ou sem conta. A lista acompanha `AppModel.eraseEverything`.
struct DeleteAccountView: View {
    @Environment(AccountViewModel.self) private var account
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var typed = ""
    @State private var erased = false
    @State private var problem: String?

    private let word = AccountViewModel.confirmationWord(english: AppLanguage.english)
    private var hasAccount: Bool { account.account != nil }

    var body: some View {
        ScreenScroll(spacing: 18) {
            Text(hasAccount ? tr("Apagar sua conta?", "Delete your account?") : tr("Apagar tudo?", "Delete everything?")).font(Typography.title).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("Isto apaga, neste iPhone e no Watch:", "This deletes, on this iPhone and the Watch:")).foregroundStyle(Palette.muted)
                item(tr("Conversas, projetos e bots", "Chats, projects and bots"))
                if app.cloud.isOn { item(tr("A cópia dos projetos e bots no iCloud", "The copy of your projects and bots in iCloud")) }
                item(tr("Diário, foco e finanças", "Journal, focus and finances"))
                item(tr("Seu nome, seus gostos e os avisos", "Your name, your likes and the alerts"))
                if hasAccount { item(tr("O login do HeyChomp na sua conta Apple", "HeyChomp's sign-in on your Apple Account")) }
                item(tr("O que está nos apps Saúde, Calendário e Lembretes continua lá.", "What is in the Health, Calendar and Reminders apps stays there."), tint: Palette.muted)
                item(tr("O que está no Mac continua no Mac.", "What is on your Mac stays on your Mac."), tint: Palette.muted)
            }
            .font(.callout)
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Digite \(word) para confirmar", "Type \(word) to confirm")).font(.subheadline).foregroundStyle(Palette.muted)
                TextField(word, text: $typed).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .padding(15).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.card))
                    .accessibilityLabel(tr("Digite \(word) para confirmar", "Type \(word) to confirm"))
            }
            if let text = problem ?? account.issue?.message(english: AppLanguage.english) { Text(text).font(.footnote).foregroundStyle(Palette.destructive) }
            Button(account.isDeleting ? tr("Apagando…", "Deleting…") : hasAccount ? tr("Apagar conta", "Delete account") : tr("Apagar tudo", "Delete everything"), role: .destructive, action: delete)
                .buttonStyle(ChompButtonStyle(kind: .danger, isLarge: true))
                .disabled(account.isDeleting || !AccountViewModel.confirms(typed, english: AppLanguage.english))
            Text(hasAccount ? tr("A Apple vai pedir que você confirme. Não dá para desfazer.", "Apple will ask you to confirm. This can't be undone.") : tr("Não dá para desfazer.", "This can't be undone.")).font(.footnote).foregroundStyle(Palette.muted).frame(maxWidth: .infinity)
        }
        .disabled(account.isDeleting)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(account.isDeleting)
        .onAppear { account.issue = nil }
        .alert(tr("Conta apagada", "Account deleted"), isPresented: .constant(account.deletion != nil), presenting: account.deletion) { _ in
            Button(tr("Concluir", "Finish")) { account.acknowledgeDeletion(); finish() }
        } message: { Text($0.message(english: AppLanguage.english) ?? tr("O login com a Apple foi revogado.", "Sign in with Apple was revoked.")) }
        .alert(tr("Tudo apagado", "Everything deleted"), isPresented: $erased) { Button(tr("Concluir", "Finish"), action: finish) }
    }

    private func item(_ text: String, tint: Color = Palette.destructive) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) { Circle().fill(tint).frame(width: 7, height: 7); Text(text) }.accessibilityElement(children: .combine)
    }

    private func finish() {
        router.popToRoot(); router.tab = .today
        app.restartOnboarding()
    }

    private func delete() {
        Haptics.warning()
        guard hasAccount else {
            do { try app.eraseEverything(); erased = true } catch { problem = tr("Não consegui apagar tudo. Tente de novo.", "I couldn't delete everything. Try again.") }
            return
        }
        Task {
            await account.delete()
            if account.deletion != nil { Haptics.success() }
        }
    }
}
