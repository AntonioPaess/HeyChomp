import SwiftUI

/// Timers e Keep Awake na mesma página: dois cartões com a mesma ordem (nome, número, ação, ajuste)
/// e embaixo o que já aconteceu. Escolher um modo nunca mexe no relógio; só Iniciar começa.
struct FocusPage: View {
    @ObservedObject var awake: KeepAwakeViewModel
    let en: Bool
    let animates: Bool
    /// No widget: só o timer. O Keep Awake tem página própria.
    var timerOnly = false
    var onStart: () -> Void
    @EnvironmentObject private var assistant: AssistantViewModel
    @Environment(\.pageHeight) private var pageHeight
    @State private var minutes = 15.0
    @State private var focusMinutes = 25.0
    @State private var shortBreak = 5
    @State private var longBreak = 15
    @State private var rounds = 4
    @State private var autoBreak = true
    private var mode: TimerToolMode { assistant.selectedTimerMode }
    private var clock: UtilityClock { assistant.utilityClock }
    private var active: Bool { mode == .pomodoro ? assistant.hasActiveSession : clock.mode == mode && clock.phase != .idle }
    private var completed: Bool { mode != .pomodoro && clock.phase == .completed }
    private var running: Bool { active && (mode == .pomodoro ? assistant.isRunning : clock.isRunning) }

    var body: some View {
        VStack(spacing: PageGrid.gap) {
            if timerOnly { main; if mode == .pomodoro { rhythm } } else {
            PageRow { main; KeepAwakeCard(controller: awake, en: en, animates: animates) }.cascade(1)
            PageRow(height: min(380, PageGrid.body(pageHeight) - 330)) { week; rhythm }.cascade(2)
            }
        }
        .onAppear {
            minutes = Double(clock.timerMinutes); focusMinutes = Double(assistant.focusMinutes)
            shortBreak = assistant.shortBreakMinutes; longBreak = assistant.longBreakMinutes
            rounds = assistant.sessionsPerCycle; autoBreak = assistant.autoStartBreaks
        }
        .onChange(of: minutes) { _, value in clock.setMinutes(Int(value)) }
    }

    private var main: some View {
        UtilityCard(title: "Timer", persona: .rita, animation: completed ? .completed : running ? .working : .idle, animates: animates, number: digits, countsDown: mode != .stopwatch) {
            if !active { Button(en ? "Start" : "Iniciar", action: start).buttonStyle(IslandActionStyle(primary: true, height: 36)) }
        } controls: {
            PageChoices(values: TimerToolMode.allCases, selection: Binding(get: { mode }, set: { assistant.selectTimerMode($0) }), columns: 3, height: 32) { NSLocalizedString($0.title, comment: "") }
            if active { controls } else { setup }
            Spacer(minLength: 0)
        }
    }
    private var digits: String {
        if active { return mode == .pomodoro ? assistant.pomodoroTimeLabel : clock.timeLabel }
        switch mode { case .pomodoro: return String(format: "%02d:00", Int(focusMinutes)); case .timer: return String(format: "%02d:00", Int(minutes)); case .stopwatch: return "00:00" }
    }
    @ViewBuilder private var setup: some View {
        if mode == .stopwatch { Text(en ? "Counts up until you stop it." : "Conta para cima até você parar.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).frame(height: 82, alignment: .leading) }
        else {
            // Os tempos de sempre a um clique, na mesma linha dos do Keep Awake; a régua acerta o resto.
            PageChoices(values: mode == .pomodoro ? [15, 20, 25, 30, 45, 60] : [5, 10, 15, 30, 45, 60], selection: mode == .pomodoro ? $focusMinutes : $minutes, columns: 6, height: 32) { "\(Int($0)) m" }
            DurationRuler(value: mode == .pomodoro ? $focusMinutes : $minutes, range: mode == .pomodoro ? 5...60 : 1...180, step: mode == .pomodoro ? 5 : 1)
        }
    }
    private var controls: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(verbatim: completed ? (en ? "Time is up." : "O tempo acabou.") : mode == .pomodoro ? NSLocalizedString(assistant.activityTitle, comment: "") : running ? (en ? "Running" : "Contando") : (en ? "Paused" : "Pausado")).foregroundStyle(CompanionStyle.muted)
            if mode != .stopwatch { IslandBar(progress: mode == .pomodoro ? assistant.pomodoroProgress : clock.progress) }
            HStack(spacing: 10) {
                if !completed { Button(running ? (en ? "Pause" : "Pausar") : (en ? "Resume" : "Continuar")) { if mode == .pomodoro { assistant.togglePomodoro() } else { clock.togglePause() } }.buttonStyle(IslandActionStyle(primary: true, height: 34)) }
                Button(completed ? (en ? "New timer" : "Novo timer") : (en ? "Reset" : "Zerar")) { if mode == .pomodoro { assistant.resetPomodoro() } else { clock.reset() } }.buttonStyle(IslandActionStyle(height: 34))
                if mode == .pomodoro { Button(en ? "Finish" : "Terminar") { assistant.finishPomodoroFromWidget() }.buttonStyle(IslandActionStyle(height: 34)) }
            }
        }
    }
    private func start() {
        if mode == .pomodoro { assistant.startFocusSession(minutes: Int(focusMinutes), shortBreak: shortBreak, longBreak: longBreak, rounds: rounds, autoBreak: autoBreak) }
        else { clock.start(mode, minutes: Int(minutes)) }
        onStart()
    }

    private var week: some View {
        let days = assistant.focusLog.lastDays(7), total = days.reduce(0) { $0 + $1.minutes }, today = days.last?.minutes ?? 0
        return PageCard(title: en ? "Focus this week" : "Foco na semana") { Text(verbatim: total == 0 ? "" : (en ? "today " : "hoje ") + TodayNumbers.duration(today) + (en ? " · week " : " · semana ") + TodayNumbers.duration(total)).monospacedDigit() } content: {
            if total == 0 {
                Text(en ? "Finished Pomodoro sessions add up here, day by day." : "As sessões de Pomodoro terminadas somam aqui, dia a dia.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
            }
            WeekBars(days: days, locale: Locale(identifier: en ? "en_US" : "pt_BR")).frame(maxHeight: .infinity)
        }
    }
    private var rhythm: some View {
        PageCard(title: en ? "Pomodoro rhythm" : "Ritmo do Pomodoro", spacing: 8) { VStack(spacing: 0) {
            choice(en ? "Short break" : "Pausa curta", $shortBreak, AssistantViewModel.shortBreakLengths, " min").pageLine(first: true)
            choice(en ? "Long break" : "Pausa longa", $longBreak, AssistantViewModel.longBreakLengths, " min").pageLine()
            choice(en ? "Rounds before the long break" : "Sessões até a pausa longa", $rounds, AssistantViewModel.roundCounts, "").pageLine()
            PageToggle(title: en ? "Start breaks by itself" : "Começar as pausas sozinho", isOn: $autoBreak).pageLine()
        } }.disabled(assistant.hasActiveSession).opacity(assistant.hasActiveSession ? 0.6 : 1)
    }
    private func choice(_ title: String, _ value: Binding<Int>, _ values: [Int], _ unit: String) -> some View {
        PageSetting(title: title) {
            Menu { ForEach(values, id: \.self) { option in Button("\(option)\(unit)") { value.wrappedValue = option } } } label: {
                HStack(spacing: 6) { Text(verbatim: "\(value.wrappedValue)\(unit)").monospacedDigit(); Image(systemName: "chevron.up.chevron.down").font(.system(size: 9)) }.foregroundStyle(CompanionStyle.ink)
            }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel(title).accessibilityValue("\(value.wrappedValue)\(unit)")
        }
    }
}

/// Cartão de uma ferramenta: nome e personagem em cima, o número que manda, a ação ao lado e os ajustes.
struct UtilityCard<Action: View, Controls: View>: View {
    let title: String
    var note: String? = nil
    let persona: LocalChatPersona
    let animation: CompanionAnimation
    let animates: Bool
    let number: String
    var countsDown = true
    @ViewBuilder var action: Action
    @ViewBuilder var controls: Controls
    @Environment(\.pageFit) private var fit
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                IslandActor(persona: persona, animation: animation, size: fit.widget ? 68 : 84, animates: animates)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) { PageTitle(title); if let note { Text(verbatim: note).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1) } }
                    HStack(alignment: .center, spacing: 10) {
                        Text(verbatim: number).font(.system(size: fit.widget ? 42 : 52, weight: .thin)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText(countsDown: countsDown))
                        Spacer(minLength: 0)
                        action.fixedSize()
                    }.frame(height: fit.widget ? 46 : 58)
                }
            }
            controls
        }.padding(fit.widget ? 16 : 20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).dashCard(radius: fit.widget ? 18 : 24)
    }
}

/// Sete dias em barras finas, com o valor em cima de cada dia que teve foco. Hoje em verde.
struct WeekBars: View {
    let days: [FocusLog.Day]
    let locale: Locale
    var lit = CompanionStyle.accent
    var width: CGFloat = 24
    var body: some View {
        let top = max(1, days.map(\.minutes).max() ?? 1)
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(days) { day in
                let today = Calendar.current.isDateInToday(day.date)
                VStack(spacing: 6) {
                    Text(verbatim: day.minutes > 0 ? TodayNumbers.duration(day.minutes) : " ").font(.system(size: 11)).monospacedDigit().foregroundStyle(today ? CompanionStyle.ink : CompanionStyle.muted).lineLimit(1).minimumScaleFactor(0.7)
                    GeometryReader { area in
                        UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(day.minutes == 0 ? CompanionStyle.edge.opacity(0.12) : today ? lit : CompanionStyle.edge.opacity(0.36))
                            .frame(height: day.minutes == 0 ? 2 : max(4, area.size.height * CGFloat(day.minutes) / CGFloat(top))).frame(maxHeight: .infinity, alignment: .bottom)
                    }.frame(maxWidth: width, minHeight: 40)
                    Text(verbatim: day.date.formatted(.dateTime.weekday(.abbreviated).locale(locale)).replacingOccurrences(of: ".", with: "")).font(.system(size: 11)).foregroundStyle(today ? CompanionStyle.ink : CompanionStyle.muted)
                }.frame(maxWidth: .infinity).accessibilityElement(children: .ignore)
                    .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide).locale(locale))).accessibilityValue(TodayNumbers.duration(day.minutes))
                    .help(TodayNumbers.duration(day.minutes))
            }
        }
    }
}
