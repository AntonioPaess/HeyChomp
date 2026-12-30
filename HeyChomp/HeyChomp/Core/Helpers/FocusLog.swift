import Foundation

/// Minutes of finished focus sessions by day ("yyyy-mm-dd").
struct FocusLog: Equatable, Sendable {
    static let key = "pomodoro.focusByDay"
    struct Day: Identifiable, Equatable, Sendable { let date: Date; let minutes: Int; var id: Date { date } }

    private(set) var minutes: [String: Int] = [:]
    /// Os minutos feitos no iPhone, que chegam pelo iCloud.
    var elsewhere: [String: Int] = [:]

    mutating func add(minutes value: Int, on date: Date, calendar: Calendar = .current) {
        guard value > 0 else { return }
        minutes[FinanceSummary.dayKey(date, calendar), default: 0] += value
    }

    func lastDays(_ count: Int, until end: Date = .now, calendar: Calendar = .current) -> [Day] {
        (0..<count).reversed().compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: end)).map { Day(date: $0, minutes: (minutes[FinanceSummary.dayKey($0, calendar)] ?? 0) + (elsewhere[FinanceSummary.dayKey($0, calendar)] ?? 0)) }
        }
    }
}
