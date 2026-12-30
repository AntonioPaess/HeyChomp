import SwiftUI

/// O Cofre visto do iPhone: o que está ligado, quem alcança o quê e o que a equipe mexeu. Senhas e documentos
/// ficam no Mac e não vêm para cá.
struct VaultView: View {
    @Environment(AppModel.self) private var app
    @State private var showsAll = false
    private var vault: CloudBoard.Vault? { app.board?.vault }

    var body: some View {
        ScreenScroll {
            Text(tr("Cofre", "Vault")).font(Typography.title).accessibilityAddTraits(.isHeader)
            Text(tr("Suas senhas e documentos ficam cifrados no Mac e só abrem lá, com o Touch ID. Nenhum agente lê o que está guardado, e nada disso passa pelo iCloud.", "Your passwords and documents stay encrypted on the Mac and only open there, with Touch ID. No agent reads what is kept, and none of it goes through iCloud.")).font(.footnote).foregroundStyle(Palette.muted)
            if let vault {
                accounts(vault)
                reach(vault)
                accesses(vault)
                if let board = app.board { Text(tr("Segundo o \(board.mac), \(Clock.day(board.date)) às \(Clock.time(board.date)).", "According to \(board.mac), \(Clock.day(board.date)) at \(Clock.time(board.date)).")).font(.footnote).foregroundStyle(Palette.muted) }
            } else {
                EmptyCard(title: tr("Ainda sem notícia do Mac", "No word from your Mac yet"), text: tr("Abra o HeyChomp no Mac, com o iCloud ligado nos dois. As contas e os acessos aparecem aqui.", "Open HeyChomp on your Mac, with iCloud on in both. Accounts and accesses show up here."))
            }
        }
    }

    private func accounts(_ vault: CloudBoard.Vault) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(title: tr("Contas ligadas", "Linked accounts"), trailing: "\(vault.accounts.count)")
            if vault.accounts.isEmpty { Text(tr("Nenhuma. Ligue uma IA nos Ajustes do Mac.", "None. Connect an AI in the Mac's Settings.")).font(.footnote).foregroundStyle(Palette.muted) }
            ForEach(vault.accounts) { item in
                ValueRow(title: item.id, detail: item.detail.flatMap { $0.isEmpty ? nil : $0 }, value: item.who.flatMap(Agent.init(rawValue:))?.name ?? tr("equipe toda", "whole team"), tint: Palette.muted)
            }
        }
        .card()
    }

    private func reach(_ vault: CloudBoard.Vault) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(title: tr("Quem alcança o quê", "Who reaches what"))
            line(tr("Senhas e documentos", "Passwords and documents"), .init(id: "vault", who: [], asks: []))
            ForEach(vault.reaches) { line(Self.title($0.id), $0) }
            Text(tr("Para mudar, abra o Cofre no Mac.", "To change this, open the Vault on your Mac.")).font(.footnote).foregroundStyle(Palette.muted)
        }
        .card()
    }

    private func line(_ title: String, _ reach: CloudBoard.Vault.Reach) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.callout)
            Spacer(minLength: 8)
            if reach.who.isEmpty, reach.asks.isEmpty { Text(tr("ninguém", "nobody")).font(.subheadline).foregroundStyle(Palette.muted) }
            faces(reach.who)
            if !reach.asks.isEmpty { Text(tr("pede", "asks")).font(.footnote).foregroundStyle(Palette.muted); faces(reach.asks).opacity(0.6) }
        }
        .frame(minHeight: 30).accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): " + (reach.who.isEmpty && reach.asks.isEmpty ? tr("ninguém", "nobody") : (reach.who.map(Self.name) + reach.asks.map { Self.name($0) + " " + tr("pede antes", "asks first") }).joined(separator: ", ")))
    }
    private func faces(_ who: [String]) -> some View { HStack(spacing: -8) { ForEach(who, id: \.self) { WhoFace(who: $0, size: 26) } } }
    private static func name(_ who: String) -> String { Agent(rawValue: who)?.name ?? who }

    private static func title(_ id: String) -> String {
        switch id {
        case "money": tr("Finanças", "Finances")
        case "health": tr("Saúde e foco", "Health and focus")
        case "calendar": tr("Agenda", "Calendar")
        case "screen": tr("Tela", "Screen")
        default: "GitHub"
        }
    }

    private func accesses(_ vault: CloudBoard.Vault) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(title: tr("Últimos acessos", "Latest accesses"), trailing: tr("\(vault.today) hoje", "\(vault.today) today"))
            if vault.accesses.isEmpty { Text(tr("Cada arquivo, comando ou evento em que a equipe mexer no Mac aparece aqui.", "Every file, command or event the team touches on the Mac shows up here.")).font(.footnote).foregroundStyle(Palette.muted) }
            ForEach(showsAll ? vault.accesses : Array(vault.accesses.prefix(5))) { item in
                FaceRow(title: item.text ?? tr("guardado só no Mac", "kept on the Mac only"),
                        detail: item.name + " · " + (item.answer == "denied" ? tr("não foi permitido", "not allowed") : item.answer == "person" ? tr("você permitiu", "you allowed it") : tr("já liberado por você", "already allowed by you")),
                        value: Calendar.current.isDateInToday(item.date) ? Clock.time(item.date) : Clock.day(item.date)) { WhoFace(who: item.who) }
            }
            if vault.accesses.count > 5 { Button(showsAll ? tr("Ver menos", "Show less") : tr("Ver mais", "Show more")) { showsAll.toggle() }.font(.subheadline).foregroundStyle(Palette.accent).frame(minHeight: 44).buttonStyle(.hapticPlain) }
        }
        .card()
    }
}
