import Foundation

/// Uma saída prevista até o próximo salário.
struct UpcomingPayment: Identifiable, Hashable, Sendable {
    enum Source: Hashable, Sendable { case commitment(UUID), card(UUID) }

    var source: Source
    var title: String
    var detail: String
    var amount: Decimal
    var date: Date

    var id: String { "\(source)-\(date.timeIntervalSince1970)" }
}

struct CategorySpend: Identifiable, Hashable, Sendable {
    var category: MoneyCategory
    var spent: Decimal
    var budget: Decimal?

    var id: MoneyCategory { category }
    var left: Decimal? { budget.map { $0 - spent } }
}

struct DaySpend: Identifiable, Hashable, Sendable {
    var date: Date
    var spent: Decimal
    var isFuture: Bool
    var id: Date { date }
}

struct BalancePoint: Identifiable, Hashable, Sendable {
    var date: Date
    var balance: Decimal
    var id: Date { date }
}

/// Mesma cobrança em três meses seguidos ou mais.
struct RepeatedCharge: Identifiable, Hashable, Sendable {
    var key: String
    var title: String
    var amount: Decimal
    var months: Int
    var category = MoneyCategory.other
    var id: String { key }
    /// Aluguel, luz, mercado e transporte se repetem porque a pessoa vive ali: perguntar se ainda usa não ajuda.
    var canBeForgotten: Bool { ![.home, .groceries, .restaurants, .transport].contains(category) }
}

/// Compra parcelada, lida de "Parcela 3/10" no extrato.
struct Installment: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var amount: Decimal
    var current: Int
    var total: Int
}

struct MonthFlow: Identifiable, Hashable, Sendable {
    var month: Date
    var income: Decimal
    var spent: Decimal
    var id: Date { month }
}

struct MonthWorth: Identifiable, Hashable, Sendable {
    var month: Date
    var value: Decimal
    var id: Date { month }
}

/// Todas as contas da Elinor, sempre a partir do que está salvo.
struct FinanceSummary: Sendable {
    let book: FinanceBook
    let now: Date
    let calendar: Calendar
    /// Só muda os textos que as contas geram ("Fatura", "fechada").
    let english: Bool

    init(book: FinanceBook, now: Date = .now, calendar: Calendar = .current, english: Bool = false) {
        self.book = book; self.now = now; self.calendar = calendar; self.english = english
    }

    private var today: Date { calendar.startOfDay(for: now) }

    // MARK: Saldo

    var checking: [MoneyAccount] { book.accounts.filter { $0.kind == .checking } }
    var cards: [MoneyAccount] { book.accounts.filter { $0.kind == .card } }
    var stored: [MoneyAccount] { book.accounts.filter { $0.kind == .savings || $0.kind == .investment } }
    var inAccount: Decimal { checking.reduce(0) { $0 + $1.balance } }

    // MARK: Livre até o salário

    /// O próximo dia de salário, sempre depois de hoje.
    var nextPayday: Date? { book.salary.flatMap { next(day: $0.day, after: today) } }

    /// Até quando olhar: o dia antes do salário ou, sem salário, 30 dias.
    var horizon: Date { nextPayday ?? calendar.date(byAdding: .day, value: 30, to: today)! }

    var upcoming: [UpcomingPayment] {
        let fixed = book.commitments.flatMap { item in
            dueDates(of: item, from: today, to: horizon).filter { !item.paid.contains(Self.dayKey($0, calendar)) }.map {
                UpcomingPayment(source: .commitment(item.id), title: item.title, detail: item.note, amount: item.amount, date: $0)
            }
        }
        return (fixed + cards.flatMap(cardPayments)).filter { $0.amount > 0 }.sorted { ($0.date, $0.title) < ($1.date, $1.title) }
    }

    var committed: Decimal { upcoming.reduce(0) { $0 + $1.amount } }

    /// Só existe quando dá para calcular: pelo menos uma conta com saldo e o dia do salário.
    var free: Decimal? { checking.isEmpty || nextPayday == nil ? nil : inAccount - committed }

    var freePerDay: Decimal? {
        guard let free, let payday = nextPayday, free > 0 else { return nil }
        let days = max(1, calendar.dateComponents([.day], from: today, to: payday).day ?? 1)
        var value = free / Decimal(days), rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .down)
        return rounded
    }

    /// Saldo de hoje descendo a cada compromisso.
    var projection: [BalancePoint] {
        guard !checking.isEmpty else { return [] }
        var balance = inAccount
        var points = [BalancePoint(date: today, balance: balance)]
        for payment in upcoming {
            balance -= payment.amount
            if points.last?.date == payment.date { points[points.count - 1].balance = balance }
            else { points.append(BalancePoint(date: payment.date, balance: balance)) }
        }
        if points.last?.date != horizon { points.append(BalancePoint(date: horizon, balance: balance)) }
        return points
    }

    // MARK: Gastos

    func spending(inMonthOf date: Date) -> [CategorySpend] {
        var totals: [MoneyCategory: Decimal] = [:]
        for item in book.transactions where item.category.isSpending && calendar.isDate(item.date, equalTo: date, toGranularity: .month) {
            totals[item.category, default: 0] -= item.amount
        }
        return MoneyCategory.spending.compactMap { category in
            let spent = max(0, totals[category] ?? 0)
            let budget = book.budgets[category]
            return spent == 0 && budget == nil ? nil : CategorySpend(category: category, spent: spent, budget: budget)
        }
        .sorted { ($1.spent, $0.category.rawValue) < ($0.spent, $1.category.rawValue) }
    }

    var spentThisMonth: Decimal { spending(inMonthOf: now).reduce(0) { $0 + $1.spent } }
    var monthlyBudget: Decimal? { book.budgets.isEmpty ? nil : book.budgets.values.reduce(0, +) }
    /// O gasto só das categorias que têm limite: é ele que se compara com `monthlyBudget`.
    func spentInPlan(inMonthOf date: Date) -> Decimal { spending(inMonthOf: date).filter { $0.budget != nil }.reduce(0) { $0 + $1.spent } }
    var spentToday: Decimal { spent(on: today) }

    func spent(on day: Date) -> Decimal {
        max(0, transactions(on: day).filter(\.category.isSpending).reduce(0) { $0 - $1.amount })
    }

    func transactions(on day: Date) -> [MoneyTransaction] {
        book.transactions.filter { calendar.isDate($0.date, inSameDayAs: day) }
    }

    /// Cinco semanas de segunda a domingo, terminando na semana atual.
    var fiveWeeks: [DaySpend] {
        var monday = calendar; monday.firstWeekday = 2
        guard let week = monday.dateInterval(of: .weekOfYear, for: today)?.start else { return [] }
        var totals: [Date: Decimal] = [:]
        for item in book.transactions where item.category.isSpending { totals[calendar.startOfDay(for: item.date), default: 0] -= item.amount }
        return (0..<35).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset - 28, to: week) else { return nil }
            return DaySpend(date: day, spent: max(0, totals[calendar.startOfDay(for: day)] ?? 0), isFuture: day > today)
        }
    }

    /// Cobranças do mesmo lugar, com valor parecido, em três meses seguidos ou mais,
    /// a última há no máximo 45 dias. Não diz se a pessoa usa ou não: isso o extrato não mostra.
    var repeatedCharges: [RepeatedCharge] { allRepeatedCharges.filter { !book.keptCharges.contains($0.key) } }

    /// Inclui as que a pessoa mandou manter. Parcela não entra: ela acaba sozinha.
    var allRepeatedCharges: [RepeatedCharge] {
        let spending = book.transactions.filter { $0.category.isSpending && $0.amount < 0 && Self.installment(in: $0.title) == nil }
        return Dictionary(grouping: spending) { MerchantKey.of($0.title) }.compactMap { key, items in
            guard !key.isEmpty, let last = items.max(by: { $0.date < $1.date }),
                  (calendar.dateComponents([.day], from: last.date, to: now).day ?? 99) <= 45 else { return nil }
            let similar = items.filter { abs($0.amount - last.amount) <= abs(last.amount) / 10 }
            // Mais de uma compra por mês é hábito, não assinatura.
            let byMonth = Dictionary(grouping: similar) { calendar.dateComponents([.year, .month], from: $0.date) }
            guard byMonth.values.allSatisfy({ $0.count == 1 }), items.count == similar.count else { return nil }
            var months = 0
            while let month = calendar.date(byAdding: .month, value: -months, to: last.date),
                  byMonth[calendar.dateComponents([.year, .month], from: month)] != nil { months += 1 }
            guard months >= 3 else { return nil }
            return RepeatedCharge(key: key, title: last.title, amount: -last.amount, months: months, category: last.category)
        }
        .sorted { ($1.amount, $0.key) < ($0.amount, $1.key) }
    }

    /// Parcelas ainda abertas, pela cobrança mais recente de cada compra.
    var installments: [Installment] {
        var latest: [String: (Date, Installment)] = [:]
        for item in book.transactions where item.amount < 0 {
            guard let found = Self.installment(in: item.title), (calendar.dateComponents([.day], from: item.date, to: now).day ?? 99) <= 45 else { continue }
            let key = "\(MerchantKey.of(found.name))|\(found.total)|\(item.accountID)"
            if let known = latest[key], known.0 >= item.date { continue }
            latest[key] = (item.date, Installment(id: key, title: found.name, amount: -item.amount, current: found.current, total: found.total))
        }
        return latest.values.map(\.1).filter { $0.current < $0.total }.sorted { ($1.amount, $0.id) < ($0.amount, $1.id) }
    }

    /// "Loja - Parcela 3/10" e "Loja parc 03 de 10". Só "3/10" não basta: pode ser uma data.
    static func installment(in title: String) -> (name: String, current: Int, total: Int)? {
        guard let match = title.firstMatch(of: /(?i)\bparc(?:ela)?\.?\s*(\d{1,2})\s*(?:\/|de)\s*(\d{1,2})\b/),
              let current = Int(match.1), let total = Int(match.2), current >= 1, total > 1, current <= total else { return nil }
        let name = title.replacingCharacters(in: match.range, with: "").trimmingCharacters(in: CharacterSet(charactersIn: " -–()*"))
        return (name.isEmpty ? title : name, current, total)
    }

    /// O que entrou e o que saiu nos últimos meses com lançamentos.
    func monthFlows(_ count: Int = 6) -> [MonthFlow] {
        (0..<count).reversed().compactMap { back in
            guard let date = calendar.date(byAdding: .month, value: -back, to: now), let month = calendar.dateInterval(of: .month, for: date)?.start else { return nil }
            let items = book.transactions.filter { calendar.isDate($0.date, equalTo: month, toGranularity: .month) }
            guard !items.isEmpty else { return nil }
            return MonthFlow(month: month, income: items.filter { $0.category == .income }.reduce(0) { $0 + $1.amount },
                             spent: spending(inMonthOf: month).reduce(0) { $0 + $1.spent })
        }
    }

    var netWorthHistory: [MonthWorth] {
        (book.netWorthByMonth ?? [:]).compactMap { key, value in
            let parts = key.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 2, let month = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: 1)) else { return nil }
            return MonthWorth(month: month, value: value)
        }
        .sorted { $0.month < $1.month }
    }

    /// Compras recentes que caíram em "Outros", uma por lugar.
    var uncategorized: [MoneyTransaction] {
        var seen = Set<String>()
        return book.transactions.filter {
            $0.category == .other && $0.amount < 0 && (calendar.dateComponents([.day], from: $0.date, to: now).day ?? 99) <= 35
                && book.rules[MerchantKey.of($0.title)] == nil && seen.insert(MerchantKey.of($0.title)).inserted
        }
    }

    // MARK: Datas

    static func dayKey(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Dia do mês com ajuste para meses curtos (31 vira 28, 29 ou 30).
    private func date(day: Int, inMonthOf reference: Date) -> Date? {
        guard let month = calendar.dateInterval(of: .month, for: reference)?.start,
              let length = calendar.range(of: .day, in: .month, for: month)?.count else { return nil }
        return calendar.date(byAdding: .day, value: min(max(day, 1), length) - 1, to: month)
    }

    private func next(day: Int, after reference: Date) -> Date? {
        guard let this = date(day: day, inMonthOf: reference) else { return nil }
        if this > reference { return this }
        return calendar.date(byAdding: .month, value: 1, to: reference).flatMap { date(day: day, inMonthOf: $0) }
    }

    /// Vencimentos em `[start, end)`.
    private func dueDates(of item: Commitment, from start: Date, to end: Date) -> [Date] {
        let first = calendar.startOfDay(for: item.firstDue)
        guard item.repeatsMonthly else { return first >= start && first < end ? [first] : [] }
        let day = calendar.component(.day, from: first)
        var month = calendar.dateInterval(of: .month, for: start)?.start ?? start
        var result: [Date] = []
        while month < end {
            if let due = date(day: day, inMonthOf: month), due >= start, due < end, due >= first { result.append(due) }
            guard let following = calendar.date(byAdding: .month, value: 1, to: month) else { break }
            month = following
        }
        return result
    }

    /// Faturas que vencem antes do salário, com o que já foi importado.
    private func cardPayments(_ card: MoneyAccount) -> [UpcomingPayment] {
        guard let closingDay = card.closingDay, let dueDay = card.dueDay else { return [] }
        return [-1, 0, 1].compactMap { offset -> UpcomingPayment? in
            guard let reference = calendar.date(byAdding: .month, value: offset, to: today),
                  let closing = date(day: closingDay, inMonthOf: reference),
                  let previousReference = calendar.date(byAdding: .month, value: -1, to: closing),
                  let previous = date(day: closingDay, inMonthOf: previousReference),
                  let due = next(day: dueDay, after: closing), due >= today, due < horizon else { return nil }
            let total = book.transactions.filter { $0.accountID == card.id && $0.category != .transfer && $0.date >= previous && $0.date < closing }
                .reduce(Decimal(0)) { $0 - $1.amount }
            let detail = closing > today ? "\(english ? "closes" : "fecha") \(Self.shortDay(closing, english: english))" : english ? "closed" : "fechada"
            return UpcomingPayment(source: .card(card.id), title: english ? "\(card.name) bill" : "Fatura \(card.name)", detail: detail, amount: total, date: due)
        }
    }

    static func shortDay(_ date: Date, english: Bool = false) -> String {
        if english { return date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "en_US"))) }
        return date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "pt_BR"))).replacingOccurrences(of: ".", with: "").replacingOccurrences(of: " de ", with: " ")
    }
}
