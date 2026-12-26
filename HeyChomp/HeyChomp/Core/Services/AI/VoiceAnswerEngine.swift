import Foundation
import Network

/// Quem responde ao que foi falado: a IA conectada, a mesma do chat, que usa as ferramentas e passa
/// trabalho aos especialistas. O modelo da Apple neste Mac só entra sem ela (nada conectado ou sem
/// internet): ele conversa, mas não sabe coordenar a equipe. Sem nenhum dos dois, diz o que falta.
@MainActor final class VoiceAnswerEngine: LocalChatGenerating {
  struct NoAI: LocalizedError { let message: String; var errorDescription: String? { message } }

  let apple: AppleLocalChatEngine
  private let local: any LocalChatGenerating
  private let localReady: @MainActor () -> Bool
  private let team: EngineChatGenerator
  private let teamOn: @MainActor () -> Bool
  /// Quem escreve as aulas: a mesma IA conectada, só com as regras dos cartões.
  private let teacher: EngineChatGenerator?

  init(
    apple: AppleLocalChatEngine, local: (any LocalChatGenerating)? = nil, localReady: (@MainActor () -> Bool)? = nil,
    team: EngineChatGenerator, teamOn: @MainActor @escaping () -> Bool, teacher: EngineChatGenerator? = nil
  ) {
    self.apple = apple
    self.local = local ?? apple
    self.localReady = localReady ?? { apple.nativeReadiness.available }
    self.team = team
    self.teamOn = teamOn
    self.teacher = teacher
  }

  static func production() -> VoiceAnswerEngine {
    let team = EngineChatGenerator(host: EngineHost.shared) { persona in
      await EngineChatGenerator.productionInstructions(persona) + Self.spoken
    }
    team.reports = ""
    let teacher = EngineChatGenerator(host: EngineHost.shared) { _ in LessonWriter.instructions(AppLanguage.english) }
    teacher.reports = ""
    teacher.tidy = { LessonWriter.parse($0, question: "")?.lines.map { $0.text(false) }.joined(separator: " ") ?? tr("Sem desenho desta vez: a resposta veio só falada.", "No drawing this time: the answer was spoken only.") }
    return VoiceAnswerEngine(
      apple: AppleLocalChatEngine(configuration: .init(mode: .onDevice), forVoice: true),
      team: team,
      teamOn: { UserDefaults.standard.bool(forKey: CompanionPreferences.useAgentEngineKey) && Connection.online },
      teacher: teacher)
  }

  static let spoken = "\nEsta resposta será lida em voz alta: responda em até três frases curtas, sem listas, tabelas, links, código ou símbolos. O que você fala é o resultado: faça o que foi pedido antes de responder, com as ferramentas, e não descreva o que cada especialista faz no lugar de chamá-lo."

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
    guard await usesTeam() else {
      guard localReady() else { throw Self.noAI(language.hasPrefix("en")) }
      return try await local.generateVoice(history: history, language: language, onSnapshot: onSnapshot)
    }
    // Só o texto final vai para a voz: avisos de espera e trechos refeitos não podem ser falados.
    let reply = try await ask(.sig, history: history)
    try Task.checkCancellation()
    onSnapshot(reply)
    return reply
  }

  /// A equipe conectada pode responder agora.
  func usesTeam() async -> Bool {
    guard teamOn() else { return false }
    if !team.readiness.available { await team.refreshProviders() }
    return team.readiness.available
  }

  /// A pergunta respondida com fala e cartões. `nil`: segue a resposta normal.
  func lesson(_ question: String, after history: [LocalChatMessage] = []) async throws -> Lesson? {
    guard let teacher, await usesTeam() else { return nil }
    let text = try await teacher.generate(history: history + [LocalChatMessage(role: .user, text: question)], persona: .sig) { _ in }
    try Task.checkCancellation()
    return LessonWriter.parse(text, question: question)
  }

  /// O pedido falado direto para alguém da equipe.
  func ask(_ persona: LocalChatPersona, history: [LocalChatMessage]) async throws -> String {
    try await team.generate(history: history, persona: persona) { _ in }
  }

  private static func noAI(_ english: Bool) -> NoAI {
    NoAI(message: english ? "I heard you, but I have no AI to answer with yet. Connect one in Settings." : "Ouvi você, mas ainda não tenho uma IA para responder. Conecte uma em Ajustes.")
  }
}

/// Há internet para falar com a IA conectada.
enum Connection {
  static func start() { _ = monitor }
  private static let monitor: NWPathMonitor = {
    let monitor = NWPathMonitor()
    monitor.start(queue: .global(qos: .utility))
    return monitor
  }()
  static var online: Bool { monitor.currentPath.status == .satisfied }
}
