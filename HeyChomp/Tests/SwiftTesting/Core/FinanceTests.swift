import Foundation
import Testing

extension LogicTests {
    @MainActor @Suite(.tags(.interactions)) struct FinanceTests {
        private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("finance-\(UUID().uuidString)") }
        private let now = Date(timeIntervalSince1970: 1_797_000_000)

        @Test("G36.01 finance: accounts, bills and goals survive a restart, private to this user")
        func persistence() throws {
            let root = folder(), url = root.appendingPathComponent("Finance/finance.json")
            defer { try? FileManager.default.removeItem(at: root) }
            let model = FinanceViewModel(url: url, now: { now })
            #expect(model.book.isEmpty)
            model.change { $0.accounts.append(MoneyAccount(name: "Banco", balance: 3000, updatedAt: now)); $0.goals = [MoneyGoal(name: "Viagem", target: 8000, saved: 2000)] }
            let again = FinanceViewModel(url: url, now: { now })
            #expect(again.book == model.book)
            #expect(again.book.goals?.first?.progress == 0.25)
            #expect(again.book.netWorthByMonth?.values.map { $0 } == [3000])
            #expect(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int == 0o600)
        }

        @Test("G36.02 finance: an unreadable file is kept aside instead of being overwritten")
        func unreadable() throws {
            let root = folder(), url = root.appendingPathComponent("finance.json")
            defer { try? FileManager.default.removeItem(at: root) }
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try Data("broken".utf8).write(to: url)
            let model = FinanceViewModel(url: url, now: { now })
            model.change { $0.salary = Salary(amount: 10, day: 5) }
            let copy = try #require(try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).first { $0.lastPathComponent.contains("unreadable") })
            #expect(try String(contentsOf: copy, encoding: .utf8) == "broken")
        }

        @Test("G36.03 finance: a statement enters once, installments are not subscriptions and free money discounts only what is due")
        func statement() throws {
            let root = folder(); defer { try? FileManager.default.removeItem(at: root) }
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let file = root.appendingPathComponent("extrato.csv")
            try "Data,Valor,Descrição\n10/12/2026,-230.00,Loja Azul - Parcela 3/10\n11/12/2026,-50.00,Supermercado Bom\n".write(to: file, atomically: true, encoding: .utf8)
            let model = FinanceViewModel(url: root.appendingPathComponent("finance.json"), now: { now })
            let parsed = try model.readStatement(file)
            let account = MoneyAccount(name: "Banco", balance: 1000, updatedAt: now)
            var added = [Int]()
            model.change { $0.accounts = [account]; added.append($0.add(parsed, to: account.id)); added.append($0.add(parsed, to: account.id)) }
            #expect(added == [2, 0])
            let day = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 12)))
            model.change { $0.salary = Salary(amount: 5000, day: 5); $0.commitments = [Commitment(title: "Luz", amount: 200, firstDue: day.addingTimeInterval(86_400 * 3))] }
            let summary = FinanceSummary(book: model.book, now: day)
            #expect(summary.installments.map(\.title) == ["Loja Azul"] && summary.allRepeatedCharges.isEmpty)
            #expect(summary.free == 800)
        }

        @Test("G36.03b finance: rent repeats but is never asked about as something forgotten")
        func rent() {
            #expect(!RepeatedCharge(key: "aluguel", title: "Aluguel", amount: 1450, months: 6, category: .home).canBeForgotten)
            #expect(RepeatedCharge(key: "filmes", title: "Filmes", amount: 44, months: 6, category: .subscriptions).canBeForgotten)
            #expect(!RepeatedCharge(key: "mercado", title: "Mercado", amount: 212, months: 4, category: .groceries).canBeForgotten)
        }

        @Test("G36.03c finance: the limit is compared only with the categories that have one")
        func plan() {
            let account = UUID(), now = Date(timeIntervalSince1970: 1_800_000_000)
            var book = FinanceBook(); book.budgets = [.groceries: 900]
            book.transactions = [MoneyTransaction(id: "a", accountID: account, date: now, title: "Aluguel", amount: -1850, category: .home), MoneyTransaction(id: "b", accountID: account, date: now, title: "Mercado", amount: -300, category: .groceries)]
            let summary = FinanceSummary(book: book, now: now)
            #expect(summary.spentThisMonth == 2150 && summary.spentInPlan(inMonthOf: now) == 300 && summary.monthlyBudget == 900)
        }

        @Test("G36.04 journal: open tasks stay as leftovers until done or brought to today")
        func journal() throws {
            let root = folder(), url = root.appendingPathComponent("journal.json")
            defer { try? FileManager.default.removeItem(at: root) }
            let model = JournalViewModel(url: url)
            model.add("  ", kind: .note)
            model.add("Pagar a luz", kind: .task, day: .now.addingTimeInterval(-3 * 86_400))
            model.add("Boa conversa", kind: .note)
            #expect(model.lines.count == 2 && model.leftovers().map(\.text) == ["Pagar a luz"])
            let id = try #require(model.leftovers().first?.id)
            model.bringToToday(id)
            #expect(model.leftovers().isEmpty && model.lines(on: .now).count == 2)
            model.toggle(id)
            #expect(JournalViewModel(url: url).lines.first { $0.id == id }?.done == true)
        }

        @Test("G36.05 Toni's links: text is encoded, empty requests open nothing and calls need a number")
        func links() {
            #expect(AssistantLinks.place(" ") == nil)
            #expect(AssistantLinks.place("Bar & Café 1+1")?.absoluteString == "https://maps.apple.com/?q=Bar%20%26%20Caf%C3%A9%201%2B1")
            #expect(AssistantLinks.whatsApp("Oi", phone: "+55 (81) 9999-0000")?.absoluteString == "https://wa.me/558199990000?text=Oi")
            #expect(AssistantLinks.whatsApp("") == nil)
            #expect(AssistantLinks.call("ab") == nil && AssistantLinks.call("+55 81 3333")?.absoluteString == "tel:+55813333")
        }

        @Test("G36.06 focus by day: only a finished session counts, on the day it ended, and it survives a restart")
        func focusLog() throws {
            let suite = FileManager.default.temporaryDirectory.path + "/HeyChompTests-focus-log-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            var time = now
            let model = AssistantViewModel(defaults: defaults, now: { time }, schedulesTimer: false)
            model.startFocusSession()
            time += 60; model.refresh()
            #expect(model.focusLog.minutes.isEmpty)
            time += Double(model.focusMinutes) * 60; model.refresh()
            #expect(model.focusLog.lastDays(1, until: now).first?.minutes == model.focusMinutes)
            #expect(AssistantViewModel(defaults: defaults, now: { time }, schedulesTimer: false).focusLog == model.focusLog)
        }
    }
}
