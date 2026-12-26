import Foundation

/// Nome do estabelecimento sem parcelas, datas, acentos e números soltos.
enum MerchantKey {
    static func of(_ title: String) -> String {
        let plain = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
        let words = plain.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let names = words.filter { word in !word.contains(where: \.isNumber) && word.count > 1 }
        return (names.isEmpty ? words : names).prefix(4).joined(separator: " ")
    }
}

/// Primeira tentativa de categoria pelo nome. A escolha da pessoa sempre vence.
enum MoneyCategorizer {
    private static let words: [(MoneyCategory, [String])] = [
        (.transfer, ["pagamento de fatura", "pagamento recebido", "pagamento fatura", "pagto fatura", "transferencia entre contas", "aplicacao rdb", "resgate rdb", "aplicacao", "resgate"]),
        (.subscriptions, ["netflix", "spotify", "disney", "hbo", "max com", "prime video", "youtube premium", "icloud", "apple com bill", "google one", "openai", "chatgpt", "anthropic", "deezer", "globoplay"]),
        (.groceries, ["supermercado", "mercado", "carrefour", "pao de acucar", "assai", "atacadao", "hortifruti", "sacolao", "padaria", "acougue"]),
        (.restaurants, ["ifood", "restaurante", "lanchonete", "pizzaria", "burger", "mcdonald", "cafe", "bar ", "rappi", "sushi", "churrascaria"]),
        (.transport, ["uber", "99app", "99 pop", "metro", "posto", "shell", "ipiranga", "estacionamento", "sem parar", "pedagio", "latam", "gol linhas", "azul linhas"]),
        (.health, ["farmacia", "drogaria", "drogasil", "droga raia", "hospital", "clinica", "laboratorio", "dentista", "academia", "smart fit", "unimed", "psicolog"]),
        (.home, ["aluguel", "condominio", "energia", "enel", "cemig", "copel", "light ", "sabesp", "saneamento", "internet", "vivo", "claro", "tim ", "leroy", "gas "]),
        (.education, ["escola", "faculdade", "universidade", "curso", "udemy", "alura", "livraria"]),
        (.leisure, ["cinema", "ingresso", "teatro", "steam", "playstation", "xbox", "nintendo", "show"]),
        (.shopping, ["amazon", "mercado livre", "mercadolivre", "magalu", "magazine", "shopee", "shein", "renner", "zara", "americanas"]),
    ]

    static func category(for title: String, amount: Decimal, rules: [String: MoneyCategory]) -> MoneyCategory {
        if let chosen = rules[MerchantKey.of(title)] { return chosen }
        let plain = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased() + " "
        // "Mercado Livre" é compra, não mercado: a lista específica vem antes.
        if words.last!.1.contains(where: plain.contains) { return amount > 0 ? .income : .shopping }
        if let match = words.first(where: { $0.1.contains(where: plain.contains) })?.0 {
            return amount > 0 && match != .transfer ? .income : match
        }
        return amount > 0 ? .income : .other
    }
}

/// O que veio de um arquivo, antes de a pessoa confirmar.
struct ParsedStatement: Hashable, Sendable {
    struct Line: Hashable, Sendable {
        var externalID: String?
        var date: Date
        var title: String
        var amount: Decimal
    }

    var bankName: String?
    var balance: Decimal?
    var balanceDate: Date?
    var isCard = false
    var lines: [Line]
    /// CSV de fatura com compras positivas: os sinais foram virados na leitura. `nil` no OFX.
    var flipped: Bool? = nil

    /// A pessoa corrigiu o tipo do arquivo: os sinais voltam aos do arquivo ou viram de novo.
    mutating func setCard(_ card: Bool) {
        isCard = card
        guard let flipped else { return }
        let positive = lines.filter { ($0.amount > 0) != flipped }.count
        let wanted = card && positive * 2 >= lines.count
        guard wanted != flipped else { return }
        for index in lines.indices { lines[index].amount.negate() }
        self.flipped = wanted
    }
}

enum StatementError: Error, Equatable {
    case unreadable, unknownFormat, empty

    var message: String {
        switch self {
        case .unreadable: "Não consegui abrir este arquivo."
        case .unknownFormat: "Não reconheci este extrato. Exporte do banco em OFX, ou em CSV com data, descrição e valor."
        case .empty: "O arquivo abriu, mas não tem nenhum lançamento."
        }
    }

    var englishMessage: String {
        switch self {
        case .unreadable: "I couldn't open this file."
        case .unknownFormat: "I don't recognize this statement. Export it from your bank as OFX, or as CSV with date, description and amount."
        case .empty: "The file opened, but it has no transactions."
        }
    }
}

/// Lê extratos OFX e CSV exportados pelo próprio banco. Tudo acontece no aparelho.
enum StatementParser {
    static func parse(_ data: Data, calendar: Calendar = .current) throws -> ParsedStatement {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) else { throw StatementError.unreadable }
        let statement = text.uppercased().contains("<OFX>") ? try ofx(text, calendar) : try csv(text, calendar)
        guard !statement.lines.isEmpty else { throw StatementError.empty }
        return statement
    }

    // MARK: OFX

    private static func ofx(_ text: String, _ calendar: Calendar) throws -> ParsedStatement {
        let blocks = text.components(separatedBy: "<STMTTRN>").dropFirst().map { $0.components(separatedBy: "</STMTTRN>").first ?? $0 }
        let lines = blocks.compactMap { block -> ParsedStatement.Line? in
            guard let date = tag("DTPOSTED", in: block).flatMap({ ofxDate($0, calendar) }),
                  let raw = tag("TRNAMT", in: block), let amount = Money.parse(amountText(raw)) else { return nil }
            let title = tag("MEMO", in: block) ?? tag("NAME", in: block) ?? "Sem descrição"
            return .init(externalID: tag("FITID", in: block), date: date, title: title, amount: amount)
        }
        let ledger = text.components(separatedBy: "<LEDGERBAL>").dropFirst().first
        return ParsedStatement(bankName: tag("ORG", in: text), balance: ledger.flatMap { tag("BALAMT", in: $0) }.flatMap { Money.parse(amountText($0)) },
                               balanceDate: ledger.flatMap { tag("DTASOF", in: $0) }.flatMap { ofxDate($0, calendar) },
                               isCard: text.uppercased().contains("<CREDITCARDMSGSRSV1>"), lines: lines)
    }

    /// OFX usa ponto decimal, então "1.234" é um vírgula dois, e não mil.
    private static func amountText(_ raw: String) -> String {
        raw.contains(",") || !raw.contains(".") ? raw : raw + "0000"
    }

    private static func tag(_ name: String, in text: String) -> String? {
        guard let start = text.range(of: "<\(name)>", options: .caseInsensitive) else { return nil }
        let value = text[start.upperBound...].prefix { $0 != "<" && !$0.isNewline }.trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value.replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func ofxDate(_ text: String, _ calendar: Calendar) -> Date? {
        let digits = text.prefix(8)
        guard digits.count == 8, let year = Int(digits.prefix(4)), let month = Int(digits.dropFirst(4).prefix(2)), let day = Int(digits.suffix(2)) else { return nil }
        return makeDate(year, month, day, calendar)
    }

    // MARK: CSV

    private static func csv(_ text: String, _ calendar: Calendar) throws -> ParsedStatement {
        let rows = text.split(whereSeparator: \.isNewline).map(String.init)
        // Alguns bancos põem o nome do titular e o período antes do cabeçalho.
        for (index, header) in rows.prefix(15).enumerated() {
            let separator: Character = header.filter { $0 == ";" }.count >= header.filter { $0 == "," }.count && header.contains(";") ? ";" : ","
            let names = fields(header, separator).map { $0.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " \u{FEFF}")) }
            guard let date = names.firstIndex(where: { $0.hasPrefix("data") || $0 == "date" }),
                  let title = names.firstIndex(where: { ["descricao", "title", "historico", "lancamento", "estabelecimento", "detalhes", "memo"].contains($0) }),
                  let amount = names.firstIndex(where: { $0.hasPrefix("valor") || $0 == "amount" }) else { continue }
            let id = names.firstIndex { $0 == "identificador" || $0 == "id" }
            let lines = rows.dropFirst(index + 1).compactMap { row -> ParsedStatement.Line? in
                let cells = fields(row, separator)
                guard cells.count > max(date, title, amount), let day = csvDate(cells[date], calendar), let value = csvAmount(cells[amount]) else { return nil }
                let external = id.flatMap { $0 < cells.count && !cells[$0].isEmpty ? cells[$0] : nil }
                return .init(externalID: external, date: day, title: cells[title].isEmpty ? "Sem descrição" : cells[title], amount: value)
            }
            // A fatura do Nubank é date,title,amount com compras positivas. Uma conta com esse mesmo
            // cabeçalho tem os gastos negativos.
            let purchases = lines.filter { $0.amount > 0 }.count
            var statement = ParsedStatement(lines: lines, flipped: false)
            statement.setCard(names.contains("estabelecimento") || names[date] == "date" && purchases * 2 >= lines.count)
            return statement
        }
        throw StatementError.unknownFormat
    }

    private static func csvAmount(_ text: String) -> Decimal? {
        // "1234.567" não existe em extrato; "12.5" existe, e é doze e meio.
        !text.contains(",") && text.filter { $0 == "." }.count == 1 ? Money.parse(text + "0000") : Money.parse(text)
    }

    private static func csvDate(_ text: String, _ calendar: Calendar) -> Date? {
        let parts = text.prefix(10).split { $0 == "/" || $0 == "-" || $0 == "." }.compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        if parts[0] > 31 { return makeDate(parts[0], parts[1], parts[2], calendar) }
        return makeDate(parts[2] < 100 ? 2000 + parts[2] : parts[2], parts[1], parts[0], calendar)
    }

    private static func makeDate(_ year: Int, _ month: Int, _ day: Int, _ calendar: Calendar) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        // Meio-dia: o dia não muda com horário de verão.
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
    }

    private static func fields(_ row: String, _ separator: Character) -> [String] {
        var result = [""], quoted = false
        for character in row {
            if character == "\"" { quoted.toggle() }
            else if character == separator, !quoted { result.append("") }
            else { result[result.count - 1].append(character) }
        }
        return result.map { $0.trimmingCharacters(in: .whitespaces) }
    }
}

extension FinanceBook {
    /// Junta um extrato a uma conta. Lançamento que já entrou é ignorado. Devolve quantos são novos.
    @discardableResult
    mutating func add(_ statement: ParsedStatement, to accountID: UUID, calendar: Calendar = .current) -> Int {
        guard let index = accounts.firstIndex(where: { $0.id == accountID }) else { return 0 }
        var known = Set(transactions.map(\.id)), repeats: [String: Int] = [:], added = 0
        for line in statement.lines {
            let base = line.externalID ?? "\(FinanceSummary.dayKey(line.date, calendar))|\(line.amount)|\(line.title)"
            // Duas compras iguais no mesmo dia são duas compras; alguns bancos repetem até o FITID.
            repeats[base, default: 0] += 1
            let id = "\(accountID)|\(base)|\(repeats[base]!)"
            guard known.insert(id).inserted else { continue }
            transactions.append(MoneyTransaction(id: id, accountID: accountID, date: line.date, title: line.title, amount: line.amount,
                                                 category: MoneyCategorizer.category(for: line.title, amount: line.amount, rules: rules)))
            added += 1
        }
        transactions.sort { ($1.date, $1.id) < ($0.date, $0.id) }
        if accounts[index].kind != .card, let balance = statement.balance, (statement.balanceDate ?? .now) >= calendar.startOfDay(for: accounts[index].updatedAt) {
            accounts[index].balance = balance
            accounts[index].updatedAt = statement.balanceDate ?? .now
        }
        return added
    }

    /// A pessoa corrigiu a categoria: vale para este lugar daqui em diante e para trás.
    mutating func setCategory(_ category: MoneyCategory, for title: String) {
        let key = MerchantKey.of(title)
        guard !key.isEmpty else { return }
        rules[key] = category
        for index in transactions.indices where MerchantKey.of(transactions[index].title) == key { transactions[index].category = category }
    }

    mutating func removeAccount(_ id: UUID) {
        accounts.removeAll { $0.id == id }
        transactions.removeAll { $0.accountID == id }
    }
}
