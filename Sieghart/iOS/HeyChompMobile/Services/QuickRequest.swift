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
        if let match = text.firstMatch(of: /(?i)\bfoco\s+(?:de|por)\s+(\d{1,3})\s*(?:min|minutos?)\b/), let minutes = Int(match.1), (5...180).contains(minutes) {
            return ProposedAction(agent: .rita, kind: .focus, title: "Foco de \(minutes) min", minutes: minutes)
        }
        return nil
    }

    private static func number(_ text: String?) -> Int {
        switch text {
        case nil, "um", "uma": 1
        case "dois", "duas": 2
        case "três", "tres": 3
        case "quatro": 4
        default: Int(text ?? "") ?? 0
        }
    }
}
