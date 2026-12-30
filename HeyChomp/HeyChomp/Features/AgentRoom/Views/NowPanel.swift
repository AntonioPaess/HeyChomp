import SwiftUI

/// Quem trabalha agora, em quê, há quanto tempo e o que já fez; embaixo, quem espera e por quê.
/// Um cartão compacto no fim da conversa. Só ele se redesenha a cada passo.
struct NowPanel: View {
    @ObservedObject var live: LiveWork
    @ObservedObject var model: ProjectsViewModel
    let group: String
    let en: Bool
    let animates: Bool
    /// Quem tem um cartão de permissão aberto.
    let asking: Set<String>
    let who: (GroupMessage.Author) -> String
    let cast: (GroupMessage.Author) -> SceneCast?
    @State private var opened: Set<String> = []
    @AppStorage("group.now.folded") private var folded = false
    static let width: CGFloat = 440

    private var rows: [LiveWork.Row] { live.rows[group] ?? [] }
    private var waiting: [ProjectsViewModel.Waiting] { model.waiting[group] ?? [] }

    var body: some View {
        if !rows.isEmpty || !waiting.isEmpty {
            VStack(spacing: 0) {
                header
                if !folded {
                    list
                }
            }
            .frame(maxWidth: Self.width)
            .background(CompanionStyle.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.12), lineWidth: 0.75) }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .animation(animates ? .easeInOut(duration: 0.3) : nil, value: rows.map(\.id))
            .animation(animates ? .easeInOut(duration: 0.25) : nil, value: opened)
            .animation(animates ? .easeInOut(duration: 0.25) : nil, value: folded)
        }
    }

    private var header: some View {
        Button { folded.toggle() } label: {
            HStack(spacing: 8) {
                Text(verbatim: en ? "Now" : "Agora").font(.system(size: 13, weight: .semibold)).foregroundStyle(CompanionStyle.ink)
                Spacer(minLength: 8)
                Text(verbatim: summary).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                chevron(open: !folded)
            }.padding(.horizontal, 14).frame(height: 36).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel((en ? "Now: " : "Agora: ") + summary)
            .accessibilityHint(folded ? (en ? "Shows who is working" : "Mostra quem está trabalhando") : (en ? "Hides the details" : "Esconde os detalhes"))
    }
    private var summary: String {
        let busy = rows.filter { $0.done == nil }.count, asks = rows.filter { asking.contains($0.id) }.count
        var parts: [String] = []
        if busy > 0 { parts.append(en ? "\(busy) working" : "\(busy) trabalhando") }
        if asks > 0 { parts.append(en ? "\(asks) waiting for you" : asks == 1 ? "1 espera você" : "\(asks) esperam você") }
        if !waiting.isEmpty { parts.append(en ? "\(waiting.count) in line" : "\(waiting.count) na fila") }
        return parts.isEmpty ? (en ? "All done" : "Tudo entregue") : parts.joined(separator: " · ")
    }
    private func chevron(open: Bool) -> some View {
        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(CompanionStyle.muted).rotationEffect(.degrees(open ? 90 : 0)).frame(width: 20, height: 28)
    }
    private var rule: some View { Rectangle().fill(CompanionStyle.edge.opacity(0.08)).frame(height: 1) }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                VStack(spacing: 0) {
                    rule
                    NowRow(row: row, en: en, animates: animates, asks: asking.contains(row.id), open: opened.contains(row.id), name: who(row.author), cast: cast(row.author),
                           passed: (row.done ?? []).map(who), toggle: { if opened.remove(row.id) == nil { opened.insert(row.id) } }, stop: { model.stop(row.id, in: group) })
                }.transition(.opacity)
            }
            ForEach(waiting) { item in rule; line(item) }
        }.padding(.horizontal, 14)
    }
    /// Quem tem tarefa e ainda não começou: ninguém fica parado sem a pessoa saber por quê.
    private func line(_ item: ProjectsViewModel.Waiting) -> some View {
        HStack(spacing: 12) {
            Group { if let cast = cast(item.author) { SceneFace(cast: cast) } }.opacity(0.5).frame(width: NowRow.stage)
            VStack(alignment: .leading, spacing: 3) {
                NowRow.name(who(item.author))
                Text(verbatim: why(item.reason) + (item.more == 0 ? "" : en ? ", and \(item.more) more after it" : ", e mais \(item.more) depois")).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                NowRow.job(item.task, by: planned(item))
            }
            Spacer(minLength: 6)
            Text(verbatim: en ? "Up next" : "Na fila").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
        }.padding(.vertical, 10).accessibilityElement(children: .combine)
    }
    /// O modelo escolhido para o bot. No automático o app só decide na hora: não promete nome.
    private func planned(_ item: ProjectsViewModel.Waiting) -> String {
        if let running = rows.first(where: { $0.author == item.author })?.model { return LiveWork.name(running) }
        guard case .bot(let id) = item.author, let chosen = model.project(group)?.bots.first(where: { $0.id == id })?.model else { return "" }
        return LiveWork.name(live.known[chosen] ?? chosen)
    }
    private func why(_ reason: ProjectsViewModel.Waiting.Reason) -> String {
        switch reason {
        case .busy: en ? "Starts when their current work is done" : "Começa ao terminar o que está fazendo"
        case .soon: en ? "Reads it at their next step" : "Lê no próximo passo"
        case .folder: en ? "Waiting for the project folder to be free" : "Espera a pasta do projeto ficar livre"
        case .turn: en ? "Answers after the one who is working" : "Responde depois de quem está trabalhando"
        }
    }
}

struct NowRow: View {
    static let stage: CGFloat = 78
    let row: LiveWork.Row
    let en: Bool, animates: Bool, asks: Bool, open: Bool
    let name: String
    let cast: SceneCast?
    let passed: [String]
    let toggle: () -> Void, stop: () -> Void
    @State private var act: TeamScene.Act?
    @State private var changed = Date.distantPast
    @State private var all = false
    /// A troca de IA acende por três segundos.
    @State private var lit = false
    private static let recent = 8

    static func name(_ name: String) -> some View { Text(verbatim: name).font(.system(size: 13, weight: .semibold)).foregroundStyle(CompanionStyle.ink).lineLimit(1) }
    /// O modelo nunca é cortado: quem encurta é a tarefa.
    @ViewBuilder static func job(_ task: String, by model: String, lit: Bool = false) -> some View {
        if !task.isEmpty || !model.isEmpty {
            HStack(spacing: 4) {
                if !model.isEmpty { Text(verbatim: model).fontWeight(lit ? .semibold : .regular).foregroundStyle(lit ? CompanionStyle.accent : CompanionStyle.muted).fixedSize() }
                if !model.isEmpty, !task.isEmpty { Text(verbatim: "·") }
                if !task.isEmpty { Text(verbatim: task).truncationMode(.tail) }
            }.font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1).help([model, task].filter { !$0.isEmpty }.joined(separator: " · "))
        }
    }
    private var wanted: TeamScene.Act { switch row.act { case .checking: .checklist; case .changing: .blocks; case .running: .gears } }
    private var done: Bool { row.done != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                stage.frame(width: Self.stage)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Self.name(name)
                        if !done {
                            TimelineView(.periodic(from: row.since, by: 1)) { time in
                                Text(verbatim: WorkPhraseText.span(max(0, Int(time.date.timeIntervalSince(row.since))))).font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted).fixedSize()
                            }
                        }
                    }
                    HStack(spacing: 6) {
                        if done { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(CompanionStyle.accent) }
                        else { Circle().fill(asks ? CompanionStyle.ink : CompanionStyle.accent).frame(width: 6, height: 6) }
                        Text(verbatim: action).foregroundStyle(CompanionStyle.ink)
                        if let last { Text(verbatim: last).foregroundStyle(CompanionStyle.muted) }
                    }.font(.system(size: 13)).lineLimit(1).contentTransition(.opacity)
                    Self.job(row.task, by: LiveWork.name(row.model), lit: lit)
                }
                Spacer(minLength: 6)
                if !done {
                    Button(en ? "Stop" : "Parar", action: stop).buttonStyle(IslandActionStyle()).fixedSize().accessibilityLabel((en ? "Stop " : "Parar ") + name)
                }
                Button(action: toggle) {
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(CompanionStyle.muted).rotationEffect(.degrees(open ? 90 : 0)).frame(width: 20, height: 28).contentShape(Rectangle())
                }.buttonStyle(PressScale()).help(en ? "What it already did" : "O que já fez").accessibilityLabel((en ? "Steps of " : "Passos de ") + name)
            }.padding(.vertical, 10)
            if open { steps.padding(.leading, Self.stage + 12).padding(.bottom, 12).transition(.opacity) }
        }
        .task(id: row.swap) {
            let left = row.swap.map { 3 - Date.now.timeIntervalSince($0.at) } ?? 0
            lit = left > 0
            guard left > 0, (try? await Task.sleep(for: .seconds(left))) != nil else { return }
            withAnimation(animates ? .easeInOut(duration: 0.5) : nil) { lit = false }
        }
        // Um passo de um instante não troca a cena: cada uma fica o bastante para ser vista.
        .task(id: wanted) {
            let left = 2.5 - Date.now.timeIntervalSince(changed)
            if act != nil, left > 0 { try? await Task.sleep(for: .seconds(left)) }
            guard !Task.isCancelled, act != wanted else { return }
            act = wanted; changed = .now
        }
    }
    @ViewBuilder private var stage: some View {
        if let cast {
            if done { SceneFace(cast: cast, happy: true) }
            else if asks { SceneFace(cast: cast) }
            else { TeamScene(cast: cast, act: act ?? wanted, pace: 15, scale: 0.62, ink: .mac, calm: !animates).id(act ?? wanted) }
        }
    }
    private var action: String {
        if done { return passed.isEmpty ? (en ? "Done" : "Pronto") : (en ? "Done, handed to " : "Pronto, passou para ") + passed.formatted(.list(type: .and).locale(Locale(identifier: en ? "en" : "pt-BR"))) }
        if asks { return en ? "Waiting for your answer" : "Esperando a sua resposta" }
        if lit, let swap = row.swap { return LiveWork.why(swap.cause, en) }
        if let now = row.now { return now.title(en) }
        let words = (row.gesture == .asking ? WorkGesture.acting : row.gesture).title(en)
        return words.prefix(1).uppercased() + words.dropFirst()
    }
    /// Pensando, a linha ainda conta o último passo.
    private var last: String? {
        guard !done, !asks, !lit, row.now == nil, let step = row.steps.last else { return nil }
        let words = step.title(en)
        return "· " + (en ? "last: " : "por último: ") + words.prefix(1).lowercased() + words.dropFirst()
    }

    private var steps: some View {
        let list = row.steps, shown = all ? list : Array(list.suffix(Self.recent)), hidden = list.count - shown.count
        return VStack(alignment: .leading, spacing: 7) {
            if list.isEmpty { Text(verbatim: en ? "No steps yet: it is reading the request." : "Nenhum passo ainda: está lendo o pedido.").foregroundStyle(CompanionStyle.muted) }
            if hidden > 0 { Button(en ? "Show the \(hidden) before these" : "Mostrar os \(hidden) anteriores") { all = true }.buttonStyle(.plain).foregroundStyle(CompanionStyle.accent) }
            ForEach(shown) { step in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Group {
                        switch step.state {
                        case .going: Circle().fill(CompanionStyle.accent).frame(width: 6, height: 6)
                        case .done: Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(CompanionStyle.accent)
                        case .failed: Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(CompanionStyle.ink)
                        }
                    }.frame(width: 12)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: step.title(en)).foregroundStyle(step.state == .done ? CompanionStyle.muted : CompanionStyle.ink).lineLimit(1).help(step.targets.joined(separator: "\n"))
                        if !step.note.isEmpty { Text(verbatim: step.note).foregroundStyle(CompanionStyle.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
                    }
                }.accessibilityElement(children: .combine)
            }
        }.font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading)
    }
}
