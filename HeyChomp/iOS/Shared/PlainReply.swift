import Foundation

/// O que o modelo escreve para a pessoa é texto comum. O modelo do aparelho às vezes imprime a
/// chamada da ferramenta, em JSON, no lugar de executar: isso nunca vai para a conversa.
enum PlainReply {
    static var rule: String {
        tr("Escreva como numa conversa, em frases comuns. Nunca mostre JSON, código, chaves, colchetes nem nome de ferramenta, a não ser que a pessoa peça JSON ou código.",
           "Write like in a conversation, in plain sentences. Never show JSON, code, braces, brackets or tool names, unless the person asks for JSON or code.")
    }

    /// A pessoa pediu JSON ou código, então ele pode aparecer.
    static func asksForCode(_ request: String) -> Bool {
        let plain = request.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        return plain.firstMatch(of: /\b(?:json|codigos?|code|scripts?|snippet|swift|python|javascript|typescript|html|css|sql|yaml|xml|regex|payload|api|config\w*)\b/) != nil
    }

    /// O texto sem os trechos de máquina. Vazio quando não sobra nada para uma pessoa ler.
    static func readable(_ text: String) -> String {
        var rest = text[...], kept = ""
        while let start = rest.firstIndex(where: { $0 == "{" || $0 == "[" }) {
            kept += rest[..<start]
            if let end = close(of: rest, from: start), isData(rest[start...end]) { rest = rest[rest.index(after: end)...] }
            else if looksCut(rest[start...]) { rest = "" }
            else { kept.append(rest[start]); rest = rest[rest.index(after: start)...] }
        }
        kept += rest
        let lines = kept.replacing(/```\w*\s*```/, with: "").components(separatedBy: "\n").filter { $0.firstMatch(of: toolCall) == nil }
        let clean = lines.joined(separator: "\n").replacing(/\n{3,}/, with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        // Sobrou só cerca, vírgula ou a palavra "json": não é resposta.
        let letters = clean.replacing(/```\w*/, with: "").filter(\.isLetter)
        return letters.isEmpty || letters.lowercased() == "json" ? "" : clean
    }

    private static var toolCall: Regex<Substring> {
        /\b(?:criar_lembrete|criar_evento|anotar_no_diario|comecar_foco|lembrar_de_tempos_em_tempos|guardar_conta|preparar_mensagem|procurar_lugar|ligar\()/
    }

    private static func close(of text: Substring, from start: Substring.Index) -> Substring.Index? {
        var depth = 0, quoted = false, escaped = false
        for index in text[start...].indices {
            let mark = text[index]
            if escaped { escaped = false; continue }
            if quoted { if mark == "\\" { escaped = true } else if mark == "\"" { quoted = false }; continue }
            switch mark {
            case "\"": quoted = true
            case "{", "[": depth += 1
            case "}", "]": depth -= 1; if depth == 0 { return index }
            default: break
            }
        }
        return nil
    }

    /// Um objeto, ou uma lista de objetos. "[1]" e "[opcional]" continuam no texto.
    private static func isData(_ part: Substring) -> Bool {
        if let value = try? JSONSerialization.jsonObject(with: Data(part.utf8)) { return value is [String: Any] || (value as? [Any])?.contains { $0 is [String: Any] } == true }
        return looksCut(part)
    }

    /// JSON quebrado ou cortado: começa como objeto, com chave entre aspas e dois pontos.
    private static func looksCut(_ part: Substring) -> Bool { part.prefixMatch(of: /\[?\s*\{\s*["'“]?\w[\w\s]*["'”]?\s*:/) != nil }
}
