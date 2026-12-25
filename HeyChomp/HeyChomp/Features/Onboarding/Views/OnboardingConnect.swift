import SwiftUI

/// Última missão: entrar em pelo menos uma IA. Sem isso a equipe não tem com o que responder.
struct OnboardingConnect: View {
    @ObservedObject var model: ProvidersViewModel
    let en: Bool
    private static let tools: [(id: ProviderID, mark: AIProvider, site: String)] = [
        (.claudeCode, .claude, "https://claude.com/claude-code"),
        (.codex, .codex, "https://openai.com/codex"),
        (.antigravity, .antigravity, "https://antigravity.google"),
    ]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Self.tools, id: \.id) { tool in
                if tool.id != Self.tools[0].id { Rectangle().fill(CompanionStyle.edge.opacity(0.08)).frame(height: 1) }
                row(tool.id, tool.mark, tool.site)
            }
        }
        .padding(.horizontal, 16)
        .background(CompanionStyle.edge.opacity(0.03), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.08), lineWidth: 0.5) }
        // Quem instalou o programa e voltou não precisa procurar um botão.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await model.load(again: true) } }
    }
    private func row(_ id: ProviderID, _ mark: AIProvider, _ site: String) -> some View {
        let found = model.rows.first { $0.id == id }, ready = found.map(OnboardingViewModel.answers) == true
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                ProviderMark(provider: mark, size: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: TurnRunner.providerName(id)).font(.system(size: 14, weight: .medium))
                    Text(verbatim: status(id, found, ready)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(2)
                }
                Spacer(minLength: 8)
                if model.signingIn == id {
                    ProgressView().controlSize(.small)
                    Button(en ? "Cancel" : "Cancelar") { model.cancelSignIn() }.buttonStyle(IslandActionStyle())
                } else if ready {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(CompanionStyle.accent).accessibilityHidden(true)
                } else if found?.canSignIn == true {
                    Button(en ? "Sign in" : "Entrar") { Task { await model.signIn(id) } }.buttonStyle(IslandActionStyle(primary: true)).disabled(model.signingIn != nil)
                        .accessibilityLabel(en ? "Sign in to \(TurnRunner.providerName(id))" : "Entrar em \(TurnRunner.providerName(id))")
                } else if found?.state == ProvidersViewModel.state(.notInstalled), let url = URL(string: site) {
                    Link(destination: url) { Text(en ? "Get it" : "Baixar").font(.system(size: 13)) }
                } else if model.rows.isEmpty { ProgressView().controlSize(.small) }
            }
        }.frame(minHeight: 58)
    }
    private func status(_ id: ProviderID, _ row: ProviderRow?, _ ready: Bool) -> String {
        if model.signingIn == id { return en ? "Finish signing in in the browser. The app never sees your password." : "Termine de entrar no navegador. O app não vê a sua senha." }
        if ready { return en ? "Connected" : "Conectado" }
        if let failed = model.signInMessage[id] { return failed }
        guard let row else { return en ? "Looking…" : "Procurando…" }
        if row.canSignIn { return en ? "Uses the subscription you already have" : "Usa a assinatura que você já tem" }
        return row.state
    }
}
