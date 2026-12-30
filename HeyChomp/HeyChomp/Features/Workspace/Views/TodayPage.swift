import SwiftUI

/// Hoje: a cena cresce quando alguém precisa de você. Depois os números do dia, sempre os mesmos,
/// a equipe com o que cada um faz ou fez por último, e o que falta do seu dia.
struct TodayPage: View {
    @ObservedObject var notch: NotchWidgetViewModel
    @ObservedObject var chat: LocalChatViewModel
    @ObservedObject var journal: CompanionTaskJournal
    @ObservedObject var calendar: CalendarViewModel
    @ObservedObject var health = HealthViewModel.shared
    @ObservedObject var projects = ProjectsViewModel.shared
    @ObservedObject var notes = JournalViewModel.shared
    let en: Bool
    let go: (AppSection) -> Void
    @EnvironmentObject private var assistant: AssistantViewModel
    @EnvironmentObject private var codex: CodexUsageViewModel
    @EnvironmentObject private var aiUsage: AIUsageViewModel
    @State private var usage: MacUsage?
    @Environment(\.pageHeight) private var pageHeight
    private var animates: Bool { preferences.characterMotion && !preferences.usesReducedMotion }
    @EnvironmentObject private var preferences: CompanionPreferences
    private var locale: Locale { Locale(identifier: en ? "en_US" : "pt_BR") }
    private var state: IslandSnapshot { notch.snapshot }
    @State private var reading = false
    private var room: CGFloat { min(690, PageGrid.body(pageHeight, below: 84)) }
    /// Só um pedido esperando resposta ocupa a página.
    private var asking: Bool { !state.approvals.isEmpty }
    private var heroHeight: CGFloat { asking ? max(230, min(300, room * 0.42)) : 124 }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header.cascade(0)
            VStack(spacing: PageGrid.gap) {
                hero.cascade(1)
                PageRow(height: 150) {
                    next
                    if let snapshot = health.snapshot { HealthFigure(snapshot: snapshot, en: en) { go(.board(.rita)) } }
                    focus
                    delivered
                    spending
                }.cascade(2)
                PageRow { team; day }.cascade(3)
                if listed > 0 { PageRow { done }.cascade(4) }
            }
        }
        .padding(.bottom, 84)
        .task { await chat.prepare(); notch.updateSnapshot() }
        .task(id: aiUsage.analytics.points.count) { usage = .now(projects: projects, ai: aiUsage, codex: codex) }
        .onChange(of: state.approvals.isEmpty) { _, none in if none { reading = false } }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(en ? "Today" : "Hoje").font(.system(size: 44, weight: .thin))
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale))).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
            }
            Spacer()
            HStack(spacing: 16) {
                if !busy.isEmpty { HStack(spacing: 7) { Circle().fill(CompanionStyle.accent).frame(width: 7, height: 7); Text(verbatim: en ? "\(busy.count) working" : "\(busy.count) trabalhando") } }
                let asks = state.approvals.count + projects.calls.count
                if asks > 0 { Text(verbatim: en ? "\(asks) waiting for you" : "\(asks) esperando você").foregroundStyle(CompanionStyle.ink) }
            }.font(.system(size: 13)).monospacedDigit().foregroundStyle(CompanionStyle.muted)
        }
    }

    private var finished: [CompanionTaskRecord] { journal.tasks.filter { $0.state == .completed && Calendar.current.isDateInToday($0.updatedAt) }.sorted { $0.updatedAt > $1.updatedAt } }
    private var talks: [LocalChatConversation] { Array(chat.matchingConversations("", archived: false).sorted { $0.updatedAt > $1.updatedAt }.prefix(max(3, 5 - finished.count))) }
    private var listed: Int { finished.count + talks.count }
    /// Quem trabalha agora: o pedido de cada diretor e de cada bot de projeto.
    private var busy: [String: String] {
        var all = projects.doing
        if let id = chat.generatingID, let talk = chat.conversations.first(where: { $0.id == id }) { all[talk.persona.rawValue] = talk.messages.last { $0.role == .user }?.text ?? talk.title }
        return all
    }

    // MARK: A cena

    private var hero: some View {
        let scene = state.scene(timerRunning: assistant.isRunning)
        return Group {
            if reading, !state.approvals.isEmpty { ScrollView { ApprovalCards(notch: notch, en: en).frame(maxWidth: 640) }.scrollIndicators(.hidden).frame(height: 340) }
            else {
                HStack(spacing: 24) {
                    IslandActor(persona: scene.persona, animation: scene.animation, size: asking ? min(190, heroHeight * 0.62) : 84, animates: animates)
                    VStack(alignment: .leading, spacing: 0) { words(scene); if state.nudge { IslandNudgeRow(nudges: notch.ritaNudges, en: en).padding(.top, 8) } }.frame(maxWidth: .infinity, alignment: .leading)
                    if !others.isEmpty { waiting.frame(width: asking ? 264 : 240) }
                }.padding(.horizontal, 24).padding(.vertical, asking ? 20 : 12).frame(maxWidth: .infinity).frame(height: heroHeight).dashCard()
            }
        }.animation(animates ? .spring(duration: 0.45, bounce: 0.12) : nil, value: scene)
    }
    private func caption(_ persona: LocalChatPersona, _ doing: String) -> some View {
        HStack(spacing: 7) {
            Circle().fill(CompanionStyle.agent(persona)).frame(width: 6, height: 6)
            (Text(verbatim: persona.title).foregroundStyle(CompanionStyle.ink) + Text(verbatim: " · " + doing).foregroundStyle(CompanionStyle.muted)).font(.system(size: 13)).lineLimit(1)
        }.padding(.bottom, asking ? 6 : 3)
    }
    private func headline(_ text: String) -> some View { Text(verbatim: text).font(.system(size: asking ? 32 : 24, weight: asking ? .thin : .light)).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.leading) }

    @ViewBuilder private func words(_ scene: IslandScene) -> some View {
        switch scene.act {
        case .asking:
            if let first = state.approvals.first {
                caption(first.persona, en ? "needs you" : "precisa de você")
                headline(first.headline(en))
                Text(verbatim: first.detail(en)).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                HStack(spacing: 8) {
                    if !first.needsReading { Button(en ? "Allow" : "Permitir") { notch.answer(first, allow: true) }.buttonStyle(IslandActionStyle(primary: true, height: 34)) }
                    Button(first.needsReading ? (en ? "Read and decide" : "Ler e decidir") : (en ? "View" : "Ver")) { reading = true }.buttonStyle(IslandActionStyle(primary: first.needsReading, height: 34))
                    Button(en ? "Deny" : "Negar") { notch.answer(first, allow: false) }.buttonStyle(IslandActionStyle(height: 34))
                }.fixedSize().padding(.top, 16)
            }
        case .working, .researching:
            if let work = state.works.first {
                Button { open(work) } label: {
                    HStack(spacing: 24) {
                        VStack(alignment: .leading, spacing: 0) {
                            caption(work.persona, scene.act == .researching ? (en ? "researching" : "pesquisando") : (en ? "working" : "trabalhando"))
                            headline(work.title)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        IslandWorkMeter(work: work, en: en).frame(maxWidth: work.progress == nil ? 110 : 180, alignment: .trailing)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        case .focusing, .paused:
            Button { go(.focus) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    caption(.rita, en ? assistant.activityTitle : NSLocalizedString(assistant.activityTitle, comment: ""))
                    Text(verbatim: assistant.compactTimeLabel).font(.system(size: 40, weight: .thin)).monospacedDigit().contentTransition(.numericText(countsDown: true))
                    if assistant.activeTimerMode == .pomodoro { IslandBar(progress: assistant.pomodoroProgress).frame(maxWidth: 420).padding(.top, 6) }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
        default:
            headline(en ? "Nothing waiting for you" : "Nada esperando por você")
            Text(en ? "Everyone is free. Ask for something in the bar below." : "Todo mundo livre. Peça algo na barra aqui embaixo.")
                .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).frame(maxWidth: 460, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
        }
    }

    /// Quem mais está em cena: outros pedidos, outros trabalhos e o foco. O que não cabe fica na conta.
    private enum Other: Identifiable {
        case approval(IslandApproval), work(IslandWork), timer
        var id: String { switch self { case .approval(let item): "a" + item.id; case .work(let item): "w" + item.id; case .timer: "timer" } }
    }
    private var others: [Other] { state.approvals.dropFirst().map(Other.approval) + state.supporting.map(Other.work) + (state.timerSupports ? [.timer] : []) }
    /// Na faixa cabem duas linhas, ou uma e a conta.
    private var shownOthers: Int { asking ? 3 : others.count > 2 ? 1 : 2 }
    private var waiting: some View {
        VStack(alignment: .leading, spacing: 0) {
            if asking { Text(en ? "Also now" : "Também agora").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).padding(.bottom, 4) }
            ForEach(others.prefix(shownOthers)) { other in
                switch other {
                case .approval(let item): Button { reading = true } label: { IslandRow(face: item.persona, name: item.persona.title, detail: en ? "needs you" : "precisa de você") { Text(en ? "View" : "Ver").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) } }.buttonStyle(.plain)
                case .work(let work): Button { open(work) } label: { IslandRow(face: work.persona, name: work.persona.title, detail: work.line(en)) { IslandProgressMark(work: work) } }.buttonStyle(.plain)
                case .timer: Button { go(.focus) } label: { IslandRow(face: .rita, name: "Rita", detail: en ? assistant.activityTitle : NSLocalizedString(assistant.activityTitle, comment: "")) { Text(verbatim: assistant.compactTimeLabel).font(.system(size: 14)).monospacedDigit() } }.buttonStyle(.plain)
                }
            }
            if others.count > shownOthers { Text(verbatim: en ? "\(others.count - shownOthers) more" : "mais \(others.count - shownOthers)").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
        }.padding(.leading, 20).frame(maxHeight: .infinity).overlay(alignment: .leading) { Rectangle().fill(CompanionStyle.edge.opacity(0.08)).frame(width: 1) }
    }
    private func open(_ work: IslandWork) {
        switch work.source {
        case .chat(let id): chat.select(id); notch.agentRoom.page = .chat; go(.agentRoom)
        case .cli: go(.aiLimits)
        case .task: go(.chompBoard)
        }
    }

    // MARK: Números do dia

    private var focus: some View {
        let days = assistant.focusLog.lastDays(7).map(\.minutes), today = days.last ?? 0, before = days.dropLast().last ?? 0
        return DayFigure(title: en ? "Focus" : "Foco", value: TodayNumbers.duration(today), detail: before == 0 ? (en ? "none yesterday" : "ontem, nada") : (en ? "yesterday " : "ontem ") + TodayNumbers.duration(before), action: { go(.focus) }) { MiniBars(values: days) }
    }
    private var delivered: some View {
        let days = TodayNumbers.delivered(journal.tasks), total = days.reduce(0, +)
        return DayFigure(title: en ? "Delivered" : "Entregas", value: "\(days.last ?? 0)", detail: en ? "\(total) in 7 days" : "\(total) em 7 dias", action: { go(.chompBoard) }) { DeliveryDots(values: days) }
    }

    private func clock(_ date: Date) -> String { date.formatted(.dateTime.hour().minute().locale(locale)) }
    /// O próximo compromisso com hora. Com espaço, os seguintes do mesmo dia e o que dura o dia todo.
    @ViewBuilder private var next: some View {
        if let event = calendar.nextEvent {
            let day = Calendar.current, today = day.isDateInToday(event.startDate), running = event.startDate <= .now
            let value = running ? (en ? "Now" : "Agora") : today ? clock(event.startDate) : event.startDate.formatted(.dateTime.weekday(.abbreviated).day().locale(locale)).replacingOccurrences(of: ".", with: "")
            let detail = running ? event.title + (en ? ", until " : ", até ") + clock(event.endDate) : today ? event.title : clock(event.startDate) + " · " + event.title
            DayFigure(title: en ? "Next up" : "Próximo", value: value, detail: detail, action: { go(.calendar) }) { EmptyView() }
        } else {
            DayFigure(title: en ? "Next up" : "Próximo", value: en ? "Free" : "Livre", detail: calendar.accessState == .fullAccess ? (en ? "nothing on your calendar" : "nada na agenda") : (en ? "open to allow access" : "abrir para liberar o acesso"), action: { go(.calendar) }) { EmptyView() }
        }
    }
    /// O gasto da semana com todas as IAs; embaixo, a cota mais usada.
    private var spending: some View {
        let pane = usage?.pane(days: 7, provider: nil), top = usage?.limits.max { $0.used < $1.used }
        return DayFigure(title: en ? "AI · 7 days" : "IA · 7 dias", value: pane?.cost ?? "–", detail: top.map { $0.provider + ": \(Int(($0.used * 100).rounded()))% " + (en ? "of quota" : "da cota") } ?? (en ? "estimated cost" : "custo estimado"), action: { go(.aiLimits) }) { MiniBars(values: (pane?.bars ?? []).map { Int(clamping: $0 / 1000) }) }
    }

    // MARK: Equipe e o seu dia

    private struct Mate: Identifiable { var id: String, name: String, persona: LocalChatPersona?, text: String, value: String, live: Bool, group: String? = nil }
    /// Bots de projeto trabalhando vêm primeiro; depois a diretoria, com o que faz ou fez por último.
    private var mates: [Mate] {
        let busy = busy, now = en ? "now" : "agora"
        func clean(_ text: String) -> String { text.replacingOccurrences(of: "\n", with: " ") }
        let bots = projects.book.projects.flatMap { project in project.bots.compactMap { bot in busy[bot.id].map { Mate(id: bot.id, name: bot.name, persona: nil, text: clean($0), value: now, live: true) } } }
        // Quem marcou a pessoa vem antes de todos: é o que só ela destrava.
        let calls = projects.calls.prefix(3).map { call -> Mate in
            let member = projects.members(of: call.group).first { $0.author == call.message.author }
            var persona: LocalChatPersona?
            if case .team(let person) = call.message.author { persona = person }
            return Mate(id: call.id, name: member?.name ?? "Bot", persona: persona, text: clean(call.message.text), value: en ? "answer" : "responder", live: true, group: call.group)
        }
        return calls + bots.prefix(3) + [LocalChatPersona.sig, .rita, .ada, .gantt, .elinor, .toni].map { person in
            if let request = busy[person.rawValue] { return Mate(id: person.rawValue, name: person.title, persona: person, text: clean(request), value: now, live: true) }
            let last = projects.team.first { $0.bot == person.rawValue }
            return Mate(id: person.rawValue, name: person.title, persona: person, text: last.map { clean($0.request) } ?? (en ? "free" : "livre"), value: last.map { ProjectsPage.when($0.date, en) } ?? "", live: false)
        }
    }
    private var team: some View {
        PageCard(title: en ? "Team" : "Equipe", spacing: 4) { Button(en ? "See all" : "Ver tudo") { go(.chompBoard) }.buttonStyle(.plain) } content: {
            ForEach(Array(mates.enumerated()), id: \.element.id) { at, mate in
                Button {
                    if let group = mate.group { projects.openGroup = group; notch.agentRoom.page = .chat; go(.agentRoom) } else { go(mate.persona.map(AppSection.board) ?? .projects) }
                } label: {
                    HStack(spacing: 10) {
                        if let person = mate.persona { AgentRingAvatar(persona: person, size: 28) } else { Circle().fill(CompanionStyle.accent).frame(width: 7, height: 7).frame(width: 28) }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: mate.name).font(.system(size: 13, weight: .medium))
                            Text(verbatim: mate.text).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        Text(verbatim: mate.value).font(.system(size: 12)).monospacedDigit().foregroundStyle(mate.live ? CompanionStyle.accent : CompanionStyle.muted)
                    }.pageLine(first: at == 0).contentShape(Rectangle()).accessibilityElement(children: .combine)
                }.buttonStyle(.plain)
            }
        }
    }

    private var day: some View {
        let events = TodayNumbers.today(calendar.nearby, now: .now)
        let reminders = calendar.reminders.filter { !$0.completed && ($0.effectiveDate < .now || Calendar.current.isDateInToday($0.effectiveDate)) }.sorted { $0.effectiveDate < $1.effectiveDate }
        let tasks = notes.lines(on: .now).filter { $0.kind == .task && !$0.done } + notes.leftovers().suffix(3)
        return PageCard(title: en ? "Your day" : "Seu dia", spacing: 4) { Button(en ? "Calendar" : "Agenda") { go(.calendar) }.buttonStyle(.plain) } content: {
            if events.isEmpty, reminders.isEmpty, tasks.isEmpty { QuietNote(calendar.accessState == .fullAccess ? (en ? "Nothing left for today. Events, reminders and journal tasks show up here." : "Nada mais para hoje. Compromissos, lembretes e tarefas do diário aparecem aqui.") : en ? "Allow access to your calendar and your day shows up here." : "Libere o acesso à agenda e o seu dia aparece aqui.") }
            ForEach(events.prefix(4)) { event in dayLine(event.isAllDay ? (en ? "All day" : "Dia todo") : clock(event.startDate), event.title, "calendar") }
            ForEach(reminders.prefix(3)) { item in dayLine(clock(item.effectiveDate), item.title, "bell") }
            ForEach(tasks.prefix(4)) { line in
                HStack(spacing: 10) {
                    Button { notes.toggle(line.id) } label: { Image(systemName: "circle").foregroundStyle(CompanionStyle.muted).frame(width: 58, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel((en ? "Done: " : "Concluir: ") + line.text)
                    Text(verbatim: line.text).lineLimit(1)
                }.pageLine()
            }
        }
    }
    private func dayLine(_ time: String, _ title: String, _ symbol: String) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: time).monospacedDigit().foregroundStyle(CompanionStyle.muted).frame(width: 58, alignment: .leading)
            Text(verbatim: title).lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
        }.pageLine().accessibilityElement(children: .combine)
    }

    // MARK: Feito hoje

    private var done: some View {
        let tasks = finished, talks = talks
        return PageCard(title: tasks.isEmpty ? (en ? "Recent conversations" : "Conversas recentes") : en ? "Done today" : "Feito hoje", spacing: 6) { if !tasks.isEmpty { Text(verbatim: "\(tasks.count)").monospacedDigit() } } content: {
            let list = VStack(alignment: .leading, spacing: 0) {
                    ForEach(tasks) { task in
                        Button { go(.chompBoard) } label: {
                            IslandRow(face: task.workflow?.last?.persona ?? .sig, name: task.workflow?.last?.persona.title ?? "Chomp", detail: task.request) { Text(task.updatedAt.formatted(.dateTime.hour().minute().locale(locale))).font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted) }
                        }.buttonStyle(.plain)
                    }
                    if !talks.isEmpty {
                        if !tasks.isEmpty { HStack { Text(en ? "Recent conversations" : "Conversas recentes"); Spacer(); Button(en ? "See all" : "Ver todas") { go(.agentRoom) }.buttonStyle(.plain) }.font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).padding(.top, 12).padding(.bottom, 2) }
                        ForEach(talks) { item in
                            Button { chat.select(item.id); notch.agentRoom.page = .chat; go(.agentRoom) } label: {
                                IslandRow(face: item.persona, name: item.persona.title, detail: item.shownTitle(en)) { Text(item.updatedAt.formatted(.relative(presentation: .numeric, unitsStyle: .narrow).locale(locale))).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
                            }.buttonStyle(.plain)
                        }
                    }
                }
            list
        }
    }

}

/// Contas pequenas da página, testáveis sem tela.
enum TodayNumbers {
    /// O que falta do dia: primeiro o que dura o dia todo, depois o que não acabou, pela hora.
    static func today(_ events: [CalendarEventSummary], now: Date, calendar: Calendar = .current) -> [CalendarEventSummary] {
        let start = calendar.startOfDay(for: now), end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let left = events.filter { $0.startDate < end && $0.endDate > now }
        return left.filter(\.isAllDay) + left.filter { !$0.isAllDay }.sorted { $0.startDate < $1.startDate }
    }
    /// Tarefas concluídas por dia, dos últimos sete dias até hoje.
    static func delivered(_ tasks: [CompanionTaskRecord], now: Date = .now, calendar: Calendar = .current) -> [Int] {
        let today = calendar.startOfDay(for: now)
        return (0..<7).reversed().map { back in
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { return 0 }
            return tasks.filter { $0.state == .completed && calendar.isDate($0.updatedAt, inSameDayAs: day) }.count
        }
    }
    static func duration(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes)min" : minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h\(String(format: "%02d", minutes % 60))"
    }
}

/// O cartão de todas as páginas: o mesmo vidro da Agenda e do Uso de IA.
extension View {
    func dashCard(radius: CGFloat = 24) -> some View {
        glassPanel(radius: radius)
    }
}
