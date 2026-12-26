import Foundation

/// Dois pedidos que o app entende sem modelo nenhum: "me lembra de X a cada N horas" e
/// "foco de N minutos". Vale para iPhones sem Apple Intelligence.
enum QuickRequest {
    static func parse(_ raw: String) -> ProposedAction? {
        // O ditado do iPhone escreve "2 horas" como "2h00".
        let text = raw.replacing(/(?i)(\ba\s+cada|\bevery)\s+(\d{1,2})\s*[h:]\s*(\d{2})\b(?:\s*(?:horas?|hours?|h)\b)?/) { "\($0.1) \((Int($0.2) ?? 0) * 60 + (Int($0.3) ?? 0)) min" }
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

/// Leituras simples do texto, que não dependem do humor do modelo.
enum OrderText {
    private static func plain(_ text: String) -> String { text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased() }

    /// Uma ordem começa pelo verbo, ou por "quero", "preciso", "pode" e o verbo logo depois. Relato, opinião e pergunta não.
    static func isOrder(_ request: String) -> Bool {
        let text = plain(request)
        let polite = text.firstMatch(of: /\b(?:pode|poderia|consegue|can you|could you)\b/) != nil
        guard polite || !text.contains("?") else { return false }
        return text.firstMatch(of: /^\W*(?:(?:oi|ei|ola|chomp|rita|gantt|toni|elinor|@\w+|por favor|agora|hey|hi|please|now)\W+)*(?:(?:eu\s+)?(?:quero|queria|preciso|gostaria|pode|poderia|consegue|vamos|i\s+want|i\s+need|can\s+you|could\s+you|let'?s)\s+(?:(?:que|de|to|voce|you|me|um|uma|o|a|an?)\s+){0,3})?(?:me\s+)?(?:lembr(?:a|e|ar|ete)|avis(?:a|e|ar|o)|alarme|marc(?:a|ar|que)|agend(?:a|ar|e)|cri(?:a|e|ar)|anot(?:a|e|ar)|guard(?:a|e|ar)|salv(?:a|e|ar)|registr(?:a|e|ar)|escrev(?:a|e|er)|mand(?:a|e|ar)|envi(?:a|e|ar)|prepar(?:a|e|ar)|lig(?:a|ar|ue)|telefon(?:a|e|ar)|ach(?:a|e|ar)|procur(?:a|e|ar)|busc(?:a|ar|que)|encontr(?:a|e|ar)|comec(?:a|e|ar)|inici(?:a|e|ar)|coloc(?:a|ar|que)|bot(?:a|e|ar)|adicion(?:a|e|ar)|foco|remind|alert|schedule|book|create|add|note|write|save|send|text|call|find|search|look\s+for|start|begin|set)\b/) != nil
    }

    static func saysMonthly(_ texts: [String]) -> Bool { texts.contains { plain($0).firstMatch(of: /\b(?:todo\s+(?:o\s+)?mes|todos\s+os\s+meses|por\s+mes|mensal\w*|cada\s+mes|monthly|every\s+month|each\s+month)\b/) != nil } }

    /// "Feito", "guardei", "já está": o cartão ainda espera a permissão.
    static func claimsDone(_ text: String) -> Bool {
        plain(text).firstMatch(of: /\b(?:feito|pronto|prontinho|guardei|criei|marquei|agendei|anotei|enviei|mandei|abri|abriu|liguei|salvei|ja\s+esta|ja\s+(?:foi|ficou)|done|saved|created|scheduled|sent|opened|all\s+set)\b/) != nil
    }
}
