import AVFoundation
import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var phase
    @State private var alerts = UNAuthorizationStatus.notDetermined

    var body: some View {
        ScreenScroll {
            Text("Ajustes").font(Typography.title).accessibilityAddTraits(.isHeader)
            link(.account) {
                HStack(spacing: 14) {
                    PersonBadge(name: app.userName, size: 44)
                    ValueRow(title: app.userName.isEmpty ? "Sua conta" : app.userName, detail: "Conta, privacidade e dados", opens: true)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: "Quanto a equipe faz sozinha")
                AutonomyPicker()
            }
            .card()

            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: "Avisos")
                alertToggle("15 minutos antes de cada evento", \.eventAlerts) { on in await Alerts.events(app.agenda.events, on: on) }
                alertToggle("Bom dia, às 8h", \.morningSummary) { on in Alerts.morning(on) }
                alertToggle("Levantar de hora em hora", \.standReminders) { on in await Alerts.stand(on) }
                if alerts == .denied { Text("As notificações estão desligadas nos Ajustes do iPhone.").font(.footnote).foregroundStyle(Palette.warning) }
            }
            .card()

            VStack(alignment: .leading, spacing: 4) {
                CardTitle(title: "Metas")
                Stepper("Foco: \(Clock.span(minutes: app.focus.dailyGoal)) por dia", value: Binding(get: { app.focus.dailyGoal }, set: { value in app.changeFocus { $0.dailyGoal = value } }), in: 15...600, step: 15)
                Stepper("Sono: \(Clock.span(minutes: app.profile.sleepGoalMinutes))", value: Binding(get: { app.profile.sleepGoalMinutes }, set: { app.profile.sleepGoalMinutes = $0 }), in: 300...660, step: 15)
                Stepper("Passos: \(app.profile.stepGoal.formatted(.number.locale(Locale(identifier: "pt_BR"))))", value: Binding(get: { app.profile.stepGoal }, set: { app.profile.stepGoal = $0 }), in: 1000...30000, step: 500)
            }
            .font(.callout).card()

            VStack(alignment: .leading, spacing: 2) {
                CardTitle(title: "O que a equipe usa")
                AccessRows()
            }
            .card()

            link(.appIcon) { ValueRow(title: "Ícone do app", opens: true) }
            link(.mac) { ValueRow(title: "Mac", value: "em breve", tint: Palette.muted, opens: true) }
            if let problem = TeamBrain.problem { Text(problem).font(.footnote).foregroundStyle(Palette.muted) }
            else { Text("As conversas usam o modelo da Apple, no próprio iPhone. Nada vai para servidor.").font(.footnote).foregroundStyle(Palette.muted) }
        }
        .task(id: phase) { alerts = await Alerts.status() }
    }

    private func link(_ route: Route, @ViewBuilder label: () -> some View) -> some View {
        Button { router.push(route) } label: { label().card() }.buttonStyle(.hapticPlain)
    }

    private func alertToggle(_ title: String, _ key: WritableKeyPath<Profile, Bool>, apply: @escaping @MainActor (Bool) async -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { app.profile[keyPath: key] }, set: { on in
            Task {
                let allowed = on ? await Alerts.request() : false
                app.profile[keyPath: key] = allowed
                await apply(allowed)
                alerts = await Alerts.status()
            }
        }))
        .font(.callout)
    }
}

struct AutonomyPicker: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ForEach(Profile.Autonomy.allCases) { level in
            let isSelected = app.profile.autonomy == level
            Button { app.profile.autonomy = level } label: {
                HStack(spacing: 14) {
                    Circle().strokeBorder(isSelected ? Palette.accent : Palette.muted, lineWidth: isSelected ? 7 : 1.5).frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(level.title).font(.callout)
                        Text(level.detail).font(.footnote).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: Metrics.insetRadius, style: .continuous).fill(isSelected ? Palette.accent.opacity(0.08) : Palette.inset))
                .overlay(RoundedRectangle(cornerRadius: Metrics.insetRadius, style: .continuous).strokeBorder(isSelected ? Palette.accent : .clear))
                .contentShape(Rectangle())
            }
            .buttonStyle(.hapticPlain).accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }
}

/// Cada acesso com o estado de verdade. "Permitir" abre a pergunta do sistema.
struct AccessRows: View {
    var includesAlerts = false
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @State private var alerts = UNAuthorizationStatus.notDetermined
    @State private var canHear = false
    @State private var askedToHear = false

    private enum Status { case allowed, ask, denied, asked }

    var body: some View {
        Group {
            row(.gantt, "Calendário", "Gantt mostra seu dia", app.agenda.canReadCalendar ? .allowed : app.agenda.calendarAccess == .notDetermined ? .ask : .denied) { await app.agenda.requestCalendar() }
            row(.gantt, "Lembretes", "Gantt cria o que você pedir", app.agenda.canUseReminders ? .allowed : app.agenda.reminderAccess == .notDetermined ? .ask : .denied) { await app.agenda.requestReminders() }
            if app.health.isAvailable {
                row(.rita, "Saúde", "Rita lê sono, passos e treinos", app.health.hasAsked ? .asked : .ask) { await app.health.request() }
            }
            if includesAlerts {
                row(.chomp, "Notificações", "foco, eventos e lembretes", alerts == .authorized ? .allowed : alerts == .denied ? .denied : .ask) { await Alerts.request() }
            }
            row(.chomp, "Microfone e fala", "só enquanto você fala com alguém", canHear ? .allowed : askedToHear ? .denied : .ask) { _ = await SpeechInput.requestAccess() }
        }
        .task(id: phase) { await update() }
    }

    private func update() async {
        alerts = await Alerts.status()
        canHear = SpeechInput.isAllowed
        askedToHear = SpeechInput.wasDenied
    }

    private func row(_ agent: Agent, _ title: String, _ detail: String, _ status: Status, request: @escaping @MainActor () async -> Void) -> some View {
        HStack(spacing: 12) {
            AgentAvatar(agent: agent, size: 36, showsRing: false)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout)
                Text(detail).font(.footnote).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 6)
            switch status {
            case .allowed: Text("Liberado").font(.subheadline).foregroundStyle(Palette.muted)
            // O iOS não conta ao app se a leitura da Saúde foi negada.
            case .asked: Text("Pedido").font(.subheadline).foregroundStyle(Palette.muted)
            case .ask: Button("Permitir") { Task { await request(); await update() } }.font(.subheadline.weight(.medium)).foregroundStyle(Palette.accent)
            case .denied: Button("Ajustes") { openSettings() }.font(.subheadline.weight(.medium)).foregroundStyle(Palette.warning)
            }
        }
        .padding(.vertical, 7)
    }
}

/// O que o iPhone ainda não faz com o Mac, dito com clareza.
struct MacView: View {
    var body: some View {
        ScreenScroll {
            EmptyCard(title: "Ligar ao Mac: em breve", text: "O HeyChomp do Mac e o do iPhone ainda não conversam. Cada um guarda o que é dele.")
            VStack(alignment: .leading, spacing: 4) {
                CardTitle(title: "O que depende disso")
                ForEach(["Ver e aprovar o que roda no Mac", "PRs e uso de IA com a Ada", "E-mail com o Gantt", "Bots que usam arquivos e código", "Cofre de senhas"], id: \.self) { ValueRow(title: $0) }
            }
            .card()
        }
        .navigationTitle("Mac").navigationBarTitleDisplayMode(.inline)
    }
}
