import SwiftUI

/// O mesmo botão de "Uso de IA": busca preços e câmbio e refaz a conta.
struct UsageRefresh: View {
    @ObservedObject var model: ProjectsViewModel
    let en: Bool
    var size: CGFloat = 26
    var body: some View {
        GlassIconButton(symbol: "arrow.clockwise", label: en ? "Refresh now" : "Atualizar agora", size: size) { Task { await model.refreshUsage() } }
            .disabled(model.refreshing).opacity(model.refreshing ? 0.5 : 1)
    }
    static func text(_ model: ProjectsViewModel, _ en: Bool) -> String? {
        if model.refreshing { return en ? "Updating…" : "Atualizando…" }
        return model.refreshedAt.map { (en ? "Updated at " : "Atualizado às ") + $0.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) }
    }
}

/// Quanto o projeto usou no mês, por dia e por modelo, contra o limite dele.
struct ProjectUsageCard: View {
    @ObservedObject var model: ProjectsViewModel
    let usage: ProjectUsage
    /// Nome de cada um, pelo id.
    let names: [String: String]
    let limit: Decimal?
    let en: Bool
    /// A equipe fixa não tem limite.
    var setLimit: (() -> Void)?
    @State private var byBot = false
    private var part: Double? { limit.flatMap { $0 > 0 ? NSDecimalNumber(decimal: usage.brl / $0).doubleValue : nil } }

    var body: some View {
        PageCard(title: en ? "Usage this month" : "Uso do mês") {
            if let setLimit { Button(limit == nil ? (en ? "Set a limit" : "Definir limite") : (en ? "Change limit" : "Mudar limite"), action: setLimit).buttonStyle(.plain) }
            UsageRefresh(model: model, en: en)
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: UsageText.total(usage, en)).font(.system(size: 30, weight: .thin)).monospacedDigit()
                    Text(verbatim: limit.map { (en ? "of " : "de ") + DisplayUnits().round($0, from: .brl) } ?? (setLimit == nil ? (en ? "by the team" : "pela equipe") : en ? "no limit" : "sem limite")).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                    Spacer(minLength: 0)
                    if let part { Text(verbatim: "\(Int(min(part, 9.99) * 100))%").font(.system(size: 13)).monospacedDigit().foregroundStyle(CompanionStyle.muted) }
                }.lineLimit(1)
                if let part, let limit {
                    bar(part, height: 6).accessibilityHidden(true)
                    Text(verbatim: part >= 1 ? (en ? "Limit reached: the bots stopped." : "Limite atingido: os bots pararam.") : (en ? "\(UsageText.money(limit - usage.brl)) left. At the limit, the bots stop." : "Faltam \(UsageText.money(limit - usage.brl)). No limite, os bots param."))
                        .font(.system(size: 12)).foregroundStyle(part >= 0.8 ? CompanionStyle.ink : CompanionStyle.muted)
                }
            }
            if usage.brl > 0 { days }
            if usage.lines.isEmpty {
                Text(usage.unmeasured > 0 ? (en ? "The next answers show the model and the usage here." : "As próximas respostas mostram aqui o modelo e o uso.") : en ? "When a bot answers, the model and the usage show up here." : "Quando um bot responder, o modelo e o uso aparecem aqui.").foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    if usage.brl > 0, usage.bots.count > 1 { PageChoices(values: [false, true], selection: $byBot, columns: 2, height: 28) { $0 ? (setLimit == nil ? (en ? "By person" : "Por pessoa") : en ? "By bot" : "Por bot") : (en ? "By model" : "Por modelo") } }
                    if byBot, usage.brl > 0, usage.bots.count > 1 {
                        ForEach(usage.bots) { share in entry(names[share.id] ?? (en ? "Deleted bot" : "Bot apagado"), answers: share.answers, tokens: share.tokens, brl: share.brl) }
                    } else { ForEach(usage.lines) { entry(UsageText.model($0.ref), answers: $0.answers, tokens: $0.tokens, brl: $0.brl) } }
                }
            }
            Text(verbatim: note).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var note: String {
        var lines = [UsageRefresh.text(model, en).map { $0 + (model.refreshing ? "" : ".") }, en ? "Reference value: each model's list price, at the day's rate. It is not a charge: Claude Code and Codex are in your subscription." : "Valor de referência: preço de tabela de cada modelo, no câmbio do dia. Não é cobrança: Claude Code e Codex já estão na sua assinatura."]
        if usage.unpriced > 0 { lines.append(en ? "\(UsageText.answers(usage.unpriced, en)) without a reported price stay out of the sum." : "\(UsageText.answers(usage.unpriced, en)) sem preço informado \(usage.unpriced == 1 ? "fica" : "ficam") fora da soma.") }
        if usage.unmeasured > 0 { lines.append(en ? "\(UsageText.answers(usage.unmeasured, en)) from before measuring stay out of the sum: there is no record of what they used." : "\(UsageText.answers(usage.unmeasured, en)) de antes da medição \(usage.unmeasured == 1 ? "fica" : "ficam") fora da soma: não há registro do que usaram.") }
        if limit != nil { lines.append(en ? "With a limit, bots skip models billed by API key." : "Com limite, os bots não usam modelos cobrados por chave de API.") }
        return lines.compactMap { $0 }.joined(separator: " ")
    }

    private var days: some View {
        let top = usage.days.max() ?? 0
        return VStack(spacing: 5) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(usage.days.enumerated()), id: \.offset) { index, value in
                    let part = top > 0 ? NSDecimalNumber(decimal: value / top).doubleValue : 0
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        RoundedRectangle(cornerRadius: 2).fill(value > 0 ? CompanionStyle.accent : CompanionStyle.edge.opacity(0.12)).frame(height: value > 0 ? max(3, 48 * part) : 2)
                    }.frame(maxWidth: 18).frame(height: 48).contentShape(Rectangle())
                        .help((en ? "Day \(index + 1): " : "Dia \(index + 1): ") + UsageText.money(value))
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            HStack { Text(en ? "Day 1" : "Dia 1"); Spacer(); Text(en ? "Today" : "Hoje") }.font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(en ? "Usage per day" : "Uso por dia")
        .accessibilityValue(usage.days.enumerated().filter { $0.element > 0 }.map { (en ? "day " : "dia ") + "\($0.offset + 1), " + UsageText.money($0.element) }.joined(separator: "; "))
    }

    private func entry(_ name: String, answers: Int, tokens: Int, brl: Decimal) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: name).lineLimit(1)
                Text(verbatim: UsageText.answers(answers, en) + (tokens > 0 ? " · " + UsageText.tokens(tokens, en) : "")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                Spacer(minLength: 4)
                Text(verbatim: brl > 0 ? UsageText.money(brl) : (en ? "no price" : "sem preço")).font(.system(size: 12)).monospacedDigit().foregroundStyle(brl > 0 ? CompanionStyle.ink : CompanionStyle.muted).lineLimit(1).fixedSize()
            }
            if usage.brl > 0 { bar(NSDecimalNumber(decimal: brl / usage.brl).doubleValue, height: 4).accessibilityHidden(true) }
        }.accessibilityElement(children: .combine)
    }

    private func bar(_ part: Double, height: CGFloat) -> some View {
        GeometryReader { area in
            RoundedRectangle(cornerRadius: height / 2).fill(CompanionStyle.edge.opacity(0.12))
                .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: height / 2).fill(CompanionStyle.accent).frame(width: area.size.width * min(1, max(0, part))) }
        }.frame(height: height)
    }
}
