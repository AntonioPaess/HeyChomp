import Charts
import SwiftUI

/// A mesma página "Uso de IA" do Mac: tudo o que Codex, Claude Code e Antigravity usaram lá, por período e por IA.
struct UsageView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @AppStorage("usage.days") private var days = 7
    @State private var provider: String?
    @State private var picked: Date?
    /// Cartões abertos por inteiro. Fechados, mostram os primeiros.
    @State private var opened: Set<String> = []
    private static let short = 5

    private var usage: MacUsage? { app.macUsage }

    var body: some View {
        ScreenScroll {
            if let usage, let pane = usage.pane(days: days, provider: provider), let everyone = usage.pane(days: days, provider: nil) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        filter(provider ?? tr("Todas as IAs", "All AIs"), hint: tr("Filtrar por IA", "Filter by AI")) {
                            Picker("", selection: $provider) { Text(tr("Todas as IAs", "All AIs")).tag(String?.none); ForEach(everyone.shares) { Text($0.name).tag(String?.some($0.name)) } }
                        }
                        filter(UsageWords.period(days), hint: tr("Período", "Period")) {
                            Picker("", selection: $days) { ForEach([1, 7, 30], id: \.self) { Text(UsageWords.period($0)).tag($0) } }
                        }
                        Spacer(minLength: 0)
                    }
                    Text(UsageWords.read(usage)).font(.footnote).foregroundStyle(Palette.muted)
                }
                if case .failed(let text) = app.mac.phase { Text(text).font(.footnote).foregroundStyle(Palette.muted) }
                HStack(spacing: Metrics.spacing) {
                    tile("Tokens", pane.tokens > 0 ? UsageWords.compact(pane.tokens) : "–", pane.bars.map(Double.init))
                    tile(tr("Custo estimado", "Estimated cost"), pane.cost ?? "–", days > 1 ? pane.costs : [])
                }
                bars(pane)
                shares(everyone)
                limits(usage)
                ranking(tr("Modelos", "Models"), pane.models, of: "models")
                ranking(tr("Projetos", "Projects"), pane.projects, of: "projects")
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "terminal").foregroundStyle(Palette.muted)
                    Text(working(usage).isEmpty ? tr("Nenhum agente rodando no Mac", "No agent running on the Mac") : working(usage).map { "\($0.provider) · \($0.project)" }.joined(separator: "\n")).font(.subheadline)
                    Spacer(minLength: 0)
                }
                .card()
                if !usage.groups.isEmpty { insideApp(usage) }
                Text(tr("Custo estimado pelo preço de tabela de cada modelo. Com assinatura (Claude Code, Codex) não é cobrança; com chave de API, quem cobra é o serviço.", "Cost estimated at each model's list price. With a subscription (Claude Code, Codex) it isn't a charge; with an API key, the service bills you."))
                    .font(.footnote).foregroundStyle(Palette.muted)
            } else {
                EmptyCard(title: tr("Ainda sem leitura", "No reading yet"), text: usage == nil ? tr("Abra o HeyChomp no Mac com o iCloud ligado nos dois, ou deixe os dois perto, e puxe esta tela para baixo.", "Open HeyChomp on your Mac with iCloud on for both, or keep them near each other, and pull this screen down.")
                          : tr("Atualize o HeyChomp no Mac para ver os totais por período e puxe esta tela para baixo.", "Update HeyChomp on your Mac to see totals by period, then pull this screen down."))
            }
        }
        .navigationTitle(tr("Uso de IA", "AI usage")).navigationBarTitleDisplayMode(.inline)
        .refreshable { await app.mac.sync() }
        .task { await app.mac.sync(force: false) }
        .onChange(of: days) { picked = nil }.onChange(of: provider) { picked = nil }
    }

    private func working(_ usage: MacUsage) -> [MacUsage.Work] { (usage.working ?? []).filter { provider == nil || $0.provider == provider } }

    private func filter<Items: View>(_ title: String, hint: String, @ViewBuilder items: () -> Items) -> some View {
        Menu(content: items) {
            HStack(spacing: 6) { Text(title); Image(systemName: "chevron.down").font(.caption2.weight(.semibold)) }
                .font(.subheadline).foregroundStyle(Palette.ink).padding(.horizontal, 14).frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.glass))
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline) }
        }
        .accessibilityLabel("\(hint): \(title)")
    }

    private func tile(_ title: String, _ value: String, _ values: [Double]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(Palette.muted)
            Text(value).font(.system(size: 32, weight: .light)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            Spark(values: values).stroke(Palette.accent, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)).frame(height: 28).padding(.top, 6).opacity(values.contains { $0 > 0 } ? 1 : 0).accessibilityHidden(true)
        }
        .card().accessibilityElement(children: .combine)
    }

    private func bars(_ pane: MacUsage.Pane) -> some View {
        let unit: Calendar.Component = days > 1 ? .day : .hour, now = Calendar.current.dateInterval(of: unit, for: .now)?.start ?? .now
        let points = pane.points(), shown = points.last { $0.date <= (picked ?? now) } ?? points.last
        return VStack(alignment: .leading, spacing: 14) {
            CardTitle(title: days > 1 ? tr("Uso por dia", "Usage by day") : tr("Uso por hora", "Usage by hour"), trailing: shown.map { "\(moment($0.date, now)) · \(UsageWords.compact($0.tokens))" })
            if pane.tokens == 0 { Text(tr("Nenhum uso de IA neste período.", "No AI use in this period.")).font(.subheadline).foregroundStyle(Palette.muted) }
            else {
                Chart(points, id: \.date) { item in
                    BarMark(x: .value("", item.date, unit: unit), y: .value("Tokens", item.tokens), width: .ratio(days == 7 ? 0.4 : 0.65))
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
                        .foregroundStyle(item.date == shown?.date ? Palette.accent : Palette.ink.opacity(0.4))
                }
                .chartYAxis(.hidden).chartXSelection(value: $picked)
                .chartXAxis {
                    AxisMarks(values: .stride(by: unit, count: days > 7 ? 7 : days > 1 ? 1 : 6)) { _ in
                        AxisValueLabel(format: days > 7 ? .dateTime.day().month(.abbreviated).locale(AppLanguage.locale) : days > 1 ? .dateTime.weekday(.abbreviated).locale(AppLanguage.locale) : .dateTime.hour().locale(AppLanguage.locale), centered: days <= 7 && days > 1)
                    }
                }
                .frame(height: 150)
            }
        }
        .card()
    }

    private func moment(_ date: Date, _ now: Date) -> String {
        if date == now { return days > 1 ? tr("hoje", "today") : tr("esta hora", "this hour") }
        return days > 1 ? date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(AppLanguage.locale)) : Clock.time(date)
    }

    /// Cor presa à IA, nunca à posição: filtrar não repinta ninguém.
    private func tint(_ index: Int) -> Color { [Palette.accent, Palette.ink.opacity(0.8), Palette.ink.opacity(0.4)][min(index, 2)] }

    private func shares(_ pane: MacUsage.Pane) -> some View {
        let sum = Double(max(pane.tokens, 1))
        return VStack(alignment: .leading, spacing: 14) {
            CardTitle(title: tr("Por IA", "By AI"))
            HStack(spacing: 20) {
                ZStack {
                    ForEach(Array(pane.shares.enumerated()), id: \.element.id) { index, item in
                        let size = 104 - CGFloat(index) * 28
                        Circle().stroke(Palette.ink.opacity(0.06), lineWidth: 10).frame(width: size, height: size)
                        Circle().trim(from: 0, to: Double(item.tokens) / sum).stroke(tint(index), style: StrokeStyle(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90)).frame(width: size, height: size)
                            .opacity(item.tokens == 0 ? 0 : provider == nil || provider == item.name ? 1 : 0.25)
                    }
                }
                .frame(width: 114, height: 114).accessibilityHidden(true)
                VStack(spacing: 4) {
                    ForEach(Array(pane.shares.enumerated()), id: \.element.id) { index, item in
                        Button { withAnimation(Motion.page) { provider = provider == item.name ? nil : item.name } } label: {
                            HStack(spacing: 8) {
                                Circle().fill(tint(index)).frame(width: 8, height: 8)
                                Text(item.name).font(.subheadline).lineLimit(1)
                                Spacer(minLength: 4)
                                Text((Double(item.tokens) / sum).formatted(.percent.precision(.fractionLength(0)))).font(.subheadline).monospacedDigit().foregroundStyle(Palette.muted)
                            }
                            .padding(.horizontal, 10).frame(minHeight: 40).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.ink.opacity(provider == item.name ? 0.1 : 0))).contentShape(Rectangle())
                        }
                        .buttonStyle(.hapticPlain).accessibilityAddTraits(provider == item.name ? .isSelected : [])
                    }
                }
            }
        }
        .card()
    }

    @ViewBuilder private func limits(_ usage: MacUsage) -> some View {
        // O que está mais perto de acabar vem primeiro: é o que não pode ficar escondido.
        let all = usage.limits.filter { provider == nil || $0.provider == provider }.sorted { $0.used > $1.used }, shown = first(all, of: "limits")
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: tr("Limites dos planos", "Plan limits"))
                ForEach(shown) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Text(item.title).font(.subheadline); Spacer(); Text("\(Int((item.used * 100).rounded()))%").font(.subheadline).monospacedDigit() }
                        ProgressTrack(progress: item.used, tint: item.used >= 0.8 ? Palette.warning : Palette.accent)
                        if let reset = item.resetsAt { Text(tr("Volta ", "Resets ") + (Calendar.current.isDateInToday(reset) ? tr("às ", "at ") + Clock.time(reset) : "\(Clock.day(reset)), \(Clock.time(reset))")).font(.footnote).foregroundStyle(Palette.muted) }
                    }
                    .accessibilityElement(children: .combine)
                }
                more(all.count, of: "limits")
            }
            .card()
        }
    }

    private func first<Item>(_ items: [Item], of card: String) -> [Item] { opened.contains(card) ? items : Array(items.prefix(Self.short)) }

    @ViewBuilder private func more(_ count: Int, of card: String) -> some View {
        if count > Self.short {
            let open = opened.contains(card)
            Button { withAnimation(Motion.page) { if open { opened.remove(card) } else { opened.insert(card) } } } label: {
                HStack(spacing: 6) {
                    Text(open ? tr("Ver menos", "Show less") : tr("Ver mais \(count - Self.short)", "Show \(count - Self.short) more"))
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption2.weight(.semibold))
                }
                .font(.subheadline).foregroundStyle(Palette.accent).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.hapticPlain)
        }
    }

    private func ranking(_ title: String, _ rows: [MacUsage.Rank], of card: String) -> some View {
        let top = Double(max(rows.first?.tokens ?? 1, 1))
        return VStack(alignment: .leading, spacing: 14) {
            CardTitle(title: title, trailing: rows.isEmpty ? nil : "tokens")
            if rows.isEmpty { Text(tr("Nada neste período.", "Nothing in this period.")).font(.subheadline).foregroundStyle(Palette.muted) }
            ForEach(first(rows, of: card)) { row in
                VStack(spacing: 6) {
                    HStack { Text(row.name).lineLimit(1).truncationMode(.middle); Spacer(minLength: 8); Text(UsageWords.compact(row.tokens)).monospacedDigit().foregroundStyle(Palette.muted) }.font(.subheadline)
                    ProgressTrack(progress: Double(row.tokens) / top, tint: Palette.ink.opacity(0.5))
                }
                .accessibilityElement(children: .combine)
            }
            more(rows.count, of: card)
        }
        .card()
    }

    /// Só o que os bots do HeyChomp fizeram: é outra conta, então fica embaixo e com o nome dela.
    private func insideApp(_ usage: MacUsage) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            CardTitle(title: tr("Bots do HeyChomp", "HeyChomp bots"), trailing: "\(usage.total) \(tr("no mês", "this month"))")
            ForEach(first(usage.groups, of: "groups")) { group in
                Button { router.push(.usageGroup(group.id)) } label: {
                    HStack { Text(UsageWords.name(group)).font(.subheadline); Spacer(); Text(group.value).font(.subheadline).monospacedDigit().foregroundStyle(Palette.muted); Image(systemName: "chevron.right").font(.caption).foregroundStyle(Palette.muted) }
                        .frame(minHeight: 32).contentShape(Rectangle())
                }
                .buttonStyle(.hapticPlain)
            }
            more(usage.groups.count, of: "groups")
        }
        .card()
    }
}

private struct Spark: Shape {
    let values: [Double]
    func path(in rect: CGRect) -> Path {
        guard values.count > 1, let top = values.max(), top > 0 else { return Path() }
        return Path { path in
            for (index, value) in values.enumerated() {
                let point = CGPoint(x: rect.width * CGFloat(index) / CGFloat(values.count - 1), y: rect.height * (1 - value / top))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
    }
}

/// O total dos últimos 7 dias, que abre a página. Sem ligação, leva a ligar.
struct UsageLink: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        if app.mac.isLinked || app.macUsage != nil {
            let pane = app.macUsage?.pane(days: 7, provider: nil)
            Button { router.push(.usage) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack { Text(tr("Uso de IA em 7 dias", "AI usage in 7 days")).font(.subheadline).foregroundStyle(Palette.muted); Spacer(); Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.muted) }
                    if let pane {
                        Text(pane.cost ?? UsageWords.compact(pane.tokens) + " tokens").font(.largeTitle.weight(.light)).monospacedDigit()
                        if pane.cost != nil { Text(UsageWords.compact(pane.tokens) + " tokens · " + tr("custo estimado", "estimated cost")).font(.footnote).foregroundStyle(Palette.muted) }
                    } else { Text(tr("Ainda sem leitura", "No reading yet")).font(.headline) }
                    if let used = app.macUsage?.limits.max(by: { $0.used < $1.used }) {
                        ProgressTrack(progress: used.used, tint: used.used >= 0.8 ? Palette.warning : Palette.accent).padding(.top, 4)
                        Text("\(used.title): \(Int((used.used * 100).rounded()))%").font(.footnote).foregroundStyle(Palette.muted)
                    }
                }
                .card()
            }
            .buttonStyle(.hapticPlain)
        } else {
            Button { router.push(.mac) } label: { ValueRow(title: tr("Uso de IA", "AI usage"), detail: tr("Ligue ao Mac para ver gastos e limites", "Link to your Mac to see spending and limits"), opens: true).card() }.buttonStyle(.hapticPlain)
        }
    }
}

enum UsageWords {
    static func name(_ group: MacUsage.Group) -> String { group.name.isEmpty ? tr("Equipe HeyChomp", "HeyChomp team") : group.name }
    static func answers(_ count: Int) -> String { count == 1 ? tr("1 resposta", "1 answer") : tr("\(count) respostas", "\(count) answers") }
    static func period(_ days: Int) -> String { days == 1 ? tr("Hoje", "Today") : tr("\(days) dias", "\(days) days") }
    static func compact(_ value: Int64) -> String { Double(value).formatted(.number.notation(.compactName).precision(.fractionLength(0...1)).locale(AppLanguage.locale)) }
    /// A hora em que o Mac leu os registros, não a hora da conversa entre os aparelhos.
    static func read(_ usage: MacUsage) -> String { usage.readAt.map { tr("O Mac leu os registros ", "The Mac read the records ") + Clock.ago($0, now: .now) } ?? tr("O Mac ainda está lendo os registros", "The Mac is still reading the records") }
}
