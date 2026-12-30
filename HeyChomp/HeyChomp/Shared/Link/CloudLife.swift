import Foundation

/// Uma linha do diário, igual nos dois aparelhos.
struct CloudNote: Codable, Equatable, Sendable, Identifiable {
    enum State: String, Codable, Sendable { case open, done, migrated }
    var id: UUID
    /// task, event ou note.
    var kind: String
    var text: String
    var day: Date
    var state: State
}

/// Uma sessão de foco em andamento em outro aparelho.
struct CloudFocus: Codable, Hashable, Sendable {
    /// "Mac" ou "iPhone".
    var on: String
    var start: Date
    /// Vazio enquanto está pausada.
    var ends: Date?
    var left: TimeInterval?
    var minutes: Int
}

/// Finanças, diário e foco em pedaços pequenos com nome fixo. Dois aparelhos mexendo em coisas
/// diferentes se somam, em vez de um arquivo inteiro passar por cima do outro.
enum LifeBook {
    typealias Entries = [String: Data]
    private static let account = "conta/", spending = "gasto/", bill = "pagar/", goal = "meta/", salary = "salario", budget = "limite/", rule = "regra/", kept = "manter/", worth = "patrimonio/", note = "nota/"
    static let focus = "foco/", now = "agora/", board = "mac/"

    /// Sempre os mesmos bytes para o mesmo valor: é assim que se sabe se algo mudou.
    static func pack(_ value: some Encodable) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(value)) ?? Data()
    }
    static func open<Value: Decodable>(_ type: Value.Type, _ data: Data) -> Value? { try? JSONDecoder().decode(type, from: data) }

    /// `Set` sai em ordem qualquer: aqui os vencimentos pagos vão ordenados.
    private struct Bill: Codable {
        var id: UUID, title: String, amount: Decimal, firstDue: Date, repeatsMonthly: Bool, note: String, paid: [String]
        init(_ item: Commitment) { id = item.id; title = item.title; amount = item.amount; firstDue = item.firstDue; repeatsMonthly = item.repeatsMonthly; note = item.note; paid = item.paid.sorted() }
        var plain: Commitment { Commitment(id: id, title: title, amount: amount, firstDue: firstDue, repeatsMonthly: repeatsMonthly, note: note, paid: Set(paid)) }
    }

    // MARK: Finanças

    static func entries(_ book: FinanceBook) -> Entries {
        var all: Entries = [:]
        for item in book.accounts { all[account + item.id.uuidString] = pack(item) }
        for item in book.transactions { all[spending + item.id] = pack(item) }
        for item in book.commitments { all[bill + item.id.uuidString] = pack(Bill(item)) }
        for item in book.goals ?? [] { all[goal + item.id.uuidString] = pack(item) }
        if let value = book.salary { all[salary] = pack(value) }
        for (key, value) in book.budgets { all[budget + key.rawValue] = pack(value) }
        for (key, value) in book.rules { all[rule + key] = pack(value) }
        for key in book.keptCharges { all[kept + key] = pack(true) }
        for (key, value) in book.netWorthByMonth ?? [:] { all[worth + key] = pack(value) }
        return all
    }

    /// Mantém a ordem que a pessoa já via; o que é novo entra no fim.
    static func book(_ all: Entries, after old: FinanceBook) -> FinanceBook {
        var book = FinanceBook()
        book.accounts = list(all, account, old.accounts.map(\.id.uuidString)) { open(MoneyAccount.self, $0) } by: { $0.name < $1.name }
        book.transactions = list(all, spending, old.transactions.map(\.id)) { open(MoneyTransaction.self, $0) } by: { ($0.date, $0.id) < ($1.date, $1.id) }
        book.commitments = list(all, bill, old.commitments.map(\.id.uuidString)) { open(Bill.self, $0)?.plain } by: { $0.firstDue < $1.firstDue }
        let goals = list(all, goal, (old.goals ?? []).map(\.id.uuidString)) { open(MoneyGoal.self, $0) } by: { $0.name < $1.name }
        book.goals = goals.isEmpty && old.goals == nil ? nil : goals
        book.salary = all[salary].flatMap { open(Salary.self, $0) }
        for (key, data) in some(all, budget) { if let key = MoneyCategory(rawValue: key), let value = open(Decimal.self, data) { book.budgets[key] = value } }
        for (key, data) in some(all, rule) { if let value = open(MoneyCategory.self, data) { book.rules[key] = value } }
        book.keptCharges = Set(some(all, kept).map(\.0))
        let worths = some(all, worth).compactMap { key, data in open(Decimal.self, data).map { (key, $0) } }
        book.netWorthByMonth = worths.isEmpty && old.netWorthByMonth == nil ? nil : Dictionary(uniqueKeysWithValues: worths)
        return book
    }

    // MARK: Diário

    static func entries(_ notes: [CloudNote]) -> Entries { Dictionary(notes.map { (note + $0.id.uuidString, pack($0)) }) { $1 } }
    static func notes(_ all: Entries, after old: [UUID]) -> [CloudNote] {
        list(all, note, old.map(\.uuidString)) { open(CloudNote.self, $0) } by: { $0.day < $1.day }
    }

    // MARK: Foco

    /// Cada aparelho só escreve os próprios minutos: somar nunca conta duas vezes.
    static func entries(focus days: [String: Int], now running: CloudFocus?, device: String) -> Entries {
        var all: Entries = [:]
        for (day, minutes) in days where minutes > 0 { all[focus + day + "/" + device] = pack(minutes) }
        if let running { all[now + device] = pack(running) }
        return all
    }
    /// Os minutos por dia feitos nos outros aparelhos.
    static func focus(_ all: Entries, except device: String) -> [String: Int] {
        some(all, focus).reduce(into: [:]) { sum, item in
            let parts = item.0.split(separator: "/", maxSplits: 1).map(String.init)
            guard parts.count == 2, parts[1] != device, let minutes = open(Int.self, item.1) else { return }
            sum[parts[0], default: 0] += minutes
        }
    }
    /// O foco que está rodando em outro aparelho. Um que já venceu não conta.
    static func running(_ all: Entries, except device: String, at date: Date = .now) -> CloudFocus? {
        some(all, now).filter { $0.0 != device }.compactMap { open(CloudFocus.self, $0.1) }.filter { $0.ends.map { $0 > date } ?? true }.max { $0.start < $1.start }
    }
    /// O que o Mac contou de si por último.
    static func board(_ all: Entries) -> CloudBoard? { some(all, board).compactMap { open(CloudBoard.self, $0.1) }.max { $0.date < $1.date } }

    /// Pertence a um aparelho só: os outros mostram, e nunca mudam nem apagam.
    static func isElsewhere(_ key: String, _ device: String) -> Bool { [focus, now, board].contains { key.hasPrefix($0) } && !key.hasSuffix("/" + device) }

    /// O que cada arquivo guarda. Um grupo inteiro vazio ao abrir é arquivo perdido, e não um apagamento.
    static let groups = [[account, spending, bill, goal, salary, budget, rule, kept, worth], [note], [focus]]

    // MARK: Juntar

    /// Compara os dois lados com o que era igual da última vez. Se os dois mudaram a mesma coisa, vale o que
    /// já está no iCloud, menos quando um apagou e o outro editou: aí a edição fica.
    static func merge(base: Entries, here: Entries, there: Entries) -> Entries {
        var result = there
        for key in Set(base.keys).union(here.keys) {
            let mine = here[key], theirs = there[key], old = base[key]
            guard mine != theirs, mine != old else { continue }
            if theirs == old { result[key] = mine; continue }
            guard let mine, let theirs else { result[key] = mine ?? theirs; continue }
            // Uma parcela marcada em cada aparelho: as duas continuam pagas.
            if key.hasPrefix(bill), let a = open(Bill.self, mine), var b = open(Bill.self, theirs) {
                b.paid = Set(b.paid).union(Set(a.paid).subtracting(old.flatMap { open(Bill.self, $0)?.paid } ?? [])).sorted()
                result[key] = pack(b)
            }
        }
        return result
    }

    /// O mesmo valor, nos bytes que este aparelho escreveria. `nil` quando é de uma versão que ele não conhece.
    static func normal(_ key: String, _ data: Data) -> Data? {
        func again<Value: Codable>(_ type: Value.Type) -> Data? { open(type, data).map { pack($0) } }
        if key == salary { return again(Salary.self) }
        let known: [(String, () -> Data?)] = [
            (account, { again(MoneyAccount.self) }), (spending, { again(MoneyTransaction.self) }), (bill, { again(Bill.self) }), (goal, { again(MoneyGoal.self) }),
            (budget, { again(Decimal.self) }), (rule, { again(MoneyCategory.self) }), (kept, { again(Bool.self) }), (worth, { again(Decimal.self) }),
            (note, { again(CloudNote.self) }), (focus, { again(Int.self) }), (now, { again(CloudFocus.self) }), (board, { again(CloudBoard.self) }),
        ]
        return known.first { key.hasPrefix($0.0) }?.1()
    }

    /// Em qual item do iCloud cada pedaço mora. Gastos e diário por mês, para nenhum passar do tamanho.
    static func shelf(_ key: String, _ data: Data) -> String {
        func month(_ date: Date?) -> String { date.map { let parts = Calendar(identifier: .gregorian).dateComponents(in: .gmt, from: $0); return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0) } ?? "0" }
        if key.hasPrefix(spending) { return "gastos-" + month(open(MoneyTransaction.self, data)?.date) }
        if key.hasPrefix(note) { return "diario-" + month(open(CloudNote.self, data)?.day) }
        if key.hasPrefix(focus) { return "foco" }
        if key.hasPrefix(now) { return "agora" }
        if key.hasPrefix(board) { return "mac" }
        return "financas"
    }

    private static func some(_ all: Entries, _ prefix: String) -> [(String, Data)] { all.filter { $0.key.hasPrefix(prefix) }.map { (String($0.key.dropFirst(prefix.count)), $0.value) } }
    private static func list<Value>(_ all: Entries, _ prefix: String, _ order: [String], _ read: (Data) -> Value?, by before: (Value, Value) -> Bool) -> [Value] {
        let known = Set(order)
        return order.compactMap { all[prefix + $0].flatMap(read) } + some(all, prefix).filter { !known.contains($0.0) }.sorted { $0.0 < $1.0 }.compactMap { read($0.1) }.sorted(by: before)
    }
}
