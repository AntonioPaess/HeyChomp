import Charts
import SwiftUI
import UniformTypeIdentifiers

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

    private func money(_ value: Decimal) -> String { hides ? "R$ •••" : Money.text(value) }

    var body: some View {
        let summary = FinanceSummary(book: app.finance)
        ScreenScroll {
            HStack {
                AgentAvatar(agent: .elinor, size: 44)
                Text("Elinor").font(Typography.agentName).accessibilityAddTraits(.isHeader)
                Spacer()
                if !app.finance.isEmpty {
                    Button { hides.toggle() } label: { Image(systemName: hides ? "eye.slash" : "eye").frame(width: 40, height: 40) }
                        .foregroundStyle(Palette.muted).accessibilityLabel(hides ? "Mostrar valores" : "Ocultar valores")
                }
            }
            if app.finance.isEmpty {
                EmptyCard(title: "Comece pelo extrato", text: "No app do banco, exporte o extrato em OFX ou CSV e abra aqui. A Elinor soma, separa por categoria e mostra quanto dá para gastar. O arquivo não sai deste iPhone.", action: "Adicionar conta") { router.push(.accounts) }
                Button("Cadastrar só as contas a pagar") { router.push(.commitments) }.buttonStyle(.chompLargeNeutral)
            } else {
                hero(summary)
                if let charge = summary.repeatedCharges.first { repeated(charge, others: summary.repeatedCharges.count - 1) }
                spending(summary)
                upcoming(summary)
                Button { router.push(.accounts) } label: { ValueRow(title: "Contas e cartões", detail: app.finance.accounts.map(\.name).joined(separator: ", "), opens: true).card() }.buttonStyle(.hapticPlain)
            }
            AskBar(agent: .elinor)
            Text("A Elinor só lê. Não faz Pix, não paga e não pede senha de banco. Conexão direta com o banco: em breve.").font(.footnote).foregroundStyle(Palette.muted)
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $editsSalary) { SalarySheet() }
    }

    @ViewBuilder
    private func hero(_ summary: FinanceSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let free = summary.free, let payday = summary.nextPayday {
                Button { editsSalary = true } label: { Text("\(free < 0 ? "Falta" : "Livre") até o salário de \(Clock.day(payday))").foregroundStyle(Palette.muted) }.buttonStyle(.hapticPlain).accessibilityHint("Muda o salário")
                Text(money(abs(free))).font(Typography.hero).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(free < 0 ? Palette.destructive : Palette.ink)
                if let day = summary.freePerDay { Text("Estimativa, cerca de \(Text("\(money(day)) por dia").foregroundStyle(Palette.ink))").foregroundStyle(Palette.muted) }
                else if free < 0 { Text("O que vence passa do que você tem em conta.").foregroundStyle(Palette.muted) }
            } else {
                Text(summary.checking.isEmpty ? "Falta uma conta com saldo" : "Em conta").foregroundStyle(Palette.muted)
                if !summary.checking.isEmpty { Text(money(summary.inAccount)).font(Typography.hero).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5) }
                if app.finance.salary == nil { Button("Dizer quando cai o salário") { editsSalary = true }.foregroundStyle(Palette.accent) }
            }
        }
        .font(.callout)
        if summary.checking.count > 1, summary.inAccount > 0, !hides { AccountBar(accounts: summary.checking) }
    }

    private func repeated(_ charge: RepeatedCharge, others: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(charge.title) se repete").font(.headline.weight(.medium))
            Text("\(money(charge.amount)) por mês, há \(charge.months) meses. Você ainda usa?" + (others > 0 ? " Achei mais \(others)." : "")).font(.subheadline).foregroundStyle(Palette.muted)
            HStack(spacing: 8) {
                Button("Uso, manter") { withAnimation { _ = app.finance.keptCharges.insert(charge.key) } }.buttonStyle(.chompSecondary)
                Button("Quero cancelar") {
                    app.archive.journal.append(JournalEntry(kind: .task, text: "Cancelar \(charge.title) (\(Money.text(charge.amount)) por mês)", day: .now))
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
                    Text("Gastos do mês").font(.headline.weight(.medium))
                    Spacer()
                    Text("\(money(summary.spentThisMonth))\(Text(summary.monthlyBudget.map { " de \(money($0))" } ?? "").foregroundStyle(Palette.muted))").font(.subheadline).monospacedDigit()
                }
                SegmentBar(items: items, total: max(summary.spentThisMonth, summary.monthlyBudget ?? 0))
            }
            .card()
        }
        .buttonStyle(.hapticPlain)
    }

    private func upcoming(_ summary: FinanceSummary) -> some View {
        Button { router.push(.commitments) } label: {
            VStack(alignment: .leading, spacing: 4) {
                CardTitle(title: "Próximos", trailing: summary.upcoming.isEmpty ? nil : money(summary.committed))
                if summary.upcoming.isEmpty { Text("Nada a pagar até \(Clock.day(summary.horizon)). Toque para cadastrar.").font(.subheadline).foregroundStyle(Palette.muted) }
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
                            Text(Money.text(item.balance)).monospacedDigit()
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
        let summary = FinanceSummary(book: app.finance), items = summary.spending(inMonthOf: month)
        let total = items.reduce(Decimal(0)) { $0 + $1.spent }, budget = summary.monthlyBudget
        ScreenScroll {
            HStack {
                step(-1, "chevron.left", "Mês anterior")
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "pt_BR"))).capitalizedFirst).font(.headline.weight(.medium))
                Spacer()
                step(1, "chevron.right", "Próximo mês").disabled(Calendar.current.isDate(month, equalTo: .now, toGranularity: .month))
            }
            if app.finance.transactions.isEmpty {
                EmptyCard(title: "Nenhum lançamento", text: "Importe um extrato em Contas e cartões para ver seus gastos.")
            } else {
                Chart(items.filter { $0.spent > 0 }) { item in
                    SectorMark(angle: .value("Gasto", Money.double(item.spent)), innerRadius: .ratio(0.86), angularInset: 2.5).cornerRadius(6).foregroundStyle(item.category.tint)
                }
                .chartLegend(.hidden).frame(height: 230)
                .overlay { VStack(spacing: 2) { Text(Money.text(total)).font(.title.weight(.light)).monospacedDigit(); if let budget { Text("de \(Money.text(budget))").font(.subheadline).foregroundStyle(Palette.muted) } } }
                .accessibilityLabel("Gasto do mês: \(Money.text(total))")
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        Button { category = item.category } label: {
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 3).fill(item.category.tint).frame(width: 12, height: 12)
                                Text(item.category.title)
                                Spacer()
                                if let left = item.left { Text(left < 0 ? "passou \(Money.text(-left))" : "restam \(Money.text(left))").font(.subheadline).foregroundStyle(left < 0 ? Palette.warning : Palette.muted) }
                                Text(Money.text(item.spent)).monospacedDigit().frame(minWidth: 78, alignment: .trailing)
                            }
                            .font(.callout).padding(.vertical, 11).contentShape(Rectangle())
                        }
                        .buttonStyle(.hapticPlain).accessibilityHint("Mostra os lançamentos e o limite")
                        if item.id != items.last?.id { Divider() }
                    }
                }
                weeks(summary)
            }
        }
        .navigationTitle("Gastos").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $category) { CategorySheet(category: $0, month: month) }
        .sheet(item: $selectedDay) { DaySheet(day: $0) }
    }

    private func step(_ value: Int, _ symbol: String, _ label: String) -> some View {
        Button { month = Calendar.current.date(byAdding: .month, value: value, to: month) ?? month } label: { Image(systemName: symbol).frame(width: 44, height: 36) }.foregroundStyle(Palette.muted).accessibilityLabel(label)
    }

    private func weeks(_ summary: FinanceSummary) -> some View {
        let days = summary.fiveWeeks, top = max(1, days.map { Money.double($0.spent) }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 10) {
            CardTitle(title: "Cinco semanas", trailing: "menos a mais")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 5) {
                ForEach(["seg", "ter", "qua", "qui", "sex", "sáb", "dom"], id: \.self) { Text($0).font(.caption).foregroundStyle(Palette.muted) }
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
                    .accessibilityLabel("\(Clock.day(day.date)): \(Money.text(day.spent))")
                }
            }
            Text("Toque num dia para ver as compras.").font(.footnote).foregroundStyle(Palette.muted)
        }
        .card()
    }
}

extension Date: @retroactive Identifiable { public var id: TimeInterval { timeIntervalSinceReferenceDate } }

private struct DaySheet: View {
    let day: Date
    @Environment(AppModel.self) private var app

    var body: some View {
        let summary = FinanceSummary(book: app.finance)
        TransactionList(title: Clock.day(day).capitalizedFirst, subtitle: Money.text(summary.spent(on: day), cents: true), items: summary.transactions(on: day))
    }
}

private struct CategorySheet: View {
    let category: MoneyCategory
    let month: Date
    @Environment(AppModel.self) private var app
    @State private var limit = ""

    var body: some View {
        let items = app.finance.transactions.filter { $0.category == category && Calendar.current.isDate($0.date, equalTo: month, toGranularity: .month) }
        TransactionList(title: category.title, subtitle: Money.text(items.reduce(0) { $0 - $1.amount }, cents: true), items: items) {
            HStack {
                Text("Limite por mês")
                Spacer()
                TextField("sem limite", text: $limit).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 130)
            }
            .card()
        }
        .onAppear { limit = app.finance.budgets[category].map { "\($0)".replacingOccurrences(of: ".", with: ",") } ?? "" }
        .onDisappear {
            let value = Money.parse(limit)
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
                if items.isEmpty { Text("Nenhum lançamento.").foregroundStyle(Palette.muted) }
                VStack(spacing: 2) {
                    ForEach(items) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title).font(.callout).lineLimit(2)
                                HStack(spacing: 6) {
                                    Text(Clock.day(item.date))
                                    Menu(item.category.title) { ForEach(MoneyCategory.allCases) { choice in Button(choice.title) { app.finance.setCategory(choice, for: item.title) } } }
                                }
                                .font(.footnote).foregroundStyle(Palette.muted)
                            }
                            Spacer()
                            Text(Money.text(item.amount, cents: true)).font(.callout).monospacedDigit().foregroundStyle(item.amount > 0 ? Palette.accent : Palette.ink)
                        }
                        .padding(.vertical, 7)
                    }
                }
                if !items.isEmpty { Text("Toque na categoria para corrigir. Vale para todos os lançamentos do mesmo lugar.").font(.footnote).foregroundStyle(Palette.muted) }
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Pronto") { dismiss() } } }
        }
    }
}

// MARK: - Compromissos

struct CommitmentsView: View {
    @Environment(AppModel.self) private var app
    @State private var editing: Commitment?
    @State private var editsSalary = false

    var body: some View {
        let summary = FinanceSummary(book: app.finance), points = summary.projection
        ScreenScroll {
            Text("Até \(Clock.day(summary.horizon))").foregroundStyle(Palette.muted)
            Text(Money.text(summary.committed)).font(.system(size: 46, weight: .thin)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            if points.count > 1, !summary.upcoming.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(title: "Saldo previsto", trailing: points.last.map { Money.text($0.balance) })
                    Chart(points) { point in
                        AreaMark(x: .value("Dia", point.date), y: .value("Saldo", Money.double(point.balance))).interpolationMethod(.stepEnd).foregroundStyle(Agent.elinor.tint.opacity(0.18))
                        LineMark(x: .value("Dia", point.date), y: .value("Saldo", Money.double(point.balance))).interpolationMethod(.stepEnd).foregroundStyle(Agent.elinor.tint).lineStyle(StrokeStyle(lineWidth: 2))
                    }
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(Locale(identifier: "pt_BR"))) } }
                    .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisGridLine().foregroundStyle(Palette.hairline); AxisValueLabel() } }
                    .frame(height: 150)
                }
                .card()
            }
            if summary.upcoming.isEmpty { Text("Nada a pagar até lá.").foregroundStyle(Palette.muted) }
            ForEach(summary.upcoming) { item in
                HStack {
                    if case .commitment(let id) = item.source {
                        Button { editing = app.finance.commitments.first { $0.id == id } } label: { row(item) }.buttonStyle(.hapticPlain)
                        Button { pay(id, on: item.date) } label: { Image(systemName: "circle").font(.title3).frame(width: 40, height: 40) }.foregroundStyle(Palette.muted).accessibilityLabel("Marcar \(item.title) como pago")
                    } else { row(item) }
                }
                Divider()
            }
            Button("Nova conta a pagar") { editing = Commitment(title: "", amount: 0, firstDue: .now) }.buttonStyle(.chompLargeNeutral)
            Button { editsSalary = true } label: {
                ValueRow(title: "Salário", detail: app.finance.salary == nil ? "Diga o dia para eu calcular o que está livre" : summary.nextPayday.map(Clock.day), value: app.finance.salary.map { "+\(Money.text($0.amount))" } ?? "", tint: Palette.accent, opens: true).card()
            }
            .buttonStyle(.hapticPlain)
        }
        .navigationTitle("Compromissos").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { CommitmentSheet(item: $0) }
        .sheet(isPresented: $editsSalary) { SalarySheet() }
    }

    private func row(_ item: UpcomingPayment) -> some View {
        ValueRow(title: item.title, detail: [Clock.day(item.date), item.detail].filter { !$0.isEmpty }.joined(separator: ", "), value: Money.text(item.amount, cents: true))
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
                TextField("Nome", text: $item.title)
                TextField("Valor", text: $amount).keyboardType(.decimalPad)
                DatePicker("Vencimento", selection: $item.firstDue, displayedComponents: .date)
                Toggle("Todo mês", isOn: $item.repeatsMonthly)
                TextField("Observação", text: $item.note)
                if !isNew { Button("Apagar", role: .destructive) { app.finance.commitments.removeAll { $0.id == item.id }; dismiss() } }
            }
            .environment(\.locale, Locale(identifier: "pt_BR"))
            .navigationTitle(isNew ? "Nova conta" : "Conta a pagar").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salvar", action: save).disabled(item.title.trimmingCharacters(in: .whitespaces).isEmpty || (Money.parse(amount) ?? 0) <= 0) }
            }
            .onAppear { if item.amount > 0 { amount = "\(item.amount)".replacingOccurrences(of: ".", with: ",") } }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        item.amount = Money.parse(amount) ?? 0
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
                TextField("Valor", text: $amount).keyboardType(.decimalPad)
                Picker("Dia do mês", selection: $day) { ForEach(1...31, id: \.self) { Text("\($0)").tag($0) } }
                if app.finance.salary != nil { Button("Remover", role: .destructive) { app.finance.salary = nil; dismiss() } }
            }
            .navigationTitle("Salário").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salvar") { app.finance.salary = Salary(amount: Money.parse(amount) ?? 0, day: day); dismiss() }.disabled((Money.parse(amount) ?? 0) <= 0) }
            }
            .onAppear { if let salary = app.finance.salary { amount = "\(salary.amount)".replacingOccurrences(of: ".", with: ","); day = salary.day } }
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
        let summary = FinanceSummary(book: app.finance)
        ScreenScroll {
            if !summary.checking.isEmpty {
                Text("Em conta").foregroundStyle(Palette.muted)
                Text(Money.text(summary.inAccount)).font(.system(size: 46, weight: .thin)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            }
            if !app.finance.accounts.isEmpty {
                VStack(spacing: 2) {
                    ForEach(app.finance.accounts) { item in
                        Button { editing = item } label: {
                            ValueRow(title: item.name, detail: item.kind == .card ? "Cartão" + (item.dueDay.map { ", vence dia \($0)" } ?? ", falta o vencimento") : "\(item.kind.title), saldo de \(Clock.day(item.updatedAt))",
                                     value: item.kind == .card ? "" : Money.text(item.balance), opens: true)
                        }
                        .buttonStyle(.hapticPlain)
                    }
                }
                .card()
            }
            if let result { Label(result, systemImage: "checkmark").font(.subheadline).foregroundStyle(Palette.accent) }
            if let problem { Text(problem).font(.subheadline).foregroundStyle(Palette.destructive) }
            Button("Importar extrato") { picksFile = true }.buttonStyle(.chompLarge)
            Button("Cadastrar à mão") { editing = MoneyAccount(name: "", updatedAt: .now) }.buttonStyle(.chompLargeNeutral)
            Text("Aceita OFX e CSV exportados pelo banco. Importar o mesmo extrato de novo não duplica nada. A Elinor só lê, e o arquivo fica neste iPhone.").font(.footnote).foregroundStyle(Palette.muted)
        }
        .navigationTitle("Contas e cartões").navigationBarTitleDisplayMode(.inline)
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
        } catch { problem = (error as? StatementError ?? .unreadable).message }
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
    private var canSave: Bool { target != nil || (!name.trimmingCharacters(in: .whitespaces).isEmpty && (!asksBalance || Money.parse(balance) != nil)) }

    var body: some View {
        let lines = pending.statement.lines, dates = lines.map(\.date)
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Lançamentos", value: "\(lines.count)")
                    if let first = dates.min(), let last = dates.max() { LabeledContent("Período", value: "\(Clock.day(first)) a \(Clock.day(last))") }
                    if let balance = pending.statement.balance, !pending.statement.isCard { LabeledContent("Saldo", value: Money.text(balance, cents: true)) }
                }
                Section {
                    Picker("Guardar em", selection: $target) {
                        Text("Nova conta").tag(UUID?.none)
                        ForEach(app.finance.accounts.filter { ($0.kind == .card) == pending.statement.isCard }) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    if target == nil { TextField("Nome da conta", text: $name) }
                    if asksBalance { TextField("Saldo de hoje (o arquivo não traz)", text: $balance).keyboardType(.numbersAndPunctuation) }
                    Toggle("É fatura de cartão", isOn: Binding(get: { pending.statement.isCard }, set: { pending.statement.setCard($0); target = nil }))
                }
                Section("Primeiros") {
                    ForEach(Array(lines.prefix(4).enumerated()), id: \.offset) { _, line in LabeledContent(line.title, value: Money.text(line.amount, cents: true)) }
                    Button("Os sinais estão trocados") { for index in pending.statement.lines.indices { pending.statement.lines[index].amount.negate() } }
                }
            }
            .navigationTitle("Conferir extrato").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Importar", action: save).disabled(!canSave) }
            }
            .onAppear { name = pending.statement.bankName ?? "" }
        }
    }

    private func save() {
        var book = app.finance
        let id: UUID
        if let target { id = target } else {
            let account = MoneyAccount(name: name.trimmingCharacters(in: .whitespaces), kind: pending.statement.isCard ? .card : .checking, balance: asksBalance ? Money.parse(balance) ?? 0 : 0, updatedAt: pending.statement.balance == nil ? .now : .distantPast)
            book.accounts.append(account); id = account.id
        }
        let added = book.add(pending.statement, to: id)
        app.finance = book
        Haptics.success()
        onDone(added == 0 ? "Nada novo neste extrato." : added == 1 ? "1 lançamento novo." : "\(added) lançamentos novos.")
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
                TextField("Nome, como Nubank", text: $item.name)
                Picker("Tipo", selection: $item.kind) { ForEach(MoneyAccount.Kind.allCases, id: \.self) { Text($0.title).tag($0) } }
                if item.kind == .card {
                    dayPicker("Fecha no dia", $item.closingDay); dayPicker("Vence no dia", $item.dueDay)
                } else {
                    TextField("Saldo de hoje", text: $balance).keyboardType(.numbersAndPunctuation)
                }
                if !isNew { Button("Apagar conta e lançamentos", role: .destructive) { confirmsDelete = true } }
            }
            .navigationTitle(isNew ? "Nova conta" : item.name).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salvar", action: save).disabled(item.name.trimmingCharacters(in: .whitespaces).isEmpty || (item.kind != .card && Money.parse(balance) == nil)) }
            }
            .confirmationDialog("Apagar a conta e todos os lançamentos dela?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Apagar", role: .destructive) { app.finance.removeAccount(item.id); dismiss() }
            }
            .onAppear { if !isNew { balance = "\(item.balance)".replacingOccurrences(of: ".", with: ",") } }
        }
        .presentationDetents([.medium, .large])
    }

    private func dayPicker(_ title: String, _ value: Binding<Int?>) -> some View {
        Picker(title, selection: value) { Text("escolher").tag(Int?.none); ForEach(1...31, id: \.self) { Text("\($0)").tag(Int?.some($0)) } }
    }

    private func save() {
        if item.kind != .card, let value = Money.parse(balance), value != item.balance || isNew { item.balance = value; item.updatedAt = .now }
        if let index = app.finance.accounts.firstIndex(where: { $0.id == item.id }) { app.finance.accounts[index] = item } else { app.finance.accounts.append(item) }
        dismiss()
    }
}
