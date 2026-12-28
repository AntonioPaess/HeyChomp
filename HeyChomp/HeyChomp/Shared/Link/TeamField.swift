import Foundation

/// De quem é cada assunto. A pessoa às vezes troca os nomes ("pergunta à Ada como foi meu treino"):
/// quem responde é quem cuida do assunto, e só ele alcança os dados.
nonisolated enum TeamField {
    private static func plain(_ text: String) -> String { text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased() }

    /// Fala do corpo da pessoa. Palavra que também é de outro assunto só conta acompanhada: "meus passos"
    /// é da Rita, "próximos passos" não.
    private static func body(_ text: String) -> Bool {
        text.firstMatch(of: /\b(?:son[oa]|dormi\w*|dorm(?:e|ir|indo)|andei|corri|corridas?|caminhadas?|trein(?:o|os|a|ar|ei|ou|ando|amos)|prontidao|batimentos?|calorias?|queimei|minha\s+(?:recuperacao|saude)|dados\s+de\s+saude|(?:meus|dei)\s+passos|passos\s+(?:eu\s+)?(?:dei|andei|fiz|hoje|ontem|por\s+dia)|sleep\w*|slept|workouts?|my\s+(?:training|steps|recovery|health)|health\s+data|steps\s+(?:did|today|yesterday)|heart\s+rate|calories|readiness)\b/) != nil
            // "Treinar um modelo", "saúde financeira" e "quanto custa o tênis de corrida" têm outro dono.
            && text.firstMatch(of: /\b(?:codigo|modelos?|rede\s+neural|dataset|scripts?|python|swift|api|repositorios?|repo|deploy|bugs?|servidor|code|models?|neural|repository|server|endpoint|process|thread)\b/) == nil
            && text.firstMatch(of: /\b(?:financeira|financial|tenis|compr(?:a|as|o|ar|ei)|precos?|cust(?:a|am|o|ou|ar)|lojas?|gast\w*|paguei|uber|taxi|hotel|hoteis|hospedagem|pousada|shoes|buy|prices?|costs?|stores?|spen[dt]|paid|hotels?)\b/) == nil
    }

    /// Pede um número ou um resumo do corpo: "como foi minha semana de treinos", "quanto dormi".
    static func asksMeasures(_ raw: String) -> Bool {
        let text = plain(raw)
        return body(text) && text.firstMatch(of: /\b(?:como\s+(?:foi|foram|esta|estao|anda|andam|vai|vao)|quant\w*|resum\w*|media|analis\w*|how\s+(?:was|were|is|are|did|many|much|long)|summar\w*|average|analy\w*)\b/) != nil
    }

    /// O pedido foi levado a `who`, mas é da Rita.
    static func isRitas(_ raw: String, askedTo who: String) -> Bool {
        guard ["ada", "gantt", "elinor", "toni"].contains(who) else { return false }
        let text = plain(raw)
        // "Cria um lembrete para eu treinar" é mesmo do Gantt.
        if who == "gantt", text.firstMatch(of: /\b(?:lembr\w*|eventos?|agend\w*|marc(?:a|ar|que)|cri(?:a|ar|e)|adicion\w*|calendario|livres?|compromissos?|free|remind\w*|events?|schedul\w*|calendar|add|create)\b/) != nil { return false }
        if asksMeasures(raw) { return true }
        // Conselho sobre o corpo: a Ada e a Elinor não têm nada a dizer; Gantt e Toni podem ter.
        return ["ada", "elinor"].contains(who) && body(text) && text.firstMatch(of: /\b(?:melhor\w*|suger\w*|qual|quais|ideal|devo|best|suggest\w*|which|should)\b/) != nil
    }

    /// Quem a pessoa citou por engano num assunto que é da Rita. `nil` quando os nomes estão certos.
    static func mistaken(in raw: String) -> String? {
        for part in parts(raw) {
            let text = plain(part)
            guard text.firstMatch(of: /\brita\b/) == nil else { continue }
            for who in ["ada", "gantt", "elinor", "toni"] where text.range(of: "\\b\(who)\\b", options: .regularExpression) != nil && isRitas(part, askedTo: who) { return who }
        }
        return nil
    }

    /// Só o trecho que pede números do corpo; o resto do pedido é feito por outro. `nil` quando não dá para separar.
    static func healthPart(of raw: String) -> String? {
        // "Pergunta à Ada como foi…": o nome sai, porque quem responde não é ela.
        let call = /\b(?:pergunt\w*|ped\w*|fal\w*\s+com|ask|tell)\s+(?:(?:pr[ao]|par[ao]|ao?|à|a|o)\s+){0,2}(?:ada|gantt|elinor|toni|rita)\b[\s,]*(?:(?:por\s+favor|please)[\s,]*)?/.ignoresCase()
        let found = parts(raw).filter(asksMeasures).map { $0.replacing(call, with: "").trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return found.isEmpty ? nil : found.joined(separator: ". ")
    }

    private static func parts(_ raw: String) -> [String] {
        raw.replacing(/\s+(?:e|and|depois|then)\s+(?=(?:tamb[eé]m\s+|also\s+)?(?:me\s+lembr|lembr|pergunt|cri|adicion|marc|agend|ped|bot|coloc|anot|add|creat|schedul|remind|set|ask|tell)\w*)/.ignoresCase(), with: "\n")
            .split(whereSeparator: { ".?!;\n()".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
