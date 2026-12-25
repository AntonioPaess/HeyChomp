import Foundation

// Finanças da Elinor. Compilado pelo Mac, pelo iPhone e pelo Watch.
// Só guarda o que a pessoa digitou ou importou de um extrato. Nada é inventado,
// e nada aqui paga, transfere ou fala com um banco.

/// Conta ou cartão informado pela pessoa.
struct MoneyAccount: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case checking, savings, investment, card

        var title: String {
            switch self {
            case .checking: "Conta"
            case .savings: "Reserva"
            case .investment: "Investimento"
            case .card: "Cartão"
            }
        }

        var englishTitle: String {
            switch self {
            case .checking: "Account"
            case .savings: "Savings"
            case .investment: "Investment"
            case .card: "Card"
            }
        }
    }

    var id = UUID()
    var name: String
    var kind: Kind = .checking
    /// Saldo informado ou lido do extrato. Não vale para cartão.
    var balance: Decimal = 0
    var updatedAt: Date
    /// Só para cartão: dia em que a fatura fecha e dia em que vence.
    var closingDay: Int?
    var dueDay: Int?
}

enum MoneyCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case home, groceries, restaurants, health, transport, leisure, subscriptions, shopping, education, other
    /// Entre contas próprias e pagamento de fatura: não é gasto.
    case transfer
    case income

    var id: String { rawValue }

    static var spending: [MoneyCategory] { allCases.filter(\.isSpending) }
    var isSpending: Bool { self != .transfer && self != .income }

    var title: String {
        switch self {
        case .home: "Casa"
        case .groceries: "Mercado"
        case .restaurants: "Restaurantes"
        case .health: "Saúde"
        case .transport: "Transporte"
        case .leisure: "Lazer"
        case .subscriptions: "Assinaturas"
        case .shopping: "Compras"
        case .education: "Estudo"
        case .other: "Outros"
        case .transfer: "Transferência"
        case .income: "Entrada"
        }
    }

    var englishTitle: String {
        switch self {
        case .home: "Home"
        case .groceries: "Groceries"
        case .restaurants: "Restaurants"
        case .health: "Health"
        case .transport: "Transport"
        case .leisure: "Leisure"
        case .subscriptions: "Subscriptions"
        case .shopping: "Shopping"
        case .education: "Education"
        case .other: "Other"
        case .transfer: "Transfer"
        case .income: "Income"
        }
    }
}

struct MoneyTransaction: Codable, Identifiable, Hashable, Sendable {
    /// Estável entre importações, para o mesmo extrato não entrar duas vezes.
    var id: String
    var accountID: UUID
    var date: Date
    var title: String
    /// Negativo é saída, positivo é entrada.
    var amount: Decimal
    var category: MoneyCategory
}

/// Conta a pagar que a pessoa cadastrou.
struct Commitment: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var title: String
    var amount: Decimal
    var firstDue: Date
    var repeatsMonthly = true
    var note = ""
    /// Vencimentos já marcados como pagos, no formato aaaa-mm-dd.
    var paid: Set<String> = []
}

struct Salary: Codable, Hashable, Sendable {
    var amount: Decimal
    var day: Int
}

/// Meta que a pessoa criou. O valor guardado é informado por ela.
struct MoneyGoal: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var target: Decimal
    var saved: Decimal = 0

    var progress: Double { target > 0 ? min(1, max(0, Money.double(saved) / Money.double(target))) : 0 }
}

/// Tudo o que a Elinor sabe. É o arquivo salvo no aparelho.
struct FinanceBook: Codable, Hashable, Sendable {
    var accounts: [MoneyAccount] = []
    var transactions: [MoneyTransaction] = []
    var commitments: [Commitment] = []
    var salary: Salary?
    var budgets: [MoneyCategory: Decimal] = [:]
    /// Categoria que a pessoa escolheu para um estabelecimento (chave normalizada).
    var rules: [String: MoneyCategory] = [:]
    /// Cobranças repetidas que a pessoa mandou manter.
    var keptCharges: Set<String> = []
    /// Opcionais para abrir arquivos salvos antes de existirem.
    var goals: [MoneyGoal]?
    /// Patrimônio no último dia de uso de cada mês ("aaaa-mm").
    var netWorthByMonth: [String: Decimal]?

    /// Contas, reserva e investimentos informados. Faturas abertas não são descontadas.
    var netWorth: Decimal { accounts.filter { $0.kind != .card }.reduce(0) { $0 + $1.balance } }

    mutating func recordNetWorth(on date: Date = .now, calendar: Calendar = .current) {
        guard accounts.contains(where: { $0.kind != .card }) else { return }
        netWorthByMonth = (netWorthByMonth ?? [:]).merging([String(FinanceSummary.dayKey(date, calendar).prefix(7)): netWorth]) { $1 }
    }

    var isEmpty: Bool { accounts.isEmpty && transactions.isEmpty && commitments.isEmpty && salary == nil }
}

enum Money {
    static func text(_ value: Decimal, cents: Bool = false) -> String {
        value.formatted(.currency(code: "BRL").locale(Locale(identifier: "pt_BR"))
            .precision(.fractionLength(cents ? 2 : 0)))
    }

    /// Lê "1.234,56", "1234.56", "R$ 90" e "-12,5".
    static func parse(_ text: String) -> Decimal? {
        var clean = text.filter { $0.isNumber || $0 == "," || $0 == "." || $0 == "-" }
        guard clean.contains(where: \.isNumber) else { return nil }
        let negative = clean.contains("-")
        clean.removeAll { $0 == "-" }
        if let comma = clean.lastIndex(of: ",") {
            if let dot = clean.lastIndex(of: "."), dot > comma {
                clean.removeAll { $0 == "," }
            } else {
                clean.removeAll { $0 == "." }
                clean = clean.replacingOccurrences(of: ",", with: ".")
            }
        } else if clean.filter({ $0 == "." }).count > 1 || clean.split(separator: ".").last.map({ clean.contains(".") && $0.count == 3 }) == true {
            clean.removeAll { $0 == "." }
        }
        guard let value = Decimal(string: clean, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return negative ? -value : value
    }

    /// Só para desenhar (barras, gráficos). Contas usam `Decimal`.
    static func double(_ value: Decimal) -> Double { NSDecimalNumber(decimal: value).doubleValue }
}
