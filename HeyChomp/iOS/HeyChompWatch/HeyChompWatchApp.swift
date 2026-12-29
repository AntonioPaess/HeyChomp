import SwiftUI

@main
struct HeyChompWatchApp: App {
    @State private var model = WatchModel()

    var body: some Scene {
        WindowGroup { TeamView().environment(model).tint(Palette.accent) }
    }
}

/// Primeira tela: o que espera a pessoa, a equipe e o dia.
struct TeamView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.scenePhase) private var phase

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.path) {
            TimelineView(.everyMinute) { context in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(model.snapshot.permits ?? []) { PermitCard(permit: $0) }
                        ForEach(model.snapshot.requests) { RequestCard(request: $0) }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 8) {
                            ForEach(Agent.allCases) { agent in
                                Button { model.path.append(agent) } label: {
                                    VStack(spacing: 3) { AgentAvatar(agent: agent, size: 50); Text(agent.name).font(.caption2) }.frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        if model.hasSnapshot { DayCard(now: context.date) }
                        else { Text(tr("Abra o HeyChomp no iPhone para trazer seu dia.", "Open HeyChomp on your iPhone to bring your day here.")).font(.footnote).foregroundStyle(Palette.muted) }
                    }
                    .padding(.horizontal, 2)
                }
            }
            .navigationTitle(tr("Equipe", "Team"))
            .navigationDestination(for: Agent.self) { AgentView(agent: $0) }
        }
        .alert("HeyChomp", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) { Button("OK") {} } message: { Text(model.problem ?? "") }
        .onChange(of: phase, initial: true) { _, phase in if phase == .active { Task { await model.send(.refresh, quietly: true) } } }
    }
}

struct RequestCard: View {
    let request: PendingRequest
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                AgentAvatar(agent: request.agent, size: 34)
                Text("\(request.title)?").font(.headline.weight(.medium))
                Spacer(minLength: 0)
            }
            Text(request.detail).font(.footnote).foregroundStyle(Palette.muted).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                Button(tr("Permitir", "Allow")) { answer(true) }.buttonStyle(WatchButton(isPrimary: true))
                Button(tr("Negar", "Deny")) { answer(false) }.buttonStyle(WatchButton())
            }
            .disabled(model.isBusy)
        }
        .padding(10).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.inset))
    }

    private func answer(_ allow: Bool) { Task { await model.send(.answer(request: request.id, allow: allow)) } }
}

/// O que um bot ou alguém da equipe quer fazer no Mac. Os botões vêm depois do texto inteiro.
struct PermitCard: View {
    let permit: SnapshotPermit
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let bot = permit.bot { BotFace(color: bot.color, trait: bot.trait, size: 34) } else { AgentAvatar(agent: permit.agent ?? .chomp, size: 34) }
                Text(permit.title).font(.headline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            Text(permit.place).font(.caption2).foregroundStyle(Palette.muted)
            Text(permit.text).font(.footnote).fixedSize(horizontal: false, vertical: true)
            if !permit.isSealed {
                HStack(spacing: 6) {
                    Button(tr("Permitir", "Allow")) { answer(true) }.buttonStyle(WatchButton(isPrimary: true))
                    Button(tr("Negar", "Deny")) { answer(false) }.buttonStyle(WatchButton())
                }
                .disabled(model.isBusy)
            }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.inset))
    }

    private func answer(_ allow: Bool) { Task { await model.send(.permit(id: permit.id, allow: allow)) } }
}

struct WatchButton: ButtonStyle {
    var isPrimary = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(isPrimary ? Palette.onAccent : Palette.ink)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(isPrimary ? Palette.accent : Palette.raised))
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}

private struct DayCard: View {
    let now: Date
    @Environment(WatchModel.self) private var model

    var body: some View {
        let snapshot = model.snapshot, next = snapshot.nextEvent(at: now)
        VStack(alignment: .leading, spacing: 6) {
            row(.gantt, next.map { "\(Clock.time($0.start)) \($0.title)" } ?? tr("Agenda livre", "Nothing scheduled"), next.map { Clock.relative($0.start, now: now) })
            row(.rita, tr("Foco \(Clock.span(minutes: snapshot.focus.minutes(on: now, now: now)))", "Focus \(Clock.span(minutes: snapshot.focus.minutes(on: now, now: now)))"), snapshot.sleepMinutes.map { tr("sono \(Clock.span(minutes: $0))", "sleep \(Clock.span(minutes: $0))") })
            if let money = snapshot.freeUntilPayday { row(.elinor, tr("\(money) livres", "\(money) free"), snapshot.nextPayment) }
        }
        .buttonStyle(.plain)
    }

    private func row(_ agent: Agent, _ title: String, _ detail: String?) -> some View {
        Button { model.path.append(agent) } label: {
            HStack(spacing: 8) {
                AgentAvatar(agent: agent, size: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.footnote).lineLimit(1)
                    if let detail { Text(detail).font(.caption2).foregroundStyle(Palette.muted).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(8).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.inset))
        }
    }
}

/// Um agente no pulso: a informação dele e uma bola para falar. Não é uma conversa: a resposta
/// ocupa a tela, sozinha, até a pessoa fechar.
struct AgentView: View {
    let agent: Agent
    @Environment(WatchModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var talk = WatchTalk()

    private var canTalk: Bool { !model.hasSnapshot || model.snapshot.canChat || WatchBrain.isReady }

    var body: some View {
        ZStack(alignment: .bottom) {
            if talk.phase == .listening { state(tr("Estou ouvindo", "I'm listening")) }
            else if talk.phase == .finishing || model.isAsking { state(tr("Pensando", "Thinking")) }
            else if let answer = model.answers[agent] { result(answer) }
            else { page }
            if canTalk, model.answers[agent] == nil || talk.phase != .idle { TalkBall(agent: agent, talk: talk) }
        }
        .ignoresSafeArea(edges: .bottom)
        .navigationTitle(agent.name)
        .onChange(of: phase) { if phase != .active { talk.cancel() } }
        .onDisappear { talk.cancel() }
        #if DEBUG
        .onAppear { if UserDefaults.standard.bool(forKey: "pretendTalk") { talk.pretend() } }
        #endif
    }

    private func state(_ text: String) -> some View {
        VStack(spacing: 6) {
            AgentAvatar(agent: agent, size: 64)
            Text(text).font(.footnote).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func result(_ line: WatchModel.Line) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    AgentAvatar(agent: line.speaker ?? agent, size: 30)
                    Text(line.text).font(.body).foregroundStyle(line.isFailure ? Palette.muted : Palette.ink).fixedSize(horizontal: false, vertical: true)
                }
                // O que a resposta deixou para a pessoa autorizar.
                ForEach(model.snapshot.requests) { RequestCard(request: $0) }
                Button(tr("Fechar", "Close")) { model.answers[agent] = nil }.buttonStyle(WatchButton())
            }
            .padding(.horizontal, 4).padding(.bottom, 20)
        }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let hint = talk.hint { Text(hint).font(.footnote).foregroundStyle(Palette.muted) }
                if !canTalk { Text(tr("Falar depende do Apple Intelligence no iPhone.", "Talking depends on Apple Intelligence on your iPhone.")).font(.caption2).foregroundStyle(Palette.muted) }
                TimelineView(.everyMinute) { AgentPage(agent: agent, now: $0.date) }
            }
            .padding(.horizontal, 2)
            // Espaço para a bola não cobrir o fim.
            .padding(.bottom, canTalk ? 74 : 20)
        }
        #if DEBUG
        .defaultScrollAnchor(UserDefaults.standard.bool(forKey: "showsEnd") ? .bottom : .top)
        #endif
    }
}

struct FocusPanel: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let focus = settled(at: context.date), now = context.date
            VStack(spacing: 8) {
                ZStack {
                    Circle().stroke(Palette.track, lineWidth: 8)
                    Circle().trim(from: 0, to: focus.progress(at: now)).stroke(Palette.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(Clock.countdown(focus.remaining(at: now))).font(.system(size: 27, weight: .light)).monospacedDigit()
                        Text(focus.isPaused ? tr("pausado", "paused") : focus.endsAt.map { tr("até \(Clock.time($0))", "until \(Clock.time($0))") } ?? tr("hoje \(Clock.span(minutes: focus.minutes(on: now, now: now)))", "today \(Clock.span(minutes: focus.minutes(on: now, now: now)))")).font(.caption2).foregroundStyle(Palette.muted)
                    }
                }
                .frame(width: 112, height: 112).padding(4).frame(maxWidth: .infinity)
                HStack(spacing: 6) {
                    if focus.isActive {
                        Button(focus.isPaused ? tr("Continuar", "Continue") : tr("Pausar", "Pause")) { send(focus.isPaused ? .resumeFocus : .pauseFocus) }.buttonStyle(WatchButton(isPrimary: true))
                        Button(tr("Encerrar", "End")) { send(.stopFocus) }.buttonStyle(WatchButton())
                    } else {
                        Button(tr("Começar", "Start")) { send(.focus(minutes: focus.minutes)) }.buttonStyle(WatchButton(isPrimary: true))
                        Button(tr("Levantei", "I stood up")) { send(.stood) }.buttonStyle(WatchButton())
                    }
                }
                .disabled(model.isBusy)
            }
        }
    }

    private func settled(at now: Date) -> FocusTimer {
        var focus = model.snapshot.focus
        focus.settle(at: now)
        return focus
    }

    private func send(_ command: WatchCommand) { Task { await model.send(command) } }
}
