import EventKit
import Observation

/// Calendário e Lembretes do iPhone, para o Gantt. Lê e cria; nunca apaga o que não criou.
@MainActor
@Observable
final class AgendaService {
    struct Reminder: Identifiable, Hashable, Sendable {
        var id: String
        var title: String
        var due: Date?
    }

    private(set) var events: [DayEvent] = []
    private(set) var reminders: [Reminder] = []
    private(set) var calendarAccess = EKEventStore.authorizationStatus(for: .event)
    private(set) var reminderAccess = EKEventStore.authorizationStatus(for: .reminder)

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored var onChange: @MainActor () -> Void = {}

    /// O que a pessoa respondeu nesta abertura do app. No aparelho, o iOS pode seguir dizendo
    /// "nunca perguntado" depois da resposta; valer pela resposta evita um botão que não faz nada.
    @ObservationIgnored private var answers: [EKEntityType: Bool] = [:]

    static func access(_ status: EKAuthorizationStatus, answer: Bool?) -> EKAuthorizationStatus {
        guard status == .notDetermined, let answer else { return status }
        return answer ? .fullAccess : .denied
    }

    var canReadCalendar: Bool { calendarAccess == .fullAccess }
    var canUseReminders: Bool { reminderAccess == .fullAccess }

    /// Mudou algo no app Calendário ou Lembretes: lê de novo.
    func watchForChanges() async {
        for await _ in NotificationCenter.default.notifications(named: .EKEventStoreChanged).map({ _ in () }) { await reload() }
    }

    func requestCalendar() async {
        answers[.event] = (try? await store.requestFullAccessToEvents()) ?? false
        store.reset()
        await reload()
    }

    func requestReminders() async {
        answers[.reminder] = (try? await store.requestFullAccessToReminders()) ?? false
        store.reset()
        await reload()
    }

    /// Hoje e os próximos 13 dias.
    func reload() async {
        calendarAccess = Self.access(EKEventStore.authorizationStatus(for: .event), answer: answers[.event])
        reminderAccess = Self.access(EKEventStore.authorizationStatus(for: .reminder), answer: answers[.reminder])
        let today = Calendar.current.startOfDay(for: .now)
        guard let end = Calendar.current.date(byAdding: .day, value: 14, to: today) else { return }
        events = canReadCalendar ? store.events(matching: store.predicateForEvents(withStart: today, end: end, calendars: nil)).map {
            DayEvent(id: "\($0.eventIdentifier ?? $0.calendarItemIdentifier)-\($0.startDate.timeIntervalSince1970)", title: $0.title ?? tr("Sem título", "Untitled"), start: $0.startDate, end: $0.endDate, isAllDay: $0.isAllDay, location: $0.location?.split(whereSeparator: \.isNewline).first.map(String.init))
        }
        .sorted { ($0.start, $0.title) < ($1.start, $1.title) } : []
        reminders = canUseReminders ? await openReminders(until: end) : []
        onChange()
    }

    /// O EventKit responde numa fila dele. Sem `@Sendable`, o Swift exige a fila principal
    /// ali dentro e derruba o app assim que existe um lembrete para converter.
    private func openReminders(until end: Date) async -> [Reminder] {
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { @Sendable items in
                var list: [Reminder] = []
                for item in items ?? [] {
                    list.append(Reminder(id: item.calendarItemIdentifier, title: item.title ?? tr("Sem título", "Untitled"), due: item.dueDateComponents.flatMap { Calendar.current.date(from: $0) }))
                }
                continuation.resume(returning: list.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) })
            }
        }
    }

    func events(on day: Date) -> [DayEvent] {
        guard let interval = Calendar.current.dateInterval(of: .day, for: day) else { return [] }
        return events.filter { $0.start < interval.end && $0.end > interval.start }
    }

    // MARK: Criar e desfazer

    enum Failure: LocalizedError {
        case noAccess(String), noCalendar
        var errorDescription: String? {
            switch self {
            case .noAccess(let app): tr("Sem acesso a \(app). Libere em Ajustes do iPhone, HeyChomp.", "No access to \(app). Allow it in iPhone Settings, HeyChomp.")
            case .noCalendar: tr("Não achei onde salvar. Confira o app Calendário.", "I couldn't find where to save. Check the Calendar app.")
            }
        }
    }

    func createEvent(title: String, start: Date, minutes: Int) async throws -> String {
        if calendarAccess == .notDetermined { await requestCalendar() }
        guard canReadCalendar else { throw Failure.noAccess(tr("Calendário", "Calendar")) }
        guard let calendar = store.defaultCalendarForNewEvents else { throw Failure.noCalendar }
        let event = EKEvent(eventStore: store)
        event.title = title; event.startDate = start; event.endDate = start.addingTimeInterval(Double(minutes) * 60); event.calendar = calendar
        try store.save(event, span: .thisEvent)
        await reload()
        return event.eventIdentifier
    }

    func createReminder(title: String, date: Date?) async throws -> String {
        if reminderAccess == .notDetermined { await requestReminders() }
        guard canUseReminders else { throw Failure.noAccess(tr("Lembretes", "Reminders")) }
        guard let list = store.defaultCalendarForNewReminders() else { throw Failure.noCalendar }
        let item = EKReminder(eventStore: store)
        item.title = title; item.calendar = list
        if let date {
            item.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            item.addAlarm(EKAlarm(absoluteDate: date))
        }
        try store.save(item, commit: true)
        await reload()
        return item.calendarItemIdentifier
    }

    func complete(_ reminder: Reminder) async throws {
        guard let item = store.calendarItem(withIdentifier: reminder.id) as? EKReminder else { return }
        item.isCompleted = true
        try store.save(item, commit: true)
        await reload()
    }

    /// Só para o que o app acabou de criar.
    func remove(createdID: String) async throws {
        if let event = store.event(withIdentifier: createdID) { try store.remove(event, span: .thisEvent) }
        else if let item = store.calendarItem(withIdentifier: createdID) as? EKReminder { try store.remove(item, commit: true) }
        await reload()
    }
}
