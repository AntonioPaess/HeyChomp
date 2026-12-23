import Foundation

/// Um dia lido do app Saúde. Campo vazio: o Saúde não tem ou a pessoa não liberou.
struct HealthDay: Identifiable, Hashable, Sendable {
    var date: Date
    var sleepMinutes: Int?
    var deepMinutes: Int?
    var sleepStart: Date?
    var sleepEnd: Date?
    var steps: Int?
    var energy: Int?
    var restingHeart: Double?
    var variability: Double?
    var id: Date { date }
}

struct HealthWorkout: Identifiable, Hashable, Sendable {
    var id: UUID
    var name: String
    var symbol: String
    var start: Date
    var minutes: Int
    var kilometers: Double?
    var calories: Int?
    var source: String
}

struct HealthReading: Hashable, Sendable {
    var value: Double
    var date: Date
}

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
        var title: String
        var detail: String
        /// De 0 a 100. Igual à média da pessoa dá 80.
        var score: Double
    }

    /// Dias de histórico exigidos antes de comparar alguém com a própria média.
    static let baselineDays = 7

    var readinessParts: [Part] {
        guard let today else { return [] }
        let past = days.filter { $0.date < calendar.startOfDay(for: now) }.suffix(28)
        var parts: [Part] = []
        if let sleep = today.sleepMinutes, sleepGoal > 0 {
            parts.append(Part(title: "Sono", detail: "\(Clock.span(minutes: sleep)) de \(Clock.span(minutes: sleepGoal))", score: min(100, Double(sleep) / Double(sleepGoal) * 100)))
        }
        if let value = today.variability, let mean = Self.mean(past.compactMap(\.variability)) {
            parts.append(Part(title: "Variabilidade do coração", detail: "\(Int(value.rounded())) ms, sua média é \(Int(mean.rounded()))", score: clamp(80 + (value / mean - 1) * 200)))
        }
        if let value = today.restingHeart, let mean = Self.mean(past.compactMap(\.restingHeart)) {
            parts.append(Part(title: "Coração em repouso", detail: "\(Int(value.rounded())) bpm, sua média é \(Int(mean.rounded()))", score: clamp(80 - (value / mean - 1) * 400)))
        }
        return parts
    }

    /// Média simples das partes. Exige pelo menos duas: uma só não diz nada sobre prontidão.
    var readiness: Int? {
        let parts = readinessParts
        return parts.count < 2 ? nil : Int((parts.reduce(0) { $0 + $1.score } / Double(parts.count)).rounded())
    }

    var readinessPhrase: String? {
        readiness.map { $0 >= 80 ? "pronto para treinar" : $0 >= 60 ? "dá para treinar leve" : "melhor descansar" }
    }

    struct Comparison: Hashable, Sendable {
        var current: Double
        var previous: Double?
        var change: Int? { previous.flatMap { $0 > 0 ? Int(((current / $0 - 1) * 100).rounded()) : nil } }
    }

    /// Média dos últimos 7 dias contra os 7 anteriores.
    func week(_ value: (HealthDay) -> Double?) -> Comparison? {
        let recent = days.suffix(7).compactMap(value), older = days.dropLast(7).suffix(7).compactMap(value)
        guard !recent.isEmpty else { return nil }
        return Comparison(current: recent.reduce(0, +) / Double(recent.count), previous: older.isEmpty ? nil : older.reduce(0, +) / Double(older.count))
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
