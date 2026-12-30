import SwiftUI

/// Chomp: recebe os pedidos, passa para quem entende e cuida do Mac. Os números são do iPhone e do Mac juntos.
struct ChompView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    /// Pedidos que cada um atendeu em sete dias: os do Mac mais os que nasceram e terminaram aqui.
    private var ranked: [(agent: Agent, count: Int)] {
        var counts = Dictionary(grouping: app.archive.handoffs.filter { Date.now.timeIntervalSince($0.date) < 7 * 86_400 }, by: \.agent).mapValues(\.count)
        for person in app.board?.people ?? [] { if let agent = Agent(rawValue: person.id) { counts[agent, default: 0] += person.answers } }
        return counts.filter { $0.value > 0 }.map { (agent: $0.key, count: $0.value) }.sorted { ($1.count, $0.agent.name) < ($0.count, $1.agent.name) }
    }

    var body: some View {
        let today = app.archive.handoffs.filter { Calendar.current.isDateInToday($0.date) }
        let board = app.board, isToday = board.map { Calendar.current.isDateInToday($0.date) } ?? false
        let handed = today.count + (isToday ? board?.handed ?? 0 : 0), running = app.macRunning, works = app.macWork.sorted { $0.value.ask.date < $1.value.ask.date }
        let needs = app.waiting.map(\.action.agent.name) + works.filter { !$0.value.permits.isEmpty }.map { app.title(of: $0.key) }
        ScreenScroll {
            AgentHeader(agent: .chomp)
            AskBar(agent: .chomp)
            HStack(spacing: Metrics.spacing) {
                StatCard(label: tr("Repassados hoje", "Handed off today"), value: "\(handed)", detail: isToday && (board?.asked ?? 0) > 0 ? tr("\(board?.asked ?? 0) pedidos no Mac", "\(board?.asked ?? 0) requests on the Mac") : handed == 0 ? tr("nenhum ainda", "none yet") : tr("neste iPhone", "on this iPhone"))
                StatCard(label: tr("Esperando você", "Waiting for you"), value: "\(needs.count)", detail: needs.isEmpty ? tr("nada", "nothing") : Set(needs).sorted().joined(separator: ", "))
            }
            .fixedSize(horizontal: false, vertical: true)
            if !works.isEmpty || !running.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle(title: tr("Rodando agora", "Running now"), trailing: "\(works.count + running.count)")
                    ForEach(works, id: \.key) { kind, work in
                        Button { router.push(.chat(kind)) } label: {
                            FaceRow(title: app.title(of: kind), detail: work.ask.text, value: work.permits.isEmpty ? tr("agora", "now") : tr("precisa de você", "needs you"), tint: work.permits.isEmpty ? Palette.muted : Palette.accent) { SpeakerFace(kind: kind, size: 36) }
                        }
                        .buttonStyle(.hapticPlain)
                    }
                    ForEach(running) { MacRow(row: $0, value: tr("agora", "now")) }
                }
                .card()
            }
            if let top = ranked.first {
                VStack(alignment: .leading, spacing: 14) {
                    CardTitle(title: tr("Quem cuidou do quê", "Who handled what"), trailing: tr("7 dias", "7 days"))
                    ForEach(ranked, id: \.agent) { agent, count in
                        HStack(spacing: 12) {
                            Text(agent.name).font(.subheadline).foregroundStyle(Palette.muted).frame(width: 56, alignment: .leading)
                            ProgressTrack(progress: Double(count) / Double(top.count), tint: agent == top.agent ? Palette.accent : Palette.muted)
                            Text("\(count)").font(.subheadline).monospacedDigit()
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .card()
            }
            if let board {
                VStack(alignment: .leading, spacing: 4) {
                    CardTitle(title: tr("No Mac", "On the Mac"), trailing: tr("visto ", "seen ") + Clock.ago(board.date, now: .now))
                    if let power = app.macPower {
                        Button { router.push(.awake) } label: { ValueRow(title: "Keep Awake", value: AwakeWords.short(power), tint: power.isOn() ? Palette.accent : Palette.muted, opens: true) }.buttonStyle(.hapticPlain)
                    } else { ValueRow(title: "Keep Awake", value: board.awake ? tr("ligado", "on") : tr("desligado", "off"), tint: board.awake ? Palette.accent : Palette.muted) }
                    ForEach(board.routines) { item in
                        ValueRow(title: tr("Rotina das ", "Routine at ") + String(format: "%d:%02d", item.hour, item.minute), detail: item.title, value: item.on ? "" : tr("desligada", "off"), tint: Palette.muted)
                    }
                    if board.routines.isEmpty { ValueRow(title: tr("Rotinas", "Routines"), value: tr("nenhuma", "none"), tint: Palette.muted) }
                    Button { router.push(.usage) } label: { ValueRow(title: tr("Uso de IA", "AI usage"), value: app.macUsage?.pane(days: 7, provider: nil)?.cost ?? "", tint: Palette.muted, opens: true) }.buttonStyle(.hapticPlain)
                }
                .card()
                if !board.latest.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        CardTitle(title: tr("Últimos pedidos", "Latest requests"))
                        ForEach(board.latest.prefix(5)) { item in MacRow(row: item, value: item.date.map { Clock.ago($0, now: .now) } ?? "") }
                    }
                    .card()
                }
            } else {
                if !today.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        CardTitle(title: tr("Últimos repasses", "Latest handoffs"))
                        ForEach(today.suffix(5).reversed()) { item in FaceRow(title: item.agent.name, detail: item.text, value: Clock.time(item.date)) { AgentAvatar(agent: item.agent, size: 36) } }
                    }
                    .card()
                }
                NoMacCard()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await app.syncCloud() }
    }
}

/// Ada: o que está em andamento no Mac, a cota, os PRs e quem gastou.
struct AdaView: View {
    @Environment(AppModel.self) private var app
    @State private var showing: CloudBoard.Pull?

    var body: some View {
        let works = app.macWork.sorted { $0.value.ask.date < $1.value.ask.date }.filter { switch $0.key { case .bot, .project, .agent(.ada), .chat(.ada, _): true; default: false } }
        let running = app.macRunning.filter { $0.who == "ada" || UUID(uuidString: $0.who) != nil }
        ScreenScroll {
            AgentHeader(agent: .ada)
            ForEach(works, id: \.key) { MacWorkCard(kind: $0, work: $1) }
            if !running.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle(title: tr("Em andamento no Mac", "In progress on the Mac"))
                    ForEach(running) { MacRow(row: $0, value: tr("agora", "now")) }
                }
                .card()
            }
            UsageTiles()
            if app.board == nil, app.macUsage == nil { NoMacCard() }
            ProvidersCard()
            if let board = app.board {
                VStack(alignment: .leading, spacing: 8) {
                    let pulls = board.pulls ?? [], mine = pulls.filter(\.asksMe).count
                    CardTitle(title: tr("PRs abertos", "Open PRs"), trailing: mine > 0 ? tr("\(mine) esperando você", "\(mine) waiting for you") : board.pulls == nil ? nil : "\(pulls.count)")
                    if board.pulls == nil { Text(tr("Ligue o GitHub na página da Ada, no Mac.", "Connect GitHub on Ada's page, on the Mac.")).font(.subheadline).foregroundStyle(Palette.muted) }
                    else if pulls.isEmpty { Text(tr("Nenhum PR aberto.", "No open PRs.")).font(.subheadline).foregroundStyle(Palette.muted) }
                    ForEach(pulls.prefix(6)) { pull in
                        Button { showing = pull } label: {
                            ValueRow(title: pull.title, detail: "\(pull.repository) #\(pull.number)", value: Self.state(pull).0, tint: Self.state(pull).1).lineLimit(1)
                        }
                        .buttonStyle(.hapticPlain)
                    }
                }
                .card()
                let done = board.latest.filter { $0.who == "ada" }.prefix(4)
                if !done.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        CardTitle(title: tr("Últimos pedidos", "Latest requests"))
                        ForEach(done) { item in MacRow(row: item, value: item.date.map { Clock.ago($0, now: .now) } ?? "") }
                    }
                    .card()
                }
            }
            AskBar(agent: .ada)
        }
        .sheet(item: $showing) { PullSheet(pull: $0) }
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await app.syncCloud(); await app.mac.sync() }
    }

    private static func state(_ pull: CloudBoard.Pull) -> (String, Color) {
        if pull.draft { return (tr("rascunho", "draft"), Palette.muted) }
        switch pull.ci.uppercased() {
        case "FAILURE", "ERROR": return (tr("teste falhou", "checks failed"), Palette.destructive)
        case "PENDING", "EXPECTED": return (tr("testando", "running checks"), Palette.muted)
        default: break
        }
        if pull.asksMe { return (tr("revisar", "review"), Palette.accent) }
        return pull.review.uppercased() == "APPROVED" ? (tr("aprovado", "approved"), Palette.accent) : pull.ci.uppercased() == "SUCCESS" ? (tr("testes ok", "checks ok"), Palette.muted) : ("", Palette.muted)
    }
}

/// Toni: prepara ligação, mensagem e busca, e pesquisa produtos pelo Mac. Quem conclui é sempre a pessoa.
struct ToniView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    private var actions: [ProposedAction] {
        app.archive.conversations.flatMap(\.messages).sorted { $0.date > $1.date }.flatMap(\.actions).filter { $0.agent == .toni }
    }

    @State private var asking: ToniAsk?
    @State private var first = ""
    @State private var second = ""
    @FocusState private var typing: Bool

    /// O pedido sai pronto daqui e a conversa abre com ele já enviado.
    private func form(_ idea: ToniAsk) -> some View {
        let words = idea.fields(AppLanguage.english), request = idea.request(first, second, AppLanguage.english), busy = app.isBusy(.agent(.toni))
        func go() { if let request, app.send(request, to: .agent(.toni)) { asking = nil; router.push(.chat(.agent(.toni))) } }
        return VStack(alignment: .leading, spacing: 8) {
            Group {
                TextField(words[0], text: $first).focused($typing)
                TextField(words[1], text: $second)
            }
            .submitLabel(.send).onSubmit(go).padding(13).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.raised))
            Button(tr("Pedir ao Toni", "Ask Toni"), action: go).buttonStyle(.chompLarge).disabled(request == nil || busy)
            if busy { Text(tr("Ele está respondendo outro pedido.", "He is answering another request.")).font(.footnote).foregroundStyle(Palette.muted) }
        }
        .padding(.bottom, 6)
    }

    var body: some View {
        let waiting = actions.filter { $0.state == .waiting }, done = actions.filter { $0.state == .done }
        let works = app.macWork.filter { $0.key.agent == .toni }.sorted { $0.value.ask.date < $1.value.ask.date }
        let running = app.macRunning.filter { $0.who == "toni" }, latest = (app.board?.latest ?? []).filter { $0.who == "toni" }.prefix(4)
        ScreenScroll {
            AgentHeader(agent: .toni)
            ForEach(works, id: \.key) { MacWorkCard(kind: $0, work: $1) }
            if !running.isEmpty {
                VStack(alignment: .leading, spacing: 8) { CardTitle(title: tr("Em andamento", "In progress")); ForEach(running) { MacRow(row: $0, value: tr("agora", "now")) } }.card()
            }
            ForEach(waiting) { ActionCard(action: $0) }
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: tr("Deixa comigo", "Leave it to me"))
                ForEach(ToniAsk.allCases) { idea in
                    Button { withAnimation(Motion.feedback) { asking = asking == idea ? nil : idea }; first = ""; second = ""; typing = asking != nil } label: {
                        HStack(spacing: 12) {
                            Image(systemName: idea.icon).font(.callout).frame(width: 38, height: 38).background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Palette.raised))
                            VStack(alignment: .leading, spacing: 1) { Text(idea.title(AppLanguage.english)).font(.callout); Text(idea.detail(AppLanguage.english)).font(.footnote).foregroundStyle(Palette.muted) }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted).rotationEffect(.degrees(asking == idea ? 90 : 0))
                        }
                        .padding(.vertical, 3).contentShape(Rectangle()).accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.hapticPlain)
                    if asking == idea { form(idea) }
                }
            }
            .card()
            if !done.isEmpty || !latest.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle(title: tr("Feito com você", "Done with you"))
                    ForEach(latest) { item in MacRow(row: item, value: item.date.map { Clock.ago($0, now: .now) } ?? "") }
                    ForEach(done.prefix(6)) { ValueRow(title: $0.title, detail: $0.doneText).lineLimit(2) }
                }
                .card()
            }
            AskBar(agent: .toni)
            Text(tr("Comprar, reservar e ligar sozinho ainda não: ele prepara e você conclui.", "He doesn't buy, book or call on his own yet: he prepares it and you finish.")).font(.footnote).foregroundStyle(Palette.muted)
        }
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await app.syncCloud() }
    }
}
