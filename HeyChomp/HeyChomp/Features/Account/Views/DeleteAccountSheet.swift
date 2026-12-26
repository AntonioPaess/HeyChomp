import SwiftUI

/// Typed confirmation, then Apple's own confirmation, then the app quits to finish.
struct DeleteAccountSheet: View {
    let en: Bool
    let model: AccountViewModel
    @State private var typed = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let deletion = model.deletion { finished(deletion) } else { confirmation }
        }
        .padding(24)
        .frame(width: 420)
        .interactiveDismissDisabled(model.isDeleting || model.deletion != nil)
    }

    @ViewBuilder private var confirmation: some View {
        let word = AccountViewModel.confirmationWord(english: en)
        Text(en ? "Delete your account?" : "Apagar sua conta?").font(.system(size: 18, weight: .medium))
        VStack(alignment: .leading, spacing: 8) {
            Text(en ? "This deletes from this Mac:" : "Isto apaga deste Mac:")
            line(en ? "Conversations, results, tasks and routines" : "Conversas, resultados, tarefas e rotinas", "bubble.left")
            line(en ? "Reminders, clipboard history and the shelf list" : "Lembretes, histórico da área de transferência e a lista da estante", "bell")
            line(en ? "Your name, e-mail and the connection to GitHub" : "Seu nome, seu e-mail e a conexão com o GitHub", "person.crop.circle")
            Text(en ? "Your files stay where they are. HeyChomp revokes the login with Apple and quits to finish. This cannot be undone."
                    : "Seus arquivos continuam onde estão. O HeyChomp revoga o login com a Apple e fecha para concluir. Não dá para desfazer.")
        }
        .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)

        VStack(alignment: .leading, spacing: 6) {
            Text(en ? "Type \(word) to confirm" : "Digite \(word) para confirmar").font(.system(size: 13, weight: .medium))
            TextField(word, text: $typed).textFieldStyle(.roundedBorder).focused($focused).disabled(model.isDeleting)
                .accessibilityLabel(en ? "Type \(word) to confirm" : "Digite \(word) para confirmar")
        }
        if let issue = model.issue {
            Text(issue.message(english: en)).font(.system(size: 12)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        }
        HStack {
            Spacer()
            Button(en ? "Cancel" : "Cancelar") { dismiss() }.keyboardShortcut(.cancelAction).disabled(model.isDeleting)
            Button(model.isDeleting ? (en ? "Deleting…" : "Apagando…") : (en ? "Delete account" : "Apagar conta"), role: .destructive) {
                Task { await model.delete() }
            }
            .buttonStyle(.borderedProminent).tint(.red)
            .disabled(model.isDeleting || !AccountViewModel.confirms(typed, english: en))
        }
        .onAppear { focused = true }
    }

    @ViewBuilder private func finished(_ deletion: AccountViewModel.Deletion) -> some View {
        Text(en ? "Account deleted" : "Conta apagada").font(.system(size: 18, weight: .medium))
        Text([deletion.message(english: en),
              en ? "HeyChomp now quits to remove what is saved on this Mac." : "O HeyChomp fecha agora para remover o que está salvo neste Mac."]
            .compactMap { $0 }.joined(separator: "\n\n"))
            .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
        HStack {
            Spacer()
            Button(en ? "Quit HeyChomp" : "Fechar o HeyChomp") { NSApp.terminate(nil) }
                .buttonStyle(CompanionButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
        }
    }

    private func line(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol).labelStyle(.titleAndIcon)
    }
}
