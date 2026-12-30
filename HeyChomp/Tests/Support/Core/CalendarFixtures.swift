import AppKit
import Foundation

@MainActor final class CoreCalendarReader: CalendarReading {
  var accessState: CalendarAccessState = .fullAccess
  var events: [CalendarEventSummary] = []
  var lastRange: DateInterval?
  var onLoad: (() -> Void)?
  let now: Date
  init(now: Date) { self.now = now }
  func requestAccess() async throws -> Bool {
    accessState = .fullAccess
    return true
  }
  func load(from start: Date, to end: Date, selectedIDs: Set<String>?) -> CalendarSnapshot {
    lastRange = DateInterval(start: start, end: end)
    onLoad?()
    return CalendarSnapshot(
      events: events.filter { $0.endDate > start && $0.startDate < end },
      calendars: [
        CalendarSource(id: "one", title: "Work", color: .red),
        CalendarSource(id: "two", title: "Home", color: .blue),
      ], fetchedAt: now)
  }
  var defaultCalendarID: String? { "two" }
  var writableIDs: Set<String> = ["one", "two"]
  /// O calendário aceita a ordem e não grava: o app não pode dizer que deu certo.
  var ignoresChanges = false
  var following: [Bool] = []
  private func make(_ id: String, _ title: String, _ start: Date, _ end: Date, _ whole: Bool, _ calendarID: String, _ alert: Int? = nil) -> CalendarEventSummary {
    CalendarEventSummary(
      id: id, title: title, startDate: start, endDate: end, calendarID: calendarID,
      calendarTitle: calendarID == "one" ? "Work" : "Home", isAllDay: whole, url: nil, alerts: alert.map { [$0] } ?? [])
  }
  func create(_ draft: CalendarDraft, calendarID: String) throws -> String {
    let id = "new-\(events.count)"
    if !ignoresChanges { events.append(make(id, draft.title, draft.start, draft.end, draft.isAllDay, calendarID, draft.alert)) }
    return id
  }
  func update(_ event: CalendarEventSummary, _ change: CalendarChange, following: Bool) throws {
    self.following.append(following)
    guard !ignoresChanges, let at = events.firstIndex(where: { $0.id == event.id }) else { return }
    events[at] = make(event.id, change.title ?? event.title, change.start ?? event.startDate, change.end ?? event.endDate, change.isAllDay ?? event.isAllDay, event.calendarID, change.alert ?? event.alerts.first)
  }
  func delete(_ event: CalendarEventSummary, following: Bool) throws {
    self.following.append(following)
    if !ignoresChanges { events.removeAll { $0.id == event.id } }
  }
}

@MainActor final class CoreReminderNotifier: ReminderNotifying {
  var scheduled: [UUID] = []
  var cancelled: [UUID] = []
  var eventKeys: [String] = []
  var cancelledEventKeys: Set<String> = []
  var onEventScheduled: (() -> Void)?
  func schedule(_ reminder: ChompReminder, enabled: Bool, quietStart: Int, quietEnd: Int) async {
    scheduled.append(reminder.id)
  }
  func scheduleEvent(
    _ event: CalendarEventSummary, key: String, at due: Date, quietStart: Int, quietEnd: Int
  ) async {
    eventKeys.append(key)
    onEventScheduled?()
  }
  func cancelEvents(_ keys: Set<String>) { cancelledEventKeys.formUnion(keys) }
  func cancel(_ id: UUID) { cancelled.append(id) }
}

@MainActor final class CoreCalendarFixture {
  let storage: TestDefaults
  let now = Date(timeIntervalSince1970: 1_800_000_000)
  let calendar: Calendar
  let reader: CoreCalendarReader
  let notifier = CoreReminderNotifier()
  var activations = 0
  init() throws {
    storage = try TestDefaults()
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    calendar.locale = Locale(identifier: "en_US_POSIX")
    self.calendar = calendar
    reader = CoreCalendarReader(now: now)
    reader.events = [
      CalendarEventSummary(
        id: "a", title: "Meeting", startDate: now.addingTimeInterval(1800),
        endDate: now.addingTimeInterval(3600), calendarID: "one", calendarTitle: "Work",
        isAllDay: false, url: URL(string: "https://example.com/meet")),
      CalendarEventSummary(
        id: "b", title: "Home", startDate: now.addingTimeInterval(2400),
        endDate: now.addingTimeInterval(4200), calendarID: "two", calendarTitle: "Home",
        isAllDay: false, url: nil),
    ]
  }
  func model() -> CalendarViewModel {
    CalendarViewModel(
      reader: reader, notifier: notifier, defaults: storage.value, observesSystem: false,
      now: { self.now }, calendar: calendar, activateApplication: { self.activations += 1 })
  }
  func cleanup() { storage.cleanup() }
}
