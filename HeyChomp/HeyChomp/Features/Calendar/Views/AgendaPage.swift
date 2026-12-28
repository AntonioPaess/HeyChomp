import SwiftUI

/// Página Agenda do Mac: a semana (ou o mês) inteira à vista e, ao lado dela, só o dia escolhido.
/// Nada de lista sem fim: um dia muito cheio rola dentro do próprio cartão.
struct AgendaPage: View {
    @ObservedObject var model: CalendarViewModel
    var events: CompanionEventCenter? = nil
    let en: Bool
    @Environment(\.islandPreview) private var preview
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var settings = false
    @State private var composing = false
    @State private var title = ""
    @State private var due = Date().addingTimeInterval(3600)
    private var calendar: Calendar { .current }
    private var locale: Locale { Locale(identifier: en ? "en_US" : "pt_BR") }
    private var month: Bool { model.span == .month }

    var body: some View {
        Group {
            if model.accessState != .fullAccess {
                CalendarView(model: model, events: events).companionCard()
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    controls
                    if month {
                        HStack(alignment: .top, spacing: 14) {
                            monthCard.frame(maxHeight: .infinity)
                            // Quem tem mais itens fica com o espaço que sobra.
                            VStack(spacing: 14) {
                                dayCard.layoutPriority(dayFirst ? 1 : 0)
                                remindersCard.layoutPriority(dayFirst ? 0 : 1)
                            }.frame(width: 290)
                        }.fixedSize(horizontal: false, vertical: true)
                    } else {
                        weekCard
                        HStack(alignment: .top, spacing: 14) {
                            dayCard
                            remindersCard.frame(width: 290)
                        }.fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .foregroundStyle(CompanionStyle.ink)
        .onAppear {
            guard !preview else { return }
            if model.span == .day { model.span = .week }
            model.prepare()
            if !model.dateRange().contains(day) { day = calendar.startOfDay(for: model.selectedDate) }
        }
    }

    // MARK: Período

    private var controls: some View {
        HStack(spacing: 10) {
            Text(periodTitle).font(.system(size: 20, weight: .light)).lineLimit(1)
            Spacer(minLength: 12)
            HStack(spacing: 2) {
                choice(en ? "Week" : "Semana", .week)
                choice(en ? "Month" : "Mês", .month)
            }.padding(3).background(CompanionStyle.edge.opacity(0.06), in: SoftRect())
            GlassIconButton(symbol: "chevron.left", label: en ? "Previous" : "Anterior", size: 30) { move(-1) }
            Button(en ? "Today" : "Hoje") { select(.now) }.buttonStyle(CompanionButtonStyle(compact: true))
            GlassIconButton(symbol: "chevron.right", label: en ? "Next" : "Próximo", size: 30) { move(1) }
            GlassIconButton(symbol: "slider.horizontal.3", label: en ? "Calendars and alerts" : "Calendários e avisos", size: 30) { settings = true }
                .popover(isPresented: $settings, arrowEdge: .bottom) {
                    AgendaSettings(model: model, en: en)
                }
        }
    }

    private func choice(_ title: String, _ span: CalendarViewModel.Span) -> some View {
        Button { model.selectedDate = day; model.span = span } label: {
            Text(title).font(.system(size: 13)).foregroundStyle(model.span == span ? CompanionStyle.ink : CompanionStyle.muted)
                .padding(.horizontal, 14).frame(height: 26)
                .background(CompanionStyle.edge.opacity(model.span == span ? 0.14 : 0), in: SoftRect()).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(model.span == span ? .isSelected : [])
    }

    private var periodTitle: String {
        let range = model.dateRange()
        if month { return range.start.formatted(.dateTime.month(.wide).year().locale(locale)).capitalizedFirst }
        let last = range.end.addingTimeInterval(-1)
        return (range.start..<last).formatted(.interval.day().month(.wide).locale(locale))
    }

    private func move(_ amount: Int) {
        let next = calendar.date(byAdding: month ? .month : .weekOfYear, value: amount, to: day) ?? day
        select(next)
    }
    private func select(_ date: Date) {
        day = calendar.startOfDay(for: date)
        if !model.dateRange().contains(day) { model.selectedDate = day }
    }

    // MARK: Semana

    private var weekCard: some View {
        let start = model.dateRange().start
        return HStack(alignment: .top, spacing: 6) {
            ForEach(0..<7, id: \.self) { index in
                let date = calendar.date(byAdding: .day, value: index, to: start) ?? start
                weekDay(date, items: Self.events(on: date, in: model.events, calendar: calendar))
            }
        }
        .padding(12).glassPanel(radius: 24)
    }

    private func weekDay(_ date: Date, items: [CalendarEventSummary]) -> some View {
        Button { select(date) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(date.formatted(.dateTime.day())).font(.system(size: 24, weight: .thin)).monospacedDigit()
                    Text(date.formatted(.dateTime.weekday(.abbreviated).locale(locale)).replacingOccurrences(of: ".", with: "")).font(.system(size: 12))
                }.foregroundStyle(calendar.isDateInToday(date) ? CompanionStyle.accent : CompanionStyle.ink)
                ForEach(items.prefix(3)) { event in
                    HStack(alignment: .top, spacing: 6) {
                        RoundedRectangle(cornerRadius: 1).fill(color(event)).frame(width: 2, height: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(event.title).font(.system(size: 12)).lineLimit(1)
                            Text(time(event, short: true)).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                        }
                    }.opacity(event.endDate < .now ? 0.55 : 1)
                }
                if items.count > 3 { Text(en ? "+\(items.count - 3) more" : "mais \(items.count - 3)").font(.system(size: 11)).foregroundStyle(CompanionStyle.muted) }
                Spacer(minLength: 0)
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .topLeading).frame(height: 206)
            .background(CompanionStyle.edge.opacity(date == day ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale))), \(count(items.count))")
        .accessibilityAddTraits(date == day ? .isSelected : [])
    }

    // MARK: Mês

    private var monthCard: some View {
        let start = model.dateRange().start
        let offset = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        let length = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        let first = calendar.date(byAdding: .day, value: -offset, to: start) ?? start
        return VStack(spacing: 6) {
            HStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { index in
                    let date = calendar.date(byAdding: .day, value: index, to: first) ?? first
                    Text(date.formatted(.dateTime.weekday(.abbreviated).locale(locale)).replacingOccurrences(of: ".", with: ""))
                        .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).frame(maxWidth: .infinity)
                }
            }
            ForEach(0..<((offset + length + 6) / 7), id: \.self) { week in
                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { index in
                        monthDay(calendar.date(byAdding: .day, value: week * 7 + index, to: first) ?? first, in: start)
                    }
                }
            }
        }
        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity).glassPanel(radius: 24)
    }

    private func monthDay(_ date: Date, in monthStart: Date) -> some View {
        let inside = calendar.isDate(date, equalTo: monthStart, toGranularity: .month)
        let items = inside ? Self.events(on: date, in: model.events, calendar: calendar) : []
        return Button { select(date) } label: {
            VStack(spacing: 5) {
                Text(date.formatted(.dateTime.day())).font(.system(size: 16, weight: .light)).monospacedDigit()
                    .foregroundStyle(calendar.isDateInToday(date) ? CompanionStyle.accent : inside ? CompanionStyle.ink : CompanionStyle.muted.opacity(0.4))
                HStack(spacing: 3) { ForEach(items.prefix(3)) { Circle().fill(color($0)).frame(width: 5, height: 5) } }.frame(height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 54, maxHeight: .infinity)
            .background(CompanionStyle.edge.opacity(date == day ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(date.formatted(.dateTime.day().month(.wide).locale(locale))), \(count(items.count))")
        .accessibilityAddTraits(date == day ? .isSelected : [])
    }

    // MARK: Dia escolhido

    private var dayFirst: Bool { Self.events(on: day, in: model.events, calendar: calendar).count >= model.visibleReminders.count + (composing ? 2 : 0) }
    private var dayCard: some View {
        let items = Self.events(on: day, in: model.events, calendar: calendar)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(dayTitle).font(.system(size: 20, weight: .light)).lineLimit(1)
                Spacer(minLength: 8)
                if !items.isEmpty { Text(month ? "\(items.count)" : count(items.count)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
            }
            if items.isEmpty {
                Text(en ? "Nothing scheduled." : "Nada marcado.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
            } else if preview { rows(items)
            } else { list(items.count) { rows(items) } }
            Spacer(minLength: 0)
        }
        .padding(18).frame(maxWidth: .infinity, minHeight: 190, maxHeight: .infinity, alignment: .topLeading).glassPanel(radius: 24)
    }

    private var dayTitle: String {
        if calendar.isDateInToday(day) { return en ? "Today" : "Hoje" }
        if calendar.isDateInTomorrow(day) { return en ? "Tomorrow" : "Amanhã" }
        return day.formatted(.dateTime.weekday(.wide).day().month(month ? .abbreviated : .wide).locale(locale)).capitalizedFirst
    }

    private func rows(_ items: [CalendarEventSummary]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(items) { event in
                HStack(alignment: .top, spacing: 12) {
                    RoundedRectangle(cornerRadius: 1.5).fill(color(event)).frame(width: 3, height: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.title).font(.system(size: 13)).lineLimit(2)
                        Text("\(time(event)) · \(event.calendarTitle)").font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                    if event.hasLink { GlassIconButton(symbol: "video", label: en ? "Join \(event.title)" : "Entrar em \(event.title)", size: 28) { model.open(event) } }
                }.opacity(event.endDate < .now ? 0.55 : 1)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Lembretes

    /// Mostra tudo quando cabe e rola quando não cabe, com qualquer quantidade: contar itens para
    /// decidir deixava cinco compromissos vazarem por cima dos Lembretes.
    private func list(_ count: Int, @ViewBuilder _ rows: () -> some View) -> some View {
        let rows = rows()
        return ViewThatFits(in: .vertical) {
            rows
            ScrollView { rows }.clipped()
        }.frame(minHeight: 60, idealHeight: CGFloat(min(count, 5)) * 54, maxHeight: .infinity, alignment: .top)
    }
    private var remindersCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(en ? "Reminders" : "Lembretes").font(.system(size: 20, weight: .light))
                Spacer()
                GlassIconButton(symbol: composing ? "xmark" : "plus", label: composing ? (en ? "Cancel" : "Cancelar") : (en ? "New reminder" : "Novo lembrete"), size: 28) { composing.toggle() }
            }
            if composing {
                TextField(en ? "Remind me to…" : "Me lembre de…", text: $title).textFieldStyle(.plain).font(.system(size: 13))
                    .padding(.horizontal, 10).frame(height: 32).background(CompanionStyle.edge.opacity(0.07), in: SoftRect())
                HStack {
                    DatePicker("", selection: $due, in: Date()..., displayedComponents: [.date, .hourAndMinute]).labelsHidden()
                    Spacer(minLength: 4)
                    Button(en ? "Add" : "Criar") { model.addReminder(title: title, due: due); title = ""; composing = false }
                        .buttonStyle(CompanionButtonStyle(primary: true, compact: true)).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            if model.visibleReminders.isEmpty {
                if !composing { Text(en ? "No reminders." : "Nenhum lembrete.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted) }
            } else if preview { reminderRows
            } else { list(model.visibleReminders.count) { reminderRows } }
            Spacer(minLength: 0)
        }
        .padding(18).frame(maxWidth: .infinity, minHeight: 190, maxHeight: .infinity, alignment: .topLeading).glassPanel(radius: 24)
    }

    private var reminderRows: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(model.visibleReminders) { item in
                HStack(alignment: .top, spacing: 10) {
                    Button { model.dismiss(item.id) } label: { Image(systemName: "circle").font(.system(size: 15, weight: .light)) }
                        .buttonStyle(.plain).help(en ? "Complete" : "Concluir").accessibilityLabel(en ? "Complete \(item.title)" : "Concluir \(item.title)")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.system(size: 13)).lineLimit(2)
                        Text(item.effectiveDate.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(locale))).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
                    }
                    Spacer(minLength: 0)
                    Button(en ? "+10 min" : "+10 min") { model.snooze(item.id) }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
                        .help(en ? "Postpone 10 minutes" : "Adiar 10 minutos")
                }
            }
        }
    }

    // MARK: Dados

    private func count(_ value: Int) -> String { en ? "\(value) \(value == 1 ? "event" : "events")" : "\(value) \(value == 1 ? "compromisso" : "compromissos")" }
    private func time(_ event: CalendarEventSummary, short: Bool = false) -> String {
        if event.isAllDay { return en ? "All day" : "Dia todo" }
        let start = event.startDate.formatted(.dateTime.hour().minute().locale(locale))
        return short ? start : "\(start) – \(event.endDate.formatted(.dateTime.hour().minute().locale(locale)))"
    }
    private func color(_ event: CalendarEventSummary) -> Color {
        Color(nsColor: model.calendars.first { $0.id == event.calendarID }?.color ?? .systemGray)
    }

    /// Compromissos de um dia, em ordem. O mesmo compromisso em duas contas aparece uma vez só, com as duas citadas.
    static func events(on date: Date, in all: [CalendarEventSummary], calendar: Calendar = .current) -> [CalendarEventSummary] {
        let start = calendar.startOfDay(for: date), end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        var result: [CalendarEventSummary] = []
        for event in all.filter({ $0.startDate < end && $0.endDate > start }).sorted(by: { ($0.isAllDay ? 0 : 1, $0.startDate, $0.title) < ($1.isAllDay ? 0 : 1, $1.startDate, $1.title) }) {
            if let index = result.firstIndex(where: { $0.title.localizedCaseInsensitiveCompare(event.title) == .orderedSame && $0.startDate == event.startDate && $0.endDate == event.endDate }) {
                let kept = result[index]
                guard !kept.calendarTitle.components(separatedBy: " · ").contains(event.calendarTitle) || kept.url == nil else { continue }
                let names = kept.calendarTitle.components(separatedBy: " · ").contains(event.calendarTitle) ? kept.calendarTitle : "\(kept.calendarTitle) · \(event.calendarTitle)"
                result[index] = CalendarEventSummary(id: kept.id, title: kept.title, startDate: kept.startDate, endDate: kept.endDate, calendarID: kept.calendarID, calendarTitle: names, isAllDay: kept.isAllDay, url: kept.url ?? event.url)
            } else { result.append(event) }
        }
        return result
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
