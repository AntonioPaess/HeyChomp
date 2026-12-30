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
  @Environment(\.islandReduceMotion) private var islandCalm
  @Environment(\.accessibilityReduceMotion) private var systemCalm
  @State private var reply = PermitReply()
  /// O que a cena acrescenta à altura do cartão.
  static let stage: CGFloat = 104 + 12

  /// Gasto sempre pergunta: não oferece "Sempre para este bot".
  static func choices(for kind: ActionKind) -> [Choice] {
    kind == .spend ? [.once, .deny] : [.once, .always, .deny]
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

  /// Com a ferramenta conhecida, diz a coisa exata: "Gantt quer apagar um evento", não "algo".
  static func headline(_ request: ActionRequest, english: Bool) -> String {
    let agent = name(of: request.agent)
    let exact: String? = switch (request.tool, request.kind) {
    case ("mail", .send): english ? "wants to send an e-mail" : "quer enviar um e-mail"
    case ("create_event", .write): english ? "wants to create an event" : "quer criar um evento"
    case ("update_event", .write): english ? "wants to change an event" : "quer mudar um evento"
    case ("update_event", .send): english ? "wants to change an event and tell the guests" : "quer mudar um evento e avisar os convidados"
    case ("delete_event", .delete): english ? "wants to delete an event" : "quer apagar um evento"
    case ("add_reminder", .write): english ? "wants to create a reminder" : "quer criar um lembrete"
    case ("open_app", _): english ? "wants to open something for you" : "quer abrir algo para você"
    case ("write_file", .write), ("edit_file", .write): english ? "wants to change a file" : "quer alterar um arquivo"
    case ("move_file", .write): english ? "wants to move a file" : "quer mover um arquivo"
    case ("pass_task", .write): english ? "wants to hand the task on" : "quer passar a tarefa adiante"
    case ("delete_file", .delete): english ? "wants to delete a file" : "quer apagar um arquivo"
    default: nil
    }
    return exact.map { "\(agent) \($0)" } ?? headline(agent, request.kind, english: english)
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
    case "pass_task": english ? "task for" : "tarefa para"
    case "ask_agent": english ? "questions to a teammate" : "perguntas a outro agente"
    case "read_screen", "screen_controls": english ? "screen reading" : "leitura da tela"
    case "screen_action": english ? "screen control" : "controle da tela"
    case "read_file": english ? "files you chose" : "arquivos que você escolheu"
    case "write_file", "edit_file", "open_file", "move_file", "make_folder", "delete_file": english ? "project files" : "arquivos do projeto"
    case "github_context", "github_read": english ? "GitHub reading" : "leitura do GitHub"
    case "open_app": english ? "apps and sites" : "apps e sites"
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
    // O comando inteiro já aparece no cartão.
    if request.tool == "run_command" { return place }
    let target = (request.target as NSString).abbreviatingWithTildeInPath
    return target.isEmpty || request.target == request.tool || place.localizedCaseInsensitiveContains(target) ? place : "\(place) · \(target)"
  }

  /// O motivo vem antes do comando. Comando sem motivo é dito com franqueza.
  static func why(_ request: ActionRequest, english: Bool) -> String? {
    if let reason = request.reason { return reason }
    guard request.kind == .shell else { return nil }
    return english ? "It didn't say why. If in doubt, deny it and ask." : "Ele não disse por quê. Na dúvida, negue e pergunte."
  }

  /// Um pedido longo só pode ser permitido depois de lido até o fim. Negar vale sempre.
  static func canAnswer(_ choice: Choice, hasDetail: Bool, reachedEnd: Bool) -> Bool {
    choice == .deny || !hasDetail || reachedEnd
  }

  /// Dez linhas inteiras: a última nunca aparece cortada ao meio.
  private static let detailLine = ceil(NSLayoutManager().defaultLineHeight(for: .monospacedSystemFont(ofSize: 12, weight: .regular))) + 2
  private static let detailHeight: CGFloat = 12 + detailLine * 10
  /// Quantas linhas ainda estão abaixo do que aparece.
  static func linesLeft(bottom: CGFloat) -> Int { max(0, Int(((bottom - 12 - detailHeight) / detailLine).rounded())) }
  @State private var reachedEnd = false
  @State private var linesLeft = 0
  /// Texto curto ocupa só a altura dele.
  @State private var textHeight = Self.detailHeight
  private var english: Bool { locale.language.languageCode?.identifier == "en" }
  private var toolName: String { Self.toolTitle(request.tool, english: english) }
  private var agentName: String { Self.name(of: request.agent) }
  private var offered: [Choice] { Self.choices(for: request.kind) }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      PermitStage(scene: request.scene, reply: reply, ink: .mac, calm: calm) { SceneActor(agent: request.agent, happy: reply.allowed, calm: calm) }
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: Self.headline(request, english: english))
            .font(.system(size: 14, weight: .medium)).foregroundStyle(CompanionStyle.ink)
          Text(verbatim: Self.place(request, english: english))
            .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            .lineLimit(2).truncationMode(.middle).help(request.target).textSelection(.enabled)
        }
      }
      if let why = Self.why(request, english: english) {
        Text(verbatim: why).font(.system(size: 14)).foregroundStyle(CompanionStyle.ink).textSelection(.enabled)
          .fixedSize(horizontal: false, vertical: true)
      }
      if let detail = request.detail {
        fullText(detail)
      } else if !request.summary.isEmpty {
        Text(verbatim: request.summary).font(.system(size: 13)).textSelection(.enabled)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
          .background(CompanionStyle.edge.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
      }
      if reply.isAnswered {
        Label(reply.allowed ? (english ? "Allowed" : "Permitido") : (english ? "Denied" : "Negado"), systemImage: reply.allowed ? "checkmark" : "arrow.uturn.backward")
          .font(.system(size: 14, weight: .medium)).foregroundStyle(reply.allowed ? CompanionStyle.accentInk : CompanionStyle.muted)
          .frame(minHeight: 32).transition(.opacity)
      } else { ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) { buttons }
        VStack(alignment: .leading, spacing: 8) {
          button(.once)
          HStack(spacing: 8) { ForEach(offered.filter { $0 != .once }, id: \.self) { button($0) } }
        }
      } }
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
    .animation(calm ? nil : .easeOut(duration: 0.2), value: reply.isAnswered)
    // Fechou no meio da cena: a resposta já dada vale.
    .onDisappear { reply.deliver() }
  }
  private var calm: Bool { islandCalm || systemCalm }

  /// O pedido inteiro, para ninguém aprovar um comando sem ver o fim dele.
  private func fullText(_ detail: String) -> some View {
    ScrollView {
      Text(verbatim: detail).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
        .lineSpacing(2).padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background {
          GeometryReader { text in
            let atEnd = text.frame(in: .named("permission-detail")).maxY <= Self.detailHeight + 8
            let left = Self.linesLeft(bottom: text.frame(in: .named("permission-detail")).maxY)
            Color.clear.onChange(of: text.size.height, initial: true) { _, now in textHeight = now }
              .onChange(of: atEnd, initial: true) { _, now in if now { reachedEnd = true } }
              .onChange(of: left, initial: true) { _, now in linesLeft = now }
          }
        }
    }
    .coordinateSpace(name: "permission-detail")
    .frame(height: min(Self.detailHeight, textHeight))
    .scrollBounceBehavior(.basedOnSize)
    .background(CompanionStyle.sidebar, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.1), lineWidth: 1)
        .allowsHitTesting(false)
    }
  }

  private var hint: String? {
    if request.detail != nil, !reachedEnd {
      let left = linesLeft == 0 ? "" : english ? " \(linesLeft) more \(linesLeft == 1 ? "line" : "lines")." : linesLeft == 1 ? " Falta 1 linha." : " Faltam \(linesLeft) linhas."
      return (english ? "Scroll to the end to be able to allow it." : "Role até o fim para poder permitir.") + left
    }
    guard offered.contains(.always) else { return nil }
    let place = request.agent.role == .bot ? (english ? "in Projects, on the bot's sheet" : "em Projetos, na ficha do bot") : (english ? "in Settings" : "em Ajustes")
    // Comando é a permissão mais larga: apagar e enviar também são comandos.
    if request.kind == .shell {
      return english
        ? "“Always” lets \(agentName) run any command without asking, including ones that delete or send. You can revoke it \(place)."
        : "“Sempre” deixa \(agentName) rodar qualquer comando sem perguntar, até os que apagam ou enviam. Dá para tirar \(place)."
    }
    return english
      ? "“Always” lets \(agentName) use \(toolName) without asking. You can revoke it \(place)."
      : "“Sempre” libera \(toolName) para \(agentName) sem perguntar. Dá para tirar \(place)."
  }

  private var buttons: some View {
    ForEach(offered, id: \.self) { button($0) }
  }
  private func button(_ choice: Choice) -> some View {
    Button(choice.title(english: english)) { reply.answer(choice != .deny, calm: calm) { onAnswer(choice) } }
      .buttonStyle(CompanionButtonStyle(primary: choice == .once))
      .disabled(!Self.canAnswer(choice, hasDetail: request.detail != nil, reachedEnd: reachedEnd))
  }
}

extension SceneInk {
  @MainActor static let mac = SceneInk(ink: CompanionStyle.ink, muted: CompanionStyle.muted, card: CompanionStyle.surface, accent: CompanionStyle.accent, onAccent: CompanionStyle.accentOnFill)
}

extension SceneCast {
  init(_ persona: LocalChatPersona) {
    self = switch persona { case .sig: .chomp; case .rita: .rita; case .ada: .ada; case .gantt: .gantt; case .elinor: .elinor; case .toni: .toni }
  }
  init(_ look: BotLook, id: String) {
    let wear: Wear = switch look.trait { case .glasses: .glasses; case .phones: .headphones; case .cap: .cap; case .tie: .tie; case .pencil: .pencil; case .sprout: .sprout }
    self = .bot(look.paint.light, wear, seed: Self.seed(id))
  }
}

/// Quem pediu, de pé na cena: alguém da equipe, com a arte da aula, ou um bot do projeto.
struct SceneActor: View {
  let agent: AgentRef
  var happy = false
  var calm = false
  var body: some View {
    if let persona = LocalChatPersona(rawValue: agent.id) {
      TimelineView(.animation(minimumInterval: 1 / 15, paused: calm)) { time in
        Canvas { g, size in
          MainActor.assumeIsolated {
            LessonBrush.companion(g, persona, size.width / 2, size.height - 3, 0.74, look: CGPoint(x: 0.9, y: -0.2), now: calm ? 1 : time.date.timeIntervalSinceReferenceDate, happy: happy)
          }
        }
      }
    } else {
      let bot = agent.project.flatMap { ProjectsViewModel.shared.project($0) }?.bots.first { $0.id == agent.id }
      BotFigure(look: bot?.look ?? BotLook(), size: 78, mood: happy ? .happy : .asking, animates: !calm)
    }
  }
}
