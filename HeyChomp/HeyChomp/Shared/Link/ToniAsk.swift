import Foundation

/// Os pedidos prontos do Toni: a pessoa preenche um ou dois campos e o pedido já vai para ele.
nonisolated enum ToniAsk: String, CaseIterable, Identifiable, Sendable {
    case product, place, trip, message, call
    var id: String { rawValue }

    var icon: String {
        switch self { case .product: "bag"; case .place: "fork.knife"; case .trip: "airplane"; case .message: "bubble.left"; case .call: "phone" }
    }
    func title(_ en: Bool) -> String {
        switch self {
        case .product: en ? "Find a product" : "Achar um produto"
        case .place: en ? "Find a place" : "Achar um lugar"
        case .trip: en ? "Plan a trip" : "Planejar uma viagem"
        case .message: en ? "Write a message" : "Escrever uma mensagem"
        case .call: en ? "Prepare a call" : "Preparar uma ligação"
        }
    }
    func detail(_ en: Bool) -> String {
        switch self {
        case .product: en ? "with photo, price and link" : "com foto, preço e link"
        case .place: en ? "options with address and Maps link" : "opções com endereço e link do Mapas"
        case .trip: en ? "route, stay and what to pack" : "trajeto, hospedagem e mala"
        case .message: en ? "you review and send it" : "você revisa e envia"
        case .call: en ? "you make the call" : "quem liga é você"
        }
    }
    /// O segundo campo é sempre opcional.
    func fields(_ en: Bool) -> [String] {
        switch self {
        case .product: en ? ["What are you looking for?", "Up to how much? (optional)"] : ["O que você procura?", "Até quanto? (opcional)"]
        case .place: en ? ["Restaurant, shop, service…", "Near where? (optional)"] : ["Restaurante, loja, serviço…", "Perto de onde? (opcional)"]
        case .trip: en ? ["Where to?", "When? (optional)"] : ["Para onde?", "Quando? (opcional)"]
        case .message: en ? ["What do you want to say?", "Who is it for? (optional)"] : ["O que você quer dizer?", "Para quem? (opcional)"]
        case .call: en ? ["Who do you want to call?", "About what? (optional)"] : ["Para quem você quer ligar?", "Sobre o quê? (opcional)"]
        }
    }
    /// `nil` enquanto o primeiro campo está vazio.
    func request(_ first: String, _ second: String, _ en: Bool) -> String? {
        let what = first.trimmingCharacters(in: .whitespacesAndNewlines), more = second.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !what.isEmpty else { return nil }
        switch self {
        case .product: return (en ? "Find \(what)" : "Acha \(what)") + (more.isEmpty ? "" : en ? ", up to \(more)" : ", até \(more)")
        case .place: return (en ? "Find \(what)" : "Acha \(what)") + (more.isEmpty ? (en ? " nearby" : " perto de mim") : en ? " near \(more)" : " perto de \(more)")
        case .trip: return (en ? "Plan a trip to \(what)" : "Planeja uma viagem para \(what)") + (more.isEmpty ? "" : ", " + more)
        case .message: return (en ? "Write a message" : "Escreve uma mensagem") + (more.isEmpty ? "" : en ? " to \(more)" : " para \(more)") + (en ? " saying: \(what)" : " dizendo: \(what)")
        case .call: return (en ? "Call \(what)" : "Liga para \(what)") + (more.isEmpty ? "" : en ? " about \(more)" : " sobre \(more)")
        }
    }
}

/// O pedido de revisão que o botão manda para a Ada.
nonisolated enum PullAsk {
    static func review(_ repository: String, _ number: Int, _ en: Bool) -> String {
        en ? "Review pull request #\(number) of \(repository). Read the changes on GitHub and tell me, most serious first, what is wrong and in which file, what is missing a test, and whether it can be approved. Only read: publish nothing there."
           : "Revisa o PR #\(number) de \(repository). Lê as mudanças no GitHub e me diz, do mais grave ao mais leve, o que está errado e em qual arquivo, o que falta testar e se dá para aprovar. Só leitura: não publica nada lá."
    }
    static func ci(_ state: String, _ en: Bool) -> String? {
        switch state.uppercased() {
        case "SUCCESS": en ? "checks passed" : "testes passaram"
        case "FAILURE", "ERROR": en ? "checks failed" : "testes falharam"
        case "PENDING", "EXPECTED": en ? "checks running" : "testes rodando"
        default: nil
        }
    }
    static func review(state: String, _ en: Bool) -> String? {
        switch state.uppercased() {
        case "APPROVED": en ? "approved" : "aprovado"
        case "CHANGES REQUESTED", "CHANGES_REQUESTED": en ? "changes requested" : "pediram mudanças"
        case "PENDING", "REVIEW_REQUIRED": en ? "waiting for review" : "esperando revisão"
        default: nil
        }
    }
}
