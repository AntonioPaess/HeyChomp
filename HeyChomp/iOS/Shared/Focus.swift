import Foundation

/// Foco da Rita. O tempo vem das datas salvas, então continua certo com o app fechado.
struct FocusTimer: Codable, Hashable, Sendable {
    struct Session: Codable, Identifiable, Hashable, Sendable {
        var id = UUID()
        var start: Date
        var seconds: TimeInterval
        var isComplete: Bool
    }

    /// Duração escolhida, em minutos.
    var minutes = 25
    var dailyGoal = 120
    var startedAt: Date?
    var endsAt: Date?
    /// Preenchido só enquanto está pausado.
    var pausedRemaining: TimeInterval?
    var sessions: [Session] = []
    /// Minutos feitos no Mac, por dia ("2026-12-27"). Não entram em `sessions`.
    var elsewhere: [String: Int]?

    static let choices = [15, 25, 50, 90]

    var isActive: Bool { startedAt != nil }
    var isPaused: Bool { isActive && pausedRemaining != nil }
    var isRunning: Bool { isActive && endsAt != nil }
    private var total: TimeInterval { Double(minutes) * 60 }

    func remaining(at now: Date) -> TimeInterval {
        if let pausedRemaining { return pausedRemaining }
        guard let endsAt else { return total }
        return max(0, endsAt.timeIntervalSince(now))
    }

    /// De 0 a 1, quanto já passou.
    func progress(at now: Date) -> Double {
        isActive && total > 0 ? min(1, max(0, 1 - remaining(at: now) / total)) : 0
    }

    mutating func start(minutes: Int? = nil, at now: Date) {
        settle(at: now)
        guard !isActive else { return }
        if let minutes { self.minutes = min(max(minutes, 1), 180) }
        startedAt = now
        endsAt = now.addingTimeInterval(total)
    }

    mutating func pause(at now: Date) {
        settle(at: now)
        guard isRunning else { return }
        pausedRemaining = remaining(at: now)
        endsAt = nil
    }

    mutating func resume(at now: Date) {
        guard let left = pausedRemaining else { return }
        endsAt = now.addingTimeInterval(left)
        pausedRemaining = nil
    }

    /// Encerra antes da hora. Menos de um minuto não conta.
    mutating func stop(at now: Date) {
        settle(at: now)
        guard isActive else { return }
        finish(seconds: total - remaining(at: now), complete: false)
    }

    /// Se a hora já passou, registra a sessão. Chamar ao abrir e a cada volta do app.
    mutating func settle(at now: Date) {
        if let endsAt, endsAt <= now { finish(seconds: total, complete: true) }
    }

    private mutating func finish(seconds: TimeInterval, complete: Bool) {
        if let startedAt, seconds >= 60 { sessions.append(Session(start: startedAt, seconds: seconds, isComplete: complete)) }
        startedAt = nil; endsAt = nil; pausedRemaining = nil
    }

    func sessions(on day: Date, calendar: Calendar = .current) -> [Session] {
        sessions.filter { calendar.isDate($0.start, inSameDayAs: day) }
    }

    /// Minutos focados no dia, com a sessão em andamento.
    func minutes(on day: Date, now: Date, calendar: Calendar = .current) -> Int {
        var seconds = sessions(on: day, calendar: calendar).reduce(0) { $0 + $1.seconds }
        if let startedAt, calendar.isDate(startedAt, inSameDayAs: day) { seconds += total - remaining(at: now) }
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return Int(seconds / 60) + (elsewhere?[String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)] ?? 0)
    }
}

enum Clock {
    /// "18:20"
    static func countdown(_ seconds: TimeInterval) -> String {
        let value = Int(seconds.rounded(.up))
        return String(format: "%02d:%02d", value / 60, value % 60)
    }

    /// "2h40", "45 min"
    static func span(minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : String(format: "%dh%02d", minutes / 60, minutes % 60)
    }

    static func time(_ date: Date) -> String {
        if AppLanguage.english { return date.formatted(.dateTime.hour().minute().locale(AppLanguage.locale)) }
        return date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(AppLanguage.locale))
    }

    /// "em 1h20", "agora", "amanhã", "qui 10 dez"
    static func relative(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if date <= now { return tr("agora", "now") }
        if calendar.isDate(date, inSameDayAs: now) { return tr("em \(span(minutes: max(1, Int(date.timeIntervalSince(now) / 60))))", "in \(span(minutes: max(1, Int(date.timeIntervalSince(now) / 60))))") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) { return tr("amanhã", "tomorrow") }
        return day(date)
    }

    /// "agora", "há 4 min", "14:32", "qui 10 dez"
    static func ago(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        if minutes < 1 { return tr("agora", "now") }
        if minutes < 60 { return tr("há \(minutes) min", "\(minutes) min ago") }
        return calendar.isDate(date, inSameDayAs: now) ? time(date) : day(date)
    }

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(AppLanguage.locale))
            .replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " de ", with: " ")
    }
}
