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
  var attached = TurnAttachments.none
  var workingDirectory: String?
  /// Ferramentas do turno (a mesma sessão em todas as tentativas); `nil` sem ferramentas.
  var tools: ToolSession? = nil
  /// Mensagens anteriores da conversa, já recortadas pela `ConversationWindow`.
  var history: [TranscriptEntry] = []
  /// Identifica a conversa entre turnos (o Codex reaproveita a thread).
  var conversationID: String? = nil

  /// O pedido com os arquivos de texto, como vai ao modelo.
  var fullText: String { attached.prompt(userText) }

  static func == (lhs: DriverTurnInput, rhs: DriverTurnInput) -> Bool {
    lhs.model == rhs.model && lhs.agent == rhs.agent && lhs.instructions == rhs.instructions
      && lhs.handoff == rhs.handoff && lhs.userText == rhs.userText && lhs.attached == rhs.attached
      && lhs.workingDirectory == rhs.workingDirectory && lhs.tools === rhs.tools
      && lhs.history == rhs.history && lhs.conversationID == rhs.conversationID
  }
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
  /// Uma ferramenta que a própria IA usa (ler, procurar): começou, ou acabou.
  case step(WorkStep)
  /// O passo com este número acabou.
  case stepEnded(String, failed: Bool)
  /// O modelo que responde de fato, como a própria IA informa: "opus" pode ser qualquer versão.
  case model(String)
  /// O consumo do turno, quando a IA informa. Vem antes do evento terminal.
  case spent(TurnSpend)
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
