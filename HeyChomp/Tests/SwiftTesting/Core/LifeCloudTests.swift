import Foundation
import Testing

extension LogicTests {
  @Suite @MainActor struct LifeCloudTests {
    @MainActor final class Device {
      let folder: URL, finance: FinanceViewModel, journal: JournalViewModel, focus: AssistantViewModel, life: CloudLife, cloud: LifeCloud
      var stopped = 0, isOn = true, time = Date(timeIntervalSince1970: 1_790_000_000)
      init(_ store: FakeCloud, at place: URL? = nil, defaults given: UserDefaults? = nil) {
        folder = place ?? FileManager.default.temporaryDirectory.appendingPathComponent("vida-\(UUID())")
        let defaults = given ?? UserDefaults(suiteName: "vida-\(UUID())")!
        finance = FinanceViewModel(url: folder.appendingPathComponent("finance.json")); journal = JournalViewModel(url: folder.appendingPathComponent("journal.json"))
        let clock = Clock(); self.clock = clock
        focus = AssistantViewModel(defaults: defaults, now: { clock.time }, schedulesTimer: false)
        life = CloudLife(store: store, url: folder.appendingPathComponent("vida.json"), defaults: defaults)
        cloud = LifeCloud(life: life, finance: finance, journal: journal, focus: focus)
        life.isOn = { [weak self] in self?.isOn == true }
        life.onErased = { [weak self] in self?.stopped += 1; self?.isOn = false }
      }
      final class Clock { var time = Date.now }
      let clock: Clock
    }
    private func settle(_ devices: Device...) async { for _ in 0..<3 { for device in devices { await device.life.sync() } } }
    private let account = MoneyAccount(name: "Nubank", balance: 100, updatedAt: Date(timeIntervalSince1970: 1_790_000_000))
    private func spending(_ id: String, _ amount: Decimal, _ account: MoneyAccount) -> MoneyTransaction { MoneyTransaction(id: id, accountID: account.id, date: Date(timeIntervalSince1970: 1_790_000_000), title: id, amount: amount, category: .groceries) }

    @Test("Finanças feitas nos dois aparelhos se somam, e nada volta a ser mandado")
    func money() async {
      let store = FakeCloud(), a = Device(store), b = Device(store)
      a.finance.change { $0.accounts = [account]; $0.transactions = [spending("um", -10.55, account)]; $0.salary = Salary(amount: 5000, day: 5); $0.budgets[.groceries] = 800; $0.rules["mercado"] = .groceries }
      b.finance.change { $0.commitments = [Commitment(title: "Internet", amount: 120, firstDue: Date(timeIntervalSince1970: 1_790_100_000), paid: ["2026-10-01", "2026-11-01", "2026-12-01"])]; $0.keptCharges = ["netflix"] }
      await settle(a, b)
      #expect(a.finance.book.commitments == b.finance.book.commitments && a.finance.book.commitments.count == 1 && b.finance.book.accounts == [account] && b.finance.book.transactions == a.finance.book.transactions)
      #expect(b.finance.book.salary?.day == 5 && b.finance.book.budgets[.groceries] == 800 && b.finance.book.rules["mercado"] == .groceries && a.finance.book.keptCharges == ["netflix"])
      let before = try? await store.changes(since: nil).token
      await settle(a, b)
      #expect(try! await store.changes(since: nil).token == before && a.life.memory.outbox.isEmpty && b.life.memory.outbox.isEmpty)
    }

    @Test("Apagar em um apaga nos dois, e a edição ganha de um apagamento ao mesmo tempo")
    func deletes() async {
      let store = FakeCloud(), a = Device(store), b = Device(store)
      a.finance.change { $0.accounts = [account]; $0.transactions = [spending("um", -1, account), spending("dois", -2, account), spending("três", -3, account)] }
      await settle(a, b)
      a.finance.change { $0.transactions.removeAll { $0.id == "um" || $0.id == "dois" } }
      b.finance.change { $0.transactions[$0.transactions.firstIndex { $0.id == "dois" }!].category = .leisure }
      await settle(a, b)
      #expect(Set(a.finance.book.transactions.map(\.id)) == ["dois", "três"] && a.finance.book.transactions.first { $0.id == "dois" }?.category == .leisure)
      #expect(Set(b.finance.book.transactions) == Set(a.finance.book.transactions))
    }

    @Test("Uma parcela marcada em cada aparelho: as duas ficam pagas")
    func paid() async {
      let store = FakeCloud(), a = Device(store), b = Device(store)
      a.finance.change { $0.commitments = [Commitment(title: "Luz", amount: 90, firstDue: .now, paid: ["2026-10-10"])] }
      await settle(a, b)
      a.finance.change { $0.commitments[0].paid.insert("2026-11-10") }; b.finance.change { $0.commitments[0].paid.insert("2026-12-10") }
      await settle(a, b)
      #expect(a.finance.book.commitments[0].paid == ["2026-10-10", "2026-11-10", "2026-12-10"] && b.finance.book.commitments == a.finance.book.commitments)
    }

    @Test("O diário anda junto, inclusive quando a linha muda de mês")
    func journal() async {
      let store = FakeCloud(), a = Device(store), b = Device(store)
      a.journal.add("ligar para o banco", kind: .task, day: Date(timeIntervalSince1970: 1_780_000_000)); b.journal.add("ideia", kind: .note)
      await settle(a, b)
      #expect(Set(a.journal.lines.map(\.text)) == ["ligar para o banco", "ideia"] && Set(b.journal.lines) == Set(a.journal.lines))
      let id = b.journal.lines.first { $0.kind == .task }!.id
      b.journal.bringToToday(id); b.journal.toggle(id)
      await settle(a, b)
      #expect(a.journal.lines.filter { $0.id == id }.count == 1 && a.journal.lines.first { $0.id == id }?.done == true && Set(b.journal.lines) == Set(a.journal.lines))
      a.journal.remove(id)
      await settle(a, b)
      #expect(b.journal.lines.map(\.text) == ["ideia"])
    }

    @Test("O foco soma os minutos dos dois, uma vez só, e mostra o que está rodando no outro")
    func focus() async {
      let store = FakeCloud(), a = Device(store), b = Device(store)
      for device in [a, b] {
        device.focus.startFocusSession(minutes: 25, autoBreak: false)
        device.clock.time += 25 * 60 + 1; device.focus.refresh()
      }
      await settle(a, b)
      let today = { (device: Device) in device.focus.focusLog.lastDays(2, until: device.clock.time).reduce(0) { $0 + $1.minutes } }
      #expect(today(a) == 50 && today(b) == 50 && a.focus.focusLog.minutes.values.reduce(0, +) == 25)
      a.focus.startFocusSession(minutes: 50)
      await settle(a, b)
      #expect(b.focus.phoneFocus?.minutes == 50 && b.focus.phoneFocus?.ends != nil && a.focus.phoneFocus == nil)
      a.focus.togglePomodoro(); await settle(a, b)
      #expect(b.focus.phoneFocus?.ends == nil && b.focus.phoneFocus?.left != nil)
      let same = a.focus.shared; a.clock.time += 60
      #expect(a.focus.shared == same)
      a.focus.resetPomodoro(); await settle(a, b)
      #expect(b.focus.phoneFocus == nil && today(b) == 50)
    }

    @Test("Arquivo perdido em um aparelho volta do iCloud em vez de apagar tudo")
    func lost() async throws {
      let store = FakeCloud(), defaults = UserDefaults(suiteName: "vida-\(UUID())")!, a = Device(store, defaults: defaults), b = Device(store)
      a.finance.change { $0.accounts = [account] }; a.journal.add("oi", kind: .note)
      await settle(a, b)
      try FileManager.default.removeItem(at: a.folder.appendingPathComponent("finance.json"))
      try Data("lixo".utf8).write(to: a.folder.appendingPathComponent("journal.json"))
      let again = Device(store, at: a.folder, defaults: defaults)
      await settle(again, b)
      #expect(again.finance.book.accounts == [account] && b.finance.book.accounts == [account] && again.journal.lines.map(\.text) == ["oi"] && b.journal.lines.count == 1)
    }

    @Test("Apagar do iCloud em um aparelho para o outro, sem tirar nada dele")
    func erased() async throws {
      let store = FakeCloud(), a = Device(store), b = Device(store)
      a.finance.change { $0.accounts = [account] }
      await settle(a, b)
      try await store.erase()
      await b.life.sync()
      #expect(b.stopped == 1 && b.finance.book.accounts == [account] && b.life.base.isEmpty)
    }

    @Test("O outro aparelho salva primeiro: tenta de novo e junta")
    func conflict() async {
      let store = FakeCloud(), a = Device(store), b = Device(store)
      await settle(a, b)
      a.finance.change { $0.accounts = [account] }; b.finance.change { $0.accounts = [MoneyAccount(name: "Inter", balance: 7, updatedAt: .now)] }
      store.beforeSave = { await b.life.sync() }
      await a.life.sync(); await settle(a, b)
      #expect(Set(a.finance.book.accounts.map(\.name)) == ["Nubank", "Inter"] && Set(b.finance.book.accounts) == Set(a.finance.book.accounts))
    }

    @Test("O retrato do Mac só vai de novo quando muda, na hora se alguém começou a trabalhar")
    func board() async throws {
      let store = FakeCloud(), a = Device(store), b = Device(store)
      var now = Date(timeIntervalSince1970: 1_790_000_000), running: [CloudBoard.Row] = [], asked = 1
      a.cloud.board = { CloudBoard(mac: "Mac", date: now, awake: false, asked: asked, handed: 0, delivered: [], running: running, latest: [], routines: [], people: [], bots: []) }
      await settle(a, b)
      let first = try #require(LifeBook.board(b.life.base))
      now += 60; asked = 2; await settle(a, b)
      #expect(LifeBook.board(b.life.base) == first)
      running = [.init(id: "1", who: "ada", name: "Ada", text: "revisar")]; await settle(a, b)
      #expect(LifeBook.board(b.life.base)?.running.first?.who == "ada" && LifeBook.board(b.life.base)?.asked == 2)
      now += 400; asked = 3; await settle(a, b)
      #expect(LifeBook.board(b.life.base)?.asked == 3)
    }
  }
}
