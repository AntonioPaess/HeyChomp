import SwiftUI

/// Apaga o que o app guarda, com ou sem conta. A lista acompanha `AppModel.eraseEverything`.
struct DeleteAccountView: View {
    @Environment(AccountViewModel.self) private var account
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var typed = ""
    @State private var erased = false

    private let word = AccountViewModel.confirmationWord(english: AppLanguage.english)
    private var hasAccount: Bool { account.account != nil || account.deletion != nil }
    private var isBusy: Bool { account.isDeleting || app.erasure == .working }
    private var isDone: Bool { erased || account.deletion != nil }
    /// A última tentativa parou no meio. Religar a sincronização depois dela encerra o assunto.
    private var failure: AppModel.Erasure.Failure? {
        guard case .failed(let failure) = app.erasure, !(app.usesCloud && app.cloud.isOn) else { return nil }
        return failure
    }
    private var problem: String? {
        guard !isBusy else { return nil }
        switch account.issue {
        case nil, .erase: return failure?.message ?? account.issue?.message(english: AppLanguage.english)
        // "Nada foi apagado" só vale quando nenhuma tentativa anterior apagou algo.
        case .confirmation where failure != nil || isErased: return tr("A Apple não confirmou que é você. Tente de novo para terminar de apagar.", "Apple did not confirm it was you. Try again to finish deleting.")
        case .differentAccount where failure != nil || isErased: return tr("Essa é outra conta Apple. Use a mesma conta para terminar de apagar.", "That is a different Apple Account. Use the same one to finish deleting.")
        case .storage where isErased: return tr("Seus dados foram apagados, mas não consegui remover o login deste iPhone. Tente de novo.", "Your data was deleted, but I couldn't remove the sign-in from this iPhone. Try again.")
        case .some(let issue): return issue.message(english: AppLanguage.english)
        }
    }
    private var isErased: Bool { if case .done = app.erasure { true } else { false } }
    /// Sem conta do iCloud neste iPhone, só a parte daqui foi apagada.
    private var leftover: String? {
        guard app.erasure == .done(cloudLeft: true) else { return nil }
        return tr("Os dados deste iPhone foram apagados. Não há conta do iCloud nele, então uma cópia antiga pode continuar no iCloud. Para apagar essa cópia, entre no iCloud pelos Ajustes e procure o HeyChomp no armazenamento.",
                  "The data on this iPhone was deleted. It has no iCloud account, so an old copy may still be in iCloud. To delete that copy, sign in to iCloud in Settings and look for HeyChomp in your storage.")
    }

    var body: some View {
        ScreenScroll(spacing: 18) {
            Text(hasAccount ? tr("Apagar sua conta?", "Delete your account?") : tr("Apagar tudo?", "Delete everything?")).font(Typography.title).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("Isto apaga, neste iPhone e no Watch:", "This deletes, on this iPhone and the Watch:")).foregroundStyle(Palette.muted)
                item(tr("Conversas, projetos e bots", "Chats, projects and bots"))
                // Mesmo com a sincronização desligada: a exclusão passa pelo iCloud de qualquer jeito.
                if app.usesCloud { item(tr("A cópia disso que estiver no iCloud", "Any copy of this in iCloud")) }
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
                    .padding(15).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.glass))
                    .accessibilityLabel(tr("Digite \(word) para confirmar", "Type \(word) to confirm"))
            }
            if let problem {
                VStack(alignment: .leading, spacing: 6) {
                    Text(problem).foregroundStyle(Palette.destructive)
                    if failure != nil, app.usesCloud {
                        Text(tr("A sincronização com o iCloud está desligada, e parte da cópia pode já ter sido apagada de lá.", "iCloud sync is off, and part of the copy may already have been deleted from there.")).foregroundStyle(Palette.muted)
                    }
                }
                .font(.footnote)
                .accessibilityElement(children: .combine)
            }
            Button(role: .destructive, action: delete) {
                HStack(spacing: 8) {
                    if isBusy { ProgressView().controlSize(.small).tint(Palette.muted) }
                    Text(buttonTitle)
                }
            }
            .buttonStyle(ChompButtonStyle(kind: .danger, isLarge: true))
            .disabled(isBusy || isDone || !AccountViewModel.confirms(typed, english: AppLanguage.english))
            Text(note).font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        }
        .disabled(isBusy || isDone)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isBusy || isDone)
        .onAppear { account.issue = nil }
        .alert(tr("Conta apagada", "Account deleted"), isPresented: .constant(account.deletion != nil), presenting: account.deletion) { _ in
            Button(tr("Concluir", "Finish")) { account.acknowledgeDeletion(); finish() }
        } message: { Text([leftover, $0.message(english: AppLanguage.english) ?? tr("O login com a Apple foi revogado.", "Sign in with Apple was revoked.")].compactMap(\.self).joined(separator: "\n\n")) }
        .alert(leftover == nil ? tr("Tudo apagado", "Everything deleted") : tr("Apagado deste iPhone", "Deleted from this iPhone"), isPresented: $erased) {
            Button(tr("Concluir", "Finish"), action: finish)
        } message: { if let leftover { Text(leftover) } }
    }

    private var buttonTitle: String {
        if app.erasure == .working { return tr("Apagando…", "Deleting…") }
        if account.isDeleting { return tr("Falando com a Apple…", "Checking with Apple…") }
        if problem != nil { return tr("Tentar de novo", "Try again") }
        return hasAccount ? tr("Apagar conta", "Delete account") : tr("Apagar tudo", "Delete everything")
    }

    private var note: String {
        if app.erasure == .working { return tr("Pode levar um pouco. Deixe o app aberto até terminar.", "This may take a moment. Keep the app open until it finishes.") }
        return hasAccount ? tr("A Apple vai pedir que você confirme. Não dá para desfazer.", "Apple will ask you to confirm. This can't be undone.") : tr("Não dá para desfazer.", "This can't be undone.")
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
        Task {
            if hasAccount { await account.delete() } else {
                // A falha fica em `app.erasure`, a mesma que o login com a Apple mostra.
                account.issue = nil
                do { try await app.eraseEverything(); erased = true } catch {}
            }
            if erased || account.deletion != nil { Haptics.success() }
            if let problem { AccessibilityNotification.Announcement(problem).post() }
        }
    }
}
