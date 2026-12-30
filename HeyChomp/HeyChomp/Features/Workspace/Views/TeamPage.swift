import SwiftUI

/// Equipe: seis cartões iguais, com o que cada um faz agora e um número real do dia.
struct TeamPage: View {
    @ObservedObject var notch: NotchWidgetViewModel
    @ObservedObject var chat: LocalChatViewModel
    @ObservedObject var finance = FinanceViewModel.shared
    let en: Bool
    let open: (LocalChatPersona) -> Void
    let talk: (LocalChatPersona) -> Void
    @EnvironmentObject private var assistant: AssistantViewModel
    @EnvironmentObject private var codex: CodexUsageViewModel
    @Environment(\.pageHeight) private var pageHeight
    @EnvironmentObject private var preferences: CompanionPreferences
    private var animates: Bool { preferences.characterMotion && !preferences.usesReducedMotion }
    @State private var hovered: LocalChatPersona?
    private var cardHeight: CGFloat { min(340, max(270, (PageGrid.body(pageHeight) - 14) / 2)) }
    private var face: CGFloat { min(150, cardHeight - 166) }
    static let order: [LocalChatPersona] = [.sig, .rita, .ada, .gantt, .elinor, .toni]

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
            ForEach(Array(Self.order.enumerated()), id: \.element) { index, person in card(person).cascade(index) }
        }.task { notch.updateSnapshot() }
    }

    private func card(_ person: LocalChatPersona) -> some View {
        let work = notch.snapshot.works.first { $0.persona == person }
        let asks = notch.snapshot.approvals.contains { $0.persona == person }
        return Button { open(person) } label: {
            VStack(spacing: 6) {
                IslandActor(persona: person, animation: asks ? .approval : work != nil ? .working : hovered == person ? .hello : .idle, size: face, animates: animates).padding(.bottom, 4)
                Text(verbatim: person.title).font(.system(size: 18, weight: .medium))
                Text(verbatim: CompanionTeamCopy.short(person, en: en)).font(.system(size: 12.5)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                status(work, asks: asks).padding(.top, 4)
                Spacer(minLength: 10)
                ZStack {
                    Text(verbatim: fact(person)).font(.system(size: 12.5)).monospacedDigit().lineLimit(1).opacity(hovered == person ? 0 : 1)
                    if hovered == person {
                        Button { talk(person) } label: { Text(en ? "Chat with \(person.title)" : "Conversar com \(person.title)") }.buttonStyle(IslandActionStyle(height: 28))
                    }
                }.frame(height: 28)
            }
            .padding(18).frame(maxWidth: .infinity).frame(height: cardHeight).dashCard()
            .overlay { if hovered == person { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.24), lineWidth: 1) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale()).focusEffectDisabled().onHover { hovered = $0 ? person : hovered == person ? nil : hovered }
        .accessibilityLabel("\(person.title), \(CompanionTeamCopy.short(person, en: en)), \(fact(person))")
        .contextMenu { Button(en ? "Chat" : "Conversar") { talk(person) }; Button(en ? "Open board" : "Abrir quadro") { open(person) } }
    }

    private func status(_ work: IslandWork?, asks: Bool) -> some View {
        HStack(spacing: 6) {
            if work != nil { Circle().fill(CompanionStyle.accent).frame(width: 6, height: 6) }
            Text(verbatim: asks ? (en ? "Waiting for you" : "Esperando você") : work?.detail ?? (en ? "Free" : "Livre")).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                .foregroundStyle(work != nil && !asks ? CompanionStyle.accent : asks ? CompanionStyle.ink : CompanionStyle.muted)
        }.padding(.horizontal, 10).frame(height: 24).background(CompanionStyle.edge.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous)).frame(maxWidth: 210)
    }

    /// Uma linha verdadeira por pessoa; sem dado, diz o que falta.
    private func fact(_ person: LocalChatPersona) -> String {
        switch person {
        case .sig:
            let done = TodayNumbers.delivered(notch.spatialAssistant.taskJournal.tasks).last ?? 0
            return en ? "Today: \(done) delivered" : "Hoje: \(done) \(done == 1 ? "entrega" : "entregas")"
        case .rita: return (en ? "Focus today: " : "Foco hoje: ") + TodayNumbers.duration(assistant.focusLog.lastDays(1).last?.minutes ?? 0)
        case .ada:
            guard let used = codex.bucket?.secondary?.usedPercent ?? codex.bucket?.primary?.usedPercent else { return en ? "Codex not connected" : "Codex não conectado" }
            return (en ? "Codex quota: " : "Cota do Codex: ") + "\(Int(used.rounded()))%"
        case .gantt:
            guard notch.calendar.accessState == .fullAccess else { return en ? "Calendar not connected" : "Agenda não liberada" }
            guard let event = notch.calendar.nextEvent else { return en ? "Nothing on the calendar" : "Nada na agenda" }
            return (en ? "Next: " : "Próximo: ") + event.startDate.formatted(.dateTime.hour().minute()) + " " + event.title
        case .elinor:
            guard !finance.book.isEmpty else { return en ? "No statement yet" : "Nenhum extrato ainda" }
            return (en ? "Month: " : "Mês: ") + Money.text(FinanceSummary(book: finance.book, english: en).spentThisMonth) + (en ? " spent" : " gastos")
        case .toni:
            let count = chat.conversations.filter { $0.persona == .toni }.count
            return count == 0 ? (en ? "No conversations yet" : "Nenhuma conversa ainda") : en ? "\(count) \(count == 1 ? "conversation" : "conversations")" : "\(count) \(count == 1 ? "conversa" : "conversas")"
        }
    }
}
