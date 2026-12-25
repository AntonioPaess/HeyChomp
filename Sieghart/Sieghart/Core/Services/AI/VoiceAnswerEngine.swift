import Foundation

/// Quem responde ao que foi falado: o modelo da Apple quando está pronto neste Mac; senão, a IA
/// conectada, a mesma do chat. Sem nenhuma das duas, diz o que falta em vez de "tente de novo".
@MainActor final class VoiceAnswerEngine: LocalChatGenerating {
  struct NoAI: LocalizedError { let message: String; var errorDescription: String? { message } }

  let apple: AppleLocalChatEngine
  private let local: any LocalChatGenerating
  private let localReady: @MainActor () -> Bool
  private let team: EngineChatGenerator
  private let teamOn: @MainActor () -> Bool

  init(
    apple: AppleLocalChatEngine, local: (any LocalChatGenerating)? = nil, localReady: (@MainActor () -> Bool)? = nil,
    team: EngineChatGenerator, teamOn: @MainActor @escaping () -> Bool
  ) {
    self.apple = apple
    self.local = local ?? apple
    self.localReady = localReady ?? { apple.nativeReadiness.available }
    self.team = team
    self.teamOn = teamOn
  }

  static func production() -> VoiceAnswerEngine {
    VoiceAnswerEngine(
      apple: AppleLocalChatEngine(configuration: .init(mode: .onDevice), forVoice: true),
      team: EngineChatGenerator(host: EngineHost.shared) { persona in
        await EngineChatGenerator.productionInstructions(persona) + Self.spoken
      },
      teamOn: { UserDefaults.standard.bool(forKey: CompanionPreferences.useAgentEngineKey) })
  }

  static let spoken = "\nEsta resposta será lida em voz alta: responda em até três frases curtas, sem listas, tabelas, links, código ou símbolos."

  var appleReady: Bool { localReady() }
  var readiness: LocalChatReadiness { localReady() ? .available : team.readiness }

  func generate(
    history: [LocalChatMessage], persona: LocalChatPersona, onSnapshot: @escaping @MainActor (String) -> Void
  ) async throws -> String {
    try await generateVoice(history: history, language: "pt-BR", onSnapshot: onSnapshot)
  }

  func generateVoice(
    history: [LocalChatMessage], language: String, onSnapshot: @escaping @MainActor (String) -> Void
  ) async throws -> String {
    if localReady() { return try await local.generateVoice(history: history, language: language, onSnapshot: onSnapshot) }
    let english = language.hasPrefix("en")
    guard teamOn() else { throw Self.noAI(english) }
    if !team.readiness.available { await team.refreshProviders() }
    guard team.readiness.available else { throw Self.noAI(english) }
    // Só o texto final vai para a voz: avisos de espera e trechos refeitos não podem ser falados.
    let reply = try await team.generateVoice(history: history, language: language) { _ in }
    try Task.checkCancellation()
    onSnapshot(reply)
    return reply
  }

  private static func noAI(_ english: Bool) -> NoAI {
    NoAI(message: english ? "I heard you, but I have no AI to answer with yet. Connect one in Settings." : "Ouvi você, mas ainda não tenho uma IA para responder. Conecte uma em Ajustes.")
  }
}
