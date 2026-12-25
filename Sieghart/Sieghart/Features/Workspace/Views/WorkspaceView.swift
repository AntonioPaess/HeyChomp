import SwiftUI
import AVFoundation

struct ContentView: View {
    @StateObject private var viewModel: WorkspaceViewModel
    @Environment(\.accessibilityReduceMotion) private var systemReducedMotion
    @FocusState private var focusedSection: AppSection?
    @State private var sidebarQuery = ""
    @AppStorage("workspace.sidebarExpanded") private var sidebarExpanded = true
    @State private var paletteOpen = false
    @AppStorage("settings.tab") private var settingsTab = "general"
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @AppStorage("workspace.toolsExpanded") private var toolsExpanded = false
    @State private var typeToChatMonitor: Any?
    @Environment(\.islandPreview) private var preview
    @EnvironmentObject private var sensor: SensorViewModel
    @EnvironmentObject private var assistant: AssistantViewModel
    @EnvironmentObject private var notch: NotchWidgetViewModel
    @EnvironmentObject private var gestures: ImpactGestureCoordinator
    @EnvironmentObject private var activation: ActivationController
    @EnvironmentObject private var preferences: CompanionPreferences
    var scrollable: Bool

    init(initialSection: AppSection = .overview, scrollable: Bool = true) {
        _viewModel = StateObject(wrappedValue: WorkspaceViewModel(section: initialSection))
        self.scrollable = scrollable
    }

    var body: some View {
        Group {
            if preferences.onboardingComplete { workspace }
            else { CompanionOnboardingView(clipboard: notch.clipboard, onFinish: { notch.showWelcome() }, prepareVoice: { await activation.prepareVoiceAccess() }, showCompanion: { notch.show() }) }
        }
        // An iPad-like canvas: wide enough for the floating sidebar and two columns of panels.
        .frame(minWidth: 1100, minHeight: 720)
        .preferredColorScheme(preferences.appearance.colorScheme)
        .environment(\.workspaceGlass, true)
        .environment(\.islandReduceMotion, preferences.usesReducedMotion)
        .environment(\.companionMotionEnabled, preferences.characterMotion)
        .environment(\.locale, Locale(identifier: activation.voiceLanguage))
        .background { WorkspaceBackdrop() }
        .environment(\.surfaceGlassEnabled, preferences.windowGlass)
    }

    private var workspace: some View {
        // One shell for the live window and the renders (01/12): black floor, a floating glass
        // sidebar, a floating top bar and the page. No system split view or title bar.
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()
            HStack(alignment: .top, spacing: 16) {
                DashSidebar(section: $viewModel.section, expanded: $sidebarExpanded, en: en,
                            animates: preferences.characterMotion && !preferences.usesReducedMotion)
                VStack(spacing: 14) {
                    DashTopBar(en: en, animates: preferences.characterMotion && !preferences.usesReducedMotion, search: $sidebarQuery, submit: runSearch, tasks: notch.spatialAssistant.taskJournal, profile: { viewModel.section = .settings }, openPalette: { paletteOpen = true })
                    pageContent
                }
            }
            .padding(16).padding(.top, preview ? 0 : 20)
            if viewModel.section == .overview {
                DashAskBar(en: en, type: { paletteOpen = true }, speak: { activation.toggleListening() })
                    .padding(.bottom, 22).padding(.leading, sidebarExpanded ? 224 : 80)
            }
            if paletteOpen {
                CommandPalette(en: en, close: { withAnimation(.spring(duration: 0.3, bounce: 0.15)) { paletteOpen = false } },
                               go: { viewModel.section = $0 }, ask: { text in
                                   let room = notch.agentRoom
                                   Task { if await room.localChat.openPersona(.sig) != nil { room.localChat.draft = text; room.page = .chat; viewModel.section = .agentRoom } }
                               }, newChat: { openChat(.sig) }, showCompanion: { notch.show() })
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    .zIndex(20)
            }
        }
        .animation(.spring(duration: 0.38, bounce: 0.12), value: viewModel.section)
        .background {
            // Global shortcuts, shown in tooltips and in the command menu.
            Group {
                Button("") { withAnimation(.spring(duration: 0.3, bounce: 0.15)) { paletteOpen.toggle() } }.keyboardShortcut("k", modifiers: .command)
                Button("") { viewModel.section = .overview }.keyboardShortcut("1", modifiers: .command)
                Button("") { viewModel.section = .agentRoom }.keyboardShortcut("2", modifiers: .command)
                Button("") { viewModel.section = .aiLimits }.keyboardShortcut("3", modifiers: .command)
                Button("") { viewModel.section = .settings }.keyboardShortcut("4", modifiers: .command)
                Button("") { withAnimation(.spring(duration: 0.3, bounce: 0.15)) { paletteOpen = false } }.keyboardShortcut(.cancelAction).disabled(!paletteOpen)
            }.opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
        }
        .frame(minWidth: 1100, minHeight: 720)
        .tint(CompanionStyle.accentInk)
        .font(WorkspaceTypography.body)
        .buttonStyle(.bordered)
        .onAppear { installTypeToChat() }
        .onDisappear { if let typeToChatMonitor { NSEvent.removeMonitor(typeToChatMonitor) }; typeToChatMonitor = nil }
        .onReceive(NotificationCenter.default.publisher(for: .openWorkspaceSettings)) { _ in
            toolsExpanded = true; viewModel.section = .settings
        }
        .onChange(of: preferences.impactsEnabled) { _, enabled in
            if enabled { sensor.startIfNeeded() }
            else { sensor.stop(); gestures.cancelPendingImpacts() }
        }
    }

    private var pageContent: some View {
        Group {
            if scrollable && viewModel.section != .agentRoom { ScrollView { page.padding(.bottom, viewModel.section == .overview ? 90 : 0) }.scrollIndicators(.hidden) }
            else { page }
        }
        .id(viewModel.section)
        .transition(.opacity.combined(with: .offset(y: 6)))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var nativeSidebar: some View {
        // Rows are plain buttons, not a selection-bound List, so macOS never paints a
        // second (system accent) selection next to our mint controls.
        List {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Color(nsColor: .secondaryLabelColor))
                TextField(en ? "Search" : "Buscar", text: $sidebarQuery).textFieldStyle(.plain).font(.system(size: 12))
            }
            .padding(.horizontal, 10).frame(height: 28)
            .background(CompanionStyle.edge.opacity(0.07), in: SoftRect())
            .listRowBackground(Color.clear)
            HStack(spacing: 10) {
                CompanionCharacter(size: 34, avatar: preferences.avatar, animates: preferences.characterMotion && !preferences.usesReducedMotion)
                    .frame(width: 40, height: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("HeyChomp").font(WorkspaceTypography.section).foregroundStyle(Color(nsColor: .labelColor))
                    Text(en ? "Your quiet companion" : "Seu companheiro de todos os dias")
                        .font(WorkspaceTypography.footnote).foregroundStyle(CompanionStyle.muted).lineLimit(2)
                }
            }
            .padding(.vertical, 6)
            .listRowBackground(Color.clear)
            .accessibilityElement(children: .combine)
            // Your space first, then one group per teammate: their board, then the pages they look after.
            let query = sidebarQuery.trimmingCharacters(in: .whitespaces)
            let matches: (AppSection) -> Bool = { query.isEmpty || $0.title(english: en).localizedCaseInsensitiveContains(query) }
            Section {
                ForEach(spaceSections.filter(matches)) { item in
                    if let index = AppSection.places.firstIndex(of: item) {
                        sidebarRow(item).keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                    } else { sidebarRow(item) }
                }
            } header: {
                Text(en ? "Your space" : "Seu espaço").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(nsColor: .secondaryLabelColor))
            }
            ForEach(AppSection.teamGroups, id: \.0) { person, pages in
                let items = pages.filter(matches)
                if query.isEmpty || !items.isEmpty || person.title.localizedCaseInsensitiveContains(query) {
                    Section {
                        boardRow(person)
                        ForEach(items) { item in
                            if let index = AppSection.places.firstIndex(of: item) {
                                sidebarRow(item).keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                            } else { sidebarRow(item) }
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("HeyChomp")
    }

    private func openChat(_ person: LocalChatPersona) {
        Task { if await notch.agentRoom.localChat.openPersona(person) != nil { notch.agentRoom.page = .chat; viewModel.section = .agentRoom } }
    }
    /// The top search: a page name opens that page; anything else goes to Chomp as a message.
    private func runSearch() {
        let query = sidebarQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        sidebarQuery = ""
        if let page = AppSection.reachable.first(where: { $0.title(english: en).localizedCaseInsensitiveContains(query) }) { viewModel.section = page; return }
        let room = notch.agentRoom
        Task { if await room.localChat.openPersona(.sig) != nil { room.localChat.draft = query; room.page = .chat; viewModel.section = .agentRoom } }
    }

    /// Type-to-chat: with no text field focused, a printable key in the main window starts a
    /// conversation with Chomp and carries the typed text into the composer.
    private func installTypeToChat() {
        guard !preview, typeToChatMonitor == nil else { return }
        let model = viewModel, room = notch.agentRoom
        typeToChatMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard let window = event.window, window.isKeyWindow, !(window is NSPanel), window.attachedSheet == nil,
                  !(window.firstResponder is NSText), model.section != .agentRoom,
                  event.modifierFlags.intersection([.command, .control, .option, .function]).isEmpty,
                  let typed = event.characters, !typed.isEmpty,
                  typed.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && $0.value < 0xF700 }),
                  !typed.trimmingCharacters(in: .whitespaces).isEmpty
            else { return event }
            Task { @MainActor in
                if await room.localChat.openPersona(.sig) != nil {
                    room.localChat.draft += typed
                    room.page = .chat
                    model.section = .agentRoom
                }
            }
            return nil
        }
    }

    private func sidebarRow(_ item: AppSection) -> some View {
        let selected = viewModel.section == item
        return Button { viewModel.section = item; sidebarQuery = "" } label: {
            Label {
                Text(item.title(english: en))
            } icon: {
                // Gelo: monochrome icons; the selected row is a quiet pill.
                Image(systemName: item.symbol).foregroundStyle(selected ? CompanionStyle.ink : CompanionStyle.muted)
            }
            .font(.system(size: 13, weight: selected ? .semibold : .regular))
            .foregroundStyle(Color(nsColor: .labelColor))
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(selected ? CompanionStyle.edge.opacity(0.10) : Color.clear)
                .padding(.horizontal, 8)
        )
        .accessibilityLabel(item.title(english: en))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var en: Bool { activation.voiceLanguage.hasPrefix("en") }

    private var page: some View {
        VStack(alignment: .leading, spacing: WorkspaceMetrics.sectionGap) {
            if [.aiLimits, .agentRoom].contains(viewModel.section) {
            } else if let owner = viewModel.section.owner {
                ToolPageHeading(title: viewModel.section.title(english: en), subtitle: viewModel.section.subtitle(english: en), owner: owner,
                                en: en, animates: preferences.characterMotion && !preferences.usesReducedMotion)
            } else if viewModel.section != .overview {
                WorkspacePageHeading(title: viewModel.section.title(english: en), subtitle: viewModel.section.subtitle(english: en))
            }
            switch viewModel.section {
            case .desktop:

                DesktopToolsView(model: notch.desktop).companionCard()
            case .overview:
                CompanionWorkspaceHome(room: notch.agentRoom, chat: notch.agentRoom.localChat, coordinator: notch.spatialAssistant,
                    language: activation.voiceLanguage, animates: preferences.characterMotion && !preferences.usesReducedMotion,
                    openChat: { viewModel.section = .agentRoom }, speak: { activation.toggleListening() }, settings: { viewModel.section = .settings },
                    openCalendar: { viewModel.section = .calendar }, openUsage: { viewModel.section = .aiLimits })
            case .calendar:

                AgendaPage(model: notch.calendar, events: notch.events, en: en)
            case .files:
                LibraryPage(files: notch.files, artifacts: notch.spatialAssistant.artifacts, language: activation.voiceLanguage) { item in
                    if notch.agentRoom.localChat.revealSource(of: item) { notch.agentRoom.page = .chat; viewModel.section = .agentRoom; return true }
                    return false
                }
            case .capture:

                CaptureToolsView(model: notch.capture).companionCard()
            case .focus: focusSettings
            case .settings:
                // One section at a time, like System Settings: shorter pages and only what is open is drawn.
                SettingsSectionBar(selection: $settingsTab, en: en)
                switch settingsTab {
                case "voice": activationSettings
                case "appearance": appearanceSettings
                case "widget":
                    islandHoverSettings
                    IslandLayoutEditor(preferences: preferences, onPreview: { notch.show() })
                case "input": inputSettings
                case "account": AccountSettingsView(en: en)
                case "models": ProvidersView(model: .production())
                case "alerts":
                    RitaNudgeSettings(nudges: notch.ritaNudges).companionCard()
                    TaskNotificationPreferences(events: notch.files.events, module: .files).companionCard()
                    TaskNotificationPreferences(events: notch.files.events, module: .downloads).companionCard()
                default:
                    VStack(alignment: .leading, spacing: 16) {
                        PreferenceRow("Open on the screen with the pointer", detail: "On external displays the companion opens at the top of the screen you are using, even without a notch.") {
                            Toggle("Open on the screen with the pointer", isOn: Binding(get: { notch.followsPointerScreen }, set: { notch.followsPointerScreen = $0 }))
                                .labelsHidden().toggleStyle(WorkspaceSwitchStyle())
                        }
                        Divider()
                        PreferenceRow("Launch greeting", detail: "Your companion drops in, waves hello and settles into the island.") {
                            Toggle("Launch greeting", isOn: $preferences.launchGreeting).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
                        }
                        Divider()
                        PreferenceRow("Sparkle beside the pointer", detail: "Chomp's mint sparkle follows your pointer in every app and glows while he works.") {
                            Toggle("Sparkle beside the pointer", isOn: $preferences.cursorCompanion).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
                        }
                        Divider()
                        PreferenceRow("Introduction language", detail: "English by default. Choose Portuguese for the team's introduction.") {
                            Picker("Introduction language", selection: $preferences.introductionLanguage) {
                                ForEach(CompanionIntroductionLanguage.allCases) { language in Text(language.name).tag(language) }
                            }.labelsHidden().frame(width: 190)
                        }
                    }.companionCard()
                    HStack(spacing: 14) {
                        AgentDisc(persona: .sig, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(en ? "Introduction" : "Apresentação").font(.system(size: 13, weight: .semibold))
                            Text(en ? "Meet the team again, from the start." : "Conheça a equipe de novo, desde o começo.").font(.caption).foregroundStyle(CompanionStyle.muted)
                        }
                        Spacer()
                        Button(en ? "Review introduction" : "Rever apresentação") { preferences.onboardingComplete = false }.buttonStyle(CompanionButtonStyle(compact: true))
                    }.companionCard()
                    Text("You can always open HeyChomp from the menu bar. Close this window to keep it running; choose Quit to stop it.")
                        .font(.caption).foregroundStyle(CompanionStyle.muted)
                }
            case .activation: activationSettings
            case .appearance: appearanceSettings
            case .dynamicIsland:
                IslandLayoutEditor(preferences: preferences, onPreview: { notch.show() })
            case .system:

                SystemMonitorView(monitor: notch.monitor).companionCard()
            case .keepAwake:

                KeepAwakeView(controller: notch.keepAwake).companionCard()
            case .displayPower:

                DisplayPowerView(controller: notch.displayPower, stacked: true).companionCard()
            case .clipboard:

                ClipboardHistoryView(clipboard: notch.clipboard, dismiss: { notch.hide() }).companionCard()
            case .audio:

                AudioControlsView().companionCard()
                VStack(alignment: .leading, spacing: 16) {
                    PreferenceRow("Switch output shortcut", detail: "Cycle through connected outputs from any app.") { ShortcutRecorder(action: .nextOutput) }
                    Text(LocalizedStringKey(activation.audioShortcutStatuses[.nextOutput] ?? "Shortcut off")).font(.caption).foregroundStyle(CompanionStyle.muted)
                    PreferenceRow("Microphone mute shortcut", detail: "Toggle hardware mute on your selected microphone when supported.") { ShortcutRecorder(action: .muteMicrophone) }
                    Text(LocalizedStringKey(activation.audioShortcutStatuses[.muteMicrophone] ?? "Shortcut off")).font(.caption).foregroundStyle(CompanionStyle.muted)
                }.companionCard()
            case .team:
                CompanionTeamPage(language: activation.voiceLanguage, animates: preferences.characterMotion && !preferences.usesReducedMotion, isWorking: { person in
                    notch.agentRoom.localChat.generatingID.flatMap { id in notch.agentRoom.localChat.conversations.first { $0.id == id }?.persona } == person
                }, open: { person in
                    Task { if await notch.agentRoom.localChat.openPersona(person) != nil { notch.agentRoom.page = .chat; viewModel.section = .agentRoom } }
                })
            case .agentRoom:
                WorkspaceConversations(room: notch.agentRoom, chat: notch.agentRoom.localChat)
            case .aiLimits:

                AIUsageOverview(en: en, onOpenRoom: { viewModel.section = .agentRoom })
            case .chompBoard, .ritaBoard, .adaBoard, .ganttBoard, .elinorBoard, .toniBoard:
                if let person = viewModel.section.boardPersona {
                    AgentBoard(persona: person, go: { viewModel.section = $0 }, chat: { person in
                        Task { if await notch.agentRoom.localChat.openPersona(person) != nil { notch.agentRoom.page = .chat; viewModel.section = .agentRoom } }
                    }, speak: { activation.toggleListening() })
                }
            }
        }
        // Places use the full width; a tool reads as one focused column, like a settings pane.
        .frame(maxWidth: [.overview, .aiLimits].contains(viewModel.section) ? .infinity : WorkspaceMetrics.contentWidth, alignment: .leading)
        .modifier(WorkspacePageArrival())
        .padding(WorkspaceMetrics.pageInset)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                CompanionCharacter(size: 36, avatar: preferences.avatar, animates: preferences.characterMotion && !preferences.usesReducedMotion)
                VStack(alignment: .leading, spacing: 3) {
                    Text("HeyChomp").font(.headline).foregroundStyle(Color(nsColor: .labelColor))
                    Text(activation.voiceLanguage.hasPrefix("en") ? "Your quiet companion" : "Seu companheiro de todos os dias").font(WorkspaceTypography.footnote).foregroundStyle(CompanionStyle.muted)
                }
            }.padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 10)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
                TextField(en ? "Search" : "Buscar", text: $sidebarQuery).textFieldStyle(.plain).font(.system(size: 12))
            }
            .padding(.horizontal, 10).frame(height: 28)
            .background(CompanionStyle.edge.opacity(0.06), in: SoftRect())
            .padding(.bottom, 6)
            Group {
                if preview { sidebarNavigation }
                else { ScrollView { sidebarNavigation }.scrollIndicators(.hidden) }
            }.frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(12)
        .frame(width: 220)
        .frame(maxHeight: .infinity)
        .background(CompanionStyle.sidebar)
        .overlay(alignment: .trailing) { Rectangle().fill(CompanionStyle.edge.opacity(0.07)).frame(width: 0.7).allowsHitTesting(false) }
    }

    private var spaceSections: [AppSection] { [.overview, .agentRoom, .team] }

    private var sidebarNavigation: some View {
        let query = sidebarQuery.trimmingCharacters(in: .whitespaces)
        let matches: (AppSection) -> Bool = { query.isEmpty || $0.title(english: en).localizedCaseInsensitiveContains(query) }
        return VStack(alignment: .leading, spacing: 1) {
            Text(en ? "Your space" : "Seu espaço").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(CompanionStyle.muted.opacity(0.8)).padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 3)
            ForEach(spaceSections.filter(matches)) { item in
                sidebarButton(item.title(english: en), section: item, symbol: item.symbol, selected: viewModel.section == item) { viewModel.section = item; sidebarQuery = "" }
            }
            ForEach(AppSection.teamGroups, id: \.0) { person, pages in
                let items = pages.filter(matches)
                if query.isEmpty || !items.isEmpty || person.title.localizedCaseInsensitiveContains(query) {
                    boardRow(person).padding(.top, 10)
                    ForEach(items) { item in
                        sidebarButton(item.title(english: en), section: item, symbol: item.symbol, selected: viewModel.section == item) { viewModel.section = item; sidebarQuery = "" }
                            .padding(.leading, 8)
                    }
                }
            }
        }
    }

    /// A teammate's group header: their small face, name and area. It opens their board.
    private func boardRow(_ person: LocalChatPersona) -> some View {
        let board = AppSection.board(person), selected = viewModel.section == board
        return Button { viewModel.section = board; sidebarQuery = "" } label: {
            HStack(spacing: 8) {
                AgentRingAvatar(persona: person, size: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text(person.title).font(.system(size: 12, weight: .semibold))
                    Text(CompanionTeamCopy.short(person, en: en)).font(.system(size: 10))
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color(nsColor: .labelColor))
            .padding(.horizontal, 6).padding(.vertical, 4)
            .background(selected ? CompanionStyle.edge.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .help(CompanionTeamCopy.long(person, en: en))
        .accessibilityLabel(en ? "\(person.title)'s board, \(CompanionTeamCopy.short(person, en: en))" : "Painel de \(person.title), \(CompanionTeamCopy.short(person, en: en))")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func sidebarButton(_ title: String, section: AppSection, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                // Gelo: monochrome icons; the selected row is a quiet pill.
                Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 18)
                    .foregroundStyle(selected ? CompanionStyle.ink : CompanionStyle.muted)
                Text(title)
                Spacer()
            }
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .foregroundStyle(CompanionStyle.ink)
                .background(selected ? CompanionStyle.edge.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .animation(systemReducedMotion || preferences.usesReducedMotion ? nil : InterfaceMotion.feedback, value: selected)
        }
        .buttonStyle(WorkspaceNavigationStyle())
        .focused($focusedSection, equals: section)
        .focusEffectDisabled()
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(focusedSection == section ? CompanionStyle.accentInk.opacity(0.85) : .clear, lineWidth: 1.5)
                .allowsHitTesting(false)
        }
        .accessibilityLabel(title)
        .accessibilityValue(selected ? (en ? "Selected" : "Selecionado") : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var focusSettings: some View {

        TimerToolsView(onStart: { notch.showIsland() }).companionCard()
        Text("Selecting a mode leaves your clock alone. Start, pause or reset when you choose.").font(.caption).foregroundStyle(CompanionStyle.muted)
    }

    /// Chomp and voice: how he sounds, the voice commands and the keyboard shortcuts.
    @ViewBuilder private var activationSettings: some View {
        CompanionVoiceSettings().companionCard()
        VStack(alignment: .leading, spacing: 18) {
            Label("Voice", systemImage: "waveform").font(.headline)
            PreferenceRow("Voice", detail: "Say “open Safari”, “search for Swift tutorials” or “pesquise receitas”. Hold the voice shortcut to speak, then release to send.") {
                Button(activation.isVoiceBusy ? "Cancel" : "Speak") {
                    if activation.isVoiceBusy { activation.cancelVoiceCommand() }
                    else { activation.toggleListening() }
                }.buttonStyle(CompanionButtonStyle()).focusEffectDisabled()
            }
            PreferenceRow("Speech language", detail: "Choose the language for your commands and Chomp’s replies.") {
                if preview { Text(activation.voiceLanguage == "pt_BR" ? "Português" : "English").font(.callout).padding(9).background(CompanionStyle.edge.opacity(0.08), in: RoundedRectangle(cornerRadius: 9)) }
                else { Picker("Speech language", selection: $activation.voiceLanguage) {
                    Text("English").tag("en_US")
                    Text("Português").tag("pt_BR")
                }.labelsHidden().frame(width: 140) }
            }
            PreferenceRow("Conversation", detail: "Keep the microphone on for a conversation. You can interrupt Chomp; Stop ends listening. Hold-to-talk remains available separately.") {
                Button(activation.isConversing ? "Stop conversation" : "Start conversation") { activation.toggleConversation() }
                    .buttonStyle(CompanionButtonStyle(primary: activation.isConversing))
            }
            if activation.isConversing {
                Label(LocalizedStringKey(activation.conversation.status), systemImage: "mic.fill").font(.caption).foregroundStyle(CompanionStyle.accent)
            } else if !activation.conversation.status.isEmpty {
                Text(LocalizedStringKey(activation.conversation.status)).font(.caption).foregroundStyle(CompanionStyle.muted)
            }
            Text(LocalizedStringKey(activation.voiceStatus)).font(.caption).foregroundStyle(CompanionStyle.muted).frame(maxWidth: .infinity, alignment: .leading)
            if let settings = activation.voicePermissionSettingsURL {
                Button("Open voice permission") { NSWorkspace.shared.open(settings) }
                    .buttonStyle(CompanionButtonStyle(compact: true))
            }
            if !activation.transcript.isEmpty {
                Text("“\(activation.transcript)”").frame(maxWidth: .infinity, alignment: .leading)
            }
        }.companionCard()
        VStack(alignment: .leading, spacing: 18) {
            Label("Keyboard", systemImage: "keyboard").font(.headline)
            PreferenceRow("Companion shortcut", detail: "Record any key combination to reveal HeyChomp.") { ShortcutRecorder(action: .companion) }
            Text(activation.shortcutStatus).font(.caption).foregroundStyle(CompanionStyle.muted).frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            PreferenceRow("Voice shortcut", detail: "Hold your shortcut to speak. Release it to send your request.") { ShortcutRecorder(action: .voice) }
            Text(activation.voiceShortcutStatus).font(.caption).foregroundStyle(CompanionStyle.muted).frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            PreferenceRow("Clipboard shortcut", detail: "Find a saved copy from any app, even after closing this window.") { ShortcutRecorder(action: .clipboard) }
            Text(activation.clipboardShortcutStatus).font(.caption).foregroundStyle(CompanionStyle.muted).frame(maxWidth: .infinity, alignment: .leading)
            if activation.voiceShortcut?.isModifierOnly == true {
                Button("Use Control + Option + V") { activation.setShortcut(.voice, for: .voice) }
                    .buttonStyle(.plain).focusEffectDisabled().font(.caption)
                Text("A shortcut with a key works across apps without keyboard monitoring access.")
                    .font(.caption).foregroundStyle(CompanionStyle.muted)
            }
            Text("Close this window to keep HeyChomp and its shortcuts in the menu bar. Choose Quit to stop the app.")
                .font(.caption).foregroundStyle(CompanionStyle.muted)
            HStack {
                if let date = activation.lastShortcutActivation {
                    Text("Last received at \(date.formatted(date: .omitted, time: .shortened)) · \(activation.lastShortcutSource)").font(.caption).foregroundStyle(CompanionStyle.muted)
                }
                Spacer()
                Button("Restore shortcuts") { activation.recoverShortcuts() }.buttonStyle(.plain).focusEffectDisabled().font(.caption)
            }
            if activation.recordingShortcut != nil {
                Text("Press your combination. Release modifier-only keys to save. Escape cancels.").font(.caption).foregroundStyle(CompanionStyle.accentInk)
            }
            if activation.needsShortcutPermission {
                Button("Allow modifier shortcuts in other apps") { activation.enableModifierShortcuts() }.buttonStyle(CompanionButtonStyle()).focusEffectDisabled()
            }
        }.companionCard()
    }

    /// Mouse, trackpad and keyboard helpers (Vorssaint-style controls).
    @ViewBuilder private var inputSettings: some View {
        if ParkedFeatures.visible || notch.scrollInput.options.enabled || notch.scrollInput.pointerAcceleration.enabled || notch.scrollInput.savedOriginalScaling != nil {
            ScrollInputSettings(controller: notch.scrollInput).companionCard()
        }
        if ParkedFeatures.visible || notch.mouseButtons.options.navigation || notch.mouseButtons.options.custom { MouseButtonsSettingsView(controller: notch.mouseButtons).companionCard() }
        InputGuardsSettingsView(controller: notch.inputGuards).companionCard()
        if ParkedFeatures.visible || notch.middleClick.isEnabled { MiddleClickSettings(controller: notch.middleClick).companionCard() }
        VStack(alignment: .leading, spacing: 18) {
            Label("Finder file shortcuts", systemImage: "folder").font(.headline)
            Text("Optional, off by default. Active only while Finder is in front. Moves and renames still need your review and confirmation.").font(.caption).foregroundStyle(CompanionStyle.muted)
            ForEach(ShortcutAction.finderActions) { action in
                PreferenceRow(action.title, detail: action == .finderRename ? "Record F2 or your own keys. Select one file in Finder." : "Prepare the selected files, then review the current Finder destination.") { ShortcutRecorder(action: action) }
                Text(LocalizedStringKey(activation.fileShortcutStatuses[action] ?? "Shortcut off")).font(.caption).foregroundStyle(CompanionStyle.muted)
            }
        }.companionCard()
        if ParkedFeatures.visible || preferences.impactsEnabled { VStack(alignment: .leading, spacing: 18) {
            Label("Impact gestures", systemImage: "hand.tap").font(.headline)
            PreferenceRow("Impact gestures", detail: "An optional physical way to open or control focus.") {
                Toggle("Impact gestures", isOn: $preferences.impactsEnabled).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }
            if preferences.impactsEnabled {
                ImpactActionPicker(title: "One impact", selection: $gestures.singleImpactAction)
                ImpactActionPicker(title: "Two impacts", selection: $gestures.doubleImpactAction)
                ImpactActionPicker(title: "Three impacts", selection: $gestures.tripleImpactAction)
                Text(sensor.isRunning ? "Impact gestures are active" : "Impact gestures are unavailable on this Mac")
                    .font(.caption).foregroundStyle(CompanionStyle.muted)
            }
        }.companionCard() }
    }

    @ViewBuilder private var islandHoverSettings: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("Island", systemImage: "rectangle.topthird.inset.filled").font(.headline)
            PreferenceRow("Island hover feedback", detail: "Your companion reacts on hover. Click to open the island.") {
                Toggle("Island hover feedback", isOn: $preferences.hoverEnabled).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }
        }.companionCard()
    }

    @ViewBuilder private var appearanceSettings: some View {

        VStack(alignment: .leading, spacing: 18) {
            // One look only (01/12): plain black with glass panels. No light mode, no theme picker.
            Label("Liquid Glass", systemImage: "sparkles").font(.headline)
            Text("Optional translucent panels. Reduce Transparency always takes priority.").font(.caption).foregroundStyle(CompanionStyle.muted)
            PreferenceRow("Other windows and panels", detail: "Main app, menu-bar panel and data sheets.") {
                Toggle("Glass in other windows and panels", isOn: $preferences.windowGlass).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }
            PreferenceRow("Dynamic Island", detail: "Expanded island only; the compact notch always stays black.") {
                Toggle("Glass in Dynamic Island", isOn: $preferences.islandGlass).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }
        }.companionCard()
        VStack(spacing: 20) {
            PreferenceRow("Compact active timer", detail: "Keep remaining time and controls close together.") {
                Toggle("Compact active timer", isOn: $preferences.compactTimer).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }
            Divider()
            PreferenceRow("Character motion", detail: "Use restrained expressions during focus and voice.") {
                Toggle("Character motion", isOn: $preferences.characterMotion).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }
            Divider()
            PreferenceRow("Reduce Motion", detail: "Limit animation. macOS Reduce Motion is always respected.") {
                Toggle("Reduce Motion", isOn: $preferences.reduceMotion).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }
        }.companionCard()
    }
}

private struct CompanionVoiceSettings: View {
    @EnvironmentObject private var preferences: CompanionPreferences
    @EnvironmentObject private var activation: ActivationController
    @Environment(\.islandPreview) private var isPreview
    @StateObject private var previewVoice = SigVoiceSynthesizer(playsHardwareAudio: true)
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("Voz do Chomp", systemImage: "speaker.wave.2").font(.headline)
            PreferenceRow("Respostas em áudio", detail: "Ouça as respostas do seu companheiro.") {
                Toggle("Respostas em áudio", isOn: $preferences.speechConfiguration.enabled)
                    .labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }
            voiceSlider("Velocidade", value: $preferences.speechConfiguration.rate, range: 0.30...0.65,
                        detail: "\(Int(preferences.speechConfiguration.rate / AVSpeechUtteranceDefaultSpeechRate * 100))%")
            voiceSlider("Volume da voz", value: $preferences.speechConfiguration.volume, range: 0...1,
                        detail: "\(Int(preferences.speechConfiguration.volume * 100))%")
            HStack(spacing: 12) {
                Button(previewVoice.isSpeaking ? "Parar prévia" : "Ouvir prévia") {
                    if previewVoice.isSpeaking { previewVoice.stop() }
                    else if !isPreview {
                        previewVoice.configuration = preferences.speechConfiguration.normalized
                        previewVoice.speak(activation.voiceLanguage.hasPrefix("en")
                            ? "Leave it with me. I'll explain things calmly and help with your tasks. We can leave the panicking to the bugs."
                            : "Pode deixar comigo. Vou explicar com calma e cuidar das tarefas do app. A parte de entrar em pânico, a gente deixa para os bugs.", language: activation.voiceLanguage.hasPrefix("en") ? "en-US" : "pt-BR")
                    }
                }.buttonStyle(CompanionButtonStyle()).disabled(!preferences.speechConfiguration.enabled)
                Button("Restaurar padrão") {
                    previewVoice.stop()
                    preferences.speechConfiguration = .sieg
                }.buttonStyle(CompanionButtonStyle(compact: true))
            }
            if preferences.speechConfiguration.voiceIdentifier == SigVoiceCatalog.antonio {
                Text("A voz do Chomp acompanha o idioma selecionado. Requer conexão; sem ela, uma voz local assume a resposta.")
                    .font(.caption).foregroundStyle(CompanionStyle.muted)
            }
            if let issue = previewVoice.lastPlaybackIssue {
                Text(issue).font(.caption).foregroundStyle(CompanionStyle.muted)
            }
            Text("A voz faz parte da identidade do Chomp. Velocidade e volume são salvos automaticamente.")
                .font(.caption).foregroundStyle(CompanionStyle.muted)
        }
        .onChange(of: preferences.speechConfiguration.enabled) { _, enabled in
            if !enabled { previewVoice.stop() }
        }
        .onDisappear { previewVoice.stop() }
    }

    private func voiceSlider(_ title: String, value: Binding<Float>, range: ClosedRange<Float>, detail: String) -> some View {
        HStack(spacing: 16) {
            Text(LocalizedStringKey(title)).font(.callout.weight(.semibold)).frame(width: 115, alignment: .leading)
            Slider(value: value, in: range).accessibilityLabel(title)
            Text(LocalizedStringKey(detail)).font(.caption).monospacedDigit().foregroundStyle(CompanionStyle.muted)
                .frame(width: 82, alignment: .trailing)
        }
    }
}

private struct AppearanceThumbnail: View {
    var appearance: AppAppearance
    var body: some View {
        ZStack {
            window(light: appearance != .dark)
            if appearance == .system { window(light: false).mask {
                GeometryReader { geometry in
                    Path { path in
                        path.move(to: CGPoint(x: geometry.size.width, y: 0))
                        path.addLine(to: CGPoint(x: geometry.size.width, y: geometry.size.height))
                        path.addLine(to: CGPoint(x: 0, y: geometry.size.height))
                        path.closeSubpath()
                    }.fill(.white)
                }
            } }
        }.frame(height: 82).clipShape(RoundedRectangle(cornerRadius: 11)).accessibilityHidden(true)
    }
    private func window(light: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) { ForEach([0.5, 0.35, 0.2], id: \.self) { Circle().fill(CompanionStyle.edge.opacity($0)).frame(width: 5, height: 5) }; Spacer() }
                .padding(8).background(light ? Color(white: 0.91) : Color(white: 0.18))
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) { ForEach(0..<3) { _ in Capsule().fill(light ? Color(white: 0.75) : Color(white: 0.38)).frame(height: 3) } }.frame(width: 28)
                VStack(alignment: .leading, spacing: 5) { ForEach(0..<3) { row in Capsule().fill(light ? Color(white: 0.75) : Color(white: 0.38)).frame(width: CGFloat(46 - row * 8), height: 3) } }
                Spacer(minLength: 0)
            }.padding(10).frame(maxWidth: .infinity, maxHeight: .infinity).background(light ? Color.white : Color(white: 0.12))
        }
    }
}



private struct PreferenceRow<Control: View>: View {
    let title: String
    let detail: String
    let control: Control
    init(_ title: String, detail: String, @ViewBuilder control: () -> Control) {
        self.title = title; self.detail = detail; self.control = control()
    }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 24) {
                copy.frame(minWidth: 220, maxWidth: .infinity, alignment: .leading)
                control.fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 14) {
                copy
                control.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }.frame(minHeight: 40)

    }
    private var copy: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(LocalizedStringKey(title)).font(.system(size: 13, weight: .medium))
            Text(LocalizedStringKey(detail)).font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted)
                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
    }

}

private struct ImpactActionPicker: View {
    let title: String
    @Binding var selection: ImpactAction
    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(ImpactAction.allCases) { action in Text(action.title).tag(action) }
        }.pickerStyle(.menu)
    }
}

struct MiddleClickSettings: View {
    @ObservedObject var controller: MiddleClickController
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Three-finger middle click", systemImage: "hand.point.up.left").font(.headline)
                Spacer()
                Toggle("Three-finger middle click", isOn: $controller.isEnabled).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }
            Text("Tap the trackpad with three fingers to press the mouse wheel button. Apps decide what that button does, such as opening a link in a new tab.").font(.caption).foregroundStyle(CompanionStyle.muted)
            if controller.isEnabled {
                Text(controller.status).font(.caption)
                HStack {
                    Button("Allow Accessibility") { controller.allowAccess() }.buttonStyle(CompanionButtonStyle(compact: true))
                    Button("Retry") { controller.configure() }.buttonStyle(CompanionButtonStyle(compact: true))
                }
                Text("Disable conflicting three-finger Look Up or Drag gestures in macOS settings. This optional gesture depends on trackpad support.").font(.caption2).foregroundStyle(CompanionStyle.muted)
            }
        }
    }
}


private struct ScrollInputSettings: View {
    @ObservedObject var controller: ScrollInputController
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Scrolling & Pointer").font(.headline)
            PreferenceRow("Invert scrolling", detail: "Reverse both scroll axes.") {
                Toggle("Invert scrolling", isOn: $controller.options.inverted).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }
            PreferenceRow("Horizontal scrolling", detail: "Hold a modifier to redirect vertical scrolling sideways.") {
                Toggle("Horizontal scrolling", isOn: $controller.options.horizontal).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }
            if controller.options.horizontal {
                Picker("Scroll modifier", selection: $controller.options.modifier) {
                    ForEach(ScrollModifier.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
            }
            PreferenceRow("Linear wheel scrolling", detail: "Use a constant step per wheel notch without OS scroll acceleration.") {
                Toggle("Linear wheel scrolling", isOn: $controller.options.linear).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }
            PreferenceRow("Smooth wheel scrolling", detail: "Add proportional sub-line pixel steps to discrete mouse wheels.") {
                Toggle("Smooth wheel scrolling", isOn: $controller.options.smooth).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }
            if controller.options.wheelCurveEnabled {
                Stepper("Wheel step: \(controller.options.clampedStepPixels) px", value: $controller.options.stepPixels, in: ScrollOptions.stepRange, step: 4)
                    .font(.caption)
            }
            if controller.options.enabled {
                PreferenceRow("Include trackpad and smooth-scroll mice", detail: "Turn this on to apply inversion and horizontal scrolling to your MacBook trackpad or a smooth-scroll mouse.") {
                    Toggle("Include trackpad and smooth-scroll mice", isOn: $controller.options.affectsContinuous).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
                }
                Text(controller.status).font(.caption).foregroundStyle(CompanionStyle.muted)
                if let hint = controller.inputHint { Text(hint).font(.caption).foregroundStyle(CompanionStyle.accentInk) }
                HStack {
                    Button("Open Accessibility settings") { controller.allowAccess() }.buttonStyle(CompanionButtonStyle(compact: true))
                    Button("Retry") { controller.configure() }.buttonStyle(CompanionButtonStyle(compact: true))
                }
                Button("Locate this copy of HeyChomp") { AccessibilityAccess.revealRunningApp() }.font(.caption)
                Text("Enable this copy of HeyChomp in macOS Privacy & Security, then return and click Retry.").font(.caption).foregroundStyle(CompanionStyle.muted)
            }
            Divider()
            PreferenceRow("Mouse acceleration", detail: "Customize or flatten macOS mouse pointer acceleration with automatic restore.") {
                Toggle("Mouse acceleration", isOn: $controller.pointerAcceleration.enabled).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }
            if controller.pointerAcceleration.enabled {
                PreferenceRow("Flat 1:1 pointer curve", detail: "Disable pointer acceleration curve while keeping your original Mac value backed up.") {
                    Toggle("Flat 1:1 pointer curve", isOn: $controller.pointerAcceleration.flatCurve).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
                }
                if !controller.pointerAcceleration.flatCurve {
                    HStack {
                        Text(String(format: "Acceleration: %.2fx", controller.pointerAcceleration.clampedSpeed)).font(.caption)
                        Slider(value: $controller.pointerAcceleration.speed, in: PointerAccelerationOptions.speedRange, step: 0.25)
                    }
                }
            }
            Text(controller.accelerationStatus).font(.caption).foregroundStyle(CompanionStyle.muted)
            if controller.savedOriginalScaling != nil {
                Button("Restore original Mac acceleration") { controller.restoreOriginalAcceleration() }
                    .buttonStyle(CompanionButtonStyle(compact: true))
            }
        }
    }
}


private struct WorkspaceNavigationStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(RoundedRectangle(cornerRadius: 10))
            .background(CompanionStyle.edge.opacity(hovered && enabled ? 0.035 : 0), in: RoundedRectangle(cornerRadius: 10))
            .opacity(configuration.isPressed ? 0.70 : 1)
            .animation(InterfaceMotion.feedback, value: hovered)
            .onHover { hovered = $0 }
    }
}

private struct RitaNudgeSettings: View {
    @ObservedObject var nudges: RitaStandNudges
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                AvatarView(persona: .rita, size: 24).padding(-6)
                Text("Stand-up reminders").font(WorkspaceTypography.section)
                Spacer()
                Toggle("Stand-up reminders", isOn: $nudges.enabled).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }
            Stepper(value: $nudges.thresholdMinutes, in: 20...120, step: 5) {
                Text("Remind me after \(nudges.thresholdMinutes) min of continuous use")
            }.disabled(!nudges.enabled)
            Text("Rita reads only how long it has been since your last keyboard or mouse input on this Mac. A 5-minute pause counts as a break.")
                .font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted)
        }
    }
}

/// Biblioteca: one native tab bar (results, shelf, downloads, file helpers) over a calm,
/// Finder-like content area. Toni's character appears only in the empty state.
private struct LibraryPage: View {
    enum Tab: Hashable { case results, shelf, downloads, helpers }
    @ObservedObject var files: FilesViewModel
    @ObservedObject var artifacts: CompanionArtifactLibrary
    let language: String
    let openSource: (CompanionArtifact) -> Bool
    @AppStorage("library.tab") private var tabName = "results"
    @Environment(\.islandPreview) private var preview
    private var en: Bool { language.hasPrefix("en") }
    private var tab: Tab {
        switch tabName { case "shelf": .shelf; case "downloads": .downloads; case "helpers": .helpers; default: .results }
    }
    private func title(_ tab: Tab) -> String {
        switch tab {
        case .results: en ? "Results" : "Resultados"
        case .shelf: en ? "Shelf" : "Prateleira"
        case .downloads: en ? "Downloads" : "Downloads"
        case .helpers: en ? "Utilities" : "Utilitários"
        }
    }
    private func name(_ tab: Tab) -> String {
        switch tab { case .results: "results"; case .shelf: "shelf"; case .downloads: "downloads"; case .helpers: "helpers" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Picker(en ? "Library section" : "Seção da biblioteca", selection: Binding(get: { tab }, set: { select($0) })) {
                ForEach([Tab.results, .shelf, .downloads, .helpers], id: \.self) { Text(title($0)).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .frame(maxWidth: .infinity, alignment: .center)
            switch tab {
            case .results:
                CompanionArtifactShelf(library: artifacts, language: language, openSource: openSource, showsHeader: false)
            default:
                FilesView(model: files, showsChrome: false)
            }
        }
        .onAppear { select(tab) }
    }

    private func select(_ new: Tab) {
        tabName = name(new)
        switch new {
        case .shelf: files.page = .shelf
        case .downloads: files.page = .downloads
        case .helpers: files.page = .helpers
        case .results: break
        }
    }
}

/// Tool page header: a quiet card with the page's title, and the teammate who looks after
/// the tool peeking over its edge (the same signature as the island and the Today page).
private struct ToolPageHeading: View {
    let title: String
    let subtitle: String
    let owner: LocalChatPersona
    let en: Bool
    let animates: Bool
    /// A page title in the dashboard's language: large and thin, a grey line under it and,
    /// on the right, a glass chip with the owner's face (their colour only in the ring).
    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 44, weight: .thin)).foregroundStyle(CompanionStyle.ink).lineLimit(1).minimumScaleFactor(0.7)
                Text(subtitle).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                AgentRingAvatar(persona: owner, size: 28)
                Text(en ? "With \(owner.title)" : "Com \(owner.title == "Rita" || owner.title == "Ada" || owner.title == "Elinor" ? "a" : "o") \(owner.title)")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(CompanionStyle.ink)
            }
            .padding(.leading, 5).padding(.trailing, 14).frame(height: 38)
            .glassPanel(radius: 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 4)
        .cascade(0)
    }
}

/// The sections of Ajustes, as a row of tabs.
private struct SettingsSectionBar: View {
    @Binding var selection: String
    let en: Bool
    private var items: [(String, String, String)] {
        [("general", en ? "General" : "Geral", "gearshape"),
         ("voice", en ? "Chomp and voice" : "Chomp e voz", "waveform"),
         ("appearance", en ? "Appearance" : "Aparência", "paintbrush"),
         ("widget", en ? "Widget" : "Widget", "rectangle.topthird.inset.filled"),
         ("input", en ? "Keyboard" : "Teclado", "keyboard"),
         ("models", en ? "AI models" : "Modelos de IA", "cpu"),
         ("alerts", en ? "Alerts" : "Avisos", "bell"),
         ("account", en ? "Account" : "Conta", "person.crop.circle")]
    }
    var body: some View {
        // All tabs in one row when they fit; otherwise a row that scrolls with no visible bar.
        ViewThatFits(in: .horizontal) {
            tabs
            ScrollView(.horizontal) { tabs }.scrollIndicators(.never)
        }
    }
    private var tabs: some View {
            HStack(spacing: 6) {
                ForEach(items, id: \.0) { id, title, symbol in
                    let on = selection == id
                    Button { selection = id } label: {
                        Label(title, systemImage: symbol).font(.system(size: 12, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? CompanionStyle.ink : CompanionStyle.ink.opacity(0.7))
                            .padding(.horizontal, 12).frame(height: 30)
                            .background(on ? Color.white.opacity(0.16) : Color.white.opacity(0.05), in: SoftRect())
                            .overlay { SoftRect().strokeBorder(Color.white.opacity(on ? 0.18 : 0.06), lineWidth: 1) }
                            .contentShape(SoftRect())
                    }.buttonStyle(.plain).focusEffectDisabled()
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                }
            }
    }
}

// MARK: - Floating shell (01/12, reference "Pinea")

/// The sidebar: a floating glass column with the logo, four places, the team's faces and a
/// collapse control. The selected place is a lighter glass pill that slides between rows.
/// "Ferramentas" opens a glass submenu beside the column.
struct DashSidebar: View {
    @Binding var section: AppSection
    @Binding var expanded: Bool
    let en: Bool
    let animates: Bool
    @Namespace private var pill
    @State private var toolsOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let toolPages: [AppSection] = AppSection.tools
    private var motion: Animation { reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.42, bounce: 0.18) }
    private var selectedPlace: String {
        switch section {
        case .overview: "today"
        case .agentRoom: "chats"
        case .settings, .activation, .appearance, .dynamicIsland: "settings"
        case _ where section.boardPersona != nil: "team"
        default: "tools"
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.10))
                    .frame(width: 32, height: 32)
                    .overlay { CompanionCharacter(size: 24, avatar: LocalChatPersona.sig.avatar, animates: animates) }
                if expanded { Text("HeyChomp").font(.system(size: 17, weight: .semibold)).foregroundStyle(CompanionStyle.ink).transition(.opacity) }
            }
            .padding(.horizontal, 8).padding(.bottom, 14)
            row("today", title: en ? "Today" : "Hoje", symbol: "square.grid.2x2", shortcut: "⌘1") { section = .overview }
            row("chats", title: en ? "Conversations" : "Conversas", symbol: "bubble.left", shortcut: "⌘2") { section = .agentRoom }
            row("tools", title: en ? "Tools" : "Ferramentas", symbol: "wrench.and.screwdriver", chevron: true) {
                withAnimation(motion) { if !expanded { expanded = true; toolsOpen = true } else { toolsOpen.toggle() } }
            }
            // The tools open inside the column, under their item: nothing covers the page.
            if toolsOpen && expanded {
                // Só o tamanho dos itens: uma altura máxima sozinha deixava um buraco antes de Ajustes.
                ScrollView { toolsMenu }.scrollIndicators(.hidden).frame(height: min(CGFloat(Self.toolPages.count) * 31, 360))
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
            }
            row("settings", title: en ? "Settings" : "Ajustes", symbol: "gearshape", shortcut: "⌘4") { section = .settings }
            Spacer(minLength: 20)
            if expanded {
                Text(en ? "TEAM" : "EQUIPE").font(.system(size: 10, weight: .medium)).tracking(1.4).foregroundStyle(CompanionStyle.muted).padding(.leading, 10)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(expanded ? 50 : 40), spacing: 6), count: expanded ? 3 : 1), alignment: .leading, spacing: 8) {
                ForEach([LocalChatPersona.sig, .rita, .ada, .gantt, .elinor, .toni], id: \.self) { person in
                    Button { section = .board(person) } label: {
                        AgentRingAvatar(persona: person, size: expanded ? 40 : 34)
                            .opacity(section.boardPersona == person || section.boardPersona == nil ? 1 : 0.55)
                    }
                    .buttonStyle(PressScale()).focusEffectDisabled()
                    .help(person.title).accessibilityLabel(person.title)
                }
            }.padding(.horizontal, 4)
            Button { withAnimation(motion) { expanded.toggle(); toolsOpen = false } } label: {
                Image(systemName: "sidebar.left").font(.system(size: 13, weight: .medium)).foregroundStyle(CompanionStyle.muted)
                    .frame(width: 34, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(PressScale()).focusEffectDisabled().padding(.top, 8).padding(.leading, 5)
            .help(expanded ? (en ? "Collapse sidebar" : "Recolher barra lateral") : (en ? "Expand sidebar" : "Expandir barra lateral"))
        }
        .padding(10)
        .frame(width: expanded ? 216 : 64, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .glassPanel(radius: 24, live: true)
        .animation(motion, value: selectedPlace)
        .onAppear { if selectedPlace == "tools" { toolsOpen = true } }
    }

    private func row(_ id: String, title: String, symbol: String, shortcut: String? = nil, chevron: Bool = false, action: @escaping () -> Void) -> some View {
        let on = selectedPlace == id || (id == "tools" && toolsOpen)
        return Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 15, weight: .regular)).frame(width: 22)
                if expanded { Text(title).font(.system(size: 14)).lineLimit(1).transition(.opacity) }
                Spacer(minLength: 0)
                if chevron && expanded {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(CompanionStyle.muted)
                        .rotationEffect(.degrees(toolsOpen ? 90 : 0))
                }
            }
            .foregroundStyle(on ? CompanionStyle.ink : CompanionStyle.ink.opacity(0.72))
            .padding(.horizontal, 11).frame(height: 40)
            .background {
                if selectedPlace == id {
                    SoftRect().fill(Color.white.opacity(0.16))
                        .overlay { SoftRect().strokeBorder(Color.white.opacity(0.18), lineWidth: 1) }
                        .matchedGeometryEffect(id: "pill", in: pill)
                }
            }
            .contentShape(SoftRect())
        }
        .buttonStyle(PressScale()).focusEffectDisabled()
        .help(shortcut.map { "\(title)  \($0)" } ?? title).accessibilityLabel(title)
        .accessibilityAddTraits(selectedPlace == id ? [.isButton, .isSelected] : .isButton)
    }

    private var toolsMenu: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Self.toolPages) { page in
                Button { section = page } label: {
                    HStack(spacing: 10) {
                        Image(systemName: page.symbol).font(.system(size: 12)).frame(width: 18).foregroundStyle(section == page ? CompanionStyle.ink : CompanionStyle.muted)
                        Text(page.title(english: en)).font(.system(size: 13)).foregroundStyle(section == page ? CompanionStyle.ink : CompanionStyle.ink.opacity(0.75)).lineLimit(1)
                        Spacer(minLength: 4)
                        if page == .aiLimits { Text("⌘3").font(.system(size: 10)).foregroundStyle(CompanionStyle.muted) }
                    }
                    .padding(.leading, 22).padding(.trailing, 10).frame(height: 30)
                    .background(section == page ? Color.white.opacity(0.10) : .clear, in: SoftRect())
                    .contentShape(SoftRect())
                }.buttonStyle(PressScale()).focusEffectDisabled()
            }
        }
    }
}

/// The floating top bar: search on the left; weather and time, the bell and the person on the right.
struct DashTopBar: View {
    let en: Bool
    var animates = true
    @Binding var search: String
    let submit: () -> Void
    @ObservedObject var tasks: CompanionTaskJournal
    let profile: () -> Void
    let openPalette: () -> Void
    @State private var activityOpen = false
    // Stale-while-revalidate: the last reading shows at once, a fresh one replaces it.
    @AppStorage("dash.weather.temperature") private var savedTemperature: Double = .nan
    @AppStorage("dash.weather.symbol") private var savedSymbol = ""
    @AppStorage("companion.userName") private var userName = ""
    @AppStorage("companion.userRole") private var userRole = ""
    @Environment(\.islandPreview) private var preview
    @State private var weather: VoiceWeatherObservation?
    @State private var weatherOpen = false
    @State private var weatherHover: Task<Void, Never>?
    private var city: String {
        TimeZone.current.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? ""
    }
    private var initials: String {
        PersonInitials.text(userName) ?? "?"
    }
    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                TextField(en ? "Search pages or ask Chomp…" : "Buscar páginas ou pedir ao Chomp…", text: $search)
                    .textFieldStyle(.plain).font(.system(size: 14)).onSubmit(submit)
                Button(action: openPalette) {
                    Text("⌘K").font(.system(size: 11, weight: .medium)).foregroundStyle(CompanionStyle.muted)
                        .padding(.horizontal, 7).frame(height: 22).background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }.buttonStyle(.plain).help(en ? "Command menu  ⌘K" : "Menu de comandos  ⌘K")
            }
            .padding(.horizontal, 16).frame(height: 44).frame(maxWidth: 460)
            .glassPanel(radius: 14, live: true)
            Spacer(minLength: 12)
            Button { weatherHover?.cancel(); weatherOpen.toggle() } label: { TimelineView(.everyMinute) { context in
                HStack(spacing: 6) {
                    let temperature = weather?.temperature ?? savedTemperature
                    if !temperature.isNaN {
                        Image(systemName: weather?.symbol ?? (savedSymbol.isEmpty ? "thermometer.medium" : savedSymbol)).symbolRenderingMode(.hierarchical)
                        Text("\(Int(temperature.rounded()))°").monospacedDigit()
                    }
                    if !city.isEmpty { Text(temperature.isNaN ? city : "· \(city)").foregroundStyle(CompanionStyle.muted) }
                    Text("· " + context.date.formatted(.dateTime.hour().minute())).foregroundStyle(CompanionStyle.muted).monospacedDigit()
                }
                .font(.system(size: 13)).foregroundStyle(CompanionStyle.ink)
                .padding(.horizontal, 14).frame(height: 44).glassPanel(radius: 14, live: true).contentShape(SoftRect())
            } }
            .buttonStyle(PressScale()).focusEffectDisabled()
            .accessibilityHint(en ? "Shows the weather" : "Mostra o clima")
            // Parar o mouse em cima também abre; passar por cima não.
            .onHover { inside in
                weatherHover?.cancel()
                guard inside, !weatherOpen else { return }
                weatherHover = Task { try? await Task.sleep(for: .milliseconds(700)); if !Task.isCancelled { weatherOpen = true } }
            }
            .popover(isPresented: $weatherOpen, arrowEdge: .bottom) { weatherPanel }
            GlassIconButton(symbol: tasks.tasks.contains { $0.state == .running || $0.state == .failed } ? "bell.badge" : "bell", label: en ? "Activity" : "Atividade", size: 44) { activityOpen.toggle() }
                .popover(isPresented: $activityOpen, arrowEdge: .bottom) { activity }
            Button(action: profile) { HStack(spacing: 10) {
                Circle().fill(CompanionStyle.accent)
                    .frame(width: 32, height: 32)
                    .overlay { Text(initials).font(.system(size: 12, weight: .semibold)).foregroundStyle(.black.opacity(0.75)) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(userName.isEmpty ? (en ? "You" : "Você") : userName).font(.system(size: 13, weight: .medium)).foregroundStyle(CompanionStyle.ink)
                    if !userRole.isEmpty { Text(userRole).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted) }
                }
            }
            .padding(.leading, 6).padding(.trailing, 16).frame(height: 44)
            .glassPanel(radius: 14, live: true)
            .contentShape(SoftRect())
            }.buttonStyle(PressScale()).focusEffectDisabled().help(en ? "Settings  ⌘4" : "Ajustes  ⌘4")
        }
        .task { await loadWeather() }
    }

    private func loadWeather() async {
        guard !preview, !city.isEmpty else { return }
        if let weather, Date.now.timeIntervalSince(weather.date) < 1_800 { return }
        let report = try? await VoiceWeatherService().report(to: VoiceWeatherQuery(city: city, future: false), language: en ? "en" : "pt-BR")
        if let observation = report?.observation {
            withAnimation(.smooth) { weather = observation }
            savedTemperature = observation.temperature; savedSymbol = observation.symbol
        }
    }

    /// A mesma cena animada que o widget usa na resposta por voz.
    private var weatherPanel: some View {
        Group {
            if let weather {
                CompanionWeatherScene(observation: weather, language: en ? "en" : "pt-BR", animates: animates)
                    .frame(width: 440)
            } else {
                Text(en ? "Couldn't read the weather. Check your connection." : "Não consegui ler o clima. Confira a conexão.")
                    .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).padding(20)
            }
        }
        .background(.black).preferredColorScheme(.dark)
        .task { await loadWeather() }
    }

    /// The bell: what the team did lately (tasks), newest first.
    private var activity: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(en ? "Activity" : "Atividade").font(.system(size: 15, weight: .medium))
            let recent = Array(tasks.tasks.sorted { $0.updatedAt > $1.updatedAt }.prefix(6))
            if recent.isEmpty { Text(en ? "Nothing new. Requests you give Chomp show up here." : "Nada novo. Os pedidos que você faz ao Chomp aparecem aqui.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
            ForEach(recent) { task in
                HStack(alignment: .top, spacing: 10) {
                    Circle().fill(task.state == .running ? CompanionStyle.accent : task.state == .failed ? CompanionStyle.negative : Color.white.opacity(0.35)).frame(width: 7, height: 7).padding(.top, 5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.request).font(.system(size: 13)).lineLimit(2)
                        Text("\(task.stateTitle(english: en)) · \(task.updatedAt.formatted(.relative(presentation: .named)))").font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
                    }
                }
            }
        }
        .padding(16).frame(width: 320, alignment: .leading)
    }
}

/// "Pergunte ao Chomp": a glass bar floating at the bottom of Hoje (our signature).
struct DashAskBar: View {
    let en: Bool
    let type: () -> Void
    let speak: () -> Void
    @State private var hovered = false
    var body: some View {
        HStack(spacing: 12) {
            CompanionCharacter(size: 26, avatar: LocalChatPersona.sig.avatar, animates: false).frame(width: 30, height: 28)
            Text(en ? "Ask Chomp…" : "Pergunte ao Chomp…").font(.system(size: 15)).foregroundStyle(CompanionStyle.muted)
            Spacer(minLength: 20)
            Text("⌘K").font(.system(size: 11, weight: .medium)).foregroundStyle(CompanionStyle.muted)
                .padding(.horizontal, 7).frame(height: 22).background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            Button(action: speak) {
                Image(systemName: "mic.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(CompanionStyle.accentOnFill)
                    .frame(width: 36, height: 36).background(CompanionStyle.accent, in: Circle())
            }.buttonStyle(PressScale()).focusEffectDisabled().help(en ? "Talk to Chomp" : "Falar com o Chomp")
        }
        .padding(.leading, 12).padding(.trailing, 6).frame(width: 520, height: 50)
        .glassPanel(radius: 16, live: true)
        .shadow(color: .black.opacity(0.6), radius: 24, y: 10)
        .scaleEffect(hovered ? 1.015 : 1)
        .animation(.spring(duration: 0.3, bounce: 0.25), value: hovered)
        .onHover { hovered = $0 }
        .contentShape(SoftRect())
        .onTapGesture(perform: type)
        .help(en ? "Ask Chomp  ⌘K" : "Pergunte ao Chomp  ⌘K")
        .overlay(alignment: .bottom) {
            // App Store 5.1.2: say when words can leave the Mac for an AI model.
            Text(en ? "Messages may be sent to the AI model you chose, outside this Mac." : "As mensagens podem ir para o modelo de IA que você escolheu, fora deste Mac.")
                .font(.system(size: 10)).foregroundStyle(CompanionStyle.muted.opacity(0.8))
                .fixedSize().offset(y: 18)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(en ? "Ask Chomp" : "Pergunte ao Chomp")
    }
}

/// ⌘K: one place to jump to any page or run an action. Typing filters; Return runs the first
/// match, or sends the text to Chomp when nothing matches. Esc closes.
struct CommandPalette: View {
    let en: Bool
    let close: () -> Void
    let go: (AppSection) -> Void
    let ask: (String) -> Void
    let newChat: () -> Void
    let showCompanion: () -> Void
    @State private var query = ""
    @State private var highlighted = 0
    @FocusState private var focused: Bool
    private struct Item: Identifiable { let id: String; let title: String; let symbol: String; let shortcut: String?; let run: () -> Void }
    private var items: [Item] {
        var list: [Item] = [
            Item(id: "new", title: en ? "New conversation with Chomp" : "Nova conversa com o Chomp", symbol: "square.and.pencil", shortcut: nil, run: newChat),
            Item(id: "companion", title: en ? "Show the companion" : "Mostrar o companheiro", symbol: "rectangle.topthird.inset.filled", shortcut: nil, run: showCompanion),
        ]
        list.append(Item(id: "models", title: en ? "AI models and agent access" : "Modelos de IA e acesso dos agentes", symbol: "cpu", shortcut: nil) {
            UserDefaults.standard.set("models", forKey: "settings.tab"); go(.settings)
        })
        let shortcuts: [AppSection: String] = [.overview: "⌘1", .agentRoom: "⌘2", .aiLimits: "⌘3", .settings: "⌘4"]
        for page in [AppSection.overview, .agentRoom, .aiLimits, .settings, .calendar, .focus, .desktop, .displayPower, .keepAwake, .system, .files, .capture, .clipboard, .audio] {
            list.append(Item(id: page.rawValue, title: page.title(english: en), symbol: page.symbol, shortcut: shortcuts[page]) { go(page) })
        }
        for person in [LocalChatPersona.sig, .rita, .ada, .gantt, .elinor, .toni] {
            list.append(Item(id: "board-\(person.rawValue)", title: en ? "\(person.title)'s board" : "Painel de \(person.title)", symbol: "person.crop.circle", shortcut: nil) { go(.board(person)) })
        }
        let text = query.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? list : list.filter { $0.title.localizedCaseInsensitiveContains(text) }
    }
    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.5).ignoresSafeArea().onTapGesture(perform: close)
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(CompanionStyle.muted)
                    TextField(en ? "Go to a page, run an action or ask Chomp…" : "Ir para uma página, fazer uma ação ou pedir ao Chomp…", text: $query)
                        .textFieldStyle(.plain).font(.system(size: 16)).focused($focused)
                        .onSubmit(runHighlighted)
                        .onKeyPress(.downArrow) { highlighted = min(highlighted + 1, max(items.count - 1, 0)); return .handled }
                        .onKeyPress(.upArrow) { highlighted = max(highlighted - 1, 0); return .handled }
                    Text("esc").font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
                }
                .padding(.horizontal, 18).frame(height: 54)
                Divider().overlay(Color.white.opacity(0.08))
                ScrollView {
                    VStack(spacing: 2) {
                        if items.isEmpty {
                            row(Item(id: "ask", title: en ? "Ask Chomp: “\(query)”" : "Pedir ao Chomp: “\(query)”", symbol: "bubble.left", shortcut: "↩") { ask(query) }, on: true)
                        }
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in row(item, on: index == highlighted) }
                    }.padding(8)
                }.frame(maxHeight: 340).scrollIndicators(.hidden)
            }
            .frame(width: 560)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(white: 0.08)))
            .glassPanel(radius: 22)
            .shadow(color: .black.opacity(0.7), radius: 40, y: 20)
            .padding(.top, 120)
        }
        .onAppear { focused = true }
        .onChange(of: query) { _, _ in highlighted = 0 }
    }
    private func runHighlighted() {
        let list = items
        if list.indices.contains(highlighted) { list[highlighted].run() }
        else if !query.trimmingCharacters(in: .whitespaces).isEmpty { ask(query) }
        close()
    }
    private func row(_ item: Item, on: Bool) -> some View {
        Button { item.run(); close() } label: {
            HStack(spacing: 12) {
                Image(systemName: item.symbol).frame(width: 20).foregroundStyle(CompanionStyle.muted)
                Text(item.title).font(.system(size: 14)).foregroundStyle(CompanionStyle.ink)
                Spacer()
                if let shortcut = item.shortcut { Text(shortcut).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted) }
            }
            .padding(.horizontal, 12).frame(height: 38)
            .background(on ? Color.white.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
