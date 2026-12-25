import SwiftUI

/// Hoje: uma cena manda na tela, a de quem precisa de você ou trabalha agora. Embaixo, três números
/// do dia, cada um na forma do seu dado, e o que ficou pronto. Só dados reais.
struct TodayPage: View {
    @ObservedObject var notch: NotchWidgetViewModel
    @ObservedObject var chat: LocalChatViewModel
    @ObservedObject var journal: CompanionTaskJournal
    @ObservedObject var calendar: CalendarViewModel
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
    private var heroHeight: CGFloat { max(200, min(listed == 0 ? 370 : 270, room * (listed == 0 ? 0.56 : 0.42))) }
    private var figuresHeight: CGFloat { max(132, min(230, room - heroHeight - PageGrid.gap - (listed == 0 ? 0 : listHeight + PageGrid.gap))) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header.cascade(0)
            VStack(spacing: PageGrid.gap) {
                hero.cascade(1)
                if quiet { PageRow(height: figuresHeight) { focus; delivered; next }.frame(height: figuresHeight).cascade(2); if listed > 0 { PageRow { done }.cascade(3) } }
                else {
                    PageColumns(fills: true) { done } side: { VStack(spacing: PageGrid.gap) { focus; delivered; next } }
                        .frame(height: max(330, room - heroHeight - PageGrid.gap)).cascade(2)
                }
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
    private var talks: [LocalChatConversation] { Array(chat.matchingConversations("", archived: false).sorted { $0.updatedAt > $1.updatedAt }.prefix(finished.isEmpty ? 5 : 3)) }
    private var listed: Int { finished.count + talks.count }
    private var listHeight: CGFloat { 72 + CGFloat(listed) * 40 + (talks.isEmpty ? 0 : 30) }
    /// Pouca coisa feita: a lista fica do próprio tamanho e os números ocupam a linha.
    private var quiet: Bool { listed < 4 }

    // MARK: A cena

    private var hero: some View {
        let scene = state.scene(timerRunning: assistant.isRunning)
        return Group {
            if reading, !state.approvals.isEmpty { ScrollView { ApprovalCards(notch: notch, en: en).frame(maxWidth: 640) }.scrollIndicators(.hidden).frame(height: 340) }
            else {
                HStack(spacing: 24) {
                    IslandActor(persona: scene.persona, animation: scene.animation, size: min(190, heroHeight * 0.62), animates: animates)
                    VStack(alignment: .leading, spacing: 0) { words(scene); if state.nudge { IslandNudgeRow(nudges: notch.ritaNudges, en: en).padding(.top, 8) } }.frame(maxWidth: .infinity, alignment: .leading)
                    if !others.isEmpty { waiting.frame(width: 264) }
                }.padding(.horizontal, 24).padding(.vertical, 20).frame(maxWidth: .infinity).frame(height: heroHeight).dashCard()
            }
        }.animation(animates ? .spring(duration: 0.45, bounce: 0.12) : nil, value: scene)
    }
    private func caption(_ persona: LocalChatPersona, _ doing: String) -> some View {
        HStack(spacing: 7) {
            Circle().fill(CompanionStyle.agent(persona)).frame(width: 6, height: 6)
            (Text(verbatim: persona.title).foregroundStyle(CompanionStyle.ink) + Text(verbatim: " · " + doing).foregroundStyle(CompanionStyle.muted)).font(.system(size: 13)).lineLimit(1)
        }.padding(.bottom, 6)
    }
    private func headline(_ text: String) -> some View { Text(verbatim: text).font(.system(size: 32, weight: .thin)).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.leading) }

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
                    VStack(alignment: .leading, spacing: 0) {
                        caption(work.persona, scene.act == .researching ? (en ? "researching" : "pesquisando") : (en ? "working" : "trabalhando"))
                        headline(work.title)
                        IslandWorkMeter(work: work, en: en).frame(maxWidth: 420, alignment: .leading).padding(.top, 14)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        case .focusing, .paused:
            Button { go(.focus) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    caption(.rita, en ? assistant.activityTitle : NSLocalizedString(assistant.activityTitle, comment: ""))
                    Text(verbatim: assistant.compactTimeLabel).font(.system(size: 64, weight: .thin)).monospacedDigit().contentTransition(.numericText(countsDown: true))
                    if assistant.activeTimerMode == .pomodoro { IslandBar(progress: assistant.pomodoroProgress).frame(maxWidth: 420).padding(.top, 10) }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
        default:
            headline(en ? "Nothing waiting for you" : "Nada esperando por você")
            Text(en ? "Everyone is free. Ask for something in the bar below; sending, deleting, publishing and spending always ask here first." : "Todo mundo livre. Peça algo na barra aqui embaixo; enviar, apagar, publicar e gastar sempre perguntam aqui antes.")
                .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).frame(maxWidth: 460, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
        }
    }

    /// Quem mais está em cena: outros pedidos, outros trabalhos e o foco. Três linhas e o resto na conta.
    private enum Other: Identifiable {
        case approval(IslandApproval), work(IslandWork), timer
        var id: String { switch self { case .approval(let item): "a" + item.id; case .work(let item): "w" + item.id; case .timer: "timer" } }
    }
    private var others: [Other] { state.approvals.dropFirst().map(Other.approval) + state.supporting.map(Other.work) + (state.timerSupports ? [.timer] : []) }
    private var waiting: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(en ? "Also now" : "Também agora").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).padding(.bottom, 4)
            ForEach(others.prefix(3)) { other in
                switch other {
                case .approval(let item): Button { reading = true } label: { IslandRow(face: item.persona, name: item.persona.title, detail: en ? "needs you" : "precisa de você") { Text(en ? "View" : "Ver").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) } }.buttonStyle(.plain)
                case .work(let work): Button { open(work) } label: { IslandRow(face: work.persona, name: work.persona.title, detail: work.line(en)) { IslandProgressMark(work: work) } }.buttonStyle(.plain)
                case .timer: Button { go(.focus) } label: { IslandRow(face: .rita, name: "Rita", detail: en ? assistant.activityTitle : NSLocalizedString(assistant.activityTitle, comment: "")) { Text(verbatim: assistant.compactTimeLabel).font(.system(size: 14)).monospacedDigit() } }.buttonStyle(.plain)
                }
            }
            if others.count > 3 { Text(verbatim: en ? "\(others.count - 3) more" : "mais \(others.count - 3)").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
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

    private var focus: some View {
        let days = assistant.focusLog.lastDays(7).map(\.minutes), today = days.last ?? 0, before = days.dropLast().last ?? 0
        return DayFigure(title: en ? "Focus" : "Foco", value: TodayNumbers.duration(today), detail: before == 0 ? (en ? "none yesterday" : "ontem, nada") : (en ? "yesterday " : "ontem ") + TodayNumbers.duration(before), action: { go(.focus) }) { MiniBars(values: days) }
    }
    private var delivered: some View {
        let days = TodayNumbers.delivered(journal.tasks), total = days.reduce(0, +)
        return DayFigure(title: en ? "Delivered" : "Entregas", value: "\(days.last ?? 0)", detail: en ? "\(total) in 7 days" : "\(total) em 7 dias", action: { go(.chompBoard) }) { DeliveryDots(values: days) }
    }
    private var next: some View {
        let event = calendar.nextEvent, allowed = calendar.accessState == .fullAccess
        let today = event.map { Calendar.current.isDateInToday($0.startDate) } ?? false
        let value = event.map { today ? $0.startDate.formatted(.dateTime.hour().minute().locale(locale)) : $0.startDate.formatted(.dateTime.weekday(.abbreviated).day().locale(locale)).replacingOccurrences(of: ".", with: "") }
        return DayFigure(title: en ? "Next up" : "Próximo", value: value ?? (allowed ? (en ? "Free" : "Livre") : (en ? "Not connected" : "Sem agenda")),
                         detail: event?.title ?? (allowed ? (en ? "nothing on the calendar" : "nada na agenda") : (en ? "Open to allow the calendar" : "Abrir para liberar o acesso")), quiet: event == nil && !allowed, action: { go(.calendar) }) { EmptyView() }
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
            if quiet { list } else { ScrollView { list }.scrollIndicators(.hidden) }
        }
    }

}

/// Contas pequenas da página, testáveis sem tela.
enum TodayNumbers {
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
