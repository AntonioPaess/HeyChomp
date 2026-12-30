import SwiftUI

/// Um PR com o que mudou, e o botão que manda a Ada revisar pelo Mac.
struct PullSheet: View {
    let pull: CloudBoard.Pull
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var problem = false
    private var reachesMac: Bool { app.goesToMac("", .agent(.ada)) }

    var body: some View {
        let en = AppLanguage.english, ci = PullAsk.ci(pull.ci, en), failed = ["FAILURE", "ERROR"].contains(pull.ci.uppercased())
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(pull.title).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                    Text(["\(pull.repository) #\(pull.number)", pull.author, pull.updatedAt.map { Clock.ago($0, now: .now) }].compactMap(\.self).joined(separator: " · ")).font(.footnote).foregroundStyle(Palette.muted)
                }
                VStack(spacing: 10) {
                    if let added = pull.added, let removed = pull.removed { ValueRow(title: tr("Mudança", "Change"), value: "+\(added)  −\(removed)" + (pull.files.map { " " + tr("em \($0) arquivos", "in \($0) files") } ?? "")) }
                    ValueRow(title: tr("Testes", "Checks"), value: ci ?? tr("sem testes", "none"), tint: failed ? Palette.destructive : Palette.ink)
                    ValueRow(title: tr("Revisão", "Review"), value: pull.draft ? tr("rascunho", "draft") : pull.asksMe ? tr("esperando você", "waiting for you") : PullAsk.review(state: pull.review, en) ?? tr("não pedida", "not asked"), tint: pull.asksMe ? Palette.accent : Palette.ink)
                }
                .card()
                if let branch = pull.branch, let base = pull.base { Text(branch + " → " + base).font(.footnote.monospaced()).foregroundStyle(Palette.muted).textSelection(.enabled) }
                if let about = pull.about { Text(about).font(.callout).foregroundStyle(Palette.muted).textSelection(.enabled) }
                Button(tr("Pedir revisão à Ada", "Ask Ada to review")) {
                    if app.send(PullAsk.review(pull.repository, pull.number, en), to: .agent(.ada)) { dismiss(); router.push(.chat(.agent(.ada))) } else { problem = true }
                }
                .buttonStyle(.chompLarge).disabled(!reachesMac)
                if problem { Text(tr("A Ada está respondendo outro pedido. Tente quando ela terminar.", "Ada is answering another request. Try again when she's done.")).font(.footnote).foregroundStyle(Palette.warning) }
                Button(tr("Abrir no GitHub", "Open on GitHub")) { if let url = URL(string: pull.url), url.scheme == "https" { openURL(url) } }.buttonStyle(.chompLargeNeutral)
                Text(reachesMac ? tr("Ela lê as mudanças pelo Mac e responde na conversa. Não publica nada no GitHub.", "She reads the changes through your Mac and answers in chat. She publishes nothing on GitHub.") : tr("A revisão precisa do Mac, que é quem lê o GitHub. Ligue o iCloud nos dois.", "The review needs your Mac, which reads GitHub. Turn iCloud on in both.")).font(.footnote).foregroundStyle(Palette.muted)
            }
            .padding(Metrics.screenPadding).padding(.top, 14)
        }
        .screen().presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
}
