import SwiftUI
import AVFoundation

struct CompanionWorkspaceHome: View {
    @ObservedObject var room: AgentRoomViewModel
    @ObservedObject var chat: LocalChatViewModel
    @ObservedObject var coordinator: SpatialAssistantCoordinator
    let language: String
    let animates: Bool
    let openChat: () -> Void
    let speak: () -> Void
    let settings: () -> Void
    var openCalendar: () -> Void = {}
    var openUsage: () -> Void = {}
    @State private var hoveredConversation: String?
    @EnvironmentObject private var notch: NotchWidgetViewModel
    @EnvironmentObject private var assistant: AssistantViewModel
    @AppStorage("companion.userName") private var userName = ""
    @State private var tutorial = false
    @State private var workflow = false
    private var en: Bool { language.hasPrefix("en") }
    private var conversations: [LocalChatConversation] {
        Array(chat.matchingConversations("", archived: false).sorted { $0.updatedAt > $1.updatedAt }.prefix(8))
    }
    private var locale: Locale { Locale(identifier: language) }

    @EnvironmentObject private var codex: CodexUsageViewModel
    @State private var prepared = false

    /// Hoje (01/12, reference "Pinea" Season Overview): a thin title, the day's summary as a
    /// 2×2 glass panel of numbers, the work in progress and the latest messages. Only real data;
    /// an empty source shows "—" inside the same structure. A tile goes straight to its page.
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text(en ? "Today" : "Hoje").font(.system(size: 44, weight: .thin)).foregroundStyle(CompanionStyle.ink)
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale)))
                    .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
            }.cascade(0)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    summaryPanel.frame(minWidth: 560, maxWidth: .infinity)
                    VStack(spacing: 16) { runningTask.map { inProgress($0).cascade(5) }; recentMessages.cascade(6) }.frame(width: 360)
                }
                VStack(spacing: 16) { summaryPanel; runningTask.map { inProgress($0).cascade(5) }; recentMessages.cascade(6) }
            }
        }
        .task { await chat.prepare(); withAnimation(.smooth) { prepared = true } }
        .sheet(isPresented: $workflow) { CompanionWorkflowComposer(runner: coordinator.workflows, language: language) }
        .sheet(isPresented: $tutorial) { CompanionVoiceTutorial(language: language) }
    }

    // MARK: Day summary (2×2)

    private var summaryPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(en ? "Day summary" : "Resumo do dia").font(.system(size: 22, weight: .light)).foregroundStyle(CompanionStyle.ink)
                Spacer()
                GlassIconButton(symbol: "arrow.up.right", label: en ? "Open conversations" : "Abrir conversas", action: openChat)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                ForEach(Array(["messages", "agents", "next", "quota"].enumerated()), id: \.element) { index, id in
                    // O toque leva direto à página: ampliar só repetia o mesmo número maior.
                    Button { go(id) } label: { tile(id).frame(height: 214) }
                        .buttonStyle(PressScale()).focusEffectDisabled()
                        .cascade(index + 1)
                }
            }
        }
        .padding(20)
        .glassPanel(radius: 28, live: true)
    }

    @ViewBuilder private func tile(_ id: String) -> some View {
        switch id {
        case "messages":
            let hours = messagesByHour
            let total = hours.reduce(0) { $0 + $1.count }
            KPITile(label: en ? "Messages today" : "Mensagens hoje", symbol: "bubble.left", value: Double(total),
                    chip: total > 0 ? (en ? "Active" : "Ativo") : (en ? "Quiet" : "Calmo"), chipOn: total > 0, loading: !prepared && chat.conversations.isEmpty) {
                AreaSpark(values: hours.map { Double($0.count) }, height: 70)
            }
        case "agents":
            let counts = agentLoad
            let working = LocalChatPersona.allCases.filter(isWorking).count
            KPITile(label: en ? "Agents working" : "Agentes trabalhando", symbol: "person.2", value: Double(working),
                    chip: working > 0 ? (en ? "Now" : "Agora") : (en ? "Free" : "Livres"), chipOn: working > 0, loading: !prepared && chat.conversations.isEmpty) {
                Lollipops(values: counts.map { Double($0.1) }, faces: counts.map(\.0), highlight: counts.firstIndex { isWorking($0.0) },
                          height: 76)
            }
        case "next":
            let next = notch.calendar.nextEvent
            let minutes = next.map { Int($0.startDate.timeIntervalSinceNow / 60) }
            let today = next.map { Calendar.current.isDateInToday($0.startDate) } ?? false
            let later = notch.calendar.nearby.first { $0.startDate > Calendar.current.startOfDay(for: .now).addingTimeInterval(86_400) }
            KPITile(label: en ? "Next event" : "Próximo evento", symbol: "calendar", value: nil,
                    text: today ? next.map { $0.startDate.formatted(.dateTime.hour().minute().locale(locale)) } : nil,
                    chip: minutes.map { $0 <= 0 ? (en ? "Now" : "Agora") : $0 < 60 ? (en ? "in \($0) min" : "em \($0) min") : (en ? "in \($0 / 60)h\(String(format: "%02d", $0 % 60))" : "em \($0 / 60)h\(String(format: "%02d", $0 % 60))") },
                    chipOn: next != nil, emptyText: en ? "Nothing today" : "Sem eventos hoje") {
                if today {
                    DayDots(events: todayEvents, height: 60)
                    if let title = next?.title { Text(title).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1) }
                } else if let later {
                    // Empty today: say when the next day with something is.
                    HStack(spacing: 10) {
                        VStack(spacing: 0) {
                            Text(later.startDate.formatted(.dateTime.weekday(.abbreviated).locale(locale)).uppercased()).font(.system(size: 9, weight: .medium)).tracking(1).foregroundStyle(CompanionStyle.accent)
                            Text(later.startDate.formatted(.dateTime.day().locale(locale))).font(.system(size: 20, weight: .light))
                        }.frame(width: 44, height: 46).background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(later.title).font(.system(size: 13)).lineLimit(1)
                            Text(later.startDate.formatted(.dateTime.hour().minute().locale(locale))).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
                        }
                    }
                } else {
                    Label(en ? "Your calendar is free" : "Agenda livre nos próximos dias", systemImage: "sun.max").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                }
            }
        default:
            let weekly = codex.bucket?.secondary?.usedPercent ?? codex.bucket?.primary?.usedPercent
            KPITile(label: en ? "AI quota" : "Cota de IA", symbol: "gauge.with.dots.needle.33percent", value: nil, text: "", loading: codex.isRefreshing && codex.bucket == nil) {
                HStack { Spacer(); ArcGauge(fraction: weekly.map { $0 / 100 }, caption: en ? "WEEKLY QUOTA" : "COTA SEMANAL", size: 130,
                                            emptyText: en ? "Connect Codex\nin AI usage" : "Conecte o Codex\nem Uso de IA"); Spacer() }
            }
        }
    }

    private func go(_ id: String) {
        switch id {
        case "next": openCalendar()
        case "quota": openUsage()
        default: openChat()
        }
    }

    // MARK: Work in progress (reference "Work order")

    /// Só trabalho acontecendo agora. O que ficou pausado se retoma no quadro do Chomp.
    private var runningTask: CompanionTaskRecord? { coordinator.taskJournal.tasks.first { $0.state == .running } }
    private func inProgress(_ task: CompanionTaskRecord) -> some View {
        let steps = task.workflow
        let done = steps?.filter { $0.result != nil }.count ?? 0
        let total = max(steps?.count ?? 1, 1)
        let owner = steps?.first { $0.result == nil }?.persona ?? .sig
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(task.stateTitle(english: en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                    Text(task.request).font(.system(size: 18, weight: .light)).foregroundStyle(CompanionStyle.ink).lineLimit(2)
                }
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    AgentRingAvatar(persona: owner, size: 30)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(owner.title).font(.system(size: 12, weight: .medium))
                        Text(CompanionTeamCopy.short(owner, en: en)).font(.system(size: 10)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                    }
                }
            }
            HStack {
                Text(en ? "Steps \(done)/\(total)" : "Passos \(done)/\(total)").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                Spacer()
                Text("\(Int(Double(done) / Double(total) * 100))%").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).monospacedDigit()
            }
            SegmentedProgress(total: total, done: done)
        }
        .padding(18)
        .glassPanel(radius: 24)
    }

    // MARK: Recent messages

    private var recentMessages: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(en ? "Recent messages" : "Mensagens recentes").font(.system(size: 20, weight: .light))
                Spacer()
                Button(en ? "View all" : "Ver todas", action: openChat).buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                    .padding(.vertical, 8).padding(.horizontal, 6).contentShape(Rectangle()).help(en ? "Conversations  ⌘2" : "Conversas  ⌘2")
            }
            let recent = Array(conversations.prefix(3))
            if !prepared && recent.isEmpty {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 12) { Circle().fill(Color.white.opacity(0.07)).frame(width: 38, height: 38); SkeletonLines(lines: 2, height: 8) }
                }
            } else if recent.isEmpty {
                Text(en ? "No messages yet. Ask Chomp anything below." : "Nenhuma mensagem ainda. Peça qualquer coisa ao Chomp aqui embaixo.")
                    .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
            }
            ForEach(recent) { conversation in
                Button { chat.select(conversation.id); room.page = .chat; openChat() } label: {
                    HStack(spacing: 12) {
                        AgentRingAvatar(persona: conversation.persona, size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(conversation.persona.title).font(.system(size: 14, weight: .medium)).foregroundStyle(CompanionStyle.ink)
                            Text(conversation.messages.last(where: { $0.role == .assistant })?.text ?? conversation.title)
                                .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        Text(Date.now.timeIntervalSince(conversation.updatedAt) < 60 ? (en ? "now" : "agora") : conversation.updatedAt.formatted(.relative(presentation: .numeric, unitsStyle: .narrow).locale(locale)))
                            .font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
                    }.contentShape(Rectangle())
                }.buttonStyle(PressScale()).focusEffectDisabled()
            }
        }
        .padding(18)
        .glassPanel(radius: 24)
    }

    // MARK: Data

    private var messagesByHour: [(hour: Int, count: Int)] {
        let calendar = Calendar.current, start = calendar.startOfDay(for: .now)
        var counts = Array(repeating: 0, count: 24)
        for conversation in chat.conversations { for message in conversation.messages where message.date >= start { counts[calendar.component(.hour, from: message.date)] += 1 } }
        let now = calendar.component(.hour, from: .now)
        return (0...max(now, 8)).map { ($0, counts[$0]) }
    }
    private var agentLoad: [(LocalChatPersona, Int)] {
        let since = Date.now.addingTimeInterval(-7 * 86_400)
        return [LocalChatPersona.sig, .rita, .ada, .gantt, .elinor, .toni].map { person in
            (person, chat.conversations.filter { $0.persona == person }.reduce(0) { $0 + $1.messages.filter { $0.date >= since }.count })
        }
    }
    private var todayEvents: [Date] {
        notch.calendar.nearby.map(\.startDate).filter { Calendar.current.isDateInToday($0) }
    }

    @ViewBuilder private var mainColumn: some View {
        RitaNudgeRow(nudges: notch.ritaNudges)
        chompSuggestion
        conversationList
        if !coordinator.artifacts.items.isEmpty {
            CompanionArtifactShelf(library: coordinator.artifacts, language: language, openSource: { item in
                if chat.revealSource(of: item) { room.page = .chat; openChat(); return true }
                return false
            })
        }
        if coordinator.screenAccessIssue == .permission { ScreenPermissionHelp(language: language).companionCard() }
    }

    @ViewBuilder private var sideColumn: some View {
        HomeTodayCard(calendar: notch.calendar, en: en, locale: locale, animates: animates, openCalendar: openCalendar)
        teamWorking
        RunningNowSection(hidesWhenEmpty: true, perches: true)
        if !coordinator.taskJournal.tasks.isEmpty || coordinator.taskJournal.storageIssue != nil {
            CompanionTaskShelf(journal: coordinator.taskJournal, language: language,
                resume: { coordinator.resumeTask($0) }, pause: { coordinator.pauseTask($0) })
        }
        if ParkedFeatures.visible || !coordinator.routines.items.isEmpty { CompanionRoutineShelf(routines: coordinator.routines, language: language) }
    }

    /// "Equipe trabalhando": small tiles, each with its owner peeking, like the iPhone app.
    private var teamWorking: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(en ? "Team at work" : "Equipe trabalhando").font(WorkspaceTypography.caption.weight(.semibold)).foregroundStyle(CompanionStyle.muted)
            HStack(alignment: .top, spacing: 10) {
                Button { notch.showTimer() } label: {
                    tile(label: en ? "Focus" : "Foco",
                         value: assistant.hasActiveSession ? assistant.pomodoroTimeLabel : "—",
                         detail: assistant.hasActiveSession ? (en ? "Rita is holding it" : "A Rita está segurando") : (en ? "Ready to focus" : "Pronta para focar"))
                }.buttonStyle(.plain).perched(.rita, size: 30).padding(.top, 26)
                Button(action: openCalendar) {
                    tile(label: en ? "Next" : "Próximo",
                         value: notch.calendar.nextEvent.map { $0.startDate.formatted(.dateTime.hour().minute().locale(locale)) } ?? "—",
                         detail: notch.calendar.nextEvent?.title ?? (en ? "No meetings" : "Sem reuniões"))
                }.buttonStyle(.plain).perched(.gantt, size: 30).padding(.top, 26)
            }
        }
    }

    private func tile(label: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10, weight: .semibold)).foregroundStyle(CompanionStyle.muted)
            Text(verbatim: value).font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
            Text(verbatim: detail).font(.system(size: 10)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
        }.heyCard(padding: 12, radius: 14)
    }

    private var subtitle: String {
        let day = Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale))
        let count = conversations.count
        let noun = en ? (count == 1 ? "conversation" : "conversations") : (count == 1 ? "conversa" : "conversas")
        return "\(day) · \(count) \(noun)"
    }

    private var conversationList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(en ? "Conversations" : "Conversas").font(WorkspaceTypography.caption.weight(.semibold))
                    .foregroundStyle(CompanionStyle.muted)
                Spacer()
                Button(en ? "See all" : "Ver todas", action: openChat).buttonStyle(.plain)
                    .font(WorkspaceTypography.caption.weight(.semibold)).foregroundStyle(CompanionStyle.accent)
            }
            VStack(alignment: .leading, spacing: 4) {
            if conversations.isEmpty {
                Text(en ? "Nothing here yet. Talk to Chomp and your day will show up here." : "Nada por aqui ainda. Converse com o Chomp e seus dias aparecem aqui.")
                    .font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted).padding(.vertical, 8)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(conversations) { conversation in
                        conversationRow(conversation)
                        if conversation.id != conversations.last?.id { Divider().padding(.leading, 55) }
                    }
                }
            }
            }.heyCard(padding: 8)
        }
    }

    private func conversationRow(_ conversation: LocalChatConversation) -> some View {
        let person = conversation.persona
        return Button {
            chat.select(conversation.id); room.page = .chat; openChat()
        } label: {
            HStack(alignment: .center, spacing: 12) {
                // Specialists carry a 3 x 16 pt marker in their own color; Chomp, the default voice, has none.
                Capsule().fill(person == .sig ? Color.clear : CompanionStyle.wash(person)).frame(width: 3, height: 16)
                    .accessibilityHidden(true)
                AvatarView(persona: person, size: 28, speaking: isWorking(person), animates: false)
                    .padding(-6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(conversation.shownTitle(en)).font(WorkspaceTypography.body.weight(.medium)).lineLimit(1)
                    Text(AdaThoughtDisclosure.parse(conversation.messages.last?.text ?? (en ? "Start a conversation" : "Comece uma conversa")).visibleReply)
                        .font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if conversation.pinned == true {
                    Image(systemName: "pin.fill").font(.caption2).foregroundStyle(CompanionStyle.muted)
                        .accessibilityLabel(en ? "Pinned" : "Fixada")
                }
                Text(conversation.updatedAt.formatted(.dateTime.hour().minute().locale(locale)))
                    .font(WorkspaceTypography.caption.monospacedDigit()).foregroundStyle(CompanionStyle.muted)
            }
            .padding(.vertical, 10).padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(hoveredConversation == conversation.id ? CompanionStyle.edge.opacity(0.05) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoveredConversation = $0 ? conversation.id : nil }
        .contextMenu {
            Button(conversation.pinned == true ? (en ? "Unpin" : "Desafixar") : (en ? "Pin" : "Fixar")) {
                Task { await chat.setPinned(conversation.id, conversation.pinned != true) }
            }
            Button(en ? "Archive" : "Arquivar") {
                Task { await chat.setArchived(conversation.id, true) }
            }.disabled(chat.generatingID == conversation.id)
        }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            if ParkedFeatures.visible { Button(en ? "Work in stages" : "Trabalho em etapas") { workflow = true } }
            Button(en ? "Learn the gestures" : "Aprender os gestos") { tutorial = true }
            Spacer()
            Button(en ? "Inputs and permissions" : "Ativação e permissões", action: settings)
        }.buttonStyle(.borderless).font(WorkspaceTypography.caption)
    }

    private var greeting: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(subtitle).font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted)
            Text(verbatim: greetingLine).font(.system(size: 28, weight: .light))
        }
    }

    private var greetingLine: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let part = hour < 12 ? (en ? "Good morning" : "Bom dia") : hour < 18 ? (en ? "Good afternoon" : "Boa tarde") : (en ? "Good evening" : "Boa noite")
        let name = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? part : "\(part), \(name)"
    }

    /// The team as avatars with a ring in their color and a live status dot.
    private var teamRow: some View {
        HStack(spacing: 12) {
            ForEach([LocalChatPersona.sig, .rita, .ada, .gantt, .elinor, .toni], id: \.self) { person in
                Button { open(person) } label: {
                    VStack(spacing: 5) {
                        AgentRingAvatar(persona: person, size: 44, working: person == .sig || isWorking(person) || (person == .rita && assistant.hasActiveSession))
                        Text(person.title).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusEffectDisabled()
                .help(CompanionTeamCopy.long(person, en: en))
                .accessibilityLabel(en ? "Chat with \(person.title)" : "Conversar com \(person.title)")
            }
        }
    }

    /// Chomp's suggestion for right now, built only from what the app knows.
    private var chompSuggestion: some View {
        let next = notch.calendar.nextEvent.flatMap { Calendar.current.isDateInToday($0.startDate) && $0.startDate > Date() ? $0 : nil }
        let line: String
        if assistant.hasActiveSession {
            line = en ? "Rita is holding your focus: \(assistant.pomodoroTimeLabel) left. I'll keep the rest quiet." : "A Rita está segurando o seu foco: faltam \(assistant.pomodoroTimeLabel). Eu deixo o resto quieto."
        } else if let next {
            let time = next.startDate.formatted(.dateTime.hour().minute().locale(locale))
            line = en ? "Your next event is \(next.title) at \(time). Want Rita to hold your focus until then?" : "Seu próximo compromisso é \(next.title), às \(time). Quer que a Rita segure o foco até lá?"
        } else {
            line = en ? "What shall we get done today? Type or talk, and I'll bring in the right teammate." : "O que vamos resolver hoje? Escreva ou fale, e eu chamo a pessoa certa da equipe."
        }
        return VStack(alignment: .leading, spacing: 10) {
            Text(en ? "Chomp · now" : "Chomp · agora").font(.system(size: 10, weight: .semibold)).foregroundStyle(CompanionStyle.muted)
            Text(verbatim: line).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if !assistant.hasActiveSession && next != nil {
                    Button { assistant.startFocusSession() } label: { Text(en ? "Start focus" : "Iniciar foco").modifier(ChompPill(primary: true)) }
                    Button { open(.sig) } label: { Text(en ? "Not now" : "Agora não").modifier(ChompPill()) }
                } else {
                    Button { open(.sig) } label: { Text(en ? "Chat" : "Conversar").modifier(ChompPill(primary: true)) }
                    Button(action: speak) { Text(en ? "Talk" : "Falar").modifier(ChompPill()) }
                }
            }.buttonStyle(.plain).focusEffectDisabled()
        }
        .heyCard()
        .perched(.sig, animates: animates, size: 40)
        .padding(.top, 34)
    }

    private func open(_ person: LocalChatPersona) {
        Task { if await chat.openPersona(person) != nil { room.page = .chat; openChat() } }
    }
    private func isWorking(_ person: LocalChatPersona) -> Bool {
        if chat.generatingID.flatMap({ id in chat.conversations.first { $0.id == id }?.persona }) == person { return true }
        if chat.generatingID != nil, chat.gesture == .teammate(person) { return true }
        return coordinator.taskJournal.tasks.contains { task in
            task.state == .running && task.workflow?.first(where: { $0.result == nil }).map { $0.kind == .research ? person == .sig : $0.persona == person } == true
        }
    }
}

/// The team, large: the characters are the app's identity, so they get room.
/// Tiles animate on hover or keyboard focus; working agents show a dot in their color.
struct CompanionTeamStrip: View {
    let language: String
    let animates: Bool
    var isWorking: (LocalChatPersona) -> Bool = { _ in false }
    var open: (LocalChatPersona) -> Void = { _ in }
    @State private var hovered: LocalChatPersona?
    @FocusState private var focused: LocalChatPersona?
    private var en: Bool { language.hasPrefix("en") }
    private let team: [LocalChatPersona] = [.sig, .rita, .ada, .gantt, .elinor, .toni]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(en ? "Your team" : "Sua equipe").font(WorkspaceTypography.caption.weight(.semibold))
                .foregroundStyle(CompanionStyle.muted)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { ForEach(team, id: \.self) { tile($0).frame(minWidth: 100) } }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(team, id: \.self) { tile($0) }
                }
            }
        }
    }

    private func tile(_ person: LocalChatPersona) -> some View {
        let active = hovered == person || focused == person
        return Button { open(person) } label: {
            VStack(spacing: 6) {
                CompanionCharacter(size: 64, avatar: person.avatar, animates: animates && active,
                    voicePhase: isWorking(person) ? .working : .inactive)
                    .frame(height: 72).accessibilityHidden(true)
                Text(person.title).font(WorkspaceTypography.body.weight(.semibold))
                HStack(spacing: 4) {
                    if isWorking(person) { Circle().fill(CompanionStyle.wash(person)).frame(width: 6, height: 6) }
                    Text(isWorking(person) ? (en ? "Working…" : "Trabalhando…") : CompanionTeamCopy.short(person, en: en))
                        .font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 14).padding(.horizontal, 6)
            .background(CompanionStyle.edge.opacity(active ? 0.07 : 0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.07), lineWidth: 0.5) }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .scaleEffect(active && animates ? 1.02 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.2), value: active)
        }
        .buttonStyle(.plain)
        .focused($focused, equals: person)
        .onHover { hovered = $0 ? person : nil }
        .help(CompanionTeamCopy.long(person, en: en))
        .accessibilityLabel(en ? "Chat with \(person.title), \(CompanionTeamCopy.short(person, en: en))" : "Conversar com \(person.title), \(CompanionTeamCopy.short(person, en: en))")
    }
}

enum CompanionTeamCopy {
    static func short(_ person: LocalChatPersona, en: Bool) -> String {
        switch person {
        case .sig: en ? "Your coordinator" : "Seu coordenador"
        case .rita: en ? "Focus and health" : "Foco e saúde"
        case .ada: en ? "Code" : "Código"
        case .gantt: en ? "Calendar, journal and files" : "Agenda, diário e arquivos"
        case .elinor: en ? "Finances" : "Finanças"
        case .toni: en ? "Personal assistant" : "Assistente pessoal"
        }
    }
    static func long(_ person: LocalChatPersona, en: Bool) -> String {
        switch person {
        case .sig: en ? "Starts the conversation and brings in the others." : "Começa a conversa e chama os outros."
        case .rita: en ? "Looks after your focus and your body: time sitting, movement and breaks." : "Cuida do seu foco e do seu corpo: tempo sentado, movimento e pausas."
        case .ada: en ? "Reviews, explains and writes code with you." : "Revisa, explica e escreve código com você."
        case .gantt: en ? "Your calendar, how the day went and your files." : "Sua agenda, como foi o dia e os seus arquivos."
        case .elinor: en ? "Keeps an eye on your spending, so your money is organized." : "De olho nos seus gastos, para o seu dinheiro ficar organizado."
        case .toni: en ? "Finds places, writes messages and gets calls ready. You always confirm." : "Acha lugares, escreve mensagens e prepara ligações. Você sempre confirma."
        }
    }
}

/// Equipe as a character select screen: hover or arrow keys pick a member, who steps onto
/// the stage, introduces themself line by line and lists what they can do.
struct CompanionTeamPage: View {
    let language: String
    let animates: Bool
    var isWorking: (LocalChatPersona) -> Bool = { _ in false }
    var open: (LocalChatPersona) -> Void = { _ in }
    var showsChat = true
    @State private var selected: LocalChatPersona = .sig
    @State private var typed = 0
    @State private var revealTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var en: Bool { language.hasPrefix("en") }
    private let team: [LocalChatPersona] = [.sig, .rita, .ada, .gantt, .elinor, .toni]
    private var profile: CompanionTeamProfile { CompanionTeamProfile.of(selected, en: en) }
    private var moving: Bool { animates && !reduceMotion }

    var body: some View {
        // The iPhone's team grid and agent screen, side by side.
        HStack(alignment: .top, spacing: 20) {
            grid.frame(width: 420)
            agentScreen
        }
        .onAppear { reveal() }
        .onChange(of: selected) { _, _ in reveal() }
        .focusable()
        .focusEffectDisabled()
        .onMoveCommand { direction in
            guard let index = team.firstIndex(of: selected) else { return }
            switch direction {
            case .left: selected = team[(index + team.count - 1) % team.count]
            case .right: selected = team[(index + 1) % team.count]
            case .up: selected = team[(index + team.count - 3) % team.count]
            case .down: selected = team[(index + 3) % team.count]
            default: break
            }
        }
        .onKeyPress(.return) { open(selected); return .handled }
    }

    private func status(_ person: LocalChatPersona) -> (text: String, on: Bool) {
        if isWorking(person) && person != .sig { return (en ? "Working" : "Trabalhando", true) }
        if person == .sig { return (en ? "Active" : "Ativo", true) }
        return (en ? "Free" : "Livre", false)
    }

    private var grid: some View {
        VStack(alignment: .leading, spacing: 10) {
            let busy = team.filter { $0 != .sig && isWorking($0) }.count + 1
            Text(en ? "\(busy) working now" : "\(busy) trabalhando agora").font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(team, id: \.self) { card($0) }
            }
        }
    }

    private func card(_ person: LocalChatPersona) -> some View {
        let isOn = person == selected, tint = CompanionStyle.wash(person), state = status(person)
        return Button { if isOn && showsChat { open(person) } else { selected = person } } label: {
            VStack(spacing: 6) {
                AgentDisc(persona: person, size: 62)
                    .overlay(alignment: .topLeading) { if state.on && person != .sig { TypingDot() } }
                Text(person.title).font(.system(size: 13, weight: .semibold))
                Text(CompanionTeamCopy.short(person, en: en)).font(.system(size: 10)).foregroundStyle(CompanionStyle.muted)
                    .lineLimit(2).multilineTextAlignment(.center).frame(minHeight: 26, alignment: .top)
                StatusPill(text: LocalizedStringKey(state.text), on: state.on)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 12).padding(.horizontal, 6)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(isOn ? 0.05 : 0))
                    .background(HeyCardSurface(radius: 16))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isOn ? Color.white.opacity(0.35) : .clear, lineWidth: 1.5)
            }
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .scaleEffect(isOn && moving ? 1.02 : 1)
            .animation(moving ? .spring(duration: 0.25, bounce: 0.25) : nil, value: isOn)
        }
        .buttonStyle(.plain).focusEffectDisabled()
        .accessibilityLabel("\(person.title), \(CompanionTeamCopy.short(person, en: en)), \(state.text)")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    /// The agent screen: a soft wash of their color, the character, who they are and what they can do.
    private var agentScreen: some View {
        let tint = CompanionStyle.wash(selected), state = status(selected)
        return VStack(spacing: 16) {
            VStack(spacing: 10) {
                ZStack {
                    Circle().fill(RadialGradient(colors: [Color.white.opacity(0.12), Color.white.opacity(0.03), .clear], center: UnitPoint(x: 0.5, y: 0.6), startRadius: 0, endRadius: 70))
                        .overlay { Circle().strokeBorder(tint.opacity(0.4), lineWidth: 1) }
                        .frame(width: 118, height: 118)
                    ForEach([selected], id: \.self) { person in
                        CompanionCharacter(size: 100, avatar: person.avatar, animates: moving)
                            .offset(y: 6)
                            .transition(.asymmetric(insertion: .scale(scale: 0.85).combined(with: .opacity), removal: .opacity))
                    }
                }
                .frame(width: 118, height: 118).clipShape(Circle())
                .overlay(alignment: .topLeading) { if state.on { TypingDot().offset(x: 4, y: 4) } }
                .animation(moving ? .spring(duration: 0.4, bounce: 0.3) : nil, value: selected)
                Text(selected.title).font(.system(size: 26, weight: .light))
                Text(String(profile.intro.prefix(typed)))
                    .font(.system(size: 14)).foregroundStyle(CompanionStyle.muted).multilineTextAlignment(.center)
                    .frame(maxWidth: 420, minHeight: 40, alignment: .top)
                    .accessibilityLabel(profile.intro)
                HStack(spacing: 6) {
                    StatusPill(text: LocalizedStringKey(state.text), on: state.on)
                    Text(CompanionTeamCopy.short(selected, en: en)).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
                }
                if showsChat {
                    Button { open(selected) } label: {
                        Text(en ? "Chat with \(selected.title)" : "Conversar com \(selected.title)")
                            .font(.system(size: 12, weight: .semibold)).padding(.horizontal, 16).frame(height: 30)
                            .background(CompanionStyle.edge.opacity(0.08), in: SoftRect()).contentShape(SoftRect())
                    }.buttonStyle(.plain).focusEffectDisabled().padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity).padding(.top, 22).padding(.bottom, 18).padding(.horizontal, 16)
            .background {
                HeyCardSurface(radius: 20)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(en ? "What \(selected.title) does" : "O que \(selected == .rita || selected == .ada || selected == .elinor ? "a" : "o") \(selected.title) faz")
                    .font(WorkspaceTypography.caption.weight(.semibold)).foregroundStyle(CompanionStyle.muted)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(profile.abilities.enumerated()), id: \.offset) { index, ability in
                        HStack(spacing: 12) {
                            Image(systemName: ability.symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(CompanionStyle.ink)
                                .frame(width: 30, height: 30).background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            Text(ability.text).font(.system(size: 13))
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 8)
                        .opacity(typed >= profile.intro.count || reduceMotion ? 1 : 0)
                        .offset(x: typed >= profile.intro.count || !moving ? 0 : -6)
                        .animation(moving ? .spring(duration: 0.35, bounce: 0).delay(Double(index) * 0.06) : nil, value: typed >= profile.intro.count)
                        if index < profile.abilities.count - 1 { Divider().padding(.leading, 42) }
                    }
                }.heyCard(padding: 12)
                Text(profile.notices).font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func reveal() {
        revealTask?.cancel()
        let total = profile.intro.count
        guard moving else { typed = total; return }
        typed = 0
        revealTask = Task { @MainActor in
            while typed < total, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                typed = min(total, typed + 2)
            }
        }
    }
}

struct CompanionTeamProfile {
    struct Ability { let symbol: String; let text: String }
    let intro: String
    let abilities: [Ability]
    let notices: String

    static func of(_ person: LocalChatPersona, en: Bool) -> CompanionTeamProfile {
        switch person {
        case .sig:
            return .init(intro: en ? "I'm Chomp. Tell me what you need and I'll bring in the right teammate." : "Eu sou o Chomp. Diga o que precisa e eu chamo a pessoa certa da equipe.",
                abilities: [.init(symbol: "bubble.left.and.bubble.right", text: en ? "Talks by voice or text" : "Conversa por voz ou texto"),
                            .init(symbol: "person.2.wave.2", text: en ? "Hands work to specialists" : "Passa o trabalho aos especialistas"),
                            .init(symbol: "text.viewfinder", text: en ? "Reads your screen when you ask" : "Lê a tela quando você pede")],
                notices: en ? "Notices: what you ask and what is running." : "Nota: o que você pede e o que está em andamento.")
        case .rita:
            return .init(intro: en ? "I'm Rita. I look after your focus and your health, and remind you to move." : "Eu sou a Rita. Cuido do seu foco e da sua saúde, e lembro você de se mexer.",
                abilities: [.init(symbol: "leaf", text: en ? "Focus sessions and breaks" : "Sessões de foco e pausas"),
                            .init(symbol: "figure.stand", text: en ? "Notices when you sit too long" : "Percebe quando você fica muito tempo sentado"),
                            .init(symbol: "heart", text: en ? "Apple Health: steps and exercise (coming)" : "Apple Saúde: passos e exercícios (em breve)")],
                notices: en ? "Today: continuous use on this Mac. Apple Health only when you connect it." : "Hoje: uso contínuo neste Mac. Apple Saúde só quando você conectar.")
        case .ada:
            return .init(intro: en ? "I'm Ada. Show me code and I'll explain, review or write it with you." : "Eu sou a Ada. Me mostre o código e eu explico, reviso ou escrevo com você.",
                abilities: [.init(symbol: "chevron.left.forwardslash.chevron.right", text: en ? "Explains and reviews code" : "Explica e revisa código"),
                            .init(symbol: "arrow.triangle.branch", text: en ? "Reads your GitHub repositories" : "Lê seus repositórios do GitHub"),
                            .init(symbol: "magnifyingglass", text: en ? "Researches in the background" : "Pesquisa em segundo plano")],
                notices: en ? "Notices: repositories you allow her to read." : "Nota: os repositórios que você permitir.")
        case .gantt:
            return .init(intro: en ? "I'm Gantt. I keep your calendar and write down how your day went." : "Eu sou o Gantt. Cuido da sua agenda e anoto como foi o seu dia.",
                abilities: [.init(symbol: "calendar.badge.plus", text: en ? "Checks and adds to your calendar" : "Confere e cria eventos na agenda"),
                            .init(symbol: "list.bullet.clipboard", text: en ? "Daily journal, bullet style" : "Diário do dia, estilo bullet journal"),
                            .init(symbol: "tray", text: en ? "Files and copies" : "Arquivos e cópias"),
                            .init(symbol: "envelope", text: en ? "Emails (coming)" : "E-mails (em breve)")],
                notices: en ? "Notices: calendars you share with HeyChomp." : "Nota: as agendas que você compartilhar.")
        case .elinor:
            return .init(intro: en ? "I'm Elinor. I keep your money organized, around the clock." : "Eu sou a Elinor. Deixo o seu dinheiro organizado, o dia todo.",
                abilities: [.init(symbol: "tray.and.arrow.down", text: en ? "Reads the statements you export" : "Lê os extratos que você exporta"),
                            .init(symbol: "chart.pie", text: en ? "Where your money goes" : "Para onde vai o seu dinheiro"),
                            .init(symbol: "sparkles", text: en ? "AI costs recorded in the app" : "Custos de IA registrados no app")],
                notices: en ? "Notices: statements and bills you add. Never pays or invents a balance." : "Nota: extratos e contas que você cadastrar. Nunca paga nem inventa saldo.")
        case .toni:
            return .init(intro: en ? "I'm Toni, your personal assistant. I get things ready and you confirm." : "Eu sou o Toni, seu assistente pessoal. Eu deixo pronto e você confirma.",
                abilities: [.init(symbol: "mappin.and.ellipse", text: en ? "Finds places in Maps" : "Acha lugares no Mapas"),
                            .init(symbol: "message", text: en ? "Writes messages for WhatsApp" : "Escreve mensagens para o WhatsApp"),
                            .init(symbol: "bag", text: en ? "Orders, bookings and shopping (coming)" : "Pedidos, reservas e compras (em breve)")],
                notices: en ? "Notices: only what you ask him." : "Nota: só o que você pedir.")
        }
    }
}

/// Gantt's view of today: a time column, a bar in his color for what comes next.
private struct HomeTodayCard: View {
    @ObservedObject var calendar: CalendarViewModel
    let en: Bool
    let locale: Locale
    let animates: Bool
    let openCalendar: () -> Void
    private var today: [CalendarEventSummary] {
        Array(calendar.nearby.filter { Calendar.current.isDateInToday($0.startDate) && !$0.isAllDay }
            .sorted { $0.startDate < $1.startDate }.prefix(4))
    }
    private var next: CalendarEventSummary? { today.first { $0.endDate > Date() } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(en ? "Today" : "Hoje").font(WorkspaceTypography.caption.weight(.semibold)).foregroundStyle(CompanionStyle.muted)
                Spacer()
                Button(en ? "See calendar" : "Ver agenda", action: openCalendar).buttonStyle(.plain)
                    .font(WorkspaceTypography.caption.weight(.semibold)).foregroundStyle(CompanionStyle.accent)
            }
            VStack(alignment: .leading, spacing: 9) {
                Text(verbatim: "Gantt").font(.system(size: 10, weight: .semibold)).foregroundStyle(CompanionStyle.muted)
                if today.isEmpty {
                    Text(calendar.accessState == .fullAccess
                         ? (en ? "Nothing else on your calendar today." : "Nada mais na sua agenda hoje.")
                         : (en ? "Share your calendar and Gantt shows your day here." : "Compartilhe sua agenda e o Gantt mostra o seu dia aqui."))
                        .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                } else {
                    ForEach(today) { event in row(event) }
                }
            }
            .heyCard()
            .perched(.gantt, animates: animates, size: 40)
            .padding(.top, 34)
        }
    }

    /// "em 1h20" / "in 1h20", like the iPhone app.
    static func until(_ date: Date, en: Bool, now: Date = Date()) -> String {
        let minutes = max(1, Int(ceil(date.timeIntervalSince(now) / 60)))
        let span = minutes < 60 ? "\(minutes) min" : minutes % 60 == 0 ? "\(minutes / 60)h" : String(format: "%dh%02d", minutes / 60, minutes % 60)
        return (en ? "in " : "em ") + span
    }

    private func row(_ event: CalendarEventSummary) -> some View {
        let isNext = event.id == next?.id
        return HStack(spacing: 10) {
            Text(event.startDate.formatted(.dateTime.hour().minute().locale(locale)))
                .font(.system(size: 13, weight: isNext ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(isNext ? CompanionStyle.ink : CompanionStyle.muted).frame(width: 44, alignment: .leading)
            Capsule().fill(isNext ? CompanionStyle.wash(.gantt) : CompanionStyle.edge.opacity(0.15)).frame(width: 2.5, height: 16)
            Text(verbatim: event.title).font(.system(size: 13, weight: isNext ? .semibold : .regular)).lineLimit(1)
                .foregroundStyle(isNext ? CompanionStyle.ink : CompanionStyle.muted)
            Spacer(minLength: 8)
            if isNext, event.startDate > Date() {
                Text(verbatim: Self.until(event.startDate, en: en)).font(.system(size: 11).monospacedDigit()).foregroundStyle(CompanionStyle.muted)
            }
        }
    }
}

/// Mint "typing" badge: marks who is working right now (from the iPhone app).
struct TypingDot: View {
    var size: CGFloat = 20
    var body: some View {
        Circle().fill(CompanionStyle.accent)
            .overlay {
                HStack(spacing: size * 0.1) {
                    ForEach(0..<3, id: \.self) { _ in Circle().fill(CompanionStyle.accentOnFill).frame(width: size * 0.16, height: size * 0.16) }
                }
            }
            .frame(width: size, height: size)
            .overlay { Circle().stroke(CompanionStyle.surface, lineWidth: 2.5) }
            .accessibilityHidden(true)
    }
}

// MARK: - Each teammate's board

/// A teammate's own board, opened from their group in the sidebar. Every number on
/// it is real; what does not exist yet says "coming" instead of showing made-up data.
struct AgentBoard: View {
    let persona: LocalChatPersona
    @ObservedObject var finance = FinanceViewModel.shared
    @ObservedObject var journal = JournalViewModel.shared
    var health = HealthViewModel.shared
    let go: (AppSection) -> Void
    let chat: (LocalChatPersona) -> Void
    let speak: () -> Void
    @EnvironmentObject private var notch: NotchWidgetViewModel
    @EnvironmentObject private var assistant: AssistantViewModel
    @EnvironmentObject private var aiUsage: AIUsageViewModel
    @Environment(\.locale) private var locale
    private var en: Bool { locale.language.languageCode?.identifier == "en" }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if persona != .elinor, persona != .rita { askBar }
            switch persona {
            case .sig: ChompBoard(go: go, en: en)
            case .rita: RitaBoard(nudges: notch.ritaNudges, health: health, en: en); askBar
            case .gantt: GanttBoard(calendar: notch.calendar, files: notch.files, clipboard: notch.clipboard, journal: journal, en: en, locale: locale, go: go)
            case .ada: AdaBoard(chat: notch.agentRoom.localChat, en: en, locale: locale, go: go, open: { id in
                notch.agentRoom.localChat.select(id); notch.agentRoom.page = .chat; go(.agentRoom) })
            case .elinor:
                ElinorBoard(finance: finance, en: en, remind: remindTomorrow) { ElinorAICosts(en: en, locale: locale, go: go) }
                askBar
            case .toni: ToniBoard(en: en)
            }
        }
    }

    private var askBar: some View { AskChompBar(prompt: LocalizedStringKey(ask), type: { chat(persona) }, speak: speak) }

    /// A real reminder for tomorrow at 10, kept with Gantt's.
    private func remindTomorrow(_ title: String) -> Date? {
        guard let due = Calendar.current.date(byAdding: .day, value: 1, to: .now).flatMap({ Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: $0) }) else { return nil }
        let count = notch.calendar.reminders.count
        notch.calendar.addReminder(title: title, due: due)
        return notch.calendar.reminders.count > count ? due : nil
    }

    private var ask: String {
        let article = [.rita, .ada, .elinor].contains(persona) ? "à" : "ao"
        return en ? "Ask \(persona.title)" : "Pergunte \(article) \(persona.title)"
    }
}

/// Shared pieces for the boards.
private struct BoardTile: View {
    let label: String
    let value: String
    var detail: String = ""
    var tint: Color = CompanionStyle.accent
    var body: some View {
        // The dashboard's number tile: grey label, a large thin number, a grey line under it.
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).lineLimit(1).minimumScaleFactor(0.75)
            Text(verbatim: value).font(.system(size: 36, weight: .thin).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.35)
            if !detail.isEmpty { Text(verbatim: detail).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1).minimumScaleFactor(0.8) }
        }
        // Every tile in a row has the same size, whatever its number.
        .padding(16).frame(maxWidth: .infinity, minHeight: detail.isEmpty ? 92 : 118, maxHeight: detail.isEmpty ? 92 : 118, alignment: .topLeading)
        .glassPanel(radius: 20)
    }
}

private struct ComingSoon: View {
    let title: String
    let detail: String
    let symbol: String
    var en: Bool
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).frame(width: 32, height: 32)
                .background(CompanionStyle.edge.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.system(size: 13, weight: .semibold))
                Text(verbatim: detail).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            StatusPill(text: LocalizedStringKey(en ? "Coming" : "Em breve"))
        }.heyCard(padding: 12, radius: 14)
    }
}

/// A navigation row like Vorssaint's utilities list: icon tile, title, detail, chevron.
private struct BoardLink: View {
    let section: AppSection
    let en: Bool
    let go: (AppSection) -> Void
    var body: some View {
        Button { go(section) } label: {
            HStack(spacing: 12) {
                Image(systemName: section.symbol).font(.system(size: 13, weight: .medium))
                    .foregroundStyle(section.owner.map { CompanionStyle.wash($0) } ?? CompanionStyle.accent)
                    .frame(width: 30, height: 30).background(CompanionStyle.edge.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(section.title(english: en)).font(.system(size: 13, weight: .semibold))
                    Text(section.subtitle(english: en)).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(CompanionStyle.muted)
            }.padding(.vertical, 4).contentShape(Rectangle())
        }.buttonStyle(.plain).focusEffectDisabled()
    }
}

/// The arc of the day from 6:00 to 22:00, with a dot for now (inspired by Lumy).
private struct DayArc: View {
    let tint: Color
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let hour = Calendar.current.component(.hour, from: context.date), minute = Calendar.current.component(.minute, from: context.date)
            let progress = min(1, max(0, (Double(hour) + Double(minute) / 60 - 6) / 16))
            GeometryReader { proxy in
                let w = proxy.size.width, h = proxy.size.height
                let center = CGPoint(x: w / 2, y: h), radius = min(w / 2, h) - 6
                let angle = Angle.degrees(180 + 180 * progress)
                let dot = CGPoint(x: center.x + radius * cos(angle.radians), y: center.y + radius * sin(angle.radians))
                ZStack {
                    Path { $0.addArc(center: center, radius: radius, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false) }
                        .stroke(CompanionStyle.edge.opacity(0.12), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 5]))
                    Path { $0.addArc(center: center, radius: radius, startAngle: .degrees(180), endAngle: angle, clockwise: false) }
                        .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    Circle().fill(tint).frame(width: 12, height: 12).shadow(color: tint.opacity(0.6), radius: 6).position(dot)
                    HStack { Text(verbatim: "6h"); Spacer(); Text(verbatim: "22h") }.font(.system(size: 9)).foregroundStyle(CompanionStyle.muted)
                        .frame(width: w).position(x: w / 2, y: h - 4)
                }
            }
        }
    }
}

// Gantt — calendar: a week strip (Fantastical), a timeline (Structured), a checklist (Things).
struct GanttBoard: View {
    @ObservedObject var calendar: CalendarViewModel
    @ObservedObject var files: FilesViewModel
    @ObservedObject var clipboard: ClipboardViewModel
    let journal: JournalViewModel
    let en: Bool
    let locale: Locale
    let go: (AppSection) -> Void
    private var tint: Color { CompanionStyle.wash(.gantt) }
    private var week: [Date] {
        let cal = Calendar.current, start = cal.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }
    private var today: [CalendarEventSummary] {
        calendar.nearby.filter { Calendar.current.isDateInToday($0.startDate) }.sorted { $0.startDate < $1.startDate }
    }
    private var reminders: [ChompReminder] { Array(calendar.reminders.filter { !$0.completed }.sorted { $0.effectiveDate < $1.effectiveDate }.prefix(5)) }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(week, id: \.self) { day in
                let isToday = Calendar.current.isDateInToday(day)
                let busy = calendar.nearby.contains { Calendar.current.isDate($0.startDate, inSameDayAs: day) }
                VStack(spacing: 4) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated).locale(locale)).uppercased()).font(.system(size: 9, weight: .semibold)).foregroundStyle(CompanionStyle.muted)
                    Text(day.formatted(.dateTime.day().locale(locale))).font(.system(size: 15, weight: isToday ? .bold : .regular, design: .rounded))
                        .frame(width: 30, height: 30).background(isToday ? tint.opacity(0.22) : .clear, in: Circle())
                    Circle().fill(busy ? tint : .clear).frame(width: 4, height: 4)
                }.frame(maxWidth: .infinity)
            }
        }.heyCard(padding: 10, radius: 16)
        HStack(alignment: .top, spacing: 12) {
            ToolGroup(title: LocalizedStringKey(en ? "Today" : "Hoje"), detail: LocalizedStringKey("\(today.count)"), fills: true) {
                if today.isEmpty {
                    OwnerSays(persona: .gantt, text: LocalizedStringKey(calendar.accessState == .fullAccess
                        ? (en ? "Nothing on your calendar today." : "Nada na sua agenda hoje.")
                        : (en ? "Share your calendar and I'll lay out your day here." : "Compartilhe sua agenda e eu monto o seu dia aqui.")), compact: true)
                } else {
                    ForEach(Array(today.prefix(6).enumerated()), id: \.element.id) { index, event in
                        let past = event.endDate < Date()
                        HStack(alignment: .top, spacing: 10) {
                            Text(event.isAllDay ? (en ? "All day" : "Dia todo") : event.startDate.formatted(.dateTime.hour().minute().locale(locale)))
                                .font(.system(size: 11).monospacedDigit()).foregroundStyle(CompanionStyle.muted).frame(width: 44, alignment: .leading)
                            VStack(spacing: 0) {
                                Circle().fill(past ? CompanionStyle.edge.opacity(0.2) : tint).frame(width: 12, height: 12)
                                if index < min(today.count, 6) - 1 { Rectangle().fill(CompanionStyle.edge.opacity(0.12)).frame(width: 2, height: 22) }
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: event.title).font(.system(size: 12, weight: .semibold)).lineLimit(1).strikethrough(past)
                                if !event.isAllDay {
                                    Text("\(event.startDate.formatted(.dateTime.hour().minute().locale(locale)))–\(event.endDate.formatted(.dateTime.hour().minute().locale(locale)))")
                                        .font(.system(size: 10)).foregroundStyle(CompanionStyle.muted)
                                }
                            }
                        }
                    }
                    if today.count > 6 { Text(en ? "\(today.count - 6) more on the calendar" : "Mais \(today.count - 6) na agenda").font(.system(size: 11)).foregroundStyle(CompanionStyle.muted) }
                }
            }
            ToolGroup(title: LocalizedStringKey(en ? "Reminders" : "Lembretes"), detail: LocalizedStringKey("\(reminders.count)"), fills: true) {
                if reminders.isEmpty {
                    Text(en ? "No reminders waiting." : "Nenhum lembrete pendente.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                } else {
                    ForEach(reminders) { item in
                        HStack(spacing: 10) {
                            Circle().strokeBorder(tint, lineWidth: 1.5).frame(width: 15, height: 15)
                            Text(verbatim: item.title).font(.system(size: 12)).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(item.effectiveDate.formatted(.dateTime.hour().minute().locale(locale))).font(.system(size: 10).monospacedDigit()).foregroundStyle(CompanionStyle.muted)
                        }
                    }
                }
            }
        }.fixedSize(horizontal: false, vertical: true)
        JournalCard(journal: journal, en: en)
        ToolGroup(title: LocalizedStringKey(en ? "Files" : "Arquivos"),
                  detail: LocalizedStringKey(en ? "\(files.shelf.count) on the shelf, \(clipboard.entries.count) copies" : "\(files.shelf.count) na prateleira, \(clipboard.entries.count) cópias")) {
            ForEach(files.shelf.prefix(4)) { file in Label(file.name, systemImage: file.isDirectory ? "folder" : "doc").font(.system(size: 12)).lineLimit(1) }
            BoardLink(section: .files, en: en, go: go)
            Divider().padding(.leading, 42)
            BoardLink(section: .clipboard, en: en, go: go)
            Divider().padding(.leading, 42)
            BoardLink(section: .calendar, en: en, go: go)
        }
        ComingSoon(title: en ? "Email" : "E-mail", detail: en ? "Gantt will sort your inbox and draft replies for you to send." : "O Gantt vai separar a caixa de entrada e deixar respostas prontas para você enviar.", symbol: "envelope", en: en)
    }
}

// Ada — code: a terminal of live AI work (Warp, Zed) and her code conversations.
private struct AdaBoard: View {
    @ObservedObject var chat: LocalChatViewModel
    let en: Bool
    let locale: Locale
    let go: (AppSection) -> Void
    let open: (String) -> Void
    @EnvironmentObject private var aiUsage: AIUsageViewModel
    private var work: [AIWork] { Array(aiUsage.analytics.work.sorted { $0.lastSeen > $1.lastSeen }.prefix(6)) }

    var body: some View {
        let now = Date(), active = work.filter { $0.isCurrent(at: now) }.count
        HStack(spacing: 10) {
            BoardTile(label: en ? "Active now" : "Ativas agora", value: "\(active)", tint: CompanionStyle.wash(.ada))
            BoardTile(label: en ? "Projects" : "Projetos", value: "\(Set(work.map(\.project)).count)", tint: CompanionStyle.wash(.ada))
            BoardTile(label: en ? "Code chats" : "Conversas de código", value: "\(chat.conversations.filter { $0.persona == .ada }.count)", tint: CompanionStyle.wash(.ada))
        }
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ForEach([0.5, 0.35, 0.2], id: \.self) { Circle().fill(Color.white.opacity($0)).frame(width: 9, height: 9) }
                Text(verbatim: "ada: ai work").font(.system(size: 11, design: .monospaced)).foregroundStyle(.white.opacity(0.5)).padding(.leading, 6)
            }.padding(.bottom, 4)
            if work.isEmpty {
                Text(verbatim: en ? "$ no AI sessions on this Mac yet" : "$ nenhuma sessão de IA neste Mac ainda").foregroundStyle(.white.opacity(0.6))
            } else {
                ForEach(work) { item in
                    let live = item.isCurrent(at: now)
                    HStack(spacing: 10) {
                        Text(verbatim: live ? "●" : "○").foregroundStyle(live ? CompanionStyle.accent : .white.opacity(0.35))
                        Text(verbatim: item.provider.title.lowercased()).foregroundStyle(CompanionStyle.accent)
                        Text(verbatim: item.project).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                        Spacer(minLength: 6)
                        Text(verbatim: item.model).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                        Text(verbatim: item.elapsed(at: now)).foregroundStyle(.white.opacity(0.6)).monospacedDigit()
                    }
                }
            }
        }
        .font(.system(size: 12, design: .monospaced))
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.08, green: 0.09, blue: 0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 0.5) }
        AdaGitHubCard(model: chat.github, en: en)
        ToolGroup(title: LocalizedStringKey(en ? "Code conversations" : "Conversas de código")) {
            let items = Array(chat.conversations.filter { $0.persona == .ada }.sorted { $0.updatedAt > $1.updatedAt }.prefix(4))
            if items.isEmpty {
                OwnerSays(persona: .ada, text: LocalizedStringKey(en ? "Show me some code and we'll start here." : "Me mostre um código e a gente começa por aqui."), compact: true)
            } else {
                ForEach(items) { item in
                    Button { open(item.id) } label: {
                        HStack {
                            Text(verbatim: item.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                            Spacer()
                            Text(item.updatedAt.formatted(.dateTime.hour().minute().locale(locale))).font(.system(size: 10).monospacedDigit()).foregroundStyle(CompanionStyle.muted)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
        BoardLink(section: .aiLimits, en: en, go: go).heyCard(padding: 10, radius: 14)
    }
}

// Chomp — the orchestrator's command centre: who he routed work to, the handoffs,
// what is running, the automations and the permissions each teammate relies on
// (herdr, Vorssaint's permissions page). Not a copy of Hoje.
struct ChompBoard: View {
    @State private var access = GrantedAccess.last
    /// O macOS responde por outro processo e pode demorar: nunca perguntar ao desenhar a página.
    private func readAccess() async { access = await GrantedAccess.read() }
    let go: (AppSection) -> Void
    let en: Bool
    @ObservedObject var projects = ProjectsViewModel.shared
    @EnvironmentObject private var notch: NotchWidgetViewModel
    private var chat: LocalChatViewModel { notch.agentRoom.localChat }
    private struct Going: Identifiable { var id: String; var who: String; var text: String; var paused: UUID? }
    /// Tudo o que está vivo agora: conversas, bots dos projetos e tarefas.
    private var going: [Going] {
        var list: [Going] = []
        if let id = chat.generatingID, let talk = chat.conversations.first(where: { $0.id == id }) { list.append(Going(id: id, who: talk.persona.title, text: talk.messages.last { $0.role == .user }?.text ?? talk.title)) }
        for project in projects.book.projects { for bot in project.bots { if let request = projects.doing[bot.id] { list.append(Going(id: bot.id, who: bot.name, text: request)) } } }
        for person in LocalChatPersona.allCases { if let request = projects.doing[person.rawValue] { list.append(Going(id: person.rawValue, who: person.title, text: request)) } }
        return list + notch.spatialAssistant.taskJournal.current().map { Going(id: $0.id.uuidString, who: en ? "Task" : "Tarefa", text: $0.request, paused: $0.state == .paused ? $0.id : nil) }
    }

    var body: some View {
        let runs = projects.team, since = Date().addingTimeInterval(-7 * 86_400), week = runs.filter { $0.date >= since }
        let month = ProjectUsage(runs, month: .now), going = going, passed = runs.filter { $0.from != nil }
        HStack(spacing: 10) {
            BoardTile(label: en ? "Requests this week" : "Pedidos na semana", value: "\(week.filter { $0.from == nil }.count)", tint: CompanionStyle.accent)
            BoardTile(label: en ? "Handed to specialists" : "Repassados na semana", value: "\(week.filter { $0.from != nil }.count)", tint: CompanionStyle.accent)
            BoardTile(label: en ? "Usage this month" : "Uso do mês", value: UsageText.total(month, en), tint: CompanionStyle.accent)
            BoardTile(label: en ? "Running now" : "Rodando agora", value: "\(going.filter { $0.paused == nil }.count)", tint: CompanionStyle.accent)
        }.task(id: "\(chat.conversations.count)|\(notch.aiUsage?.analytics.points.count ?? 0)") {
            projects.seedTeam(chat.conversations)
            projects.recoverTeam(chat.conversations, points: notch.aiUsage?.analytics.points ?? [])
        }
        pair {
            PageCard(title: en ? "Who handled what" : "Quem cuidou do quê") {
                Text(en ? "this month" : "neste mês")
            } content: { people(month, runs) }
            ProjectUsageCard(model: projects, usage: month, names: Dictionary(uniqueKeysWithValues: LocalChatPersona.allCases.map { ($0.rawValue, $0.title) }), limit: nil, en: en)
        }
        pair {
            PageCard(title: en ? "Activity" : "Atividade") {
                if runs.isEmpty { empty(en ? "What each teammate does shows up here." : "O que cada um fizer aparece aqui.") }
                ForEach(runs.prefix(5)) { activity($0) }
            }
            PageCard(title: en ? "Handoffs" : "Repasses") {
                if passed.isEmpty { empty(en ? "When a request belongs to a specialist, Chomp passes it on and it shows up here." : "Quando o pedido é de um especialista, o Chomp repassa e aparece aqui.") }
                ForEach(passed.prefix(5)) { handoff($0) }
            }
        }
        pair {
            PageCard(title: en ? "In progress" : "Em andamento") {
                if going.isEmpty { empty(en ? "Nothing running right now." : "Nada rodando agora.") }
                ForEach(going.prefix(4)) { item in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: item.text).lineLimit(1)
                            Text(verbatim: item.who + " · " + (item.paused == nil ? (en ? "working" : "trabalhando") : (en ? "stopped" : "parou no meio"))).font(.system(size: 12)).foregroundStyle(item.paused == nil ? CompanionStyle.accent : CompanionStyle.muted)
                        }
                        Spacer(minLength: 4)
                        if let id = item.paused {
                            GlassIconButton(symbol: "play.fill", label: en ? "Resume" : "Retomar", size: 26) { notch.spatialAssistant.resumeTask(id) }
                            GlassIconButton(symbol: "xmark", label: en ? "Discard" : "Descartar", size: 26) { notch.spatialAssistant.taskJournal.discard(id); notch.objectWillChange.send() }
                        }
                    }
                }
            }
            PageCard(title: en ? "Routines" : "Rotinas") {
                let items = Array(notch.spatialAssistant.routines.items.prefix(4))
                if items.isEmpty { empty(en ? "No routines yet. Create one on Hoje." : "Nenhuma rotina ainda. Crie uma em Hoje.") }
                ForEach(items) { routine in
                    HStack(spacing: 8) {
                        Text(verbatim: routine.title).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(verbatim: String(format: "%02d:%02d", routine.hour, routine.minute) + (routine.enabled ? "" : (en ? " · off" : " · desligada"))).font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted)
                    }
                }
            }
        }
        ToolGroup(title: LocalizedStringKey(en ? "Permissions" : "Permissões"), detail: LocalizedStringKey(en ? "What each teammate can use" : "O que cada um pode usar")) {
            permission(en ? "Accessibility" : "Acessibilidade", symbol: "hand.raised", users: [.sig], granted: access?.control)
            Divider()
            permission(en ? "Screen recording" : "Gravação de tela", symbol: "rectangle.dashed.badge.record", users: [.sig], granted: access?.screen)
            Divider()
            permission(en ? "Calendar" : "Agenda", symbol: "calendar", users: [.gantt], granted: notch.calendar.accessState == .fullAccess)
            Divider()
            permission(en ? "Microphone" : "Microfone", symbol: "mic", users: [.sig], granted: access?.microphone)
        }
        .task { await readAccess() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await readAccess() } }
        ToolGroup(title: LocalizedStringKey(en ? "This Mac" : "Este Mac")) {
            ForEach([AppSection.desktop, .displayPower, .keepAwake, .capture, .audio, .system, .settings]) { section in
                BoardLink(section: section, en: en, go: go)
                if section != .settings { Divider().padding(.leading, 42) }
            }
        }
    }

    /// Dois cartões lado a lado, sempre da mesma altura.
    private func pair(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12, content: content).fixedSize(horizontal: false, vertical: true)
    }
    private func empty(_ text: String) -> some View { Text(verbatim: text).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true) }

    /// Cada um com o último pedido, quantos atendeu e quanto usou. A barra compara os pedidos.
    private func people(_ month: ProjectUsage, _ runs: [BotRun]) -> some View {
        let order: [LocalChatPersona] = [.sig, .rita, .ada, .gantt, .elinor, .toni], top = max(1, month.bots.map(\.answers).max() ?? 1)
        return VStack(spacing: 14) {
            ForEach(order, id: \.self) { person in
                let share = month.bots.first { $0.id == person.rawValue }, answers = share?.answers ?? 0
                HStack(spacing: 12) {
                    AgentRingAvatar(persona: person, size: 32).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(verbatim: person.title).font(.system(size: 13, weight: .medium))
                            Spacer(minLength: 4)
                            Text(verbatim: answers == 0 ? (en ? "nothing yet" : "nada ainda") : UsageText.answers(answers, en) + ((share?.brl ?? 0) > 0 ? " · " + UsageText.money(share?.brl ?? 0) : ""))
                                .font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted).lineLimit(1).fixedSize()
                        }
                        Text(verbatim: runs.first { $0.bot == person.rawValue }?.request ?? person.boardRole(en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                        GeometryReader { area in
                            RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.1))
                                .overlay(alignment: .leading) { if answers > 0 { RoundedRectangle(cornerRadius: 2).fill(CompanionStyle.accent).frame(width: max(4, area.size.width * Double(answers) / Double(top))) } }
                        }.frame(height: 4).accessibilityHidden(true)
                    }
                }.accessibilityElement(children: .combine)
            }
        }
    }

    private func person(_ id: String?) -> LocalChatPersona { id.flatMap(LocalChatPersona.init(rawValue:)) ?? .sig }

    private func activity(_ run: BotRun) -> some View {
        HStack(alignment: .top, spacing: 10) {
            AgentRingAvatar(persona: person(run.bot), size: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: person(run.bot).title + ": " + run.request).lineLimit(1)
                Text(verbatim: (run.failed ? (en ? "Did not finish · " : "Não terminou · ") : "") + detail(run)).font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted).lineLimit(1)
            }
        }.help(run.answer).accessibilityElement(children: .combine)
    }

    private func detail(_ run: BotRun) -> String {
        let cost = run.uses.compactMap(\.brl).reduce(0, +)
        return [ProjectsPage.when(run.date, en), run.uses.first.map { ModelName.title(ModelRef(provider: $0.provider, model: $0.model, account: nil)) }, cost > 0 ? UsageText.money(cost) : nil].compactMap(\.self).joined(separator: " · ")
    }

    private func handoff(_ run: BotRun) -> some View {
        HStack(spacing: 8) {
            AgentRingAvatar(persona: person(run.from), size: 24)
            Image(systemName: "arrow.right").font(.system(size: 9, weight: .bold)).foregroundStyle(CompanionStyle.muted)
            AgentRingAvatar(persona: person(run.bot), size: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: run.request).lineLimit(1)
                Text(verbatim: person(run.from).title + (en ? " to " : " para ") + person(run.bot).title + " · " + detail(run)).font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
        }.help(run.answer).accessibilityElement(children: .ignore)
            .accessibilityLabel("\(person(run.from).title) → \(person(run.bot).title): \(run.request)")
    }

    private func permission(_ title: String, symbol: String, users: [LocalChatPersona], granted: Bool?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 28, height: 28)
                .background(CompanionStyle.edge.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(verbatim: title).font(.system(size: 12, weight: .semibold))
            HStack(spacing: -4) { ForEach(users, id: \.self) { AgentRingAvatar(persona: $0, size: 18) } }
            Spacer(minLength: 4)
            if let granted { StatusPill(text: LocalizedStringKey(granted ? (en ? "Allowed" : "Permitido") : (en ? "Not allowed" : "Sem acesso")), on: granted) }
        }
    }
}

/// O que o macOS liberou para o app, lido fora da linha principal.
struct GrantedAccess: Equatable, Sendable {
    var control: Bool, screen: Bool, microphone: Bool
    /// A última resposta, para a página já abrir preenchida.
    @MainActor private(set) static var last: GrantedAccess?
    @MainActor static func read() async -> GrantedAccess {
        let now = await Task.detached(priority: .userInitiated) {
            GrantedAccess(control: AXIsProcessTrusted(), screen: CGPreflightScreenCaptureAccess(), microphone: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
        }.value
        last = now
        return now
    }
}

private extension LocalChatPersona {
    func boardRole(_ en: Bool) -> String {
        switch self {
        case .sig: en ? "Coordinates the team and the Mac" : "Coordena a equipe e o Mac"
        case .rita: en ? "Focus, breaks and health" : "Foco, pausas e saúde"
        case .ada: en ? "Code" : "Código"
        case .gantt: en ? "Calendar, reminders and journal" : "Agenda, lembretes e diário"
        case .elinor: en ? "Money" : "Dinheiro"
        case .toni: en ? "Messages, calls and places" : "Mensagens, ligações e lugares"
        }
    }
}

/// AI costs recorded in the app this month.
private struct ElinorAICosts: View {
    let en: Bool
    let locale: Locale
    let go: (AppSection) -> Void
    @EnvironmentObject private var aiUsage: AIUsageViewModel
    var body: some View {
        let currency: SpendCurrency = AIProvider.allCases.contains { aiUsage.ledger.recorded($0, currency: .BRL, month: Date()) != nil } ? .BRL : .USD
        let rows = AIProvider.allCases.compactMap { provider in aiUsage.ledger.recorded(provider, currency: currency, month: Date()).map { (provider, $0) } }
        let total = rows.reduce(Decimal(0)) { $0 + $1.1 }
        ToolGroup(title: LocalizedStringKey(en ? "AI costs this month" : "Custos de IA no mês"),
                  detail: LocalizedStringKey(rows.isEmpty ? "—" : total.formatted(.currency(code: currency.rawValue).locale(locale)))) {
            if rows.isEmpty {
                Text(en ? "No AI costs recorded this month." : "Nenhum custo de IA registrado neste mês.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            } else {
                ForEach(rows, id: \.0) { provider, amount in
                    HStack { Text(verbatim: provider.title).font(.system(size: 12)); Spacer(); Text(verbatim: amount.formatted(.currency(code: currency.rawValue).locale(locale))).font(.system(size: 12, weight: .semibold).monospacedDigit()) }
                }
            }
            BoardLink(section: .aiLimits, en: en, go: go)
        }
    }
}

// Rita: focus and standing up are measured on this Mac. Sleep, workouts and heart live in
// Apple Health, which macOS does not give to apps: they show up here once an iPhone sends them.
private struct RitaBoard: View {
    @ObservedObject var nudges: RitaStandNudges
    @ObservedObject var health = HealthViewModel.shared
    let en: Bool
    @EnvironmentObject private var assistant: AssistantViewModel
    @Environment(\.pageHeight) private var pageHeight
    private var locale: Locale { Locale(identifier: en ? "en_US" : "pt_BR") }

    /// O foco do dia manda; a semana é o contexto dele. Embaixo, o mês em pontos e a pausa.
    var body: some View {
        let room = PageGrid.body(pageHeight, below: 98) - PageGrid.gap
        VStack(spacing: PageGrid.gap) {
            if health.snapshot != nil, !health.teamUses { HealthInvite(model: health, en: en).cascade(0) }
            hero.frame(height: health.snapshot == nil ? max(230, room * 0.54) : 230).cascade(1)
            if let snapshot = health.snapshot { HealthBoard(model: health, snapshot: snapshot, en: en).cascade(2) }
            PageRow(height: health.snapshot == nil ? max(176, room * 0.46) : 200) { month; breaks }.cascade(3)
            if health.snapshot == nil { Text(en ? "Sleep, workouts and heart are on your iPhone, from Apple Health. To see them here, link your iPhone in Settings, General, and turn on health there." : "Sono, treinos e coração estão no iPhone, lidos do Apple Saúde. Para ver aqui, ligue o iPhone em Ajustes, Geral, e ative a saúde nele.")
                .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }

    private var hero: some View {
        let week = assistant.focusLog.lastDays(7), today = week.last?.minutes ?? 0, before = week.dropLast().last?.minutes ?? 0, active = assistant.hasActiveSession
        return HStack(alignment: .bottom, spacing: 32) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: active ? assistant.interval.title(en) : (en ? "Focus today" : "Foco hoje")).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                Text(verbatim: active ? assistant.pomodoroTimeLabel : TodayNumbers.duration(today)).font(.system(size: 76, weight: .thin)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText())
                Text(verbatim: active ? (en ? "today " : "hoje ") + TodayNumbers.duration(today) : before == 0 ? (en ? "none yesterday" : "ontem, nada") : (en ? "yesterday " : "ontem ") + TodayNumbers.duration(before)).font(.system(size: 13)).monospacedDigit().foregroundStyle(CompanionStyle.muted)
                if active { IslandBar(progress: assistant.pomodoroProgress).padding(.top, 14) }
                Spacer(minLength: 12)
                HStack(spacing: 8) {
                    Button(assistant.isRunning ? (en ? "Pause" : "Pausar") : active ? (en ? "Resume" : "Retomar") : (en ? "Start focus" : "Começar foco")) {
                        if active { assistant.togglePomodoro() } else { assistant.startFocusSession() }
                    }.buttonStyle(IslandActionStyle(primary: true, height: 34))
                    if active { Button(en ? "End" : "Encerrar") { assistant.resetPomodoro() }.buttonStyle(IslandActionStyle(height: 34)) }
                }.fixedSize()
            }.frame(width: 250, alignment: .leading)
            WeekBars(days: week, locale: locale, lit: .white, width: 40)
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity).dashCard()
    }

    private var month: some View {
        let days = assistant.focusLog.lastDays(35), top = Double(max(1, days.map(\.minutes).max() ?? 1)), total = days.reduce(0) { $0 + $1.minutes }
        return PageCard(title: en ? "Five weeks" : "Cinco semanas", spacing: 12) { Text(verbatim: total == 0 ? "" : TodayNumbers.duration(total)).monospacedDigit() } content: {
            VStack(spacing: 4) {
                ForEach(0..<5, id: \.self) { week in
                    HStack(spacing: 4) {
                        ForEach(0..<7, id: \.self) { at in
                            let day = days[week * 7 + at]
                            RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(day.minutes == 0 ? 0.07 : 0.2 + 0.75 * Double(day.minutes) / top))
                                .help(day.date.formatted(.dateTime.day().month(.abbreviated).locale(locale)) + " · " + TodayNumbers.duration(day.minutes))
                        }
                    }
                }
            }.frame(maxHeight: .infinity).accessibilityElement().accessibilityLabel(en ? "Focus in the last five weeks" : "Foco nas últimas cinco semanas").accessibilityValue(TodayNumbers.duration(total))
            Text(verbatim: total == 0 ? (en ? "Each finished focus session lights up its day." : "Cada sessão de foco terminada acende o dia dela.") : (en ? "Lighter days had more focus" : "Quanto mais claro, mais foco no dia")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
        }
    }
    private var breaks: some View {
        PageCard(title: en ? "Time to stand up" : "Hora de levantar", spacing: 8) { Toggle(en ? "Time to stand up" : "Hora de levantar", isOn: $nudges.enabled).labelsHidden().toggleStyle(WorkspaceSwitchStyle()) } content: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: "\(nudges.thresholdMinutes) min").font(.system(size: 38, weight: .thin)).monospacedDigit()
                    Text(en ? "without leaving the Mac" : "sem sair do Mac").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                }
                Spacer(minLength: 0)
                Stepper(en ? "Remind after" : "Avisar depois de", value: $nudges.thresholdMinutes, in: 20...120, step: 5).labelsHidden().disabled(!nudges.enabled)
            }.opacity(nudges.enabled ? 1 : 0.5).frame(maxHeight: .infinity)
            Text(en ? "A 5-minute pause counts. Walking too, with your iPhone linked." : "Uma pausa de 5 minutos conta. Andar também, com o iPhone ligado.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
        }
    }
}

// Toni: personal assistant. He fills everything in and opens the right app; the person sends or calls.
private struct ToniBoard: View {
    let en: Bool
    @State private var place = ""
    @State private var message = ""
    @State private var phone = ""
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            card(en ? "Find a place" : "Achar um lugar", en ? "Restaurant, store or address, in Maps." : "Restaurante, loja ou endereço, no Mapas.") {
                TextField("", text: $place, prompt: hint(en ? "Italian near me" : "Italiano perto de mim")).accessibilityLabel(en ? "Place" : "Lugar").onSubmit { open(AssistantLinks.place(place)) }
                Button(en ? "Search in Maps" : "Procurar no Mapas") { open(AssistantLinks.place(place)) }.buttonStyle(FinanceButton(primary: true)).disabled(AssistantLinks.place(place) == nil)
            }
            card(en ? "Write or call" : "Escrever ou ligar", en ? "WhatsApp opens with the text ready. You press send." : "O WhatsApp abre com o texto pronto. Quem envia é você.") {
                TextField("", text: $phone, prompt: hint(en ? "Number with country code (optional)" : "Número com DDI e DDD (opcional)")).accessibilityLabel(en ? "Number" : "Número")
                TextField("", text: $message, prompt: hint(en ? "Message" : "Mensagem"), axis: .vertical).accessibilityLabel(en ? "Message" : "Mensagem").lineLimit(2...5)
                HStack(spacing: 8) {
                    Button(en ? "Open WhatsApp" : "Abrir o WhatsApp") { open(AssistantLinks.whatsApp(message, phone: phone)) }.buttonStyle(FinanceButton(primary: true)).disabled(AssistantLinks.whatsApp(message, phone: phone) == nil)
                    Button(en ? "Call" : "Ligar") { open(AssistantLinks.call(phone)) }.buttonStyle(FinanceButton()).disabled(AssistantLinks.call(phone) == nil)
                }
            }
        }.fixedSize(horizontal: false, vertical: true)
        ComingSoon(title: en ? "Ordering, booking and buying" : "Pedir comida, reservar e comprar", detail: en ? "When it arrives, Toni will ask before every payment, call or message." : "Quando chegar, o Toni pergunta antes de cada pagamento, ligação ou mensagem.", symbol: "bag", en: en)
    }

    private func open(_ url: URL?) { if let url { openURL(url) } }

    private func card(_ title: String, _ detail: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title).font(.system(size: 15, weight: .medium))
                Text(verbatim: detail).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            }
            content()
        }
        .textFieldStyle(BoardFieldStyle()).padding(22).frame(maxWidth: .infinity, minHeight: 210, maxHeight: .infinity, alignment: .topLeading).glassPanel(radius: 24)
    }
}

private func hint(_ text: String) -> Text { Text(verbatim: text).foregroundColor(CompanionStyle.muted) }

private struct BoardFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration.textFieldStyle(.plain).font(.system(size: 13)).padding(.horizontal, 12).padding(.vertical, 10)
            .background(CompanionStyle.edge.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

/// Gantt's bullet journal: tasks, events and notes the person writes.
private struct JournalCard: View {
    @ObservedObject var journal: JournalViewModel
    let en: Bool
    @State private var text = ""
    @State private var kind = JournalLine.Kind.task

    var body: some View {
        let today = journal.lines(on: .now), left = journal.leftovers()
        VStack(alignment: .leading, spacing: 10) {
            Text(en ? "Journal" : "Diário").font(.system(size: 15, weight: .medium))
            HStack(spacing: 8) {
                Picker("", selection: $kind) { ForEach(JournalLine.Kind.allCases, id: \.self) { Text(verbatim: "\($0.mark) \($0.title(en))").tag($0) } }.labelsHidden().fixedSize()
                TextField("", text: $text, prompt: hint(en ? "What happened, or what needs doing" : "O que aconteceu, ou o que falta fazer")).accessibilityLabel(en ? "Journal line" : "Linha do diário").textFieldStyle(BoardFieldStyle()).onSubmit(add)
                Button(en ? "Add" : "Anotar", action: add).buttonStyle(FinanceButton(primary: true)).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if journal.saveFailed { Text(en ? "I couldn't save the journal." : "Não consegui salvar o diário.").font(.system(size: 12)).foregroundStyle(CompanionStyle.negative) }
            ForEach(today) { row($0, old: false) }
            if !left.isEmpty {
                Text(en ? "Left from other days" : "Ficou de outros dias").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).padding(.top, 6)
                ForEach(left.suffix(5)) { row($0, old: true) }
            }
        }
        .padding(22).frame(maxWidth: .infinity, alignment: .leading).glassPanel(radius: 24)
    }

    private func add() { journal.add(text, kind: kind); text = "" }

    private func row(_ line: JournalLine, old: Bool) -> some View {
        HStack(spacing: 10) {
            if line.kind == .task {
                Button { journal.toggle(line.id) } label: { Image(systemName: line.done ? "checkmark.circle.fill" : "circle").foregroundStyle(line.done ? CompanionStyle.accent : CompanionStyle.muted) }
                    .buttonStyle(.plain).accessibilityLabel(Text(verbatim: (line.done ? (en ? "Reopen: " : "Reabrir: ") : (en ? "Done: " : "Concluir: ")) + line.text))
            } else { Text(verbatim: line.kind.mark).foregroundStyle(CompanionStyle.muted).frame(width: 16) }
            Text(verbatim: line.text).strikethrough(line.done).foregroundStyle(line.done ? CompanionStyle.muted : CompanionStyle.ink)
            Spacer(minLength: 6)
            if old { Button(en ? "To today" : "Trazer para hoje") { journal.bringToToday(line.id) }.buttonStyle(.plain).foregroundStyle(CompanionStyle.accent) }
        }
        .font(.system(size: 13)).padding(.vertical, 3)
        .contextMenu { Button(en ? "Delete" : "Apagar", role: .destructive) { journal.remove(line.id) } }
    }
}
