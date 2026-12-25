import SwiftUI

/// Cartão de permissão do motor: quem pede, o que vai fazer e em quê.
struct EnginePermissionCard: View {
  enum Choice: Equatable {
    case once, always, deny

    func title(english: Bool) -> String {
      switch self {
      case .once: english ? "Allow once" : "Permitir uma vez"
      case .always: english ? "Always for this bot" : "Sempre para este bot"
      case .deny: english ? "Deny" : "Negar"
      }
    }
  }

  let request: ActionRequest
  let onAnswer: (Choice) -> Void
  @Environment(\.locale) private var locale

  /// Gasto sempre pergunta: não oferece "Sempre para este bot".
  /// Bot de projeto também não: o acesso dele se escolhe no projeto.
  static func choices(for kind: ActionKind, bot: Bool = false) -> [Choice] {
    kind == .spend || bot ? [.once, .deny] : [.once, .always, .deny]
  }

  /// Nome de quem pede: alguém da equipe fixa ou um bot de projeto.
  @MainActor static func name(of agent: AgentRef) -> String {
    if let persona = LocalChatPersona(rawValue: agent.id) { return persona.title }
    let bot = agent.project.flatMap { ProjectsViewModel.shared.project($0) }?.bots.first { $0.id == agent.id }
    return bot?.name ?? "Bot"
  }

  /// "Gantt quer enviar algo": quem pede e o que vai fazer, em uma linha.
  static func headline(_ agent: String, _ kind: ActionKind, english: Bool) -> String {
    let action = switch kind {
    case .read: english ? "wants to read something" : "quer ler algo"
    case .screenRead: english ? "wants to look at your screen" : "quer ver a sua tela"
    case .write: english ? "wants to change something" : "quer alterar algo"
    case .send: english ? "wants to send something" : "quer enviar algo"
    case .delete: english ? "wants to delete something" : "quer apagar algo"
    case .publish: english ? "wants to publish something" : "quer publicar algo"
    case .spend: english ? "wants to spend money" : "quer gastar dinheiro"
    case .shell: english ? "wants to run a command" : "quer rodar um comando"
    case .screenControl: english ? "wants to control your screen" : "quer controlar a sua tela"
    }
    return "\(agent) \(action)"
  }

  /// Nome comum da ferramenta; uma que o app não conhece aparece como veio.
  static func toolTitle(_ tool: String, english: Bool) -> String {
    switch tool {
    case "codex.commandExecution", "run_command": english ? "commands in Terminal" : "comandos no Terminal"
    case "codex.fileChange": english ? "file changes" : "mudanças em arquivos"
    case "codex.permissions": english ? "extra Codex access" : "acesso extra do Codex"
    case "shell": english ? "commands in Terminal" : "comandos no Terminal"
    case "calendar", "list_events", "create_event", "update_event", "delete_event": english ? "the calendar" : "agenda"
    case "mail": "e-mail"
    case "specialist_context": english ? "app data" : "dados do app"
    case "project_folder": english ? "the project folder" : "pasta do projeto"
    case "ask_agent": english ? "questions to a teammate" : "perguntas a outro agente"
    case "read_screen", "screen_controls": english ? "screen reading" : "leitura da tela"
    case "screen_action": english ? "screen control" : "controle da tela"
    case "read_file": english ? "files you chose" : "arquivos que você escolheu"
    case "write_file", "edit_file", "open_file", "move_file", "make_folder", "delete_file": english ? "project files" : "arquivos do projeto"
    case "github_context", "github_read": english ? "GitHub reading" : "leitura do GitHub"
    case "keep_awake", "stop_keep_awake": "Keep Awake"
    case "start_break": english ? "breaks" : "pausas"
    case "add_reminder": english ? "reminders" : "lembretes"
    default: tool
    }
  }

  /// Onde o pedido acontece e em quê: "no Terminal · ~/Projetos". Nunca o nome interno da ferramenta.
  static func place(_ request: ActionRequest, english: Bool) -> String {
    let place = switch request.tool {
    case "codex.commandExecution", "codex.permissions", "shell", "run_command": english ? "in Terminal" : "no Terminal"
    case "codex.fileChange": english ? "in files" : "nos arquivos"
    case "calendar", "list_events", "create_event", "update_event", "delete_event": english ? "on the calendar" : "na agenda"
    case "mail": english ? "by e-mail" : "por e-mail"
    case "read_screen", "screen_controls", "screen_action": english ? "on your screen" : "na sua tela"
    default: toolTitle(request.tool, english: english)
    }
    let target = (request.target as NSString).abbreviatingWithTildeInPath
    return target.isEmpty || request.target == request.tool || place.localizedCaseInsensitiveContains(target) ? place : "\(place) · \(target)"
  }

  /// Um pedido longo só pode ser permitido depois de lido até o fim. Negar vale sempre.
  static func canAnswer(_ choice: Choice, hasDetail: Bool, reachedEnd: Bool) -> Bool {
    choice == .deny || !hasDetail || reachedEnd
  }

  private static let detailHeight: CGFloat = 160
  @State private var reachedEnd = false
  private var english: Bool { locale.language.languageCode?.identifier == "en" }
  private var persona: LocalChatPersona? { LocalChatPersona(rawValue: request.agent.id) }
  private var toolName: String { Self.toolTitle(request.tool, english: english) }
  private var agentName: String { Self.name(of: request.agent) }
  private var offered: [Choice] { Self.choices(for: request.kind, bot: request.agent.role == .bot) }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 12) {
        if let persona { AgentRingAvatar(persona: persona, size: 32).accessibilityHidden(true) }
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: Self.headline(agentName, request.kind, english: english))
            .font(.system(size: 14, weight: .medium)).foregroundStyle(CompanionStyle.ink)
          Text(verbatim: Self.place(request, english: english))
            .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            .lineLimit(2).truncationMode(.middle).help(request.target).textSelection(.enabled)
        }
      }
      if let detail = request.detail {
        fullText(detail)
      } else if !request.summary.isEmpty {
        Text(verbatim: request.summary).font(.system(size: 13)).textSelection(.enabled)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
          .background(CompanionStyle.edge.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
      }
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) { buttons }
        VStack(alignment: .leading, spacing: 8) {
          button(.once)
          HStack(spacing: 8) { ForEach(offered.filter { $0 != .once }, id: \.self) { button($0) } }
        }
      }
      if let hint {
        Text(verbatim: hint).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(CompanionStyle.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.12), lineWidth: 1)
        .allowsHitTesting(false)
    }
    .accessibilityElement(children: .contain)
  }

  /// O pedido inteiro, para ninguém aprovar um comando sem ver o fim dele.
  private func fullText(_ detail: String) -> some View {
    ScrollView {
      Text(verbatim: detail).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background {
          GeometryReader { text in
            let atEnd = text.frame(in: .named("permission-detail")).maxY <= Self.detailHeight + 8
            Color.clear.onChange(of: atEnd, initial: true) { _, now in if now { reachedEnd = true } }
          }
        }
    }
    .coordinateSpace(name: "permission-detail")
    .frame(height: Self.detailHeight)
    .background(CompanionStyle.sidebar, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.1), lineWidth: 1)
        .allowsHitTesting(false)
    }
  }

  private var hint: String? {
    if request.detail != nil, !reachedEnd {
      return english ? "Scroll to the end to be able to allow it." : "Role até o fim para poder permitir."
    }
    guard offered.contains(.always) else { return nil }
    return english
      ? "“Always” lets \(agentName) use \(toolName) without asking. You can revoke it in Settings."
      : "“Sempre” libera \(toolName) para \(agentName) sem perguntar. Dá para revogar em Ajustes."
  }

  private var buttons: some View {
    ForEach(offered, id: \.self) { button($0) }
  }
  private func button(_ choice: Choice) -> some View {
    Button(choice.title(english: english)) { onAnswer(choice) }
      .buttonStyle(CompanionButtonStyle(primary: choice == .once))
      .disabled(!Self.canAnswer(choice, hasDetail: request.detail != nil, reachedEnd: reachedEnd))
  }
}
