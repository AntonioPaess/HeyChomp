import SwiftUI

/// O que cabe num cartão pequeno: a prontidão, senão o sono, senão os passos. Dado velho não
/// passa por dado de hoje.
struct HealthBrief: Equatable {
    var value: String
    var detail: String
    var quiet = false

    init(_ snapshot: HealthSnapshot, now: Date = .now, en: Bool) {
        let insights = snapshot.insights(now: now), day = insights.today, locale = Locale(identifier: en ? "en_US" : "pt_BR")
        let slept = day?.sleepMinutes.map { (en ? "slept " : "dormiu ") + HealthText.span($0) }
        let walked = day?.steps.map { $0.formatted(.number.locale(locale)) }
        if let score = insights.readiness {
            value = "\(score)"; detail = [en ? "readiness" : "prontidão", slept].compactMap { $0 }.joined(separator: " · ")
        } else if let minutes = day?.sleepMinutes {
            value = HealthText.span(minutes); detail = [en ? "of sleep" : "de sono", walked.map { $0 + (en ? " steps" : " passos") }].compactMap { $0 }.joined(separator: " · ")
        } else if let walked {
            value = walked; detail = en ? "steps today" : "passos hoje"
        } else {
            value = en ? "No reading today" : "Sem leitura hoje"; detail = Self.age(snapshot.readAt, now: now, en: en); quiet = true
        }
    }
    static func age(_ date: Date, now: Date, en: Bool) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60)), hours = minutes / 60, days = hours / 24
        if minutes < 1 { return en ? "read just now" : "lido agora" }
        let span = minutes < 60 ? "\(minutes) min" : hours < 24 ? "\(hours) h" : en ? "\(days) \(days == 1 ? "day" : "days")" : "\(days) \(days == 1 ? "dia" : "dias")"
        return en ? "read \(span) ago" : "lido há \(span)"
    }
}

/// O cartão de Saúde do Hoje. Só existe com dado recebido.
struct HealthFigure: View {
    let snapshot: HealthSnapshot
    let en: Bool
    let action: () -> Void
    var body: some View {
        let brief = HealthBrief(snapshot, en: en)
        DayFigure(title: en ? "Health" : "Saúde", value: brief.value, detail: brief.detail, quiet: brief.quiet, action: action) {
            MiniBars(values: snapshot.insights(now: .now).lastDays(7).map { $0?.sleepMinutes ?? 0 })
        }
    }
}

/// No alto da página da Rita, até a pessoa decidir. O texto inteiro à vista vale como o pedido: um toque permite.
struct HealthInvite: View {
    @ObservedObject var model: HealthViewModel
    let en: Bool
    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            AgentRingAvatar(persona: .rita, size: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(en ? "Let Rita answer about your health?" : "Deixar a Rita responder sobre a sua saúde?").font(.system(size: 15, weight: .medium))
                Text(en ? "When you ask, she sends what this Mac got from Apple Health (sleep, activity, calories, heart, workouts and body) to the AI connected to this Mac, on that company's servers. Spoken answers also go through Microsoft's voice service. You can stop at any time."
                     : "Quando você perguntar, ela manda o que este Mac recebeu do app Saúde (sono, atividade, calorias, coração, treinos e corpo) para a IA conectada neste Mac, nos servidores da empresa dela. Resposta em voz alta também passa pelo serviço de voz da Microsoft. Dá para parar quando quiser.")
                    .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(en ? "Allow" : "Permitir") { model.letTeamUse(true) }.buttonStyle(IslandActionStyle(primary: true, height: 34)).fixedSize()
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading).dashCard()
    }
}

/// Um anel com o número dentro. Sem meta, só o número.
struct RingCard: View {
    let title: String
    let value: String
    let detail: String
    let part: Double?
    var tint: Color = CompanionStyle.ink
    var body: some View {
        PageCard(title: title, spacing: 10) {
            ZStack {
                Circle().stroke(CompanionStyle.edge.opacity(0.1), lineWidth: 9)
                if let part { Circle().trim(from: 0, to: min(1, max(0.005, part))).stroke(tint, style: StrokeStyle(lineWidth: 9, lineCap: .round)).rotationEffect(.degrees(-90)) }
                Text(verbatim: value).font(.system(size: 26, weight: .light)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 16)
            }.frame(width: 112, height: 112).frame(maxWidth: .infinity)
            Text(verbatim: detail).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).multilineTextAlignment(.center).lineLimit(2).frame(maxWidth: .infinity)
        }.accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(value + ", " + detail)
    }
}

/// Um sinal do corpo de hoje contra a faixa de sempre da própria pessoa.
struct HealthSignal: Identifiable, Equatable {
    var id: String
    var name: String
    var value: String
    /// Onde a leitura e a faixa caem na barra, de 0 a 1. `nil` sem histórico para comparar.
    var place: Double?
    var usual: ClosedRange<Double>?
    var isUsual: Bool? { place.flatMap { at in usual.map { $0.contains(at) } } }

    static func all(_ snapshot: HealthSnapshot, now: Date, en: Bool) -> [HealthSignal] {
        let insights = snapshot.insights(now: now), start = snapshot.calendar.startOfDay(for: now), past = insights.days.filter { $0.date < start }.suffix(28)
        func signal(_ id: String, _ name: String, _ unit: String, _ read: (HealthDay) -> Double?) -> HealthSignal? {
            guard let value = insights.today.flatMap(read) else { return nil }
            var item = HealthSignal(id: id, name: name, value: "\(Int(value.rounded())) " + unit), list = past.compactMap(read)
            guard list.count >= HealthInsights.baselineDays else { return item }
            let mean = list.reduce(0, +) / Double(list.count); list = list.map { ($0 - mean) * ($0 - mean) }
            let spread = max(mean * 0.02, (list.reduce(0, +) / Double(list.count)).squareRoot())
            // A barra vai de três desvios abaixo a três acima; a faixa de sempre é um desvio e meio.
            item.place = min(1, max(0, (value - mean) / (6 * spread) + 0.5)); item.usual = 0.25...0.75
            return item
        }
        let daily = [signal("rest", en ? "Resting heart" : "Coração em repouso", "bpm") { $0.restingHeart }, signal("vfc", en ? "Variability" : "Variabilidade", "ms") { $0.variability }].compactMap(\.self)
        let facts: [(HealthFact.Kind, String)] = [(.breathing, en ? "Breathing" : "Respiração"), (.oxygen, en ? "Blood oxygen" : "Oxigênio no sangue"), (.walkingHeart, en ? "Heart while walking" : "Coração andando")]
        return daily + facts.compactMap { kind, name in
            (snapshot.facts ?? []).first { $0.kind == kind && now.timeIntervalSince($0.date) < 2 * 86_400 }.map {
                HealthSignal(id: kind.rawValue, name: name, value: $0.value.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: en ? "en_US" : "pt_BR"))) + (kind == .oxygen ? "%" : " " + kind.unit))
            }
        }
    }
}

/// Saúde na página da Rita: a frase do dia, os anéis, os sinais do corpo e a semana.
struct HealthBoard: View {
    @ObservedObject var model: HealthViewModel
    let snapshot: HealthSnapshot
    let en: Bool
    @State private var confirming = false
    private var insights: HealthInsights { snapshot.insights(now: .now) }
    private var locale: Locale { Locale(identifier: en ? "en_US" : "pt_BR") }

    var body: some View {
        VStack(spacing: PageGrid.gap) {
            Text(verbatim: headline).font(.system(size: 26, weight: .light)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
            PageRow(height: 230) { rings }
            PageRow(height: 210) { signals; week }
            PageRow(height: 190) { nights; training; if snapshot.weight != nil { body_ } }
            HStack(spacing: 12) {
                Text(verbatim: model.eraseFailed ? (en ? "Could not delete the file. Try again." : "Não consegui apagar o arquivo. Tente de novo.")
                    : [snapshot.device, HealthBrief.age(snapshot.readAt, now: .now, en: en), en ? "saved only on this Mac" : "guardado só neste Mac"].joined(separator: " · "))
                Spacer(minLength: 0)
                if model.teamUses { Button(en ? "Rita uses it in chat · Stop" : "Rita usa na conversa · Parar") { model.letTeamUse(false) }.buttonStyle(.plain).foregroundStyle(CompanionStyle.ink) }
                Button(en ? "Delete from this Mac" : "Apagar deste Mac") { confirming = true }.buttonStyle(.plain).foregroundStyle(CompanionStyle.ink)
            }.font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).padding(.horizontal, 4)
        }
        .confirmationDialog(en ? "Delete health data from this Mac?" : "Apagar os dados de saúde deste Mac?", isPresented: $confirming) {
            Button(en ? "Delete" : "Apagar", role: .destructive) { model.erase() }
        } message: { Text(en ? "Nothing changes in Apple Health on your iPhone. If the iPhone is still set to send health, it comes back." : "Nada muda no app Saúde do iPhone. Se o iPhone ainda estiver enviando a saúde, ela volta.") }
    }

    /// A frase vem da prontidão, uma regra do HeyChomp. Sem leitura de hoje, diz isso.
    private var headline: String {
        guard let score = insights.readiness else { return insights.today == nil ? (en ? "No reading from today yet." : "Ainda sem leitura de hoje.") : en ? "Your day, from Apple Health." : "O seu dia, pelo Apple Saúde." }
        return score >= 80 ? (en ? "Body recovered. Good day to train hard." : "Corpo recuperado. Hoje dá para treinar forte.")
            : score >= 60 ? (en ? "Partly recovered. A light workout fits today." : "Recuperação pela metade. Hoje cabe um treino leve.")
            : en ? "Your body asks for rest today." : "Hoje o corpo pede descanso."
    }

    private func fact(_ kind: HealthFact.Kind) -> Double? { (snapshot.facts ?? []).first { $0.kind == kind && (!kind.isDaily || snapshot.calendar.isDate($0.date, inSameDayAs: .now)) }?.value }

    @ViewBuilder private var rings: some View {
        let today = insights.today, goal = snapshot.sleepGoal
        RingCard(title: en ? "Readiness" : "Prontidão", value: insights.readiness.map(String.init) ?? "–",
                 detail: insights.readinessPhrase(en) ?? (en ? "needs two readings from today and \(HealthInsights.baselineDays) days of history" : "precisa de duas medidas de hoje e de \(HealthInsights.baselineDays) dias de histórico"), part: insights.readiness.map { Double($0) / 100 }, tint: CompanionStyle.accent)
            .help(en ? "Average of sleep, variability and resting heart. A HeyChomp rule, not a medical exam." : "Média de sono, variabilidade e coração em repouso. É uma regra do HeyChomp, não um exame.")
        RingCard(title: en ? "Sleep" : "Sono", value: today?.sleepMinutes.map(HealthText.span) ?? "–",
                 detail: today?.sleepMinutes == nil ? (en ? "no reading last night" : "sem leitura desta noite") : today?.sleepStart.flatMap { start in today?.sleepEnd.map { clock(start) + (en ? " to " : " às ") + clock($0) } } ?? (en ? "last night" : "esta noite"),
                 part: today?.sleepMinutes.flatMap { goal > 0 ? Double($0) / Double(goal) : nil })
        RingCard(title: en ? "Steps" : "Passos", value: today?.steps.map { $0.formatted(.number.locale(locale)) } ?? "–", detail: (en ? "goal " : "meta ") + snapshot.stepGoal.formatted(.number.locale(locale)),
                 part: today?.steps.flatMap { snapshot.stepGoal > 0 ? Double($0) / Double(snapshot.stepGoal) : nil })
        if let done = fact(.exercise) {
            RingCard(title: en ? "Exercise" : "Exercício", value: HealthText.span(Int(done.rounded())), detail: fact(.exerciseGoal).map { (en ? "goal " : "meta ") + HealthText.span(Int($0.rounded())) } ?? (en ? "today" : "hoje"), part: fact(.exerciseGoal).flatMap { $0 > 0 ? done / $0 : nil })
        } else {
            RingCard(title: en ? "Movement" : "Movimento", value: today?.energy.map { $0.formatted(.number.locale(locale)) } ?? "–", detail: en ? "active calories today" : "calorias ativas hoje", part: fact(.moveGoal).flatMap { goal in today?.energy.flatMap { goal > 0 ? Double($0) / goal : nil } })
        }
    }

    private var signals: some View {
        let list = HealthSignal.all(snapshot, now: .now, en: en), compared = list.compactMap(\.isUsual)
        return PageCard(title: en ? "Body signals" : "Sinais do corpo", spacing: 4) {
            if !compared.isEmpty { Text(verbatim: en ? "\(compared.filter { $0 }.count) of \(compared.count) as usual" : "\(compared.filter { $0 }.count) de \(compared.count) no de sempre") }
        } content: {
            if list.isEmpty { QuietNote(en ? "No heart reading from today yet." : "Ainda sem leitura do coração hoje.") }
            ForEach(Array(list.prefix(5).enumerated()), id: \.element.id) { at, item in
                HStack(spacing: 12) {
                    Text(verbatim: item.name).lineLimit(1).frame(width: 128, alignment: .leading)
                    if let place = item.place, let usual = item.usual {
                        GeometryReader { area in
                            Capsule().fill(CompanionStyle.edge.opacity(0.1)).frame(height: 5)
                                .overlay(alignment: .leading) { Capsule().fill(CompanionStyle.accent.opacity(0.45)).frame(width: area.size.width * (usual.upperBound - usual.lowerBound)).offset(x: area.size.width * usual.lowerBound) }
                                .overlay(alignment: .leading) { Capsule().fill(CompanionStyle.ink).frame(width: 3, height: 14).offset(x: (area.size.width - 3) * place) }
                                .frame(maxHeight: .infinity)
                        }.frame(height: 16).help(en ? "The band is your usual range in the last 28 days" : "A faixa é o seu normal nos últimos 28 dias")
                    } else { Spacer(minLength: 0) }
                    Text(verbatim: item.value).monospacedDigit().frame(width: 72, alignment: .trailing)
                }.pageLine(first: at == 0).accessibilityElement(children: .combine)
            }
        }
    }

    private var nights: some View {
        let nights = insights.lastDays(7), slept = nights.compactMap { $0?.sleepMinutes }
        return PageCard(title: en ? "Nights" : "Noites") { Text(verbatim: slept.isEmpty ? "" : (en ? "average " : "média ") + HealthText.span(slept.reduce(0, +) / slept.count)).monospacedDigit() } content: {
            MiniBars(values: nights.map { $0?.sleepMinutes ?? 0 }, wide: true)
        }
    }

    private var training: some View {
        let list = snapshot.workouts.sorted { $0.start > $1.start }.prefix(3)
        return PageCard(title: en ? "Workouts" : "Treinos", spacing: 4) {
            if list.isEmpty { QuietNote(en ? "Workouts from your iPhone and Watch show up here." : "Os treinos do iPhone e do Watch aparecem aqui.") }
            ForEach(Array(list.enumerated()), id: \.element.id) { at, item in
                HStack(spacing: 10) {
                    Image(systemName: item.activity.symbol).frame(width: 20)
                    Text(verbatim: item.activity.title(en)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(verbatim: HealthText.span(item.minutes) + " · " + ProjectsPage.when(item.start, en)).monospacedDigit().foregroundStyle(CompanionStyle.muted).lineLimit(1)
                }.pageLine(first: at == 0).accessibilityElement(children: .combine)
            }
        }
    }

    private var body_: some View {
        let fat = fact(.bodyFat)
        func text(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1)).locale(locale)) }
        return PageCard(title: en ? "Weight" : "Peso", spacing: 6) {
            if let weight = snapshot.weight {
                Text(verbatim: text(DisplayUnits().weight(weight.value).value) + " " + DisplayUnits().weight(weight.value).unit).font(.system(size: 38, weight: .thin)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                Text(verbatim: ProjectsPage.when(weight.date, en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                Spacer(minLength: 0)
                if let fat { Text(verbatim: (en ? "body fat " : "gordura corporal ") + text(fat) + "%").foregroundStyle(CompanionStyle.muted) }
            }
        }
    }

    private var week: some View {
        let training = insights.trainingWeek
        let rows: [(String, String?, Int?)] = [
            (en ? "Steps" : "Passos", insights.week { $0.steps.map(Double.init) }.map { Int($0.current).formatted(.number.locale(locale)) }, insights.week { $0.steps.map(Double.init) }?.change),
            (en ? "Training" : "Treino", training.current > 0 || training.previous != nil ? HealthText.span(Int(training.current)) : nil, training.change),
            (en ? "Resting" : "Em repouso", insights.week(\.restingHeart).map { "\(Int($0.current.rounded())) bpm" }, insights.week(\.restingHeart)?.change),
            (en ? "Variability" : "Variabilidade", insights.week(\.variability).map { "\(Int($0.current.rounded())) ms" }, insights.week(\.variability)?.change),
        ]
        return PageCard(title: en ? "7 days" : "7 dias", spacing: 4) { Text(en ? "change" : "variação").help(en ? "Against the 7 days before" : "Contra os 7 dias anteriores") } content: {
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { at in
                    HStack(spacing: 8) {
                        Text(verbatim: rows[at].0).foregroundStyle(CompanionStyle.muted).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        Text(verbatim: rows[at].1 ?? (en ? "no reading" : "sem leitura")).monospacedDigit().foregroundStyle(rows[at].1 == nil ? CompanionStyle.muted : CompanionStyle.ink)
                        Text(verbatim: rows[at].2.map { $0 == 0 ? "=" : ($0 > 0 ? "+" : "−") + "\(abs($0))%" } ?? "").monospacedDigit().foregroundStyle(CompanionStyle.muted).frame(width: 48, alignment: .trailing)
                    }.font(.system(size: 13)).lineLimit(1).pageLine(first: at == 0)
                }
            }.frame(maxHeight: .infinity)
        }
    }
    private func clock(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.hour().minute().locale(locale)
        style.timeZone = snapshot.calendar.timeZone
        return date.formatted(style)
    }
}

/// Os dias de treino do mês. O que o Hevy e o relógio gravam no Saúde entra aqui, sem ligar nada a mais.
struct TrainingCalendar: View {
    let workouts: [HealthWorkout]
    let en: Bool
    /// O iPhone manda 90 dias: dois meses para trás ainda estão inteiros.
    @State private var back = 0
    private static let deepest = 2
    private var locale: Locale { Locale(identifier: en ? "en_US" : "pt_BR") }
    private var calendar: Calendar { var calendar = Calendar.current; calendar.locale = locale; return calendar }

    var body: some View {
        let calendar = calendar, month = TrainingMonth(workouts, month: calendar.date(byAdding: .month, value: -back, to: .now) ?? .now, calendar: calendar)
        PageCard(title: month.start.formatted(.dateTime.month(.wide).locale(locale)).capitalized(with: locale), spacing: 10) {
            HStack(spacing: 4) {
                step("chevron.left", en ? "Previous month" : "Mês anterior", off: back >= Self.deepest) { back += 1 }
                step("chevron.right", en ? "Next month" : "Próximo mês", off: back == 0) { back -= 1 }
            }
        } content: {
            HStack(alignment: .top, spacing: 28) {
                grid(month, calendar)
                VStack(alignment: .leading, spacing: 12) {
                    figure("\(month.count)", en ? (month.count == 1 ? "workout" : "workouts") : (month.count == 1 ? "treino" : "treinos"))
                    figure(HealthText.span(month.minutes), en ? "duration" : "duração")
                    if let calories = month.calories { figure("\(calories.formatted(.number.locale(locale)))", "kcal") }
                }.frame(width: 96, alignment: .leading)
            }.frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func grid(_ month: TrainingMonth, _ calendar: Calendar) -> some View {
        let names = calendar.veryShortStandaloneWeekdaySymbols, first = calendar.firstWeekday - 1
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 3) {
            ForEach(0..<7, id: \.self) { at in Text(verbatim: names[(first + at) % 7]).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).frame(height: 16).accessibilityHidden(true) }
            ForEach(0..<month.blanks, id: \.self) { at in Color.clear.frame(height: 24).id("vazio-\(at)") }
            ForEach(month.days, id: \.self) { day in
                let done = month.workouts[day] ?? [], today = calendar.isDateInToday(day)
                Text(verbatim: "\(calendar.component(.day, from: day))").font(.system(size: 12, weight: done.isEmpty ? .regular : .semibold)).monospacedDigit()
                    .foregroundStyle(done.isEmpty ? (today ? CompanionStyle.accent : day > .now ? CompanionStyle.muted : CompanionStyle.ink) : CompanionStyle.accentOnFill)
                    .frame(width: 24, height: 24).background(done.isEmpty ? Color.clear : CompanionStyle.accent, in: Circle())
                    .help(done.map { $0.activity.title(en) + " · " + HealthText.span($0.minutes) }.joined(separator: "\n"))
                    .accessibilityLabel(day.formatted(.dateTime.day().month(.wide).locale(locale))).accessibilityValue(done.isEmpty ? "" : done.map { $0.activity.title(en) }.joined(separator: ", "))
            }
        }
    }
    private func figure(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: value).font(.system(size: 22, weight: .light)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(verbatim: name).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
        }.accessibilityElement(children: .combine)
    }
    private func step(_ symbol: String, _ label: String, off: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 11, weight: .medium)).frame(width: 24, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(off).opacity(off ? 0.3 : 1).help(label).accessibilityLabel(label)
    }
}
