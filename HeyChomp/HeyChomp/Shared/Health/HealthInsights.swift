import Foundation

/// Contas da Rita. Regra própria do app, explicada na tela; não é diagnóstico.
struct HealthInsights: Sendable {
    /// Do mais antigo para hoje, sem buracos.
    var days: [HealthDay]
    var workouts: [HealthWorkout]
    var sleepGoal: Int
    var now: Date
    var calendar: Calendar = .current

    var today: HealthDay? { days.last { calendar.isDate($0.date, inSameDayAs: now) } }

    struct Part: Hashable, Sendable {
        enum Kind: String, Sendable { case sleep, variability, restingHeart }
        var kind: Kind
        var value: Double
        /// A meta de sono ou a média da própria pessoa.
        var reference: Double
        /// De 0 a 100. Igual à média da pessoa dá 80.
        var score: Double

        func title(_ en: Bool = false) -> String {
            switch kind {
            case .sleep: en ? "Sleep" : "Sono"
            case .variability: en ? "Heart rate variability" : "Variabilidade do coração"
            case .restingHeart: en ? "Resting heart rate" : "Coração em repouso"
            }
        }
        /// Para linha estreita: o nome curto e só o número. A comparação fica no `detail`.
        func short(_ en: Bool = false) -> (name: String, value: String) {
            let number = Int(value.rounded())
            return switch kind {
            case .sleep: (title(en), HealthText.span(number))
            case .variability: (en ? "Variability" : "Variabilidade", "\(number) ms")
            case .restingHeart: (en ? "Resting heart" : "Em repouso", "\(number) bpm")
            }
        }
        func detail(_ en: Bool = false) -> String {
            let value = Int(value.rounded()), reference = Int(reference.rounded())
            switch kind {
            case .sleep: return "\(HealthText.span(value)) \(en ? "of" : "de") \(HealthText.span(reference))"
            case .variability: return "\(value) ms, \(en ? "your average is" : "sua média é") \(reference)"
            case .restingHeart: return "\(value) bpm, \(en ? "your average is" : "sua média é") \(reference)"
            }
        }
    }

    /// Dias de histórico exigidos antes de comparar alguém com a própria média.
    static let baselineDays = 7

    var readinessParts: [Part] {
        guard let today else { return [] }
        let past = days.filter { $0.date < calendar.startOfDay(for: now) }.suffix(28)
        var parts: [Part] = []
        if let sleep = today.sleepMinutes, sleepGoal > 0 {
            parts.append(Part(kind: .sleep, value: Double(sleep), reference: Double(sleepGoal), score: min(100, Double(sleep) / Double(sleepGoal) * 100)))
        }
        if let value = today.variability, let mean = Self.mean(past.compactMap(\.variability)) {
            parts.append(Part(kind: .variability, value: value, reference: mean, score: clamp(80 + (value / mean - 1) * 200)))
        }
        if let value = today.restingHeart, let mean = Self.mean(past.compactMap(\.restingHeart)) {
            parts.append(Part(kind: .restingHeart, value: value, reference: mean, score: clamp(80 - (value / mean - 1) * 400)))
        }
        return parts
    }

    /// O que a Rita sabe na conversa, em texto curto: cada linha só existe se houver leitura.
    func brief(aerobic: HealthReading? = nil, pulse: HealthReading? = nil, weight: HealthReading? = nil, facts: [HealthFact] = [], _ en: Bool = false) -> [String] {
        let style = Date.FormatStyle(locale: Locale(identifier: en ? "en_US" : "pt_BR"), calendar: calendar, timeZone: calendar.timeZone)
        func when(_ date: Date) -> String { date.formatted(style.weekday(.wide).day().month(.wide).hour().minute()) }
        func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: en ? "en_US" : "pt_BR"))) }
        var lines: [String] = []
        if let value = today?.sleepMinutes { lines.append("\(en ? "Last night's sleep" : "Sono da última noite"): \(HealthText.span(value)).") }
        if let value = week({ $0.sleepMinutes.map(Double.init) }) { lines.append("\(en ? "Average sleep in the last 7 days" : "Média de sono em 7 dias"): \(HealthText.span(Int(value.current))).") }
        if let value = today?.steps { lines.append("\(en ? "Steps today" : "Passos hoje"): \(value).") }
        if let value = today?.energy { lines.append("\(en ? "Active calories burned today, workouts included" : "Calorias ativas hoje, já com os treinos"): \(value) kcal.") }
        if let value = today?.energy {
            // O relógio põe o gasto dos treinos dentro do ativo: separar aqui evita somar duas vezes.
            let trained = workouts.filter { calendar.isDate($0.start, inSameDayAs: now) }.compactMap(\.calories).reduce(0, +)
            lines.append("\(en ? "Of those, burned in workouts" : "Dessas, gastas em treinos"): \(min(trained, value)) kcal.")
            lines.append("\(en ? "Of those, burned moving through the day, outside workouts" : "Dessas, gastas no dia a dia, fora dos treinos"): \(max(0, value - trained)) kcal.")
        }
        if let value = today?.restingEnergy { lines.append("\(en ? "Basal (resting) calories burned today so far, not active" : "Gasto basal (em repouso) de hoje, até agora, fora o ativo"): \(value) kcal.") }
        if let active = today?.energy, let resting = today?.restingEnergy { lines.append("\(en ? "Total calories burned today so far" : "Gasto total de hoje, até agora"): \(active + resting) kcal.") }
        if let value = readiness { lines.append("\(en ? "Readiness" : "Prontidão"): \(value) \(en ? "out of" : "de") 100.") }
        if let value = pulse { lines.append("\(en ? "Last heart rate" : "Último batimento"): \(Int(value.value.rounded())) bpm, \(when(value.date)).") }
        if let value = today?.restingHeart { lines.append("\(en ? "Resting heart rate" : "Coração em repouso"): \(Int(value.rounded())) bpm.") }
        if let value = aerobic { lines.append("VO2 max: \(number(value.value)).") }
        if let value = weight { lines.append("\(en ? "Weight" : "Peso"): \(number(value.value)) kg.") }
        for fact in facts where !fact.kind.isDaily || calendar.isDate(fact.date, inSameDayAs: now) {
            let unit = fact.kind.unit.isEmpty ? "" : " " + fact.kind.unit
            lines.append("\(fact.kind.title(en)): \(number(fact.value))\(unit)\(fact.kind.isDaily || fact.kind == .age || fact.kind == .height ? "" : ", \(when(fact.date))").")
        }
        let last = workouts.sorted { $0.start > $1.start }
        guard !last.isEmpty else { return lines }
        lines.append("\(en ? "Workout time in the last 7 days" : "Tempo de treino em 7 dias"): \(HealthText.span(Int(trainingWeek.current))).")
        for (index, item) in last.prefix(6).enumerated() {
            let parts = [item.activity.title(en), when(item.start), HealthText.span(item.minutes), item.kilometers.map { "\(number($0)) km" }, item.calories.map { "\($0) kcal" }, item.source.isEmpty ? nil : "\(en ? "from" : "registrado por") \(item.source)"]
            lines.append("\(index == 0 ? (en ? "Last workout" : "Último treino") : (en ? "Earlier workout" : "Treino anterior")): \(parts.compactMap { $0 }.joined(separator: ", ")).")
        }
        return lines
    }

    /// Média simples das partes. Exige pelo menos duas: uma só não diz nada sobre prontidão.
    var readiness: Int? {
        let parts = readinessParts
        return parts.count < 2 ? nil : Int((parts.reduce(0) { $0 + $1.score } / Double(parts.count)).rounded())
    }

    func readinessPhrase(_ en: Bool = false) -> String? {
        readiness.map {
            $0 >= 80 ? (en ? "ready to train" : "pronto para treinar")
                : $0 >= 60 ? (en ? "good for light training" : "dá para treinar leve") : (en ? "better to rest" : "melhor descansar")
        }
    }

    struct Comparison: Hashable, Sendable {
        var current: Double
        var previous: Double?
        var change: Int? { previous.flatMap { $0 > 0 ? Int(((current / $0 - 1) * 100).rounded()) : nil } }
    }

    /// Média dos últimos 7 dias do calendário contra os 7 anteriores.
    func week(_ value: (HealthDay) -> Double?) -> Comparison? {
        let both = lastDays(14), recent = both.suffix(7).compactMap { $0 }.compactMap(value), older = both.prefix(7).compactMap { $0 }.compactMap(value)
        guard !recent.isEmpty else { return nil }
        return Comparison(current: recent.reduce(0, +) / Double(recent.count), previous: older.isEmpty ? nil : older.reduce(0, +) / Double(older.count))
    }

    /// Os últimos dias do calendário até hoje, com `nil` onde não há leitura: dado velho não parece de hoje.
    func lastDays(_ count: Int) -> [HealthDay?] {
        let today = calendar.startOfDay(for: now)
        return (0..<count).reversed().map { back in
            calendar.date(byAdding: .day, value: -back, to: today).flatMap { day in days.last { calendar.isDate($0.date, inSameDayAs: day) } }
        }
    }

    func workouts(lastDays count: Int) -> [HealthWorkout] {
        guard let start = calendar.date(byAdding: .day, value: 1 - count, to: calendar.startOfDay(for: now)) else { return [] }
        return workouts.filter { $0.start >= start }
    }

    var trainingWeek: Comparison {
        let recent = workouts(lastDays: 7).reduce(0) { $0 + $1.minutes }, both = workouts(lastDays: 14).reduce(0) { $0 + $1.minutes }
        return Comparison(current: Double(recent), previous: both > recent ? Double(both - recent) : nil)
    }

    private static func mean(_ values: [Double]) -> Double? {
        values.count < baselineDays ? nil : values.reduce(0, +) / Double(values.count)
    }

    private func clamp(_ value: Double) -> Double { min(100, max(0, value)) }

    /// Minutos dormidos sem contar duas vezes quando iPhone e Watch registram a mesma noite.
    static func union(_ intervals: [DateInterval]) -> TimeInterval {
        var total: TimeInterval = 0, end = Date.distantPast
        for item in intervals.sorted(by: { $0.start < $1.start }) where item.end > end {
            total += item.end.timeIntervalSince(max(item.start, end))
            end = item.end
        }
        return total
    }
}

/// Um mês do calendário com os dias em que houve treino.
struct TrainingMonth: Equatable, Sendable {
    /// O dia 1.
    let start: Date
    /// Casas vazias antes do dia 1, pela semana do país da pessoa.
    let blanks: Int
    let days: [Date]
    let workouts: [Date: [HealthWorkout]]
    let count: Int, minutes: Int, calories: Int?

    init(_ workouts: [HealthWorkout], month: Date, calendar: Calendar = .current) {
        let start = calendar.dateInterval(of: .month, for: month)?.start ?? calendar.startOfDay(for: month)
        self.start = start
        blanks = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        days = (calendar.range(of: .day, in: .month, for: start) ?? 1..<2).compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: start) }
        let mine = workouts.filter { calendar.isDate($0.start, equalTo: start, toGranularity: .month) }
        self.workouts = Dictionary(grouping: mine) { calendar.startOfDay(for: $0.start) }
        count = mine.count
        minutes = mine.reduce(0) { $0 + $1.minutes }
        let burned = mine.compactMap(\.calories)
        calories = burned.isEmpty ? nil : burned.reduce(0, +)
    }
}
