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

    private var blue: Color { Color(hex: 0x7FA6F8) }

    var body: some View {
        ScreenScroll {
            AgentHeader(agent: .rita)
            Picker(tr("Seção", "Section"), selection: $section) { ForEach(Section.allCases, id: \.self) { Text($0.title).tag($0) } }
                .pickerStyle(.segmented).sensoryFeedback(.selection, trigger: section)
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
        .sheet(isPresented: $explains) { ReadinessSheet(insights: app.insights) }
    }

    // MARK: Hoje

    @ViewBuilder private var today: some View {
        FocusCard()
        if app.health.hasData {
            let data = app.insights, day = data.today
            HStack(spacing: 10) {
                ring(tr("Sono", "Sleep"), value: day?.sleepMinutes.map { Clock.span(minutes: $0) }, progress: Double(day?.sleepMinutes ?? 0) / Double(max(1, app.profile.sleepGoalMinutes)), tint: blue)
                Button { explains = true } label: { ring(tr("Prontidão", "Readiness"), value: data.readiness.map(String.init), progress: Double(data.readiness ?? 0) / 100, tint: Palette.ink) }
                    .buttonStyle(.hapticPlain).accessibilityHint(tr("Mostra como é calculada", "Shows how it is calculated"))
                ring(tr("Passos", "Steps"), value: day?.steps.map { $0.formatted(.number.locale(AppLanguage.locale)) }, progress: Double(day?.steps ?? 0) / Double(max(1, app.profile.stepGoal)), tint: Palette.accent)
            }
            if let phrase = data.readinessPhrase(AppLanguage.english) { Text(tr("Hoje: \(phrase).", "Today: \(phrase).")).font(.subheadline).foregroundStyle(Palette.muted) }
            if let day, let start = day.sleepStart, let end = day.sleepEnd, let minutes = day.sleepMinutes {
                activity(symbol: "moon.fill", tint: blue, title: tr("Sono", "Sleep"), detail: tr("\(Clock.time(start)) até \(Clock.time(end))", "\(Clock.time(start)) to \(Clock.time(end))") + (day.deepMinutes.map { tr(" · profundo \(Clock.span(minutes: $0))", " · deep \(Clock.span(minutes: $0))") } ?? ""), value: Clock.span(minutes: minutes)).card(padding: 8)
            }
            ForEach(data.workouts(lastDays: 1)) { workoutRow($0).card(padding: 8) }
        } else { connect }
        StandCard()
    }

    private func ring(_ title: String, value: String?, progress: Double, tint: Color) -> some View {
        VStack(spacing: 10) {
            Text(title).font(.footnote).foregroundStyle(Palette.muted)
            Ring(progress: value == nil ? 0 : progress, tint: tint, width: 7) {
                Text(value ?? tr("sem dado", "no data")).font(value == nil ? .caption2 : .headline).monospacedDigit().foregroundStyle(value == nil ? Palette.muted : Palette.ink).minimumScaleFactor(0.6).lineLimit(1).padding(12)
            }
            .aspectRatio(1, contentMode: .fit)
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
                EmptyCard(title: tr("Ligue o app Saúde", "Connect the Health app"), text: tr("A Rita lê sono, passos, coração, peso e treinos. Ela não grava nada lá. Esses dados ficam no iPhone e no seu Watch, e não vão para a nuvem.", "Rita reads sleep, steps, heart, weight and workouts. She writes nothing there. This data stays on your iPhone and Watch, and never goes to the cloud."), action: tr("Escolher o que liberar", "Choose what to allow")) { Task { await app.health.request() } }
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

    private func workoutRow(_ item: HealthWorkout) -> some View {
        let distance = item.kilometers.flatMap { $0 >= 0.1 ? "\($0.formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.locale))) km" : nil }
        return activity(symbol: item.activity.symbol, tint: Color(hex: 0xF2A63B), title: item.activity.title(AppLanguage.english), detail: [Clock.day(item.start), distance, item.source].compactMap { $0 }.joined(separator: " · "), value: Clock.span(minutes: item.minutes))
    }

    // MARK: Treinos

    @ViewBuilder private var training: some View {
        let items = app.insights.workouts(lastDays: trainingDays)
        Picker(tr("Período", "Period"), selection: $trainingDays) { Text(tr("7 dias", "7 days")).tag(7); Text(tr("30 dias", "30 days")).tag(30); Text(tr("90 dias", "90 days")).tag(90) }.pickerStyle(.segmented)
        if items.isEmpty { EmptyCard(title: tr("Nenhum treino no período", "No workouts in this period"), text: tr("Treinos do Apple Watch, do Strava, do Hevy e de outros apps aparecem aqui quando eles salvam no app Saúde.", "Workouts from Apple Watch, Strava, Hevy and other apps show up here when they save to the Health app.")) }
        else {
            HStack(spacing: Metrics.spacing) {
                StatCard(label: tr("Tempo total", "Total time"), value: Clock.span(minutes: items.reduce(0) { $0 + $1.minutes }))
                StatCard(label: tr("Sessões", "Sessions"), value: "\(items.count)")
            }
            .fixedSize(horizontal: false, vertical: true)
            let calories = items.compactMap(\.calories).reduce(0, +)
            if calories > 0 { StatCard(label: tr("Calorias nos treinos", "Workout calories"), value: calories.formatted(.number.locale(AppLanguage.locale))) }
            VStack(spacing: 6) { ForEach(items.prefix(30)) { workoutRow($0) } }.card(padding: 8)
        }
    }

    // MARK: Corpo

    @ViewBuilder private var bodyMeasures: some View {
        let data = app.insights, resting = data.week(\.restingHeart), variability = data.week(\.variability)
        if resting == nil, variability == nil, app.health.aerobic == nil, app.health.weight == nil {
            EmptyCard(title: tr("Sem medidas do corpo", "No body measurements"), text: tr("Coração em repouso, variabilidade e VO₂ máx. vêm do Apple Watch. O peso vem de uma balança ou do que você anotar no app Saúde.", "Resting heart rate, variability and VO₂ max come from Apple Watch. Weight comes from a scale or from what you log in the Health app."))
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if let resting { measure(tr("Coração em repouso", "Resting heart rate"), resting, unit: "bpm", lowerIsBetter: true) }
                if let variability { measure(tr("Variabilidade do coração", "Heart rate variability"), variability, unit: "ms", lowerIsBetter: false) }
                if let item = app.health.aerobic { ValueRow(title: tr("VO₂ máx.", "VO₂ max"), detail: Clock.day(item.date), value: item.value.formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.locale))) }
                if let item = app.health.weight { ValueRow(title: tr("Peso", "Weight"), detail: Clock.day(item.date), value: "\(item.value.formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.locale))) kg") }
            }
            .card()
            Text(tr("Média dos últimos 7 dias, comparada com os 7 anteriores.", "Average of the last 7 days, compared with the 7 before.")).font(.footnote).foregroundStyle(Palette.muted)
        }
    }

    private func measure(_ title: String, _ value: HealthInsights.Comparison, unit: String, lowerIsBetter: Bool) -> some View {
        let change = value.change.flatMap { $0 == 0 ? nil : $0 }
        let detail = change.map { tr("\($0 > 0 ? "+" : "−")\(abs($0))% na semana", "\($0 > 0 ? "+" : "−")\(abs($0))% this week") } ?? (value.previous == nil ? tr("sem semana anterior", "no previous week") : tr("igual à semana passada", "same as last week"))
        return ValueRow(title: title, detail: detail, value: "\(Int(value.current.rounded())) \(unit)", tint: change.map { ($0 < 0) == lowerIsBetter ? Palette.accent : Palette.warning } ?? Palette.ink)
    }

    // MARK: Semana

    @ViewBuilder private var week: some View {
        let data = app.insights, now = Date.now
        let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0 - 6, to: now) }
        let minutes = days.map { app.focus.minutes(on: $0, now: now) }, top = max(1, minutes.max() ?? 1)
        VStack(alignment: .leading, spacing: 14) {
            CardTitle(title: tr("Foco", "Focus"), trailing: Clock.span(minutes: minutes.reduce(0, +)))
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(days.indices, id: \.self) { index in
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(minutes[index] == 0 ? Palette.track : Agent.rita.tint).frame(height: max(4, 90 * Double(minutes[index]) / Double(top)))
                        Text(days[index].formatted(.dateTime.weekday(.abbreviated).locale(AppLanguage.locale)).replacingOccurrences(of: ".", with: "")).font(.caption).foregroundStyle(Palette.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .bottom)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Clock.day(days[index])): \(Clock.span(minutes: minutes[index]))")
                }
            }
            .frame(height: 118, alignment: .bottom)
        }
        .card()
        if app.health.hasData {
            HStack(spacing: Metrics.spacing) {
                compare(tr("Sono", "Sleep"), data.week { $0.sleepMinutes.map(Double.init) }) { Clock.span(minutes: Int($0)) }
                compare(tr("Passos por dia", "Steps per day"), data.week { $0.steps.map(Double.init) }) { Int($0).formatted(.number.locale(AppLanguage.locale)) }
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Metrics.spacing) {
                compare(tr("Treino", "Workouts"), data.trainingWeek.current > 0 || data.trainingWeek.previous != nil ? data.trainingWeek : nil) { Clock.span(minutes: Int($0)) }
                StatCard(label: tr("Levantou", "Stood up"), value: "\(app.archive.stands.filter { now.timeIntervalSince($0) < 7 * 86_400 }.count)", detail: tr("vezes em 7 dias", "times in 7 days"))
            }
            .fixedSize(horizontal: false, vertical: true)
        } else { connect }
    }

    private func compare(_ title: String, _ value: HealthInsights.Comparison?, text: (Double) -> String) -> some View {
        StatCard(label: title, value: value.map { text($0.current) } ?? tr("sem dado", "no data"), detail: value?.previous.map { tr("passada: \(text($0))", "last: \(text($0))") })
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
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible).presentationBackground(Color(hex: 0x1C1C1E))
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
                                    .foregroundStyle(focus.minutes == minutes ? .black : Palette.ink)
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
                    Text(denied ? tr("Libere Notificações nos Ajustes do iPhone.", "Allow Notifications in iPhone Settings.") : tr("De hora em hora, das 9h às 18h", "Every hour, from 9 AM to 6 PM")).font(.footnote).foregroundStyle(denied ? Palette.destructive : Palette.muted)
                }
            }
            HStack {
                Text(count == 0 ? tr("Ainda não levantou hoje", "You haven't stood up today") : count == 1 ? tr("Levantou 1 vez hoje", "Stood up once today") : tr("Levantou \(count) vezes hoje", "Stood up \(count) times today")).font(.subheadline).foregroundStyle(Palette.muted)
                Spacer()
                Button(tr("Levantei", "I stood up")) { app.archive.stands.append(.now) }.foregroundStyle(Palette.accent)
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
