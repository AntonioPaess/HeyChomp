import SwiftUI

/// Hoje: o próximo compromisso, o foco, o que espera a pessoa e quem está trabalhando.
struct TodayView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        TimelineView(.periodic(from: .now, by: app.focus.isRunning ? 1 : 30)) { context in
            ScreenScroll { content(now: context.date) }
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 0) {
                Text(now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(AppLanguage.locale)).capitalizedFirst)
                    .font(.subheadline).foregroundStyle(Palette.muted)
                Text(tr("Hoje", "Today")).font(Typography.title).accessibilityAddTraits(.isHeader)
            }
            Spacer()
            Button { router.push(.account) } label: { PersonBadge(name: app.userName) }
                .buttonStyle(.hapticPlain).accessibilityLabel(tr("Conta", "Account"))
        }

        HStack(spacing: Metrics.spacing) {
            Button { router.push(.agent(.gantt)) } label: { nextCard(now: now) }
            Button { router.push(.agent(.rita)) } label: { focusCard(now: now) }
        }
        .buttonStyle(.hapticPlain)
        .fixedSize(horizontal: false, vertical: true)

        if !app.waiting.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: tr("Precisa de você", "Needs you"), trailing: "\(app.waiting.count)")
                ForEach(app.waiting.prefix(4)) { item in
                    Button { router.sheet = .request(item.id) } label: {
                        HStack(spacing: 12) {
                            AgentAvatar(agent: item.action.agent, size: 36)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.action.verb).font(.callout)
                                Text(item.action.title).font(.footnote).foregroundStyle(Palette.muted).lineLimit(1)
                            }
                            Spacer()
                            Text(tr("Ver", "View")).font(.subheadline).foregroundStyle(Palette.accent)
                        }
                        .padding(.vertical, 4).contentShape(Rectangle())
                    }
                    .buttonStyle(.hapticPlain)
                }
            }
            .card()
        }

        if app.thinking != nil || app.focus.isActive || !app.macWork.isEmpty { working(now: now) }

        team

        if let money = moneyLine {
            Button { router.push(.agent(.elinor)) } label: {
                HStack(spacing: 12) {
                    AgentAvatar(agent: .elinor, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(money.0).font(.callout)
                        Text(money.1).font(.footnote).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                }
                .card()
            }
            .buttonStyle(.hapticPlain)
        }
    }

    private func nextCard(now: Date) -> some View {
        let next = app.agenda.events.first { !$0.isAllDay && $0.end > now }
        if !app.agenda.canReadCalendar { return StatCard(label: tr("Próximo", "Next"), value: tr("Agenda", "Calendar"), detail: tr("Libere o Calendário para o Gantt", "Allow Calendar for Gantt")) }
        guard let next else { return StatCard(label: tr("Próximo", "Next"), value: tr("Livre", "Free"), detail: tr("sem hora marcada", "nothing scheduled")) }
        let isToday = Calendar.current.isDate(next.start, inSameDayAs: now)
        return StatCard(label: next.start <= now ? tr("Agora", "Now") : isToday ? tr("Próximo", "Next") : Clock.relative(next.start, now: now).capitalizedFirst, value: Clock.time(next.start), detail: next.title)
    }

    private func focusCard(now: Date) -> some View {
        if app.focus.isActive {
            return StatCard(label: app.focus.isPaused ? tr("Foco pausado", "Focus paused") : tr("Foco agora", "Focus now"), value: Clock.countdown(app.focus.remaining(at: now)), progress: app.focus.progress(at: now))
        }
        let minutes = app.focus.minutes(on: now, now: now)
        return StatCard(label: tr("Foco", "Focus"), value: Clock.span(minutes: minutes), detail: tr("meta \(Clock.span(minutes: app.focus.dailyGoal))", "goal \(Clock.span(minutes: app.focus.dailyGoal))"), progress: Double(minutes) / Double(app.focus.dailyGoal))
    }

    private func working(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(title: tr("Trabalhando", "Working"))
            if let kind = app.thinking {
                Button { router.push(.chat(kind)) } label: {
                    row(face: AnyView(SpeakerFace(kind: app.thinkingAgent.map { .agent($0) } ?? kind, size: 36)), title: tr("\(app.thinkingAgent?.name ?? app.title(of: kind)) · respondendo", "\(app.thinkingAgent?.name ?? app.title(of: kind)) · answering"), value: tr("agora", "now"))
                }
            }
            ForEach(app.macWork.sorted { $0.value.ask.date < $1.value.ask.date }, id: \.key) { kind, work in
                Button { router.push(.chat(kind)) } label: {
                    row(face: AnyView(SpeakerFace(kind: kind, size: 36)), title: app.title(of: kind), value: work.permits.isEmpty ? work.reply?.step ?? tr("no Mac", "on the Mac") : tr("precisa de você", "needs you"))
                }
            }
            if app.focus.isActive {
                Button { router.push(.agent(.rita)) } label: {
                    row(face: AnyView(AgentAvatar(agent: .rita, size: 36)), title: tr("Rita · foco de \(app.focus.minutes) min", "Rita · \(app.focus.minutes) min focus"), value: Clock.countdown(app.focus.remaining(at: now)))
                }
            }
        }
        .buttonStyle(.hapticPlain)
        .card()
    }

    private func row(face: AnyView, title: String, value: String) -> some View {
        HStack(spacing: 12) {
            face
            Text(title).font(.callout)
            Spacer()
            Text(value).font(.subheadline).monospacedDigit().foregroundStyle(Palette.muted)
        }
        .padding(.vertical, 4).contentShape(Rectangle())
    }

    private var team: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardTitle(title: tr("Equipe", "Team"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 16) {
                ForEach(Agent.allCases) { agent in
                    Button { router.push(.agent(agent)) } label: {
                        VStack(spacing: 6) {
                            AgentAvatar(agent: agent, size: 62)
                            Text(agent.name).font(.footnote)
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.hapticPlain)
                    .accessibilityLabel("\(agent.name), \(agent.role)")
                }
            }
        }
        .card()
    }

    private var moneyLine: (String, String)? {
        let summary = FinanceSummary(book: app.finance, english: AppLanguage.english)
        if let free = summary.free, let payday = summary.nextPayday { return (tr("\(Money.shown(free)) livres", "\(Money.shown(free)) free"), tr("até o salário de \(Clock.day(payday))", "until payday, \(Clock.day(payday))")) }
        return summary.upcoming.first.map { ("\($0.title): \(Money.shown($0.amount))", tr("vence \(Clock.day($0.date))", "due \(Clock.day($0.date))")) }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
