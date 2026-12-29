import AppKit
import EventKit
import Foundation
import UserNotifications

enum CalendarAccessState: Equatable {
    case notDetermined, writeOnly, fullAccess, denied, restricted
    var title: String {
        switch self {
        case .notDetermined: "Calendar access not requested"
        case .writeOnly: "Calendar read access required"
        case .fullAccess: "Calendar access granted"
        case .denied: "Calendar access denied"
        case .restricted: "Calendar access restricted"
        }
    }
}

struct CalendarSource: Identifiable, Equatable {
    let id: String
    let title: String
    let color: NSColor
    /// A conta de onde ele vem (iCloud, Google…): três "Feriados" só se distinguem por ela.
    var account = ""
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id && lhs.title == rhs.title }
}

struct CalendarEventSummary: Identifiable, Equatable {
    let id: String
    let title: String
    let startDate: Date
    let endDate: Date
    let calendarID: String
    let calendarTitle: String
    let isAllDay: Bool
    let url: URL?
    var hasGuests = false
    var repeats = false
    /// Assinaturas, aniversários e calendários só de leitura não mudam.
    var canChange = true
    /// Avisos do evento, em minutos antes do início.
    var alerts: [Int] = []
    var hasLink: Bool { url != nil }
    var relativeStart: String {
        let minutes = Int(ceil(startDate.timeIntervalSinceNow / 60))
        if minutes <= 0 { return "Now" }
        if minutes == 1 { return "In 1 minute" }
        if minutes < 60 { return "In \(minutes) minutes" }
        let hours = minutes / 60
        return hours == 1 ? "In 1 hour" : "In \(hours) hours"
    }
}

struct CalendarSnapshot {
    let events: [CalendarEventSummary]
    let calendars: [CalendarSource]
    let fetchedAt: Date
}

struct CalendarDraft: Equatable {
    var title: String
    var start: Date
    var end: Date
    var isAllDay = false
    var location: String?
    var notes: String?
    /// Minutos antes do início em que o Calendário avisa, em todos os aparelhos.
    var alert: Int?
}
/// Só o que muda; o resto do evento fica como está.
struct CalendarChange: Equatable {
    var title: String?
    var start: Date?
    var end: Date?
    var location: String?
    var notes: String?
    var isAllDay: Bool?
    /// Troca os avisos do evento por um só, tantos minutos antes.
    var alert: Int?
    /// `start` veio só com o dia: num evento com hora, a hora fica.
    var startIsDay = false
    var isEmpty: Bool { self == CalendarChange() }
}
/// O evento que a pessoa viu no cartão.
struct CalendarTarget: Equatable {
    var id: String
    var title: String
    var start: Date
    var following = false
    var notifiesGuests = false
}
enum CalendarProblem: LocalizedError, Equatable {
    case access, date(String), hour, title, order, missing, changed(String), readOnly(String), guests, nothing, exists, calendar([String]), unavailable, unconfirmed
    var errorDescription: String? {
        switch self {
        case .access: "o HeyChomp não tem acesso ao calendário. A pessoa libera em Agenda › Conectar calendário."
        case .date(let key): "falta uma data válida em \(key), como 2026-12-31T09:00."
        case .hour: "falta a hora do novo início, como 2026-12-31T09:00."
        case .title: "falta o nome do evento."
        case .order: "o fim precisa vir depois do início."
        case .missing: "não achei esse evento com esse id e esse início. Chame list_events de novo."
        case .changed(let now): "o nome não bate com o evento, que é \(now). Chame list_events de novo."
        case .readOnly(let name): "o calendário \(name) é só de leitura."
        case .guests: "o evento tem convidados, que podem ser avisados. Se a pessoa quer mesmo, chame de novo com notify_guests true."
        case .nothing: "nada para mudar foi informado."
        case .exists: "já existe um evento com esse nome nesse horário."
        case .calendar(let names): "não achei esse calendário. Os que aceitam eventos: \(names.joined(separator: ", "))."
        case .unavailable: "este calendário não aceita mudanças."
        case .unconfirmed: "o calendário não confirmou a mudança. Confira no app Calendário."
        }
    }
}

@MainActor
protocol CalendarReading {
    var accessState: CalendarAccessState { get }
    func requestAccess() async throws -> Bool
    func load(from start: Date, to end: Date, selectedIDs: Set<String>?) -> CalendarSnapshot
    /// Calendário padrão da pessoa para eventos novos.
    var defaultCalendarID: String? { get }
    /// Calendários que aceitam eventos.
    var writableIDs: Set<String> { get }
    func create(_ draft: CalendarDraft, calendarID: String) throws -> String
    func update(_ event: CalendarEventSummary, _ change: CalendarChange, following: Bool) throws
    func delete(_ event: CalendarEventSummary, following: Bool) throws
}
extension CalendarReading {
    var defaultCalendarID: String? { nil }
    var writableIDs: Set<String> { [] }
    func create(_ draft: CalendarDraft, calendarID: String) throws -> String { throw CalendarProblem.unavailable }
    func update(_ event: CalendarEventSummary, _ change: CalendarChange, following: Bool) throws { throw CalendarProblem.unavailable }
    func delete(_ event: CalendarEventSummary, following: Bool) throws { throw CalendarProblem.unavailable }
}

@MainActor
final class EventKitCalendarReader: CalendarReading {
    private let store = EKEventStore()
    var accessState: CalendarAccessState {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: .notDetermined
        case .writeOnly: .writeOnly
        case .fullAccess: .fullAccess
        case .denied: .denied
        case .restricted: .restricted
        @unknown default: .restricted
        }
    }
    func requestAccess() async throws -> Bool { try await store.requestFullAccessToEvents() }
    func load(from start: Date, to end: Date, selectedIDs: Set<String>?) -> CalendarSnapshot {
        let sources = store.calendars(for: .event)
        let included = sources.filter { selectedIDs?.contains($0.calendarIdentifier) ?? true }
        let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: included))
            .filter { $0.endDate > start && $0.startDate < end }
            .sorted { $0.startDate < $1.startDate }
            .map { event in
                CalendarEventSummary(id: event.eventIdentifier ?? "\(event.calendar.calendarIdentifier)-\(event.startDate.timeIntervalSince1970)-\(event.title ?? "")",
                    title: event.title?.isEmpty == false ? event.title! : "Untitled event", startDate: event.startDate,
                    endDate: event.endDate, calendarID: event.calendar.calendarIdentifier, calendarTitle: event.calendar.title,
                    isAllDay: event.isAllDay, url: Self.webURL(event.url) ?? Self.firstURL(event.location) ?? Self.firstURL(event.notes),
                    hasGuests: event.hasAttendees, repeats: event.hasRecurrenceRules || event.isDetached, canChange: event.calendar.allowsContentModifications,
                    alerts: (event.alarms ?? []).filter { $0.absoluteDate == nil }.map { Int(-$0.relativeOffset / 60) })
            }
        return CalendarSnapshot(events: events, calendars: sources.map { CalendarSource(id: $0.calendarIdentifier, title: $0.title, color: $0.color, account: $0.source?.title ?? "") }, fetchedAt: Date())
    }
    var defaultCalendarID: String? { store.defaultCalendarForNewEvents?.calendarIdentifier }
    var writableIDs: Set<String> { Set(store.calendars(for: .event).filter(\.allowsContentModifications).map(\.calendarIdentifier)) }
    func create(_ draft: CalendarDraft, calendarID: String) throws -> String {
        guard let calendar = store.calendar(withIdentifier: calendarID) else { throw CalendarProblem.missing }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar; event.title = draft.title; event.isAllDay = draft.isAllDay
        event.startDate = draft.start; event.endDate = draft.end; event.location = draft.location; event.notes = draft.notes
        if let alert = draft.alert { event.alarms = [EKAlarm(relativeOffset: TimeInterval(-60 * alert))] }
        try commit { try store.save(event, span: .thisEvent, commit: true) }
        guard let id = event.eventIdentifier else { throw CalendarProblem.unconfirmed }
        return id
    }
    func update(_ event: CalendarEventSummary, _ change: CalendarChange, following: Bool) throws {
        let found = try occurrence(event)
        if let title = change.title { found.title = title }
        if let whole = change.isAllDay { found.isAllDay = whole }
        if let start = change.start { found.startDate = start }
        if let end = change.end { found.endDate = end }
        if let location = change.location { found.location = location }
        if let notes = change.notes { found.notes = notes }
        if let alert = change.alert { found.alarms = [EKAlarm(relativeOffset: TimeInterval(-60 * alert))] }
        try commit { try store.save(found, span: following ? .futureEvents : .thisEvent, commit: true) }
    }
    func delete(_ event: CalendarEventSummary, following: Bool) throws {
        let found = try occurrence(event)
        try commit { try store.remove(found, span: following ? .futureEvents : .thisEvent, commit: true) }
    }
    /// Os dias de uma série têm o mesmo id: o início diz qual deles.
    private func occurrence(_ event: CalendarEventSummary) throws -> EKEvent {
        let near = store.predicateForEvents(withStart: event.startDate.addingTimeInterval(-60), end: event.endDate.addingTimeInterval(60), calendars: nil)
        guard let found = store.events(matching: near).first(where: { $0.eventIdentifier == event.id && $0.startDate == event.startDate }) else { throw CalendarProblem.missing }
        return found
    }
    /// Uma gravação recusada não pode ficar pendente e sair junto com a próxima.
    private func commit(_ work: () throws -> Void) throws {
        do { try work() } catch { store.reset(); throw error }
    }
    private static func webURL(_ url: URL?) -> URL? {
        guard let url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url
    }
    private static func firstURL(_ text: String?) -> URL? {
        guard let text else { return nil }
        for token in text.split(whereSeparator: { $0.isWhitespace }) {
            let candidate = token.trimmingCharacters(in: .punctuationCharacters)
            if let url = webURL(URL(string: candidate)) { return url }
        }
        return nil
    }
}

struct ChompReminder: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var dueDate: Date
    var completed = false
    var snoozedUntil: Date?
    var effectiveDate: Date { snoozedUntil ?? dueDate }
}

@MainActor
protocol ReminderNotifying {
    func schedule(_ reminder: ChompReminder, enabled: Bool, quietStart: Int, quietEnd: Int) async
    func cancel(_ id: UUID)
    func scheduleEvent(_ event: CalendarEventSummary, key: String, at due: Date, quietStart: Int, quietEnd: Int) async
    func cancelEvents(_ keys: Set<String>)
}

@MainActor
final class LocalReminderNotifier: ReminderNotifying {
    private let center = UNUserNotificationCenter.current()
    func schedule(_ reminder: ChompReminder, enabled: Bool, quietStart: Int, quietEnd: Int) async {
        cancel(reminder.id)
        guard enabled, !reminder.completed else { return }
        let now = Date()
        guard let due = Self.scheduledDate(for: reminder.effectiveDate, now: now, quietStart: quietStart, quietEnd: quietEnd) else { return }
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = "HeyChomp reminder"
        content.body = reminder.title
        content.userInfo = ["reminderID": reminder.id.uuidString]
        content.categoryIdentifier = "heychomp.schedule"
        try? await center.add(UNNotificationRequest(identifier: reminder.id.uuidString, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, due.timeIntervalSinceNow), repeats: false)))
    }
    func scheduleEvent(_ event: CalendarEventSummary, key: String, at due: Date, quietStart: Int, quietEnd: Int) async {
        center.removePendingNotificationRequests(withIdentifiers: [key])
        let now = Date()
        guard due > now else { return }
        let hour = Calendar.current.component(.hour, from: due)
        let quiet = quietStart != quietEnd && (quietStart < quietEnd ? (hour >= quietStart && hour < quietEnd) : (hour >= quietStart || hour < quietEnd))
        guard !quiet else { return }
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = "Upcoming event"
        content.body = event.title
        content.userInfo = ["calendarEventKey": key]
        content.categoryIdentifier = "heychomp.schedule"
        try? await center.add(UNNotificationRequest(identifier: key, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, due.timeIntervalSinceNow), repeats: false)))
    }
    func cancelEvents(_ keys: Set<String>) { center.removePendingNotificationRequests(withIdentifiers: Array(keys)) }
    static func scheduledDate(for due: Date, now: Date, quietStart: Int, quietEnd: Int, calendar: Calendar = .current) -> Date? {
        guard due > now else { return nil }
        guard quietStart != quietEnd, (0..<24).contains(quietStart), (0..<24).contains(quietEnd) else { return due }
        let hour = calendar.component(.hour, from: due)
        let quiet = quietStart < quietEnd ? (hour >= quietStart && hour < quietEnd) : (hour >= quietStart || hour < quietEnd)
        guard quiet else { return due }
        let targetDay = quietStart > quietEnd && hour >= quietStart ? calendar.date(byAdding: .day, value: 1, to: due) ?? due : due
        return calendar.date(bySettingHour: quietEnd, minute: 0, second: 0, of: targetDay) ?? due
    }
    func cancel(_ id: UUID) { center.removePendingNotificationRequests(withIdentifiers: [id.uuidString]) }
    func requestAccess() async -> Bool { (try? await center.requestAuthorization(options: [.alert, .badge, .sound])) ?? false }
    static func registerActions() {
        let actions = [UNNotificationAction(identifier: "heychomp.snooze", title: "Snooze 10 minutes"),
                       UNNotificationAction(identifier: "heychomp.dismiss", title: "Dismiss")]
        UNUserNotificationCenter.current().setNotificationCategories([UNNotificationCategory(identifier: "heychomp.schedule", actions: actions, intentIdentifiers: [], options: [])])
    }
}
