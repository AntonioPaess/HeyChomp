import Foundation
import Testing
@testable import HeyChompMobile

@Suite("Calendário de treinos da Rita")
struct TrainingMonthTests {
    private static func makeCalendar(firstWeekday: Int = 1) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private static func date(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        _ hour: Int = 12,
        _ minute: Int = 0,
        calendar: Calendar
    ) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
    }

    private static func workout(
        _ activity: HealthActivity = .running,
        start: Date,
        minutes: Int,
        calories: Int? = nil,
        kilometers: Double? = nil,
        source: String = "Teste"
    ) -> HealthWorkout {
        HealthWorkout(
            id: UUID(),
            activity: activity,
            start: start,
            minutes: minutes,
            kilometers: kilometers,
            calories: calories,
            source: source
        )
    }

    private static func shiftedMonth(from now: Date, back: Int, calendar: Calendar) throws -> Date {
        try #require(calendar.date(byAdding: .month, value: -back, to: now))
    }

    @Test("Mês atual e dois anteriores separam os treinos locais sem cortar por 7, 15 ou 30 dias")
    func currentAndTwoPreviousMonths() throws {
        let calendar = try Self.makeCalendar(firstWeekday: 1)
        let now = try Self.date(2026, 12, 30, 18, 0, calendar: calendar)

        let workouts = [
            // Dezembro de 2026 (mês atual, back = 0)
            Self.workout(.running, start: try Self.date(2026, 12, 3, 7, 30, calendar: calendar), minutes: 40, calories: 380, kilometers: 6.2),
            Self.workout(.strength, start: try Self.date(2026, 12, 26, 18, 0, calendar: calendar), minutes: 55, calories: 290),
            // Novembro de 2026 (1 mês atrás, back = 1 — mais de 30 dias antes de 30/12)
            Self.workout(.cycling, start: try Self.date(2026, 11, 10, 6, 45, calendar: calendar), minutes: 70, calories: 520, kilometers: 24.0),
            Self.workout(.yoga, start: try Self.date(2026, 11, 29, 9, 0, calendar: calendar), minutes: 35, calories: nil),
            // Outubro de 2026 (2 meses atrás, back = 2 — mais de 60 dias antes de 30/12)
            Self.workout(.swimming, start: try Self.date(2026, 10, 4, 8, 15, calendar: calendar), minutes: 45, calories: 410),
            // Fora da janela de 3 meses e mesmo mês do ano anterior (não podem vazar)
            Self.workout(.walking, start: try Self.date(2026, 9, 30, 23, 0, calendar: calendar), minutes: 30, calories: 150),
            Self.workout(.running, start: try Self.date(2025, 12, 15, 7, 0, calendar: calendar), minutes: 50, calories: 450),
        ]

        let current = TrainingMonth(workouts, month: try Self.shiftedMonth(from: now, back: 0, calendar: calendar), calendar: calendar)
        let oneBack = TrainingMonth(workouts, month: try Self.shiftedMonth(from: now, back: 1, calendar: calendar), calendar: calendar)
        let twoBack = TrainingMonth(workouts, month: try Self.shiftedMonth(from: now, back: 2, calendar: calendar), calendar: calendar)

        // Dezembro de 2026 começa numa terça: domingo e segunda vazios (blanks == 2).
        #expect(current.start == (try Self.date(2026, 12, 1, 0, 0, calendar: calendar)))
        #expect(current.blanks == 2)
        #expect(current.days.count == 31)
        #expect(current.count == 2)
        #expect(current.minutes == 95)
        #expect(current.calories == 670)
        #expect(current.workouts.keys.map { calendar.component(.day, from: $0) }.sorted() == [3, 26])

        // Novembro de 2026 começa num domingo (blanks == 0) e tem 30 dias.
        #expect(oneBack.start == (try Self.date(2026, 11, 1, 0, 0, calendar: calendar)))
        #expect(oneBack.blanks == 0)
        #expect(oneBack.days.count == 30)
        #expect(oneBack.count == 2)
        #expect(oneBack.minutes == 105)
        #expect(oneBack.calories == 520)
        #expect(oneBack.workouts.keys.map { calendar.component(.day, from: $0) }.sorted() == [10, 29])

        // Outubro de 2026 começa numa quinta (blanks == 4) e tem 31 dias.
        #expect(twoBack.start == (try Self.date(2026, 10, 1, 0, 0, calendar: calendar)))
        #expect(twoBack.blanks == 4)
        #expect(twoBack.days.count == 31)
        #expect(twoBack.count == 1)
        #expect(twoBack.minutes == 45)
        #expect(twoBack.calories == 410)
        #expect(twoBack.workouts.keys.map { calendar.component(.day, from: $0) }.sorted() == [4])
    }

    @Test("Virada de ano e virada de mês preservam anos, limites e fevereiro")
    func yearAndMonthBoundaries() throws {
        let calendar = try Self.makeCalendar(firstWeekday: 1)
        let januaryNow = try Self.date(2027, 1, 15, 10, 0, calendar: calendar)

        let boundaryWorkouts = [
            Self.workout(.running, start: try Self.date(2026, 11, 30, 22, 15, calendar: calendar), minutes: 30, calories: 250),
            Self.workout(.strength, start: try Self.date(2026, 12, 31, 23, 30, calendar: calendar), minutes: 40, calories: 310),
            Self.workout(.walking, start: try Self.date(2027, 1, 1, 0, 30, calendar: calendar), minutes: 25, calories: 140),
            Self.workout(.running, start: try Self.date(2026, 1, 1, 8, 0, calendar: calendar), minutes: 60, calories: 500),
        ]

        let jan2027 = TrainingMonth(boundaryWorkouts, month: try Self.shiftedMonth(from: januaryNow, back: 0, calendar: calendar), calendar: calendar)
        let dec2026 = TrainingMonth(boundaryWorkouts, month: try Self.shiftedMonth(from: januaryNow, back: 1, calendar: calendar), calendar: calendar)
        let nov2026 = TrainingMonth(boundaryWorkouts, month: try Self.shiftedMonth(from: januaryNow, back: 2, calendar: calendar), calendar: calendar)

        #expect(calendar.component(.year, from: jan2027.start) == 2027 && calendar.component(.month, from: jan2027.start) == 1)
        #expect(jan2027.days.count == 31)
        #expect(jan2027.count == 1 && jan2027.minutes == 25 && jan2027.calories == 140)
        #expect(jan2027.workouts.keys.map { calendar.component(.day, from: $0) } == [1])

        #expect(calendar.component(.year, from: dec2026.start) == 2026 && calendar.component(.month, from: dec2026.start) == 12)
        #expect(dec2026.days.count == 31)
        #expect(dec2026.count == 1 && dec2026.minutes == 40 && dec2026.calories == 310)
        #expect(dec2026.workouts.keys.map { calendar.component(.day, from: $0) } == [31])

        #expect(calendar.component(.year, from: nov2026.start) == 2026 && calendar.component(.month, from: nov2026.start) == 11)
        #expect(nov2026.days.count == 30)
        #expect(nov2026.count == 1 && nov2026.minutes == 30 && nov2026.calories == 250)
        #expect(nov2026.workouts.keys.map { calendar.component(.day, from: $0) } == [30])

        // Em 31 de março, voltar 1 e 2 meses precisa cair em fevereiro (28 dias) e janeiro (31 dias).
        let marchEnd = try Self.date(2026, 3, 31, 20, 0, calendar: calendar)
        let febWorkouts = [Self.workout(.pilates, start: try Self.date(2026, 2, 28, 17, 0, calendar: calendar), minutes: 50, calories: 180)]
        let feb2026 = TrainingMonth(febWorkouts, month: try Self.shiftedMonth(from: marchEnd, back: 1, calendar: calendar), calendar: calendar)
        let jan2026 = TrainingMonth(febWorkouts, month: try Self.shiftedMonth(from: marchEnd, back: 2, calendar: calendar), calendar: calendar)

        #expect(feb2026.start == (try Self.date(2026, 2, 1, 0, 0, calendar: calendar)))
        #expect(feb2026.days.count == 28 && feb2026.count == 1 && feb2026.minutes == 50 && feb2026.calories == 180)
        #expect(jan2026.start == (try Self.date(2026, 1, 1, 0, 0, calendar: calendar)))
        #expect(jan2026.days.count == 31 && jan2026.count == 0)

        // Ano bissexto: fevereiro de 2028 tem 29 dias.
        let leapFeb = TrainingMonth([], month: try Self.date(2028, 2, 29, 9, 0, calendar: calendar), calendar: calendar)
        #expect(leapFeb.days.count == 29)
    }

    @Test("Vários treinos no mesmo dia marcam o dia uma vez e somam sessões, minutos e calorias disponíveis")
    func multipleWorkoutsSameDayAndTotals() throws {
        let calendar = try Self.makeCalendar(firstWeekday: 1)
        let morning = Self.workout(.running, start: try Self.date(2026, 12, 12, 6, 30, calendar: calendar), minutes: 30, calories: 280)
        let midday = Self.workout(.walking, start: try Self.date(2026, 12, 12, 12, 45, calendar: calendar), minutes: 20, calories: nil)
        let evening = Self.workout(.strength, start: try Self.date(2026, 12, 12, 19, 15, calendar: calendar), minutes: 45, calories: 320)
        let otherDay = Self.workout(.yoga, start: try Self.date(2026, 12, 18, 8, 0, calendar: calendar), minutes: 50, calories: nil)

        let month = TrainingMonth([morning, midday, evening, otherDay], month: try Self.date(2026, 12, 20, calendar: calendar), calendar: calendar)
        let day12 = try Self.date(2026, 12, 12, 0, 0, calendar: calendar)
        let day18 = try Self.date(2026, 12, 18, 0, 0, calendar: calendar)

        // Cada dia com treino aparece uma única vez no dicionário do mês.
        #expect(Set(month.workouts.keys) == Set([day12, day18]))
        #expect(month.workouts[day12]?.count == 3)
        #expect(month.workouts[day18]?.count == 1)

        // Totais somam todos os treinos do mês e apenas as calorias presentes.
        #expect(month.count == 4)
        #expect(month.minutes == 145)
        #expect(month.calories == 600)
    }

    @Test("Ausência de dados ou de calorias mantém a grade válida sem inventar números")
    func emptyAndMissingCalories() throws {
        let sundayCalendar = try Self.makeCalendar(firstWeekday: 1)
        let mondayCalendar = try Self.makeCalendar(firstWeekday: 2)
        let reference = try Self.date(2026, 12, 27, calendar: sundayCalendar)

        // Sem nenhum treino local.
        let empty = TrainingMonth([], month: reference, calendar: sundayCalendar)
        #expect(empty.start == (try Self.date(2026, 12, 1, 0, 0, calendar: sundayCalendar)))
        #expect(empty.blanks == 2)
        #expect(empty.days.count == 31)
        #expect(empty.workouts.isEmpty)
        #expect(empty.count == 0)
        #expect(empty.minutes == 0)
        #expect(empty.calories == nil)

        // Semana começando na segunda-feira (ex.: en_GB).
        let emptyMonday = TrainingMonth([], month: reference, calendar: mondayCalendar)
        #expect(emptyMonday.blanks == 1)
        #expect(emptyMonday.days.count == 31)

        // Treinos apenas em outro mês deixam o mês atual zerado.
        let otherMonthOnly = TrainingMonth(
            [Self.workout(.running, start: try Self.date(2026, 11, 15, 7, 0, calendar: sundayCalendar), minutes: 40, calories: 350)],
            month: reference,
            calendar: sundayCalendar
        )
        #expect(otherMonthOnly.workouts.isEmpty && otherMonthOnly.count == 0 && otherMonthOnly.minutes == 0 && otherMonthOnly.calories == nil)

        // Treinos no mês sem registro de calorias mantêm calories == nil (diferente de 0).
        let withoutCalories = TrainingMonth(
            [
                Self.workout(.strength, start: try Self.date(2026, 12, 5, 18, 0, calendar: sundayCalendar), minutes: 45, calories: nil),
                Self.workout(.core, start: try Self.date(2026, 12, 5, 19, 0, calendar: sundayCalendar), minutes: 15, calories: nil),
            ],
            month: reference,
            calendar: sundayCalendar
        )
        #expect(withoutCalories.workouts.count == 1)
        #expect(withoutCalories.count == 2)
        #expect(withoutCalories.minutes == 60)
        #expect(withoutCalories.calories == nil)
    }
}
