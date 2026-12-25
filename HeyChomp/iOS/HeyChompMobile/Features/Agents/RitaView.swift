import SwiftUI

/// Rita: foco e saúde. Tudo o que aparece veio do cronômetro do app ou do app Saúde.
struct RitaView: View {
    enum Section: String, CaseIterable { case today = "Hoje", training = "Treinos", body = "Corpo", week = "Semana" }

    @Environment(AppModel.self) private var app
    @State private var section = Section.today
    @State private var trainingDays = 7
    @State private var explains = false

    private var blue: Color { Color(hex: 0x7FA6F8) }

    var body: some View {
        ScreenScroll {
            AgentHeader(agent: .rita)
            Picker("Seção", selection: $section) { ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented).sensoryFeedback(.selection, trigger: section)
            switch section {
            case .today: today
            case .training: if app.health.hasData { training } else { connect }
            case .body: if app.health.hasData { bodyMeasures } else { connect }
            case .week: week
            }
            AskBar(agent: .rita)
            Text("A Rita lembra de ir ao médico. Ela não é médica.").font(.footnote).foregroundStyle(Palette.muted).frame(maxWidth: .infinity)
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
                ring("Sono", value: day?.sleepMinutes.map { Clock.span(minutes: $0) }, progress: Double(day?.sleepMinutes ?? 0) / Double(max(1, app.profile.sleepGoalMinutes)), tint: blue)
                Button { explains = true } label: { ring("Prontidão", value: data.readiness.map(String.init), progress: Double(data.readiness ?? 0) / 100, tint: Palette.ink) }
                    .buttonStyle(.hapticPlain).accessibilityHint("Mostra como é calculada")
                ring("Passos", value: day?.steps.map { $0.formatted(.number.locale(Locale(identifier: "pt_BR"))) }, progress: Double(day?.steps ?? 0) / Double(max(1, app.profile.stepGoal)), tint: Palette.accent)
            }
            if let phrase = data.readinessPhrase() { Text("Hoje: \(phrase).").font(.subheadline).foregroundStyle(Palette.muted) }
            if let day, let start = day.sleepStart, let end = day.sleepEnd, let minutes = day.sleepMinutes {
                activity(symbol: "moon.fill", tint: blue, title: "Sono", detail: "\(Clock.time(start)) até \(Clock.time(end))" + (day.deepMinutes.map { " · profundo \(Clock.span(minutes: $0))" } ?? ""), value: Clock.span(minutes: minutes)).card(padding: 8)
            }
            ForEach(data.workouts(lastDays: 1)) { workoutRow($0).card(padding: 8) }
        } else { connect }
        StandCard()
    }

    private func ring(_ title: String, value: String?, progress: Double, tint: Color) -> some View {
        VStack(spacing: 10) {
            Text(title).font(.footnote).foregroundStyle(Palette.muted)
            Ring(progress: value == nil ? 0 : progress, tint: tint, width: 7) {
                Text(value ?? "sem dado").font(value == nil ? .caption2 : .headline).monospacedDigit().foregroundStyle(value == nil ? Palette.muted : Palette.ink).minimumScaleFactor(0.6).lineLimit(1).padding(12)
            }
            .aspectRatio(1, contentMode: .fit)
        }
        .card(padding: 12)
        .accessibilityElement(children: .combine)
    }

    private var connect: some View {
        Group {
            if !app.health.isAvailable {
                EmptyCard(title: "Sem o app Saúde", text: "Este aparelho não tem o app Saúde da Apple.")
            } else if app.health.hasAsked {
                EmptyCard(title: "Nada no app Saúde ainda", text: "Se você tem dados lá e eles não aparecem, abra Saúde, toque na sua foto, Apps, HeyChomp, e libere a leitura.", action: "Tentar de novo") { Task { await app.health.reload() } }
            } else {
                EmptyCard(title: "Ligue o app Saúde", text: "A Rita lê sono, passos, coração, peso e treinos. Ela não grava nada lá. Esses dados ficam no iPhone e no seu Watch, e não vão para a nuvem.", action: "Escolher o que liberar") { Task { await app.health.request() } }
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
        let distance = item.kilometers.flatMap { $0 >= 0.1 ? "\($0.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "pt_BR")))) km" : nil }
        return activity(symbol: item.activity.symbol, tint: Color(hex: 0xF2A63B), title: item.activity.title(), detail: [Clock.day(item.start), distance, item.source].compactMap { $0 }.joined(separator: " · "), value: Clock.span(minutes: item.minutes))
    }

    // MARK: Treinos

    @ViewBuilder private var training: some View {
        let items = app.insights.workouts(lastDays: trainingDays)
        Picker("Período", selection: $trainingDays) { Text("7 dias").tag(7); Text("30 dias").tag(30); Text("90 dias").tag(90) }.pickerStyle(.segmented)
        if items.isEmpty { EmptyCard(title: "Nenhum treino no período", text: "Treinos do Apple Watch, do Strava, do Hevy e de outros apps aparecem aqui quando eles salvam no app Saúde.") }
        else {
            HStack(spacing: Metrics.spacing) {
                StatCard(label: "Tempo total", value: Clock.span(minutes: items.reduce(0) { $0 + $1.minutes }))
                StatCard(label: "Sessões", value: "\(items.count)")
            }
            .fixedSize(horizontal: false, vertical: true)
            let calories = items.compactMap(\.calories).reduce(0, +)
            if calories > 0 { StatCard(label: "Calorias nos treinos", value: calories.formatted(.number.locale(Locale(identifier: "pt_BR")))) }
            VStack(spacing: 6) { ForEach(items.prefix(30)) { workoutRow($0) } }.card(padding: 8)
        }
    }

    // MARK: Corpo

    @ViewBuilder private var bodyMeasures: some View {
        let data = app.insights, resting = data.week(\.restingHeart), variability = data.week(\.variability)
        if resting == nil, variability == nil, app.health.aerobic == nil, app.health.weight == nil {
            EmptyCard(title: "Sem medidas do corpo", text: "Coração em repouso, variabilidade e VO₂ máx. vêm do Apple Watch. O peso vem de uma balança ou do que você anotar no app Saúde.")
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if let resting { measure("Coração em repouso", resting, unit: "bpm", lowerIsBetter: true) }
                if let variability { measure("Variabilidade do coração", variability, unit: "ms", lowerIsBetter: false) }
                if let item = app.health.aerobic { ValueRow(title: "VO₂ máx.", detail: Clock.day(item.date), value: item.value.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "pt_BR")))) }
                if let item = app.health.weight { ValueRow(title: "Peso", detail: Clock.day(item.date), value: "\(item.value.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "pt_BR")))) kg") }
            }
            .card()
            Text("Média dos últimos 7 dias, comparada com os 7 anteriores.").font(.footnote).foregroundStyle(Palette.muted)
        }
    }

    private func measure(_ title: String, _ value: HealthInsights.Comparison, unit: String, lowerIsBetter: Bool) -> some View {
        let change = value.change.flatMap { $0 == 0 ? nil : $0 }
        let detail = change.map { "\($0 > 0 ? "+" : "−")\(abs($0))% na semana" } ?? (value.previous == nil ? "sem semana anterior" : "igual à semana passada")
        return ValueRow(title: title, detail: detail, value: "\(Int(value.current.rounded())) \(unit)", tint: change.map { ($0 < 0) == lowerIsBetter ? Palette.accent : Palette.warning } ?? Palette.ink)
    }

    // MARK: Semana

    @ViewBuilder private var week: some View {
        let data = app.insights, now = Date.now
        let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0 - 6, to: now) }
        let minutes = days.map { app.focus.minutes(on: $0, now: now) }, top = max(1, minutes.max() ?? 1)
        VStack(alignment: .leading, spacing: 14) {
            CardTitle(title: "Foco", trailing: Clock.span(minutes: minutes.reduce(0, +)))
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(days.indices, id: \.self) { index in
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(minutes[index] == 0 ? Palette.track : Agent.rita.tint).frame(height: max(4, 90 * Double(minutes[index]) / Double(top)))
                        Text(days[index].formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "pt_BR"))).replacingOccurrences(of: ".", with: "")).font(.caption).foregroundStyle(Palette.muted)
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
                compare("Sono", data.week { $0.sleepMinutes.map(Double.init) }) { Clock.span(minutes: Int($0)) }
                compare("Passos por dia", data.week { $0.steps.map(Double.init) }) { Int($0).formatted(.number.locale(Locale(identifier: "pt_BR"))) }
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Metrics.spacing) {
                compare("Treino", data.trainingWeek.current > 0 || data.trainingWeek.previous != nil ? data.trainingWeek : nil) { Clock.span(minutes: Int($0)) }
                StatCard(label: "Levantou", value: "\(app.archive.stands.filter { now.timeIntervalSince($0) < 7 * 86_400 }.count)", detail: "vezes em 7 dias")
            }
            .fixedSize(horizontal: false, vertical: true)
        } else { connect }
    }

    private func compare(_ title: String, _ value: HealthInsights.Comparison?, text: (Double) -> String) -> some View {
        StatCard(label: title, value: value.map { text($0.current) } ?? "sem dado", detail: value?.previous.map { "passada: \(text($0))" })
    }
}

private struct ReadinessSheet: View {
    let insights: HealthInsights

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Como calculo a prontidão").font(.title2)
                if insights.readiness == nil {
                    Text("Ainda falta dado. Preciso de pelo menos duas destas medidas hoje, e de \(HealthInsights.baselineDays) dias de coração para comparar você com você.").foregroundStyle(Palette.muted)
                }
                ForEach(insights.readinessParts, id: \.self) { part in ValueRow(title: part.title(), detail: part.detail(), value: "\(Int(part.score.rounded()))") }
                Text("A nota é a média simples destas partes. Sono é quanto você dormiu da sua meta. No coração, ficar igual à sua média de 28 dias vale 80; melhor que ela soma, pior tira. É uma regra do HeyChomp, não um exame.")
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
                        Text(focus.isPaused ? "Pausado" : focus.isActive ? "Foco agora" : "Foco").font(.footnote).foregroundStyle(Palette.muted)
                        Text(Clock.countdown(focus.remaining(at: now))).font(.system(size: 40, weight: .light)).monospacedDigit().contentTransition(.numericText())
                        Text("hoje \(Clock.span(minutes: focus.minutes(on: now, now: now))) de \(Clock.span(minutes: focus.dailyGoal))").font(.footnote).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 0)
                }
                if focus.isActive {
                    HStack(spacing: 8) {
                        Button(focus.isPaused ? "Continuar" : "Pausar") { app.changeFocus { $0.isPaused ? $0.resume(at: .now) : $0.pause(at: .now) } }.buttonStyle(.chompPrimary)
                        Button("Encerrar") { app.changeFocus { $0.stop(at: .now) } }.buttonStyle(.chompSecondary)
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
                            .accessibilityLabel("\(minutes) minutos").accessibilityAddTraits(focus.minutes == minutes ? .isSelected : [])
                        }
                    }
                    Button("Começar") {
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
                    Text("Lembrar de levantar").font(.callout)
                    Text(denied ? "Libere Notificações nos Ajustes do iPhone." : "De hora em hora, das 9h às 18h").font(.footnote).foregroundStyle(denied ? Palette.destructive : Palette.muted)
                }
            }
            HStack {
                Text(count == 0 ? "Ainda não levantou hoje" : count == 1 ? "Levantou 1 vez hoje" : "Levantou \(count) vezes hoje").font(.subheadline).foregroundStyle(Palette.muted)
                Spacer()
                Button("Levantei") { app.archive.stands.append(.now) }.foregroundStyle(Palette.accent)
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
