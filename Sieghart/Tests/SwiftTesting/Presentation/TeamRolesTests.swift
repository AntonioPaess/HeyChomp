import Foundation
import Testing

extension LogicTests {
    @Suite(.tags(.engine)) @MainActor struct TeamRolesTests {
        @Test("G33.71 a Elinor recebe as finanças salvas, com os totais já calculados")
        func finance() throws {
            #expect(CompanionSpecialistTools.finance(FinanceBook()).contains("has not added"))
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: "America/Recife"))
            let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 12)))
            let account = MoneyAccount(name: "Conta", balance: 1_000, updatedAt: now)
            var book = FinanceBook()
            book.accounts = [account]
            book.salary = Salary(amount: 3_000, day: 30)
            book.commitments = [Commitment(title: "Luz", amount: 200, firstDue: try #require(calendar.date(byAdding: .day, value: 2, to: now)))]
            book.transactions = [MoneyTransaction(id: "1", accountID: account.id, date: now, title: "Mercado", amount: -50, category: .groceries)]
            let text = CompanionSpecialistTools.finance(book, now: now, calendar: calendar)
            #expect(text.contains("Free until payday, after upcoming bills: \(Money.text(800, cents: true))"))
            #expect(text.contains("Spent today: \(Money.text(50, cents: true))"))
            #expect(text.contains("To pay 2026-12-26: Luz"))
        }

        @Test("G33.72 cada um com o seu papel, e arquivo pode ser pedido ao Gantt")
        func roles() {
            let sig = CompanionSpecialistInstructions.make(.sig)
            #expect(sig.contains("email and files to Gantt") && sig.contains("money to Elinor") && sig.contains("health to Rita"))
            #expect(CompanionSpecialistInstructions.make(.elinor).contains("never pay"))
            #expect(CompanionSpecialistInstructions.make(.gantt).contains("journal"))
            #expect(CompanionSpecialistTools.authorizedFile("notas.txt", request: "Gantt, resuma notas.txt"))
        }

        @Test("G33.73 recursos guardados ficam escondidos com o app no padrão")
        func parked() throws {
            let defaults = try #require(UserDefaults(suiteName: FileManager.default.temporaryDirectory.path + "/HeyChompTests-parked-\(UUID().uuidString)"))
            #expect(!ParkedFeatures.visible)
            let preferences = CompanionPreferences(defaults: defaults)
            #expect(!preferences.impactsEnabled)
        }
    }
}
