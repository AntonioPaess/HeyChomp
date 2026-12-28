import SwiftUI

/// Menu bar popover: what is running now, with one or two actions. Settings forms live
/// in the main window; the other quick tools stay one menu away.
struct MenuBarView: View {
    @StateObject private var viewModel: MenuBarViewModel
    @EnvironmentObject private var assistant: AssistantViewModel
    @EnvironmentObject private var notch: NotchWidgetViewModel
    @EnvironmentObject private var activation: ActivationController
    @EnvironmentObject private var preferences: CompanionPreferences
    @Environment(\.openWindow) private var openWindow
    @Environment(\.islandPreview) private var preview
    init(initialPage: String = "Companion") { _viewModel = StateObject(wrappedValue: MenuBarViewModel(initialPage: initialPage)) }

    @State private var showsAllTools = false
    private var en: Bool { activation.voiceLanguage.hasPrefix("en") }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if viewModel.page == .companion {
                HStack(spacing: 9) {
                    AgentPortrait(persona: .sig, size: 28)
                    Text(verbatim: "HeyChomp").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    if !notch.snapshot.works.isEmpty { Text(en ? "\(notch.snapshot.works.count) working" : "\(notch.snapshot.works.count) trabalhando").font(.system(size: 11.5)).foregroundStyle(CompanionStyle.accent) }
                }.padding(.horizontal, 6).padding(.bottom, 6)
                IslandAskField(notch: notch, activation: activation, en: en).padding(.bottom, 6)
                if !notch.snapshot.approvals.isEmpty {
                    label(en ? "Needs you" : "Precisa de você")
                    ForEach(notch.snapshot.approvals.prefix(3)) { approval in
                        MenuAgentRow(face: approval.persona, title: approval.headline(en), detail: approval.detail(en), trailing: AnyView(HStack(spacing: 6) {
                            if approval.fits(34) { Button(en ? "Allow" : "Permitir") { notch.answer(approval, allow: true) }.buttonStyle(IslandActionStyle(primary: true, height: 24)) }
                            Button(en ? "see" : "ver") { notch.reviewApprovals() }.buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                        }), action: { notch.reviewApprovals() })
                    }
                }
                if !notch.snapshot.works.isEmpty || assistant.hasTimerActivity || notch.keepAwake.enabled || notch.ritaNudges.nudge != nil {
                    label(en ? "Team now" : "Equipe agora")
                    ForEach(notch.snapshot.works.prefix(4)) { work in
                        MenuAgentRow(face: work.persona, title: "\(work.persona.title) · \(work.detail)", trailing: AnyView(IslandProgressMark(work: work)), action: { if case .chat(let id) = work.source { notch.openChat(id) } else { notch.show() } })
                    }
                    if assistant.hasTimerActivity {
                        MenuAgentRow(face: .rita, title: "Rita · " + NSLocalizedString(assistant.activityTitle, comment: ""), trailing: AnyView(Text(verbatim: assistant.compactTimeLabel).font(.system(size: 12.5)).monospacedDigit()), action: { notch.showTimer() })
                    }
                    if notch.keepAwake.enabled { MenuAwakeRow(controller: notch.keepAwake, en: en) { viewModel.page = .keepAwake } }
                    IslandNudgeRow(nudges: notch.ritaNudges, en: en).padding(.horizontal, 8)
                }
                Divider().padding(.vertical, 5).padding(.horizontal, 8)
                MenuRow(title: en ? "Talk to Chomp" : "Falar com o Chomp", shortcut: activation.voiceShortcut?.label) { activation.toggleListening() }
                MenuRow(title: "Timers") { viewModel.page = .timers }
                MenuRow(title: "All tools", trailing: showsAllTools ? "chevron.down" : "chevron.right") { showsAllTools.toggle() }
                if showsAllTools {
                    ForEach(MenuPage.allCases.filter { $0 != .companion && $0 != .timers && $0 != .avatars }, id: \.self) { item in
                        MenuRow(symbol: item.symbol, title: LocalizedStringKey(item.rawValue), indent: true) { viewModel.page = item }
                    }
                }
                MenuRow(title: notch.isQuiet ? (en ? "Turn notices back on" : "Voltar a avisar") : (en ? "Do not disturb for 1 hour" : "Não perturbe por 1 hora")) { if notch.isQuiet { notch.endQuiet() } else { notch.quietForAnHour() } }
                Divider().padding(.vertical, 5).padding(.horizontal, 8)
                MenuRow(title: "Open HeyChomp", shortcut: "⌘O") { openWindow(id: "main"); notch.focusMainWindow() }.keyboardShortcut("o")
                MenuRow(title: "Settings…", shortcut: "⌘,") { openWindow(id: "main"); notch.openSettings() }.keyboardShortcut(",")
                MenuRow(title: "Quit") { NSApp.terminate(nil) }
            } else {
                Button { viewModel.page = .companion } label: { Label("Chomp", systemImage: "chevron.left") }
                    .buttonStyle(.borderless).font(WorkspaceTypography.section).padding(.bottom, 6)
                toolPage.fixedSize(horizontal: false, vertical: true).environment(\.pageFit, PageFit(width: 300))
            }
        }.padding(10).frame(width: 320).foregroundStyle(CompanionStyle.ink)
            .background { CompanionStyle.surface }.preferredColorScheme(preferences.appearance.colorScheme)
            .environment(\.workspaceGlass, true).environment(\.surfaceGlassEnabled, preferences.windowGlass).environment(\.islandReduceMotion, preferences.usesReducedMotion).focusEffectDisabled()
            .environment(\.companionMotionEnabled, preferences.characterMotion)
    }

    private func label(_ text: String) -> some View {
        Text(verbatim: text).font(.system(size: 11, weight: .medium)).foregroundStyle(CompanionStyle.muted).padding(.horizontal, 8).padding(.top, 6).padding(.bottom, 2)
    }

    @ViewBuilder private var toolPage: some View {
        switch viewModel.page {
        case .companion: EmptyView()
        case .desktop: ScrollView { DesktopToolsView(model: notch.desktop, compact: true) }.frame(height: 480)
        case .calendar: tall { CalendarView(model: notch.calendar, events: notch.events, compact: true) }
        case .files: FilesView(model: notch.files, compact: true)
        case .capture: CaptureToolsView(model: notch.capture, compact: true)
        case .timers: FocusPage(awake: notch.keepAwake, en: en, animates: animates, timerOnly: true, onStart: { notch.showIsland() })
        case .ai: tall { AIUsageOverview(en: en, onOpenRoom: { notch.showAgentRoom() }) }
        case .audio: tall { AudioControlsView().environmentObject(notch.audio) }
        case .clipboard: ClipboardHistoryView(clipboard: notch.clipboard, compact: true, dismiss: { notch.hide() })
        case .system: tall { SystemPage(monitor: notch.monitor, en: en) }
        case .keepAwake: KeepAwakeCard(controller: notch.keepAwake, en: en, animates: animates)
        case .displayPower: DisplayPowerView(controller: notch.displayPower)
        case .avatars: CompanionTeamGallery(animates: animates, compact: true)
        }
    }
    private var animates: Bool { preferences.characterMotion && !preferences.usesReducedMotion }
    /// Páginas longas rolam dentro do menu em vez de passar da tela.
    private func tall<Page: View>(@ViewBuilder _ page: () -> Page) -> some View { ScrollView { page() }.scrollIndicators(.hidden).frame(height: 560) }
}

/// "Em andamento": the same running rows in the popover and on Hoje.
struct RunningNowSection: View {
    var showsEmptyActions = false
    var hidesWhenEmpty = false
    var perches = false
    @EnvironmentObject private var assistant: AssistantViewModel
    @EnvironmentObject private var notch: NotchWidgetViewModel
    private var running: Bool { notch.keepAwake.enabled || assistant.hasTimerActivity }

    var body: some View {
        if hidesWhenEmpty && !running { EmptyView() } else { content }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsEmptyActions { RitaNudgeRow(nudges: notch.ritaNudges, compact: true) }
            Text("Running now").font(WorkspaceTypography.caption.weight(.semibold)).foregroundStyle(CompanionStyle.muted)
            if notch.keepAwake.enabled { KeepAwakeRunningRow(controller: notch.keepAwake).perched(.sig, enabled: perches).padding(.top, perches ? 40 : 0) }
            if assistant.hasTimerActivity { timerRow.perched(.rita, enabled: perches).padding(.top, perches ? 40 : 0) }
            if !notch.keepAwake.enabled && !assistant.hasTimerActivity {
                Text("Nothing running.").font(WorkspaceTypography.body).foregroundStyle(CompanionStyle.muted)
                if showsEmptyActions {
                    HStack(spacing: 8) {
                        Button("Talk to Chomp") { notch.show() }.buttonStyle(CompanionButtonStyle(primary: true, compact: true)).lineLimit(1).fixedSize()
                        Button("Keep awake for 1 hour") {
                            notch.keepAwake.request.mode = .duration; notch.keepAwake.request.minutes = 60; notch.keepAwake.start()
                        }.buttonStyle(CompanionButtonStyle(compact: true)).lineLimit(1).fixedSize()
                    }.padding(.top, 2)
                }
            }
        }
    }

    private var timerRow: some View {
        HStack(spacing: 10) {
            Capsule().fill(CompanionStyle.wash(.rita)).frame(width: 3, height: 16).accessibilityHidden(true)
            Image(systemName: assistant.activeTimerMode.symbol).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(assistant.activityTitle)).font(WorkspaceTypography.body)
                Text("Rita").font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted)
            }
            Spacer()
            Text(assistant.compactTimeLabel).font(.system(size: 15, weight: .semibold).monospacedDigit())
            Button("Show") { notch.showIsland() }.buttonStyle(CompanionButtonStyle(compact: true))
        }
        .padding(12).background(CompanionStyle.edge.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct KeepAwakeRunningRow: View {
    @ObservedObject var controller: KeepAwakeViewModel
    private var fraction: Double? {
        guard controller.request.mode == .duration, let left = controller.remaining else { return nil }
        let total = Double(controller.request.minutes) * 60
        return total > 0 ? min(1, max(0, 1 - left / total)) : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle().fill(controller.missing.isEmpty ? CompanionStyle.accent : .orange).frame(width: 6, height: 6).accessibilityHidden(true)
                Label("Keep Awake", systemImage: "cup.and.saucer.fill").font(WorkspaceTypography.body)
                Spacer()
                if let left = controller.remaining {
                    Text(Duration.seconds(left).formatted(.time(pattern: .hourMinuteSecond)))
                        .font(.system(size: 15, weight: .semibold).monospacedDigit())
                        .contentTransition(.numericText(countsDown: true))
                } else { Text("No limit").font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted) }
            }
            if let fraction {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(CompanionStyle.edge.opacity(0.10))
                        Capsule().fill(CompanionStyle.accent).frame(width: proxy.size.width * fraction)
                    }
                }.frame(height: 4).accessibilityHidden(true)
            }
            Text(LocalizedStringKey(controller.status)).font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted)
            HStack(spacing: 8) {
                if controller.remaining != nil {
                    Button("Extend 30 min") { extend(30) }.buttonStyle(CompanionButtonStyle(primary: true, compact: true))
                }
                Spacer()
                Button("Stop") { controller.stop() }.buttonStyle(CompanionButtonStyle(compact: true))
            }
        }
        .padding(12).background(CompanionStyle.edge.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func extend(_ minutes: Int) {
        let left = Int(((controller.remaining ?? 0) / 60).rounded(.up))
        controller.request.mode = .duration
        controller.request.minutes = min(1440, left + minutes)
        controller.start()
    }
}

/// The nudge primitive at size L/M: who noticed, what, evidence, one action, dismissal.
struct RitaNudgeRow: View {
    @ObservedObject var nudges: RitaStandNudges
    var compact = false
    /// Island style: Rita steps forward and says it in a speech bubble.
    var bubble = false
    var body: some View {
        if let nudge = nudges.nudge, bubble {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Text("\(nudge.minutes) min at the Mac without a break").font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    Button("Stand up") { nudges.standUp() }.buttonStyle(.plain).modifier(ChompPill(primary: true))
                    Button("Later") { nudges.later() }.buttonStyle(.plain).modifier(ChompPill())
                }
                .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 7)
                .background(CompanionStyle.wash(.rita).opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(CompanionStyle.wash(.rita).opacity(0.28), lineWidth: 0.75) }
                // Rita leaves the team row and peeks over her own card.
                .perched(.rita, animates: true, size: 42)
            }
            // Rita peeks into the free space beside Chomp's actions, so the team below keeps its place.
            .padding(.top, 2)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Rita"))
        } else if let nudge = nudges.nudge {
            HStack(alignment: .top, spacing: 12) {
                // Rita peeks over the card in the full layout, so her avatar only shows when compact.
                if compact { AvatarView(persona: .rita, size: 24, speaking: true) }
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(nudge.minutes) min at the Mac without a break").font(WorkspaceTypography.body.weight(.semibold))
                    if !compact {
                        Text("No break since \(nudge.since.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 12)).foregroundStyle(CompanionStyle.ink.opacity(0.8))
                    }
                    HStack(spacing: 8) {
                        Button("Stand up") { nudges.standUp() }.buttonStyle(CompanionButtonStyle(primary: true, compact: true))
                        Button("Later") { nudges.later() }.buttonStyle(CompanionButtonStyle(compact: true))
                    }.padding(.top, 4)
                }
                Spacer(minLength: 0)
                Button { nudges.later() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)) }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).accessibilityLabel(Text("Dismiss"))
            }
            .padding(12)
            .background(CompanionStyle.edge.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .perched(.rita, enabled: !compact)
            .padding(.top, compact ? 0 : 40)
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Rita"))
        }
    }
}

/// Uma pessoa da equipe no menu: rosto, o que faz e a resposta à direita.
private struct MenuAgentRow: View {
    let face: LocalChatPersona
    let title: String
    var detail: String? = nil
    let trailing: AnyView
    let action: () -> Void
    @State private var hovered = false
    var body: some View {
        HStack(spacing: 10) {
            Button(action: action) {
                HStack(spacing: 10) {
                    AgentRingAvatar(persona: face, size: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: title).font(.system(size: 13)).lineLimit(1)
                        if let detail, !detail.isEmpty { Text(verbatim: detail).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            trailing
        }
        .padding(.horizontal, 8).frame(height: detail == nil ? 32 : 42)
        .background(hovered ? CompanionStyle.edge.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onHover { hovered = $0 }
    }
}

private struct MenuAwakeRow: View {
    @ObservedObject var controller: KeepAwakeViewModel
    let en: Bool
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Circle().fill(controller.missing.isEmpty ? CompanionStyle.accent : .orange).frame(width: 7, height: 7).frame(width: 22)
                Text(verbatim: "Keep Awake").font(.system(size: 13))
                Spacer(minLength: 0)
                Group {
                    if !controller.missing.isEmpty { Text(verbatim: AwakeCondition.waiting(controller.missing, english: en)) }
                    else if let left = controller.remaining { Text(Duration.seconds(left).formatted(.time(pattern: .hourMinuteSecond))).monospacedDigit() } else { Text(en ? "on" : "ligado") }
                }.font(.system(size: 12.5)).foregroundStyle(CompanionStyle.muted)
            }.padding(.horizontal, 8).frame(height: 32).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// Uma linha de menu: título, atalho à direita e realce na largura toda.
private struct MenuRow: View {
    var symbol: String? = nil
    let title: LocalizedStringKey
    var trailing: String? = nil
    var shortcut: String? = nil
    var indent = false
    let action: () -> Void
    @State private var hovered = false
    init(symbol: String? = nil, title: LocalizedStringKey, trailing: String? = nil, shortcut: String? = nil, indent: Bool = false, action: @escaping () -> Void) {
        self.symbol = symbol; self.title = title; self.trailing = trailing; self.shortcut = shortcut; self.indent = indent; self.action = action
    }
    init(title: String, trailing: String? = nil, shortcut: String? = nil, action: @escaping () -> Void) {
        self.init(title: LocalizedStringKey(title), trailing: trailing, shortcut: shortcut, action: action)
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let symbol { Image(systemName: symbol).font(.system(size: 13)).frame(width: 20).foregroundStyle(CompanionStyle.muted) }
                Text(title).font(.system(size: 13))
                Spacer(minLength: 0)
                if let shortcut { Text(verbatim: shortcut).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
                if let trailing { Image(systemName: trailing).font(.system(size: 10, weight: .semibold)).foregroundStyle(CompanionStyle.muted) }
            }
            .padding(.leading, indent ? 18 : 8).padding(.trailing, 8).frame(height: 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hovered ? CompanionStyle.edge.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovered = $0 }
    }
}
