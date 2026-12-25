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
                        else { Text("Abra o HeyChomp no iPhone para trazer seu dia.").font(.footnote).foregroundStyle(Palette.muted) }
                    }
                    .padding(.horizontal, 2)
                }
            }
            .navigationTitle("Equipe")
            .navigationDestination(for: Agent.self) { AgentView(agent: $0) }
        }
        .alert("HeyChomp", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) { Button("OK") {} } message: { Text(model.problem ?? "") }
        .onChange(of: phase, initial: true) { _, phase in if phase == .active { Task { await model.send(.refresh, quietly: true) } } }
    }
}

private struct RequestCard: View {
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
                Button("Permitir") { answer(true) }.buttonStyle(WatchButton(isPrimary: true))
                Button("Negar") { answer(false) }.buttonStyle(WatchButton())
            }
            .disabled(model.isBusy)
        }
        .padding(10).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.inset))
    }

    private func answer(_ allow: Bool) { Task { await model.send(.answer(request: request.id, allow: allow)) } }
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
            row(.gantt, next.map { "\(Clock.time($0.start)) \($0.title)" } ?? "Agenda livre", next.map { Clock.relative($0.start, now: now) })
            row(.rita, "Foco \(Clock.span(minutes: snapshot.focus.minutes(on: now, now: now)))", snapshot.sleepMinutes.map { "sono \(Clock.span(minutes: $0))" })
            if let money = snapshot.freeUntilPayday { row(.elinor, "\(money) livres", snapshot.nextPayment) }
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

/// Um agente no pulso: o que é dele em cima, a conversa embaixo.
struct AgentView: View {
    let agent: Agent
    @Environment(WatchModel.self) private var model

    private var lines: [WatchModel.Line] { model.chats[agent] ?? [] }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    switch agent {
                    case .rita: FocusPanel()
                    case .gantt: events
                    case .elinor: money
                    default: AgentAvatar(agent: agent, size: 70).frame(maxWidth: .infinity)
                    }
                    ForEach(lines) { bubble($0) }
                    if model.isBusy { ProgressView().frame(maxWidth: .infinity) }
                    if model.hasSnapshot, !model.snapshot.canChat, !WatchBrain.isReady {
                        Text("Conversar depende do Apple Intelligence no iPhone.").font(.caption2).foregroundStyle(Palette.muted)
                    } else { composer }
                    Color.clear.frame(height: 1).id("fim")
                }
                .padding(.horizontal, 2)
            }
            .onChange(of: lines.count) { withAnimation { proxy.scrollTo("fim") } }
        }
        .navigationTitle(agent.name)
    }

    private func bubble(_ line: WatchModel.Line) -> some View {
        HStack(alignment: .top, spacing: 6) {
            if let speaker = line.speaker, speaker != agent { AgentAvatar(agent: speaker, size: 24) }
            Text(line.text).font(.footnote).foregroundStyle(line.isFailure ? Palette.muted : line.speaker == nil ? .black : Palette.ink)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(line.speaker == nil ? Palette.ink : Palette.inset))
        }
        .frame(maxWidth: .infinity, alignment: line.speaker == nil ? .trailing : .leading)
    }

    /// `TextFieldLink` abre o ditado, o rabisco e o teclado do sistema.
    private var composer: some View {
        VStack(spacing: 6) {
            if lines.isEmpty, let quick { Button(quick) { Task { await model.ask(agent, quick) } }.buttonStyle(WatchButton()) }
            TextFieldLink(prompt: Text(agent.askPrompt)) { Label("Falar ou escrever", systemImage: "mic") } onSubmit: { text in Task { await model.ask(agent, text) } }
                .buttonStyle(WatchButton(isPrimary: true))
        }
        .disabled(model.isBusy)
    }

    private var quick: String? {
        switch agent {
        case .chomp, .gantt: "Como está meu dia?"
        case .rita: "Como foi meu sono?"
        case .elinor: "Quanto posso gastar?"
        case .ada, .toni: nil
        }
    }

    @ViewBuilder private var events: some View {
        let items = model.snapshot.events.filter { $0.end > .now }.prefix(4)
        if items.isEmpty { Text(model.hasSnapshot ? "Nenhum compromisso à vista." : "Sem dados do iPhone.").font(.footnote).foregroundStyle(Palette.muted) }
        ForEach(items) { event in
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 2).fill(event == items.first ? Palette.accent : Palette.track).frame(width: 3, height: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text(event.title).font(.footnote).lineLimit(2)
                    Text(event.isAllDay ? Clock.day(event.start) : Calendar.current.isDateInToday(event.start) ? Clock.time(event.start) : "\(Clock.day(event.start)), \(Clock.time(event.start))").font(.caption2).foregroundStyle(Palette.muted)
                }
            }
        }
    }

    @ViewBuilder private var money: some View {
        let snapshot = model.snapshot
        if let free = snapshot.freeUntilPayday {
            Text("Livre até o salário").font(.caption2).foregroundStyle(Palette.muted)
            Text(free).font(.title2.weight(.light)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
        }
        if let spent = snapshot.spentToday { Text("Hoje: \(spent)").font(.footnote) }
        if let next = snapshot.nextPayment { Text("A pagar: \(next)").font(.footnote).foregroundStyle(Palette.muted) }
        if snapshot.freeUntilPayday == nil, snapshot.spentToday == nil, snapshot.nextPayment == nil { Text("Importe um extrato no iPhone para ver aqui.").font(.footnote).foregroundStyle(Palette.muted) }
    }
}

private struct FocusPanel: View {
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
                        Text(focus.isPaused ? "pausado" : focus.endsAt.map { "até \(Clock.time($0))" } ?? "hoje \(Clock.span(minutes: focus.minutes(on: now, now: now)))").font(.caption2).foregroundStyle(Palette.muted)
                    }
                }
                .frame(width: 112, height: 112).padding(4).frame(maxWidth: .infinity)
                HStack(spacing: 6) {
                    if focus.isActive {
                        Button(focus.isPaused ? "Continuar" : "Pausar") { send(focus.isPaused ? .resumeFocus : .pauseFocus) }.buttonStyle(WatchButton(isPrimary: true))
                        Button("Encerrar") { send(.stopFocus) }.buttonStyle(WatchButton())
                    } else {
                        Button("Começar") { send(.focus(minutes: focus.minutes)) }.buttonStyle(WatchButton(isPrimary: true))
                        Button("Levantei") { send(.stood) }.buttonStyle(WatchButton())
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
