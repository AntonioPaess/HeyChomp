import AVFoundation
import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var phase
    @State private var alerts = UNAuthorizationStatus.notDetermined

    @AppStorage(Look.key) private var look = Look.dark.rawValue
    @AppStorage(DisplayUnits.currencyKey) private var currency = ""
    @AppStorage(DisplayUnits.measureKey) private var measure = ""

    var body: some View {
        ScreenScroll {
            Text(tr("Ajustes", "Settings")).font(Typography.title).accessibilityAddTraits(.isHeader)
            link(.account) {
                HStack(spacing: 14) {
                    PersonBadge(name: app.userName, size: 44)
                    ValueRow(title: app.userName.isEmpty ? tr("Sua conta", "Your account") : app.userName, detail: tr("Conta, privacidade e dados", "Account, privacy and data"), opens: true)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: tr("Quanto a equipe faz sozinha", "How much the team does on its own"))
                AutonomyPicker()
            }
            .card()

            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: tr("Avisos", "Alerts"))
                alertToggle(tr("15 minutos antes de cada evento", "15 minutes before each event"), \.eventAlerts) { on in await Alerts.events(app.agenda.events, on: on) }
                alertToggle(tr("Bom dia, às 8h", "Good morning, at 8 AM"), \.morningSummary) { on in Alerts.morning(on) }
                alertToggle(tr("Levantar de hora em hora", "Stand up every hour"), \.standReminders) { on in await Alerts.stand(on) }
                if alerts == .denied { Text(tr("As notificações estão desligadas nos Ajustes do iPhone.", "Notifications are turned off in iPhone Settings.")).font(.footnote).foregroundStyle(Palette.warning) }
            }
            .card()

            VStack(alignment: .leading, spacing: 4) {
                CardTitle(title: tr("Metas", "Goals"))
                Stepper(tr("Foco: \(Clock.span(minutes: app.focus.dailyGoal)) por dia", "Focus: \(Clock.span(minutes: app.focus.dailyGoal)) a day"), value: Binding(get: { app.focus.dailyGoal }, set: { value in app.changeFocus { $0.dailyGoal = value } }), in: 15...600, step: 15)
                Stepper(tr("Sono: \(Clock.span(minutes: app.profile.sleepGoalMinutes))", "Sleep: \(Clock.span(minutes: app.profile.sleepGoalMinutes))"), value: Binding(get: { app.profile.sleepGoalMinutes }, set: { app.profile.sleepGoalMinutes = $0 }), in: 300...660, step: 15)
                Stepper(tr("Passos: \(app.profile.stepGoal.formatted(.number.locale(AppLanguage.locale)))", "Steps: \(app.profile.stepGoal.formatted(.number.locale(AppLanguage.locale)))"), value: Binding(get: { app.profile.stepGoal }, set: { app.profile.stepGoal = $0 }), in: 1000...30000, step: 500)
            }
            .font(.callout).card()

            VStack(alignment: .leading, spacing: 2) {
                CardTitle(title: tr("O que a equipe usa", "What the team uses"))
                AccessRows()
            }
            .card()

            HStack {
                CardTitle(title: tr("Aparência", "Appearance"))
                Spacer()
                Picker(tr("Aparência", "Appearance"), selection: $look) { ForEach(Look.allCases) { Text($0.title).tag($0.rawValue) } }.labelsHidden()
            }
            .font(.callout).tint(Palette.muted).card()

            VStack(alignment: .leading, spacing: 4) {
                CardTitle(title: tr("Moeda e medidas", "Currency and units"))
                Picker(tr("Moeda", "Currency"), selection: Binding(get: { DisplayCurrency(rawValue: currency) ?? DisplayUnits().currency }, set: { currency = $0.rawValue })) { ForEach(DisplayCurrency.allCases) { Text($0.title(AppLanguage.english)).tag($0) } }
                Picker(tr("Medidas", "Units"), selection: Binding(get: { DisplayMeasure(rawValue: measure) ?? DisplayUnits().measure }, set: { measure = $0.rawValue })) { ForEach(DisplayMeasure.allCases) { Text($0.title(AppLanguage.english)).tag($0) } }
                Text(tr("As medidas valem para peso e distância. A moeda vale para os preços que a equipe estima. Suas contas e extratos continuam na moeda do banco.", "Units apply to weight and distance. Currency applies to prices the team estimates. Your bills and statements stay in the bank's currency.")).font(.footnote).foregroundStyle(Palette.muted)
            }
            .font(.callout).tint(Palette.muted).card()

            link(.appIcon) { ValueRow(title: tr("Ícone do app", "App icon"), opens: true) }
            Button { router.path.removeAll(); app.profile.finishedOnboarding = false } label: {
                ValueRow(title: tr("Rever a apresentação", "See the introduction again"), detail: tr("Nada do que você guardou muda", "Nothing you saved changes"), opens: true).card()
            }
            .buttonStyle(.hapticPlain)
            link(.mac) { ValueRow(title: "Mac", detail: tr("Uso de IA e saúde", "AI usage and health"), value: app.mac.isLinked ? tr("ligado", "linked") : "", tint: Palette.muted, opens: true) }
            if let power = app.macPower { link(.awake) { ValueRow(title: "Keep Awake", detail: tr("Manter o Mac acordado", "Keep your Mac awake"), value: AwakeWords.short(power), tint: power.isOn() ? Palette.accent : Palette.muted, opens: true) } }
            link(.vault) { ValueRow(title: tr("Cofre", "Vault"), detail: tr("Contas ligadas e quem mexeu em quê", "Linked accounts and who touched what"), opens: true) }
            CloudCard(cloud: app.cloud)
            if let problem = TeamBrain.problem { Text(problem).font(.footnote).foregroundStyle(Palette.muted) }
            else { Text(app.cloud.offer?.asks == true && app.cloud.offer?.team == true ? tr("A equipe, os bots e os projetos respondem pelo seu Mac, com as IAs que ele tem. Pedidos simples de agenda, lembretes e finanças são feitos aqui; com um modelo do Mac escolhido, vão para ele. Saúde é sempre respondida no iPhone.", "The team, bots and projects answer through your Mac, with the AIs it has. Simple calendar, reminder and finance requests are done here; with a Mac model chosen, they go to it. Health is always answered on the iPhone.") : app.cloud.offer?.asks == true ? tr("Os bots e a Ada respondem pelo seu Mac, com as IAs que ele tem. O resto da equipe usa o modelo da Apple.", "Bots and Ada answer through your Mac, with the AIs it has. The rest of the team uses Apple's model.") : tr("As conversas usam o modelo da Apple, no próprio iPhone. Nada vai para servidor.", "Conversations use Apple's model, on the iPhone itself. Nothing goes to a server.")).font(.footnote).foregroundStyle(Palette.muted) }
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

/// O que é igual no iPhone e no Mac, no iCloud da pessoa.
private struct CloudCard: View {
    @ObservedObject var cloud: CloudSync
    @State private var stopping = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("iCloud", isOn: Binding(get: { cloud.isOn }, set: { if $0 { cloud.turnOn() } else { stopping = true } })).font(.callout)
            Text(cloud.status(AppLanguage.english)).font(.footnote).foregroundStyle(cloud.problem == .full || cloud.problem == .noAccount ? Palette.warning : Palette.muted)
            Text(tr("Projetos, bots, conversas, finanças, diário e foco ficam iguais no iPhone e no Mac. Os pedidos ao Mac também passam por aqui e saem do iCloud assim que a resposta chega. Ocupa o seu espaço no iCloud, 5 GB no plano grátis, divididos com fotos e backup. É só texto, então pesa pouco. Se encher, tudo continua salvo aqui. Sua saúde nunca vai para o iCloud.", "Projects, bots, chats, finances, journal and focus stay the same on iPhone and Mac. Requests to the Mac also pass through here and leave iCloud as soon as the answer arrives. It uses your iCloud space, 5 GB on the free plan, shared with photos and backup. It is only text, so it weighs little. If it fills up, everything stays saved here. Your health never goes to iCloud.")).font(.footnote).foregroundStyle(Palette.muted)
        }
        .card()
        .confirmationDialog(tr("Parar de sincronizar com o Mac?", "Stop syncing with your Mac?"), isPresented: $stopping, titleVisibility: .visible) {
            Button(tr("Só neste iPhone", "Only on this iPhone")) { Task { await cloud.turnOff() } }
            Button(tr("Apagar também do iCloud", "Also erase from iCloud"), role: .destructive) { Task { await cloud.turnOff(erasing: true) } }
        } message: { Text(tr("Tudo continua salvo neste iPhone e no Mac.", "Everything stays saved on this iPhone and on your Mac.")) }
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
            row(.gantt, tr("Calendário", "Calendar"), tr("Gantt mostra seu dia", "Gantt shows your day"), app.agenda.canReadCalendar ? .allowed : app.agenda.calendarAccess == .notDetermined ? .ask : .denied) { await app.agenda.requestCalendar() }
            row(.gantt, tr("Lembretes", "Reminders"), tr("Gantt cria o que você pedir", "Gantt creates what you ask for"), app.agenda.canUseReminders ? .allowed : app.agenda.reminderAccess == .notDetermined ? .ask : .denied) { await app.agenda.requestReminders() }
            if app.health.isAvailable {
                row(.rita, tr("Saúde", "Health"), tr("Rita lê sono, passos e treinos", "Rita reads sleep, steps and workouts"), app.health.hasAsked ? .asked : .ask) { await app.health.request() }
            }
            if includesAlerts {
                row(.chomp, tr("Notificações", "Notifications"), tr("foco, eventos e lembretes", "focus, events and reminders"), alerts == .authorized ? .allowed : alerts == .denied ? .denied : .ask) { await Alerts.request() }
            }
            row(.chomp, tr("Microfone e fala", "Microphone and speech"), tr("só enquanto você fala com alguém", "only while you talk to someone"), canHear ? .allowed : askedToHear ? .denied : .ask) { _ = await SpeechInput.requestAccess() }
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
            case .allowed: Text(tr("Liberado", "Allowed")).font(.subheadline).foregroundStyle(Palette.muted)
            // O iOS não conta ao app se a leitura da Saúde foi negada.
            case .asked: Text(tr("Pedido", "Asked")).font(.subheadline).foregroundStyle(Palette.muted)
            case .ask: Button(tr("Permitir", "Allow")) { Task { await request(); await update() } }.font(.subheadline.weight(.medium)).foregroundStyle(Palette.accent)
            case .denied: Button(tr("Ajustes", "Settings")) { openSettings() }.font(.subheadline.weight(.medium)).foregroundStyle(Palette.warning)
            }
        }
        .padding(.vertical, 7)
    }
}
