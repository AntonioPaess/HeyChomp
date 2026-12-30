import UserNotifications

/// Avisos do iPhone. Os do Mac chegam pela Apple com texto fixo; o que a equipe escreveu só aparece depois, posto aqui.
@MainActor
enum Alerts {
    static let standCategory = "levantar"
    static let stoodAction = "levantei"
    private static var center: UNUserNotificationCenter { .current() }

    static func status() async -> UNAuthorizationStatus { await center.notificationSettings().authorizationStatus }

    @discardableResult
    static func request() async -> Bool {
        register()
        return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    nonisolated static let permitCategory = "permissao", denyCategory = "permissao-negar", allowAction = "permitir", denyAction = "negar", permitKey = "permissao"
    /// Os botões dos avisos. Precisa valer desde a abertura, também quando o aviso abre o app fechado.
    static func register() {
        let deny = UNNotificationAction(identifier: denyAction, title: tr("Negar", "Deny"), options: .destructive)
        // Com o iPhone bloqueado, permitir pede o desbloqueio.
        let allow = UNNotificationAction(identifier: allowAction, title: tr("Permitir uma vez", "Allow once"), options: .authenticationRequired)
        center.setNotificationCategories([
            UNNotificationCategory(identifier: standCategory, actions: [UNNotificationAction(identifier: stoodAction, title: tr("Levantei", "I stood up"))], intentIdentifiers: []),
            UNNotificationCategory(identifier: permitCategory, actions: [allow, deny], intentIdentifiers: []),
            UNNotificationCategory(identifier: denyCategory, actions: [deny], intentIdentifiers: []),
        ])
    }
    /// Texto que não cabe inteiro no aviso só se permite depois de aberto e lido.
    nonisolated static func canAllow(_ permit: CloudReply.Permit) -> Bool { (permit.detail ?? permit.summary).count + (permit.reason?.count ?? 0) <= 500 }

    static func permit(_ permit: CloudReply.Permit, talk: String, sealed: Bool) {
        let content = UNMutableNotificationContent(), whole = canAllow(permit), text = permit.detail ?? permit.summary
        content.title = permit.title; content.subtitle = permit.place
        content.body = sealed ? AppModel.sealedText : [permit.reason, whole ? text : text.prefix(220) + "… " + tr("Abra para ler inteiro.", "Open to read all of it.")].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
        content.sound = .default; content.interruptionLevel = .active; content.threadIdentifier = "permissao"
        content.categoryIdentifier = sealed ? "" : whole ? permitCategory : denyCategory
        content.userInfo = [permitKey: permit.id, "conversa": talk]
        center.add(UNNotificationRequest(identifier: "mac-permit-" + permit.id, content: content, trigger: nil))
    }
    static func dropPermits(except open: Set<String>) async {
        let gone = await center.deliveredNotifications().compactMap { note in (note.request.content.userInfo[permitKey] as? String).flatMap { open.contains($0) ? nil : note.request.identifier } }
        if !gone.isEmpty { center.removeDeliveredNotifications(withIdentifiers: gone) }
    }
    /// A pessoa respondeu um aviso que já não valia: outra tela respondeu antes, ou o trabalho parou.
    static func late() {
        center.add(make("mac-tarde", title: tr("Este pedido já foi encerrado", "This request is already closed"), body: tr("Ele foi respondido em outro lugar, ou o trabalho parou.", "It was answered elsewhere, or the work stopped."), trigger: UNTimeIntervalNotificationTrigger(timeInterval: 0.5, repeats: false)))
    }

    static func focusEnds(at date: Date?) {
        center.removePendingNotificationRequests(withIdentifiers: ["foco"])
        guard let date, date > .now else { return }
        add("foco", title: tr("Foco concluído", "Focus finished"), body: tr("Hora de uma pausa.", "Time for a break."), trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false))
    }

    /// Repete todo dia, das 8h às 22h. Devolve o prefixo usado para cancelar.
    static func repeating(title: String, everyMinutes: Int) async throws -> String {
        guard await request() else { throw Failure.denied }
        let id = "repete-\(UUID().uuidString)", step = max(30, everyMinutes)
        for minute in stride(from: 8 * 60, through: 22 * 60, by: step) {
            var time = DateComponents(); time.hour = minute / 60; time.minute = minute % 60
            try await center.add(make("\(id)-\(minute)", title: title, body: "", trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: true)))
        }
        return id
    }

    static func cancel(prefix: String) async {
        let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    /// De hora em hora, das 9h às 18h. Quem se mexeu na última meia hora pula só o próximo aviso.
    static func stand(_ on: Bool, movedAt: Date? = nil, now: Date = .now) async {
        await cancel(prefix: "levantar-")
        guard on else { return }
        let skipped = skippedStand(movedAt: movedAt, now: now)
        for hour in 9...18 {
            var time = DateComponents(); time.hour = hour; time.minute = 50
            if hour == skipped, let next = Calendar.current.date(bySettingHour: hour, minute: 50, second: 0, of: now.addingTimeInterval(86_400)) {
                time = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: next)
            }
            add("levantar-\(hour)", title: tr("Que tal levantar 2 minutos?", "How about standing up for 2 minutes?"), body: tr("Faz um tempo que não vejo você andar.", "I haven't seen you walk in a while."), trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: hour != skipped), category: standCategory)
        }
    }

    /// A hora do próximo aviso, se ele for tocar menos de meia hora depois do último passo.
    nonisolated static func skippedStand(movedAt: Date?, now: Date, calendar: Calendar = .current) -> Int? {
        guard let movedAt, let next = (0...1).compactMap({ calendar.date(byAdding: .hour, value: $0, to: now) }).compactMap({ calendar.date(bySettingHour: calendar.component(.hour, from: $0), minute: 50, second: 0, of: $0) }).first(where: { $0 > now }),
              next.timeIntervalSince(movedAt) < 1800 else { return nil }
        return calendar.component(.hour, from: next)
    }

    static func morning(_ on: Bool) {
        center.removePendingNotificationRequests(withIdentifiers: ["manha"])
        guard on else { return }
        add("manha", title: tr("Bom dia", "Good morning"), body: tr("Abra para ver sua agenda, seu sono e suas contas de hoje.", "Open to see today's calendar, sleep and bills."), trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: 8), repeats: true))
    }

    /// 15 minutos antes dos próximos eventos lidos do Calendário.
    static func events(_ events: [DayEvent], on: Bool) async {
        await cancel(prefix: "evento-")
        guard on else { return }
        // O iOS guarda 64 avisos por app; estes não podem tomar o lugar dos outros.
        for event in events.filter({ !$0.isAllDay && $0.start.timeIntervalSinceNow > 15 * 60 }).prefix(15) {
            add("evento-\(event.id)", title: event.title, body: [tr("Em 15 min", "In 15 min"), event.location].compactMap { $0 }.joined(separator: " · "),
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: event.start.timeIntervalSinceNow - 15 * 60, repeats: false))
        }
    }

    /// O Mac respondeu ou precisa da pessoa, com o iPhone em outro app. `talk` é a conversa a abrir.
    static func mac(title: String, body: String, talk: String, quiet: Bool) {
        let request = make("mac-\(talk)", title: title, body: body, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 0.5, repeats: false))
        guard quiet, let content = request.content.mutableCopy() as? UNMutableNotificationContent else { center.add(request); return }
        content.sound = nil; content.interruptionLevel = .passive
        center.add(UNNotificationRequest(identifier: request.identifier, content: content, trigger: request.trigger))
    }

    /// Tira os avisos de texto fixo, quando o de verdade já chegou.
    static func dropPushes() async -> Bool {
        let shown = await center.deliveredNotifications()
        guard shown.contains(where: { $0.request.identifier.hasPrefix("mac-") && $0.date.timeIntervalSinceNow > -60 }) else { return false }
        center.removeDeliveredNotifications(withIdentifiers: shown.filter { $0.request.trigger is UNPushNotificationTrigger }.map(\.request.identifier))
        return true
    }

    static func removeAll() {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    enum Failure: LocalizedError {
        case denied
        var errorDescription: String? { tr("Sem permissão para avisar. Libere Notificações em Ajustes do iPhone, HeyChomp.", "No permission to notify you. Allow Notifications in iPhone Settings, HeyChomp.") }
    }

    private static func make(_ id: String, title: String, body: String, trigger: UNNotificationTrigger, category: String = "") -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body; content.sound = .default; content.categoryIdentifier = category
        return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    }

    private static func add(_ id: String, title: String, body: String, trigger: UNNotificationTrigger, category: String = "") {
        center.add(make(id, title: title, body: body, trigger: trigger, category: category))
    }
}
