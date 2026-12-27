import Charts
import SwiftUI
import UniformTypeIdentifiers

/// Quanto das categorias com limite já foi. Comparar o limite com o gasto todo daria um estouro que não existe.
@MainActor private func plan(_ summary: FinanceSummary, _ month: Date, _ money: (Decimal) -> String) -> String? {
    guard let budget = summary.monthlyBudget else { return nil }
    let spent = money(summary.spentInPlan(inMonthOf: month)), total = money(budget)
    return tr("Nas categorias com limite: \(spent) de \(total)", "In categories with a limit: \(spent) of \(total)")
}

extension MoneyCategory {
    /// Ordem fixa, validada para daltonismo no fundo escuro. O resto é cinza.
    var tint: Color {
        switch self {
        case .home: Color(hex: 0x338CED)
        case .groceries: Color(hex: 0xE76624)
        case .restaurants: Color(hex: 0x9887EF)
        case .health: Color(hex: 0xD28E05)
        case .transport: Color(hex: 0xE24D8B)
        default: Color(hex: 0x8E8E96)
        }
    }
}

/// Elinor: quanto dá para gastar, a partir do que a pessoa importou ou cadastrou.
struct ElinorView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @AppStorage("ocultaValores") private var hides = false
    @State private var editsSalary = false

    private func money(_ value: Decimal) -> String { hides ? "R$ •••" : Money.shown(value) }

    var body: some View {
        let summary = FinanceSummary(book: app.finance, english: AppLanguage.english)
        ScreenScroll {
            HStack {
                AgentAvatar(agent: .elinor, size: 44)
                Text("Elinor").font(Typography.agentName).accessibilityAddTraits(.isHeader)
                Spacer()
                if !app.finance.isEmpty {
                    Button { hides.toggle() } label: { Image(systemName: hides ? "eye.slash" : "eye").frame(width: 40, height: 40) }
                        .foregroundStyle(Palette.muted).accessibilityLabel(hides ? tr("Mostrar valores", "Show amounts") : tr("Ocultar valores", "Hide amounts"))
                }
            }
            if app.finance.isEmpty {
                EmptyCard(title: tr("Comece pelo extrato", "Start with a statement"), text: tr("No app do banco, exporte o extrato em OFX ou CSV e abra aqui. A Elinor soma, separa por categoria e mostra quanto dá para gastar. O arquivo não sai deste iPhone.", "In your bank's app, export the statement as OFX or CSV and open it here. Elinor adds it up, sorts it by category and shows how much you can spend. The file never leaves this iPhone."), action: tr("Adicionar conta", "Add account")) { router.push(.accounts) }
                Button(tr("Cadastrar só as contas a pagar", "Add only the bills")) { router.push(.commitments) }.buttonStyle(.chompLargeNeutral)
            } else {
                hero(summary)
                let charges = summary.repeatedCharges.filter(\.canBeForgotten)
                if let charge = charges.first { repeated(charge, others: charges.count - 1) }
                spending(summary)
                upcoming(summary)
                Button { router.push(.accounts) } label: { ValueRow(title: tr("Contas e cartões", "Accounts and cards"), detail: app.finance.accounts.map(\.name).joined(separator: ", "), opens: true).card() }.buttonStyle(.hapticPlain)
            }
            AskBar(agent: .elinor)
            Text(tr("A Elinor só lê. Não faz Pix, não paga e não pede senha de banco. Conexão direta com o banco: em breve.", "Elinor only reads. She doesn't transfer, pay or ask for bank passwords. Direct bank connection: coming soon.")).font(.footnote).foregroundStyle(Palette.muted)
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $editsSalary) { SalarySheet() }
    }

    @ViewBuilder
    private func hero(_ summary: FinanceSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let free = summary.free, let payday = summary.nextPayday {
                Button { editsSalary = true } label: { Text(tr("\(free < 0 ? "Falta" : "Livre") até o salário de \(Clock.day(payday))", "\(free < 0 ? "Short" : "Free") until payday, \(Clock.day(payday))")).foregroundStyle(Palette.muted) }.buttonStyle(.hapticPlain).accessibilityHint(tr("Muda o salário", "Changes your salary"))
                Text(money(abs(free))).font(Typography.hero).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(free < 0 ? Palette.destructive : Palette.ink)
                if let day = summary.freePerDay { Text("\(Text(tr("Estimativa, cerca de ", "Estimate, about ")))\(Text(tr("\(money(day)) por dia", "\(money(day)) a day")).foregroundStyle(Palette.ink))").foregroundStyle(Palette.muted) }
                else if free < 0 { Text(tr("O que vence passa do que você tem em conta.", "What is due is more than you have in your account.")).foregroundStyle(Palette.muted) }
            } else {
                Text(summary.checking.isEmpty ? tr("Falta uma conta com saldo", "Add an account with a balance") : tr("Em conta", "In account")).foregroundStyle(Palette.muted)
                if !summary.checking.isEmpty { Text(money(summary.inAccount)).font(Typography.hero).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5) }
                if app.finance.salary == nil { Button(tr("Dizer quando cai o salário", "Say when you get paid")) { editsSalary = true }.foregroundStyle(Palette.accent) }
            }
        }
        .font(.callout)
        if summary.checking.count > 1, summary.inAccount > 0, !hides { AccountBar(accounts: summary.checking) }
    }

    private func repeated(_ charge: RepeatedCharge, others: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("\(charge.title) se repete", "\(charge.title) repeats")).font(.headline.weight(.medium))
            Text(tr("\(money(charge.amount)) por mês, há \(charge.months) meses. Você ainda usa?", "\(money(charge.amount)) a month, for \(charge.months) months. Do you still use it?") + (others > 0 ? tr(" Achei mais \(others).", " I found \(others) more.") : "")).font(.subheadline).foregroundStyle(Palette.muted)
            HStack(spacing: 8) {
                Button(tr("Uso, manter", "I use it, keep")) { withAnimation { _ = app.finance.keptCharges.insert(charge.key) } }.buttonStyle(.chompSecondary)
                Button(tr("Quero cancelar", "I want to cancel")) {
                    app.archive.journal.append(JournalEntry(kind: .task, text: tr("Cancelar \(charge.title) (\(Money.shown(charge.amount)) por mês)", "Cancel \(charge.title) (\(Money.shown(charge.amount)) a month)"), day: .now))
                    app.finance.keptCharges.insert(charge.key)
                    Haptics.success()
                    router.push(.agent(.gantt))
                }
                .buttonStyle(.chompPrimary)
            }
        }
        .card()
    }

    private func spending(_ summary: FinanceSummary) -> some View {
        let items = summary.spending(inMonthOf: .now)
        return Button { router.push(.spending) } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(tr("Gastos do mês", "This month's spending")).font(.headline.weight(.medium))
                    Spacer()
                    Text(money(summary.spentThisMonth)).font(.subheadline).monospacedDigit()
                }
                SegmentBar(items: items, total: summary.spentThisMonth)
                if let plan = plan(summary, .now, money) { Text(plan).font(.footnote).monospacedDigit().foregroundStyle(Palette.muted) }
            }
            .card()
        }
        .buttonStyle(.hapticPlain)
    }

    private func upcoming(_ summary: FinanceSummary) -> some View {
        Button { router.push(.commitments) } label: {
            VStack(alignment: .leading, spacing: 4) {
                CardTitle(title: tr("Próximos", "Upcoming"), trailing: summary.upcoming.isEmpty ? nil : money(summary.committed))
                if summary.upcoming.isEmpty { Text(tr("Nada a pagar até \(Clock.day(summary.horizon)). Toque para cadastrar.", "Nothing due until \(Clock.day(summary.horizon)). Tap to add.")).font(.subheadline).foregroundStyle(Palette.muted) }
                ForEach(summary.upcoming.prefix(3)) { item in
                    ValueRow(title: item.title, detail: [Clock.day(item.date), item.detail].filter { !$0.isEmpty }.joined(separator: ", "), value: money(item.amount))
                }
            }
            .card()
        }
        .buttonStyle(.hapticPlain)
    }
}

/// Saldo dividido por conta, em tons de cinza.
private struct AccountBar: View {
    let accounts: [MoneyAccount]

    var body: some View {
        let shown = accounts.filter { $0.balance > 0 }, total = shown.reduce(0.0) { $0 + Money.double($1.balance) }
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { area in
                HStack(spacing: 3) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                        RoundedRectangle(cornerRadius: 4).fill(shade(index)).frame(width: max(4, (area.size.width - 3 * Double(shown.count - 1)) * Money.double(item.balance) / total))
                    }
                }
            }
            .frame(height: 7).accessibilityHidden(true)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 2).fill(shade(index)).frame(width: 9, height: 9)
                            Text(item.name).foregroundStyle(Palette.muted)
                            Text(Money.shown(item.balance)).monospacedDigit()
                        }
                        .font(.footnote)
                    }
                }
            }
        }
    }

    private func shade(_ index: Int) -> Color { Color.white.opacity([1, 0.62, 0.38, 0.24][min(index, 3)]) }
}

private struct SegmentBar: View {
    let items: [CategorySpend]
    let total: Decimal

    var body: some View {
        GeometryReader { area in
            HStack(spacing: 2) {
                ForEach(items.filter { $0.spent > 0 }) { item in
                    RoundedRectangle(cornerRadius: 3).fill(item.category.tint).frame(width: total > 0 ? max(3, (area.size.width - 2 * Double(items.count)) * Money.double(item.spent) / Money.double(total)) : 0)
                }
                RoundedRectangle(cornerRadius: 3).fill(Palette.track)
            }
        }
        .frame(height: 8).clipped().accessibilityHidden(true)
    }
}

// MARK: - Gastos

struct SpendingView: View {
    @Environment(AppModel.self) private var app
    @State private var month = Date.now
    @State private var selectedDay: Date?
    @State private var category: MoneyCategory?

    var body: some View {
        let summary = FinanceSummary(book: app.finance, english: AppLanguage.english), items = summary.spending(inMonthOf: month)
        let total = items.reduce(Decimal(0)) { $0 + $1.spent }
        ScreenScroll {
            HStack {
                step(-1, "chevron.left", tr("Mês anterior", "Previous month"))
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year().locale(AppLanguage.locale)).capitalizedFirst).font(.headline.weight(.medium))
                Spacer()
                step(1, "chevron.right", tr("Próximo mês", "Next month")).disabled(Calendar.current.isDate(month, equalTo: .now, toGranularity: .month))
            }
            if app.finance.transactions.isEmpty {
                EmptyCard(title: tr("Nenhum lançamento", "No transactions"), text: tr("Importe um extrato em Contas e cartões para ver seus gastos.", "Import a statement in Accounts and cards to see your spending."))
            } else {
                Chart(items.filter { $0.spent > 0 }) { item in
                    SectorMark(angle: .value("Gasto", Money.double(item.spent)), innerRadius: .ratio(0.86), angularInset: 2.5).cornerRadius(6).foregroundStyle(item.category.tint)
                }
                .chartLegend(.hidden).frame(height: 230)
                .overlay { VStack(spacing: 2) { Text(Money.shown(total)).font(.title.weight(.light)).monospacedDigit(); Text(tr("gastos", "spent")).font(.subheadline).foregroundStyle(Palette.muted) } }
                .accessibilityLabel(tr("Gasto do mês: \(Money.shown(total))", "Spent this month: \(Money.shown(total))"))
                if let plan = plan(summary, month, { Money.shown($0) }) { Text(plan).font(.subheadline).monospacedDigit().foregroundStyle(Palette.muted).frame(maxWidth: .infinity) }
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        Button { category = item.category } label: {
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 3).fill(item.category.tint).frame(width: 12, height: 12)
                                Text(item.category.shown)
                                Spacer()
                                if let left = item.left { Text(left < 0 ? tr("passou \(Money.shown(-left))", "over by \(Money.shown(-left))") : tr("restam \(Money.shown(left))", "\(Money.shown(left)) left")).font(.subheadline).foregroundStyle(left < 0 ? Palette.warning : Palette.muted) }
                                Text(Money.shown(item.spent)).monospacedDigit().frame(minWidth: 78, alignment: .trailing)
                            }
                            .font(.callout).padding(.vertical, 11).contentShape(Rectangle())
                        }
                        .buttonStyle(.hapticPlain).accessibilityHint(tr("Mostra os lançamentos e o limite", "Shows the transactions and the limit"))
                        if item.id != items.last?.id { Divider() }
                    }
                }
                weeks(summary)
            }
        }
        .navigationTitle(tr("Gastos", "Spending")).navigationBarTitleDisplayMode(.inline)
        .sheet(item: $category) { CategorySheet(category: $0, month: month) }
        .sheet(item: $selectedDay) { DaySheet(day: $0) }
    }

    private func step(_ value: Int, _ symbol: String, _ label: String) -> some View {
        Button { month = Calendar.current.date(byAdding: .month, value: value, to: month) ?? month } label: { Image(systemName: symbol).frame(width: 44, height: 36) }.foregroundStyle(Palette.muted).accessibilityLabel(label)
    }

    private func weeks(_ summary: FinanceSummary) -> some View {
        let days = summary.fiveWeeks, top = max(1, days.map { Money.double($0.spent) }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 10) {
            CardTitle(title: tr("Cinco semanas", "Five weeks"), trailing: tr("menos a mais", "less to more"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 5) {
                ForEach(AppLanguage.english ? ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"] : ["seg", "ter", "qua", "qui", "sex", "sáb", "dom"], id: \.self) { Text($0).font(.caption).foregroundStyle(Palette.muted) }
                ForEach(days) { day in
                    let level = day.spent == 0 ? 0 : 0.25 + 0.75 * (Money.double(day.spent) / top).squareRoot(), isToday = Calendar.current.isDateInToday(day.date)
                    Button { selectedDay = day.date } label: {
                        Text(day.date.formatted(.dateTime.day())).font(.footnote.weight(.medium)).monospacedDigit()
                            .foregroundStyle(day.isFuture ? Palette.muted.opacity(0.5) : level > 0.65 ? .black : Palette.ink)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(level == 0 ? Palette.inset.opacity(day.isFuture ? 0.4 : 1) : Color(hex: 0xF2A63B, opacity: level)))
                            .overlay { if isToday { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.ink) } }
                    }
                    .buttonStyle(.hapticPlain).disabled(day.isFuture)
                    .accessibilityLabel("\(Clock.day(day.date)): \(Money.shown(day.spent))")
                }
            }
            Text(tr("Toque num dia para ver as compras.", "Tap a day to see the purchases.")).font(.footnote).foregroundStyle(Palette.muted)
        }
        .card()
    }
}

extension Date: @retroactive Identifiable { public var id: TimeInterval { timeIntervalSinceReferenceDate } }

private struct DaySheet: View {
    let day: Date
    @Environment(AppModel.self) private var app

    var body: some View {
        let summary = FinanceSummary(book: app.finance, english: AppLanguage.english)
        TransactionList(title: Clock.day(day).capitalizedFirst, subtitle: Money.shown(summary.spent(on: day), cents: true), items: summary.transactions(on: day))
    }
}

private struct CategorySheet: View {
    let category: MoneyCategory
    let month: Date
    @Environment(AppModel.self) private var app
    @State private var limit = ""

    var body: some View {
        let items = app.finance.transactions.filter { $0.category == category && Calendar.current.isDate($0.date, equalTo: month, toGranularity: .month) }
        TransactionList(title: category.shown, subtitle: Money.shown(items.reduce(0) { $0 - $1.amount }, cents: true), items: items) {
            HStack {
                Text(tr("Limite por mês", "Monthly limit"))
                Spacer()
                TextField(tr("sem limite", "no limit"), text: $limit).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 130)
            }
            .card()
        }
        .onAppear { limit = app.finance.budgets[category].map { Money.editable($0) } ?? "" }
        .onDisappear {
            let value = Money.entered(limit)
            app.finance.budgets[category] = value.flatMap { $0 > 0 ? $0 : nil }
        }
    }
}

private struct TransactionList<Header: View>: View {
    let title: String
    let subtitle: String
    let items: [MoneyTransaction]
    @ViewBuilder var header: () -> Header
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    init(title: String, subtitle: String, items: [MoneyTransaction], @ViewBuilder header: @escaping () -> Header = { EmptyView() }) {
        self.title = title; self.subtitle = subtitle; self.items = items; self.header = header
    }

    var body: some View {
        NavigationStack {
            ScreenScroll {
                Text(subtitle).font(Typography.title).monospacedDigit()
                header()
                if items.isEmpty { Text(tr("Nenhum lançamento.", "No transactions.")).foregroundStyle(Palette.muted) }
                VStack(spacing: 2) {
                    ForEach(items) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title).font(.callout).lineLimit(2)
                                HStack(spacing: 6) {
                                    Text(Clock.day(item.date))
                                    Menu(item.category.shown) { ForEach(MoneyCategory.allCases) { choice in Button(choice.shown) { app.finance.setCategory(choice, for: item.title) } } }
                                }
                                .font(.footnote).foregroundStyle(Palette.muted)
                            }
                            Spacer()
                            Text(Money.shown(item.amount, cents: true)).font(.callout).monospacedDigit().foregroundStyle(item.amount > 0 ? Palette.accent : Palette.ink)
                        }
                        .padding(.vertical, 7)
                    }
                }
                if !items.isEmpty { Text(tr("Toque na categoria para corrigir. Vale para todos os lançamentos do mesmo lugar.", "Tap the category to fix it. It applies to every transaction from the same place.")).font(.footnote).foregroundStyle(Palette.muted) }
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Pronto", "Done")) { dismiss() } } }
        }
    }
}

// MARK: - Compromissos

struct CommitmentsView: View {
    @Environment(AppModel.self) private var app
    @State private var editing: Commitment?
    @State private var editsSalary = false

    var body: some View {
        let summary = FinanceSummary(book: app.finance, english: AppLanguage.english), points = summary.projection
        ScreenScroll {
            Text(tr("Até \(Clock.day(summary.horizon))", "Until \(Clock.day(summary.horizon))")).foregroundStyle(Palette.muted)
            Text(Money.shown(summary.committed)).font(.system(size: 46, weight: .thin)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            if points.count > 1, !summary.upcoming.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(title: tr("Saldo previsto", "Expected balance"), trailing: points.last.map { Money.shown($0.balance) })
                    Chart(points) { point in
                        AreaMark(x: .value("Dia", point.date), y: .value(tr("Saldo", "Balance"), Money.double(point.balance))).interpolationMethod(.stepEnd).foregroundStyle(Agent.elinor.tint.opacity(0.18))
                        LineMark(x: .value("Dia", point.date), y: .value(tr("Saldo", "Balance"), Money.double(point.balance))).interpolationMethod(.stepEnd).foregroundStyle(Agent.elinor.tint).lineStyle(StrokeStyle(lineWidth: 2))
                    }
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(AppLanguage.locale)) } }
                    .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisGridLine().foregroundStyle(Palette.hairline); AxisValueLabel() } }
                    .frame(height: 150)
                }
                .card()
            }
            if summary.upcoming.isEmpty { Text(tr("Nada a pagar até lá.", "Nothing due until then.")).foregroundStyle(Palette.muted) }
            ForEach(summary.upcoming) { item in
                HStack {
                    if case .commitment(let id) = item.source {
                        Button { editing = app.finance.commitments.first { $0.id == id } } label: { row(item) }.buttonStyle(.hapticPlain)
                        Button { pay(id, on: item.date) } label: { Image(systemName: "circle").font(.title3).frame(width: 40, height: 40) }.foregroundStyle(Palette.muted).accessibilityLabel(tr("Marcar \(item.title) como pago", "Mark \(item.title) as paid"))
                    } else { row(item) }
                }
                Divider()
            }
            Button(tr("Nova conta a pagar", "New bill")) { editing = Commitment(title: "", amount: 0, firstDue: .now) }.buttonStyle(.chompLargeNeutral)
            Button { editsSalary = true } label: {
                ValueRow(title: tr("Salário", "Salary"), detail: app.finance.salary == nil ? tr("Diga o dia para eu calcular o que está livre", "Tell me the day so I can work out what is free") : summary.nextPayday.map(Clock.day), value: app.finance.salary.map { "+\(Money.shown($0.amount))" } ?? "", tint: Palette.accent, opens: true).card()
            }
            .buttonStyle(.hapticPlain)
        }
        .navigationTitle(tr("Compromissos", "Bills")).navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { CommitmentSheet(item: $0) }
        .sheet(isPresented: $editsSalary) { SalarySheet() }
    }

    private func row(_ item: UpcomingPayment) -> some View {
        ValueRow(title: item.title, detail: [Clock.day(item.date), item.detail].filter { !$0.isEmpty }.joined(separator: ", "), value: Money.shown(item.amount, cents: true))
    }

    private func pay(_ id: UUID, on date: Date) {
        guard let index = app.finance.commitments.firstIndex(where: { $0.id == id }) else { return }
        withAnimation { _ = app.finance.commitments[index].paid.insert(FinanceSummary.dayKey(date, .current)) }
        Haptics.success()
    }
}

private struct CommitmentSheet: View {
    @State var item: Commitment
    @State private var amount = ""
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private var isNew: Bool { !app.finance.commitments.contains { $0.id == item.id } }

    var body: some View {
        NavigationStack {
            Form {
                TextField(tr("Nome", "Name"), text: $item.title)
                TextField(tr("Valor", "Amount"), text: $amount).keyboardType(.decimalPad)
                DatePicker(tr("Vencimento", "Due date"), selection: $item.firstDue, displayedComponents: .date)
                Toggle(tr("Todo mês", "Every month"), isOn: $item.repeatsMonthly)
                TextField(tr("Observação", "Note"), text: $item.note)
                if !isNew { Button(tr("Apagar", "Delete"), role: .destructive) { app.finance.commitments.removeAll { $0.id == item.id }; dismiss() } }
            }
            .environment(\.locale, AppLanguage.locale)
            .navigationTitle(isNew ? tr("Nova conta", "New account") : tr("Conta a pagar", "Bill")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Salvar", "Save"), action: save).disabled(item.title.trimmingCharacters(in: .whitespaces).isEmpty || (Money.entered(amount) ?? 0) <= 0) }
            }
            .onAppear { if item.amount > 0 { amount = Money.editable(item.amount) } }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        item.amount = Money.entered(amount) ?? 0
        if let index = app.finance.commitments.firstIndex(where: { $0.id == item.id }) { app.finance.commitments[index] = item } else { app.finance.commitments.append(item) }
        dismiss()
    }
}

private struct SalarySheet: View {
    @State private var amount = ""
    @State private var day = 5
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField(tr("Valor", "Amount"), text: $amount).keyboardType(.decimalPad)
                Picker(tr("Dia do mês", "Day of the month"), selection: $day) { ForEach(1...31, id: \.self) { Text("\($0)").tag($0) } }
                if app.finance.salary != nil { Button(tr("Remover", "Remove"), role: .destructive) { app.finance.salary = nil; dismiss() } }
            }
            .navigationTitle(tr("Salário", "Salary")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Salvar", "Save")) { app.finance.salary = Salary(amount: Money.entered(amount) ?? 0, day: day); dismiss() }.disabled((Money.entered(amount) ?? 0) <= 0) }
            }
            .onAppear { if let salary = app.finance.salary { amount = Money.editable(salary.amount); day = salary.day } }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Contas

struct AccountsView: View {
    @Environment(AppModel.self) private var app
    @State private var editing: MoneyAccount?
    @State private var picksFile = false
    @State private var statement: PendingImport?
    @State private var problem: String?
    @State private var result: String?

    struct PendingImport: Identifiable { let id = UUID(); var statement: ParsedStatement; var fileName: String }

    var body: some View {
        let summary = FinanceSummary(book: app.finance, english: AppLanguage.english)
        ScreenScroll {
            if !summary.checking.isEmpty {
                Text(tr("Em conta", "In account")).foregroundStyle(Palette.muted)
                Text(Money.shown(summary.inAccount)).font(.system(size: 46, weight: .thin)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            }
            if !app.finance.accounts.isEmpty {
                VStack(spacing: 2) {
                    ForEach(app.finance.accounts) { item in
                        Button { editing = item } label: {
                            ValueRow(title: item.name, detail: item.kind == .card ? tr("Cartão", "Card") + (item.dueDay.map { tr(", vence dia \($0)", ", due on day \($0)") } ?? tr(", falta o vencimento", ", due day missing")) : tr("\(item.kind.title), saldo de \(Clock.day(item.updatedAt))", "\(item.kind.shown), balance from \(Clock.day(item.updatedAt))"),
                                     value: item.kind == .card ? "" : Money.shown(item.balance), opens: true)
                        }
                        .buttonStyle(.hapticPlain)
                    }
                }
                .card()
            }
            if let result { Label(result, systemImage: "checkmark").font(.subheadline).foregroundStyle(Palette.accent) }
            if let problem { Text(problem).font(.subheadline).foregroundStyle(Palette.destructive) }
            Button(tr("Importar extrato", "Import statement")) { picksFile = true }.buttonStyle(.chompLarge)
            Button(tr("Cadastrar à mão", "Add by hand")) { editing = MoneyAccount(name: "", updatedAt: .now) }.buttonStyle(.chompLargeNeutral)
            Text(tr("Aceita OFX e CSV exportados pelo banco. Importar o mesmo extrato de novo não duplica nada. A Elinor só lê. O arquivo não é enviado; com o iCloud ligado, os lançamentos aparecem também no Mac.", "Takes OFX and CSV files exported by your bank. Importing the same statement again duplicates nothing. Elinor only reads. The file is not sent; with iCloud on, the entries also show on your Mac.")).font(.footnote).foregroundStyle(Palette.muted)
        }
        .navigationTitle(tr("Contas e cartões", "Accounts and cards")).navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $picksFile, allowedContentTypes: [UTType(filenameExtension: "ofx") ?? .data, .commaSeparatedText, .plainText, .data], onCompletion: read)
        .sheet(item: $editing) { AccountSheet(item: $0) }
        .sheet(item: $statement) { pending in ImportSheet(pending: pending) { result = $0 } }
    }

    private func read(_ picked: Result<URL, any Error>) {
        problem = nil; result = nil
        guard case .success(let url) = picked else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 20_000_000 else { throw StatementError.unreadable }
            statement = PendingImport(statement: try StatementParser.parse(Data(contentsOf: url)), fileName: url.deletingPathExtension().lastPathComponent)
        } catch { problem = (error as? StatementError ?? .unreadable).shown }
    }
}

/// Mostra o que o arquivo tem antes de guardar.
private struct ImportSheet: View {
    @State var pending: AccountsView.PendingImport
    let onDone: (String) -> Void
    @State private var target: UUID?
    @State private var name = ""
    @State private var balance = ""
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    /// CSV quase nunca traz o saldo, e sem ele o valor livre sairia errado.
    private var asksBalance: Bool { target == nil && !pending.statement.isCard && pending.statement.balance == nil }
    private var canSave: Bool { target != nil || (!name.trimmingCharacters(in: .whitespaces).isEmpty && (!asksBalance || Money.entered(balance) != nil)) }

    var body: some View {
        let lines = pending.statement.lines, dates = lines.map(\.date)
        NavigationStack {
            Form {
                Section {
                    LabeledContent(tr("Lançamentos", "Transactions"), value: "\(lines.count)")
                    if let first = dates.min(), let last = dates.max() { LabeledContent(tr("Período", "Period"), value: tr("\(Clock.day(first)) a \(Clock.day(last))", "\(Clock.day(first)) to \(Clock.day(last))")) }
                    if let balance = pending.statement.balance, !pending.statement.isCard { LabeledContent(tr("Saldo", "Balance"), value: Money.shown(balance, cents: true)) }
                }
                Section {
                    Picker(tr("Guardar em", "Save to"), selection: $target) {
                        Text(tr("Nova conta", "New account")).tag(UUID?.none)
                        ForEach(app.finance.accounts.filter { ($0.kind == .card) == pending.statement.isCard }) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    if target == nil { TextField(tr("Nome da conta", "Account name"), text: $name) }
                    if asksBalance { TextField(tr("Saldo de hoje (o arquivo não traz)", "Today's balance (not in the file)"), text: $balance).keyboardType(.numbersAndPunctuation) }
                    Toggle(tr("É fatura de cartão", "It is a card bill"), isOn: Binding(get: { pending.statement.isCard }, set: { pending.statement.setCard($0); target = nil }))
                }
                Section(tr("Primeiros", "First ones")) {
                    ForEach(Array(lines.prefix(4).enumerated()), id: \.offset) { _, line in LabeledContent(line.title, value: Money.shown(line.amount, cents: true)) }
                    Button(tr("Os sinais estão trocados", "The signs are swapped")) { for index in pending.statement.lines.indices { pending.statement.lines[index].amount.negate() } }
                }
            }
            .navigationTitle(tr("Conferir extrato", "Check statement")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Importar", "Import"), action: save).disabled(!canSave) }
            }
            .onAppear { name = pending.statement.bankName ?? "" }
        }
    }

    private func save() {
        var book = app.finance
        let id: UUID
        if let target { id = target } else {
            let account = MoneyAccount(name: name.trimmingCharacters(in: .whitespaces), kind: pending.statement.isCard ? .card : .checking, balance: asksBalance ? Money.entered(balance) ?? 0 : 0, updatedAt: pending.statement.balance == nil ? .now : .distantPast)
            book.accounts.append(account); id = account.id
        }
        let added = book.add(pending.statement, to: id)
        app.finance = book
        Haptics.success()
        onDone(added == 0 ? tr("Nada novo neste extrato.", "Nothing new in this statement.") : added == 1 ? tr("1 lançamento novo.", "1 new transaction.") : tr("\(added) lançamentos novos.", "\(added) new transactions."))
        dismiss()
    }
}

private struct AccountSheet: View {
    @State var item: MoneyAccount
    @State private var balance = ""
    @State private var confirmsDelete = false
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private var isNew: Bool { !app.finance.accounts.contains { $0.id == item.id } }

    var body: some View {
        NavigationStack {
            Form {
                TextField(tr("Nome, como Nubank", "Name, like Nubank"), text: $item.name)
                Picker(tr("Tipo", "Type"), selection: $item.kind) { ForEach(MoneyAccount.Kind.allCases, id: \.self) { Text($0.shown).tag($0) } }
                if item.kind == .card {
                    dayPicker(tr("Fecha no dia", "Closes on day"), $item.closingDay); dayPicker(tr("Vence no dia", "Due on day"), $item.dueDay)
                } else {
                    TextField(tr("Saldo de hoje", "Today's balance"), text: $balance).keyboardType(.numbersAndPunctuation)
                }
                if !isNew { Button(tr("Apagar conta e lançamentos", "Delete account and transactions"), role: .destructive) { confirmsDelete = true } }
            }
            .navigationTitle(isNew ? tr("Nova conta", "New account") : item.name).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Salvar", "Save"), action: save).disabled(item.name.trimmingCharacters(in: .whitespaces).isEmpty || (item.kind != .card && Money.entered(balance) == nil)) }
            }
            .confirmationDialog(tr("Apagar a conta e todos os lançamentos dela?", "Delete the account and all its transactions?"), isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button(tr("Apagar", "Delete"), role: .destructive) { app.finance.removeAccount(item.id); dismiss() }
            }
            .onAppear { if !isNew { balance = Money.editable(item.balance) } }
        }
        .presentationDetents([.medium, .large])
    }

    private func dayPicker(_ title: String, _ value: Binding<Int?>) -> some View {
        Picker(title, selection: value) { Text(tr("escolher", "choose")).tag(Int?.none); ForEach(1...31, id: \.self) { Text("\($0)").tag(Int?.some($0)) } }
    }

    private func save() {
        if item.kind != .card, let value = Money.entered(balance), value != item.balance || isNew { item.balance = value; item.updatedAt = .now }
        if let index = app.finance.accounts.firstIndex(where: { $0.id == item.id }) { app.finance.accounts[index] = item } else { app.finance.accounts.append(item) }
        dismiss()
    }
}
