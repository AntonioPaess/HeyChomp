import SwiftUI

/// Apaga o que o app guarda, com ou sem conta. A lista acompanha `AppModel.eraseEverything`.
struct DeleteAccountView: View {
    @Environment(AccountViewModel.self) private var account
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var typed = ""
    @State private var erased = false
    @State private var problem: String?

    private let word = AccountViewModel.confirmationWord(english: false)
    private var hasAccount: Bool { account.account != nil }

    var body: some View {
        ScreenScroll(spacing: 18) {
            Text(hasAccount ? "Apagar sua conta?" : "Apagar tudo?").font(Typography.title).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                Text("Isto apaga, neste iPhone e no Watch:").foregroundStyle(Palette.muted)
                item("Conversas, projetos e bots")
                item("Diário, foco e finanças")
                item("Seu nome, seus gostos e os avisos")
                if hasAccount { item("O login do HeyChomp na sua conta Apple") }
                item("O que está nos apps Saúde, Calendário e Lembretes continua lá.", tint: Palette.muted)
            }
            .font(.callout)
            VStack(alignment: .leading, spacing: 8) {
                Text("Digite \(word) para confirmar").font(.subheadline).foregroundStyle(Palette.muted)
                TextField(word, text: $typed).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .padding(15).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.card))
                    .accessibilityLabel("Digite \(word) para confirmar")
            }
            if let text = problem ?? account.issue?.message(english: false) { Text(text).font(.footnote).foregroundStyle(Palette.destructive) }
            Button(account.isDeleting ? "Apagando…" : hasAccount ? "Apagar conta" : "Apagar tudo", role: .destructive, action: delete)
                .buttonStyle(ChompButtonStyle(kind: .danger, isLarge: true))
                .disabled(account.isDeleting || !AccountViewModel.confirms(typed, english: false))
            Text(hasAccount ? "A Apple vai pedir que você confirme. Não dá para desfazer." : "Não dá para desfazer.").font(.footnote).foregroundStyle(Palette.muted).frame(maxWidth: .infinity)
        }
        .disabled(account.isDeleting)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(account.isDeleting)
        .onAppear { account.issue = nil }
        .alert("Conta apagada", isPresented: .constant(account.deletion != nil), presenting: account.deletion) { _ in
            Button("Concluir") { account.acknowledgeDeletion(); finish() }
        } message: { Text($0.message(english: false) ?? "O login com a Apple foi revogado.") }
        .alert("Tudo apagado", isPresented: $erased) { Button("Concluir", action: finish) }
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
            do { try app.eraseEverything(); erased = true } catch { problem = "Não consegui apagar tudo. Tente de novo." }
            return
        }
        Task {
            await account.delete()
            if account.deletion != nil { Haptics.success() }
        }
    }
}
