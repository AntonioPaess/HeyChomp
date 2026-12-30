import SwiftUI

/// Calendários à vista, por conta, e os avisos. Abre pelo botão da página Agenda.
struct AgendaSettings: View {
    @ObservedObject var model: CalendarViewModel
    let en: Bool
    @State var alerts = false

    /// As contas na ordem em que o Mac as informa; dentro de cada uma, por nome.
    static func accounts(_ sources: [CalendarSource]) -> [(name: String, calendars: [CalendarSource])] {
        var names: [String] = []
        for source in sources where !names.contains(source.account) { names.append(source.account) }
        return names.map { name in (name, sources.filter { $0.account == name }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageChoices(values: [false, true], selection: $alerts, columns: 2, height: 30) { $0 ? (en ? "Alerts" : "Avisos") : (en ? "Calendars" : "Calendários") }
            if alerts { alertSettings } else { calendarList }
        }
        .padding(16).frame(width: 340).foregroundStyle(CompanionStyle.ink)
        .background(CompanionStyle.surface)
    }

    // MARK: Calendários

    private var calendarList: some View {
        let shown = model.calendars.filter { model.isSelected($0.id) }.count, all = shown == model.calendars.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(verbatim: en ? "\(shown) of \(model.calendars.count) shown" : "\(shown) de \(model.calendars.count) à vista").foregroundStyle(CompanionStyle.muted)
                Spacer(minLength: 8)
                Button(all ? (en ? "Hide all" : "Esconder todos") : (en ? "Show all" : "Mostrar todos")) { model.setAllSelected(!all) }.buttonStyle(.plain).foregroundStyle(CompanionStyle.accent)
            }.font(.system(size: 12))
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Self.accounts(model.calendars), id: \.name) { account in
                        VStack(alignment: .leading, spacing: 2) {
                            if !account.name.isEmpty { Text(verbatim: account.name).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).lineLimit(1).truncationMode(.middle).padding(.bottom, 4) }
                            ForEach(account.calendars) { row($0) }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: min(380, CGFloat(model.calendars.count) * 32 + CGFloat(Self.accounts(model.calendars).count) * 38)).clipped()
            Text(en ? "Hidden calendars stay out of the page, and the team doesn't read or change them." : "Os escondidos saem da página, e a equipe não lê nem muda.").font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ source: CalendarSource) -> some View {
        let on = model.isSelected(source.id), color = Color(nsColor: source.color), box = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return Button { model.setSelected(!on, id: source.id) } label: {
            HStack(spacing: 10) {
                ZStack {
                    box.fill(on ? color : .clear)
                    box.strokeBorder(on ? .clear : color.opacity(0.7), lineWidth: 1.5)
                    if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.black.opacity(0.8)) }
                }.frame(width: 16, height: 16)
                Text(verbatim: source.title).font(.system(size: 13)).lineLimit(1).truncationMode(.middle).foregroundStyle(on ? CompanionStyle.ink : CompanionStyle.muted)
                Spacer(minLength: 0)
            }.frame(height: 30).contentShape(Rectangle())
        }.buttonStyle(.plain).help(source.title).accessibilityLabel(source.title).accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Avisos

    private var alertSettings: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageToggle(title: en ? "Reminders" : "Lembretes", detail: en ? "Alert when a reminder is due" : "Avisar na hora do lembrete", isOn: asking($model.notificationsEnabled))
            PageToggle(title: en ? "Events" : "Compromissos", detail: en ? "Alert before each one" : "Avisar antes de cada um", isOn: asking($model.eventAlertsEnabled))
            if model.eventAlertsEnabled {
                PageSetting(title: en ? "How long before" : "Antecedência") {
                    Picker("", selection: $model.eventLeadMinutes) {
                        Text(en ? "At start" : "Na hora").tag(0)
                        ForEach([5, 10, 15, 30], id: \.self) { Text(verbatim: "\($0) min").tag($0) }
                    }.labelsHidden().fixedSize()
                }
            }
            if model.notificationsEnabled || model.eventAlertsEnabled {
                PageSetting(title: en ? "Quiet hours" : "Silêncio", detail: model.quietStart == model.quietEnd ? (en ? "Off: same times" : "Desligado: horários iguais") : (en ? "Reminders wait until it ends" : "Os lembretes esperam acabar")) {
                    HStack(spacing: 6) {
                        hour($model.quietStart, en ? "From" : "Das")
                        Text(en ? "to" : "às").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                        hour($model.quietEnd, en ? "To" : "Até")
                    }
                }
            }
        }
    }
    private func hour(_ value: Binding<Int>, _ label: String) -> some View {
        Picker(label, selection: value) { ForEach(0..<24, id: \.self) { Text(verbatim: String(format: "%02d:00", $0)).tag($0) } }.labelsHidden().fixedSize()
    }
    /// Ligar um aviso já pede a permissão do macOS, em vez de um botão à parte.
    private func asking(_ value: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0; if $0 { model.requestNotificationAccess() } })
    }
}
