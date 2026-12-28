import Charts
import SwiftUI
import UniformTypeIdentifiers

extension MoneyCategory {
    /// Fixed order, checked for colour blindness on the dark surface. The rest is grey.
    var tint: Color {
        switch self {
        case .home: Color(red: 0.200, green: 0.549, blue: 0.929)
        case .groceries: Color(red: 0.906, green: 0.400, blue: 0.141)
        case .restaurants: Color(red: 0.596, green: 0.529, blue: 0.937)
        case .health: Color(red: 0.824, green: 0.557, blue: 0.020)
        case .transport: Color(red: 0.886, green: 0.302, blue: 0.545)
        default: Color(red: 0.557, green: 0.557, blue: 0.588)
        }
    }
    func title(_ en: Bool) -> String { en ? englishTitle : title }
}

/// Elinor on the Mac: what is free to spend, from the statements and bills the person added.
struct ElinorBoard<Extra: View>: View {
    enum Tab: String, CaseIterable { case summary, spending, commitments, accounts, worth }

    @ObservedObject var finance: FinanceViewModel
    let en: Bool
    /// Creates a real reminder with Gantt. Returns the day it was set for.
    let remind: (String) -> Date?
    @ViewBuilder var aiCosts: Extra
    @State private var tab: Tab
    @Environment(\.pageHeight) private var pageHeight
    @State private var sheet: FinanceSheet?
    @State private var picksFile = false
    @State private var notice: (text: String, failed: Bool)?

    init(finance: FinanceViewModel, en: Bool, tab: Tab = .summary, remind: @escaping (String) -> Date?, @ViewBuilder aiCosts: () -> Extra) {
        self.finance = finance; self.en = en; self.remind = remind; self.aiCosts = aiCosts(); _tab = State(initialValue: tab)
    }

    private var summary: FinanceSummary { FinanceSummary(book: finance.book, english: en) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            FinanceTabs(selection: $tab, en: en)
            if finance.saveFailed { NoticeLine(text: en ? "I couldn't read or save your finances. Nothing was replaced. Check the free space and try again." : "Não consegui ler ou salvar suas finanças. Nada foi trocado. Confira o espaço livre e tente de novo.", failed: true) }
            if let notice { NoticeLine(text: notice.text, failed: notice.failed) }
            switch tab {
            case .summary: if finance.book.isEmpty { start } else { SummaryTab(finance: finance, summary: summary, en: en, sheet: $sheet, tab: $tab, cancel: cancel) }
            case .spending: SpendingTab(finance: finance, summary: summary, en: en, sheet: $sheet, importFile: { picksFile = true }); aiCosts
            case .commitments: CommitmentsTab(finance: finance, summary: summary, en: en, sheet: $sheet)
            case .accounts: AccountsTab(finance: finance, en: en, sheet: $sheet, importFile: { picksFile = true })
            case .worth: WorthTab(finance: finance, summary: summary, en: en, sheet: $sheet, tab: $tab)
            }
            Text(en ? "Elinor only reads. She doesn't pay, transfer or ask for a bank password. Direct bank connection: coming."
                    : "A Elinor só lê. Não faz Pix, não paga e não pede senha de banco. Conexão direta com o banco: em breve.")
                .font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
        }
        .fileImporter(isPresented: $picksFile, allowedContentTypes: [UTType(filenameExtension: "ofx") ?? .data, .commaSeparatedText, .plainText]) { picked in
            if case .success(let file) = picked { open(file) }
        }
        .dropDestination(for: URL.self) { files, _ in
            guard let file = files.first(where: \.isFileURL) else { return false }
            open(file); return true
        }
        .sheet(item: $sheet) { item in
            FinanceSheetView(sheet: item, finance: finance, en: en) { notice = ($0, false) }
        }
    }

    /// Sem extrato, a página inteira é o lugar de soltar o arquivo.
    private var start: some View {
        VStack(spacing: 14) {
            IslandActor(persona: .elinor, animation: .idle, size: 150, animates: false)
            Text(en ? "Drop your statement here" : "Solte o extrato aqui").font(.system(size: 32, weight: .thin))
            Text(en ? "Export it from your bank's app or website as OFX or CSV. Elinor adds it up, sorts it by category and shows what is free to spend. The file stays on this Mac."
                    : "Exporte em OFX ou CSV pelo app ou site do banco. A Elinor soma, separa por categoria e mostra quanto dá para gastar. O arquivo não sai deste Mac.")
                .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).multilineTextAlignment(.center).frame(maxWidth: 480).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(en ? "Choose file" : "Escolher arquivo") { picksFile = true }.buttonStyle(IslandActionStyle(primary: true, height: 34))
                Button(en ? "Add by hand" : "Cadastrar à mão") { sheet = .account(MoneyAccount(name: "", updatedAt: .now)) }.buttonStyle(IslandActionStyle(height: 34))
                Button(en ? "Just my bills" : "Só as contas a pagar") { tab = .commitments }.buttonStyle(IslandActionStyle(height: 34))
            }.fixedSize().padding(.top, 4)
        }
        .padding(24).frame(maxWidth: .infinity, minHeight: max(340, PageGrid.body(pageHeight) - 170))
        .background(CompanionStyle.edge.opacity(0.05), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [6, 6])) }
    }

    private func open(_ file: URL) {
        notice = nil
        do { sheet = .statement(try finance.readStatement(file)) }
        catch { let known = error as? StatementError ?? .unreadable; notice = (en ? known.englishMessage : known.message, true) }
    }

    private func cancel(_ charge: RepeatedCharge) {
        let title = (en ? "Cancel " : "Cancelar ") + "\(charge.title) (\(Money.text(charge.amount)))"
        guard let day = remind(title) else { notice = (en ? "I couldn't create the reminder." : "Não consegui criar o lembrete.", true); return }
        finance.change { $0.keptCharges.insert(charge.key) }
        notice = (en ? "Reminder set with Gantt for \(FinanceDay.text(day, en)). You cancel it on the service's site."
                     : "Lembrete criado com o Gantt para \(FinanceDay.text(day, en)). Quem cancela é você, no site do serviço.", false)
    }
}

enum FinanceSheet: Identifiable {
    case account(MoneyAccount), commitment(Commitment), goal(MoneyGoal), salary, statement(ParsedStatement), category(MoneyCategory, Date), day(Date)
    var id: String {
        switch self {
        case .account(let item): "account-\(item.id)"
        case .commitment(let item): "commitment-\(item.id)"
        case .goal(let item): "goal-\(item.id)"
        case .salary: "salary"
        case .statement(let item): "statement-\(item.hashValue)"
        case .category(let item, let month): "category-\(item.rawValue)-\(month.timeIntervalSince1970)"
        case .day(let date): "day-\(date.timeIntervalSince1970)"
        }
    }
}

enum FinanceDay {
    static func text(_ date: Date, _ en: Bool) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Locale(identifier: en ? "en_US" : "pt_BR")))
            .replacingOccurrences(of: ".", with: "").replacingOccurrences(of: " de ", with: " ").replacingOccurrences(of: ",", with: "")
    }
    static func month(_ date: Date, _ en: Bool, wide: Bool = false) -> String {
        date.formatted(.dateTime.month(wide ? .wide : .abbreviated).locale(Locale(identifier: en ? "en_US" : "pt_BR"))).replacingOccurrences(of: ".", with: "")
    }
}

// MARK: - Pieces

extension View {
    func financeCard(padding: CGFloat = 22) -> some View { self.padding(padding).frame(maxWidth: .infinity, alignment: .topLeading).glassPanel(radius: 24) }
}

/// Rounded rectangle, never a capsule.
struct FinanceButton: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        configuration.label.font(.system(size: 13, weight: .medium)).padding(.horizontal, 16).frame(minHeight: 36)
            .foregroundStyle(!enabled ? CompanionStyle.muted : primary ? CompanionStyle.accentOnFill : CompanionStyle.ink)
            .background(primary && enabled ? CompanionStyle.accent : CompanionStyle.edge.opacity(enabled ? 0.10 : 0.06), in: shape)
            .opacity(configuration.isPressed ? 0.8 : 1).contentShape(shape)
    }
}

private struct NoticeLine: View {
    let text: String
    let failed: Bool
    var body: some View {
        Label(text, systemImage: failed ? "exclamationmark.triangle" : "checkmark").font(.system(size: 12, weight: .medium))
            .foregroundStyle(failed ? CompanionStyle.negative : CompanionStyle.accent)
    }
}

private struct FinanceTabs<Tab: RawRepresentable & CaseIterable & Hashable>: View where Tab.RawValue == String, Tab.AllCases: RandomAccessCollection {
    @Binding var selection: Tab
    let en: Bool
    private func title(_ tab: Tab) -> String {
        switch tab.rawValue {
        case "summary": en ? "Summary" : "Resumo"
        case "spending": en ? "Spending" : "Gastos"
        case "commitments": en ? "Commitments" : "Compromissos"
        case "accounts": en ? "Accounts" : "Contas"
        default: en ? "Net worth" : "Patrimônio"
        }
    }
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Tab.allCases, id: \.self) { tab in
                let on = tab == selection
                Button { selection = tab } label: {
                    Text(title(tab)).font(.system(size: 13, weight: on ? .medium : .regular)).foregroundStyle(on ? CompanionStyle.ink : CompanionStyle.muted)
                        .padding(.horizontal, 14).frame(height: 30)
                        .background(CompanionStyle.edge.opacity(on ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3).background(CompanionStyle.edge.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct FinanceRow<Trailing: View>: View {
    let lead: String
    let title: String
    let detail: String
    let value: String
    var tint: Color = CompanionStyle.ink
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 12) {
            if !lead.isEmpty { Text(verbatim: lead).foregroundStyle(CompanionStyle.muted).frame(width: 82, alignment: .leading) }
            // Sem espaço para os dois, fica o nome inteiro e o detalhe vai para a dica.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { Text(verbatim: title); if !detail.isEmpty { Text(verbatim: detail).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) } }.fixedSize()
                Text(verbatim: title).lineLimit(1)
            }.help(detail)
            Spacer(minLength: 6)
            Text(verbatim: value).monospacedDigit().foregroundStyle(tint).fixedSize()
            trailing
        }
        .font(.system(size: 13)).padding(.vertical, 9).contentShape(Rectangle())
        .overlay(alignment: .bottom) { Rectangle().fill(CompanionStyle.edge.opacity(0.08)).frame(height: 0.5) }
    }
}

private extension FinanceRow where Trailing == EmptyView {
    init(lead: String = "", title: String, detail: String = "", value: String, tint: Color = CompanionStyle.ink) {
        self.init(lead: lead, title: title, detail: detail, value: value, tint: tint) { EmptyView() }
    }
}

/// A total split in greys, with names under it.
private struct SplitBar: View {
    let parts: [(name: String, value: Decimal)]
    var body: some View {
        let shown = parts.filter { $0.value > 0 }, total = shown.reduce(0.0) { $0 + Money.double($1.value) }
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { area in
                HStack(spacing: 3) {
                    ForEach(shown.indices, id: \.self) { index in
                        RoundedRectangle(cornerRadius: 3).fill(shade(index))
                            .frame(width: max(4, (area.size.width - 3 * Double(shown.count - 1)) * Money.double(shown[index].value) / max(total, 1)))
                    }
                }
            }
            .frame(height: 6).accessibilityHidden(true)
            HStack(spacing: 20) {
                ForEach(shown.indices, id: \.self) { index in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2).fill(shade(index)).frame(width: 8, height: 8)
                        Text(verbatim: shown[index].name).foregroundStyle(CompanionStyle.muted)
                        Text(verbatim: Money.text(shown[index].value)).monospacedDigit()
                    }
                }
            }
            .font(.system(size: 12)).lineLimit(1)
        }
    }
    private func shade(_ index: Int) -> Color { CompanionStyle.edge.opacity([1, 0.62, 0.38, 0.24][min(index, 3)]) }
}

private struct SpendRing: View {
    let items: [CategorySpend]
    let caption: String
    var width: CGFloat = 170
    var body: some View {
        let total = items.reduce(Decimal(0)) { $0 + $1.spent }
        Chart(items.filter { $0.spent > 0 }) { item in
            SectorMark(angle: .value("R$", Money.double(item.spent)), innerRadius: .ratio(0.87), angularInset: 2).cornerRadius(5).foregroundStyle(item.category.tint)
        }
        .chartLegend(.hidden).frame(width: width, height: width)
        .overlay {
            VStack(spacing: 3) {
                Text(verbatim: Money.text(total)).font(.system(size: width / 6.6, weight: .light)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                Text(verbatim: caption).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
            }
            .padding(.horizontal, 24)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: "\(Money.text(total)) \(caption)"))
    }
}

private struct Headline: View {
    let text: String
    var trailing = ""
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(verbatim: text).font(.system(size: 15, weight: .medium)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Text(verbatim: trailing).font(.system(size: 13)).monospacedDigit().foregroundStyle(CompanionStyle.muted)
        }
    }
}

// MARK: - Resumo

private struct SummaryTab<Tab: Hashable>: View {
    @ObservedObject var finance: FinanceViewModel
    let summary: FinanceSummary
    let en: Bool
    @Binding var sheet: FinanceSheet?
    @Binding var tab: Tab
    let cancel: (RepeatedCharge) -> Void
    @AppStorage("finance.hidesValues") private var hides = false

    private func money(_ value: Decimal) -> String { hides ? "R$ •••" : Money.text(value) }

    @Environment(\.pageHeight) private var pageHeight

    /// O valor livre manda; ao lado, o caminho dele até o salário. O resto fica em cinza.
    var body: some View {
        HStack(alignment: .bottom, spacing: 32) {
            hero.layoutPriority(1)
            if summary.free != nil, !hides, summary.projection.count > 1 { path.frame(maxWidth: .infinity) } else { Spacer(minLength: 0) }
        }
        if summary.checking.count > 1, !hides { SplitBar(parts: summary.checking.map { ($0.name, $0.balance) }) }
        if let charge = summary.repeatedCharges.first(where: \.canBeForgotten) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: en ? "\(charge.title) keeps charging you" : "\(charge.title) se repete todo mês").font(.system(size: 13))
                    Text(verbatim: en ? "\(money(charge.amount)) a month, \(charge.months) months in a row. Do you still use it?" : "\(money(charge.amount)) por mês, há \(charge.months) meses. Você ainda usa?")
                        .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                }
                Spacer()
                Button(en ? "Keep" : "Uso, manter") { finance.change { $0.keptCharges.insert(charge.key) } }.buttonStyle(IslandActionStyle())
                Button(en ? "I want to cancel" : "Quero cancelar") { cancel(charge) }.buttonStyle(IslandActionStyle(primary: true))
            }
            .padding(.horizontal, 20).padding(.vertical, 12).dashCard(radius: 18)
        }
        PageRow(height: min(330, PageGrid.body(pageHeight) - 440)) { spending; upcoming }
    }

    /// O saldo desce a cada conta marcada; o ponto aceso é o que sobra no dia do salário.
    private var path: some View {
        let points = summary.projection
        return VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(points) { AreaMark(x: .value("d", $0.date), y: .value("R$", Money.double($0.balance))).interpolationMethod(.stepEnd).foregroundStyle(CompanionStyle.edge.opacity(0.07)) }
                ForEach(points) { LineMark(x: .value("d", $0.date), y: .value("R$", Money.double($0.balance))).interpolationMethod(.stepEnd).foregroundStyle(CompanionStyle.edge.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1.5)) }
                if let last = points.last { PointMark(x: .value("d", last.date), y: .value("R$", Money.double(last.balance))).foregroundStyle(CompanionStyle.accent).symbolSize(70) }
            }
            .chartYScale(domain: .automatic(includesZero: true)).chartYAxis(.hidden).chartXAxis(.hidden).padding(.trailing, 6).frame(height: 84)
            .accessibilityLabel(en ? "Expected balance until payday" : "Saldo previsto até o salário")
            HStack {
                Text(verbatim: (en ? "today " : "hoje ") + money(summary.inAccount)); Spacer(minLength: 8)
                Text(verbatim: "-" + money(summary.committed) + (en ? " already booked" : " já marcados"))
            }.font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted).lineLimit(1)
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if let free = summary.free, let payday = summary.nextPayday {
                    Button { sheet = .salary } label: {
                        Text(verbatim: en ? "\(free < 0 ? "Short" : "Free") until payday, \(FinanceDay.text(payday, en))" : "\(free < 0 ? "Falta" : "Livre") até o salário de \(FinanceDay.text(payday, en))")
                    }.buttonStyle(.plain).help(en ? "Change payday" : "Mudar o salário")
                } else { Text(verbatim: summary.checking.isEmpty ? (en ? "Add an account with a balance" : "Falta uma conta com saldo") : (en ? "In your accounts" : "Em conta")) }
                Button { hides.toggle() } label: { Image(systemName: hides ? "eye.slash" : "eye") }.buttonStyle(.plain)
                    .accessibilityLabel(hides ? (en ? "Show values" : "Mostrar valores") : (en ? "Hide values" : "Ocultar valores"))
            }
            .font(.system(size: 14)).foregroundStyle(CompanionStyle.muted)
            if let free = summary.free {
                Text(verbatim: money(abs(free))).font(.system(size: 76, weight: .thin)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(free < 0 ? CompanionStyle.negative : CompanionStyle.ink)
                Text(verbatim: summary.freePerDay.map { en ? "Estimate. About \(money($0)) a day, bills already set aside." : "Estimativa. Dá cerca de \(money($0)) por dia, já com as contas separadas." }
                     ?? (en ? "What is due is more than what you have." : "O que vence passa do que você tem em conta.")).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
            } else if !summary.checking.isEmpty {
                Text(verbatim: money(summary.inAccount)).font(.system(size: 76, weight: .thin)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                Button(en ? "Tell Elinor when you get paid" : "Dizer quando cai o salário") { sheet = .salary }.buttonStyle(.plain).foregroundStyle(CompanionStyle.accent).font(.system(size: 13, weight: .medium))
            } else {
                Button(en ? "Add account" : "Adicionar conta") { sheet = .account(MoneyAccount(name: "", updatedAt: .now)) }.buttonStyle(FinanceButton(primary: true)).padding(.top, 8)
            }
        }
    }

    private var spending: some View {
        let items = summary.spending(inMonthOf: summary.now).filter { $0.spent > 0 }, total = summary.spentThisMonth, top = max(1, Money.double(items.first?.spent ?? 1))
        return PageCard(title: en ? "Spent in \(FinanceDay.month(summary.now, en, wide: true))" : "Gastos de \(FinanceDay.month(summary.now, en, wide: true))", spacing: 12) { Text(verbatim: total == 0 ? "" : money(total)).monospacedDigit() } content: {
            if total == 0 {
                Text(en ? "Nothing recorded this month." : "Nenhum gasto registrado neste mês.").foregroundStyle(CompanionStyle.muted)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(items.prefix(6).enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: 12) {
                            Text(verbatim: item.category.title(en)).foregroundStyle(index == 0 ? CompanionStyle.ink : CompanionStyle.muted).lineLimit(1).frame(width: 92, alignment: .leading)
                            GeometryReader { area in
                                RoundedRectangle(cornerRadius: 3).fill(CompanionStyle.edge.opacity(index == 0 ? 0.92 : 0.26)).frame(width: max(4, area.size.width * Money.double(item.spent) / top)).frame(maxHeight: .infinity)
                            }.frame(height: 8).opacity(hides ? 0 : 1)
                            Text(verbatim: money(item.spent)).monospacedDigit().frame(width: 72, alignment: .trailing)
                        }.frame(minHeight: 24, maxHeight: .infinity)
                    }
                }.frame(maxHeight: .infinity)
                if let budget = summary.monthlyBudget {
                    let left = budget - summary.spentInPlan(inMonthOf: .now)
                    Text(verbatim: left < 0 ? (en ? "\(money(-left)) over your plan of \(money(budget))." : "Passou \(money(-left)) do plano de \(money(budget)).")
                                            : (en ? "\(money(left)) left in your plan of \(money(budget))." : "Ainda cabem \(money(left)) no plano de \(money(budget)).")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                }
            }
        }
    }

    private var upcoming: some View {
        PageCard(title: en ? "Coming up" : "Próximos compromissos", spacing: 6) {
            if summary.upcoming.isEmpty {
                Text(verbatim: en ? "Nothing due until \(FinanceDay.text(summary.horizon, en))." : "Nada a pagar até \(FinanceDay.text(summary.horizon, en)).").foregroundStyle(CompanionStyle.muted)
                Button(en ? "Add a bill" : "Nova conta a pagar") { sheet = .commitment(Commitment(title: "", amount: 0, firstDue: .now)) }.buttonStyle(IslandActionStyle()).padding(.top, 6)
            }
            ForEach(summary.upcoming.prefix(5)) { FinanceRow(lead: FinanceDay.text($0.date, en), title: $0.title, detail: $0.detail, value: money($0.amount)) }
        }
    }
}

// MARK: - Gastos

private struct SpendingTab: View {
    @ObservedObject var finance: FinanceViewModel
    let summary: FinanceSummary
    let en: Bool
    @Binding var sheet: FinanceSheet?
    let importFile: () -> Void
    @State private var month = Date.now

    var body: some View {
        if finance.book.transactions.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Headline(text: en ? "No transactions yet" : "Nenhum lançamento ainda")
                Text(en ? "Import a statement to see where your money goes." : "Importe um extrato para ver para onde vai o seu dinheiro.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                Button(en ? "Import statement" : "Importar extrato", action: importFile).buttonStyle(FinanceButton(primary: true))
            }
            .financeCard()
        } else {
            HStack(alignment: .top, spacing: 14) {
                categories
                VStack(spacing: 14) { weeks; if !summary.uncategorized.isEmpty { unsorted } }
            }
        }
    }

    private var categories: some View {
        let items = summary.spending(inMonthOf: month), current = Calendar.current.isDate(month, equalTo: .now, toGranularity: .month)
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                step(-1, "chevron.left", en ? "Previous month" : "Mês anterior")
                Text(verbatim: FinanceDay.month(month, en, wide: true).capitalized + " " + month.formatted(.dateTime.year())).font(.system(size: 15, weight: .medium))
                step(1, "chevron.right", en ? "Next month" : "Próximo mês").disabled(current).opacity(current ? 0.3 : 1)
            }
            HStack(spacing: 24) {
                SpendRing(items: items, caption: en ? "spent" : "gastos", width: 200)
                if let budget = summary.monthlyBudget {
                    let left = budget - summary.spentInPlan(inMonthOf: month)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: left < 0 ? (en ? "Over the plan" : "Passou do plano") : (en ? "Left in the plan" : "Ainda cabem no plano")).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                        Text(verbatim: Money.text(abs(left))).font(.system(size: 34, weight: .thin)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(left < 0 ? CompanionStyle.negative : CompanionStyle.ink)
                        Text(verbatim: (en ? "of " : "de ") + Money.text(budget)).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                    }
                } else {
                    Text(en ? "Click a category to set a monthly limit." : "Clique numa categoria para dar um limite por mês.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).frame(maxWidth: 150, alignment: .leading)
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 22), GridItem(.flexible())], alignment: .leading, spacing: 16) {
                ForEach(items) { item in Button { sheet = .category(item.category, month) } label: { category(item) }.buttonStyle(.plain) }
            }
        }
        .financeCard()
    }

    private func step(_ value: Int, _ symbol: String, _ label: String) -> some View {
        Button { month = Calendar.current.date(byAdding: .month, value: value, to: month) ?? month } label: { Image(systemName: symbol).frame(width: 26, height: 26).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(CompanionStyle.muted).accessibilityLabel(label)
    }

    private func category(_ item: CategorySpend) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2.5).fill(item.category.tint).frame(width: 9, height: 9)
                Text(verbatim: item.category.title(en)).lineLimit(1)
                Spacer(minLength: 4)
                Text(verbatim: Money.text(item.spent)).monospacedDigit()
            }
            .font(.system(size: 13))
            if let budget = item.budget, let left = item.left {
                GeometryReader { area in
                    RoundedRectangle(cornerRadius: 2).fill(CompanionStyle.edge.opacity(0.12))
                        .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(item.category.tint).frame(width: area.size.width * min(1, Money.double(item.spent) / max(Money.double(budget), 1))) }
                }
                .frame(height: 4)
                Text(verbatim: left < 0 ? (en ? "\(Money.text(-left)) over \(Money.text(budget))" : "passou \(Money.text(-left)) de \(Money.text(budget))")
                                        : (en ? "\(Money.text(left)) left of \(Money.text(budget))" : "restam \(Money.text(left)) de \(Money.text(budget))"))
                    .font(.system(size: 11)).foregroundStyle(left < 0 ? CompanionStyle.negative : CompanionStyle.muted)
            }
        }
        .contentShape(Rectangle())
    }

    private var weeks: some View {
        let days = summary.fiveWeeks, top = max(1, days.map { Money.double($0.spent) }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 10) {
            Headline(text: en ? "Last five weeks" : "Últimas cinco semanas", trailing: en ? "less to more" : "menos a mais")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 5) {
                ForEach(en ? ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"] : ["seg", "ter", "qua", "qui", "sex", "sáb", "dom"], id: \.self) { Text($0).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted) }
                ForEach(days) { day in
                    let level = day.spent == 0 ? 0 : 0.22 + 0.78 * (Money.double(day.spent) / top).squareRoot(), today = Calendar.current.isDateInToday(day.date)
                    Button { sheet = .day(day.date) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: day.date.formatted(.dateTime.day())).font(.system(size: 10))
                            Text(verbatim: day.isFuture ? " " : NSDecimalNumber(decimal: day.spent).intValue.formatted(.number.locale(Locale(identifier: "pt_BR")))).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .monospacedDigit().foregroundStyle(day.isFuture ? CompanionStyle.muted.opacity(0.5) : level > 0.6 ? Color.black : CompanionStyle.ink)
                        .padding(7).frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                        .background(level == 0 ? CompanionStyle.edge.opacity(day.isFuture ? 0.02 : 0.06) : Color(red: 0.949, green: 0.651, blue: 0.231).opacity(level), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay { if today { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(CompanionStyle.ink) } }
                    }
                    .buttonStyle(.plain).disabled(day.isFuture).accessibilityLabel(Text(verbatim: "\(FinanceDay.text(day.date, en)): \(Money.text(day.spent))"))
                }
            }
        }
        .financeCard()
    }

    private var unsorted: some View {
        VStack(alignment: .leading, spacing: 4) {
            Headline(text: en ? "No category yet" : "Sem categoria", trailing: "\(summary.uncategorized.count)")
            ForEach(summary.uncategorized.prefix(4)) { item in
                FinanceRow(lead: FinanceDay.text(item.date, en), title: item.title, detail: "", value: Money.text(-item.amount)) { CategoryMenu(item: item, finance: finance, en: en) }
            }
            Text(en ? "Your choice also applies to the next ones from the same place." : "A escolha vale também para as próximas do mesmo lugar.").font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).padding(.top, 4)
        }
        .financeCard()
    }
}

private struct CategoryMenu: View {
    let item: MoneyTransaction
    @ObservedObject var finance: FinanceViewModel
    let en: Bool
    var body: some View {
        Menu(item.category == .other ? (en ? "Choose" : "Escolher") : item.category.title(en)) {
            ForEach(MoneyCategory.allCases) { choice in Button(choice.title(en)) { finance.change { $0.setCategory(choice, for: item.title) } } }
        }
        .menuStyle(.borderlessButton).fixedSize().font(.system(size: 12)).tint(CompanionStyle.accent)
    }
}

// MARK: - Compromissos

private struct CommitmentsTab: View {
    @ObservedObject var finance: FinanceViewModel
    let summary: FinanceSummary
    let en: Bool
    @Binding var sheet: FinanceSheet?

    var body: some View {
        let points = summary.projection
        if points.count > 1, !summary.upcoming.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Headline(text: en ? "Expected balance" : "Saldo previsto até o salário", trailing: en ? "Only what is already booked" : "Só com o que já está marcado, sem novas compras")
                Chart(points) { point in
                    AreaMark(x: .value("d", point.date), y: .value("R$", Money.double(point.balance))).interpolationMethod(.stepEnd).foregroundStyle(CompanionStyle.agent(.elinor).opacity(0.18))
                    LineMark(x: .value("d", point.date), y: .value("R$", Money.double(point.balance))).interpolationMethod(.stepEnd).foregroundStyle(CompanionStyle.agent(.elinor)).lineStyle(StrokeStyle(lineWidth: 2))
                }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 6)) { AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(Locale(identifier: en ? "en_US" : "pt_BR"))) } }
                .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisGridLine().foregroundStyle(CompanionStyle.edge.opacity(0.08)); AxisValueLabel() } }
                .frame(height: 150)
            }
            .financeCard()
        }
        HStack(alignment: .top, spacing: 14) {
            bills
            if !summary.installments.isEmpty { installments }
            if !summary.allRepeatedCharges.isEmpty { subscriptions }
        }
    }

    private var bills: some View {
        VStack(alignment: .leading, spacing: 6) {
            Headline(text: (en ? "Until " : "Até ") + FinanceDay.text(summary.horizon, en), trailing: summary.upcoming.isEmpty ? "" : Money.text(summary.committed))
            if summary.upcoming.isEmpty { Text(en ? "Nothing due until then." : "Nada a pagar até lá.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted) }
            ForEach(summary.upcoming) { item in
                if case .commitment(let id) = item.source {
                    FinanceRow(lead: FinanceDay.text(item.date, en), title: item.title, detail: item.detail, value: Money.text(item.amount, cents: true)) {
                        Button { pay(id, item.date) } label: { Image(systemName: "circle").font(.system(size: 15)) }.buttonStyle(.plain).foregroundStyle(CompanionStyle.muted)
                            .help(en ? "Mark as paid" : "Marcar como paga").accessibilityLabel(Text(verbatim: (en ? "Mark as paid: " : "Marcar como paga: ") + item.title))
                    }
                    .onTapGesture { if let found = finance.book.commitments.first(where: { $0.id == id }) { sheet = .commitment(found) } }
                } else {
                    FinanceRow(lead: FinanceDay.text(item.date, en), title: item.title, detail: item.detail, value: Money.text(item.amount, cents: true))
                }
            }
            HStack(spacing: 8) {
                Button { sheet = .commitment(Commitment(title: "", amount: 0, firstDue: .now)) } label: { Text(en ? "Add a bill" : "Nova conta").lineLimit(1).fixedSize() }.buttonStyle(FinanceButton())
                Spacer(minLength: 0)
                Button { sheet = .salary } label: {
                    Text(verbatim: finance.book.salary.map { (en ? "Salary " : "Salário ") + "+\(Money.text($0.amount))" } ?? (en ? "Add salary" : "Informar salário")).lineLimit(1).fixedSize()
                }.buttonStyle(FinanceButton(primary: finance.book.salary == nil))
            }
            .padding(.top, 10)
        }
        .financeCard()
    }

    private var installments: some View {
        VStack(alignment: .leading, spacing: 14) {
            Headline(text: en ? "Installments" : "Parcelas")
            ForEach(summary.installments.prefix(5)) { item in
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: item.title).font(.system(size: 13)).lineLimit(1)
                            Text(verbatim: en ? "\(item.current) of \(item.total)" : "\(item.current) de \(item.total)").font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
                        }
                        Spacer()
                        Text(verbatim: Money.text(item.amount) + (en ? "/mo" : "/mês")).font(.system(size: 13)).monospacedDigit()
                    }
                    HStack(spacing: 2) { ForEach(0..<item.total, id: \.self) { RoundedRectangle(cornerRadius: 2).fill(CompanionStyle.edge.opacity($0 < item.current ? 0.95 : 0.18)).frame(height: 4) } }.accessibilityHidden(true)
                }
            }
        }
        .financeCard()
    }

    private var subscriptions: some View {
        let items = summary.allRepeatedCharges
        return VStack(alignment: .leading, spacing: 6) {
            Headline(text: en ? "Repeats every month" : "Repete todo mês", trailing: Money.text(items.reduce(0) { $0 + $1.amount }))
            ForEach(items.prefix(6)) { FinanceRow(title: $0.title, detail: en ? "\($0.months) months" : "\($0.months) meses", value: Money.text($0.amount)) }
        }
        .financeCard()
    }

    private func pay(_ id: UUID, _ date: Date) {
        finance.change { book in
            guard let index = book.commitments.firstIndex(where: { $0.id == id }) else { return }
            book.commitments[index].paid.insert(FinanceSummary.dayKey(date, .current))
        }
    }
}

// MARK: - Contas

private struct AccountsTab: View {
    @ObservedObject var finance: FinanceViewModel
    let en: Bool
    @Binding var sheet: FinanceSheet?
    let importFile: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Headline(text: en ? "Accounts and cards" : "Contas e cartões")
            if finance.book.accounts.isEmpty { Text(en ? "No account yet." : "Nenhuma conta ainda.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted) }
            ForEach(finance.book.accounts) { item in
                Button { sheet = .account(item) } label: {
                    FinanceRow(lead: "", title: item.name, detail: detail(item), value: item.kind == .card ? "" : Money.text(item.balance, cents: true)) { Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(CompanionStyle.muted) }
                }.buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                Button(en ? "Import statement" : "Importar extrato", action: importFile).buttonStyle(FinanceButton(primary: true))
                Button(en ? "Add by hand" : "Cadastrar à mão") { sheet = .account(MoneyAccount(name: "", updatedAt: .now)) }.buttonStyle(FinanceButton())
            }.padding(.vertical, 10)
            Text(en ? "Takes OFX and CSV files exported by your bank; you can also drop the file on this page. Importing the same statement again adds nothing twice. With iCloud on, what you add here also shows on the iPhone."
                    : "Aceita OFX e CSV exportados pelo banco; também dá para soltar o arquivo nesta página. Importar o mesmo extrato de novo não duplica nada. Com o iCloud ligado, o que você cadastra aqui aparece também no iPhone.")
                .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
        }
        .financeCard()
    }

    private func detail(_ item: MoneyAccount) -> String {
        if item.kind == .card { return item.dueDay.map { en ? "Card, due on day \($0)" : "Cartão, vence dia \($0)" } ?? (en ? "Card, due day missing" : "Cartão, falta o vencimento") }
        return (en ? "\(item.kind.englishTitle), balance from " : "\(item.kind.title), saldo de ") + FinanceDay.text(item.updatedAt, en)
    }
}

// MARK: - Patrimônio

private struct WorthTab<Tab: Hashable>: View {
    @ObservedObject var finance: FinanceViewModel
    let summary: FinanceSummary
    let en: Bool
    @Binding var sheet: FinanceSheet?
    @Binding var tab: Tab

    var body: some View {
        let history = Array(summary.netWorthHistory.suffix(12)), flows = summary.monthFlows()
        HStack(alignment: .bottom, spacing: 30) {
            VStack(alignment: .leading, spacing: 4) {
                Text(en ? "Net worth" : "Patrimônio").font(.system(size: 14)).foregroundStyle(CompanionStyle.muted)
                Text(verbatim: Money.text(finance.book.netWorth)).font(.system(size: 64, weight: .thin)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                Text(en ? "Accounts, savings and investments you added. Open card bills are not deducted." : "Contas, reserva e investimentos que você cadastrou. Sem descontar as faturas abertas.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            }
            Spacer(minLength: 0)
            if history.count > 1 {
                Chart(history) { point in
                    LineMark(x: .value("m", point.month, unit: .month), y: .value("R$", Money.double(point.value))).foregroundStyle(CompanionStyle.agent(.elinor)).lineStyle(StrokeStyle(lineWidth: 2))
                    PointMark(x: .value("m", point.month, unit: .month), y: .value("R$", Money.double(point.value))).foregroundStyle(CompanionStyle.agent(.elinor)).symbolSize(26)
                }
                .chartYScale(domain: .automatic(includesZero: false)).chartYAxis(.hidden)
                .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).locale(Locale(identifier: en ? "en_US" : "pt_BR")), centered: true) } }
                .frame(maxWidth: 380).frame(height: 110)
            }
        }
        let parts = [MoneyAccount.Kind.investment, .savings, .checking].map { kind in
            (name: en ? kind.englishTitle : kind.title, value: finance.book.accounts.filter { $0.kind == kind }.reduce(Decimal(0)) { $0 + $1.balance })
        }
        if parts.filter({ $0.value > 0 }).count > 1 { SplitBar(parts: parts) }
        if history.count == 1 { Text(en ? "The line by month starts when next month arrives." : "A linha por mês começa quando virar o mês.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                Headline(text: en ? "In and out" : "Entrou e saiu")
                if flows.isEmpty { Text(en ? "Import a statement to see this." : "Importe um extrato para ver aqui.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted) } else {
                    let names = en ? ["in", "out"] : ["entrou", "saiu"]
                    Chart(flows) { flow in
                        BarMark(x: .value("m", FinanceDay.month(flow.month, en)), y: .value("R$", Money.double(flow.income)), width: 14).foregroundStyle(by: .value("t", names[0])).position(by: .value("t", names[0])).cornerRadius(3)
                        BarMark(x: .value("m", FinanceDay.month(flow.month, en)), y: .value("R$", Money.double(flow.spent)), width: 14).foregroundStyle(by: .value("t", names[1])).position(by: .value("t", names[1])).cornerRadius(3)
                    }
                    .chartForegroundStyleScale([names[0]: CompanionStyle.edge.opacity(0.95), names[1]: CompanionStyle.edge.opacity(0.4)])
                    .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisGridLine().foregroundStyle(CompanionStyle.edge.opacity(0.08)); AxisValueLabel() } }
                    .chartXAxis { AxisMarks { _ in AxisValueLabel() } }
                    .chartLegend(position: .top, alignment: .leading, spacing: 14).frame(height: 200)
                }
            }
            .financeCard()
            VStack(alignment: .leading, spacing: 14) {
                Headline(text: en ? "Goals" : "Metas")
                ForEach(finance.book.goals ?? []) { goal in
                    Button { sheet = .goal(goal) } label: {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack { Text(verbatim: goal.name).font(.system(size: 13)); Spacer(); Text(verbatim: "\(Int(goal.progress * 100))%").font(.system(size: 13)).monospacedDigit() }
                            GeometryReader { area in
                                RoundedRectangle(cornerRadius: 2).fill(CompanionStyle.edge.opacity(0.14)).overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(CompanionStyle.edge.opacity(0.95)).frame(width: area.size.width * goal.progress) }
                            }.frame(height: 5)
                            Text(verbatim: "\(Money.text(goal.saved)) \(en ? "of" : "de") \(Money.text(goal.target))").font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                if (finance.book.goals ?? []).isEmpty { Text(en ? "Savings, a trip, a laptop: you say how much and update what you've set aside." : "Reserva, viagem, notebook: você diz quanto quer e atualiza o que já guardou.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true) }
                Button(en ? "New goal" : "Nova meta") { sheet = .goal(MoneyGoal(name: "", target: 0)) }.buttonStyle(FinanceButton())
            }
            .financeCard()
        }
    }
}
