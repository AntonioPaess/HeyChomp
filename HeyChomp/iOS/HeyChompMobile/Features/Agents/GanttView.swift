import SwiftUI

/// Gantt: agenda do Calendário, lembretes e o diário.
struct GanttView: View {
    enum Section: String, CaseIterable { case agenda = "Agenda", journal = "Diário" }

    @Environment(AppModel.self) private var app
    @State private var section = Section.agenda
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var draft = ""
    @State private var kind = JournalEntry.Kind.task
    @State private var problem: String?

    var body: some View {
        ScreenScroll {
            AgentHeader(agent: .gantt)
            Picker("Seção", selection: $section) { ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented).sensoryFeedback(.selection, trigger: section)
            days
            switch section {
            case .agenda: agenda
            case .journal: journal
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(Palette.destructive) }
            AskBar(agent: .gantt)
            Text("E-mail: em breve, pelo Mac.").font(.footnote).foregroundStyle(Palette.muted)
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
                        Text(date.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "pt_BR"))).replacingOccurrences(of: ".", with: "")).font(.caption)
                        Text(date.formatted(.dateTime.day())).font(.headline.weight(.medium)).monospacedDigit()
                        Circle().fill(marked ? Agent.gantt.tint : .clear).frame(width: 5, height: 5)
                    }
                    .foregroundStyle(isSelected ? Palette.ink : Palette.muted)
                    .frame(maxWidth: .infinity).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(isSelected ? Palette.raised : .clear))
                }
                .buttonStyle(.hapticPlain)
                .accessibilityLabel(Clock.day(date) + (marked ? ", tem algo" : "")).accessibilityAddTraits(isSelected ? .isSelected : [])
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
                CardTitle(title: Calendar.current.isDateInToday(day) ? "Hoje" : Clock.day(day).capitalizedFirst)
                if events.isEmpty { Text("Nenhum compromisso.").font(.subheadline).foregroundStyle(Palette.muted) }
                ForEach(events) { event in
                    let isNext = event.id == app.agenda.events.first { !$0.isAllDay && $0.end > .now }?.id
                    HStack(alignment: .top, spacing: 12) {
                        Text(event.isAllDay ? "dia" : Clock.time(event.start)).font(.subheadline).monospacedDigit().foregroundStyle(Palette.muted).frame(width: 46, alignment: .leading)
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
            EmptyCard(title: "Ligue o Calendário", text: "O Gantt mostra seu dia e cria os eventos que você pedir.", action: "Liberar Calendário") { Task { await app.agenda.requestCalendar() } }
        default:
            EmptyCard(title: "Sem acesso ao Calendário", text: "Libere em Ajustes do iPhone, HeyChomp, Calendários.", action: "Abrir Ajustes", perform: openSettings)
        }
        reminders
    }

    @ViewBuilder private var reminders: some View {
        if app.agenda.canUseReminders {
            let list = app.agenda.reminders
            VStack(alignment: .leading, spacing: 6) {
                CardTitle(title: "Lembretes", trailing: list.isEmpty ? nil : "\(list.count)")
                if list.isEmpty { Text("Nada aberto para os próximos 14 dias.").font(.subheadline).foregroundStyle(Palette.muted) }
                ForEach(list.prefix(12)) { item in
                    Button {
                        Task { do { try await app.agenda.complete(item) } catch { problem = "Não consegui marcar “\(item.title)”." } }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "circle").foregroundStyle(Palette.muted)
                            ValueRow(title: item.title, detail: item.due.map { "\(Clock.day($0)), \(Clock.time($0))" })
                        }
                    }
                    .buttonStyle(.hapticPlain).accessibilityHint("Marca como feito")
                }
            }
            .card()
        } else if app.agenda.reminderAccess == .notDetermined {
            EmptyCard(title: "Ligue os Lembretes", text: "Os lembretes que você pedir ficam no app Lembretes da Apple.", action: "Liberar Lembretes") { Task { await app.agenda.requestReminders() } }
        }
    }

    // MARK: Diário

    private var entries: [JournalEntry] { app.archive.journal.filter { Calendar.current.isDate($0.day, inSameDayAs: day) } }
    private var late: [JournalEntry] {
        app.archive.journal.filter { $0.kind == .task && $0.state == .open && $0.day < Calendar.current.startOfDay(for: .now) }
    }

    @ViewBuilder private var journal: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(title: Calendar.current.isDateInToday(day) ? "Hoje" : Clock.day(day).capitalizedFirst, trailing: openLabel)
            if entries.isEmpty { Text("Página em branco.").font(.subheadline).foregroundStyle(Palette.muted) }
            ForEach(entries) { entry in
                HStack(spacing: 12) {
                    Text(entry.state == .done ? "×" : entry.state == .migrated ? ">" : entry.kind.mark).font(.title3.weight(.semibold)).foregroundStyle(entry.state == .open ? Agent.gantt.tint : Palette.muted).frame(width: 20)
                    Text(entry.text).font(.callout).strikethrough(entry.state == .done).foregroundStyle(entry.state == .open ? Palette.ink : Palette.muted)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 3).contentShape(Rectangle())
                .onTapGesture { toggle(entry) }
                .accessibilityElement(children: .combine).accessibilityAddTraits(entry.kind == .task ? .isButton : [])
                .contextMenu { Button("Apagar", systemImage: "trash", role: .destructive) { app.archive.journal.removeAll { $0.id == entry.id } } }
            }
            HStack(spacing: 8) {
                Menu {
                    ForEach(JournalEntry.Kind.allCases, id: \.self) { item in Button("\(item.mark)  \(item.title)") { kind = item } }
                } label: { Text(kind.mark).font(.title3.weight(.semibold)).foregroundStyle(Agent.gantt.tint).frame(width: 36, height: 44) }
                    .accessibilityLabel("Tipo: \(kind.title)")
                TextField(kind.title, text: $draft).submitLabel(.done).onSubmit(add)
                if !draft.trimmingCharacters(in: .whitespaces).isEmpty { Button("Anotar", action: add).foregroundStyle(Palette.accent).padding(.trailing, 12) }
            }
            .background(RoundedRectangle(cornerRadius: Metrics.insetRadius, style: .continuous).fill(Palette.inset))
        }
        .card()
        if !late.isEmpty, Calendar.current.isDateInToday(day) {
            EmptyCard(title: late.count == 1 ? "1 tarefa ficou para trás" : "\(late.count) tarefas ficaram para trás", text: late.prefix(3).map(\.text).joined(separator: ", "), action: "Trazer para hoje", perform: migrate)
        }
        Text("• tarefa   ○ evento   – nota   × feita   > trazida").font(.footnote).foregroundStyle(Palette.muted)
    }

    private var openLabel: String? {
        let count = entries.filter { $0.kind == .task && $0.state == .open }.count
        return count == 0 ? nil : count == 1 ? "1 aberta" : "\(count) abertas"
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
