#if DEBUG
import Foundation

/// Finanças inventadas, só para ver as telas cheias no simulador e nos testes. Nunca entra no app de verdade.
nonisolated enum FinanceSample {
    static func book(_ now: Date = .now, calendar: Calendar = .current) -> FinanceBook {
        func day(_ ago: Int) -> Date { calendar.date(byAdding: .day, value: -ago, to: now) ?? now }
        let bank = MoneyAccount(name: "Nubank", balance: 4_620, updatedAt: now), second = MoneyAccount(name: "Itaú", balance: 2_638, updatedAt: day(1))
        let saved = MoneyAccount(name: "Reserva", kind: .savings, balance: 12_400, updatedAt: day(3)), invested = MoneyAccount(name: "Tesouro Selic", kind: .investment, balance: 18_950, updatedAt: day(6))
        var card = MoneyAccount(name: "Cartão Nubank", kind: .card, updatedAt: now); card.closingDay = 28; card.dueDay = 5
        var book = FinanceBook()
        book.accounts = [bank, second, saved, invested, card]
        var count = 0
        func add(_ ago: Int, _ title: String, _ amount: Decimal, _ category: MoneyCategory, _ account: UUID) {
            count += 1; book.transactions.append(MoneyTransaction(id: "exemplo-\(count)", accountID: account, date: day(ago), title: title, amount: amount, category: category))
        }
        for month in 0..<4 {
            let back = month * 30
            add(back + 22, "Salário", 6_500, .income, bank.id)
            add(back + 21, "Aluguel", -1_850, .home, bank.id)
            add(back + 20, "Condomínio", -420, .home, bank.id)
            add(back + 18, "Energia", Decimal(-168 - month * 9), .home, bank.id)
            add(back + 12, "Netflix", -44, .subscriptions, card.id)
            add(back + 12, "Spotify", -23, .subscriptions, card.id)
            add(back + 15, "Academia", -119, .health, card.id)
            add(back + 9, "Curso de inglês", -210, .education, card.id)
            add(back + 8, "Tênis Parcela \(5 - month)/10", -49, .shopping, card.id)
            for (ago, title, amount, category) in [(1, "Mercado Extra", -212, MoneyCategory.groceries), (6, "Pão de Açúcar", -168, .groceries), (13, "Feira", -74, .groceries), (0, "Padaria", -26, .restaurants), (3, "iFood", -58, .restaurants), (10, "Restaurante", -132, .restaurants), (2, "Uber", -31, .transport), (7, "Posto Shell", -190, .transport), (4, "Farmácia", -67, .health), (5, "Cinema", -54, .leisure), (16, "Livraria", -89, .shopping)] {
                add(back + ago, title, Decimal(amount - month * 7), category, card.id)
            }
        }
        book.commitments = [Commitment(title: "Internet", amount: 120, firstDue: day(-2)), Commitment(title: "Condomínio", amount: 420, firstDue: day(-4)), Commitment(title: "Energia", amount: 176, firstDue: day(-6)), Commitment(title: "IPVA", amount: 640, firstDue: day(-19), repeatsMonthly: false)]
        book.salary = Salary(amount: 6_500, day: 5)
        book.budgets = [.groceries: 900, .restaurants: 400, .transport: 350, .leisure: 200]
        book.goals = [MoneyGoal(name: "Viagem de janeiro", target: 6_000, saved: 4_150), MoneyGoal(name: "Notebook novo", target: 9_000, saved: 2_300)]
        var worth: [String: Decimal] = [:]
        for (back, value) in [Decimal(38_608), 36_900, 35_240, 34_100, 31_850, 30_400].enumerated() {
            if let month = calendar.date(byAdding: .month, value: -back, to: now) { worth[String(FinanceSummary.dayKey(month, calendar).prefix(7))] = value }
        }
        book.netWorthByMonth = worth
        return book
    }
}
#endif
