import SwiftUI

extension CloudBoard {
    /// O Mac manda notícia pelo menos a cada meia hora. Depois disso, "trabalhando agora" pode não ser verdade.
    func isFresh(_ now: Date = .now) -> Bool { now.timeIntervalSince(date) < 45 * 60 }
    var working: [Row] { isFresh() ? running : [] }
    func bot(_ id: UUID) -> Bot? { bots.first { $0.id == id.uuidString } }
}

extension AppModel {
    /// De quem é uma linha que veio do Mac.
    func kind(who: String) -> Conversation.Kind? { Agent(rawValue: who).map { latest($0) } ?? UUID(uuidString: who).flatMap { bot($0) == nil ? nil : .bot($0) } }
    /// O que o Mac faz sem ter sido pedido por este iPhone: o que saiu daqui já tem a linha dele.
    var macRunning: [CloudBoard.Row] {
        let mine = Set(macWork.keys), works = macWorks, busy = Set(works.map(\.who))
        // O recado de agora vale mais que o resumo de minutos atrás: quem ele não cita já parou.
        let isOld = (macNow?.date ?? .distantPast) >= (board?.date ?? .distantPast)
        let rest = (board?.working ?? []).filter { !busy.contains($0.who) && !(isOld && (UUID(uuidString: $0.who) != nil || $0.who == macNow?.done?.who)) }
        return (works.map { CloudBoard.Row(id: Self.talkRow + $0.talk, who: $0.who, name: $0.name, text: $0.text ?? $0.step, date: $0.since) } + rest).filter { row in kind(who: row.who).map { !mine.contains($0) } ?? true }
    }
}

extension AppModel {
    static let talkRow = "conversa:"
    /// A conversa exata, quando o Mac disse qual é.
    func kind(_ row: CloudBoard.Row) -> Conversation.Kind? { (row.id.hasPrefix(Self.talkRow) ? kind(talk: String(row.id.dropFirst(Self.talkRow.count))) : nil) ?? kind(who: row.who) }
}

/// O rosto de quem fez uma linha do Mac.
struct WhoFace: View {
    let who: String
    var size: CGFloat = 36
    @Environment(AppModel.self) private var app

    var body: some View {
        if let kind = app.kind(who: who) { SpeakerFace(kind: kind, size: size) }
        else { Image(systemName: "desktopcomputer").foregroundStyle(Palette.muted).frame(width: size, height: size) }
    }
}

struct FaceRow<Face: View>: View {
    let title: String
    var detail: String?
    var value = ""
    var tint = Palette.muted
    @ViewBuilder var face: () -> Face

    var body: some View {
        HStack(spacing: 12) {
            face()
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout).lineLimit(1)
                if let detail, !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Palette.muted).lineLimit(1) }
            }
            Spacer(minLength: 8)
            Text(value).font(.subheadline).monospacedDigit().foregroundStyle(tint).lineLimit(1).layoutPriority(1)
        }
        .padding(.vertical, 4).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

/// Uma linha que veio do Mac. Toca e abre a conversa de quem fez.
struct MacRow: View {
    let row: CloudBoard.Row
    var value = ""
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        Button { if let kind = app.kind(row) { router.push(.chat(kind)) } } label: {
            FaceRow(title: row.name, detail: row.text ?? tr("pedido guardado só no Mac", "request kept on the Mac only"), value: row.failed == true ? tr("falhou", "failed") : value, tint: row.failed == true ? Palette.destructive : Palette.muted) { WhoFace(who: row.who) }
        }
        .buttonStyle(.hapticPlain).disabled(app.kind(row) == nil)
    }
}

/// Partes iguais, cheias até onde já foi.
struct StepBar: View {
    let done: Int
    var of = 3

    var body: some View {
        HStack(spacing: 5) { ForEach(0..<of, id: \.self) { RoundedRectangle(cornerRadius: 3).fill($0 < done ? Palette.accent : Palette.track).frame(height: 6) } }.accessibilityHidden(true)
    }
}

/// Um pedido deste iPhone que está com o Mac: enviado, trabalhando, respondido.
struct MacWorkCard: View {
    let kind: Conversation.Kind
    let work: MacWork
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        let needs = !work.permits.isEmpty, step = work.reply == nil ? 1 : 2
        Button { router.push(.chat(kind)) } label: {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: work.ask.text.replacingOccurrences(of: "\n", with: " ").capitalizedFirst, trailing: "\(step)/3").lineLimit(1)
                StepBar(done: step)
                HStack {
                    Text(app.title(of: kind)).foregroundStyle(Palette.muted)
                    Spacer()
                    Text(needs ? tr("precisa de você", "needs you") : work.reply?.step ?? tr("esperando o Mac", "waiting for the Mac")).foregroundStyle(needs ? Palette.accent : Palette.muted)
                }
                .font(.subheadline)
            }
            .card(stroke: needs ? Palette.accent.opacity(0.5) : nil)
        }
        .buttonStyle(.hapticPlain)
    }
}

/// Sem notícia do Mac: diz por quê e o que fazer.
struct NoMacCard: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        if app.usesCloud, !app.cloud.isOn {
            EmptyCard(title: tr("O iCloud está desligado", "iCloud is off"), text: tr("Com ele ligado aqui e no Mac, você vê o que a equipe faz por lá.", "With it on here and on your Mac, you see what the team is doing there."), action: tr("Abrir Ajustes", "Open Settings")) { router.popToRoot(); router.tab = .settings }
        } else {
            EmptyCard(title: tr("Ainda sem notícia do Mac", "No news from the Mac yet"), text: tr("Abra o HeyChomp no Mac com o iCloud ligado. O que a equipe faz lá aparece aqui em alguns minutos.", "Open HeyChomp on your Mac with iCloud on. What the team does there shows up here in a few minutes."))
        }
    }
}

/// Quanto as IAs custaram e usaram em sete dias. Toca e abre o Uso de IA.
struct UsageTiles: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        if let pane = app.macUsage?.pane(days: 7, provider: nil) {
            Button { router.push(.usage) } label: {
                HStack(spacing: Metrics.spacing) {
                    StatCard(label: tr("Gasto de IA · 7 dias", "AI spending · 7 days"), value: pane.cost ?? "–", detail: pane.cost == nil ? tr("sem preço conhecido", "no known price") : tr("custo estimado", "estimated cost"))
                        .overlay(alignment: .topTrailing) { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted).padding(16) }
                    StatCard(label: tr("Tokens · 7 dias", "Tokens · 7 days"), value: UsageWords.compact(pane.tokens), detail: tr("todas as IAs", "all AIs"))
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.hapticPlain).accessibilityHint(tr("Abre o Uso de IA", "Opens AI usage"))
        }
    }
}

/// Cada IA: a parte dela nos sete dias e, embaixo, quanto da cota já foi e quando renova.
struct ProvidersCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let shares: [MacUsage.Rank] = (app.macUsage?.pane(days: 7, provider: nil)?.shares ?? []).filter { $0.tokens > 0 }, total = shares.reduce(Int64(0)) { $0 + $1.tokens }
        let limits = app.macUsage?.limits ?? [], names = shares.map(\.name) + Set(limits.map(\.provider)).subtracting(shares.map(\.name)).sorted()
        if !names.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: tr("Por IA", "By AI"), trailing: tr("7 dias", "7 days"))
                ForEach(names, id: \.self) { name in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(name).font(.callout)
                            Spacer()
                            if let share = shares.first(where: { $0.name == name }), total > 0 { Text("\(Int((Double(share.tokens) / Double(total) * 100).rounded()))%").font(.callout).monospacedDigit() }
                        }
                        ForEach(limits.filter { $0.provider == name }) { limit in
                            ProgressTrack(progress: limit.used, tint: limit.used >= 0.8 ? Palette.warning : Palette.accent)
                            Text([tr("cota", "quota") + limit.title.dropFirst(name.count) + ": \(Int((limit.used * 100).rounded()))%", limit.resetsAt.flatMap { $0 > .now ? tr("renova ", "renews ") + Clock.relative($0, now: .now) : nil }].compactMap { $0 }.joined(separator: ", ")).font(.footnote).foregroundStyle(Palette.muted)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .card()
        }
    }
}

extension SnapshotRow {
    /// O que o widget Equipe mostra. O recado de agora do Mac vale mais que o resumo de minutos atrás.
    static func mac(_ board: CloudBoard, _ now: MacNow?, bot find: (UUID) -> Bot?) -> (working: [SnapshotRow], latest: [SnapshotRow], at: Date) {
        func row(_ who: String, _ name: String, _ text: String?, _ empty: String) -> SnapshotRow {
            let bot = UUID(uuidString: who).flatMap(find)
            return SnapshotRow(title: name, detail: plain(text) ?? empty, agent: Agent(rawValue: who), bot: bot.map { .init(id: $0.id, name: $0.name, color: $0.color, trait: $0.trait) })
        }
        let doing = tr("trabalhando agora", "working now"), done = tr("terminou", "finished")
        let live = now.flatMap { $0.date > board.date ? $0 : nil }
        let working = live.map { $0.works.map { row($0.who, $0.name, $0.step ?? $0.text, doing) } } ?? board.running.map { row($0.who, $0.name, $0.text, doing) }
        return (Array(working.prefix(4)), board.latest.prefix(3).map { row($0.who, $0.name, $0.text, done) }, live?.date ?? board.date)
    }
    /// Uma linha de widget não desenha as marcas do texto: crase, asterisco e título saem.
    static func plain(_ text: String?) -> String? {
        let flat = (text ?? "").replacingOccurrences(of: "[`*#]+", with: "", options: .regularExpression).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return flat.isEmpty ? nil : String(flat.prefix(90))
    }
}
