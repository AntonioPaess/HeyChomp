import Foundation

/// O que um driver recebe para rodar um turno num modelo.
struct DriverTurnInput: Sendable, Equatable {
  var model: ModelRef
  /// Agente dono do turno (Chomp, Elinor, um bot…).
  var agent: AgentRef
  var instructions: String
  /// Pacote de contexto da troca de modelo (`HandoffPack`), quando houver.
  var handoff: String?
  var userText: String
  var workingDirectory: String?
}

/// Eventos que um driver de provedor emite durante um turno.
enum DriverEvent: Sendable, Equatable {
  case text(String)
  case toolRequest(ActionRequest)
  case stepCompleted(CompletedStep)
  case finished(String)
  case failed(ProviderFailure)
  /// Sinal de vida sem conteúdo (raciocínio, saída de comando, keep-alive). Só zera o
  /// prazo de silêncio do executor; nunca chega à interface.
  case activity
}

/// Implementado por cada provedor (Codex, Claude Code, APIs, Apple…).
/// Depois de `.toolRequest`, o driver espera `toolResult` com a mesma chave.
protocol ProviderDriver: Sendable {
  var provider: ProviderID { get }
  func run(_ input: DriverTurnInput) -> AsyncStream<DriverEvent>
  func toolResult(_ key: String, allowed: Bool) async
  /// Encerra o que o driver mantém vivo entre turnos (o app-server do Codex). Padrão: nada.
  func shutdown() async
}

extension ProviderDriver {
  func shutdown() async {}
}
