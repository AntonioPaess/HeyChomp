import SwiftUI

/// Um bot por dentro: o que está fazendo, o que já fez e quanto isso usou.
struct BotHistory: View {
    @ObservedObject var model: ProjectsViewModel
    let bot: ProjectBot
    let project: Project
    let en: Bool
    let animates: Bool
    let edit: () -> Void
    let openGroup: () -> Void
    var delete: () -> Void = {}
    @State private var costliest = false
    @State private var confirming = false
    @Environment(\.dismiss) private var dismiss
    private var runs: [BotRun] { (model.project(project.id) ?? project).history.filter { $0.bot == bot.id } }

    var body: some View {
        let runs = runs, state = model.state(bot), month = ProjectUsage(runs, month: .now), whole = ProjectUsage((model.project(project.id) ?? project).history, month: .now)
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 18) {
                BotFigure(look: bot.look, size: 104, mood: state.mood, animates: animates)
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: bot.name).font(.system(size: 30, weight: .thin)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(verbatim: bot.title(en) + " · " + bot.access.name(en) + " · " + (bot.model.map(BotEditor.title) ?? (en ? "Automatic model" : "Modelo automático"))).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                    if !bot.brief.isEmpty { Text(verbatim: bot.brief).font(.system(size: 13)).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 12)
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 12)).frame(width: 32, height: 32).background(CompanionStyle.edge.opacity(0.08), in: SoftRect()).contentShape(SoftRect()) }
                    .buttonStyle(PressScale()).keyboardShortcut(.cancelAction).accessibilityLabel(en ? "Close" : "Fechar").frame(maxHeight: .infinity, alignment: .top)
            }.fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 5) {
                Text(en ? "Now" : "Agora").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                Text(verbatim: model.doing[bot.id].map { state == .waiting ? (en ? "Waiting for your answer: " : "Esperando a sua resposta: ") + $0 : $0 } ?? (en ? "Free. Call it in the group with @\(bot.name)." : "Livre. Chame no grupo com @\(bot.name)."))
                    .font(.system(size: 14)).lineLimit(3).foregroundStyle(state == .free ? CompanionStyle.ink : CompanionStyle.accent)
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(CompanionStyle.edge.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            if !month.lines.isEmpty { spending(month, whole) }
            HStack(alignment: .firstTextBaseline) {
                Text(en ? "What it has done" : "O que ele já fez").font(.system(size: 16, weight: .medium))
                Spacer()
                if runs.count > 1 { PageChoices(values: [false, true], selection: $costliest, columns: 2, height: 28) { $0 ? (en ? "Costliest" : "Mais caros") : (en ? "Latest" : "Recentes") }.frame(width: 220) }
            }
            if runs.isEmpty {
                Text(en ? "Nothing yet. Each request it answers is kept here, with the model, the time and the usage." : "Nada ainda. Cada pedido que ele atender fica guardado aqui, com o modelo, o tempo e o uso.")
                    .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView { LazyVStack(alignment: .leading, spacing: 0) { ForEach(costliest ? runs.sorted { ($0.brl, $0.tokens) > ($1.brl, $1.tokens) } : runs) { row($0) } } }.scrollIndicators(.hidden).frame(maxHeight: .infinity)
            }
            HStack {
                Button(en ? "Delete bot" : "Apagar bot", role: .destructive) { confirming = true }.buttonStyle(IslandActionStyle(height: 36))
                Spacer()
                Button(en ? "Open group" : "Abrir o grupo") { dismiss(); openGroup() }.buttonStyle(IslandActionStyle(height: 36))
                Button(en ? "Edit bot" : "Editar bot", action: edit).buttonStyle(IslandActionStyle(primary: true, height: 36))
            }
        }
        .padding(26).frame(width: 720, height: 700).background(CompanionStyle.background).foregroundStyle(CompanionStyle.ink)
        .confirmationDialog(en ? "Delete \(bot.name)?" : "Apagar \(bot.name)?", isPresented: $confirming) {
            Button(en ? "Delete bot" : "Apagar bot", role: .destructive) { dismiss(); delete() }
        } message: { Text(en ? "It leaves the project and its history can't be opened again. What it already used stays in the month's total." : "Ele sai do projeto e o histórico dele não abre mais. O que já usou continua no total do mês.") }
    }

    /// Quanto ele usou, em quê, e o que os números dizem sobre a causa.
    private func spending(_ month: ProjectUsage, _ whole: ProjectUsage) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(en ? "Usage this month" : "Uso do mês").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                    UsageRefresh(model: model, en: en, size: 22)
                }.frame(height: 15)
                Text(verbatim: UsageText.money(month.brl)).font(.system(size: 26, weight: .thin)).monospacedDigit()
                Text(verbatim: UsageText.answers(month.answers, en) + (whole.brl > 0 ? " · " + "\(UsageText.percent(month.brl, whole.brl))% " + (en ? "of the project" : "do projeto") : "")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                if let when = UsageRefresh.text(model, en) { Text(verbatim: when).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                Text(en ? "Models, most used first" : "Modelos, do mais usado ao menos").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                ForEach(month.lines.prefix(3)) { line in
                    HStack(spacing: 6) {
                        Text(verbatim: UsageText.model(line.ref)).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(verbatim: "\(line.answers)× · " + (line.brl > 0 ? UsageText.money(line.brl) : (en ? "no price" : "sem preço"))).monospacedDigit().foregroundStyle(CompanionStyle.muted).lineLimit(1).fixedSize()
                    }.font(.system(size: 12))
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                Text(en ? "What weighs" : "O que pesa").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                ForEach(UsageText.causes(month, of: bot.id, in: whole, en), id: \.self) { Text(verbatim: $0).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(14).background(CompanionStyle.edge.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func row(_ run: BotRun) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: run.request).font(.system(size: 13, weight: .medium)).lineLimit(2)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if run.failed { Image(systemName: "exclamationmark.triangle").font(.system(size: 11)).accessibilityLabel(en ? "Did not finish" : "Não terminou") }
                Text(verbatim: run.answer).font(.system(size: 13)).lineLimit(3)
            }.foregroundStyle(CompanionStyle.muted)
            Text(verbatim: Self.detail(run, en)).font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted).lineLimit(1).truncationMode(.middle)
        }
        .textSelection(.enabled).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Rectangle().fill(CompanionStyle.edge.opacity(0.08)).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    static func detail(_ run: BotRun, _ en: Bool) -> String {
        let day = ProjectsPage.when(run.date, en), hour = run.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        var parts = [Calendar.current.isDateInToday(run.date) ? day : day + " " + hour]
        parts += run.uses.map { UsageText.model($0.ref) }
        if run.seconds >= 1 { parts.append(UsageText.time(run.seconds)) }
        let tokens = run.uses.compactMap(\.tokens).reduce(0, +)
        if tokens > 0 { parts.append(UsageText.tokens(tokens, en)) }
        if !run.uses.isEmpty, run.uses.allSatisfy({ $0.brl != nil }) { parts.append(UsageText.money(run.uses.compactMap(\.brl).reduce(0, +))) }
        return parts.joined(separator: " · ")
    }
}

enum UsageText {
    /// O valor do mês, ou o aviso de que houve uso e ninguém mediu.
    static func total(_ usage: ProjectUsage, _ en: Bool) -> String { usage.unknown ? (en ? "Not measured" : "Não medido") : money(usage.brl) }
    static func percent(_ part: Decimal, _ whole: Decimal) -> Int { whole > 0 ? Int((NSDecimalNumber(decimal: part / whole).doubleValue * 100).rounded()) : 0 }
    /// Só o que os números mostram: preço por resposta contra os colegas, leitura, falhas.
    static func causes(_ month: ProjectUsage, of bot: String, in whole: ProjectUsage, _ en: Bool) -> [String] {
        var causes: [String] = []
        let others = whole.bots.filter { $0.id != bot && $0.brl > 0 }, count = others.reduce(0) { $0 + $1.answers }
        if let own = whole.bots.first(where: { $0.id == bot }), own.brl > 0, own.answers > 0, count > 0 {
            func number(_ value: Decimal) -> Double { NSDecimalNumber(decimal: value).doubleValue }
            func shown(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: en ? "en_US" : "pt_BR"))) }
            let spent = number(others.reduce(Decimal(0)) { $0 + $1.brl }), tokens = Double(others.reduce(0) { $0 + $1.tokens })
            let times = number(own.average) / (spent / Double(count))
            if times >= 1.5 {
                // O custo é volume × preço. Separar os dois diz o que mudar.
                var why: [String] = []
                if tokens > 0, own.tokens > 0 {
                    let volume = Double(own.tokens) / Double(own.answers) / (tokens / Double(count)), rate = times / volume
                    if volume >= 1.2 { why.append(en ? "it processed \(shown(volume))× more tokens" : "processou \(shown(volume))× mais tokens") }
                    if rate >= 1.2 { why.append(en ? "its model costs \(shown(rate))× more per token" : "o modelo custa \(shown(rate))× mais por token") }
                }
                let start = own.answers == 1 ? (en ? "This answer cost \(shown(times))× the other bots'" : "Esta resposta custou \(shown(times))× a média dos outros bots") : (en ? "Each answer costs \(shown(times))× the other bots'" : "Cada resposta custa \(shown(times))× a média dos outros bots")
                causes.append(start + (why.isEmpty ? "." : ": " + why.joined(separator: en ? " and " : " e ") + "."))
            }
        }
        if let read = month.readPart, read >= 0.9 { causes.append(en ? "\(Int(read * 100))% is reading: conversation, memory and files. A shorter request or a smaller folder lowers it." : "\(Int(read * 100))% é leitura: conversa, memória e arquivos. Pedido mais curto ou pasta menor reduz.") }
        if month.failures > 0 { causes.append(en ? "\(month.failures) did not finish." : month.failures == 1 ? "1 pedido não terminou." : "\(month.failures) pedidos não terminaram.") }
        return causes.isEmpty ? [en ? "Nothing out of the ordinary." : "Nada fora do comum."] : causes
    }
    static func model(_ ref: ModelRef) -> String { ref.model == "default" ? TurnRunner.providerName(ref.provider) : ModelName.title(ref) }
    static func answers(_ count: Int, _ en: Bool) -> String { count == 1 ? (en ? "1 answer" : "1 resposta") : en ? "\(count) answers" : "\(count) respostas" }
    static func tokens(_ count: Int, _ en: Bool) -> String { count.formatted(.number.notation(.compactName).locale(Locale(identifier: en ? "en_US" : "pt_BR"))) + " tokens" }
    /// O projeto guarda em real, no câmbio do dia; aqui sai na moeda escolhida em Ajustes.
    static func money(_ value: Decimal) -> String { DisplayUnits().money(value, from: .brl) }
    static func time(_ seconds: Double) -> String { seconds < 60 ? "\(Int(seconds)) s" : "\(Int(seconds) / 60) min \(Int(seconds) % 60) s" }
}
