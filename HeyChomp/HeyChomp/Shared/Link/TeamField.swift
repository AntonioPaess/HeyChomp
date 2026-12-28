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

    /// A pessoa fala com a equipe inteira: "galera, cada um diga…", "conversem entre si".
    static func asksEveryone(_ raw: String) -> Bool {
        let text = plain(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        // "Cada um dos meus gastos" e "todos os treinos" falam de coisas, não de pessoas.
        return text.firstMatch(of: /\b(?:cada\s+um(?!\s+d[aeo]s?\s+(?!voces|vcs))|entre\s+(?:si|voces|vcs)|todo\s+mundo|todos\s+(?:voces|vcs)|(?:voces|vcs)\s+(?:todos|seis)|(?:a|da|na)\s+(?:equipe|diretoria)\s+(?:toda|inteira)|toda\s+a\s+(?:equipe|diretoria)|each\s+(?:one\s+)?of\s+you|all\s+of\s+you|you\s+all|everyone|amongst?\s+yourselves|with\s+each\s+other|the\s+whole\s+team)\b/) != nil
            || text.firstMatch(of: /^(?:(?:oi|ola|opa|fala|e\s+ai|bom\s+dia|boa\s+tarde|boa\s+noite|hi|hey|hello)[\s,!]+)?(?:galera|pessoal|gente|equipe|time|turma|team|guys|folks)\b/) != nil
    }

    private static func parts(_ raw: String) -> [String] {
        raw.replacing(/\s+(?:e|and|depois|then)\s+(?=(?:tamb[eé]m\s+|also\s+)?(?:me\s+lembr|lembr|pergunt|cri|adicion|marc|agend|ped|bot|coloc|anot|add|creat|schedul|remind|set|ask|tell)\w*)/.ignoresCase(), with: "\n")
            .split(whereSeparator: { ".?!;\n()".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

/// Uma conversa em que a equipe toda fala: um de cada vez, e cada um depois de ler o anterior.
nonisolated enum TeamRound {
    /// Quem a pessoa citou começa; os outros seguem na ordem da equipe. Dois ou mais citados falam só entre eles.
    static func order<T: Equatable>(_ all: [T], called: [T]) -> [T] { called.count > 1 ? called : called + all.filter { !called.contains($0) } }

    /// Sem isto cada um recitava a própria função em vez de conversar.
    private static let plain = ("Atenda ao que a pessoa pediu com uma ideia só, concreta, com um exemplo do tipo de coisa que você faz, sem dizer que já fez, em até duas frases curtas. Não se apresente, não liste as suas funções e não escreva o seu nome.",
                                "Do what the person asked with a single concrete idea, using an example of the kind of thing you do, without claiming you already did it, in up to two short sentences. Don't introduce yourself, don't list your duties and don't write your name.")

    /// Sem isto o primeiro a falar resumia a equipe inteira.
    static func rule(after last: String?) -> String {
        guard let last else {
            return tr("Vocês estão conversando em grupo, um de cada vez, e você começa. \(plain.0) Não responda pelos colegas nem resuma a equipe: eles falam depois de você.",
                      "You are talking as a group, one at a time, and you go first. \(plain.1) Don't answer for your colleagues or sum up the team: they speak after you.")
        }
        return tr("Vocês estão conversando em grupo, um de cada vez, e agora é você. Quem acabou de falar foi \(last). Comece respondendo a \(last), pelo nome, sobre algo que ele disse de fato, e siga com a sua ideia. \(plain.0) Não repita o formato nem o conteúdo das falas anteriores.",
                  "You are talking as a group, one at a time, and it is your turn. \(last) just spoke. Start by answering \(last), by name, about something they actually said, then go on with your own idea. \(plain.1) Don't repeat the shape or the content of the earlier lines.")
    }

    /// Pedido com mais de um assunto: cada um responde a parte dele.
    static func share(after last: String?) -> String {
        tr("A pessoa falou com a equipe. Responda só a parte que é sua; os colegas respondem o resto.", "The person spoke to the team. Answer only the part that is yours; your colleagues answer the rest.")
            + (last.map { tr(" \($0) já respondeu a parte dele: não repita, e se isso muda a sua resposta, diga.", " \($0) already answered their part: don't repeat it, and if it changes your answer, say so.") } ?? "")
    }
}
