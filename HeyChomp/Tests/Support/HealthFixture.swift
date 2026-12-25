import Foundation

/// Números de teste, nunca usados pelo app: 35 dias regulares e quatro treinos.
enum HealthFixture {
    static func snapshot(now: Date, readAt: Date? = nil, zone: String = TimeZone.current.identifier, sleep: Int? = 432, days count: Int = 35) -> HealthSnapshot {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: zone)!
        let today = calendar.startOfDay(for: readAt ?? now)
        let days = (0..<count).map { index in
            let date = calendar.date(byAdding: .day, value: index - count + 1, to: today)!, wave = sin(Double(index))
            return HealthDay(date: date, sleepMinutes: index == count - 1 ? sleep : 430 + Int(wave * 50), sleepStart: date.addingTimeInterval(-1800), sleepEnd: date.addingTimeInterval(24_600),
                             steps: 7200 + Int(wave * 2500), energy: 450, restingHeart: 57 + wave * 2, variability: 52 - wave * 6)
        }
        let workouts = [0, 2, 5, 9].map { HealthWorkout(id: UUID(), activity: $0 == 2 ? .strength : .running, start: calendar.date(byAdding: .day, value: -$0, to: today)!.addingTimeInterval(3600), minutes: 40, source: "Teste") }
        return HealthSnapshot(device: "iPhone do Alex", readAt: readAt ?? now, timeZone: zone, sleepGoal: 480, stepGoal: 8000, days: days, workouts: workouts)
    }
}
