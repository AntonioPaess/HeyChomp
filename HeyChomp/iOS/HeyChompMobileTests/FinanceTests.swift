import Foundation
import Testing
@testable import HeyChompMobile

private let calendar: Calendar = {
    var value = Calendar(identifier: .gregorian)
    value.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
    return value
}()

private func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

@Suite("Finanças")
struct FinanceTests {
    private func book() -> FinanceBook {
        var book = FinanceBook()
        book.accounts = [MoneyAccount(name: "Banco", balance: 3000, updatedAt: day(2026, 12, 10))]
        book.salary = Salary(amount: 5000, day: 5)
        book.commitments = [Commitment(title: "Aluguel", amount: 1200, firstDue: day(2026, 1, 15)), Commitment(title: "Curso", amount: 300, firstDue: day(2026, 12, 20), repeatsMonthly: false),
                            Commitment(title: "Depois", amount: 999, firstDue: day(2027, 1, 5))]
        return book
    }

    @Test("Livre até o salário desconta só o que vence antes dele")
    func free() {
        let summary = FinanceSummary(book: book(), now: day(2026, 12, 10), calendar: calendar)
        #expect(summary.nextPayday == calendar.startOfDay(for: day(2027, 1, 5)))
        #expect(summary.upcoming.map(\.title) == ["Aluguel", "Curso"])
        #expect(summary.free == 1500)
        // 26 dias até 5 de janeiro.
        #expect(summary.freePerDay == 57)
        #expect(summary.projection.last?.balance == 1500)
    }

    @Test("Conta paga sai da lista")
    func paid() {
        var value = book()
        value.commitments[0].paid.insert("2026-12-15")
        #expect(FinanceSummary(book: value, now: day(2026, 12, 10), calendar: calendar).free == 2700)
    }

    @Test("Sem salário ou sem saldo não existe valor livre")
    func missing() {
        var value = book(); value.salary = nil
        #expect(FinanceSummary(book: value, now: day(2026, 12, 10), calendar: calendar).free == nil)
        value = book(); value.accounts = []
        #expect(FinanceSummary(book: value, now: day(2026, 12, 10), calendar: calendar).free == nil)
    }

    @Test("Parcela é lida do extrato e não vira assinatura")
    func installments() {
        var value = FinanceBook()
        let card = MoneyAccount(name: "Cartão", kind: .card, updatedAt: day(2026, 12, 10))
        value.accounts = [card]
        for (month, part) in [(10, 3), (11, 4), (12, 5)] {
            value.transactions.append(MoneyTransaction(id: "\(month)", accountID: card.id, date: day(2026, month, 4), title: "Loja Azul - Parcela \(part)/10", amount: -230, category: .shopping))
        }
        let summary = FinanceSummary(book: value, now: day(2026, 12, 10), calendar: calendar)
        #expect(summary.installments.map(\.title) == ["Loja Azul"])
        #expect(summary.installments.first?.current == 5 && summary.installments.first?.total == 10)
        #expect(summary.allRepeatedCharges.isEmpty)
        #expect(FinanceSummary.installment(in: "Loja 03/10") == nil)
        #expect(FinanceSummary.installment(in: "Loja parc 12/10") == nil)
    }

    @Test("Patrimônio guarda um valor por mês e não soma cartão")
    func netWorth() throws {
        var value = book()
        value.accounts.append(MoneyAccount(name: "Reserva", kind: .savings, balance: 500, updatedAt: day(2026, 12, 10)))
        value.accounts.append(MoneyAccount(name: "Cartão", kind: .card, balance: 900, updatedAt: day(2026, 12, 10)))
        value.recordNetWorth(on: day(2026, 11, 30), calendar: calendar)
        value.accounts[0].balance = 4000
        value.recordNetWorth(on: day(2026, 12, 1), calendar: calendar); value.recordNetWorth(on: day(2026, 12, 9), calendar: calendar)
        #expect(FinanceSummary(book: value, now: day(2026, 12, 10), calendar: calendar).netWorthHistory.map(\.value) == [3500, 4500])
        #expect(try JSONDecoder().decode(FinanceBook.self, from: JSONEncoder().encode(value)) == value)
    }

    @Test("Entradas e saídas por mês ignoram transferência")
    func flows() {
        var value = book(); let id = value.accounts[0].id
        value.transactions = [
            MoneyTransaction(id: "a", accountID: id, date: day(2026, 12, 5), title: "Salário", amount: 5000, category: .income),
            MoneyTransaction(id: "b", accountID: id, date: day(2026, 12, 6), title: "Mercado", amount: -200, category: .groceries),
            MoneyTransaction(id: "c", accountID: id, date: day(2026, 12, 7), title: "Aplicação", amount: -1000, category: .transfer),
        ]
        let flows = FinanceSummary(book: value, now: day(2026, 12, 10), calendar: calendar).monthFlows()
        #expect(flows.count == 1 && flows.first?.income == 5000 && flows.first?.spent == 200)
    }

    @Test("Dia 31 cai no último dia dos meses curtos")
    func shortMonth() {
        var value = FinanceBook(); value.salary = Salary(amount: 1, day: 31)
        #expect(FinanceSummary(book: value, now: day(2027, 2, 3), calendar: calendar).nextPayday == calendar.startOfDay(for: day(2027, 2, 28)))
    }

    @Test("Fatura soma o ciclo fechado e o pagamento dela não conta como gasto")
    func card() {
        var value = book(); value.commitments = []
        let card = MoneyAccount(name: "Cartão", kind: .card, updatedAt: day(2026, 12, 1), closingDay: 8, dueDay: 15)
        value.accounts.append(card)
        func item(_ id: String, _ date: Date, _ amount: Decimal, _ category: MoneyCategory) -> MoneyTransaction { .init(id: id, accountID: card.id, date: date, title: id, amount: amount, category: category) }
        value.transactions = [item("a", day(2026, 11, 20), -100, .groceries), item("b", day(2026, 12, 7), -50, .health), item("c", day(2026, 12, 9), -900, .shopping), item("d", day(2026, 12, 2), 400, .transfer)]
        let upcoming = FinanceSummary(book: value, now: day(2026, 12, 10), calendar: calendar).upcoming
        #expect(upcoming.count == 1)
        #expect(upcoming.first?.amount == 150)
        #expect(upcoming.first?.date == calendar.startOfDay(for: day(2026, 12, 15)))
    }

    @Test("Lê valores brasileiros e internacionais", arguments: [("1.234,56", "1234.56"), ("1234.56", "1234.56"), ("R$ 90", "90"), ("-12,5", "-12.5"), ("1.234", "1234"), ("1,234.50", "1234.50")])
    func money(_ text: String, _ expected: String) { #expect(Money.parse(text) == Decimal(string: expected)) }

    @Test("Texto sem número não vira valor") func noMoney() { #expect(Money.parse("abc") == nil) }

    @Test("OFX entra uma vez só, com saldo e compras repetidas do mesmo dia")
    func ofx() throws {
        let text = """
        <OFX><FI><ORG>Banco Teste</FI><BANKTRANLIST>
        <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20261201120000[-3:BRT]<TRNAMT>-45.90<FITID>1<MEMO>IFOOD *LANCHES</STMTTRN>
        <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20261202<TRNAMT>-4.50<MEMO>METRO SP</STMTTRN>
        <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20261202<TRNAMT>-4.50<MEMO>METRO SP</STMTTRN>
        </BANKTRANLIST><LEDGERBAL><BALAMT>1234.56<DTASOF>20261203</LEDGERBAL></OFX>
        """
        let statement = try StatementParser.parse(Data(text.utf8), calendar: calendar)
        #expect(statement.bankName == "Banco Teste")
        #expect(statement.balance == Decimal(string: "1234.56"))
        var value = FinanceBook()
        let account = MoneyAccount(name: "A", updatedAt: day(2026, 12, 1))
        value.accounts = [account]
        #expect(value.add(statement, to: account.id, calendar: calendar) == 3)
        #expect(value.add(statement, to: account.id, calendar: calendar) == 0)
        #expect(value.accounts[0].balance == Decimal(string: "1234.56"))
        #expect(value.transactions.first { $0.title.hasPrefix("IFOOD") }?.category == .restaurants)
    }

    @Test("CSV de conta e de cartão, com cabeçalho no meio e aspas")
    func csv() throws {
        let account = try StatementParser.parse(Data("Extrato de Alex\nData;Descrição;Valor\n03/12/2026;\"Mercado; Centro\";-1.234,56\n04/12/2026;Salário;5.000,00".utf8), calendar: calendar)
        #expect(account.lines.map(\.amount) == [Decimal(string: "-1234.56")!, 5000])
        #expect(account.lines[0].title == "Mercado; Centro")
        let card = try StatementParser.parse(Data("date,title,amount\n2026-12-03,Netflix,39.9".utf8), calendar: calendar)
        #expect(card.isCard)
        #expect(card.lines[0].amount == Decimal(string: "-39.9"))
    }

    @Test("Arquivo estranho dá erro claro")
    func badFile() {
        #expect(throws: StatementError.unknownFormat) { try StatementParser.parse(Data("oi\ntudo bem".utf8), calendar: calendar) }
        #expect(throws: StatementError.empty) { try StatementParser.parse(Data("Data;Descrição;Valor".utf8), calendar: calendar) }
    }

    @Test("Cobrança repetida exige três meses seguidos, uma por mês")
    func repeated() {
        var value = FinanceBook(); let id = UUID()
        func item(_ title: String, _ date: Date, _ amount: Decimal) -> MoneyTransaction { .init(id: "\(title)\(date)", accountID: id, date: date, title: title, amount: amount, category: .other) }
        value.transactions = [item("Netflix", day(2026, 10, 5), -40), item("Netflix", day(2026, 11, 5), -40), item("Netflix", day(2026, 12, 5), -42),
                              item("Padaria", day(2026, 10, 5), -10), item("Padaria", day(2026, 11, 5), -10), item("Padaria", day(2026, 12, 5), -10), item("Padaria", day(2026, 12, 6), -10),
                              item("Curso", day(2026, 11, 5), -90), item("Curso", day(2026, 12, 5), -90)]
        #expect(FinanceSummary(book: value, now: day(2026, 12, 10), calendar: calendar).repeatedCharges.map(\.title) == ["Netflix"])
        value.keptCharges = ["netflix"]
        #expect(FinanceSummary(book: value, now: day(2026, 12, 10), calendar: calendar).repeatedCharges.isEmpty)
    }

    @Test("Corrigir a categoria vale para trás e para a frente")
    func rule() {
        var value = FinanceBook(); let account = MoneyAccount(name: "A", updatedAt: day(2026, 12, 1)); value.accounts = [account]
        value.add(ParsedStatement(lines: [.init(date: day(2026, 12, 1), title: "Loja X 01/03", amount: -10)]), to: account.id, calendar: calendar)
        value.setCategory(.leisure, for: "Loja X 01/03")
        value.add(ParsedStatement(lines: [.init(date: day(2026, 12, 2), title: "Loja X 02/03", amount: -10)]), to: account.id, calendar: calendar)
        #expect(value.transactions.allSatisfy { $0.category == .leisure })
    }
}
