import Foundation

enum CompanionConversationRouting {
    static func isGeneralUtility(_ text: String) -> Bool {
        if VoiceWeatherQuery.parse(text) != nil { return true }
        if case .appAction = FocusVoiceParser.parse(text) { return true }
        return false
    }
    static func isAdaTopic(_ text: String) -> Bool {
        let value = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .init(identifier: "en_US"))
        guard !isGeneralUtility(text), !value.contains("codigo qr") else { return false }
        return value.range(of: #"\b(?:codig\w*|code|programa[crs]\w*|programming|debug\w*|bug\w*|algoritm\w*|algorithm\w*|two sum|swift\w*|carplay|cpmaptemplate|python|javascript|typescript|rust|sql|classe\w*|class|funcao|function|matemat\w*|math\w*|equac\w*|equation\w*|derivad\w*|derivative\w*|integral|teorema|theorem|hipotenusa|hypotenuse|pitagoras|pythagor\w*|circunferencia|pi)\b"#, options: .regularExpression) != nil
    }
    /// Só a Rita alcança estes dados: a conversa dela nunca passa adiante uma pergunta assim.
    static func isHealthTopic(_ text: String) -> Bool {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .init(identifier: "en_US"))
            .range(of: #"\b(?:trein\w*|exercicio\w*|musculac\w*|corrida\w*|caminhad\w*|passos|calorias?|sono|dorm\w*|batimento\w*|cardiac\w*|frequencia|peso|saude|workout\w*|exercise\w*|training|sleep\w*|slept|steps|calories|heart|health)\b"#, options: .regularExpression) != nil
    }
    static func destination(for text: String, current: LocalChatPersona, history: [LocalChatMessage]) -> LocalChatPersona {
        if isGeneralUtility(text), !(current == .rita && isHealthTopic(text)) { return .sig }
        if let explicit = CompanionSpecialistInstructions.requested(in: text) { return explicit }
        // Só o Chomp distribui por assunto. Quem a pessoa abriu responde: "algoritmo" numa pergunta
        // de saúde para a Rita ia parar na Ada.
        if current == .sig, isAdaTopic(text) { return .ada }
        if current == .ada, let previous = history.last(where: { $0.role == .user }), isGeneralUtility(previous.text) { return .sig }
        return current
    }
}

struct LocalChatHandoff: Codable, Equatable, Sendable {
    let conversationID: String
    let persona: LocalChatPersona
}
struct LocalChatUtilityReceipt: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case keepAwake }
    let kind: Kind
    let startedAt: Date
    let deadline: Date?
}
