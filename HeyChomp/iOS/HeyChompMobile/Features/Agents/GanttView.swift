import SwiftUI

/// Gantt: agenda do Calendário, lembretes e o diário.
struct GanttView: View {
    enum Section: String, CaseIterable {
        case agenda, journal
        var title: String { self == .agenda ? tr("Agenda", "Calendar") : tr("Diário", "Journal") }
    }

    @Environment(AppModel.self) private var app
    @State private var section = Section.agenda
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var draft = ""
    @State private var kind = JournalEntry.Kind.task
    @State private var problem: String?

    var body: some View {
        ScreenScroll {
            AgentHeader(agent: .gantt)
            Picker(tr("Seção", "Section"), selection: $section) { ForEach(Section.allCases, id: \.self) { Text($0.title).tag($0) } }
                .pickerStyle(.segmented).sensoryFeedback(.selection, trigger: section)
            days
            switch section {
            case .agenda: agenda
            case .journal: journal
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(Palette.destructive) }
            AskBar(agent: .gantt)
            Text(tr("E-mail: em breve, pelo Mac.", "Email: coming soon, through the Mac.")).font(.footnote).foregroundStyle(Palette.muted)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await app.agenda.reload() }
    }

    /// Na agenda, de hoje em diante. No diário, os últimos sete dias.
    private var days: some View {
        let today = Calendar.current.startOfDay(for: .now), range = section == .agenda ? 0...6 : -6...0
        return HStack(spacing: 6) {
            ForEach(Array(range), id: \.self) { offset in
                let date = Calendar.current.date(byAdding: .day, value: offset, to: today) ?? today, isSelected = Calendar.current.isDate(date, inSameDayAs: day)
                let marked = section == .agenda ? !app.agenda.events(on: date).isEmpty : app.archive.journal.contains { Calendar.current.isDate($0.day, inSameDayAs: date) }
                Button { day = date } label: {
                    VStack(spacing: 3) {
                        Text(date.formatted(.dateTime.weekday(.abbreviated).locale(AppLanguage.locale)).replacingOccurrences(of: ".", with: "")).font(.caption)
                        Text(date.formatted(.dateTime.day())).font(.headline.weight(.medium)).monospacedDigit()
                        Circle().fill(marked ? Agent.gantt.tint : .clear).frame(width: 5, height: 5)
                    }
                    .foregroundStyle(isSelected ? Palette.ink : Palette.muted)
                    .frame(maxWidth: .infinity).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(isSelected ? Palette.raised : .clear))
                }
                .buttonStyle(.hapticPlain)
                .accessibilityLabel(Clock.day(date) + (marked ? tr(", tem algo", ", has something") : "")).accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .onChange(of: section) { day = today }
    }

    // MARK: Agenda

    @ViewBuilder private var agenda: some View {
        switch app.agenda.calendarAccess {
        case .fullAccess:
            let events = app.agenda.events(on: day)
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: Calendar.current.isDateInToday(day) ? tr("Hoje", "Today") : Clock.day(day).capitalizedFirst)
                if events.isEmpty { Text(tr("Nenhum compromisso.", "Nothing scheduled.")).font(.subheadline).foregroundStyle(Palette.muted) }
                ForEach(events) { event in
                    let isNext = event.id == app.agenda.events.first { !$0.isAllDay && $0.end > .now }?.id
                    HStack(alignment: .top, spacing: 12) {
                        Text(event.isAllDay ? tr("dia", "day") : Clock.time(event.start)).font(.subheadline).monospacedDigit().foregroundStyle(Palette.muted).lineLimit(1).frame(width: AppLanguage.english ? 72 : 46, alignment: .leading)
                        RoundedRectangle(cornerRadius: 2).fill(isNext ? Palette.accent : Palette.track).frame(width: 3)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(event.title).font(.callout)
                            let detail = [isNext ? Clock.relative(event.start, now: .now) : nil, event.location].compactMap { $0 }.joined(separator: " · ")
                            if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Palette.muted).lineLimit(1) }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(event.isPast(at: .now) ? 0.45 : 1)
                    .accessibilityElement(children: .combine)
                }
            }
            .card()
        case .notDetermined:
            EmptyCard(title: tr("Ligue o Calendário", "Connect Calendar"), text: tr("O Gantt mostra seu dia e cria os eventos que você pedir.", "Gantt shows your day and creates the events you ask for."), action: tr("Liberar Calendário", "Allow Calendar")) { Task { await app.agenda.requestCalendar() } }
        default:
            EmptyCard(title: tr("Sem acesso ao Calendário", "No access to Calendar"), text: tr("Libere em Ajustes do iPhone, HeyChomp, Calendários.", "Allow it in iPhone Settings, HeyChomp, Calendars."), action: tr("Abrir Ajustes", "Open Settings"), perform: openSettings)
        }
        reminders
    }

    @ViewBuilder private var reminders: some View {
        if app.agenda.canUseReminders {
            let list = app.agenda.reminders
            VStack(alignment: .leading, spacing: 6) {
                CardTitle(title: tr("Lembretes", "Reminders"), trailing: list.isEmpty ? nil : "\(list.count)")
                if list.isEmpty { Text(tr("Nada aberto para os próximos 14 dias.", "Nothing open for the next 14 days.")).font(.subheadline).foregroundStyle(Palette.muted) }
                ForEach(list.prefix(12)) { item in
                    Button {
                        Task { do { try await app.agenda.complete(item) } catch { problem = tr("Não consegui marcar “\(item.title)”.", "I couldn't check off “\(item.title)”.") } }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "circle").foregroundStyle(Palette.muted)
                            ValueRow(title: item.title, detail: item.due.map { "\(Clock.day($0)), \(Clock.time($0))" })
                        }
                    }
                    .buttonStyle(.hapticPlain).accessibilityHint(tr("Marca como feito", "Marks it as done"))
                }
            }
            .card()
        } else if app.agenda.reminderAccess == .notDetermined {
            EmptyCard(title: tr("Ligue os Lembretes", "Connect Reminders"), text: tr("Os lembretes que você pedir ficam no app Lembretes da Apple.", "The reminders you ask for live in Apple's Reminders app."), action: tr("Liberar Lembretes", "Allow Reminders")) { Task { await app.agenda.requestReminders() } }
        }
    }

    // MARK: Diário

    private var entries: [JournalEntry] { app.archive.journal.filter { Calendar.current.isDate($0.day, inSameDayAs: day) } }
    private var late: [JournalEntry] {
        app.archive.journal.filter { $0.kind == .task && $0.state == .open && $0.day < Calendar.current.startOfDay(for: .now) }
    }

    @ViewBuilder private var journal: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(title: Calendar.current.isDateInToday(day) ? tr("Hoje", "Today") : Clock.day(day).capitalizedFirst, trailing: openLabel)
            if entries.isEmpty { Text(tr("Página em branco.", "Blank page.")).font(.subheadline).foregroundStyle(Palette.muted) }
            ForEach(entries) { entry in
                HStack(spacing: 12) {
                    Text(entry.state == .done ? "×" : entry.state == .migrated ? ">" : entry.kind.mark).font(.title3.weight(.semibold)).foregroundStyle(entry.state == .open ? Agent.gantt.tint : Palette.muted).frame(width: 20)
                    Text(entry.text).font(.callout).strikethrough(entry.state == .done).foregroundStyle(entry.state == .open ? Palette.ink : Palette.muted)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 3).contentShape(Rectangle())
                .onTapGesture { toggle(entry) }
                .accessibilityElement(children: .combine).accessibilityAddTraits(entry.kind == .task ? .isButton : [])
                .contextMenu { Button(tr("Apagar", "Delete"), systemImage: "trash", role: .destructive) { app.archive.journal.removeAll { $0.id == entry.id } } }
            }
            HStack(spacing: 8) {
                Menu {
                    ForEach(JournalEntry.Kind.allCases, id: \.self) { item in Button("\(item.mark)  \(item.title)") { kind = item } }
                } label: { Text(kind.mark).font(.title3.weight(.semibold)).foregroundStyle(Agent.gantt.tint).frame(width: 36, height: 44) }
                    .accessibilityLabel(tr("Tipo: \(kind.title)", "Type: \(kind.title)"))
                TextField(kind.title, text: $draft).submitLabel(.done).onSubmit(add)
                if !draft.trimmingCharacters(in: .whitespaces).isEmpty { Button(tr("Anotar", "Add"), action: add).foregroundStyle(Palette.accent).padding(.trailing, 12) }
            }
            .background(RoundedRectangle(cornerRadius: Metrics.insetRadius, style: .continuous).fill(Palette.inset))
        }
        .card()
        if !late.isEmpty, Calendar.current.isDateInToday(day) {
            EmptyCard(title: late.count == 1 ? tr("1 tarefa ficou para trás", "1 task was left behind") : tr("\(late.count) tarefas ficaram para trás", "\(late.count) tasks were left behind"), text: late.prefix(3).map(\.text).joined(separator: ", "), action: tr("Trazer para hoje", "Bring to today"), perform: migrate)
        }
        Text(tr("• tarefa   ○ evento   – nota   × feita   > trazida", "• task   ○ event   – note   × done   > moved")).font(.footnote).foregroundStyle(Palette.muted)
    }

    private var openLabel: String? {
        let count = entries.filter { $0.kind == .task && $0.state == .open }.count
        return count == 0 ? nil : count == 1 ? tr("1 aberta", "1 open") : tr("\(count) abertas", "\(count) open")
    }

    private func toggle(_ entry: JournalEntry) {
        guard entry.kind == .task, entry.state != .migrated, let index = app.archive.journal.firstIndex(where: { $0.id == entry.id }) else { return }
        Haptics.tap()
        withAnimation(Motion.feedback) { app.archive.journal[index].state = entry.state == .done ? .open : .done }
    }

    private func add() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        app.archive.journal.append(JournalEntry(kind: kind, text: text, day: Calendar.current.isDateInToday(day) ? .now : day))
        draft = ""
    }

    private func migrate() {
        let moving = late
        for entry in moving {
            if let index = app.archive.journal.firstIndex(where: { $0.id == entry.id }) { app.archive.journal[index].state = .migrated }
            app.archive.journal.append(JournalEntry(kind: .task, text: entry.text, day: .now))
        }
    }
}

@MainActor func openSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
}
