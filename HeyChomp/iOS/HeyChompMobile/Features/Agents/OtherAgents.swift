import SwiftUI

/// Chomp: recebe os pedidos e passa para quem entende. Os números vêm das conversas de verdade.
struct ChompView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        let today = app.archive.handoffs.filter { Calendar.current.isDateInToday($0.date) }
        let week = Dictionary(grouping: app.archive.handoffs.filter { Date.now.timeIntervalSince($0.date) < 7 * 86_400 }, by: \.agent).mapValues(\.count)
        let ranked = week.sorted { ($1.value, $0.key.name) < ($0.value, $1.key.name) }
        ScreenScroll {
            AgentHeader(agent: .chomp)
            AskBar(agent: .chomp)
            HStack(spacing: Metrics.spacing) {
                StatCard(label: "Repassados hoje", value: "\(today.count)", detail: today.isEmpty ? "nenhum ainda" : "para \(Set(today.map(\.agent)).count == 1 ? "1 agente" : "\(Set(today.map(\.agent)).count) agentes")")
                StatCard(label: "Esperando você", value: "\(app.waiting.count)", detail: app.waiting.isEmpty ? "nada" : Set(app.waiting.map(\.action.agent.name)).sorted().joined(separator: ", "))
            }
            .fixedSize(horizontal: false, vertical: true)
            if !ranked.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    CardTitle(title: "Quem cuidou do quê", trailing: "7 dias")
                    ForEach(ranked, id: \.key) { agent, count in
                        HStack(spacing: 12) {
                            Text(agent.name).font(.subheadline).foregroundStyle(Palette.muted).frame(width: 56, alignment: .leading)
                            ProgressTrack(progress: Double(count) / Double(ranked[0].value), tint: agent.tint)
                            Text("\(count)").font(.subheadline).monospacedDigit()
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .card()
                VStack(alignment: .leading, spacing: 4) {
                    CardTitle(title: "Últimos repasses")
                    ForEach(app.archive.handoffs.suffix(5).reversed()) { item in ValueRow(title: item.text, detail: "\(item.agent.name) · \(ConversationsView.stamp(item.date))").lineLimit(1) }
                }
                .card()
            }
            Button { router.push(.mac) } label: { ValueRow(title: "No Mac", detail: "Tarefas de código, arquivos e janelas", value: "em breve", tint: Palette.muted, opens: true).card() }.buttonStyle(.hapticPlain)
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Ada: no iPhone só conversa. O trabalho de código roda no Mac.
struct AdaView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        ScreenScroll {
            AgentHeader(agent: .ada)
            EmptyCard(title: "O código roda no Mac", text: "PRs, testes e o uso de Codex e Claude aparecem no HeyChomp do Mac. Ver tudo daqui depende da ligação com o Mac, em breve.")
            VStack(alignment: .leading, spacing: 6) {
                CardTitle(title: "Aqui ela já responde")
                Text("Explica conceito, revisa um trecho que você colar e escreve funções curtas, com o modelo da Apple no próprio iPhone.").font(.subheadline).foregroundStyle(Palette.muted)
            }
            .card()
            AskBar(agent: .ada)
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Toni: prepara ligação, mensagem e busca. Quem conclui é sempre a pessoa.
struct ToniView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    private var actions: [ProposedAction] {
        app.archive.conversations.flatMap(\.messages).sorted { $0.date > $1.date }.flatMap(\.actions).filter { $0.agent == .toni }
    }

    var body: some View {
        let waiting = actions.filter { $0.state == .waiting }, done = actions.filter { $0.state == .done }
        ScreenScroll {
            AgentHeader(agent: .toni)
            ForEach(waiting) { ActionCard(action: $0) }
            if !done.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    CardTitle(title: "Feito com você")
                    ForEach(done.prefix(8)) { ValueRow(title: $0.title, detail: $0.doneText).lineLimit(2) }
                }
                .card()
            }
            if actions.isEmpty {
                EmptyCard(title: "Peça uma mão", text: "Ele procura um lugar no Mapas, escreve uma mensagem para o WhatsApp ou prepara uma ligação. Sempre mostra antes, e quem envia é você.", action: "Falar com o Toni") { router.push(.chat(.agent(.toni))) }
            }
            AskBar(agent: .toni)
            Text("Pedir comida, comprar e reservar sozinho: em breve.").font(.footnote).foregroundStyle(Palette.muted)
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}
