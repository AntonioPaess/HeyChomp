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
    private var entry: SnapshotEntry { SnapshotEntry(date: .now, snapshot: JSONFile<TeamSnapshot>("resumo", shared: true).load()) }

    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: .now, snapshot: nil) }
    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) { completion(entry) }

    /// Uma entrada a cada mudança conhecida: fim do foco, começo e fim de cada evento.
    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let first = entry, now = first.date
        let changes = (first.snapshot.map { snapshot in snapshot.events.flatMap { [$0.start, $0.end] } + [snapshot.focus.endsAt].compactMap { $0 } } ?? [])
            + [Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime)].compactMap { $0 }
        let entries = Set(changes.filter { $0 > now }).sorted().prefix(20).map { SnapshotEntry(date: $0, snapshot: first.snapshot) }
        completion(Timeline(entries: [first] + entries, policy: .after(now.addingTimeInterval(3600))))
    }
}

private func link(_ agent: Agent) -> URL { URL(string: "heychomp://agente/\(agent.rawValue)")! }

private struct NeedsApp: View {
    var text = "Abra o HeyChomp"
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

private extension View {
    func dark(_ url: URL) -> some View {
        widgetURL(url).containerBackground(Palette.card, for: .widget).foregroundStyle(Palette.ink).environment(\.colorScheme, .dark)
    }
}

// MARK: Agenda

struct AgendaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "agenda", provider: SnapshotProvider()) { AgendaContent(entry: $0).dark(link(.gantt)) }
            .configurationDisplayName("Próximos").description("Seus próximos compromissos, com o Gantt.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

private struct AgendaContent: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let events = entry.snapshot?.events.filter { !$0.isAllDay && $0.end > entry.date } ?? [], next = events.first
        switch family {
        case .accessoryInline: Text(next.map { "\(when($0)) \($0.title)" } ?? "Sem compromissos")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("Próximo").font(.caption).foregroundStyle(.secondary)
                Text(next.map(when) ?? "Livre").font(.headline)
                Text(next?.title ?? "nada em 14 dias").font(.subheadline).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) { AgentAvatar(agent: .gantt, size: 30); Text("Próximos").font(.subheadline.weight(.medium)) }
                if entry.snapshot == nil { NeedsApp() } else if events.isEmpty { NeedsApp(text: "Nada em 14 dias.") }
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
                    Text(Calendar.current.isDate(next.start, inSameDayAs: entry.date) ? "Próximo" : Clock.relative(next.start, now: entry.date)).font(.footnote).foregroundStyle(Palette.muted)
                    Text(Clock.time(next.start)).font(.title.weight(.light)).monospacedDigit()
                    Text(next.title).font(.footnote).lineLimit(2)
                } else { NeedsApp(text: entry.snapshot == nil ? "Abra o HeyChomp" : "Nada em 14 dias.") }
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
            .configurationDisplayName("Foco").description("O foco de hoje, com a Rita.")
            .supportedFamilies([.systemSmall, .accessoryCircular])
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
            Gauge(value: min(1, goal)) { Text("foco") } currentValueLabel: { Text("\(minutes)") }.gaugeStyle(.accessoryCircular)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                AgentAvatar(agent: .rita, size: 34)
                Spacer()
                if let end = focus.endsAt, let start = focus.startedAt {
                    Text("Foco agora").font(.footnote).foregroundStyle(Palette.muted)
                    Text(timerInterval: min(start, end)...end, countsDown: true).font(.title.weight(.light)).monospacedDigit()
                } else {
                    Text(focus.isPaused ? "Foco pausado" : "Foco hoje").font(.footnote).foregroundStyle(Palette.muted)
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
            .configurationDisplayName("Finanças").description("Quanto está livre até o salário, com a Elinor.")
            .supportedFamilies([.systemSmall])
    }
}

private struct MoneyContent: View {
    let entry: SnapshotEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            AgentAvatar(agent: .elinor, size: 34)
            Spacer()
            if let free = entry.snapshot?.freeUntilPayday { value("Livre até o salário", free) }
            else if let spent = entry.snapshot?.spentToday { value("Gasto hoje", spent) }
            else if let next = entry.snapshot?.nextPayment { Text("A pagar").font(.footnote).foregroundStyle(Palette.muted); Text(next).font(.subheadline) }
            else { NeedsApp(text: entry.snapshot == nil ? "Abra o HeyChomp" : "Importe um extrato no app.") }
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
            .configurationDisplayName("Precisa de você").description("O que a equipe está esperando você decidir.")
            .supportedFamilies([.systemMedium])
    }
}

private struct RequestsContent: View {
    let entry: SnapshotEntry

    var body: some View {
        let requests = entry.snapshot?.requests ?? []
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text("Precisa de você").font(.subheadline.weight(.medium)); Spacer(); if !requests.isEmpty { Text("\(requests.count)").font(.footnote).foregroundStyle(Palette.muted) } }
            if requests.isEmpty { NeedsApp(text: entry.snapshot == nil ? "Abra o HeyChomp" : "Nada esperando você.") }
            ForEach(requests.prefix(2)) { item in
                HStack(spacing: 10) {
                    AgentAvatar(agent: item.agent, size: 32)
                    VStack(alignment: .leading, spacing: 0) { Text(item.title).font(.subheadline); Text(item.detail).font(.caption).foregroundStyle(Palette.muted).lineLimit(1) }
                    Spacer()
                    Text("Ver").font(.footnote).foregroundStyle(Palette.accent)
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
            .configurationDisplayName("Falar com o Chomp").description("Abre a conversa.")
            .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

private struct ChompContent: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .accessoryCircular { Image(decorative: Agent.chomp.face).resizable().scaledToFit().padding(8) }
        else { VStack(spacing: 10) { Image(decorative: Agent.chomp.figure).resizable().scaledToFit().frame(width: 76); Text("Falar com o Chomp").font(.footnote) } }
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
        context.isStale ? "Foco concluído" : context.state.paused != nil ? "Foco pausado" : "Foco de \(context.attributes.minutes) min"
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
