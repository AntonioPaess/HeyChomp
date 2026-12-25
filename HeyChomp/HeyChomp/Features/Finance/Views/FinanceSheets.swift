import SwiftUI

/// Every form of Elinor's pages.
struct FinanceSheetView: View {
    let sheet: FinanceSheet
    @ObservedObject var finance: FinanceViewModel
    let en: Bool
    let done: (String) -> Void

    var body: some View {
        Group {
            switch sheet {
            case .account(let item): AccountForm(item: item, finance: finance, en: en)
            case .commitment(let item): CommitmentForm(item: item, finance: finance, en: en)
            case .goal(let item): GoalForm(item: item, finance: finance, en: en)
            case .salary: SalaryForm(finance: finance, en: en)
            case .statement(let parsed): StatementForm(statement: parsed, finance: finance, en: en, done: done)
            case .category(let category, let month): TransactionsSheet(finance: finance, en: en, category: category, date: month)
            case .day(let date): TransactionsSheet(finance: finance, en: en, category: nil, date: date)
            }
        }
        .frame(width: 440)
        .environment(\.locale, Locale(identifier: en ? "en_US" : "pt_BR"))
    }
}

private func amountText(_ value: Decimal) -> String { value == 0 ? "" : "\(value)".replacingOccurrences(of: ".", with: ",") }

/// Title, fields and the two buttons at the bottom.
private struct SheetFrame<Content: View>: View {
    let title: String
    let en: Bool
    var action: String? = nil
    var canSave = true
    var delete: (label: String, run: () -> Void)? = nil
    let save: () -> Void
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss
    @State private var confirms = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: title).font(.system(size: 22, weight: .light)).padding([.horizontal, .top], 22)
            Form { content }.formStyle(.grouped).scrollContentBackground(.hidden)
            HStack {
                if let delete { Button(delete.label) { confirms = true }.buttonStyle(.plain).foregroundStyle(CompanionStyle.negative).confirmationDialog(delete.label + "?", isPresented: $confirms) { Button(delete.label, role: .destructive) { delete.run(); dismiss() } } }
                Spacer()
                Button(en ? "Cancel" : "Cancelar") { dismiss() }.buttonStyle(FinanceButton()).keyboardShortcut(.cancelAction)
                Button(action ?? (en ? "Save" : "Salvar")) { save(); dismiss() }.buttonStyle(FinanceButton(primary: true)).keyboardShortcut(.defaultAction).disabled(!canSave)
            }
            .padding([.horizontal, .bottom], 22)
        }
        .background(CompanionStyle.surface)
    }
}

private func blank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }

private struct AccountForm: View {
    @State var item: MoneyAccount
    @ObservedObject var finance: FinanceViewModel
    let en: Bool
    @State private var balance = ""
    private var isNew: Bool { !finance.book.accounts.contains { $0.id == item.id } }

    var body: some View {
        SheetFrame(title: isNew ? (en ? "New account" : "Nova conta") : item.name, en: en, canSave: !blank(item.name) && (item.kind == .card || Money.parse(balance) != nil),
                   delete: isNew ? nil : (en ? "Delete account and its transactions" : "Apagar conta e lançamentos", { finance.change { $0.removeAccount(item.id) } }), save: save) {
            TextField(en ? "Name" : "Nome", text: $item.name)
            Picker(en ? "Type" : "Tipo", selection: $item.kind) { ForEach(MoneyAccount.Kind.allCases, id: \.self) { Text(verbatim: en ? $0.englishTitle : $0.title).tag($0) } }
            if item.kind == .card {
                day(en ? "Closes on day" : "Fecha no dia", $item.closingDay)
                day(en ? "Due on day" : "Vence no dia", $item.dueDay)
            } else { TextField(en ? "Balance today" : "Saldo de hoje", text: $balance) }
        }
        .onAppear { if !isNew { balance = item.balance == 0 ? "0" : amountText(item.balance) } }
    }

    private func day(_ title: String, _ value: Binding<Int?>) -> some View {
        Picker(title, selection: value) { Text(en ? "choose" : "escolher").tag(Int?.none); ForEach(1...31, id: \.self) { Text("\($0)").tag(Int?.some($0)) } }
    }

    private func save() {
        if item.kind != .card, let value = Money.parse(balance), value != item.balance || isNew { item.balance = value; item.updatedAt = .now }
        finance.change { book in
            if let index = book.accounts.firstIndex(where: { $0.id == item.id }) { book.accounts[index] = item } else { book.accounts.append(item) }
        }
    }
}

private struct CommitmentForm: View {
    @State var item: Commitment
    @ObservedObject var finance: FinanceViewModel
    let en: Bool
    @State private var amount = ""
    private var isNew: Bool { !finance.book.commitments.contains { $0.id == item.id } }

    var body: some View {
        SheetFrame(title: isNew ? (en ? "New bill" : "Nova conta a pagar") : (en ? "Bill" : "Conta a pagar"), en: en, canSave: !blank(item.title) && (Money.parse(amount) ?? 0) > 0,
                   delete: isNew ? nil : (en ? "Delete bill" : "Apagar conta", { finance.change { $0.commitments.removeAll { $0.id == item.id } } }), save: save) {
            TextField(en ? "Name" : "Nome", text: $item.title)
            TextField(en ? "Amount" : "Valor", text: $amount)
            DatePicker(en ? "Due" : "Vencimento", selection: $item.firstDue, displayedComponents: .date)
            Toggle(en ? "Every month" : "Todo mês", isOn: $item.repeatsMonthly)
            TextField(en ? "Note" : "Observação", text: $item.note)
        }
        .onAppear { amount = amountText(item.amount) }
    }

    private func save() {
        item.amount = Money.parse(amount) ?? 0
        finance.change { book in
            if let index = book.commitments.firstIndex(where: { $0.id == item.id }) { book.commitments[index] = item } else { book.commitments.append(item) }
        }
    }
}

private struct GoalForm: View {
    @State var item: MoneyGoal
    @ObservedObject var finance: FinanceViewModel
    let en: Bool
    @State private var target = ""
    @State private var saved = ""
    private var isNew: Bool { !(finance.book.goals ?? []).contains { $0.id == item.id } }

    var body: some View {
        SheetFrame(title: isNew ? (en ? "New goal" : "Nova meta") : item.name, en: en, canSave: !blank(item.name) && (Money.parse(target) ?? 0) > 0,
                   delete: isNew ? nil : (en ? "Delete goal" : "Apagar meta", { finance.change { $0.goals?.removeAll { $0.id == item.id } } }), save: save) {
            TextField(en ? "Name" : "Nome", text: $item.name)
            TextField(en ? "How much you need" : "Quanto precisa", text: $target)
            TextField(en ? "Already set aside" : "Já guardado", text: $saved)
        }
        .onAppear { target = amountText(item.target); saved = amountText(item.saved) }
    }

    private func save() {
        item.target = Money.parse(target) ?? 0; item.saved = max(0, Money.parse(saved) ?? 0)
        finance.change { book in
            var goals = book.goals ?? []
            if let index = goals.firstIndex(where: { $0.id == item.id }) { goals[index] = item } else { goals.append(item) }
            book.goals = goals
        }
    }
}

private struct SalaryForm: View {
    @ObservedObject var finance: FinanceViewModel
    let en: Bool
    @State private var amount = ""
    @State private var day = 5

    var body: some View {
        SheetFrame(title: en ? "Salary" : "Salário", en: en, canSave: (Money.parse(amount) ?? 0) > 0,
                   delete: finance.book.salary == nil ? nil : (en ? "Remove salary" : "Remover salário", { finance.change { $0.salary = nil } }),
                   save: { finance.change { $0.salary = Salary(amount: Money.parse(amount) ?? 0, day: day) } }) {
            TextField(en ? "Amount" : "Valor", text: $amount)
            Picker(en ? "Day of the month" : "Dia do mês", selection: $day) { ForEach(1...31, id: \.self) { Text("\($0)").tag($0) } }
        }
        .onAppear { if let salary = finance.book.salary { amount = amountText(salary.amount); day = salary.day } }
    }
}

/// Shows what the file has before anything is saved.
private struct StatementForm: View {
    @State var statement: ParsedStatement
    @ObservedObject var finance: FinanceViewModel
    let en: Bool
    let done: (String) -> Void
    @State private var target: UUID?
    @State private var name = ""
    @State private var balance = ""

    /// A CSV rarely has the balance, and without it the free amount would be wrong.
    private var asksBalance: Bool { target == nil && !statement.isCard && statement.balance == nil }

    var body: some View {
        let dates = statement.lines.map(\.date)
        SheetFrame(title: en ? "Check the statement" : "Conferir extrato", en: en, action: en ? "Import" : "Importar", canSave: target != nil || (!blank(name) && (!asksBalance || Money.parse(balance) != nil)), save: save) {
            Section {
                LabeledContent(en ? "Transactions" : "Lançamentos", value: "\(statement.lines.count)")
                if let first = dates.min(), let last = dates.max() { LabeledContent(en ? "Period" : "Período", value: "\(FinanceDay.text(first, en)) \(en ? "to" : "a") \(FinanceDay.text(last, en))") }
                if let balance = statement.balance, !statement.isCard { LabeledContent(en ? "Balance" : "Saldo", value: Money.text(balance, cents: true)) }
            }
            Section {
                Picker(en ? "Save to" : "Guardar em", selection: $target) {
                    Text(en ? "New account" : "Nova conta").tag(UUID?.none)
                    ForEach(finance.book.accounts.filter { ($0.kind == .card) == statement.isCard }) { Text(verbatim: $0.name).tag(UUID?.some($0.id)) }
                }
                if target == nil { TextField(en ? "Account name" : "Nome da conta", text: $name) }
                if asksBalance { TextField(en ? "Balance today (not in the file)" : "Saldo de hoje (o arquivo não traz)", text: $balance) }
                Toggle(en ? "It's a card bill" : "É fatura de cartão", isOn: Binding(get: { statement.isCard }, set: { statement.setCard($0); target = nil }))
            }
            Section(en ? "First ones" : "Primeiros") {
                ForEach(Array(statement.lines.prefix(4).enumerated()), id: \.offset) { _, line in LabeledContent(line.title, value: Money.text(line.amount, cents: true)) }
                Button(en ? "Plus and minus are swapped" : "Os sinais estão trocados") { for index in statement.lines.indices { statement.lines[index].amount.negate() } }
            }
        }
        .frame(height: 560)
        .onAppear { name = statement.bankName ?? "" }
    }

    private func save() {
        var added = 0
        finance.change { book in
            let id: UUID
            if let target { id = target } else {
                let account = MoneyAccount(name: name.trimmingCharacters(in: .whitespaces), kind: statement.isCard ? .card : .checking, balance: asksBalance ? Money.parse(balance) ?? 0 : 0, updatedAt: statement.balance == nil ? .now : .distantPast)
                book.accounts.append(account); id = account.id
            }
            added = book.add(statement, to: id)
        }
        done(added == 0 ? (en ? "Nothing new in this statement." : "Nada novo neste extrato.") : added == 1 ? (en ? "1 new transaction." : "1 lançamento novo.") : (en ? "\(added) new transactions." : "\(added) lançamentos novos."))
    }
}

/// The transactions of a day, or of a category in a month with its limit.
private struct TransactionsSheet: View {
    @ObservedObject var finance: FinanceViewModel
    let en: Bool
    let category: MoneyCategory?
    let date: Date
    @State private var limit = ""

    private var items: [MoneyTransaction] {
        finance.book.transactions.filter { item in
            if let category { return item.category == category && Calendar.current.isDate(item.date, equalTo: date, toGranularity: .month) }
            return Calendar.current.isDate(item.date, inSameDayAs: date)
        }
    }

    var body: some View {
        SheetFrame(title: (category?.title(en) ?? FinanceDay.text(date, en)) + "  " + Money.text(items.filter(\.category.isSpending).reduce(0) { $0 - $1.amount }, cents: true), en: en, canSave: category == nil || blank(limit) || Money.parse(limit) != nil, save: save) {
            if category != nil { TextField(en ? "Limit a month" : "Limite por mês", text: $limit, prompt: Text(en ? "no limit" : "sem limite")) }
            Section {
                if items.isEmpty { Text(en ? "No transactions." : "Nenhum lançamento.").foregroundStyle(.secondary) }
                ForEach(items) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: item.title).lineLimit(1)
                            Menu(item.category.title(en)) { ForEach(MoneyCategory.allCases) { choice in Button(choice.title(en)) { finance.change { $0.setCategory(choice, for: item.title) } } } }
                                .menuStyle(.borderlessButton).fixedSize().font(.system(size: 11))
                        }
                        Spacer()
                        Text(verbatim: Money.text(item.amount, cents: true)).monospacedDigit().foregroundStyle(item.amount > 0 ? CompanionStyle.accent : CompanionStyle.ink)
                    }
                }
            } footer: { Text(en ? "Changing the category applies to everything from the same place." : "Mudar a categoria vale para todos os lançamentos do mesmo lugar.").font(.system(size: 11)).foregroundStyle(.secondary) }
        }
        .frame(height: 480)
        .onAppear { if let category { limit = amountText(finance.book.budgets[category] ?? 0) } }
    }

    private func save() {
        guard let category else { return }
        finance.change { $0.budgets[category] = Money.parse(limit).flatMap { $0 > 0 ? $0 : nil } }
    }
}
