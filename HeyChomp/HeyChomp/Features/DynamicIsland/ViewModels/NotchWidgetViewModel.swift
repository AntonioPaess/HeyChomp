import AppKit
import Combine
import SwiftUI

@MainActor
final class NotchWidgetViewModel: ObservableObject {
    @Published private(set) var isVisible = false
    @Published private(set) var isPointerHovering = false
    @Published private(set) var geometry: NotchGeometry = .fallback

    @Published private(set) var presentation: NotchPresentation = .home

    /// Tudo o que as formas da ilha mostram, numa leitura só (ver IslandForms.swift).
    @Published private(set) var snapshot = IslandSnapshot()
    @Published private(set) var peeking = false
    @Published private(set) var quietUntil: Date?
    @Published var pinned = false
    /// O pedido aberto na aba Aprovações; sem escolha, o primeiro da fila.
    @Published var openApproval: String? { didSet { if openApproval != oldValue { screenDidChange() } } }
    @Published var homeTab = IslandHomeTab.now { didSet { if homeTab != oldValue { screenDidChange() } } }
    /// Avisos sozinhos ficam fora das checagens sem janela, a menos que o teste peça.
    var surfacesActivity = false
    let permissions: EnginePermissionCenter
    private(set) lazy var accessory = CompanionAccessory(defaults: preferences.featureDefaults)
    private var finish: IslandFinish?
    private var finishTask: Task<Void, Never>?
    private var snoozeTask: Task<Void, Never>?
    private var snoozedApprovals: Set<String> = []
    private var lastGenerating: String?
    private var lastTaskStates: [UUID: CompanionTaskRecord.State]?
    private var snapshotObservation: AnyCancellable?
    private var activationObservation: AnyCancellable?
    private var restHost: NSView?
    private var floatingAnchor = CGRect.zero
    /// Canto de cima do painel aberto junto do cursor: trocar de página não o tira do lugar.
    private var heldTop: CGPoint?
    private var coversNotch = false
    @Published private(set) var latestCompletion: SessionCompletion?
    private var shownCompletionID: UUID?
    private let managesWindows: Bool
    private let announcementDelay: Duration
    static let pointerExitDelay: Duration = .milliseconds(800)
    static let keyboardRevealDelay: Duration = .seconds(4)
    private let pointerExitDelay: Duration
    private let keyboardRevealDelay: Duration
    private var revealGraceDeadline: ContinuousClock.Instant?
    private var completionTask: Task<Void, Never>?
    private var completionObservation: AnyCancellable?
    let preferences: CompanionPreferences
    private let assistant: AssistantViewModel
    var activation: ActivationController? {
        didSet {
            callObservation = LiveCall.shared.$stage.removeDuplicates().dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in self?.updateSnapshot() }
            activationObservation = activation?.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateSnapshot() }
        }
    }
    var codexUsage: CodexUsageViewModel?
    var aiUsage: AIUsageViewModel?
    let agentRoom: AgentRoomViewModel
    let clipboard: ClipboardViewModel
    let calendar: CalendarViewModel
    let events: CompanionEventCenter
    let files: FilesViewModel
    let fileReception: FileReceptionViewModel
    @Published private(set) var fileReceptionPhase = FileReceptionPhase.idle
    private var fileDragOrigin: (visible: Bool, page: NotchPresentation)?
    private var fileReceiverBounds: CGRect?
    let capture: CaptureViewModel
    private var captureWasVisible = false
    private var capturePreviousPage: NotchPresentation?
    private var captureHidesOverlay = false
    private var capturePendingReveal = false
    let desktop: DesktopController
    let mouseButtons: MouseButtonController
    let inputGuards: InputGuardsController
    let scrollInput: ScrollInputController
    let middleClick: MiddleClickController
    let audio: AudioViewModel
    let monitor: SystemMonitorViewModel
    /// Rita's stand-up nudge: the first real agent nudge (spec "nudge" primitive).
    let ritaNudges = RitaStandNudges()
    private var ritaObservation: AnyCancellable?
    private var lastSurfacedNudge: Date?
    let keepAwake: KeepAwakeViewModel
    let displayPower: DisplayPowerViewModel
    private var weatherObservationCancellable: AnyCancellable?
    private var weatherShownAt: ContinuousClock.Instant?
    private var weatherDismissTask: Task<Void, Never>?
    private var responseObservationCancellable: AnyCancellable?
    private var speechPhaseCancellable: AnyCancellable?
    private var observedResponseHeight: CGFloat = 0
    let spatialAssistant: SpatialAssistantCoordinator
    private var spatialObservation: AnyCancellable?
    @Published private(set) var utilityReaction = UUID()
    private(set) var utilitySucceeded = true
    @Published private(set) var utilityMood = CompanionMood.idle
    private var utilityMoodReset: Task<Void, Never>?
    private var lastMonitorWarning: Date?
    private var activityObservation: AnyCancellable?
    private var roomLayoutObservation: AnyCancellable?
    private var quietPageObservation: AnyCancellable?
    private var panel: NSPanel?
    private var canvas: IslandWindowCanvas<AnyView>?
    private var hoverPanel: HoverZonePanel?
    private var isPointerInsidePanel = false
    private var isPointerInsideHoverZone = false
    private var pointerInsideInteractiveArea: Bool {
        guard managesWindows else { return isPointerInsidePanel || isPointerInsideHoverZone }
        let point = NSEvent.mouseLocation
        return trackingIslandMenu || (!placement.floats && (hoverPanel?.frame.contains(point) ?? false)) || (accessory.frame?.contains(point) ?? false) || (isVisible && cardOnScreen && (panel?.frame.contains(point) ?? false))
    }
    private var lastPointerInside = false
    private var pointerPresenceTask: Task<Void, Never>?
    private var cameraClickMonitor: Any?
    private var hideTask: Task<Void, Never>?
    private var voiceCollapsed = false
    private var callObservation: AnyCancellable?
    /// A chamada aberta pelo atalho mora na ilha; as outras só aparecem na faixa dela.
    var callIsHere: Bool { let call = LiveCall.shared; return call.isLoose && call.phone == nil && call.stage != .idle }
    private var pomodoroObservation: AnyCancellable?
    private var clockObservation: AnyCancellable?
    private var preferencesObservation: AnyCancellable?
    let cursorCompanion = CursorCompanion()
    private var cursorCompanionObservation: AnyCancellable?
    private var speechPreferencesObservation: AnyCancellable?
    private var screenChangeObserver: AnyCancellable?
    private var workspaceObservation: AnyCancellable?
    private var menuObservation: AnyCancellable?
    private var trackingIslandMenu = false
    private var sessionIsActive = true
    private var sessionObservation: AnyCancellable?
    private var overlayLevel: NSWindow.Level = NotchOverlayPolicy.level(fullScreen: false)
    private func refreshOverlayLevel() {
        guard managesWindows else { return }
        coversNotch = foregroundCoversNotchScreen
        overlayLevel = NotchOverlayPolicy.level(fullScreen: coversNotch)
    }

    private var foregroundCoversNotchScreen: Bool {
        guard let screen = notchScreen,
              let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let foreground = NSWorkspace.shared.frontmostApplication,
              foreground.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        let display = CGDisplayBounds(displayID.uint32Value)
        // Window bounds are metadata; no screen image or window contents are read.
        return windows.contains { info in
            guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == foreground.processIdentifier,
                  (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let bounds = info[kCGWindowBounds as String] as? [String: NSNumber],
                  let x = bounds["X"], let y = bounds["Y"], let w = bounds["Width"], let h = bounds["Height"] else { return false }
            return NotchOverlayPolicy.coversDisplay(CGRect(x: x.doubleValue, y: y.doubleValue, width: w.doubleValue, height: h.doubleValue), display: display)
        }
    }

    init(assistant: AssistantViewModel, preferences: CompanionPreferences, audio: AudioViewModel? = nil, monitor: SystemMonitorViewModel? = nil, keepAwake: KeepAwakeViewModel? = nil, displayPower: DisplayPowerViewModel? = nil, clipboard: ClipboardViewModel? = nil, calendar: CalendarViewModel? = nil, events: CompanionEventCenter? = nil, files: FilesViewModel? = nil, capture: CaptureViewModel? = nil, fileReception: FileReceptionViewModel? = nil, agentRoom: AgentRoomViewModel? = nil, voiceGenerator: (any LocalChatGenerating)? = nil, voiceWeather: any VoiceWeatherProviding = VoiceWeatherService(), permissions: EnginePermissionCenter = .shared, spatialContent: (any SpatialContentGenerating)? = nil, managesWindows: Bool = true, announcementDelay: Duration = .seconds(5), pointerExitDelay: Duration = NotchWidgetViewModel.pointerExitDelay, keyboardRevealDelay: Duration = NotchWidgetViewModel.keyboardRevealDelay) {
        self.assistant = assistant
        self.permissions = permissions
        self.surfacesActivity = managesWindows
        self.agentRoom = agentRoom ?? AgentRoomViewModel(services: [:], defaults: preferences.featureDefaults,
            localChat: managesWindows ? .production(defaults: preferences.featureDefaults) : .isolated())
        self.desktop = DesktopController(defaults: preferences.featureDefaults)
        self.mouseButtons = MouseButtonController(defaults: preferences.featureDefaults)
        self.inputGuards = InputGuardsController(defaults: preferences.featureDefaults)
        self.scrollInput = ScrollInputController(defaults: preferences.featureDefaults)
        self.middleClick = MiddleClickController()
        self.audio = audio ?? AudioViewModel()
        self.monitor = monitor ?? SystemMonitorViewModel()
        self.keepAwake = keepAwake ?? KeepAwakeViewModel()
        self.displayPower = displayPower ?? DisplayPowerViewModel()
        self.clipboard = clipboard ?? ClipboardViewModel(monitorsSystem: managesWindows)
        self.calendar = calendar ?? CalendarViewModel(observesSystem: managesWindows)
        let taskEvents = events ?? CompanionEventCenter(defaults: preferences.featureDefaults, notifier: managesWindows ? LocalCompanionTaskNotifier() : SilentCompanionTaskNotifier())
        self.events = taskEvents
        self.files = files ?? FilesViewModel(defaults: preferences.featureDefaults, events: taskEvents, store: managesWindows ? LocalFilesStore() : MemoryFilesStore(),
                                            observer: managesWindows ? nil : InactiveFolderObserver(), observesSystem: managesWindows)
        self.fileReception = fileReception ?? FileReceptionViewModel(files: self.files, shouldAnimate: { preferences.characterMotion && !preferences.usesReducedMotion })
        self.capture = capture ?? CaptureViewModel(events: taskEvents, backend: managesWindows ? MacCaptureBackend() : OfflineCaptureBackend(),
                                                  sampler: managesWindows ? MacColorSampler() : InactiveColorSampler(), fileAccess: self.files.access)
        self.spatialAssistant = SpatialAssistantCoordinator(events: taskEvents, localChat: self.agentRoom.localChat, voiceEngine: voiceGenerator, weather: voiceWeather, spatialContent: spatialContent, managesWindows: managesWindows)
        self.preferences = preferences
        self.managesWindows = managesWindows
        self.announcementDelay = announcementDelay
        self.pointerExitDelay = pointerExitDelay
        self.keyboardRevealDelay = keyboardRevealDelay
        self.spatialAssistant.overlay.voiceSynthesizer.configuration = preferences.speechConfiguration.normalized
        self.speechPreferencesObservation = preferences.$speechConfiguration
            .map(\.normalized).removeDuplicates()
            .sink { [weak spatialAssistant = self.spatialAssistant] configuration in
                spatialAssistant?.overlay.voiceSynthesizer.configuration = configuration
            }
        self.spatialAssistant.appCommandHandler = { [weak self] command in
            guard let self else { return (tr("O app está sendo encerrado.", "The app is quitting."), false) }
            return VoiceAppTools.execute(command, in: self, language: self.spatialAssistant.responseLanguage)
        }
        self.agentRoom.localChat.awakeStatusProvider = { [weak self] in self?.keepAwake }
        self.agentRoom.localChat.artifactLibrary = self.spatialAssistant.artifacts
        self.spatialAssistant.screenInteraction.onOpenWeather = { [weak self] observation in
            guard let self else { return }
            self.spatialAssistant.reopenWeather(observation)
            self.presentation = .home; self.reveal(approachGrace: false)
            self.revealGraceDeadline = .now + .seconds(8); self.scheduleHide(delay: .seconds(8))
        }
        self.spatialAssistant.screenInteraction.onWeatherFinished = { [weak self] in
            self?.scheduleWeatherCollapse()
        }
        self.spatialAssistant.appInformationProvider = { [weak self] question in
            guard let self else { return nil }
            return VoiceAppTools.informationReply(to: question, in: self, language: self.spatialAssistant.responseLanguage)
        }
        self.spatialAssistant.specialistContextProvider = { [weak self] persona in
            guard let self else { return "App is shutting down." }
            return CompanionSpecialistTools.context(persona, in: self, assistant: self.assistant)
        }
        if managesWindows { CalendarTools.live = self.calendar }
        self.spatialAssistant.specialistActionHandler = { [weak self] action in
            guard let self else { return ("App is shutting down.", false) }
            return CompanionSpecialistTools.execute(action, in: self, assistant: self.assistant, language: self.spatialAssistant.responseLanguage)
        }
        self.spatialAssistant.specialistFileReader = { [weak self] name, original in
            guard let self else { return "App is shutting down." }
            return await CompanionSpecialistTools.readChosenFile(name,request:original,in:self)
        }
        self.spatialAssistant.specialistDataProvider = { [weak self] persona, original in
            guard let self else { return "App is shutting down." }
            let snapshot = CompanionSpecialistTools.context(persona,in:self,assistant:self.assistant)
            if persona == .gantt || persona == .toni {
                let names = Set(self.files.shelf.filter{CompanionSpecialistTools.authorizedFile($0.name,request:original)}.map(\.name))
                if names.count == 1, let name = names.first {
                    let content = await CompanionSpecialistTools.readChosenFile(name,request:original,in:self)
                    return content + "\n\n" + snapshot
                }
            }
            return snapshot
        }
        self.weatherObservationCancellable = self.spatialAssistant.$weatherObservation
            .dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
                self?.screenDidChange()
                guard let self else { return }
                self.weatherDismissTask?.cancel(); self.weatherDismissTask = nil
                if self.spatialAssistant.weatherObservation != nil {
                    self.weatherShownAt = .now; self.presentation = .home
                    self.reveal(approachGrace: false); self.hideTask?.cancel()
                    if self.spatialAssistant.screenInteraction.phase == .idle {
                        self.scheduleWeatherCollapse(reopened: self.spatialAssistant.screenInteraction.weatherReceipt == nil)
                    }
                } else { self.weatherShownAt = nil }
            }
        self.responseObservationCancellable = self.spatialAssistant.$response
            .dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.objectWillChange.send()
                let height = self.spatialAssistant.resultCardHeight
                if height != self.observedResponseHeight { self.observedResponseHeight = height; self.screenDidChange() }
            }
        self.speechPhaseCancellable = self.spatialAssistant.screenInteraction.$phase
            .dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in self?.objectWillChange.send() }
        if managesWindows {
            if let screen = Self.selectedScreen() { geometry = NotchGeometry(screen: screen) }
            configureHoverZone()
            screenChangeObserver = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.screenDidChange() }
            let workspace = NSWorkspace.shared.notificationCenter
            workspaceObservation = Publishers.Merge(
                workspace.publisher(for: NSWorkspace.activeSpaceDidChangeNotification),
                workspace.publisher(for: NSWorkspace.didActivateApplicationNotification)
            )
            .debounce(for: .milliseconds(150), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.refreshWorkspacePresence() }
            sessionObservation = Publishers.MergeMany([
                NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.willSleepNotification,
                NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.didWakeNotification
            ].map { workspace.publisher(for: $0) })
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                guard let self else { return }
                if note.name == NSWorkspace.sessionDidResignActiveNotification || note.name == NSWorkspace.willSleepNotification {
                    self.sessionIsActive = false
                    self.activation?.cancelVoiceCommand()
                    self.fileReception.cancel()
                    self.panel?.orderOut(nil)
                    self.refreshResting()
                } else {
                    self.sessionIsActive = true
                    self.refreshWorkspacePresence()
                }
            }
            menuObservation = Publishers.Merge(
                NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification),
                NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)
            ).sink { [weak self] note in
                guard let self else { return }
                if note.name == NSMenu.didBeginTrackingNotification {
                    guard self.isVisible, self.presentation != .island, self.pointerInsideInteractiveArea else { return }
                    self.trackingIslandMenu = true
                } else if self.trackingIslandMenu { self.trackingIslandMenu = false }
                self.updatePointerPresence()
            }
            preferencesObservation = preferences.objectWillChange
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in
                    guard let self, self.sessionIsActive else { return }
                    self.placementMayHaveChanged()
                    self.screenDidChange()
                }
        }
        // As fontes reais das formas: conversas, tarefas, pedidos de permissão, foco e Keep Awake.
        snapshotObservation = Publishers.MergeMany([
            self.agentRoom.localChat.objectWillChange.eraseToAnyPublisher(),
            self.spatialAssistant.taskJournal.objectWillChange.eraseToAnyPublisher(),
            self.spatialAssistant.systemExecutor.objectWillChange.eraseToAnyPublisher(),
            permissions.objectWillChange.eraseToAnyPublisher(),
            self.keepAwake.objectWillChange.eraseToAnyPublisher(),
            self.calendar.objectWillChange.eraseToAnyPublisher(),
            self.ritaNudges.objectWillChange.eraseToAnyPublisher()
        ]).throttle(for: .milliseconds(100), scheduler: RunLoop.main, latest: true).sink { [weak self] _ in self?.updateSnapshot() }
        self.monitor.onReading = { [weak self] reading in
            guard let self else { return }
            let sustained = self.monitor.history.suffix(3).filter { ($0.cpu ?? 0) > 0.9 }.count == 3
            let lowBattery = !reading.onAC && (reading.battery ?? 1) < 0.1
            if (sustained || lowBattery || reading.memoryPressure == "Critical"), self.lastMonitorWarning.map({ Date().timeIntervalSince($0) > 60 }) ?? true {
                self.lastMonitorWarning = Date(); self.reactToUtility(false)
            }
        }
        self.audio.onReaction = { [weak self] success in self?.reactToUtility(success) }
        self.keepAwake.onReaction = { [weak self] success in self?.reactToUtility(success) }
        self.displayPower.onReaction = { [weak self] success in self?.reactToUtility(success) }
        self.events.onEvent = { [weak self] event in
            guard !event.quiet else { return }; self?.reactToUtility(event.kind != .failed)
        }
        self.calendar.onReminderAdded = { [weak taskEvents] reminder in
            taskEvents?.post(.reminderAdded, key: "reminder-added:\(reminder.id)", title: "Reminder kept nearby", detail: reminder.title)
        }
        self.calendar.onNotificationDelivered = { [weak taskEvents] key, title, reminder in
            taskEvents?.post(reminder ? .reminderDue : .calendarDue, key: "due:\(key)", title: reminder ? "Time for your reminder" : "Your next commitment", detail: title)
        }
        self.capture.beforeSelection = { [weak self] in self?.beginCaptureSelection() }
        self.capture.afterSelection = { [weak self] in self?.finishCaptureSelection() }
        self.capture.onSavedImage = { [weak self] url in Task { @MainActor [weak self] in await self?.files.add([url], announce: false) } }
        self.fileReception.onPhaseChange = { [weak self] phase in self?.fileReceptionChanged(phase) }
        self.fileReception.onAbandonDrag = { [weak self] in self?.restoreBeforeFileDrag() }
        roomLayoutObservation = self.agentRoom.$page
            .combineLatest(self.agentRoom.localChat.$conversations.map { $0.count > 2 }.removeDuplicates())
            .dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in
            guard let self, self.presentation == .agentRoom else { return }
            self.screenDidChange()
        }
        // Clipboard and Audio shrink to their content while they have nothing to list.
        quietPageObservation = self.clipboard.$isEnabled.combineLatest(self.clipboard.$entries.map(\.isEmpty))
            .map { !$0 && $1 }
            .combineLatest(self.audio.$state.map(\.apps.isEmpty))
            .removeDuplicates { $0.0 == $1.0 && $0.1 == $1.1 }
            .dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in
                guard let self, self.presentation == .clipboard || self.presentation == .audio else { return }
                self.screenDidChange()
            }
        // A saved completion is context, never a new announcement on launch.
        latestCompletion = assistant.completionNotice
        shownCompletionID = assistant.completionNotice?.id
        completionObservation = assistant.$completionNotice.compactMap { $0 }
            .receive(on: RunLoop.main)
            .sink { [weak self] notice in self?.presentCompletion(notice) }
        pomodoroObservation = assistant.$pomodoroPhase
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] phase in
                self?.handlePomodoroPhaseChange(phase)
            }
        clockObservation = assistant.utilityClock.$phase.dropFirst().receive(on: RunLoop.main).sink { [weak self] phase in
            guard let self, phase == self.assistant.utilityClock.phase else { return }
            // A clock tick never changes the user's open page.
            if phase == .completed && self.presentation == .island {
                self.assistant.selectTimerMode(.timer)
                self.presentation = .timer
                self.reveal(approachGrace: false)
                self.scheduleHide(delay: self.announcementDelay)
            } else if !self.isVisible && self.assistant.hasTimerActivity { self.showIsland() }
            else if self.presentation == .island && !self.hasIslandActivity { self.dismissPanel() }
        }
    }

    func toggle() {
        isVisible && presentation != .island ? hide() : show()
    }

    func clickIsland() {
        if isVisible && presentation != .island { hide() }
        else { showCurrentTask() }
    }

    // Every normal reveal returns to the companion. Timer tools are explicit.
    func show() {
        voiceCollapsed = false
        presentation = .home
        reveal()
    }

    func showCurrentTask() {
        if activation?.isVoiceBusy == true || (voiceCollapsed && activation?.voicePresented == true) { showVoice(resetCollapse: true); return }
        peeking = false
        updateSnapshot()
        if let finish, let chat = finish.conversationID { clearFinish(); openChat(chat); return }
        if snapshot.isBusy { homeTab = snapshot.approvals.count > 1 ? .approvals : .now; presentation = .home }
        else if assistant.hasTimerActivity { assistant.selectTimerMode(assistant.activeTimerMode); presentation = .timer }
        else { presentation = .home }
        reveal()
    }

    func showIsland() {
        updateSnapshot()
        guard hasIslandActivity else { dismissPanel(); return }
        presentation = .island
        reveal()
    }

    /// Design previews and QA only: show the closed island even when nothing is running,
    /// so every compact state can be inspected side by side.
    func presentCompactForPreview() { presentation = .island }

    func restoreSessionPresence() { if hasIslandActivity { showIsland() } }

    func observeAIActivity() {
        activityObservation = aiUsage?.$analytics.receive(on: RunLoop.main).sink { [weak self] analytics in
            guard let self else { return }
            if !analytics.work.isEmpty && !self.isVisible { self.showIsland() }
            else { self.updateSnapshot(); if analytics.work.isEmpty && !self.hasIslandActivity && self.presentation == .island { self.dismissPanel() } }
        }
    }

    func showTimer() {
        if assistant.hasTimerActivity { assistant.selectTimerMode(assistant.activeTimerMode) }
        presentation = .timer; reveal()
    }

    func showFocusSetup() {
        assistant.selectTimerMode(.pomodoro)
        presentation = .focusSetup
        reveal()
    }

    func showTools() {
        presentation = .tools
        reveal()
    }

    func showAILimits() {
        presentation = .aiLimits
        reveal()
    }

    func showCalendar() { calendar.prepare(); presentation = .calendar; reveal() }
    func showFiles(downloads: Bool = false) { clipboard.preparePasteTarget(); files.page = downloads ? .downloads : .shelf; presentation = .files; reveal() }
    func showCapture() { presentation = .capture; reveal() }
    func enterFileDrag(sequence: Int, point: CGPoint) -> Bool {
        guard sessionIsActive, !captureHidesOverlay, activation?.isVoiceBusy != true else { return false }
        if fileReceptionPhase != .hovering {
            fileDragOrigin = (isVisible, presentation)
            presentation = .home
        }
        fileReception.enter(sequence: sequence, position: normalizedDropPoint(point))
        reveal(approachGrace: false); hideTask?.cancel()
        return true
    }
    func moveFileDrag(sequence: Int, point: CGPoint) { fileReception.move(sequence: sequence, position: normalizedDropPoint(point)) }
    func setFileReceiverBounds(_ bounds: CGRect?) {
        fileReceiverBounds = bounds.flatMap { $0.width > 0 && $0.height > 0 ? $0 : nil }
    }
    private func normalizedDropPoint(_ point: CGPoint) -> CGPoint {
        if fileReceptionPhase != .idle, let bounds = fileReceiverBounds {
            return FileReceiverGeometry.normalizedPoint(point, in: bounds)
        }
        guard let screen = notchScreen else { return CGPoint(x: 0.5, y: 0.5) }
        let scale = preferences.widgetSize.scale
        // Used only while opening, before the actual receiver reports its bounds.
        let surface = min(min(620, screen.frame.width - 176) * scale, screen.frame.width - 176)
        let measured = NotchGeometry(screen: screen)
        let top = screen.frame.maxY + 1 / screen.backingScaleFactor - measured.contentTop - 66 * scale
        let bounds = CGRect(x: notchCenterX(on: screen) - surface / 2 + 44 * scale,
                            y: top - FileReceiverGeometry.stageHeight * scale,
                            width: max(1, surface - 88 * scale), height: FileReceiverGeometry.stageHeight * scale)
        return FileReceiverGeometry.normalizedPoint(point, in: bounds)
    }
    func fileReceiverPageDidChange() {
        guard presentation != .home, fileReception.receiving else { return }
        fileDragOrigin = nil; fileReception.cancel()
    }
    private func fileReceptionChanged(_ phase: FileReceptionPhase) {
        fileReceptionPhase = phase
        if phase == .idle {
            fileReceiverBounds = nil
            restoreBeforeFileDrag()
        } else if phase == .ready || phase == .failed {
            fileDragOrigin = nil
            if presentation == .home { reveal(approachGrace: false); revealGraceDeadline = .now + .seconds(8); scheduleHide(delay: .seconds(8)) }
        }
        screenDidChange()
    }
    private func restoreBeforeFileDrag() {
        let origin = fileDragOrigin; fileDragOrigin = nil
        guard let origin, presentation == .home else { return }
        presentation = origin.page
        if origin.visible { reveal(approachGrace: false) } else { dismissPanel() }
    }
    func showClipboard() { clipboard.preparePasteTarget(); presentation = .clipboard; reveal() }
    func toggleClipboard() { if isVisible && presentation == .clipboard { hide() } else { showClipboard() } }

    func reactToUtility(_ success: Bool) {
        utilitySucceeded = success; utilityReaction = UUID(); utilityMood = success ? .understood : .startled
        utilityMoodReset?.cancel()
        utilityMoodReset = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2)); guard !Task.isCancelled else { return }; self?.utilityMood = .idle
        }
    }
    func startUtilities() {
        if managesWindows {
            spatialAssistant.routines.start()
            mouseButtons.start()
            inputGuards.shortcutChords = { [weak self] in self?.activation?.scrollConflictChords ?? [] }
            inputGuards.start()
            desktop.start()
            scrollInput.shortcutChords = { [weak self] in self?.activation?.scrollConflictChords ?? [] }
            scrollInput.start()
        }
        sessionIsActive = true
        keepAwake.startLifecycle(
            resumeForUpdate: managesWindows && ProcessInfo.processInfo.arguments.contains("--resume-keep-awake-session")
        )
        displayPower.startLifecycle()
        audio.startLifecycle()
        files.startLifecycle()
        ritaObservation = ritaNudges.$nudge.removeDuplicates().sink { [weak self] nudge in
            guard let self else { return }
            self.objectWillChange.send()
            // Surface a nudge once, when it first appears; minute updates never reopen the island.
            if let nudge, nudge.minutes == self.ritaNudges.thresholdMinutes || self.lastSurfacedNudge != nudge.since {
                defer { self.lastSurfacedNudge = nudge.since }
                if self.lastSurfacedNudge != nudge.since, self.managesWindows, !self.isVisible { self.showIsland() }
            }
        }
        if managesWindows { ritaNudges.start(); followPointerPreference() }
    }

    /// Keeps Chomp's face beside the pointer in step with its setting and with motion preferences.
    func followPointerPreference() {
        cursorCompanion.isTyping = { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < 1.5 }
        cursorCompanion.phase = { [weak self] in self?.activation?.companionVoicePhase ?? .inactive }
        cursorCompanionObservation = preferences.objectWillChange.receive(on: RunLoop.main).prepend(())
            .sink { [weak self] _ in
                guard let self else { return }
                let animates = self.preferences.characterMotion && !self.preferences.usesReducedMotion
                if self.placement == .cursor || (self.preferences.cursorCompanion && self.preferences.onboardingComplete) { self.cursorCompanion.start(animates: animates) }
                else { self.cursorCompanion.stop() }
            }
    }

    private func removeCameraMonitor() {
        if let cameraClickMonitor { NSEvent.removeMonitor(cameraClickMonitor) }
        cameraClickMonitor = nil
    }

    func stopUtilities() {
        ritaNudges.stop(); ritaObservation?.cancel(); ritaObservation = nil
        cursorCompanionObservation?.cancel(); cursorCompanionObservation = nil; cursorCompanion.stop()
        removeCameraMonitor(); accessory.hide(); finishTask?.cancel(); snoozeTask?.cancel()
        pointerPresenceTask?.cancel()
        pointerPresenceTask = nil
        hideTask?.cancel()
        hideTask = nil
        workspaceObservation?.cancel()
        sessionObservation?.cancel()
        screenChangeObserver?.cancel()
        preferencesObservation?.cancel()
        menuObservation?.cancel()
        panel?.orderOut(nil)
        hoverPanel?.orderOut(nil)
        mouseButtons.stop()
        inputGuards.stop()
        desktop.stop()
        scrollInput.stop()
        agentRoom.shutdown()
        sessionIsActive = false
        keepAwake.shutdown()
        displayPower.shutdown()
        audio.shutdown()
        files.stopLifecycle()
        capture.cancel()
        fileReception.cancel()
        spatialAssistant.cancelVoiceResponse()
        spatialAssistant.overlay.dismiss()
        spatialAssistant.stopBackgroundWork()
    }
    private func beginCaptureSelection() {
        captureWasVisible = isVisible; capturePreviousPage = presentation; captureHidesOverlay = true; capturePendingReveal = false
        hideTask?.cancel(); pointerPresenceTask?.cancel(); isVisible = false
        panel?.orderOut(nil); refreshResting()
    }
    private func finishCaptureSelection() {
        captureHidesOverlay = false
        if capturePendingReveal || (captureWasVisible && capturePreviousPage == presentation) { reveal() }
        else if sessionIsActive { refreshResting() }
        capturePreviousPage = nil; captureWasVisible = false; capturePendingReveal = false
    }
    func showAgentRoom() { agentRoom.page = .room; presentation = .agentRoom; reveal(approachGrace: false); panel?.makeKey() }
    func showSystem() { presentation = .system; reveal() }
    func showKeepAwake() { presentation = .keepAwake; reveal() }
    func showDisplayPower() { presentation = .displayPower; reveal() }
    func showAudio() { presentation = .audio; reveal() }
    func showAvatars() { presentation = .avatars; reveal() }

    func showVoice(resetCollapse: Bool = false) {
        if resetCollapse || activation?.isVoiceBusy == true { voiceCollapsed = false }
        presentation = voiceCollapsed ? .island : .home
        reveal(approachGrace: !voiceCollapsed)
    }

    func voiceActivityDidChange() {
        if activation?.isVoiceBusy == true { showVoice(resetCollapse: true) }
        else if isVisible && !pointerInsideInteractiveArea {
            revealGraceDeadline = .now.advanced(by: keyboardRevealDelay)
            scheduleHide(delay: keyboardRevealDelay)
        }
    }

    func collapseAfterPointerExit() {
        // Explicit Cancel/Close still works. Automatic pointer departure never
        // hides the transcript or controls during preparation/capture/draining.
        guard activation?.isVoiceBusy != true, !fileReception.receiving, presentation != .agentRoom, !(pinned && placement == .side) else { return }
        if isTyping { heldForTyping = true; return }
        peeking = false
        guard activation?.voicePresented == true else { hide(); return }
        guard !voiceCollapsed || presentation != .island else { return }
        voiceCollapsed = true
        presentation = .island
        reveal(approachGrace: false)
    }

    func handleImpact() {
        if isVisible && presentation != .island {
            hide()
        } else {
            show()
        }
    }

    func setPointerInsidePanel(_ isInside: Bool) {
        isPointerInsidePanel = isInside
        updatePointerPresence()
    }

    func setPointerInsideHoverZone(_ isInside: Bool) {
        isPointerInsideHoverZone = isInside
        if isInside { showHoverFeedback() }
        updatePointerPresence()
    }

    private func updatePointerPresence() {
        let inside = pointerInsideInteractiveArea
        isPointerHovering = inside && preferences.hoverEnabled
        lastPointerInside = inside
        if inside && preferences.hoverEnabled && isVisible && presentation == .island && !peeking {
            updateSnapshot()
            if snapshot.previews { peeking = true; screenDidChange() }
        }
        if inside { revealGraceDeadline = nil; hideTask?.cancel() }
        else if isVisible { scheduleHide(delay: pointerExitDelay) }
    }

    private func showHoverFeedback() {
        guard preferences.hoverEnabled else { return }
        isPointerHovering = true
        hideTask?.cancel()
        if !isVisible { presentation = .island; reveal() }
    }

    func hide() {
        fileReception.cancel(); fileDragOrigin = nil
        voiceCollapsed = false
        completionTask?.cancel()
        if activation?.voicePresented == true || activation?.isVoiceBusy == true { activation?.cancelVoiceCommand(); return }
        peeking = false; clearFinish(); homeTab = .now
        updateSnapshot()
        if hasIslandActivity { showIsland() }
        else { dismissPanel() }
    }

    private func dismissPanel() {
        hideTask?.cancel()
        hideTask = nil
        isVisible = false; peeking = false
        // A faixa de repouso volta já para a largura dela; sem isto ficava com a do painel que fechou.
        positionHoverPanel()
        defer { refreshResting(delayed: true) }
        trackingIslandMenu = false
        revealGraceDeadline = nil
        pointerPresenceTask?.cancel(); pointerPresenceTask = nil
        guard let panel, panel.isVisible else { return }
        guard let canvas, let screen = notchScreen, !preferences.usesReducedMotion, !placement.floats else { panel.orderOut(nil); return }
        let compact = restGeometry(screen)
        canvas.prepare(target: compact.canvasGeometry, reserved: panel.frame.size, animated: true, closing: true, appearance: preferences.appearance, glassEnabled: preferences.islandGlass) { [weak self, weak panel] in
            guard self?.isVisible == false else { return }
            panel?.orderOut(nil); self?.refreshResting()
        }
    }

    private func handlePomodoroPhaseChange(_ phase: PomodoroPhase) {
        guard phase == assistant.pomodoroPhase else { return }
        if activation?.isVoiceBusy == true || presentation == .celebration || presentation == .aiLimits || presentation == .agentRoom || presentation == .tools || presentation == .audio || presentation == .avatars { return }
        switch phase {
        case .focusing, .paused:
            if !isVisible || presentation == .island { showIsland() }
        case .completed: break // The completion event includes the interval that just ended.
        case .idle:
            if isVisible && presentation != .focusSetup && presentation != .timer { show() }
        }
    }

    private func presentCompletion(_ notice: SessionCompletion) {
        latestCompletion = notice
        guard notice.id != shownCompletionID else { return }
        guard activation?.isVoiceBusy != true, presentation != .agentRoom else { return }
        shownCompletionID = notice.id
        presentation = .celebration
        reveal()
        completionTask?.cancel()
        completionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: self.announcementDelay)
            guard !Task.isCancelled, self.presentation == .celebration, self.latestCompletion?.id == notice.id else { return }
            if !self.pointerInsideInteractiveArea { self.hide() }
        }
    }

    func focusMainWindow() {
        guard let mainWindow = NSApp.windows.first(where: { $0 !== panel && $0.title == "HeyChomp" }) else {
            return
        }

        NSApp.activate(ignoringOtherApps: true)
        mainWindow.makeKeyAndOrderFront(nil)
    }

    private func reveal(approachGrace: Bool = true) {
        if captureHidesOverlay { capturePendingReveal = true; return }
        guard sessionIsActive else { return }
        // O lugar pode ter mudado neste mesmo clique: a bolha e a alça precisam existir antes de o painel se ancorar nelas.
        if managesWindows, let lastPlacement, lastPlacement != placement {
            let wanted = presentation
            placementMayHaveChanged(); presentation = wanted
        }
        hideTask?.cancel()
        hideTask = nil
        revealGraceDeadline = nil
        if managesWindows, followsPointerScreen, !isVisible {
            let pointer = NSEvent.mouseLocation
            presentationScreen = NSScreen.screens.first { $0.frame.contains(pointer) }
        }
        if managesWindows, placement == .cursor, !isVisible || presentation == .island {
            floatingAnchor = CGRect(origin: NSEvent.mouseLocation, size: .zero).insetBy(dx: -18, dy: -18)
            heldTop = nil
        }
        isVisible = true
        screenDidChange()
        if approachGrace && !pointerInsideInteractiveArea && presentation != .island && presentation != .celebration {
            revealGraceDeadline = .now.advanced(by: keyboardRevealDelay)
            scheduleHide(delay: keyboardRevealDelay)
        }
        guard managesWindows else { return }
        refreshOverlayLevel()
        makePanelIfNeeded()

        guard let panel else { return }
        guard notchScreen != nil else { return }
        configureOverlay(panel)
        if let hoverPanel { configureOverlay(hoverPanel) }
        positionPanel()
        panel.alphaValue = 1
        orderPanel()
        // Keep the activation strip available when expanded, without covering
        // any controls below the camera. A second strip click tucks it away.
        refreshResting()
        trackPointerPresence()
    }

    private func makePanelIfNeeded() {
        guard panel == nil else { return }
        guard let activation, let codexUsage, let aiUsage else { return }

        let widgetPanel = NotchPanel(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: geometry.width,
                height: geometry.height
            ),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        widgetPanel.isOpaque = false
        widgetPanel.backgroundColor = .clear
        widgetPanel.colorSpace = .sRGB
        // The panel must visually merge with the physical notch. A shadow and a
        // translucent fill make the content underneath look like it is showing
        // through the widget.
        widgetPanel.hasShadow = false
        // Use a higher overlay level only while the foreground app covers the
        // display. Session resignation removes both overlays before locking.
        configureOverlay(widgetPanel)
        widgetPanel.isMovableByWindowBackground = false
        let hosting = IslandWindowCanvas(
            rootView: AnyView(NotchWidgetView()
                .environment(\.nativeIslandCanvas, true)
                .environmentObject(self)
                .environmentObject(assistant)
                .environmentObject(activation)
                .environmentObject(preferences)
                .environmentObject(codexUsage)
                .environmentObject(aiUsage))
        )

        // The controller owns the panel geometry. SwiftUI must not keep the
        // initial home min/max bounds when switching to a larger tool view.
        hosting.frame = NSRect(origin: .zero, size: geometry.size)
        widgetPanel.contentView = hosting
        widgetPanel.contentMinSize = .zero
        widgetPanel.contentMaxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        panel = widgetPanel
        canvas = hosting
    }

    private func positionPanel() {
        guard let panel, let canvas else { return }
        guard let screen = notchScreen else { return }
        panel.appearance = NSAppearance(named: .darkAqua)
        canvas.updateAppearance(compact: geometry.compact, stripHeight: geometry.cutoutHeight, appearance: preferences.appearance, glassEnabled: preferences.islandGlass)
        // Repeated status/layout notifications must not restart the same morph.
        // Still reanchor a settled or animating panel after a display change.
        if !geometry.floating, canvas.targetGeometry == geometry.canvasGeometry && !canvas.isDeparting {
            let size = panel.frame.size
            panel.setFrame(NSRect(x: notchCenterX(on: screen) - size.width / 2,
                                  y: screen.frame.maxY - size.height + 1 / screen.backingScaleFactor,
                                  width: size.width, height: size.height), display: true)
            return
        }
        if geometry.floating {
            let frame = floatingFrame(on: screen)
            panel.hasShadow = true
            panel.setFrame(frame, display: true)
            canvas.prepare(target: geometry.canvasGeometry, reserved: frame.size, animated: false, closing: false, appearance: preferences.appearance, glassEnabled: true, settled: {})
            panel.invalidateShadow()
            return
        }
        panel.hasShadow = false
        let size = CGSize(width: (max(canvas.currentSurface.width, geometry.width) / 2).rounded(.up) * 2, height: max(canvas.currentSurface.height, geometry.height).rounded(.up))
        let centerX = notchCenterX(on: screen)
        let frame = NSRect(x: centerX - size.width / 2, y: screen.frame.maxY - size.height + 1 / screen.backingScaleFactor, width: size.width, height: size.height)
        panel.setFrame(frame, display: true)
        canvas.prepare(target: geometry.canvasGeometry, reserved: size, animated: !preferences.usesReducedMotion, closing: false, appearance: preferences.appearance, glassEnabled: preferences.islandGlass) { [weak self] in self?.settlePanel() }
    }

    private func settlePanel() {
        guard let panel, let canvas, let screen = notchScreen, isVisible, !geometry.floating else { return }
        let size = geometry.size
        panel.setFrame(NSRect(x: notchCenterX(on: screen) - size.width / 2, y: screen.frame.maxY - size.height + 1 / screen.backingScaleFactor, width: size.width, height: size.height), display: true)
        canvas.prepare(target: geometry.canvasGeometry, reserved: size, animated: false, closing: false, appearance: preferences.appearance, glassEnabled: preferences.islandGlass, settled: {})
    }

    private func configureHoverZone() {
        removeCameraMonitor(); hoverPanel?.orderOut(nil)
        refreshOverlayLevel()
        let hover = HoverZonePanel(
            contentRect: NSRect(x: 0, y: 0, width: geometry.cutoutWidth + 12, height: max(geometry.cutoutHeight, 30)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hover.isOpaque = false
        hover.backgroundColor = .clear
        hover.alphaValue = 1
        hover.hasShadow = false
        configureOverlay(hover)

        let view = HoverZoneView()
        view.onFileEnter = { [weak self] id, point in self?.enterFileDrag(sequence: id, point: point) == true }
        view.onFileMove = { [weak self] id, point in self?.moveFileDrag(sequence: id, point: point) }
        view.onFileExit = { [weak self] id in self?.fileReception.exit(sequence: id) }
        view.onFileDrop = { [weak self] id, board, count in self?.fileReception.receive(sequence: id, pasteboard: board, changeCount: count) == true }
        view.onEnter = { [weak self] in
            self?.setPointerInsideHoverZone(true)
        }
        view.onExit = { [weak self] in
            self?.setPointerInsideHoverZone(false)
        }
        view.onClick = { [weak self] in
            self?.clickIsland()
        }
        hover.contentView = view
        // Em repouso a ilha continua à vista: só os olhos do Chomp, desenhados na própria faixa de toque.
        let rest = NSHostingView(rootView: IslandRestView(notch: self, preferences: preferences))
        rest.sizingOptions = []; rest.frame = view.bounds; rest.autoresizingMask = [.width, .height]
        view.addSubview(rest); restHost = rest
        hoverPanel = hover
        positionHoverPanel()
        configureAccessory()
        refreshResting()
        // The WindowServer can route an event over the physical camera gap to
        // another app. Observe that click only within our activation rectangle.
        // Global monitors exclude our own events, so native clicks fire once.
        cameraClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.sessionIsActive, !self.placement.floats, self.hoverPanel?.isVisible == true, self.hoverPanel?.frame.contains(NSEvent.mouseLocation) == true else { return }
                self.clickIsland()
            }
        }
    }

    private func positionHoverPanel() {
        guard let hoverPanel else { return }
        guard let screen = notchScreen else { return }

        let compact = restGeometry(screen)
        let size = isVisible ? geometry.activationSize : compact.size
        let centerX = notchCenterX(on: screen)
        hoverPanel.setFrame(
            NSRect(
                x: centerX - (size.width / 2),
                y: screen.frame.maxY - size.height,
                width: size.width,
                height: size.height
            ),
            display: true
        )
    }

    private static func selectedScreen() -> NSScreen? {
        NSScreen.screens.first(where: { screen in
            screen.auxiliaryTopLeftArea != nil && screen.auxiliaryTopRightArea != nil
        }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// The display the companion opens on: where the pointer is when it is called (so it works
    /// on external monitors without a notch), or the notch screen when that option is off.
    private var presentationScreen: NSScreen?
    var followsPointerScreen: Bool {
        get { preferences.featureDefaults.object(forKey: "companion.followsPointerScreen") as? Bool ?? true }
        set { objectWillChange.send(); preferences.featureDefaults.set(newValue, forKey: "companion.followsPointerScreen"); presentationScreen = nil }
    }
    private var notchScreen: NSScreen? {
        if let presentationScreen, NSScreen.screens.contains(presentationScreen) { return presentationScreen }
        return Self.selectedScreen()
    }

    private func configureOverlay(_ panel: NSPanel) {
        panel.isFloatingPanel = true
        panel.level = overlayLevel
        panel.hidesOnDeactivate = false
        // Cross-app overlay classification and full-screen capability are
        // separate option groups in AppKit. Both panels need both policies.
        panel.collectionBehavior = [
            .canJoinAllApplications, .canJoinAllSpaces,
            .fullScreenAuxiliary, .fullScreenDisallowsTiling, .stationary, .ignoresCycle
        ]
        panel.ignoresMouseEvents = false
    }

    private func refreshWorkspacePresence() {
        guard sessionIsActive else { return }
        // A Space transition doesn't change the timer or reopen a dismissed
        // companion. Restore ordering only for surfaces that should be visible.
        screenDidChange()
        refreshOverlayLevel()
        if let panel { configureOverlay(panel) }
        if let hoverPanel { configureOverlay(hoverPanel) }
        if isVisible { orderPanel() }
        refreshResting()
    }

    private func screenDidChange() {
        updateSnapshot(relayout: false)
        let form = islandForm
        let contentHeight: CGFloat
        switch presentation {
        case .home:
            switch fileReceptionPhase {
            case .idle: contentHeight = homeHeight
            case .hovering, .receiving, .processing: contentHeight = 260
            case .ready, .failed: contentHeight = 324 // Additional space only for the attachment card.
            }
        case .focusSetup, .timer: contentHeight = 400
        case .completion, .celebration: contentHeight = 112
        case .island: contentHeight = form == .peek ? IslandMetrics.peek(snapshot) : IslandMetrics.notice(snapshot, form: form)
        case .tools: contentHeight = 268
        case .clipboard: contentHeight = !clipboard.isEnabled && clipboard.entries.isEmpty ? 190 : 440
        case .calendar, .files, .capture: contentHeight = 440
        case .system: contentHeight = 470
        case .keepAwake: contentHeight = 376
        case .displayPower: contentHeight = 300
        case .audio: contentHeight = 440
        case .avatars: contentHeight = 330
        case .agentRoom: contentHeight = agentRoom.page == .chat ? 404 : min(agentRoom.localChat.conversations.count > 2 ? 450 : 300, (notchScreen?.visibleFrame.height ?? 800) - 80)
        case .aiLimits: contentHeight = min(470, (notchScreen?.visibleFrame.height ?? 700) - 80)
        }
        let contentWidth: CGFloat
        switch presentation {
        case .island:
            switch form {
            case .rest: contentWidth = 200
            case .working: contentWidth = IslandMetrics.workingWidth
            case .peek: contentWidth = IslandMetrics.peekWidth
            case .approval, .finished: contentWidth = IslandMetrics.noticeWidth
            }
        case .home:
            switch homeForm {
            case .files, .weather: contentWidth = 540
            case .listening: contentWidth = IslandMetrics.listeningWidth
            case .answer, .panel: contentWidth = IslandMetrics.panelWidth
            }
        // Sem as margens dos botões flutuantes, cada página fica na largura do conteúdo.
        case .aiLimits: contentWidth = 620
        case .agentRoom: contentWidth = agentRoom.page == .chat ? 500 : 580
        case .audio, .clipboard, .calendar, .system, .displayPower, .files, .capture: contentWidth = 580
        case .keepAwake, .focusSetup, .timer: contentWidth = 540
        case .tools: contentWidth = 480
        case .completion, .celebration: contentWidth = 420
        case .avatars: contentWidth = 520
        }
        // Fora do notch toda página tem a largura do painel daquele lugar, numa coluna só, e altura para ela.
        let paged = placement.floats && Self.isPage(presentation)
        let width = paged ? IslandMetrics.panelWidth : contentWidth, height = paged && contentHeight > 190 ? max(contentHeight, IslandMetrics.columnHeight(presentation)) : contentHeight
        if managesWindows, let screen = notchScreen {
            let compact = presentation == .island && (form == .rest || form == .working)
            let measured = NotchGeometry(screen: screen, bodyHeight: height, compact: compact)
            if placement.floats { geometry = floatingGeometry(width: width, height: height, compact: compact, screen: screen) }
            else if compact { geometry = form == .rest ? restGeometry(screen) : measured.cutoutWidth > 0 ? measured : NotchGeometry(width: width, cutoutWidth: 0, cutoutHeight: 0, compact: true) }
            else { geometry = NotchGeometry(width: min(width, screen.frame.width - 176), cutoutWidth: measured.cutoutWidth, cutoutHeight: measured.cutoutHeight, bodyHeight: height) }
        } else { geometry = NotchGeometry(width: isDrawer ? IslandMetrics.sideWidth : width, cutoutWidth: 0, cutoutHeight: 0, bodyHeight: isDrawer ? 760 : height, compact: presentation == .island && (form == .rest || form == .working), floating: placement.floats && presentation != .island) }
        if presentation != .island, !geometry.floating {
            let factor = preferences.widgetSize.scale
            geometry = NotchGeometry(width: min(geometry.width * factor, (notchScreen?.frame.width ?? 1400) - 176), cutoutWidth: geometry.cutoutWidth, cutoutHeight: geometry.cutoutHeight, bodyHeight: min(geometry.bodyHeight * factor, (notchScreen?.visibleFrame.height ?? 900) - 40))
        }
        if !geometry.floating { geometry = geometry.snapped }
        positionHoverPanel()
        positionPanel()
        if isVisible { orderPanel() }
    }

    // MARK: Formas (IslandForms.swift)

    var placement: CompanionPlacement {
        if let saved = preferences.savedPlacement { return saved }
        guard managesWindows else { return .notch }
        return NSScreen.screens.contains { $0.auxiliaryTopLeftArea != nil && $0.auxiliaryTopRightArea != nil } ? .notch : .bubble
    }
    private var lastPlacement: CompanionPlacement?
    /// Com texto no campo, ou numa conversa, o mouse sair não fecha o painel nem perde o rascunho.
    /// Clicar em outro lugar tira o foco do painel, e aí ele se recolhe como sempre.
    private var isTyping: Bool {
        guard let panel, panel.isKeyWindow, let editor = panel.firstResponder as? NSTextView else { return false }
        return !editor.string.isEmpty || (presentation == .home && homeForm == .panel && (activeTab == .chat || placement == .side))
    }
    private var heldForTyping = false
    var isQuiet: Bool { quietUntil.map { $0 > Date() } ?? false }
    var hasIslandActivity: Bool { assistant.hasTimerActivity || !(aiUsage?.analytics.work.isEmpty ?? true) || activation?.voicePresented == true || LiveCall.shared.isOn || snapshot.isBusy || snapshot.nudge }

    var islandForm: IslandForm {
        if activation?.voicePresented == true || callIsHere { return .working }
        if let first = snapshot.approvals.first, !snoozedApprovals.contains(first.id) { return .approval }
        if let finish = snapshot.finish, !staysInBubble(finish) { return .finished }
        if peeking && snapshot.previews { return .peek }
        return hasIslandActivity ? .working : .rest
    }
    /// Com a bolha à vista, quem terminou aparece nela e pula; cartão só para o que pede resposta ou falhou.
    func staysInBubble(_ finish: IslandFinish) -> Bool { placement == .bubble && !finish.failed }
    var movesCharacters: Bool { preferences.characterMotion && !preferences.usesReducedMotion }
    var homeForm: IslandHomeForm {
        if fileReceptionPhase != .idle { return .files }
        if callIsHere { return .listening }
        if spatialAssistant.weatherObservation != nil { return .weather }
        if activation?.isVoiceBusy == true { return .listening }
        if spatialAssistant.response != nil { return .answer }
        return activation?.voicePresented == true || activation?.isConversing == true ? .listening : .panel
    }
    /// Todo lugar abre em "Agora". Fora do notch a conversa fica na aba ao lado; na gaveta, que
    /// tem a altura da tela, ela fica embaixo do "Agora", sem aba.
    /// "Aprovações" só aparece quando alguém espera uma resposta.
    var homeTabs: [IslandHomeTab] { [.now] + (placement.floats && placement != .side ? [.chat] : []) + (snapshot.approvals.isEmpty ? [] : [.approvals]) }
    var activeTab: IslandHomeTab { homeTabs.contains(homeTab) ? homeTab : homeTabs[0] }
    private var homeHeight: CGFloat {
        switch homeForm {
        case .files: 260
        case .weather: 60 + CompanionWeatherScene.height
        case .listening: activation?.voicePermissionIssue == nil ? 120 : 140
        case .answer: spatialAssistant.resultCardHeight + 2 + 40 + 16
        case .panel: activeTab == .chat ? 420 : IslandMetrics.panel(snapshot, tab: activeTab, open: openApproval, quick: !preferences.visibleRail.isEmpty, tabs: homeTabs.count > 1)
        }
    }

    private func restGeometry(_ screen: NSScreen) -> NotchGeometry {
        let measured = NotchGeometry(screen: screen, compact: true)
        return NotchGeometry(width: measured.cutoutWidth > 0 ? measured.cutoutWidth + IslandMetrics.restWing * 2 : 200,
                             cutoutWidth: measured.cutoutWidth, cutoutHeight: measured.cutoutHeight, compact: true).snapped
    }
    /// As telas que a pessoa abre e fica nelas. Avisos, escuta e respostas são cartões curtos.
    static func isPage(_ presentation: NotchPresentation) -> Bool { ![.home, .island, .completion, .celebration].contains(presentation) }
    /// No painel lateral, a tela inicial e todas as páginas são a mesma gaveta, de alto a baixo.
    var isDrawer: Bool { placement == .side && (Self.isPage(presentation) || presentation == .home && homeForm == .panel && fileReceptionPhase == .idle) }
    private func floatingGeometry(width: CGFloat, height: CGFloat, compact: Bool, screen: NSScreen) -> NotchGeometry {
        let area = screen.visibleFrame, factor = presentation == .island ? 1 : preferences.widgetSize.scale
        // A gaveta ocupa a altura da tela; os outros lugares usam a altura do conteúdo.
        let drawer = isDrawer
        let room = placement == .cursor && Self.isPage(presentation) ? heldTop.map { FloatingPlacement.room(under: $0, area: area) } ?? .infinity : .infinity
        return NotchGeometry(width: min((drawer ? IslandMetrics.sideWidth : width) * factor, area.width - 24), cutoutWidth: 0, cutoutHeight: 0,
                             bodyHeight: drawer ? area.height - 16 : min(height * factor, area.height - 24, room), compact: false, floating: true)
    }
    private func floatingFrame(on screen: NSScreen) -> CGRect {
        // O aviso aparece onde o Mac mostra os dele, no alto à direita; o painel abre junto da âncora.
        let nearCursor = placement == .cursor && cardPlacement == .cursor
        if nearCursor, let heldTop { return FloatingPlacement.held(top: heldTop, size: geometry.size, area: screen.visibleFrame) }
        let frame = FloatingPlacement.frame(size: geometry.size, placement: cardPlacement, area: screen.visibleFrame, anchor: accessory.frame ?? floatingAnchor)
        if nearCursor, isVisible, presentation != .island { heldTop = CGPoint(x: frame.minX, y: frame.maxY) }
        return frame
    }
    /// Só aviso de verdade (pedido ou falha) vai para o canto. Espiar abre ao lado da âncora.
    var cardPlacement: CompanionPlacement { placement.floats && isNotice ? .menuBar : placement }
    var isNotice: Bool { presentation == .island && (islandForm == .approval || islandForm == .finished) }
    /// Fora do notch, repouso e trabalho não têm cartão. O lugar onde ele estaria não conta para o mouse:
    /// contava, e encostar no canto abria um cartão por cima do que a pessoa queria clicar.
    var cardOnScreen: Bool {
        guard presentation == .island else { return true }
        return !hidesNow && !(placement.floats && (islandForm == .rest || islandForm == .working))
    }
    /// Fecha o aviso agora. Um pedido continua esperando em Aprovações, com o número na âncora.
    func dismissNotice() {
        snoozeTask?.cancel(); snoozedApprovals.formUnion(snapshot.approvals.map(\.id))
        clearFinish(); peeking = false; hide()
    }
    private var hidesNow: Bool { coversNotch && preferences.hidesInFullScreen }

    /// A janela principal só aparece quando tem o que dizer: fora do notch, repouso e trabalho ficam na âncora.
    private func orderPanel() {
        if cardOnScreen { panel?.orderFrontRegardless() } else { panel?.orderOut(nil) }
    }
    private func refreshResting(delayed: Bool = false) {
        guard managesWindows else { return }
        guard sessionIsActive, !captureHidesOverlay else { hoverPanel?.orderOut(nil); accessory.hide(); return }
        if placement.floats {
            hoverPanel?.orderOut(nil)
            guard let screen = notchScreen, !isQuiet, !hidesNow || (isVisible && presentation != .island) else { accessory.hide(); return }
            accessory.show(placement, in: screen.visibleFrame, level: overlayLevel, notch: self)
        } else {
            accessory.hide()
            // Enquanto a ilha encolhe, a animação é dela; os olhos entram quando ela termina.
            restHost?.isHidden = isVisible || (delayed && panel?.isVisible == true && !preferences.usesReducedMotion)
            if hidesNow && !(isVisible && presentation != .island) { hoverPanel?.orderOut(nil) } else { hoverPanel?.orderFrontRegardless() }
        }
    }
    private func placementMayHaveChanged() {
        let now = placement
        defer { lastPlacement = now }
        if let lastPlacement, lastPlacement != now { pinned = false; homeTab = .now; panel?.orderOut(nil); isVisible = false; presentation = .home }
        refreshResting()
    }
    private func configureAccessory() {
        lastPlacement = placement
        accessory.onHover = { [weak self] inside in
            guard let self else { return }
            // Encostar na alça abre a gaveta; a bolha só espia.
            if inside, self.placement == .side, self.preferences.hoverEnabled, !self.isVisible || self.presentation == .island { self.show() }
            self.setPointerInsideHoverZone(inside)
        }
        accessory.onClick = { [weak self] in self?.clickIsland() }
        accessory.onTalk = { [weak self] pressed in
            guard let activation = self?.activation else { return }
            if pressed { if !activation.isVoiceBusy { activation.toggleListening() } } else if activation.isListening { activation.finishListening() }
        }
        accessory.menu = { [weak self] in self?.companionMenu() ?? NSMenu() }
        accessory.fileTarget = { [weak self] view in
            view.onFileEnter = { id, point in self?.enterFileDrag(sequence: id, point: point) == true }
            view.onFileMove = { id, point in self?.moveFileDrag(sequence: id, point: point) }
            view.onFileExit = { id in self?.fileReception.exit(sequence: id) }
            view.onFileDrop = { id, board, count in self?.fileReception.receive(sequence: id, pasteboard: board, changeCount: count) == true }
        }
    }

    func updateSnapshot(relayout: Bool = true) {
        let chat = agentRoom.localChat, tasks = spatialAssistant.taskJournal.tasks
        noticeFinishes(chat: chat, tasks: tasks)
        var next = IslandSnapshot()
        next.works = IslandSnapshot.works(chat: chat, tasks: tasks, cli: aiUsage?.analytics.work ?? [])
        next.approvals = permissions.pending.map(IslandApproval.engine) + (spatialAssistant.systemExecutor.pendingConfirmation.map { [.system($0)] } ?? [])
        next.finish = finish
        next.timer = assistant.hasTimerActivity
        next.nudge = ritaNudges.nudge != nil
        next.awake = keepAwake.enabled
        next.nextEvent = calendar.nextEvent.map { "\($0.startDate.formatted(date: .omitted, time: .shortened)) · \($0.title)" }
        next.response = spatialAssistant.response != nil
        next.listening = activation?.voicePresented == true || LiveCall.shared.isOn
        let previous = snapshot, previousForm = lastForm
        lastForm = (islandForm, homeForm)
        guard next != previous || previousForm.map({ $0 != lastForm! }) ?? true else { return }
        snapshot = next
        snoozedApprovals.formIntersection(next.approvals.map(\.id))
        // O cartão já está na conversa aberta à frente da pessoa: a ilha não aparece por cima dela.
        if managesWindows, NSApp.isActive { snoozedApprovals.formUnion(next.approvals.filter { if case .engine(let ask) = $0 { permissions.onScreen.contains(ask.agent.project ?? "") } else { false } }.map(\.id)) }
        lastForm = (islandForm, homeForm)
        surface(next, after: previous)
        if relayout, isVisible, presentation == .home || presentation == .island { screenDidChange() }
    }
    private var lastForm: (IslandForm, IslandHomeForm)?

    /// Aparece sozinha só para um pedido novo, para alguém que terminou ou para trabalho que começou.
    private func surface(_ next: IslandSnapshot, after previous: IslandSnapshot) {
        guard surfacesActivity, sessionIsActive, !isQuiet else { return }
        let asks = next.approvals.contains { approval in !snoozedApprovals.contains(approval.id) && !previous.approvals.contains { $0.id == approval.id } }
        if preferences.surfacesEvents, asks || next.finish.map({ $0 != previous.finish && !staysInBubble($0) }) == true, !isVisible || presentation == .island {
            presentation = .island; reveal(approachGrace: false)
            if asks { snoozeApprovals(after: .seconds(25)) }
        } else if !next.works.isEmpty, previous.works.isEmpty, !isVisible { showIsland() }
        else if isVisible, presentation == .island, !hasIslandActivity, !pointerInsideInteractiveArea { dismissPanel() }
    }
    /// Sem resposta, o aviso encolhe para o contador; o pedido continua esperando na aba Aprovações.
    private func snoozeApprovals(after delay: Duration) {
        snoozeTask?.cancel()
        snoozeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.snoozedApprovals.formUnion(self.snapshot.approvals.map(\.id))
            if self.presentation == .island { self.screenDidChange() }
        }
    }
    private func noticeFinishes(chat: LocalChatViewModel, tasks: [CompanionTaskRecord]) {
        if chat.generatingID != lastGenerating {
            if let id = lastGenerating, chat.generatingID != id, let conversation = chat.conversations.first(where: { $0.id == id }),
               let reply = conversation.messages.last, reply.role == .assistant, !reply.text.isEmpty,
               !(isVisible && presentation == .agentRoom && chat.selectedID == id), !(managesWindows && NSApp.isActive) {
                announce(IslandFinish(id: reply.id, persona: conversation.persona, text: IslandSnapshot.line(reply.text), conversationID: id, failed: chat.states[id] == .failed))
            }
            lastGenerating = chat.generatingID
        }
        let states = Dictionary(tasks.map { ($0.id, $0.state) }, uniquingKeysWith: { a, _ in a })
        if let before = lastTaskStates, let done = tasks.first(where: { before[$0.id] == .running && ($0.state == .completed || $0.state == .failed) }) {
            announce(IslandFinish(id: done.id.uuidString, persona: done.workflow?.last?.persona ?? .sig, text: IslandSnapshot.line(done.request), conversationID: nil, failed: done.state == .failed))
        }
        lastTaskStates = states
    }
    private func announce(_ value: IslandFinish) {
        guard surfacesActivity, preferences.surfacesEvents else { return }
        finish = value
        finishTask?.cancel()
        finishTask = Task { @MainActor [weak self] in
            // Na bolha não há texto para ler: fica até a pessoa olhar, sem pressa.
            try? await Task.sleep(for: self?.staysInBubble(value) == true ? .seconds(60) : .seconds(6))
            guard !Task.isCancelled, let self else { return }
            self.finish = nil; self.updateSnapshot()
        }
    }
    func clearFinish() { finishTask?.cancel(); finishTask = nil; finish = nil }

    func answer(_ approval: IslandApproval, allow: Bool) {
        switch approval {
        case .engine(let request): permissions.answer(request.idempotencyKey, allow: allow, always: false)
        case .system:
            if allow { _ = spatialAssistant.systemExecutor.confirmPendingAction() } else { _ = spatialAssistant.systemExecutor.cancelPendingAction() }
        }
        updateSnapshot()
    }
    func reviewApprovals() { homeTab = .approvals; presentation = .home; reveal(approachGrace: false) }

    /// Um pedido digitado abre a conversa de quem vai responder, sem áudio.
    func ask(_ text: String, to persona: LocalChatPersona = .sig) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        Task { @MainActor [weak self] in
            guard let self, let id = await self.agentRoom.localChat.openPersona(persona) else { return }
            self.agentRoom.localChat.drafts[id] = text
            self.agentRoom.localChat.send(to: id)
            self.openChat(id)
        }
    }
    func openChat(_ id: String) {
        agentRoom.localChat.select(id)
        if homeTabs.contains(.chat) || placement == .side { homeTab = placement == .side ? .now : .chat; presentation = .home }
        else { agentRoom.page = .chat; presentation = .agentRoom }
        reveal(approachGrace: false); panel?.makeKey()
    }
    func openPersona(_ persona: LocalChatPersona) {
        Task { @MainActor [weak self] in
            guard let self, let id = await self.agentRoom.localChat.openPersona(persona) else { return }
            self.openChat(id)
        }
    }

    func quietForAnHour() {
        quietUntil = Date().addingTimeInterval(3600)
        if presentation == .island || placement.floats { dismissPanel() }
        refreshResting()
        Task { @MainActor [weak self] in try? await Task.sleep(for: .seconds(3601)); self?.endQuietIfDue() }
    }
    func endQuiet() { quietUntil = nil; refreshResting(); updateSnapshot(); if hasIslandActivity, !isVisible { showIsland() } }
    private func endQuietIfDue() { if !isQuiet { endQuiet() } }

    /// A conversa de um grupo, aberta pelo aviso.
    func openGroup(_ group: String) {
        ProjectsViewModel.shared.openGroup = group; agentRoom.page = .chat
        focusMainWindow(); NotificationCenter.default.post(name: .openWorkspaceChats, object: nil)
    }
    func openSettings() {
        focusMainWindow(); NotificationCenter.default.post(name: .openWorkspaceSettings, object: nil)
    }
    /// O menu "···" e o botão direito da bolha são o mesmo menu.
    func companionMenu() -> NSMenu {
        let en = activation?.voiceLanguage.hasPrefix("en") == true, menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ActionMenuItem(en ? "Speak" : "Falar") { [weak self] in self?.activation?.toggleListening() })
        menu.addItem(ActionMenuItem(en ? "Write" : "Escrever") { [weak self] in self?.show(); self?.panel?.makeKey() })
        menu.addItem(ActionMenuItem(en ? "All tools" : "Todas as ferramentas") { [weak self] in self?.showTools() })
        menu.addItem(.separator())
        if isQuiet { menu.addItem(ActionMenuItem(en ? "Turn notices back on" : "Voltar a avisar") { [weak self] in self?.endQuiet() }) }
        else { menu.addItem(ActionMenuItem(placement == .bubble ? (en ? "Hide for 1 hour" : "Esconder por 1 hora") : (en ? "Mute for 1 hour" : "Silenciar por 1 hora")) { [weak self] in self?.quietForAnHour() }) }
        let styles = NSMenuItem(title: en ? "Change place" : "Mudar de lugar", action: nil, keyEquivalent: ""), sub = NSMenu()
        for value in CompanionPlacement.allCases {
            let item = ActionMenuItem(value.title(en)) { [weak self] in self?.preferences.savedPlacement = value }
            item.state = value == placement ? .on : .off
            sub.addItem(item)
        }
        styles.submenu = sub; menu.addItem(styles)
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(en ? "Open HeyChomp" : "Abrir o HeyChomp") { [weak self] in self?.focusMainWindow() })
        menu.addItem(ActionMenuItem(en ? "Settings" : "Ajustes") { [weak self] in self?.openSettings() })
        return menu
    }

    private func notchCenterX(on screen: NSScreen) -> CGFloat {
        guard let leftArea = screen.auxiliaryTopLeftArea,
              let rightArea = screen.auxiliaryTopRightArea,
              rightArea.minX > leftArea.maxX
        else {
            return screen.frame.midX
        }

        return leftArea.maxX + ((rightArea.minX - leftArea.maxX) / 2)
    }

    private func trackPointerPresence() {
        guard pointerPresenceTask == nil else { return }
        lastPointerInside = pointerInsideInteractiveArea
        pointerPresenceTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, let self, self.isVisible else { return }
                // Read a single pointer point; no global movement hook or input
                // stream. This also covers a camera click without tracking events.
                if self.pointerInsideInteractiveArea != self.lastPointerInside { self.updatePointerPresence() }
                else if self.heldForTyping, !self.isTyping { self.heldForTyping = false; self.updatePointerPresence() }
            }
        }
    }

    private func scheduleHide(delay: Duration) {
        hideTask?.cancel()
        guard activation?.isVoiceBusy != true, !fileReception.receiving else { hideTask = nil; return }
        let grace = revealGraceDeadline.map { ContinuousClock.now.duration(to: $0) } ?? .zero
        let delay = max(delay, grace)
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            if !self.pointerInsideInteractiveArea {
                self.collapseAfterPointerExit()
            }
        }
    }
    private func scheduleWeatherCollapse(reopened: Bool = false) {
        weatherDismissTask?.cancel()
        guard let observation = spatialAssistant.weatherObservation else { return }
        let delay = reopened ? Duration.seconds(8) : max(Duration.seconds(2), weatherShownAt.map { ContinuousClock.now.duration(to: $0 + .seconds(6)) } ?? .zero)
        // The result has its own deadline. Hover and generic panel hiding must
        // never cancel it or leave the weather active when Home is opened again.
        weatherDismissTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, self.spatialAssistant.weatherObservation == observation,
                  self.spatialAssistant.screenInteraction.phase == .idle else { return }
            self.spatialAssistant.dismissWeather(keepingReceipt: true)
        }
    }
}

/// Watches for long stretches of continuous use (no 5-minute pause in keyboard or mouse input) and
/// raises Rita's "stand up" nudge. Walking or standing seen by the linked iPhone also counts as a break.
@MainActor final class RitaStandNudges: ObservableObject {
    struct Nudge: Equatable { let minutes: Int; let since: Date }
    @Published private(set) var nudge: Nudge?
    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: "rita.standNudge.enabled"); if !enabled { nudge = nil } } }
    @Published var thresholdMinutes: Int { didSet { defaults.set(thresholdMinutes, forKey: "rita.standNudge.minutes") } }
    static let pauseSeconds: TimeInterval = 300
    var idleSeconds: () -> TimeInterval = {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!)
    }
    var movedAt: () -> Date? = { PhoneLinkViewModel.shared.movedAt }
    private let defaults: UserDefaults
    private var activeSince: Date?
    private var snoozedUntil: Date?
    private var task: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: "rita.standNudge.enabled") as? Bool ?? true
        let saved = defaults.integer(forKey: "rita.standNudge.minutes")
        thresholdMinutes = saved > 0 ? saved : 50
    }
    func start() {
        guard task == nil else { return }
        task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.evaluate(now: Date())
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }
    func stop() { task?.cancel(); task = nil }
    func evaluate(now: Date) {
        guard enabled else { return }
        let idle = idleSeconds()
        if idle >= Self.pauseSeconds { activeSince = nil; nudge = nil; return }
        var since = activeSince ?? now.addingTimeInterval(-idle)
        if let moved = movedAt(), moved > since {
            // Digitando na esteira ou numa mesa alta: já está de pé.
            if now.timeIntervalSince(moved) < Self.pauseSeconds { activeSince = nil; nudge = nil; return }
            since = moved
        }
        activeSince = since
        if let snoozedUntil, now < snoozedUntil { return }
        let minutes = Int(now.timeIntervalSince(since) / 60)
        nudge = minutes >= thresholdMinutes ? Nudge(minutes: minutes, since: since) : nil
    }
    /// "Levantar": the stretch starts over after a short grace period.
    func standUp() { nudge = nil; activeSince = nil; snoozedUntil = Date().addingTimeInterval(Self.pauseSeconds) }
    /// "Depois": ask again in 20 minutes.
    func later() { nudge = nil; snoozedUntil = Date().addingTimeInterval(20 * 60) }
    /// Design previews only.
    func preview(minutes: Int) { nudge = Nudge(minutes: minutes, since: Date().addingTimeInterval(Double(-minutes * 60))) }
}
