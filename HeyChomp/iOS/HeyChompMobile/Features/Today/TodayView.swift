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
                    .font(.subheadline).foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.75)
                Text(tr("Hoje", "Today")).font(Typography.title).accessibilityAddTraits(.isHeader)
            }
            Spacer()
            LookToggle()
            Button { router.push(.account) } label: { PersonBadge(name: app.userName) }
                .buttonStyle(.hapticPlain).accessibilityLabel(tr("Conta", "Account"))
        }

        HStack(spacing: Metrics.spacing) {
            Button { router.push(.agent(.gantt)) } label: { nextCard(now: now) }
            Button { router.push(.agent(.rita)) } label: { focusCard(now: now) }
        }
        .buttonStyle(.hapticPlain)
        .fixedSize(horizontal: false, vertical: true)

        needs

        if app.thinking != nil || app.focus.isActive || !app.macWork.isEmpty || !app.macRunning.isEmpty || app.macFocus != nil { working(now: now) }

        day(now: now)

        UsageTiles()

        delivered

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

        team
    }

    /// Permissões do Mac primeiro: tem trabalho parado esperando.
    @ViewBuilder private var needs: some View {
        let permits = app.macWork.sorted { $0.value.ask.date < $1.value.ask.date }.flatMap { kind, work in work.permits.map { (kind: Optional(kind), permit: $0, sealed: false) } }
            + app.macNeeds.map { (kind: app.kind(of: $0), permit: $0.permit, sealed: $0.sealed == true) }
        if !permits.isEmpty || !app.waiting.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: tr("Precisa de você", "Needs you"), trailing: "\(permits.count + app.waiting.count)")
                ForEach(permits.prefix(3), id: \.permit.id) { item in
                    VStack(alignment: .leading, spacing: 10) {
                        Button { if let kind = item.kind { router.push(.chat(kind)) } } label: { FaceRow(title: item.permit.title, detail: item.permit.place, value: tr("Ver", "View"), tint: Palette.accent) { if let bot = item.permit.bot.flatMap(UUID.init(uuidString:)), app.bot(bot) != nil { SpeakerFace(kind: .bot(bot), size: 36) } else if let kind = item.kind { SpeakerFace(kind: kind, size: 36) } } }.buttonStyle(.hapticPlain)
                        Text(item.sealed ? AppModel.sealedText : item.permit.detail ?? item.permit.summary).font(item.sealed ? .footnote : .footnote.monospaced()).foregroundStyle(Palette.muted).lineLimit(3)
                        if !item.sealed {
                            HStack(spacing: 8) {
                                // Texto longo só se permite depois de lido, e ele está inteiro na conversa.
                                if item.permit.detail != nil, let kind = item.kind { Button(tr("Ler e decidir", "Read and decide")) { router.push(.chat(kind)) }.buttonStyle(.chompPrimary) }
                                else { Button(tr("Permitir uma vez", "Allow once")) { app.answerPermit(item.permit.id, allow: true) }.buttonStyle(.chompPrimary) }
                                Button(tr("Negar", "Deny")) { app.answerPermit(item.permit.id, allow: false) }.buttonStyle(.chompSecondary)
                            }
                        }
                    }
                    .padding(.bottom, 4)
                }
                ForEach(app.waiting.prefix(4)) { item in
                    Button { router.sheet = .request(item.id) } label: { FaceRow(title: item.action.verb, detail: item.action.title, value: tr("Ver", "View"), tint: Palette.accent) { AgentAvatar(agent: item.action.agent, size: 36) } }.buttonStyle(.hapticPlain)
                }
            }
            .card(stroke: Palette.accent.opacity(0.35))
        }
    }

    /// O resto do dia: compromissos que faltam e tarefas abertas do diário.
    @ViewBuilder private func day(now: Date) -> some View {
        let events = app.agenda.events(on: now).filter { $0.isAllDay || $0.end > now }.prefix(4)
        let tasks = app.archive.journal.filter { $0.kind == .task && $0.state == .open && Calendar.current.isDate($0.day, inSameDayAs: now) }.prefix(4)
        if !events.isEmpty || !tasks.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: tr("Seu dia", "Your day"))
                ForEach(events) { event in
                    Button { router.push(.agent(.gantt)) } label: {
                        HStack(spacing: 12) {
                            Text(event.isAllDay ? tr("dia todo", "all day") : Clock.time(event.start)).font(.subheadline).monospacedDigit().foregroundStyle(Palette.muted).frame(width: 62, alignment: .leading)
                            RoundedRectangle(cornerRadius: 2).fill(event.start <= now && !event.isAllDay ? Palette.accent : Palette.track).frame(width: 3, height: 30)
                            Text(event.title).font(.callout).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.hapticPlain)
                }
                ForEach(tasks) { task in
                    Button { if let at = app.archive.journal.firstIndex(where: { $0.id == task.id }) { app.archive.journal[at].state = .done; Haptics.success() } } label: {
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 7).strokeBorder(Palette.muted, lineWidth: 1.5).frame(width: 22, height: 22)
                            Text(task.text).font(.callout).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.hapticPlain).accessibilityLabel(tr("Concluir ", "Complete ") + task.text)
                }
            }
            .card()
        }
    }

    /// O que a equipe terminou no Mac.
    @ViewBuilder private var delivered: some View {
        if let board = app.board {
            let today = board.latest.filter { $0.failed != true && $0.date.map { Calendar.current.isDateInToday($0) } ?? false }.prefix(3)
            if !today.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle(title: tr("Feito hoje no Mac", "Done today on the Mac"), trailing: Calendar.current.isDateInToday(board.date) ? tr("\(board.asked) pedidos", "\(board.asked) requests") : nil)
                    ForEach(today) { item in MacRow(row: item, value: item.date.map { Clock.ago($0, now: .now) } ?? "") }
                }
                .card()
            }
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
            ForEach(app.macRunning) { MacRow(row: $0, value: tr("no Mac", "on the Mac")) }
            if let focus = app.macFocus, !app.focus.isActive {
                Button { router.push(.agent(.rita)) } label: {
                    row(face: AnyView(AgentAvatar(agent: .rita, size: 36)), title: tr("Rita · foco no Mac", "Rita · focus on the Mac"), value: focus.ends.map { Clock.countdown(max(0, $0.timeIntervalSince(now))) } ?? tr("pausado", "paused"))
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
