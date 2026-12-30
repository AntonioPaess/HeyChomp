import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var phase

    var body: some View {
        @Bindable var router = router
        @Bindable var app = app
        Group {
            if app.profile.finishedOnboarding {
                NavigationStack(path: $router.path) {
                    MainTabs().navigationDestination(for: Route.self, destination: destination)
                }
            } else {
                OnboardingView()
            }
        }
        .sheet(item: $router.sheet) { sheet in
            Group {
                switch sheet {
                case .newProject: ProjectForm()
                case .editProject(let id): ProjectForm(editing: app.project(id))
                case .newBot(let project): BotForm(projectID: project)
                case .editBot(let id, let project): BotForm(projectID: project, editing: app.bot(id))
                case .request(let id): RequestSheet(id: id)
                }
            }
            .buttonStyle(.haptic)
        }
        .fullScreenCover(item: $router.voice) { kind in TalkView(kind: kind).buttonStyle(.haptic) }
        .alert(tr("Não salvou", "Not saved"), isPresented: Binding(get: { app.saveProblem != nil }, set: { if !$0 { app.saveProblem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(app.saveProblem ?? "") }
        .onOpenURL { url in if app.profile.finishedOnboarding { router.open(url) } }
        .onChange(of: phase, initial: true) { _, phase in
            if phase == .background { AwayRefresh.plan(); Task { await app.finishCloud() } }
            guard phase == .active else { return }
            Task { await app.refresh() }
        }
        .task(id: phase) { if phase == .active { await app.keepUp() } }
        .task(id: phase) { if phase == .active { await app.keepDesk() } }
        .task(id: phase) { if phase == .active { await app.keepTalks() } }
        // Fecha a sessão na hora certa com o app aberto.
        .task(id: app.focus.endsAt) {
            guard let end = app.focus.endsAt else { return }
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow) + 0.2))
            if !Task.isCancelled { app.changeFocus { _ in } }
        }
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case .agent(.chomp): ChompView()
        case .agent(.rita): RitaView()
        case .agent(.ada): AdaView()
        case .agent(.gantt): GanttView()
        case .agent(.elinor): ElinorView()
        case .agent(.toni): ToniView()
        case .chat(let kind): ChatView(kind: kind)
        case .spending: SpendingView()
        case .commitments: CommitmentsView()
        case .accounts: AccountsView()
        case .project(let id): ProjectView(id: id)
        case .bot(let id): BotView(id: id)
        case .account: AccountView()
        case .deleteAccount: DeleteAccountView()
        case .appIcon: AppIconPickerView(viewModel: AppIconPickerViewModel(service: SystemAppIconService()))
        case .mac: MacView()
        case .usage: UsageView()
        case .vault: VaultView()
        case .awake: AwakeView()
        case .usageGroup(let id): UsageGroupView(id: id)
        }
    }
}

private struct MainTabs: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        Group {
            switch router.tab {
            case .today: TodayView()
            case .chats: ConversationsView()
            case .projects: ProjectsView()
            case .settings: SettingsView()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(AppRouter.Tab.allCases, id: \.self) { tab in
                    Button { router.tab = tab } label: {
                        Text(tab.title).font(.footnote.weight(router.tab == tab ? .semibold : .regular))
                            .foregroundStyle(router.tab == tab ? Palette.ink : Palette.muted)
                            .frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle())
                    }
                    .buttonStyle(.hapticPlain)
                    .accessibilityAddTraits(router.tab == tab ? [.isSelected, .isTabBar] : .isTabBar)
                }
            }
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.bubble))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.hairline))
            .padding(.horizontal, 14).padding(.top, 8)
            .background(Palette.page.ignoresSafeArea())
        }
    }
}
