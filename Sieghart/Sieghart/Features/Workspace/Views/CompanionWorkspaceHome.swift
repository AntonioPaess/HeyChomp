import SwiftUI
import Charts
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
    var onZoom: (Bool) -> Void = { _ in }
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
    @Namespace private var zoom
    @State private var opened: String?
    @State private var prepared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Hoje (01/12, reference "Pinea" Season Overview): a thin title, the day's summary as a
    /// 2×2 glass panel of numbers, the work in progress and the latest messages. Only real data;
    /// an empty source shows "—" inside the same structure. A tile opens in place.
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
                    VStack(spacing: 16) { inProgress.cascade(5); recentMessages.cascade(6) }.frame(width: 360)
                }
                VStack(spacing: 16) { summaryPanel; inProgress.cascade(5); recentMessages.cascade(6) }
            }
        }
        .overlay { if let opened { openedTile(opened) } }
        .onChange(of: opened) { _, value in onZoom(value != nil) }
        .task { await chat.prepare(); withAnimation(.smooth) { prepared = true } }
        .sheet(isPresented: $workflow) { CompanionWorkflowComposer(runner: coordinator.workflows, language: language) }
        .sheet(isPresented: $tutorial) { CompanionVoiceTutorial(language: language) }
    }

    // Exaggeration + follow-through: the tile overshoots a little and settles.
    private var zoomAnimation: Animation { reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.48, bounce: 0.24) }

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
                    // Anticipation: the press squashes the tile, then it grows from its own place.
                    Button { withAnimation(zoomAnimation) { opened = id } } label: { tile(id).frame(height: 214) }
                        .buttonStyle(PressScale()).focusEffectDisabled()
                        .matchedGeometryEffect(id: id, in: zoom, isSource: opened != id)
                        .opacity(opened == id ? 0 : 1)
                        .cascade(index + 1)
                }
            }
        }
        .padding(20)
        .glassPanel(radius: 28, live: true)
    }

    @ViewBuilder private func tile(_ id: String, large: Bool = false) -> some View {
        switch id {
        case "messages":
            let hours = messagesByHour
            let total = hours.reduce(0) { $0 + $1.count }
            KPITile(label: en ? "Messages today" : "Mensagens hoje", symbol: "bubble.left", value: Double(total),
                    chip: total > 0 ? (en ? "Active" : "Ativo") : (en ? "Quiet" : "Calmo"), chipOn: total > 0, loading: !prepared && chat.conversations.isEmpty) {
                AreaSpark(values: hours.map { Double($0.count) }, height: large ? 200 : 70)
            }
        case "agents":
            let counts = agentLoad
            let working = LocalChatPersona.allCases.filter(isWorking).count
            KPITile(label: en ? "Agents working" : "Agentes trabalhando", symbol: "person.2", value: Double(working),
                    chip: working > 0 ? (en ? "Now" : "Agora") : (en ? "Free" : "Livres"), chipOn: working > 0, loading: !prepared && chat.conversations.isEmpty) {
                Lollipops(values: counts.map { Double($0.1) }, faces: counts.map(\.0), highlight: counts.firstIndex { isWorking($0.0) },
                          height: large ? 200 : 76)
            }
        case "next":
            let next = notch.calendar.nextEvent
            let minutes = next.map { Int($0.startDate.timeIntervalSinceNow / 60) }
            let today = next.map { Calendar.current.isDateInToday($0.startDate) } ?? false
            let later = notch.calendar.events.first { $0.startDate > Calendar.current.startOfDay(for: .now).addingTimeInterval(86_400) }
            KPITile(label: en ? "Next event" : "Próximo evento", symbol: "calendar", value: nil,
                    text: today ? next.map { $0.startDate.formatted(.dateTime.hour().minute().locale(locale)) } : nil,
                    chip: minutes.map { $0 <= 0 ? (en ? "Now" : "Agora") : $0 < 60 ? (en ? "in \($0) min" : "em \($0) min") : (en ? "in \($0 / 60)h\(String(format: "%02d", $0 % 60))" : "em \($0 / 60)h\(String(format: "%02d", $0 % 60))") },
                    chipOn: next != nil, emptyText: en ? "Nothing today" : "Sem eventos hoje") {
                if today {
                    DayDots(events: todayEvents, height: large ? 120 : 60)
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
                HStack { Spacer(); ArcGauge(fraction: weekly.map { $0 / 100 }, caption: en ? "WEEKLY QUOTA" : "COTA SEMANAL", size: large ? 220 : 130,
                                            emptyText: en ? "Connect Codex\nin AI usage" : "Conecte o Codex\nem Uso de IA"); Spacer() }
            }
        }
    }

    /// A tile opened in place: it grows from its own position and closes back into it.
    private func openedTile(_ id: String) -> some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(0.55).ignoresSafeArea().onTapGesture { withAnimation(zoomAnimation) { opened = nil } }
            VStack(alignment: .leading, spacing: 14) {
                tile(id, large: true)
                HStack {
                    Spacer()
                    Button(en ? "Open" : "Abrir") { let target = id; withAnimation(zoomAnimation) { opened = nil }; go(target) }
                        .buttonStyle(CapsuleActionStyle())
                }
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color(white: 0.07)))
            .glassPanel(radius: 28)
            .shadow(color: .black.opacity(0.7), radius: 40, y: 20)
            .matchedGeometryEffect(id: id, in: zoom)
            .frame(maxWidth: 720, maxHeight: 520)
            .overlay(alignment: .topTrailing) {
                GlassIconButton(symbol: "xmark", label: en ? "Close" : "Fechar") { withAnimation(zoomAnimation) { opened = nil } }.padding(14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onExitCommand { withAnimation(zoomAnimation) { opened = nil } }
    }

    private func go(_ id: String) {
        switch id {
        case "next": openCalendar()
        case "quota": openUsage()
        default: openChat()
        }
    }

    // MARK: Work in progress (reference "Work order")

    private var inProgress: some View {
        let task = coordinator.taskJournal.tasks.first { $0.state == .running } ?? coordinator.taskJournal.tasks.first { $0.state == .paused }
        let steps = task?.workflow
        let done = steps?.filter { $0.result != nil }.count ?? 0
        let total = max(steps?.count ?? 1, 1)
        let owner = steps?.first { $0.result == nil }?.persona ?? .sig
        return VStack(alignment: .leading, spacing: 14) {
            if let task {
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
            } else {
                // Empty: the team is free, and the next step is one click away.
                HStack(spacing: 12) {
                    HStack(spacing: -8) {
                        ForEach([LocalChatPersona.sig, .ada, .rita], id: \.self) { AgentRingAvatar(persona: $0, size: 30) }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(en ? "No agent working" : "Nenhum agente trabalhando").font(.system(size: 17, weight: .light))
                        Text(en ? "Give the team something to do." : "Dê algo para a equipe fazer.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                    }
                }
                Button { open(.sig) } label: {
                    Label(en ? "Ask Chomp" : "Pedir algo ao Chomp", systemImage: "sparkles").font(.system(size: 13, weight: .medium))
                        .frame(maxWidth: .infinity).frame(height: 38)
                        .foregroundStyle(CompanionStyle.accentOnFill)
                        .background(CompanionStyle.accent, in: Capsule())
                }.buttonStyle(PressScale()).focusEffectDisabled()
            }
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
        notch.calendar.events.map(\.startDate).filter { Calendar.current.isDateInToday($0) }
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
        CompanionRoutineShelf(routines: coordinator.routines, language: language)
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
                    Text(conversation.title).font(WorkspaceTypography.body.weight(.medium)).lineLimit(1)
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
            Button(en ? "Work in stages" : "Trabalho em etapas") { workflow = true }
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
        case .gantt: en ? "Calendar and journal" : "Agenda e diário"
        case .elinor: en ? "Finances" : "Finanças"
        case .toni: en ? "Files and writing" : "Arquivos e escrita"
        }
    }
    static func long(_ person: LocalChatPersona, en: Bool) -> String {
        switch person {
        case .sig: en ? "Starts the conversation and brings in the others." : "Começa a conversa e chama os outros."
        case .rita: en ? "Looks after your focus and your body: time sitting, movement and breaks." : "Cuida do seu foco e do seu corpo: tempo sentado, movimento e pausas."
        case .ada: en ? "Reviews, explains and writes code with you." : "Revisa, explica e escreve código com você."
        case .gantt: en ? "Your calendar, what is booked and how the day went, like a bullet journal." : "Sua agenda, o que já está marcado e como foi o dia, como um bullet journal."
        case .elinor: en ? "Keeps an eye on your spending, so your money is organized." : "De olho nos seus gastos, para o seu dinheiro ficar organizado."
        case .toni: en ? "Finds, organizes and drafts your files and texts." : "Encontra, organiza e redige seus arquivos e textos."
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
                            .background(CompanionStyle.edge.opacity(0.08), in: Capsule()).contentShape(Capsule())
                    }.buttonStyle(.plain).focusEffectDisabled().padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity).padding(.top, 22).padding(.bottom, 18).padding(.horizontal, 16)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(LinearGradient(colors: [tint.opacity(0.20), tint.opacity(0.0)], startPoint: .top, endPoint: .center))
                    .background(HeyCardSurface(radius: 20))
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(en ? "What \(selected.title) does" : "O que \(selected == .rita || selected == .ada || selected == .elinor ? "a" : "o") \(selected.title) faz")
                    .font(WorkspaceTypography.caption.weight(.semibold)).foregroundStyle(CompanionStyle.muted)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(profile.abilities.enumerated()), id: \.offset) { index, ability in
                        HStack(spacing: 12) {
                            Image(systemName: ability.symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(CompanionStyle.ink)
                                .frame(width: 30, height: 30).background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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
                            .init(symbol: "envelope", text: en ? "Emails (coming)" : "E-mails (em breve)")],
                notices: en ? "Notices: calendars you share with HeyChomp." : "Nota: as agendas que você compartilhar.")
        case .elinor:
            return .init(intro: en ? "I'm Elinor. I keep your money organized, around the clock." : "Eu sou a Elinor. Deixo o seu dinheiro organizado, o dia todo.",
                abilities: [.init(symbol: "creditcard", text: en ? "Apple Pay purchases, by category (coming)" : "Compras no Apple Pay, por categoria (em breve)"),
                            .init(symbol: "chart.pie", text: en ? "Where your money goes" : "Para onde vai o seu dinheiro"),
                            .init(symbol: "sparkles", text: en ? "AI costs recorded in the app" : "Custos de IA registrados no app")],
                notices: en ? "Today: AI costs recorded here. Never invents balances or bank data." : "Hoje: custos de IA registrados aqui. Nunca inventa saldo ou dados do banco.")
        case .toni:
            return .init(intro: en ? "I'm Toni. I find, organize and draft your files and texts." : "Eu sou o Toni. Encontro, organizo e escrevo seus arquivos e textos.",
                abilities: [.init(symbol: "tray", text: en ? "Library and files" : "Biblioteca e arquivos"),
                            .init(symbol: "doc.on.clipboard", text: en ? "Clipboard history" : "Histórico da área de transferência"),
                            .init(symbol: "viewfinder", text: en ? "Screen capture" : "Captura de tela")],
                notices: en ? "Notices: files you drop on him and what you copy." : "Nota: arquivos que você soltar e o que você copiar.")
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
        Array(calendar.events.filter { Calendar.current.isDateInToday($0.startDate) && !$0.isAllDay }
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
            AskChompBar(prompt: LocalizedStringKey(ask), type: { chat(persona) }, speak: speak)
            switch persona {
            case .sig: ChompBoard(go: go, en: en)
            case .rita: RitaBoard(nudges: notch.ritaNudges, en: en)
            case .gantt: GanttBoard(calendar: notch.calendar, en: en, locale: locale, go: go)
            case .ada: AdaBoard(chat: notch.agentRoom.localChat, en: en, locale: locale, go: go, open: { id in
                notch.agentRoom.localChat.select(id); notch.agentRoom.page = .chat; go(.agentRoom) })
            case .elinor: ElinorBoard(en: en, locale: locale, go: go)
            case .toni: ToniBoard(files: notch.files, clipboard: notch.clipboard, en: en, locale: locale, go: go)
            }
        }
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
            Spacer(minLength: 0)
            Text(verbatim: detail.isEmpty ? " " : detail).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1).minimumScaleFactor(0.8)
        }
        // Every tile in a row has the same size, whatever its number.
        .padding(16).frame(maxWidth: .infinity, minHeight: 118, maxHeight: 118, alignment: .topLeading)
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
private struct GanttBoard: View {
    @ObservedObject var calendar: CalendarViewModel
    let en: Bool
    let locale: Locale
    let go: (AppSection) -> Void
    private var tint: Color { CompanionStyle.wash(.gantt) }
    private var week: [Date] {
        let cal = Calendar.current, start = cal.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }
    private var today: [CalendarEventSummary] {
        calendar.events.filter { Calendar.current.isDateInToday($0.startDate) }.sorted { $0.startDate < $1.startDate }
    }
    private var reminders: [SieghartReminder] { Array(calendar.reminders.filter { !$0.completed }.sorted { $0.effectiveDate < $1.effectiveDate }.prefix(5)) }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(week, id: \.self) { day in
                let isToday = Calendar.current.isDateInToday(day)
                let busy = calendar.events.contains { Calendar.current.isDate($0.startDate, inSameDayAs: day) }
                VStack(spacing: 4) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated).locale(locale)).uppercased()).font(.system(size: 9, weight: .semibold)).foregroundStyle(CompanionStyle.muted)
                    Text(day.formatted(.dateTime.day().locale(locale))).font(.system(size: 15, weight: isToday ? .bold : .regular, design: .rounded))
                        .frame(width: 30, height: 30).background(isToday ? tint.opacity(0.22) : .clear, in: Circle())
                    Circle().fill(busy ? tint : .clear).frame(width: 4, height: 4)
                }.frame(maxWidth: .infinity)
            }
        }.heyCard(padding: 10, radius: 16)
        HStack(alignment: .top, spacing: 12) {
            ToolGroup(title: LocalizedStringKey(en ? "Today" : "Hoje"), detail: LocalizedStringKey("\(today.count)")) {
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
                }
            }
            ToolGroup(title: LocalizedStringKey(en ? "Reminders" : "Lembretes"), detail: LocalizedStringKey("\(reminders.count)")) {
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
        }
        ComingSoon(title: en ? "Daily journal" : "Diário do dia", detail: en ? "A bullet journal of how your day went, written with Gantt." : "Um bullet journal de como foi o seu dia, escrito com o Gantt.", symbol: "list.bullet.clipboard", en: en)
        BoardLink(section: .calendar, en: en, go: go).heyCard(padding: 10, radius: 14)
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
                Text(verbatim: "ada — ai work").font(.system(size: 11, design: .monospaced)).foregroundStyle(.white.opacity(0.5)).padding(.leading, 6)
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
private struct ChompBoard: View {
    let go: (AppSection) -> Void
    let en: Bool
    @EnvironmentObject private var notch: NotchWidgetViewModel
    @Environment(\.locale) private var locale
    private var chat: LocalChatViewModel { notch.agentRoom.localChat }
    private var tasks: [CompanionTaskRecord] { notch.spatialAssistant.taskJournal.tasks.filter { $0.state == .running || $0.state == .paused } }
    private var weekRequests: [(LocalChatPersona, Int)] {
        let since = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        return LocalChatPersona.allCases.map { person in (person, chat.conversations.filter { $0.persona == person && $0.updatedAt >= since }.count) }
    }
    private var handoffs: [LocalChatConversation] {
        Array(chat.conversations.filter { $0.persona != .sig }.sorted { $0.updatedAt > $1.updatedAt }.prefix(5))
    }

    var body: some View {
        let total = weekRequests.reduce(0) { $0 + $1.1 }
        HStack(spacing: 10) {
            BoardTile(label: en ? "Requests this week" : "Pedidos na semana", value: "\(total)", tint: CompanionStyle.accent)
            BoardTile(label: en ? "Handed to specialists" : "Repassados", value: "\(total - (weekRequests.first { $0.0 == .sig }?.1 ?? 0))", tint: CompanionStyle.accent)
            BoardTile(label: en ? "Running now" : "Rodando agora", value: "\(tasks.filter { $0.state == .running }.count)", tint: CompanionStyle.accent)
            BoardTile(label: en ? "Routines on" : "Rotinas ligadas", value: "\(notch.spatialAssistant.routines.items.filter(\.enabled).count)", tint: CompanionStyle.accent)
        }
        HStack(alignment: .top, spacing: 12) {
            ToolGroup(title: LocalizedStringKey(en ? "Who handled what · 7 days" : "Quem cuidou do quê · 7 dias")) {
                Chart(weekRequests, id: \.0) { person, count in
                    BarMark(x: .value("Pedidos", count), y: .value("Agente", person.title))
                        .foregroundStyle(CompanionStyle.wash(person)).cornerRadius(5)
                        .annotation(position: .trailing) { Text("\(count)").font(.system(size: 10).monospacedDigit()).foregroundStyle(CompanionStyle.muted) }
                }
                .chartXAxis(.hidden).frame(height: 170)
            }
            ToolGroup(title: LocalizedStringKey(en ? "Handoffs" : "Repasses")) {
                if handoffs.isEmpty {
                    OwnerSays(persona: .sig, text: LocalizedStringKey(en ? "When I bring in a specialist, the handoff shows up here." : "Quando eu chamo um especialista, o repasse aparece aqui."), compact: true)
                } else {
                    ForEach(handoffs) { item in
                        HStack(spacing: 8) {
                            AgentRingAvatar(persona: .sig, size: 20)
                            Image(systemName: "arrow.right").font(.system(size: 9, weight: .bold)).foregroundStyle(CompanionStyle.muted)
                            AgentRingAvatar(persona: item.persona, size: 20)
                            Text(verbatim: item.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(item.updatedAt.formatted(.dateTime.hour().minute().locale(locale))).font(.system(size: 10).monospacedDigit()).foregroundStyle(CompanionStyle.muted)
                        }
                    }
                }
            }
        }
        HStack(alignment: .top, spacing: 12) {
            ToolGroup(title: LocalizedStringKey(en ? "In progress" : "Em andamento"), detail: LocalizedStringKey("\(tasks.count)")) {
                if tasks.isEmpty {
                    Text(en ? "Nothing running right now." : "Nada rodando agora.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                } else {
                    ForEach(tasks.prefix(4), id: \.id) { task in
                        HStack(spacing: 8) {
                            Circle().fill(task.state == .running ? CompanionStyle.accent : Color.gray).frame(width: 7, height: 7)
                            Text(verbatim: task.request).font(.system(size: 12)).lineLimit(1)
                            Spacer(minLength: 4)
                            StatusPill(text: LocalizedStringKey(task.state == .running ? (en ? "Running" : "Rodando") : (en ? "Paused" : "Pausado")), on: task.state == .running)
                        }
                    }
                }
            }
            ToolGroup(title: LocalizedStringKey(en ? "Routines" : "Rotinas")) {
                let items = Array(notch.spatialAssistant.routines.items.prefix(4))
                if items.isEmpty {
                    Text(en ? "No routines yet. Create one on Hoje." : "Nenhuma rotina ainda. Crie uma em Hoje.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                } else {
                    ForEach(items) { routine in
                        HStack(spacing: 8) {
                            Image(systemName: routine.kind == .research ? "magnifyingglass" : "sun.horizon").font(.system(size: 11)).foregroundStyle(CompanionStyle.accent)
                            Text(verbatim: routine.title).font(.system(size: 12)).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(String(format: "%02d:%02d", routine.hour, routine.minute)).font(.system(size: 10).monospacedDigit()).foregroundStyle(CompanionStyle.muted)
                            StatusPill(text: LocalizedStringKey(routine.enabled ? (en ? "On" : "Ligada") : (en ? "Off" : "Desligada")), on: routine.enabled)
                        }
                    }
                }
            }
        }
        ToolGroup(title: LocalizedStringKey(en ? "Permissions" : "Permissões"), detail: LocalizedStringKey(en ? "What each teammate can use" : "O que cada um pode usar")) {
            permission(en ? "Accessibility" : "Acessibilidade", symbol: "hand.raised", users: [.sig], granted: AXIsProcessTrusted())
            Divider()
            permission(en ? "Screen recording" : "Gravação de tela", symbol: "rectangle.dashed.badge.record", users: [.sig, .toni], granted: CGPreflightScreenCaptureAccess())
            Divider()
            permission(en ? "Calendar" : "Agenda", symbol: "calendar", users: [.gantt], granted: notch.calendar.accessState == .fullAccess)
            Divider()
            permission(en ? "Microphone" : "Microfone", symbol: "mic", users: [.sig], granted: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
        }
        ToolGroup(title: LocalizedStringKey(en ? "This Mac" : "Este Mac")) {
            ForEach([AppSection.desktop, .displayPower, .keepAwake, .system, .settings]) { section in
                BoardLink(section: section, en: en, go: go)
                if section != .settings { Divider().padding(.leading, 42) }
            }
        }
    }

    private func permission(_ title: String, symbol: String, users: [LocalChatPersona], granted: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 28, height: 28)
                .background(CompanionStyle.edge.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(verbatim: title).font(.system(size: 12, weight: .semibold))
            HStack(spacing: -4) { ForEach(users, id: \.self) { AgentRingAvatar(persona: $0, size: 18) } }
            Spacer(minLength: 4)
            StatusPill(text: LocalizedStringKey(granted ? (en ? "Allowed" : "Permitido") : (en ? "Not allowed" : "Sem acesso")), on: granted)
        }
    }
}

/// Marks a board section that shows sample numbers until the real source is connected.
private struct SampleBanner: View {
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles.rectangle.stack").foregroundStyle(CompanionStyle.accent)
            Text(verbatim: text).font(.system(size: 11, weight: .medium))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).frame(height: 32)
        .background(CompanionStyle.accent.opacity(0.10), in: Capsule())
        .overlay { Capsule().strokeBorder(CompanionStyle.accent.opacity(0.25), lineWidth: 0.75) }
    }
}

/// Sample data for the boards whose sources (bank, Apple Pay, Apple Health) are not connected yet.
private enum BoardSample {
    struct Point: Identifiable { let id = UUID(); let x: Date; let y: Double }
    struct Slice: Identifiable { let id = UUID(); let name: String; let symbol: String; let amount: Double; let budget: Double; let color: Color }
    struct Txn: Identifiable { let id = UUID(); let merchant: String; let category: String; let symbol: String; let amount: Double; let daysAgo: Int }
    static func days(_ count: Int, _ value: (Int) -> Double) -> [Point] {
        let cal = Calendar.current, today = cal.startOfDay(for: Date())
        return (0..<count).compactMap { i in cal.date(byAdding: .day, value: i - count + 1, to: today).map { Point(x: $0, y: value(i)) } }
    }
    static let netWorth = days(30) { (i: Int) -> Double in
        let trend: Double = 48_200 + Double(i) * 41
        return trend + sin(Double(i) / 3) * 380
    }
    static let categories: [Slice] = [
        .init(name: "Mercado", symbol: "cart", amount: 1_180, budget: 1_400, color: CompanionStyle.accent.opacity(1.0)),
        .init(name: "Casa", symbol: "house", amount: 1_650, budget: 1_700, color: Color.white.opacity(0.80)),
        .init(name: "Transporte", symbol: "car", amount: 420, budget: 500, color: Color.white.opacity(0.62)),
        .init(name: "Restaurantes", symbol: "fork.knife", amount: 610, budget: 450, color: Color.white.opacity(0.48)),
        .init(name: "Lazer", symbol: "gamecontroller", amount: 280, budget: 400, color: Color.white.opacity(0.36)),
        .init(name: "Assinaturas", symbol: "play.rectangle", amount: 190, budget: 200, color: Color.white.opacity(0.26)),
    ]
    static let cashflow: [(String, Double, Double)] = [("jun", 9_800, 7_400), ("jul", 9_800, 8_100), ("ago", 10_400, 7_200), ("set", 9_800, 7_900), ("out", 11_200, 8_300), ("nov", 9_800, 4_330)]
    static let investments: [(String, Double, Double, Color)] = [
        ("Renda fixa", 21_400, 0.9, CompanionStyle.accent.opacity(1.0)),
        ("Ações", 9_850, 2.4, Color.white.opacity(0.70)),
        ("Fundos imobiliários", 6_300, 1.1, Color.white.opacity(0.48)),
        ("Exterior", 4_120, -0.6, Color.white.opacity(0.30)),
    ]
    static let transactions: [Txn] = [
        .init(merchant: "Pão de Açúcar", category: "Mercado", symbol: "cart", amount: -212.40, daysAgo: 0),
        .init(merchant: "Uber", category: "Transporte", symbol: "car", amount: -28.90, daysAgo: 0),
        .init(merchant: "Salário", category: "Receita", symbol: "arrow.down.circle", amount: 9_800, daysAgo: 1),
        .init(merchant: "iFood", category: "Restaurantes", symbol: "fork.knife", amount: -64.50, daysAgo: 1),
        .init(merchant: "Spotify", category: "Assinaturas", symbol: "play.rectangle", amount: -21.90, daysAgo: 2),
        .init(merchant: "Enel", category: "Casa", symbol: "bolt", amount: -186.30, daysAgo: 3),
    ]
    private static let stepValues: [Double] = [6_420, 8_910, 5_230, 11_040, 7_780, 9_350, 4_870]
    private static let sleepValues: [Double] = [6.8, 7.4, 5.9, 7.9, 7.1, 8.2, 6.6]
    static let steps = days(7) { stepValues[$0] }
    static let sleep = days(7) { sleepValues[$0] }
    static let heart: [Point] = {
        let start = Calendar.current.startOfDay(for: Date())
        return (0..<24).map { (h: Int) -> Point in
            let phase: Double = Double(h - 7) / 16.0 * Double.pi
            let lift: Double = 14.0 * max(0.0, sin(phase))
            let jitter: Double = Double((h * 7) % 5)
            return Point(x: start.addingTimeInterval(Double(h) * 3600), y: 58.0 + lift + jitter)
        }
    }()
}

private func brl(_ value: Double, _ locale: Locale) -> String { value.formatted(.currency(code: "BRL").locale(locale).precision(.fractionLength(0))) }

// Elinor — finances, the whole picture (Copilot Money, MoneyCoach): net worth, income
// and spending, categories against budget, cash flow, cards, investments, transactions.
private struct ElinorBoard: View {
    let en: Bool
    let locale: Locale
    let go: (AppSection) -> Void
    @EnvironmentObject private var aiUsage: AIUsageViewModel
    private var tint: Color { CompanionStyle.wash(.elinor) }

    var body: some View {
        SampleBanner(text: en ? "Sample data — connect your bank and Apple Pay (coming) to see yours. AI costs below are real."
                              : "Dados de exemplo — conecte seu banco e o Apple Pay (em breve) para ver os seus. Os custos de IA abaixo são reais.")
        // Net worth with its 30-day line.
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(en ? "Net worth" : "Patrimônio").font(.system(size: 11, weight: .semibold)).foregroundStyle(CompanionStyle.muted)
                    Text(verbatim: brl(BoardSample.netWorth.last?.y ?? 0, locale)).font(.system(size: 34, weight: .thin).monospacedDigit())
                }
                Spacer()
                Label(en ? "+R$ 1.240 this month" : "+R$ 1.240 este mês", systemImage: "arrow.up.right").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(CompanionStyle.accent).padding(.horizontal, 8).frame(height: 22).background(CompanionStyle.accent.opacity(0.12), in: Capsule())
            }
            Chart(BoardSample.netWorth) { point in
                AreaMark(x: .value("Dia", point.x), yStart: .value("Base", 47_600), yEnd: .value("Valor", point.y))
                    .foregroundStyle(LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0)], startPoint: .top, endPoint: .bottom)).interpolationMethod(.catmullRom)
                LineMark(x: .value("Dia", point.x), y: .value("Valor", point.y)).foregroundStyle(Color.white.opacity(0.75)).interpolationMethod(.catmullRom).lineStyle(StrokeStyle(lineWidth: 2))
            }
            .chartYScale(domain: 47_600...49_800).chartYAxis(.hidden)
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 7)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
            .frame(height: 130)
        }.heyCard(padding: 16, radius: 20)
        HStack(spacing: 10) {
            BoardTile(label: en ? "Income" : "Receita", value: brl(9_800, locale), detail: en ? "November" : "Novembro", tint: CompanionStyle.accent)
            BoardTile(label: en ? "Spending" : "Gastos", value: brl(4_330, locale), detail: en ? "44% of income" : "44% da receita", tint: CompanionStyle.accent.opacity(0.5))
            BoardTile(label: en ? "Saved" : "Economia", value: "56%", detail: brl(5_470, locale), tint: tint)
            BoardTile(label: en ? "Invested" : "Investido", value: brl(41_670, locale), detail: "+1,3% " + (en ? "month" : "mês"), tint: CompanionStyle.accent)
        }
        HStack(alignment: .top, spacing: 12) {
            ToolGroup(title: LocalizedStringKey(en ? "Spending by category" : "Gastos por categoria")) {
                HStack(alignment: .center, spacing: 14) {
                    Chart(BoardSample.categories) { slice in
                        SectorMark(angle: .value("Valor", slice.amount), innerRadius: .ratio(0.62), angularInset: 1.5).foregroundStyle(slice.color).cornerRadius(3)
                    }
                    .frame(width: 120, height: 120)
                    .overlay { VStack(spacing: 0) { Text(verbatim: brl(4_330, locale)).font(.system(size: 13, weight: .bold).monospacedDigit()); Text(en ? "spent" : "gastos").font(.system(size: 9)).foregroundStyle(CompanionStyle.muted) } }
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(BoardSample.categories) { slice in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Image(systemName: slice.symbol).font(.system(size: 10)).foregroundStyle(slice.color).frame(width: 14)
                                    Text(verbatim: slice.name).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.75)
                                    Spacer(minLength: 4)
                                    Text(verbatim: brl(slice.amount, locale)).font(.system(size: 11, weight: .semibold).monospacedDigit()).lineLimit(1).fixedSize()
                                        .foregroundStyle(slice.amount > slice.budget ? CompanionStyle.negative : CompanionStyle.ink)
                                }
                                GeometryReader { proxy in
                                    Capsule().fill(CompanionStyle.edge.opacity(0.08))
                                        .overlay(alignment: .leading) { Capsule().fill(slice.color).frame(width: proxy.size.width * min(1, slice.amount / slice.budget)) }
                                }.frame(height: 4)
                            }
                        }
                    }
                }
            }
            ToolGroup(title: LocalizedStringKey(en ? "Cash flow · 6 months" : "Fluxo de caixa · 6 meses")) {
                Chart {
                    ForEach(BoardSample.cashflow, id: \.0) { month, income, spending in
                        BarMark(x: .value("Mês", month), y: .value("Valor", income)).foregroundStyle(by: .value("Tipo", en ? "Income" : "Receita")).position(by: .value("Tipo", en ? "Income" : "Receita")).cornerRadius(4)
                        BarMark(x: .value("Mês", month), y: .value("Valor", spending)).foregroundStyle(by: .value("Tipo", en ? "Spending" : "Gastos")).position(by: .value("Tipo", en ? "Spending" : "Gastos")).cornerRadius(4)
                    }
                }
                .chartForegroundStyleScale([(en ? "Income" : "Receita"): Color.white.opacity(0.7), (en ? "Spending" : "Gastos"): Color.white.opacity(0.22)])
                .chartYAxis { AxisMarks(position: .leading) { value in AxisGridLine(); AxisValueLabel { if let v = value.as(Double.self) { Text(verbatim: "\(Int(v / 1000))k") } } } }
                .chartLegend(position: .bottom, spacing: 6)
                .frame(height: 170)
            }
        }
        ToolGroup(title: LocalizedStringKey(en ? "Cards" : "Cartões")) {
            HStack(spacing: 12) {
                creditCard(name: "Nubank", last: "4821", bill: 2_140, limit: 6_000, due: en ? "Due Dec 5" : "Vence 5 dez",
                           colors: [Color(white: 0.16), Color(white: 0.30)])
                creditCard(name: "Itaú Personnalité", last: "0937", bill: 1_380, limit: 12_000, due: en ? "Due Dec 12" : "Vence 12 dez",
                           colors: [Color(red: 0.10, green: 0.12, blue: 0.16), Color(red: 0.26, green: 0.28, blue: 0.34)])
            }
        }
        HStack(alignment: .top, spacing: 12) {
            ToolGroup(title: LocalizedStringKey(en ? "Investments" : "Investimentos"), detail: LocalizedStringKey(brl(41_670, locale))) {
                Chart(BoardSample.investments, id: \.0) { name, value, _, color in
                    BarMark(x: .value("Valor", value), stacking: .normalized).foregroundStyle(color)
                }
                .chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 14).clipShape(Capsule())
                ForEach(BoardSample.investments, id: \.0) { name, value, change, color in
                    HStack(spacing: 8) {
                        Circle().fill(color).frame(width: 8, height: 8)
                        Text(verbatim: name).font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength: 4)
                        Text(verbatim: brl(value, locale)).font(.system(size: 12, weight: .semibold).monospacedDigit())
                        Text(verbatim: String(format: "%+.1f%%", change)).font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(change >= 0 ? CompanionStyle.accent : CompanionStyle.negative).frame(width: 46, alignment: .trailing)
                    }
                }
            }
            ToolGroup(title: LocalizedStringKey(en ? "Recent transactions" : "Transações recentes")) {
                ForEach(BoardSample.transactions) { txn in
                    HStack(spacing: 10) {
                        Image(systemName: txn.symbol).font(.system(size: 11, weight: .medium)).frame(width: 26, height: 26)
                            .background(CompanionStyle.edge.opacity(0.06), in: Circle())
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: txn.merchant).font(.system(size: 12, weight: .medium))
                            Text(verbatim: txn.category + " · " + (txn.daysAgo == 0 ? (en ? "today" : "hoje") : txn.daysAgo == 1 ? (en ? "yesterday" : "ontem") : (en ? "\(txn.daysAgo) days ago" : "há \(txn.daysAgo) dias")))
                                .font(.system(size: 10)).foregroundStyle(CompanionStyle.muted)
                        }
                        Spacer(minLength: 4)
                        Text(verbatim: (txn.amount > 0 ? "+" : "") + txn.amount.formatted(.currency(code: "BRL").locale(locale)))
                            .font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(txn.amount > 0 ? CompanionStyle.accent : CompanionStyle.ink)
                    }
                }
            }
        }
        ElinorAICosts(en: en, locale: locale, go: go)
    }

    private func creditCard(name: String, last: String, bill: Double, limit: Double, due: String, colors: [Color]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(verbatim: name).font(.system(size: 12, weight: .semibold))
                Spacer()
                Image(systemName: "wave.3.right").font(.system(size: 12))
            }
            Text(verbatim: "•••• \(last)").font(.system(size: 12, design: .monospaced)).opacity(0.8)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(en ? "Current bill" : "Fatura atual").font(.system(size: 9)).opacity(0.75)
                    Text(verbatim: brl(bill, locale)).font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                }
                Spacer()
                Text(verbatim: due).font(.system(size: 10, weight: .medium)).opacity(0.85)
            }
            GeometryReader { proxy in
                Capsule().fill(.white.opacity(0.22)).overlay(alignment: .leading) { Capsule().fill(.white.opacity(0.9)).frame(width: proxy.size.width * bill / limit) }
            }.frame(height: 4)
            Text(verbatim: (en ? "Limit " : "Limite ") + brl(limit, locale)).font(.system(size: 9)).opacity(0.75)
        }
        .foregroundStyle(.white)
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.75) }
        .shadow(color: colors[0].opacity(0.35), radius: 10, y: 5)
    }
}

/// The one real money figure today: AI costs recorded in the app this month.
private struct ElinorAICosts: View {
    let en: Bool
    let locale: Locale
    let go: (AppSection) -> Void
    @EnvironmentObject private var aiUsage: AIUsageViewModel
    var body: some View {
        let currency: SpendCurrency = AIProvider.allCases.contains { aiUsage.ledger.recorded($0, currency: .BRL, month: Date()) != nil } ? .BRL : .USD
        let rows = AIProvider.allCases.compactMap { provider in aiUsage.ledger.recorded(provider, currency: currency, month: Date()).map { (provider, $0) } }
        let total = rows.reduce(Decimal(0)) { $0 + $1.1 }
        ToolGroup(title: LocalizedStringKey(en ? "AI costs this month · real" : "Custos de IA no mês · reais"),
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

// Rita — health and focus, the whole picture (Apple Health rings, Lumy's day, Endel's calm):
// activity rings, steps, sleep, heart, focus (real), sitting reminders (real), mood.
private struct RitaBoard: View {
    @ObservedObject var nudges: RitaStandNudges
    let en: Bool
    @EnvironmentObject private var assistant: AssistantViewModel
    @Environment(\.colorScheme) private var scheme
    private var tint: Color { CompanionStyle.wash(.rita) }
    private let move = CompanionStyle.accent, exercise = Color.white.opacity(0.7), stand = Color.white.opacity(0.4)

    var body: some View {
        // Three equal tiles (same height, same width), like the dashboard's number tiles.
        HStack(alignment: .top, spacing: 12) {
            // Focus (real).
            VStack(spacing: 10) {
                tileLabel(en ? "Focus · real" : "Foco · real")
                ZStack {
                    Circle().stroke(Color.white.opacity(0.08), lineWidth: 9)
                    Circle().trim(from: 0, to: assistant.hasActiveSession ? 1 - assistant.pomodoroProgress : 0)
                        .stroke(CompanionStyle.accent, style: StrokeStyle(lineWidth: 9, lineCap: .round)).rotationEffect(.degrees(-90))
                    VStack(spacing: 2) {
                        Text(verbatim: assistant.pomodoroTimeLabel).font(.system(size: 26, weight: .thin).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5)
                        Text(verbatim: en ? "\(assistant.completedSessions) sessions today" : "\(assistant.completedSessions) sessões hoje").font(.system(size: 9)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                    }.padding(.horizontal, 12)
                }.frame(width: 112, height: 112)
                HStack(spacing: 6) {
                    Button { if assistant.hasActiveSession { assistant.togglePomodoro() } else { assistant.startFocusSession() } } label: {
                        Text(assistant.isRunning ? (en ? "Pause" : "Pausar") : assistant.hasActiveSession ? (en ? "Resume" : "Retomar") : (en ? "Start" : "Iniciar")).modifier(ChompPill(primary: true))
                    }
                    if assistant.hasActiveSession { Button { assistant.resetPomodoro() } label: { Text(en ? "End" : "Encerrar").modifier(ChompPill()) } }
                }.buttonStyle(PressScale()).focusEffectDisabled()
            }
            .ritaTile()
            // Activity rings (sample): rings on top, the three numbers in a row under them.
            VStack(spacing: 10) {
                tileLabel(en ? "Activity · sample" : "Atividade · exemplo")
                ZStack { ring(0.78, move, 104); ring(0.55, exercise, 78); ring(0.83, stand, 52) }.frame(width: 112, height: 112)
                HStack(spacing: 8) {
                    ringLegend(en ? "Move" : "Mover", "390", move)
                    ringLegend(en ? "Exercise" : "Exercício", "16 min", exercise)
                    ringLegend(en ? "Stand" : "Em pé", "10 h", stand)
                }
            }
            .ritaTile()
            // The day's arc (real clock) and the stand-up reminder (real).
            VStack(alignment: .leading, spacing: 8) {
                tileLabel(en ? "Your day" : "Seu dia")
                DayArc(tint: CompanionStyle.accent).frame(height: 70)
                Spacer(minLength: 0)
                ToolToggleRow(title: LocalizedStringKey(en ? "Stand-up reminder" : "Aviso para levantar"),
                              status: LocalizedStringKey(en ? "Every \(nudges.thresholdMinutes) min of use" : "A cada \(nudges.thresholdMinutes) min de uso"), isOn: $nudges.enabled)
            }
            .ritaTile()
        }
        SampleBanner(text: en ? "Steps, sleep, heart and mood are samples until Apple Health is connected (coming). Focus and reminders are real."
                              : "Passos, sono, coração e humor são exemplos até conectar o Apple Saúde (em breve). Foco e avisos são reais.")
        HStack(spacing: 10) {
            BoardTile(label: en ? "Steps" : "Passos", value: "4.870", detail: en ? "Goal 8.000" : "Meta 8.000", tint: exercise)
            BoardTile(label: en ? "Sleep" : "Sono", value: "6h36", detail: en ? "Deep 1h12" : "Profundo 1h12", tint: CompanionStyle.accent)
            BoardTile(label: en ? "Resting heart" : "Batimento em repouso", value: "61 bpm", detail: en ? "Normal" : "Normal", tint: move)
            BoardTile(label: en ? "Mindful" : "Mindfulness", value: "12 min", detail: en ? "3-day streak" : "3 dias seguidos", tint: tint)
        }
        HStack(alignment: .top, spacing: 12) {
            ToolGroup(title: LocalizedStringKey(en ? "Steps · 7 days" : "Passos · 7 dias")) {
                Chart(BoardSample.steps) { point in
                    BarMark(x: .value("Dia", point.x, unit: .day), y: .value("Passos", point.y)).foregroundStyle(Color.white.opacity(0.45)).cornerRadius(5)
                    RuleMark(y: .value("Meta", 8_000)).foregroundStyle(CompanionStyle.muted.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                .chartYAxis { AxisMarks(position: .leading) { value in AxisGridLine(); AxisValueLabel { if let v = value.as(Double.self) { Text(verbatim: "\(Int(v / 1000))k") } } } }
                .frame(height: 150)
            }
            ToolGroup(title: LocalizedStringKey(en ? "Sleep · 7 nights" : "Sono · 7 noites")) {
                Chart(BoardSample.sleep) { point in
                    BarMark(x: .value("Noite", point.x, unit: .day), y: .value("Horas", point.y)).foregroundStyle(Color.white.opacity(0.45)).cornerRadius(5)
                }
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                .chartYAxis { AxisMarks(position: .leading) { value in AxisGridLine(); AxisValueLabel { if let v = value.as(Double.self) { Text(verbatim: "\(Int(v))h") } } } }
                .frame(height: 150)
            }
        }
        HStack(alignment: .top, spacing: 12) {
            ToolGroup(title: LocalizedStringKey(en ? "Heart rate · today" : "Batimentos · hoje")) {
                Chart(BoardSample.heart) { point in
                    AreaMark(x: .value("Hora", point.x), yStart: .value("Base", 50), yEnd: .value("bpm", point.y))
                        .foregroundStyle(LinearGradient(colors: [move.opacity(0.3), move.opacity(0.02)], startPoint: .top, endPoint: .bottom)).interpolationMethod(.catmullRom)
                    LineMark(x: .value("Hora", point.x), y: .value("bpm", point.y)).foregroundStyle(move).interpolationMethod(.catmullRom)
                }
                .chartYScale(domain: 50...90)
                .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 6)) { _ in AxisValueLabel(format: .dateTime.hour()) } }
                .frame(height: 120)
            }
            ToolGroup(title: LocalizedStringKey(en ? "Mood · 7 days" : "Humor · 7 dias")) {
                HStack(spacing: 0) {
                    ForEach(Array(["😊", "😐", "🙂", "😴", "😊", "😄", "🙂"].enumerated()), id: \.offset) { index, mood in
                        VStack(spacing: 4) {
                            Text(verbatim: mood).font(.system(size: 22))
                            Text(BoardSample.steps[index].x.formatted(.dateTime.weekday(.narrow))).font(.system(size: 9)).foregroundStyle(CompanionStyle.muted)
                        }.frame(maxWidth: .infinity)
                    }
                }.padding(.vertical, 8)
                Text(en ? "A short note each evening, like a Day One entry, with Rita." : "Uma nota curta à noite, como no Day One, com a Rita.")
                    .font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
            }
        }
    }

    private func ring(_ value: Double, _ color: Color, _ size: CGFloat) -> some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: 12)
            Circle().trim(from: 0, to: value).stroke(color, style: StrokeStyle(lineWidth: 12, lineCap: .round)).rotationEffect(.degrees(-90))
        }.frame(width: size, height: size)
    }
    private func ringLegend(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 1) {
            HStack(spacing: 4) { Circle().fill(color).frame(width: 6, height: 6); Text(verbatim: title).font(.system(size: 10)).foregroundStyle(CompanionStyle.muted).lineLimit(1) }
            Text(verbatim: value).font(.system(size: 13, weight: .light).monospacedDigit()).lineLimit(1)
        }
        .frame(maxWidth: .infinity).minimumScaleFactor(0.7)
    }
    private func tileLabel(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension View {
    /// Rita's top tiles: same width and height, glass, padded.
    func ritaTile() -> some View {
        padding(14).frame(maxWidth: .infinity, minHeight: 230, maxHeight: 230, alignment: .top).glassPanel(radius: 20)
    }
}

// Toni — files: counts up top, then what was copied and kept, each a click from its page.
private struct ToniBoard: View {
    @ObservedObject var files: FilesViewModel
    @ObservedObject var clipboard: ClipboardViewModel
    let en: Bool
    let locale: Locale
    let go: (AppSection) -> Void

    var body: some View {
        let tint = CompanionStyle.wash(.toni)
        HStack(spacing: 10) {
            BoardTile(label: en ? "Shelf" : "Prateleira", value: "\(files.shelf.count)", tint: tint)
            BoardTile(label: en ? "Downloads" : "Downloads", value: "\(files.recent.count)", tint: tint)
            BoardTile(label: en ? "Copies" : "Cópias", value: "\(clipboard.entries.count)", detail: clipboard.isEnabled ? "" : (en ? "History off" : "Histórico desligado"), tint: tint)
        }
        HStack(alignment: .top, spacing: 12) {
            ToolGroup(title: LocalizedStringKey(en ? "Recently copied" : "Copiados agora")) {
                if clipboard.entries.isEmpty {
                    Text(en ? "Nothing copied yet." : "Nada copiado ainda.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                } else {
                    ForEach(clipboard.entries.prefix(4)) { item in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: item.payload.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                            Text(verbatim: "\(item.sourceName) · \(item.copiedAt.formatted(.dateTime.hour().minute().locale(locale)))").font(.system(size: 10)).foregroundStyle(CompanionStyle.muted)
                        }
                    }
                }
            }
            ToolGroup(title: LocalizedStringKey(en ? "On the shelf" : "Na prateleira")) {
                if files.shelf.isEmpty {
                    Text(en ? "Drop files on Toni to keep them here." : "Solte arquivos no Toni para guardar aqui.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                } else {
                    ForEach(files.shelf.prefix(4)) { file in
                        Label(file.name, systemImage: file.isDirectory ? "folder" : "doc").font(.system(size: 12)).lineLimit(1)
                    }
                }
            }
        }
        ToolGroup(title: LocalizedStringKey(en ? "Toni's pages" : "Páginas do Toni")) {
            ForEach([AppSection.files, .capture, .clipboard, .audio]) { section in
                BoardLink(section: section, en: en, go: go)
                if section != .audio { Divider().padding(.leading, 42) }
            }
        }
    }
}
