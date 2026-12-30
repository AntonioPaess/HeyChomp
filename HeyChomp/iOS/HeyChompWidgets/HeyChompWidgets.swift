import ActivityKit
import SwiftUI
import WidgetKit

@main
struct HeyChompWidgetBundle: WidgetBundle {
    var body: some Widget {
        AgendaWidget()
        FocusWidget()
        MoneyWidget()
        RequestsWidget()
        ChompWidget()
        TeamWidget()
        ProjectWidget()
        UsageWidget()
        FocusLiveActivity()
    }
}

/// Lê o resumo que o app salvou. O widget não calcula nem inventa nada.
struct SnapshotEntry: TimelineEntry {
    let date: Date
    /// `nil`: o app ainda não foi aberto.
    let snapshot: TeamSnapshot?
}

struct SnapshotProvider: TimelineProvider {

    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: .now, snapshot: nil) }
    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) { completion(SnapshotEntry(date: .now, snapshot: JSONFile<TeamSnapshot>("resumo", shared: true).load())) }

    /// Uma entrada a cada mudança conhecida: fim do foco, começo e fim de cada evento.
    /// Antes, pergunta ao iCloud se o Mac contou algo que o app ainda não viu.
    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        nonisolated(unsafe) let done = completion
        Task { done(Self.timeline(await MacReader.snapshot())) }
    }
    private static func timeline(_ snapshot: TeamSnapshot?) -> Timeline<SnapshotEntry> {
        let first = SnapshotEntry(date: .now, snapshot: snapshot), now = first.date
        let changes = (first.snapshot.map { snapshot in snapshot.events.flatMap { [$0.start, $0.end] } + [snapshot.focus.endsAt, snapshot.macAt?.addingTimeInterval(45 * 60)].compactMap { $0 } } ?? [])
            + [Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime)].compactMap { $0 }
        let entries = Set(changes.filter { $0 > now }).sorted().prefix(20).map { SnapshotEntry(date: $0, snapshot: first.snapshot) }
        return Timeline(entries: [first] + entries, policy: .after(now.addingTimeInterval(MacReader.pause(snapshot))))
    }
}

private func link(_ agent: Agent) -> URL { URL(string: "heychomp://agente/\(agent.rawValue)")! }

private struct NeedsApp: View {
    var text = tr("Abra o HeyChomp", "Open HeyChomp")
    var body: some View { Text(text).font(.footnote).foregroundStyle(Palette.muted) }
}

private struct Track: View {
    let progress: Double
    var body: some View {
        Capsule().fill(Palette.track).frame(height: 5).overlay(alignment: .leading) {
            GeometryReader { area in Capsule().fill(Palette.accent).frame(width: area.size.width * min(1, max(0, progress))) }
        }
    }
}

extension View {
    func dark(_ url: URL) -> some View {
        widgetURL(url).containerBackground(for: .widget) { ZStack { Color.black; Palette.glass } }.foregroundStyle(Palette.ink).environment(\.colorScheme, .dark)
    }
}

// MARK: Agenda

struct AgendaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "agenda", provider: SnapshotProvider()) { AgendaContent(entry: $0).dark(link(.gantt)) }
            .configurationDisplayName(tr("Próximos", "Upcoming")).description(tr("Seus próximos compromissos, com o Gantt.", "Your next appointments, with Gantt."))
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

private struct AgendaContent: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let events = entry.snapshot?.events.filter { !$0.isAllDay && $0.end > entry.date } ?? [], next = events.first
        switch family {
        case .accessoryInline: Text(next.map { "\(when($0)) \($0.title)" } ?? tr("Sem compromissos", "Nothing scheduled"))
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(tr("Próximo", "Next")).font(.caption).foregroundStyle(.secondary)
                Text(next.map(when) ?? tr("Livre", "Free")).font(.headline)
                Text(next?.title ?? tr("nada em 14 dias", "nothing in 14 days")).font(.subheadline).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) { AgentAvatar(agent: .gantt, size: 30); Text(tr("Próximos", "Upcoming")).font(.subheadline.weight(.medium)) }
                if entry.snapshot == nil { NeedsApp() } else if events.isEmpty { NeedsApp(text: tr("Nada em 14 dias.", "Nothing in 14 days.")) }
                ForEach(events.prefix(3)) { event in
                    HStack(spacing: 10) {
                        Text(when(event)).font(.footnote).monospacedDigit().foregroundStyle(Palette.muted).frame(width: 74, alignment: .leading)
                        RoundedRectangle(cornerRadius: 2).fill(event == next ? Palette.accent : Palette.track).frame(width: 3, height: 18)
                        Text(event.title).font(.subheadline).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 2) {
                AgentAvatar(agent: .gantt, size: 34)
                Spacer()
                if let next {
                    Text(Calendar.current.isDate(next.start, inSameDayAs: entry.date) ? tr("Próximo", "Next") : Clock.relative(next.start, now: entry.date)).font(.footnote).foregroundStyle(Palette.muted)
                    Text(Clock.time(next.start)).font(.title.weight(.light)).monospacedDigit()
                    Text(next.title).font(.footnote).lineLimit(2)
                } else { NeedsApp(text: entry.snapshot == nil ? tr("Abra o HeyChomp", "Open HeyChomp") : tr("Nada em 14 dias.", "Nothing in 14 days.")) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func when(_ event: DayEvent) -> String {
        Calendar.current.isDate(event.start, inSameDayAs: entry.date) ? Clock.time(event.start) : Clock.relative(event.start, now: entry.date)
    }
}

// MARK: Foco

struct FocusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "foco", provider: SnapshotProvider()) { FocusContent(entry: $0).dark(link(.rita)) }
            .configurationDisplayName(tr("Foco", "Focus")).description(tr("O foco de hoje, com a Rita.", "Today's focus, with Rita."))
            .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

private struct FocusContent: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        var focus = entry.snapshot?.focus ?? FocusTimer()
        let _ = focus.settle(at: entry.date)
        let minutes = focus.minutes(on: entry.date, now: entry.date), goal = Double(minutes) / Double(max(1, focus.dailyGoal))
        if family == .accessoryCircular {
            Gauge(value: min(1, goal)) { Text(tr("foco", "focus")) } currentValueLabel: { Text("\(minutes)") }.gaugeStyle(.accessoryCircular)
        } else if family == .accessoryRectangular {
            VStack(alignment: .leading, spacing: 1) {
                Text(focus.endsAt == nil ? tr("Foco hoje", "Focus today") : tr("Foco agora", "Focus now")).font(.caption).foregroundStyle(.secondary)
                if let end = focus.endsAt, let start = focus.startedAt { Text(timerInterval: min(start, end)...end, countsDown: true).font(.headline).monospacedDigit() }
                else { Text(Clock.span(minutes: minutes)).font(.headline) }
                Gauge(value: min(1, goal)) { EmptyView() }.gaugeStyle(.accessoryLinearCapacity)
            }.frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                AgentAvatar(agent: .rita, size: 34)
                Spacer()
                if let end = focus.endsAt, let start = focus.startedAt {
                    Text(tr("Foco agora", "Focus now")).font(.footnote).foregroundStyle(Palette.muted)
                    Text(timerInterval: min(start, end)...end, countsDown: true).font(.title.weight(.light)).monospacedDigit()
                } else {
                    Text(focus.isPaused ? tr("Foco pausado", "Focus paused") : tr("Foco hoje", "Focus today")).font(.footnote).foregroundStyle(Palette.muted)
                    Text(focus.isPaused ? Clock.countdown(focus.remaining(at: entry.date)) : Clock.span(minutes: minutes)).font(.title.weight(.light)).monospacedDigit()
                }
                Track(progress: goal).padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: Dinheiro

struct MoneyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "dinheiro", provider: SnapshotProvider()) { MoneyContent(entry: $0).dark(link(.elinor)) }
            .configurationDisplayName(tr("Finanças", "Finances")).description(tr("Quanto está livre até o salário, com a Elinor.", "What is free until payday, with Elinor."))
            .supportedFamilies([.systemSmall])
    }
}

private struct MoneyContent: View {
    let entry: SnapshotEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            AgentAvatar(agent: .elinor, size: 34)
            Spacer()
            if let free = entry.snapshot?.freeUntilPayday { value(tr("Livre até o salário", "Free until payday"), free) }
            else if let spent = entry.snapshot?.spentToday { value(tr("Gasto hoje", "Spent today"), spent) }
            else if let next = entry.snapshot?.nextPayment { Text(tr("A pagar", "Due")).font(.footnote).foregroundStyle(Palette.muted); Text(next).font(.subheadline) }
            else { NeedsApp(text: entry.snapshot == nil ? tr("Abra o HeyChomp", "Open HeyChomp") : tr("Importe um extrato no app.", "Import a statement in the app.")) }
            if let progress = entry.snapshot?.budgetProgress { Track(progress: progress).padding(.top, 4) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Na tela bloqueada e no modo de espera o valor fica oculto.
        .privacySensitive()
    }

    @ViewBuilder private func value(_ title: String, _ text: String) -> some View {
        Text(title).font(.footnote).foregroundStyle(Palette.muted)
        Text(text).font(.title2.weight(.light)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
    }
}

// MARK: Precisa de você

struct RequestsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "pedidos", provider: SnapshotProvider()) { RequestsContent(entry: $0).dark(URL(string: "heychomp://hoje")!) }
            .configurationDisplayName(tr("Precisa de você", "Needs you")).description(tr("O que a equipe está esperando você decidir.", "What the team is waiting for you to decide."))
            .supportedFamilies([.systemMedium])
    }
}

private struct RequestsContent: View {
    let entry: SnapshotEntry

    var body: some View {
        let requests = entry.snapshot?.requests ?? []
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text(tr("Precisa de você", "Needs you")).font(.subheadline.weight(.medium)); Spacer(); if !requests.isEmpty { Text("\(requests.count)").font(.footnote).foregroundStyle(Palette.muted) } }
            if requests.isEmpty { NeedsApp(text: entry.snapshot == nil ? tr("Abra o HeyChomp", "Open HeyChomp") : tr("Nada esperando você.", "Nothing waiting for you.")) }
            ForEach(requests.prefix(2)) { item in
                HStack(spacing: 10) {
                    AgentAvatar(agent: item.agent, size: 32)
                    VStack(alignment: .leading, spacing: 0) { Text(item.title).font(.subheadline); Text(item.detail).font(.caption).foregroundStyle(Palette.muted).lineLimit(1) }
                    Spacer()
                    Text(tr("Ver", "View")).font(.footnote).foregroundStyle(Palette.accent)
                }
            }
            Spacer(minLength: 0)
        }
        .privacySensitive()
    }
}

// MARK: Falar com o Chomp

struct ChompWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "chomp", provider: SnapshotProvider()) { _ in ChompContent().dark(URL(string: "heychomp://conversa/chomp")!) }
            .configurationDisplayName(tr("Falar com o Chomp", "Talk to Chomp")).description(tr("Abre a conversa.", "Opens the chat."))
            .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

private struct ChompContent: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .accessoryCircular { Image(decorative: Agent.chomp.face).resizable().scaledToFit().padding(8) }
        else { VStack(spacing: 10) { Image(decorative: Agent.chomp.figure).resizable().scaledToFit().frame(width: 76); Text(tr("Falar com o Chomp", "Talk to Chomp")).font(.footnote) } }
    }
}

// MARK: Equipe

/// O que o Mac contou por último. A hora aparece porque o iOS decide quando atualizar um widget.
struct TeamWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "equipe", provider: SnapshotProvider()) { TeamContent(entry: $0).dark(URL(string: "heychomp://hoje")!) }
            .configurationDisplayName(tr("Equipe", "Team")).description(tr("Quem está trabalhando no seu Mac e o que acabou de sair.", "Who is working on your Mac and what just came out."))
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

/// O rosto de quem fez: alguém da equipe, o bot do projeto, ou o Mac quando o iPhone não conhece quem foi.
private struct RowFace: View {
    let row: SnapshotRow
    let size: CGFloat
    var body: some View {
        if let agent = row.agent { AgentAvatar(agent: agent, size: size) }
        else if let bot = row.bot { BotFace(color: bot.color, trait: bot.trait, size: size) }
        else { Image(systemName: "desktopcomputer").font(.system(size: size * 0.5)).foregroundStyle(Palette.muted).frame(width: size, height: size) }
    }
}

private struct TeamContent: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        // Depois de 45 minutos sem notícia do Mac, ninguém aparece como trabalhando.
        let recent = entry.snapshot?.macAt.map { entry.date.timeIntervalSince($0) < 45 * 60 } ?? false, working = recent ? entry.snapshot?.working ?? [] : [], latest = entry.snapshot?.latest ?? []
        let count = working.isEmpty ? tr("Todos livres", "Everyone is free") : working.count == 1 ? tr("1 trabalhando", "1 working") : tr("\(working.count) trabalhando", "\(working.count) working")
        if family == .accessoryRectangular {
            VStack(alignment: .leading, spacing: 1) {
                Text(tr("Equipe", "Team")).font(.caption).foregroundStyle(.secondary)
                Text(count).font(.headline)
                Text(working.first?.detail ?? latest.first?.detail ?? "").font(.subheadline).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading).privacySensitive()
        } else if entry.snapshot?.macAt == nil {
            VStack(alignment: .leading) { AgentAvatar(agent: .chomp, size: 34); Spacer(); NeedsApp(text: tr("Ligue o HeyChomp do Mac no app.", "Link HeyChomp on your Mac in the app.")) }.frame(maxWidth: .infinity, alignment: .leading)
        } else if family == .systemSmall {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: -8) { ForEach(Array((working.isEmpty ? latest : working).prefix(3).enumerated()), id: \.offset) { RowFace(row: $1, size: 34) } }
                Spacer()
                Text(count).font(.footnote).foregroundStyle(working.isEmpty ? Palette.muted : Palette.accent)
                Text((working.first ?? latest.first)?.detail ?? "").font(.subheadline).lineLimit(2)
                seen
            }.frame(maxWidth: .infinity, alignment: .leading).privacySensitive()
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack { Text(count).font(.subheadline.weight(.medium)); Spacer(); seen }
                ForEach(Array((working.isEmpty ? latest : working).prefix(2).enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 10) {
                        RowFace(row: row, size: 32)
                        VStack(alignment: .leading, spacing: 0) { Text(row.title).font(.subheadline); Text(row.detail).font(.caption).foregroundStyle(Palette.muted).lineLimit(1) }
                        Spacer(minLength: 0)
                        if !working.isEmpty { Circle().fill(Palette.accent).frame(width: 7, height: 7) }
                    }
                }
                Spacer(minLength: 0)
            }.privacySensitive()
        }
    }

    @ViewBuilder private var seen: some View {
        if let date = entry.snapshot?.macAt { Text(tr("visto ", "seen ") + (Calendar.current.isDate(date, inSameDayAs: entry.date) ? Clock.time(date) : Clock.day(date))).font(.caption2).foregroundStyle(Palette.muted) }
    }
}

// MARK: Uso de IA

struct UsageWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "uso", provider: SnapshotProvider()) { UsageContent(entry: $0).dark(URL(string: "heychomp://uso")!) }
            .configurationDisplayName(tr("Uso de IA", "AI usage")).description(tr("Gasto estimado em 7 dias e quanto já foi de cada cota.", "Estimated cost over 7 days and how much of each quota is used."))
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}

private struct UsageContent: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let limits = entry.snapshot?.aiLimits ?? []
        if family == .accessoryCircular {
            Gauge(value: min(1, max(0, limits.first?.part ?? 0))) { Text(tr("cota", "quota")) } currentValueLabel: { Text(limits.first.map { "\(Int(($0.part * 100).rounded()))" } ?? "–") }.gaugeStyle(.accessoryCircular)
        } else if entry.snapshot?.aiWeek == nil {
            VStack(alignment: .leading) { AgentAvatar(agent: .ada, size: 34); Spacer(); NeedsApp(text: tr("Ligue o HeyChomp do Mac no app.", "Link HeyChomp on your Mac in the app.")) }.frame(maxWidth: .infinity, alignment: .leading)
        } else if family == .systemSmall {
            VStack(alignment: .leading, spacing: 3) { AgentAvatar(agent: .ada, size: 34); Spacer(); spent; if let first = limits.first { gauge(first).padding(.top, 4) } }.frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 3) { AgentAvatar(agent: .ada, size: 34); Spacer(); spent }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 10) { ForEach(limits.prefix(3), id: \.title) { gauge($0) } }.frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder private var spent: some View {
        Text(tr("IA · 7 dias", "AI · 7 days")).font(.footnote).foregroundStyle(Palette.muted)
        Text(entry.snapshot?.aiWeek ?? "").font(.title2.weight(.light)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
    }
    private func gauge(_ item: SnapshotGauge) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text(item.title).lineLimit(1); Spacer(minLength: 4); Text("\(Int((item.part * 100).rounded()))%").monospacedDigit() }.font(.caption2).foregroundStyle(Palette.muted)
            Track(progress: item.part)
        }
    }
}

// MARK: Live Activity

struct FocusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivity.self) { context in
            HStack(spacing: 14) {
                AgentAvatar(agent: .rita, size: 46)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(title(context)).font(.callout)
                        Spacer()
                        remaining(context).font(.title2.weight(.light))
                    }
                    bar(context)
                }
            }
            .padding(16).foregroundStyle(Palette.ink).activityBackgroundTint(Palette.card).widgetURL(link(.rita))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { AgentAvatar(agent: .rita, size: 40) }
                DynamicIslandExpandedRegion(.center) { Text(title(context)).font(.callout) }
                DynamicIslandExpandedRegion(.trailing) { remaining(context).font(.title3).frame(maxWidth: 72) }
                DynamicIslandExpandedRegion(.bottom) { bar(context) }
            } compactLeading: { AgentAvatar(agent: .rita, size: 24, showsRing: false) } compactTrailing: {
                remaining(context).font(.footnote).foregroundStyle(Palette.accent).frame(maxWidth: 46)
            } minimal: { AgentAvatar(agent: .rita, size: 22) }
                .widgetURL(link(.rita))
        }
    }

    private func title(_ context: ActivityViewContext<FocusActivity>) -> String {
        context.isStale ? tr("Foco concluído", "Focus finished") : context.state.paused != nil ? tr("Foco pausado", "Focus paused") : tr("Foco de \(context.attributes.minutes) min", "\(context.attributes.minutes) min focus")
    }

    @ViewBuilder private func remaining(_ context: ActivityViewContext<FocusActivity>) -> some View {
        Group {
            if let paused = context.state.paused { Text(Clock.countdown(paused)) }
            else { Text(timerInterval: min(context.state.start, context.state.end)...context.state.end, countsDown: true) }
        }
        .monospacedDigit().multilineTextAlignment(.trailing)
    }

    @ViewBuilder private func bar(_ context: ActivityViewContext<FocusActivity>) -> some View {
        if let paused = context.state.paused { Track(progress: 1 - paused / Double(max(1, context.attributes.minutes * 60))) }
        else { ProgressView(timerInterval: min(context.state.start, context.state.end)...context.state.end, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() }).tint(Palette.accent) }
    }
}
