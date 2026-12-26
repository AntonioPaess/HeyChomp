import SwiftUI

/// O que cada um mostra no pulso, abaixo do botão de falar. Só dado de verdade: sem leitura, o bloco não aparece.
struct AgentPage: View {
    let agent: Agent
    let now: Date
    @Environment(WatchModel.self) private var model

    private var snapshot: TeamSnapshot { model.snapshot }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(snapshot.requests.filter { $0.agent == agent || agent == .chomp }) { RequestCard(request: $0) }
            if model.hasSnapshot {
                switch agent {
                case .chomp: chomp
                case .rita: rita
                case .ada: ada
                case .gantt: gantt
                case .elinor: elinor
                case .toni: toni
                }
            } else { note(tr("Abra o HeyChomp no iPhone para trazer seus dados.", "Open HeyChomp on your iPhone to bring your data here.")) }
        }
    }

    // MARK: Chomp

    @ViewBuilder private var chomp: some View {
        let work = snapshot.handoffs ?? []
        HStack(spacing: 6) {
            Tile(title: tr("Pedidos hoje", "Asked today"), value: "\(snapshot.handedToday ?? 0)")
            Tile(title: tr("Esperando", "Waiting"), value: "\(snapshot.requests.count)", tint: snapshot.requests.isEmpty ? Palette.ink : Palette.accent)
        }
        if let most = work.map(\.count).max(), most > 0 {
            Panel(title: tr("Quem cuidou, 7 dias", "Who handled it, 7 days")) {
                ForEach(work, id: \.agent) { item in
                    HStack(spacing: 6) {
                        AgentAvatar(agent: item.agent, size: 22)
                        Track(progress: Double(item.count) / Double(most), tint: item.agent.tint)
                        Text("\(item.count)").font(.caption2).monospacedDigit()
                    }
                    .accessibilityElement(children: .ignore).accessibilityLabel("\(item.agent.name), \(item.count)")
                }
            }
        }
        rows(tr("Últimos pedidos", "Latest requests"), snapshot.lastHandoffs)
    }

    // MARK: Rita

    @ViewBuilder private var rita: some View {
        if let data = snapshot.vitals {
            if data.heart != nil || data.readiness != nil {
                HStack(spacing: 6) {
                    if let score = data.readiness { Ring(value: "\(score)", label: tr("prontidão", "readiness"), progress: Double(score) / 100, tint: agent.tint) }
                    if let heart = data.heart {
                        VStack(spacing: 1) {
                            Image(systemName: "heart.fill").font(.caption).foregroundStyle(Palette.destructive)
                            Text("\(heart)").font(.system(size: 30, weight: .light)).monospacedDigit()
                            Text("bpm").font(.caption2).foregroundStyle(Palette.muted)
                            if let at = data.heartAt { Text(Clock.ago(at, now: now)).font(.caption2).foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.7) }
                        }
                        .frame(maxWidth: .infinity).accessibilityElement(children: .combine)
                    }
                }
                .padding(8).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.inset))
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
                if let value = snapshot.sleepMinutes { Tile(title: tr("Sono", "Sleep"), value: Clock.span(minutes: value), progress: data.sleepGoal.map { Double(value) / Double(max(1, $0)) }, bar: agent.tint) }
                if let value = snapshot.steps { Tile(title: tr("Passos", "Steps"), value: value.formatted(.number.locale(AppLanguage.locale)), progress: data.stepGoal.map { Double(value) / Double(max(1, $0)) }, bar: Palette.accent) }
                if let value = data.resting { Tile(title: tr("Repouso", "Resting"), value: "\(value) bpm") }
                if let value = data.variability { Tile(title: tr("Variabilidade", "Variability"), value: "\(value) ms") }
                if let value = data.energy { Tile(title: tr("Energia", "Energy"), value: "\(value) kcal") }
                if let value = data.trainingMinutes { Tile(title: tr("Treino, 7 dias", "Training, 7 days"), value: Clock.span(minutes: value)) }
            }
            if data.sleepWeek.contains(where: { $0 != nil }) {
                Panel(title: tr("Sono, 7 noites", "Sleep, 7 nights")) { Bars(values: data.sleepWeek.map { $0.map(Double.init) }, tint: agent.tint) }
            }
            if let workout = data.lastWorkout { rows(tr("Último treino", "Last workout"), [workout]) }
        } else { note(tr("Libere o app Saúde na tela da Rita, no iPhone, para ver sono, passos e coração aqui.", "Allow the Health app on Rita's screen on your iPhone to see sleep, steps and heart here.")) }
        Text(tr("Foco", "Focus")).font(.footnote.weight(.medium))
        FocusPanel()
    }

    // MARK: Gantt

    @ViewBuilder private var gantt: some View {
        let items = Array(snapshot.events.filter { $0.end > now }.prefix(5))
        if let next = items.first(where: { !$0.isAllDay }) {
            VStack(alignment: .leading, spacing: 2) {
                Text(next.start <= now ? tr("Agora", "Now") : Clock.relative(next.start, now: now)).font(.caption2).foregroundStyle(agent.tint)
                Text(next.title).font(.headline.weight(.medium)).lineLimit(2)
                Text([tr("\(Clock.time(next.start)) às \(Clock.time(next.end))", "\(Clock.time(next.start)) to \(Clock.time(next.end))"), next.location].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption2).foregroundStyle(Palette.muted).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.inset))
            .accessibilityElement(children: .combine)
        }
        let rest = items.filter { $0 != items.first { !$0.isAllDay } }
        rows(tr("Depois", "Later"), rest.map { SnapshotRow(title: $0.title, detail: $0.isAllDay ? tr("\(Clock.day($0.start)), dia todo", "\(Clock.day($0.start)), all day") : Calendar.current.isDate($0.start, inSameDayAs: now) ? Clock.time($0.start) : "\(Clock.day($0.start)), \(Clock.time($0.start))") })
        if items.isEmpty { note(tr("Nenhum compromisso à vista.", "Nothing coming up.")) }
        rows(tr("Lembretes", "Reminders"), snapshot.reminders)
        rows(tr("Tarefas do diário", "Journal tasks"), snapshot.tasks)
    }

    // MARK: Elinor

    @ViewBuilder private var elinor: some View {
        if snapshot.freeUntilPayday == nil, snapshot.spentToday == nil, snapshot.nextPayment == nil { note(tr("Importe um extrato no iPhone para ver aqui.", "Import a statement on your iPhone to see it here.")) }
        if let free = snapshot.freeUntilPayday {
            VStack(alignment: .leading, spacing: 0) {
                Text(tr("Livre até o salário", "Free until payday")).font(.caption2).foregroundStyle(Palette.muted)
                Text(free).font(.system(size: 30, weight: .light)).monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
        }
        if snapshot.spentToday != nil || snapshot.spentMonth != nil {
            HStack(spacing: 6) {
                if let value = snapshot.spentToday { Tile(title: tr("Hoje", "Today"), value: value) }
                if let value = snapshot.spentMonth { Tile(title: tr("Este mês", "This month"), value: value, progress: snapshot.budgetProgress, bar: agent.tint) }
            }
        }
        if let week = snapshot.spentWeek, week.contains(where: { $0 > 0 }) { Panel(title: tr("Gastos, 7 dias", "Spending, 7 days")) { Bars(values: week.map { $0 }, tint: agent.tint) } }
        rows(tr("A pagar", "Due"), snapshot.bills)
    }

    // MARK: Toni e Ada

    @ViewBuilder private var toni: some View {
        rows(tr("Feito com você", "Done with you"), snapshot.done)
        if (snapshot.done ?? []).isEmpty {
            HStack(spacing: 8) { AgentAvatar(agent: agent, size: 44); note(tr("Eu acho lugares e preparo mensagens e ligações. Quem envia é você.", "I find places and prepare messages and calls. You're the one who sends.")) }
        }
        Panel(title: tr("Peça assim", "Try asking")) {
            ForEach([tr("Ache uma farmácia aqui perto", "Find a pharmacy nearby"), tr("Escreva uma mensagem dizendo que vou atrasar", "Write a message saying I'll be late")], id: \.self) { idea in
                Button { Task { await model.ask(agent, idea) } } label: { Text(idea).font(.footnote).multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading) }
                    .buttonStyle(.plain).disabled(model.isBusy)
            }
        }
    }

    @ViewBuilder private var ada: some View {
        if let month = snapshot.aiMonth {
            VStack(alignment: .leading, spacing: 0) {
                Text(tr("Uso de IA no mês", "AI usage this month")).font(.caption2).foregroundStyle(Palette.muted)
                Text(month).font(.system(size: 30, weight: .light)).monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
                if let at = snapshot.aiAt { Text(Clock.ago(at, now: now)).font(.caption2).foregroundStyle(Palette.muted) }
            }
            .accessibilityElement(children: .combine)
        }
        if let limits = snapshot.aiLimits, !limits.isEmpty {
            Panel(title: tr("Limites", "Limits")) {
                ForEach(limits, id: \.self) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack { Text(item.title).font(.caption2).lineLimit(1).minimumScaleFactor(0.7); Spacer(minLength: 4); Text("\(Int((item.part * 100).rounded()))%").font(.caption2).monospacedDigit() }
                        Track(progress: item.part, tint: item.part >= 0.8 ? Palette.warning : Palette.accent)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        rows(tr("Projetos no iPhone", "Projects on your iPhone"), snapshot.projects)
        HStack(spacing: 8) { AgentAvatar(agent: agent, size: 44); note(tr("Tiro dúvidas de código e de IA por aqui. PRs e testes rodam no Mac.", "I answer code and AI questions here. PRs and tests run on the Mac.")) }
    }

    // MARK: Peças

    private func note(_ text: String) -> some View { Text(text).font(.footnote).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true) }

    @ViewBuilder private func rows(_ title: String, _ items: [SnapshotRow]?) -> some View {
        if let items, !items.isEmpty {
            Panel(title: title) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 7) {
                        RoundedRectangle(cornerRadius: 2).fill((item.agent ?? agent).tint).frame(width: 3)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(item.title).font(.footnote).lineLimit(2)
                            if !item.detail.isEmpty { Text(item.detail).font(.caption2).foregroundStyle(Palette.muted).lineLimit(2) }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
                }
            }
        }
    }
}

private struct Panel<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.caption2).foregroundStyle(Palette.muted)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.inset))
    }
}

private struct Tile: View {
    let title: String
    let value: String
    var progress: Double?
    var bar = Palette.accent
    var tint = Palette.ink

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption2).foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.75)
            Text(value).font(.body.weight(.medium)).monospacedDigit().foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.55)
            if let progress { Track(progress: progress, tint: bar) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(9)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.inset))
        .accessibilityElement(children: .combine)
    }
}

private struct Track: View {
    let progress: Double
    let tint: Color

    var body: some View {
        GeometryReader { space in
            Capsule().fill(Palette.track)
            Capsule().fill(tint).frame(width: max(4, space.size.width * min(1, max(0, progress))))
        }
        .frame(height: 4)
    }
}

private struct Ring: View {
    let value: String
    let label: String
    let progress: Double
    let tint: Color

    var body: some View {
        ZStack {
            Circle().stroke(Palette.track, lineWidth: 7)
            Circle().trim(from: 0, to: min(1, max(0, progress))).stroke(tint, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(value).font(.system(size: 26, weight: .light)).monospacedDigit()
                Text(label).font(.system(size: 10)).foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(10)
        }
        .frame(width: 80, height: 80).padding(3).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

/// Sete dias, o de hoje aceso.
private struct Bars: View {
    let values: [Double?]
    let tint: Color

    var body: some View {
        let most = max(values.compactMap { $0 }.max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(value == nil ? Palette.track : tint.opacity(index == values.count - 1 ? 1 : 0.45))
                    .frame(maxWidth: .infinity).frame(height: max(3, 38 * (value ?? 0) / most))
            }
        }
        .frame(height: 38, alignment: .bottom).accessibilityHidden(true)
    }
}
