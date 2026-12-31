import SwiftUI

/// Rita: foco e saúde. Tudo o que aparece veio do cronômetro do app ou do app Saúde.
struct RitaView: View {
    enum Section: String, CaseIterable {
        case today, training, body, week
        var title: String {
            switch self {
            case .today: tr("Hoje", "Today")
            case .training: tr("Treinos", "Workouts")
            case .body: tr("Corpo", "Body")
            case .week: tr("Semana", "Week")
            }
        }
    }

    @Environment(AppModel.self) private var app
    @State private var section = Section.today
    @State private var trainingDays = 7
    @State private var explains = false
    /// Quantos dias para trás a aba Hoje está mostrando.
    @State private var back = 0

    private static let blue = Color(hex: 0x7FA6F8), orange = Color(hex: 0xF2A63B)
    private var purple: Color { Agent.rita.tint }
    private var shownDay: Date { Calendar.current.date(byAdding: .day, value: -back, to: .now) ?? .now }

    var body: some View {
        ScreenScroll {
            header
            Tabs(items: Section.allCases, selection: $section, tint: purple) { $0.title }
            switch section {
            case .today: today
            case .training: if app.health.hasData { training } else { connect }
            case .body: if app.health.hasData { bodyMeasures } else { connect }
            case .week: week
            }
            AskBar(agent: .rita)
            Text(tr("A Rita lembra de ir ao médico. Ela não é médica.", "Rita reminds you to see a doctor. She isn't one.")).font(.footnote).foregroundStyle(Palette.muted).frame(maxWidth: .infinity)
        }
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await app.health.reload() }
        .sheet(isPresented: $explains) { ReadinessSheet(insights: app.health.insights(back: back, sleepGoal: app.profile.sleepGoalMinutes)) }
        .onChange(of: section) { back = 0 }
    }

    private var header: some View {
        let phrase = app.health.hasData ? app.health.insights(back: back, sleepGoal: app.profile.sleepGoalMinutes).readinessPhrase(AppLanguage.english) : nil
        return HStack(spacing: 12) {
            AgentAvatar(agent: .rita, size: 50)
            VStack(alignment: .leading, spacing: 2) {
                Text(section == .today && back == 1 ? tr("Ontem", "Yesterday") : section == .today && back > 1 ? Clock.day(shownDay) : "Rita").font(.title2).accessibilityAddTraits(.isHeader)
                Text([Clock.day(shownDay), section == .today ? phrase : nil].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(Palette.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if section == .today, app.health.hasData {
                HStack(spacing: 0) {
                    step("chevron.left", tr("Dia anterior", "Previous day"), 1).disabled(back >= 27)
                    step("chevron.right", tr("Dia seguinte", "Next day"), -1).disabled(back == 0)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).fill(purple.opacity(0.13)))
        .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).strokeBorder(purple.opacity(0.22)))
    }

    private func step(_ symbol: String, _ label: String, _ value: Int) -> some View {
        Button { withAnimation(Motion.page) { back = min(27, max(0, back + value)) } } label: { Image(systemName: symbol).font(.body.weight(.medium)).frame(width: 40, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.hapticPlain).foregroundStyle((value < 0 && back == 0) || (value > 0 && back >= 27) ? Palette.track : Palette.ink).accessibilityLabel(label)
    }

    // MARK: Hoje

    @ViewBuilder private var today: some View {
        if app.health.hasData {
            let goal = app.profile.sleepGoalMinutes, data = app.health.insights(back: back, sleepGoal: goal), before = app.health.insights(back: back + 1, sleepGoal: goal), day = data.today, last = before.today
            HStack(alignment: .top, spacing: 10) {
                Button { explains = true } label: {
                    ring(tr("Prontidão", "Readiness"), value: data.readiness.map(String.init), progress: Double(data.readiness ?? 0) / 100, tint: Palette.ink,
                         change: Self.difference(data.readiness, before.readiness), text: String.init)
                }
                .buttonStyle(.hapticPlain).accessibilityHint(tr("Mostra como é calculada", "Shows how it is calculated"))
                ring(tr("Sono", "Sleep"), value: day?.sleepMinutes.map { Clock.span(minutes: $0) }, progress: Double(day?.sleepMinutes ?? 0) / Double(max(1, goal)), tint: Self.blue,
                     change: Self.difference(day?.sleepMinutes, last?.sleepMinutes)) { Clock.span(minutes: $0) }
                ring(tr("Passos", "Steps"), value: day?.steps.map(Self.number), progress: Double(day?.steps ?? 0) / Double(max(1, app.profile.stepGoal)), tint: Palette.accent,
                     change: back == 0 ? nil : Self.difference(day?.steps, last?.steps), text: Self.number)
            }
            let training = data.workouts(lastDays: 1)
            if day?.sleepMinutes != nil || !training.isEmpty || day?.energy != nil {
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle(title: tr("Atividades", "Activities"), trailing: day?.energy.map { "\(Self.number($0)) kcal" }).padding(.horizontal, 8).padding(.top, 8)
                    if let day, let start = day.sleepStart, let end = day.sleepEnd, let minutes = day.sleepMinutes {
                        activity(symbol: "moon.fill", tint: Self.blue, title: tr("Sono", "Sleep"), detail: tr("\(Clock.time(start)) até \(Clock.time(end))", "\(Clock.time(start)) to \(Clock.time(end))") + (day.deepMinutes.map { tr(" · profundo \(Clock.span(minutes: $0))", " · deep \(Clock.span(minutes: $0))") } ?? ""), value: Clock.span(minutes: minutes))
                    }
                    ForEach(training) { workoutRow($0, dated: false) }
                }
                .card(padding: 8)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(tr("Esta semana e a passada", "This week and last")).font(.headline.weight(.medium)).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(tr("média por dia", "daily average")).font(.footnote).foregroundStyle(Palette.muted)
            }
            .padding(.top, 6)
            HStack(spacing: Metrics.spacing) {
                compare(tr("Sono", "Sleep"), data.week { $0.sleepMinutes.map(Double.init) }, tint: Self.blue) { Clock.span(minutes: Int($0)) }
                compare(tr("Passos", "Steps"), data.week { $0.steps.map(Double.init) }, tint: Palette.accent) { Self.number(Int($0)) }
            }
            .fixedSize(horizontal: false, vertical: true)
        } else { connect }
        if back == 0, app.health.asksForMovement {
            EmptyCard(title: tr("Completar os dados da Rita", "Complete Rita's data"), text: tr("Faltam o gasto em repouso, os anéis, a distância, o tempo de pé e o movimento. Com eles a Rita soma o seu dia e para de mandar levantar quem já está andando.", "Resting calories, rings, distance, standing time and movement are missing. With them Rita adds up your day and stops telling you to stand when you're already walking."), action: tr("Completar os dados", "Complete the data")) { Task { await app.health.request() } }
        }
        if back == 0 { FocusCard(); StandCard() }
    }

    private static func difference(_ now: Int?, _ before: Int?) -> Int? { now.flatMap { now in before.map { now - $0 } } }
    private static func number(_ value: Int) -> String { value.formatted(.number.locale(AppLanguage.locale)) }
    private static func decimal(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.locale)) }

    private func ring(_ title: String, value: String?, progress: Double, tint: Color, change: Int?, text: @escaping (Int) -> String) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.footnote.weight(.medium)).foregroundStyle(Palette.muted)
            Ring(progress: value == nil ? 0 : progress, tint: tint, width: 8) {
                Text(value ?? tr("sem dado", "no data")).font(value == nil ? .caption2 : .title3).monospacedDigit().foregroundStyle(value == nil ? Palette.muted : Palette.ink).minimumScaleFactor(0.5).lineLimit(1).padding(13)
            }
            .aspectRatio(1, contentMode: .fit).animation(Motion.page, value: progress)
            Trend(change: change, text: text)
        }
        .card(padding: 12)
        .accessibilityElement(children: .combine)
    }

    private var connect: some View {
        Group {
            if !app.health.isAvailable {
                EmptyCard(title: tr("Sem o app Saúde", "No Health app"), text: tr("Este aparelho não tem o app Saúde da Apple.", "This device doesn't have Apple's Health app."))
            } else if app.health.hasAsked {
                EmptyCard(title: tr("Nada no app Saúde ainda", "Nothing in the Health app yet"), text: tr("Se você tem dados lá e eles não aparecem, abra Saúde, toque na sua foto, Apps, HeyChomp, e libere a leitura.", "If you have data there and it doesn't show up, open Health, tap your photo, Apps, HeyChomp, and allow reading."), action: tr("Tentar de novo", "Try again")) { Task { await app.health.reload() } }
            } else {
                EmptyCard(title: tr("Ligue o app Saúde", "Connect the Health app"), text: tr("A Rita lê sono, passos, coração, peso e treinos. Ela não grava nada lá. Os dados ficam no iPhone e no seu Watch, e só saem se você ligar a saúde no seu Mac.", "Rita reads sleep, steps, heart, weight and workouts. She writes nothing there. The data stays on your iPhone and Watch, and only leaves if you turn on health for your Mac."), action: tr("Escolher o que liberar", "Choose what to allow")) { Task { await app.health.request() } }
            }
        }
    }

    private func activity(symbol: String, tint: Color, title: String, detail: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(.black).frame(width: 42, height: 42).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(Palette.muted)
            }
            Spacer()
            Text(value).font(.headline).monospacedDigit()
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: Metrics.insetRadius, style: .continuous).fill(Palette.inset))
        .accessibilityElement(children: .combine)
    }

    private static func measured(_ item: (value: Double, unit: String)) -> String { decimal(item.value) + " " + item.unit }

    private func workoutRow(_ item: HealthWorkout, dated: Bool = true) -> some View {
        let distance = item.kilometers.flatMap { $0 >= 0.1 ? Self.measured(DisplayUnits().distance($0)) : nil }
        let beat = app.health.average(of: item).map { "\($0) bpm" }
        return activity(symbol: item.activity.symbol, tint: Self.orange, title: item.activity.title(AppLanguage.english), detail: [dated ? Clock.day(item.start) : nil, distance, beat, item.source].compactMap { $0 }.joined(separator: " · "), value: Clock.span(minutes: item.minutes))
    }

    // MARK: Treinos

    @ViewBuilder private var training: some View {
        let items = app.insights.workouts(lastDays: trainingDays), calories = items.compactMap(\.calories).reduce(0, +), summary = TrainingSummary(items: items)
        // O mês recebe todos os treinos lidos; os dias escolhidos embaixo só valem para a lista.
        if !app.health.workouts.isEmpty { TrainingCalendar(workouts: app.health.workouts, tint: Self.orange) }
        Tabs(items: [7, 15, 30, 90], selection: $trainingDays, tint: Palette.ink, onTint: Palette.page) { tr("\($0) dias", "\($0) days") }
        if items.isEmpty { EmptyCard(title: tr("Nenhum treino no período", "No workouts in this period"), text: tr("Treinos do Apple Watch, do Strava, do Hevy e de outros apps aparecem aqui quando eles salvam no app Saúde.", "Workouts from Apple Watch, Strava, Hevy and other apps show up here when they save to the Health app.")) }
        else {
            HStack(spacing: Metrics.spacing) {
                figure(tr("Tempo total", "Total time"), Clock.span(minutes: items.reduce(0) { $0 + $1.minutes }), Self.blue)
                figure(tr("Sessões", "Sessions"), "\(items.count)", Palette.accent)
            }
            HStack(spacing: Metrics.spacing) {
                figure(tr("Calorias", "Calories"), calories > 0 ? Self.number(calories) : tr("sem dado", "no data"), Self.orange)
                figure(tr("Perfil", "Profile"), summary.profile.map { $0.title(AppLanguage.english) }.joined(separator: " + "), purple)
            }
            zones(items)
            if !summary.records.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    CardTitle(title: tr("Recordes do período", "Best in this period"))
                    HStack(spacing: 8) {
                        ForEach(summary.records) { item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).font(.footnote).foregroundStyle(Palette.muted)
                                Text(item.value).font(.title3).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                                Text(Clock.day(item.date)).font(.caption).foregroundStyle(Palette.muted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.inset)).accessibilityElement(children: .combine)
                        }
                    }
                }
                .card()
            }
            VStack(spacing: 6) { ForEach(items.prefix(30)) { workoutRow($0) } }.card(padding: 8)
        }
    }

    private func figure(_ title: String, _ value: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.footnote.weight(.medium)).foregroundStyle(tint)
            Text(value).font(.title2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
        }
        .card().accessibilityElement(children: .combine)
    }

    @ViewBuilder private func zones(_ items: [HealthWorkout]) -> some View {
        if let zones = app.health.zones(items) {
            let top = max(1, zones.minutes.max() ?? 1), colors = [Self.blue, Color(hex: 0x5CC8E8), Palette.accent, Self.orange, Palette.destructive]
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: tr("Zonas do coração", "Heart zones"))
                ForEach((0..<5).reversed(), id: \.self) { index in
                    HStack(spacing: 10) {
                        Text(tr("Zona \(index + 1)", "Zone \(index + 1)")).font(.subheadline).frame(width: 54, alignment: .leading)
                        ProgressTrack(progress: Double(zones.minutes[index]) / Double(top), tint: colors[index])
                        Text(Clock.span(minutes: zones.minutes[index])).font(.subheadline).monospacedDigit().frame(width: 62, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
                Text(tr("De 50% a 100% da sua máxima medida em treino nos últimos 90 dias: \(zones.peak) bpm.", "From 50% to 100% of the highest rate measured in your workouts over the last 90 days: \(zones.peak) bpm.")).font(.footnote).foregroundStyle(Palette.muted)
            }
            .card()
        } else if app.health.asksForHeart {
            EmptyCard(title: tr("Zonas do coração", "Heart zones"), text: tr("Para mostrar o esforço de cada treino, a Rita precisa ler os batimentos.", "To show how hard each workout was, Rita needs to read your heart rate."), action: tr("Liberar batimentos", "Allow heart rate")) { Task { await app.health.request() } }
        }
    }

    // MARK: Corpo

    @ViewBuilder private var bodyMeasures: some View {
        let data = app.insights, resting = data.week(\.restingHeart), variability = data.week(\.variability)
        if resting == nil, variability == nil, app.health.aerobic == nil, app.health.weight == nil {
            EmptyCard(title: tr("Sem medidas do corpo", "No body measurements"), text: tr("Coração em repouso, variabilidade e VO₂ máx. vêm do Apple Watch. O peso vem de uma balança ou do que você anotar no app Saúde.", "Resting heart rate, variability and VO₂ max come from Apple Watch. Weight comes from a scale or from what you log in the Health app."))
        } else {
            Group {
                if let pulse = app.health.pulse { HeartHalo(rate: Int(pulse.value.rounded()), measuredAt: pulse.date, resting: app.health.lastResting, tint: purple) }
                else if app.health.asksForHeart { EmptyCard(title: tr("Batimento de agora", "Heart rate now"), text: tr("Libere os batimentos para ver a última medida do Apple Watch.", "Allow heart rate to see your Apple Watch's latest reading."), action: tr("Liberar", "Allow")) { Task { await app.health.request() } } }
            }
            .task(id: app.health.asksForHeart) { await app.health.followPulse() }
            if !data.readinessParts.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    CardTitle(title: tr("O que pesa hoje", "What matters today"))
                    ForEach(data.readinessParts, id: \.self) { part in
                        ValueRow(title: part.title(AppLanguage.english), detail: part.detail(AppLanguage.english), value: part.score >= 80 ? tr("ajuda", "helps") : part.score >= 60 ? tr("neutro", "neutral") : tr("atrapalha", "hurts"),
                                 tint: part.score >= 80 ? Palette.accent : part.score >= 60 ? Palette.muted : Palette.destructive)
                    }
                }
                .card()
            }
            if let resting { trend(tr("Repouso, média de 7 dias", "Resting, 7-day average"), resting, unit: "bpm", lowerIsBetter: true, values: data.lastDays(28).map { $0?.restingHeart }, tint: purple) }
            if let variability { trend(tr("Variabilidade do coração", "Heart rate variability"), variability, unit: "ms", lowerIsBetter: false, values: data.lastDays(28).map { $0?.variability }, tint: Palette.accent) }
            if app.health.aerobic != nil || app.health.weight != nil {
                HStack(spacing: Metrics.spacing) {
                    if let item = app.health.aerobic { StatCard(label: tr("VO₂ máx.", "VO₂ max"), value: Self.decimal(item.value), detail: Clock.day(item.date)) }
                    if let item = app.health.weight { StatCard(label: tr("Peso", "Weight"), value: Self.measured(DisplayUnits().weight(item.value)), detail: Clock.day(item.date)) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            Text(tr("Média dos últimos 7 dias, comparada com os 7 anteriores. As linhas mostram 28 dias.", "Average of the last 7 days, compared with the 7 before. The lines show 28 days.")).font(.footnote).foregroundStyle(Palette.muted)
        }
    }

    private func trend(_ title: String, _ value: HealthInsights.Comparison, unit: String, lowerIsBetter: Bool, values: [Double?], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.subheadline).foregroundStyle(Palette.muted)
                Spacer()
                Trend(change: value.change, lowerIsBetter: lowerIsBetter) { "\($0)%" }
            }
            HStack(alignment: .bottom, spacing: 18) {
                HStack(alignment: .firstTextBaseline, spacing: 4) { Text("\(Int(value.current.rounded()))").font(.largeTitle.weight(.light)).monospacedDigit(); Text(unit).font(.footnote).foregroundStyle(Palette.muted) }
                Sparkline(values: values, tint: tint).frame(height: 46)
            }
        }
        .card().accessibilityElement(children: .combine)
    }

    // MARK: Semana

    @ViewBuilder private var week: some View {
        let data = app.insights, now = Date.now
        let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0 - 6, to: now) }
        let minutes = days.map { app.focus.minutes(on: $0, now: now) }
        bars(tr("Foco", "Focus"), days: days, values: minutes, total: Clock.span(minutes: minutes.reduce(0, +)), tint: purple) { Clock.span(minutes: $0) }
        if app.health.hasData {
            let recent = data.lastDays(7), sleep = recent.map { $0?.sleepMinutes ?? 0 }
            if let mean = data.week({ $0.sleepMinutes.map(Double.init) }) {
                bars(tr("Sono", "Sleep"), days: days, values: sleep, total: tr("média \(Clock.span(minutes: Int(mean.current)))", "average \(Clock.span(minutes: Int(mean.current)))"), tint: Self.blue) { Clock.span(minutes: $0) }
            }
            HStack(spacing: Metrics.spacing) {
                compare(tr("Treino", "Workouts"), data.trainingWeek.current > 0 || data.trainingWeek.previous != nil ? data.trainingWeek : nil, tint: Self.orange) { Clock.span(minutes: Int($0)) }
                compare(tr("Passos por dia", "Steps per day"), data.week { $0.steps.map(Double.init) }, tint: Palette.accent) { Self.number(Int($0)) }
            }
            .fixedSize(horizontal: false, vertical: true)
            StatCard(label: tr("Levantou", "Stood up"), value: "\(app.archive.stands.filter { now.timeIntervalSince($0) < 7 * 86_400 }.count)", detail: tr("vezes em 7 dias", "times in 7 days"))
        } else { connect }
    }

    private func bars(_ title: String, days: [Date], values: [Int], total: String, tint: Color, text: @escaping (Int) -> String) -> some View {
        let top = max(1, values.max() ?? 1)
        return VStack(alignment: .leading, spacing: 14) {
            CardTitle(title: title, trailing: total)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(zip(days, values).enumerated()), id: \.offset) { _, item in
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(item.1 == 0 ? Palette.track : tint).frame(height: max(4, 90 * Double(item.1) / Double(top)))
                        Text(item.0.formatted(.dateTime.weekday(.abbreviated).locale(AppLanguage.locale)).replacingOccurrences(of: ".", with: "")).font(.caption).foregroundStyle(Palette.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .bottom)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Clock.day(item.0)): \(text(item.1))")
                }
            }
            .frame(height: 118, alignment: .bottom)
        }
        .card()
    }

    private func compare(_ title: String, _ value: HealthInsights.Comparison?, tint: Color, text: (Double) -> String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text(title).font(.footnote).foregroundStyle(Palette.muted); Spacer(minLength: 4); Trend(change: value?.change) { "\($0)%" } }
            Text(value.map { text($0.current) } ?? tr("sem dado", "no data")).font(Typography.number).monospacedDigit().foregroundStyle(value == nil ? Palette.muted : tint).lineLimit(1).minimumScaleFactor(0.6)
            Text(value?.previous.map { tr("passada: \(text($0))", "last: \(text($0))") } ?? " ").font(.footnote).foregroundStyle(Palette.muted)
        }
        .card().accessibilityElement(children: .combine)
    }
}

/// Os dias de treino do mês, como no Mac: o atual e os dois anteriores.
private struct TrainingCalendar: View {
    let workouts: [HealthWorkout]
    let tint: Color
    @Environment(\.dynamicTypeSize) private var size
    @State private var back = 0
    private static let deepest = 2
    private var calendar: Calendar { var calendar = Calendar.current; calendar.locale = AppLanguage.locale; return calendar }

    var body: some View {
        let calendar = calendar, month = TrainingMonth(workouts, month: calendar.date(byAdding: .month, value: -back, to: .now) ?? .now, calendar: calendar)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                Text(title(month.start, calendar)).font(.headline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                step("chevron.left", tr("Mês anterior", "Previous month"), 1, off: back >= Self.deepest)
                step("chevron.right", tr("Próximo mês", "Next month"), -1, off: back == 0)
            }
            // Sete colunas não crescem com a letra: sem este teto, o dia viraria reticências.
            grid(month, calendar).dynamicTypeSize(...DynamicTypeSize.xxLarge)
            let totals = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            totals {
                figure("\(month.count)", month.count == 1 ? tr("treino", "workout") : tr("treinos", "workouts"))
                figure(Clock.span(minutes: month.minutes), tr("duração", "duration"))
                if let calories = month.calories { figure(calories.formatted(.number.locale(AppLanguage.locale)), "kcal") }
            }
        }
        .card()
    }

    /// O ano só aparece quando não é o de hoje.
    private func title(_ start: Date, _ calendar: Calendar) -> String {
        let name = start.formatted(.dateTime.month(.wide).locale(AppLanguage.locale)).capitalized(with: AppLanguage.locale), year = calendar.component(.year, from: start)
        return calendar.isDate(start, equalTo: .now, toGranularity: .year) ? name : tr("\(name) de \(year)", "\(name) \(year)")
    }

    private func grid(_ month: TrainingMonth, _ calendar: Calendar) -> some View {
        let names = calendar.veryShortStandaloneWeekdaySymbols, first = calendar.firstWeekday - 1
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
            ForEach(0..<7, id: \.self) { at in Text(names[(first + at) % 7]).font(.caption).foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.5).frame(height: 20).accessibilityHidden(true) }
            ForEach(0..<month.blanks, id: \.self) { at in Color.clear.frame(height: 36).id("vazio-\(at)").accessibilityHidden(true) }
            ForEach(month.days, id: \.self) { day in
                let done = month.workouts[day] ?? []
                Text("\(calendar.component(.day, from: day))").font(.subheadline.weight(done.isEmpty ? .regular : .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).padding(4)
                    .foregroundStyle(!done.isEmpty ? .black : day > .now ? Palette.muted : Palette.ink)
                    .frame(width: 36, height: 36)
                    .background { if !done.isEmpty { Circle().fill(tint) } }
                    .overlay { if calendar.isDateInToday(day) { Circle().strokeBorder(Palette.ink, lineWidth: 1.5) } }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(day.formatted(.dateTime.day().month(.wide).locale(AppLanguage.locale)))
                    .accessibilityValue(done.map { $0.activity.title(AppLanguage.english) + ", " + Clock.span(minutes: $0.minutes) }.joined(separator: ". "))
            }
        }
    }

    private func figure(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.title3).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            Text(name).font(.footnote).foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func step(_ symbol: String, _ label: String, _ value: Int, off: Bool) -> some View {
        Button { withAnimation(Motion.page) { back = min(Self.deepest, max(0, back + value)) } } label: { Image(systemName: symbol).font(.body.weight(.medium)).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.hapticPlain).foregroundStyle(off ? Palette.track : Palette.ink).disabled(off).accessibilityLabel(label)
    }
}

/// Abas do desenho: só a escolhida acende.
private struct Tabs<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let tint: Color
    var onTint = Color.black
    let title: (Item) -> String

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.self) { item in
                Button { withAnimation(Motion.page) { selection = item } } label: {
                    Text(title(item)).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(item == selection ? onTint : Palette.muted)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(item == selection ? tint : .clear)).contentShape(Rectangle())
                }
                .buttonStyle(.hapticPlain).accessibilityAddTraits(item == selection ? .isSelected : [])
            }
        }
        .padding(4).background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Palette.glass))
    }
}

/// Quanto mudou, com seta. A cor diz se foi bom.
private struct Trend: View {
    let change: Int?
    var lowerIsBetter = false
    let text: (Int) -> String

    var body: some View {
        if let change, change != 0 {
            Label(text(abs(change)), systemImage: change > 0 ? "arrow.up" : "arrow.down").labelStyle(Tight())
                .font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle((change > 0) != lowerIsBetter ? Palette.accent : Palette.destructive)
                .accessibilityLabel(change > 0 ? tr("subiu \(text(abs(change)))", "up \(text(abs(change)))") : tr("caiu \(text(abs(change)))", "down \(text(abs(change)))"))
        } else { Text(change == 0 ? tr("igual", "same") : " ").font(.caption).foregroundStyle(Palette.muted) }
    }

    private struct Tight: LabelStyle {
        func makeBody(configuration: Configuration) -> some View { HStack(spacing: 3) { configuration.icon.imageScale(.small); configuration.title } }
    }
}

/// Dia sem leitura abre um vão na linha, em vez de inventar um valor.
private struct Sparkline: View {
    let values: [Double?]
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let known = values.compactMap { $0 }
            guard known.count > 1, let low = known.min(), let high = known.max() else { return }
            let span = max(high - low, 1), area = size.height - 8
            func point(_ index: Int, _ value: Double) -> CGPoint { CGPoint(x: 4 + (size.width - 8) * Double(index) / Double(max(1, values.count - 1)), y: 4 + area * (1 - (value - low) / span)) }
            var path = Path(), isOpen = false, last: CGPoint?
            for (index, value) in values.enumerated() {
                guard let value else { isOpen = false; continue }
                let here = point(index, value)
                if isOpen { path.addLine(to: here) } else { path.move(to: here); isOpen = true }
                last = here
            }
            context.stroke(path, with: .color(tint), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            if let last { context.fill(Path(ellipseIn: CGRect(x: last.x - 3.5, y: last.y - 3.5, width: 7, height: 7)), with: .color(Palette.ink)) }
        }
        .accessibilityHidden(true)
    }
}

/// O último batimento medido, no centro de anéis que respiram no ritmo dele.
private struct HeartHalo: View {
    let rate: Int
    let measuredAt: Date
    let resting: HealthReading?
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        ZStack {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: calm)) { frame in
                let beat = calm ? 0 : pow(max(0, sin(frame.date.timeIntervalSinceReferenceDate * .pi * Double(rate) / 60)), 6)
                Canvas { context, size in
                    let center = CGPoint(x: size.width / 2, y: size.height / 2), base = size.height / 2 - 8
                    func circle(_ radius: Double) -> Path { Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)) }
                    context.fill(circle(base), with: .radialGradient(Gradient(colors: [tint.opacity(0.26), tint.opacity(0.02)]), center: center, startRadius: base * 0.3, endRadius: base))
                    for (index, share) in [0.66, 0.82, 0.98].enumerated() {
                        context.stroke(circle(base * share * (1 + 0.025 * beat)), with: .color(tint.opacity([0.6, 0.35, 0.2][index])), style: StrokeStyle(lineWidth: 1.4, dash: index == 0 ? [] : [2, 5]))
                    }
                }
            }
            VStack(spacing: 2) {
                Text("\(rate)").font(.system(size: 60, weight: .thin)).monospacedDigit()
                TimelineView(.everyMinute) { Text("bpm, \(Clock.ago(measuredAt, now: $0.date))").font(.caption).foregroundStyle(Palette.muted) }
                if let resting { Text(tr("Repouso \(Int(resting.value.rounded())), \(Calendar.current.isDateInToday(resting.date) ? "hoje" : Clock.day(resting.date))", "Resting \(Int(resting.value.rounded())), \(Calendar.current.isDateInToday(resting.date) ? "today" : Clock.day(resting.date))")).font(.caption).foregroundStyle(tint) }
            }
        }
        .frame(height: 252).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

private struct ReadinessSheet: View {
    let insights: HealthInsights

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(tr("Como calculo a prontidão", "How I calculate readiness")).font(.title2)
                if insights.readiness == nil {
                    Text(tr("Ainda falta dado. Preciso de pelo menos duas destas medidas hoje, e de \(HealthInsights.baselineDays) dias de coração para comparar você com você.", "There isn't enough data yet. I need at least two of these measurements today, and \(HealthInsights.baselineDays) days of heart data to compare you with yourself.")).foregroundStyle(Palette.muted)
                }
                ForEach(insights.readinessParts, id: \.self) { part in ValueRow(title: part.title(AppLanguage.english), detail: part.detail(AppLanguage.english), value: "\(Int(part.score.rounded()))") }
                Text(tr("A nota é a média simples destas partes. Sono é quanto você dormiu da sua meta. No coração, ficar igual à sua média de 28 dias vale 80; melhor que ela soma, pior tira. É uma regra do HeyChomp, não um exame.", "The score is the simple average of these parts. Sleep is how much of your goal you slept. For the heart, matching your 28-day average is worth 80; better adds, worse subtracts. It is a HeyChomp rule, not a medical test."))
                    .font(.subheadline).foregroundStyle(Palette.muted)
            }
            .padding(24)
        }
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible).presentationBackground(Palette.sheet)
    }
}

struct FocusCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let focus = app.focus, now = context.date
            VStack(spacing: 14) {
                HStack(spacing: 20) {
                    Ring(progress: focus.progress(at: now)) { EmptyView() }.frame(width: 92, height: 92).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(focus.isPaused ? tr("Pausado", "Paused") : focus.isActive ? tr("Foco agora", "Focus now") : tr("Foco", "Focus")).font(.footnote).foregroundStyle(Palette.muted)
                        Text(Clock.countdown(focus.remaining(at: now))).font(.system(size: 40, weight: .light)).monospacedDigit().contentTransition(.numericText())
                        Text(tr("hoje \(Clock.span(minutes: focus.minutes(on: now, now: now))) de \(Clock.span(minutes: focus.dailyGoal))", "today \(Clock.span(minutes: focus.minutes(on: now, now: now))) of \(Clock.span(minutes: focus.dailyGoal))")).font(.footnote).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 0)
                }
                if focus.isActive {
                    HStack(spacing: 8) {
                        Button(focus.isPaused ? tr("Continuar", "Continue") : tr("Pausar", "Pause")) { app.changeFocus { $0.isPaused ? $0.resume(at: .now) : $0.pause(at: .now) } }.buttonStyle(.chompPrimary)
                        Button(tr("Encerrar", "End")) { app.changeFocus { $0.stop(at: .now) } }.buttonStyle(.chompSecondary)
                    }
                } else {
                    HStack(spacing: 8) {
                        ForEach(FocusTimer.choices, id: \.self) { minutes in
                            Button { app.changeFocus { $0.minutes = minutes } } label: {
                                Text("\(minutes)").font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 40)
                                    .foregroundStyle(focus.minutes == minutes ? Palette.page : Palette.ink)
                                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(focus.minutes == minutes ? Palette.ink : Palette.raised))
                            }
                            .buttonStyle(.hapticPlain)
                            .accessibilityLabel(tr("\(minutes) minutos", "\(minutes) minutes")).accessibilityAddTraits(focus.minutes == minutes ? .isSelected : [])
                        }
                    }
                    Button(tr("Começar", "Start")) {
                        app.changeFocus { $0.start(at: .now) }
                        Task { if await Alerts.status() == .notDetermined { await Alerts.request(); Alerts.focusEnds(at: app.focus.endsAt) } }
                    }
                    .buttonStyle(.chompPrimary)
                }
            }
            .card()
        }
    }
}

private struct StandCard: View {
    @Environment(AppModel.self) private var app
    @State private var denied = false

    var body: some View {
        let count = app.archive.stands.filter { Calendar.current.isDateInToday($0) }.count
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(get: { app.profile.standReminders }, set: set)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Lembrar de levantar", "Remind me to stand up")).font(.callout)
                    Text(denied ? tr("Libere Notificações nos Ajustes do iPhone.", "Allow Notifications in iPhone Settings.") : tr("De hora em hora, das 9h às 18h, se você estiver parado", "Every hour, from 9 AM to 6 PM, if you are still")).font(.footnote).foregroundStyle(denied ? Palette.destructive : Palette.muted)
                }
            }
            HStack {
                Text(count == 0 ? tr("Ainda não levantou hoje", "You haven't stood up today") : count == 1 ? tr("Levantou 1 vez hoje", "Stood up once today") : tr("Levantou \(count) vezes hoje", "Stood up \(count) times today")).font(.subheadline).foregroundStyle(Palette.muted)
                Spacer()
                Button(tr("Levantei", "I stood up")) { app.archive.stands.append(.now) }.foregroundStyle(Palette.accent)
            }
            if let moved = app.health.movedAt {
                Text(tr("Andou ou ficou de pé às \(Clock.time(moved))", "Walked or stood at \(Clock.time(moved))")).font(.footnote).foregroundStyle(Palette.muted)
            }
        }
        .card()
    }

    private func set(_ on: Bool) {
        Task {
            denied = on ? !(await Alerts.request()) : false
            app.profile.standReminders = on && !denied
            await Alerts.stand(app.profile.standReminders)
        }
    }
}
