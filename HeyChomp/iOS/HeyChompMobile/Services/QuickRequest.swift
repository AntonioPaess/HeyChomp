import Foundation

/// Dois pedidos que o app entende sem modelo nenhum: "me lembra de X a cada N horas" e
/// "foco de N minutos". Vale para iPhones sem Apple Intelligence.
enum QuickRequest {
    static func parse(_ text: String) -> ProposedAction? {
        if let match = text.firstMatch(of: /(?i)^(?:rita,?\s+)?me\s+lembr[ae](?:r)?\s+(?:de\s+)?(.+?)\s+a\s+cada\s+(\d{1,3}|uma?|duas|dois|tr[eê]s|quatro|meia)?\s*(horas?|minutos?|min|h)\b/) {
            let isHours = match.3.lowercased().hasPrefix("h"), amount = match.2.map(String.init)?.lowercased()
            let minutes = amount == "meia" ? 30 : number(amount) * (isHours ? 60 : 1)
            guard (30...480).contains(minutes) else { return nil }
            return ProposedAction(agent: .rita, kind: .repeating, title: String(match.1).capitalizedFirst, minutes: minutes)
        }
        if let match = text.firstMatch(of: /(?i)^(?:rita,?\s+)?remind\s+me\s+(?:to\s+)?(.+?)\s+every\s+(\d{1,3}|one|two|three|four|half(?:\s+an)?)?\s*(hours?|minutes?|mins?|h)\b/) {
            let isHours = match.3.lowercased().hasPrefix("h"), amount = match.2.map(String.init)?.lowercased()
            let minutes = amount?.hasPrefix("half") == true ? 30 : number(amount) * (isHours ? 60 : 1)
            guard (30...480).contains(minutes) else { return nil }
            return ProposedAction(agent: .rita, kind: .repeating, title: String(match.1).capitalizedFirst, minutes: minutes)
        }
        // A frase inteira tem de ser o pedido: "don't start..." ou uma pergunta, não.
        if let match = text.wholeMatch(of: /(?i)\W*(?:(?:rita|chomp|please|hey|now)\W+)*(?:(?:i\s+want|i\s+need|let'?s|can\s+you)\s+(?:to\s+)?)?(?:(?:start|begin|do|set)\s+)?(?:an?\s+)?(?:(\d{1,3})[\s-]*(?:minutes?|min)\s+(?:of\s+)?focus(?:\s+session)?|focus(?:\s+session)?\s+(?:for|of)\s+(\d{1,3})\s*(?:minutes?|min))(?:\s+(?:now|please))?[.!\s]*/),
           let minutes = (match.1 ?? match.2).flatMap({ Int($0) }), (5...180).contains(minutes) {
            return ProposedAction(agent: .rita, kind: .focus, title: tr("Foco de \(minutes) min", "\(minutes) min focus"), minutes: minutes)
        }
        // Só um pedido claro inicia sozinho: "não quero foco de 25 minutos" ou uma pergunta, não.
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        guard !plain.contains("?"), plain.firstMatch(of: /\b(?:nao|nem|nunca|cancel\w*|depois|ontem)\b/) == nil,
              plain.firstMatch(of: /^\W*(?:(?:rita|chomp|por favor|oi|ei|agora)\W+)*(?:(?:quero|preciso de|vamos|bora|(?:pode\s+)?(?:comec|inici|lig|ativ|coloc|bot|faz|fac|abr)\w*)\s+)?(?:(?:fazer|comecar|iniciar)\s+)?(?:um\s+|o\s+|a\s+|uma\s+)?(?:sessao\s+de\s+)?foco\b/) != nil else { return nil }
        if let match = text.firstMatch(of: /(?i)\bfoco\s+(?:de|por)\s+(\d{1,3})\s*(?:min|minutos?)\b/), let minutes = Int(match.1), (5...180).contains(minutes) {
            return ProposedAction(agent: .rita, kind: .focus, title: tr("Foco de \(minutes) min", "\(minutes) min focus"), minutes: minutes)
        }
        return nil
    }

    private static func number(_ text: String?) -> Int {
        switch text {
        case nil, "um", "uma", "one": 1
        case "dois", "duas", "two": 2
        case "três", "tres", "three": 3
        case "quatro", "four": 4
        default: Int(text ?? "") ?? 0
        }
    }
}
