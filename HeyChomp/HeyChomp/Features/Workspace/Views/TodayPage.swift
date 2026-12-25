import SwiftUI

/// Hoje: a cena só cresce quando alguém precisa de você; trabalho em andamento é uma faixa. Depois
/// vem o próximo compromisso e os números que têm o que dizer. O que está zerado vira uma linha.
struct TodayPage: View {
    @ObservedObject var notch: NotchWidgetViewModel
    @ObservedObject var chat: LocalChatViewModel
    @ObservedObject var journal: CompanionTaskJournal
    @ObservedObject var calendar: CalendarViewModel
    @ObservedObject var health = HealthViewModel.shared
    let en: Bool
    let go: (AppSection) -> Void
    @EnvironmentObject private var assistant: AssistantViewModel
    @EnvironmentObject private var codex: CodexUsageViewModel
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
    private var figuresHeight: CGFloat {
        let below = (quiet.isEmpty ? 0 : 44 + PageGrid.gap) + (listed == 0 ? 0 : listHeight + PageGrid.gap)
        let many = TodayNumbers.shown(blocks).count > 2
        return max(many ? 150 : 136, min(many ? 230 : 136, room - heroHeight - PageGrid.gap - below))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header.cascade(0)
            VStack(spacing: PageGrid.gap) {
                hero.cascade(1)
                if !TodayNumbers.shown(blocks).isEmpty { PageRow(height: figuresHeight) { ForEach(TodayNumbers.shown(blocks), id: \.self) { figure($0) } }.frame(height: figuresHeight).cascade(2) }
                if !quiet.isEmpty { quietLine.cascade(3) }
                if listed > 0 { PageRow { done }.cascade(4) }
            }
        }
        .padding(.bottom, 84)
        .task { await chat.prepare(); notch.updateSnapshot() }
        .onChange(of: state.approvals.isEmpty) { _, none in if none { reading = false } }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(en ? "Today" : "Hoje").font(.system(size: 44, weight: .thin))
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale))).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
            }
            Spacer()
            if let weekly = codex.bucket?.secondary?.usedPercent ?? codex.bucket?.primary?.usedPercent {
                Button { go(.aiLimits) } label: { Text(verbatim: "Codex · \(Int(weekly.rounded()))% " + (en ? "of the quota" : "da cota")).font(.system(size: 13)).monospacedDigit().foregroundStyle(CompanionStyle.muted).contentShape(Rectangle()) }.buttonStyle(.plain)
            }
        }
    }

    private var finished: [CompanionTaskRecord] { journal.tasks.filter { $0.state == .completed && Calendar.current.isDateInToday($0.updatedAt) }.sorted { $0.updatedAt > $1.updatedAt } }
    private var talks: [LocalChatConversation] { Array(chat.matchingConversations("", archived: false).sorted { $0.updatedAt > $1.updatedAt }.prefix(max(3, 5 - finished.count))) }
    private var listed: Int { finished.count + talks.count }
    private var listHeight: CGFloat { 72 + CGFloat(listed) * 40 + (talks.isEmpty ? 0 : 30) }
    private var blocks: [TodayBlock: Bool] {
        [.next: calendar.nextEvent != nil, .health: health.snapshot != nil,
         .focus: assistant.focusLog.lastDays(7).contains { $0.minutes > 0 }, .delivered: TodayNumbers.delivered(journal.tasks).contains { $0 > 0 }]
    }
    private var quiet: [TodayBlock] { TodayNumbers.quiet(blocks) }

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
        }.padding(.leading, 20).frame(maxHeight: .infinity).overlay(alignment: .leading) { Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1) }
    }
    private func open(_ work: IslandWork) {
        switch work.source {
        case .chat(let id): chat.select(id); notch.agentRoom.page = .chat; go(.agentRoom)
        case .cli: go(.aiLimits)
        case .task: go(.chompBoard)
        }
    }

    // MARK: Números do dia

    @ViewBuilder private func figure(_ block: TodayBlock) -> some View {
        switch block {
        case .next: next
        case .health: if let snapshot = health.snapshot { HealthFigure(snapshot: snapshot, en: en) { go(.board(.rita)) } }
        case .focus: focus
        case .delivered: delivered
        }
    }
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
            let more = TodayNumbers.alsoOn(event, in: calendar.nearby)
            let shown = TodayNumbers.shown(blocks).count
            DayFigure(title: en ? "Next up" : "Próximo", value: value, detail: detail, wide: shown < 3 && !more.isEmpty, action: { go(.calendar) }) {
                if shown < 3, !more.isEmpty { following(more, room: 3) }
            }
        }
    }
    private func following(_ events: [CalendarEventSummary], room: Int) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(events.prefix(room)) { event in
                HStack(spacing: 10) {
                    Text(verbatim: event.isAllDay ? (en ? "All day" : "Dia todo") : clock(event.startDate)).monospacedDigit().foregroundStyle(CompanionStyle.muted).frame(width: 58, alignment: .leading)
                    Text(verbatim: event.title).foregroundStyle(CompanionStyle.ink).lineLimit(1)
                }
            }
            if events.count > room { Text(verbatim: en ? "\(events.count - room) more" : "mais \(events.count - room)").foregroundStyle(CompanionStyle.muted) }
        }.font(.system(size: 13)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// O que está zerado, numa linha só: continua a um clique, sem gastar um cartão.
    private var quietLine: some View {
        HStack(spacing: 24) {
            ForEach(quiet, id: \.self) { block in
                Button { go(block == .next ? .calendar : block == .focus ? .focus : .chompBoard) } label: {
                    (Text(verbatim: name(block)).foregroundStyle(CompanionStyle.ink) + Text(verbatim: "  " + nothing(block)).foregroundStyle(CompanionStyle.muted)).lineLimit(1).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }.font(.system(size: 13)).padding(.horizontal, 20).frame(height: 44).frame(maxWidth: .infinity).dashCard(radius: 16)
    }
    private func name(_ block: TodayBlock) -> String {
        switch block {
        case .next: en ? "Calendar" : "Agenda"
        case .health: en ? "Health" : "Saúde"
        case .focus: en ? "Focus" : "Foco"
        case .delivered: en ? "Delivered" : "Entregas"
        }
    }
    private func nothing(_ block: TodayBlock) -> String {
        switch block {
        case .next: calendar.accessState == .fullAccess ? (en ? "free" : "livre") : (en ? "open to allow access" : "abrir para liberar o acesso")
        case .health: ""
        case .focus, .delivered: en ? "none in 7 days" : block == .focus ? "nenhum em 7 dias" : "nenhuma em 7 dias"
        }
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

/// Os blocos do dia, na ordem em que aparecem.
enum TodayBlock: CaseIterable { case next, health, focus, delivered }

/// Contas pequenas da página, testáveis sem tela.
enum TodayNumbers {
    /// Vira cartão quem tem o que dizer. Com tudo zerado não sobra cartão: a linha dá conta.
    static func shown(_ has: [TodayBlock: Bool]) -> [TodayBlock] { TodayBlock.allCases.filter { has[$0] == true } }
    /// Saúde sem dado some de vez: o Mac ainda não tem de onde ler, então não há o que a pessoa faça.
    static func quiet(_ has: [TodayBlock: Bool]) -> [TodayBlock] { TodayBlock.allCases.filter { $0 != .health && has[$0] != true } }
    /// O resto do dia do próximo compromisso: primeiro o que dura o dia todo, depois o que vem em seguida.
    static func alsoOn(_ next: CalendarEventSummary, in events: [CalendarEventSummary], calendar: Calendar = .current) -> [CalendarEventSummary] {
        let day = calendar.startOfDay(for: next.startDate), end = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        let same = events.filter { $0.startDate < end && $0.endDate > day && !($0.id == next.id && $0.startDate == next.startDate) }
        return same.filter(\.isAllDay) + same.filter { !$0.isAllDay && $0.startDate >= next.startDate }.sorted { $0.startDate < $1.startDate }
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

/// Cartão grafite liso das páginas: sem degradê e sem cor de agente no fundo.
extension View {
    func dashCard(radius: CGFloat = 24) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Color(red: 0.079, green: 0.079, blue: 0.086), in: shape).overlay { shape.strokeBorder(Color.white.opacity(0.09), lineWidth: 1) }
    }
}
