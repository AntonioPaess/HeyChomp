import Foundation

/// O que a tela da Rita tira das leituras do app Saúde.
extension HealthService {
    /// O retrato de um dia passado usa só o que se sabia até ele.
    func insights(back: Int, sleepGoal: Int, now: Date = .now) -> HealthInsights {
        let calendar = Calendar.current
        guard back > 0, let end = calendar.date(byAdding: .day, value: 1 - back, to: calendar.startOfDay(for: now)) else { return HealthInsights(days: days, workouts: workouts, sleepGoal: sleepGoal, now: now) }
        return HealthInsights(days: days.filter { $0.date < end }, workouts: workouts.filter { $0.start < end }, sleepGoal: sleepGoal, now: end.addingTimeInterval(-1))
    }

    func average(of item: HealthWorkout) -> Int? {
        guard let beats = beats[item.id], !beats.isEmpty else { return nil }
        return beats.reduce(0, +) / beats.count
    }

    func zones(_ items: [HealthWorkout]) -> HeartZones? {
        guard let peak = beats.values.compactMap({ $0.max() }).max() else { return nil }
        return HeartZones(beats: items.flatMap { beats[$0.id] ?? [] }, peak: peak)
    }
}

/// Minutos em cada faixa de 10%, de 50% a 100% da máxima medida. Abaixo de 50% não conta.
struct HeartZones: Equatable {
    let peak: Int
    let minutes: [Int]

    init?(beats: [Int], peak: Int) {
        guard peak > 0, !beats.isEmpty else { return nil }
        var minutes = [0, 0, 0, 0, 0]
        for beat in beats where beat * 2 >= peak { minutes[min(4, beat * 10 / peak - 5)] += 1 }
        self.peak = peak; self.minutes = minutes
    }
}

/// Recordes e perfil saem só dos treinos do período.
struct TrainingSummary {
    struct Record: Identifiable { let title: String, value: String, date: Date; var id: String { title } }
    let items: [HealthWorkout]

    /// Os dois tipos com mais tempo.
    var profile: [HealthActivity] {
        Dictionary(grouping: items, by: \.activity).mapValues { $0.reduce(0) { $0 + $1.minutes } }.sorted { ($1.value, $0.key.rawValue) < ($0.value, $1.key.rawValue) }.prefix(2).map(\.key)
    }

    var records: [Record] {
        let runs = items.filter { $0.activity == .running && ($0.kilometers ?? 0) >= 1 }
        var result: [Record] = []
        if let far = runs.max(by: { ($0.kilometers ?? 0) < ($1.kilometers ?? 0) }), let distance = far.kilometers.map({ DisplayUnits().distance($0) }) {
            result.append(Record(title: tr("Maior corrida", "Longest run"), value: "\(distance.value.formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.locale))) \(distance.unit)", date: far.start))
        }
        if let fast = runs.min(by: { Self.pace($0) < Self.pace($1) }) {
            let unit = DisplayUnits().distance(1), seconds = Int(Self.pace(fast) * 60 / unit.value)
            result.append(Record(title: tr("Melhor ritmo", "Best pace"), value: "\(seconds / 60):\(String(format: "%02d", seconds % 60)) /\(unit.unit)", date: fast.start))
        }
        if let long = items.max(by: { $0.minutes < $1.minutes }), result.count < 2 { result.append(Record(title: tr("Treino mais longo", "Longest workout"), value: Clock.span(minutes: long.minutes), date: long.start)) }
        return result
    }

    private static func pace(_ item: HealthWorkout) -> Double { Double(item.minutes) / max(0.1, item.kilometers ?? 0.1) }
}
