import Foundation

/// Um turno de alguém dentro de um grupo.
struct GroupTurn: Sendable {
  var agent: AgentRef
  var text: String
  var transcript: [TranscriptEntry]
  var instructions: String
  var folder: String? = nil
  var choice: ModelRef? = nil
  var work: WorkKind? = nil
  /// Acesso do bot; `nil` deixa o que está em Ajustes (equipe fixa).
  var access: AccessLevel? = nil
  /// O texto foi escrito por outro agente, ou quem responde é um bot: não vale como pedido
  /// explícito da pessoa e não passa trabalho por ferramenta.
  var delegated = false
  /// Projeto com limite de gasto: o app não mede chave de API, então não a usa.
  var avoidsBilled = false
  var attached = TurnAttachments.none
}

/// O que acontece no meio do turno, para a conversa mostrar.
enum GroupStep: Sendable, Equatable {
  case waiting(Bool)
  case passed(to: LocalChatPersona, question: String)
  case answered(LocalChatPersona, text: String, failed: Bool)
  /// O turno acabou: quem respondeu, em quanto tempo e o consumo informado.
  case used(GroupUse)
}

struct GroupUse: Sendable, Equatable {
  struct Part: Sendable, Equatable { var model: ModelRef; var spend: TurnSpend }
  /// O último modelo que assumiu o turno.
  var model: ModelRef?
  var spent: [Part] = []
  var seconds: TimeInterval = 0
}

@MainActor protocol GroupTurnRunning: AnyObject {
  func groupTurn(_ turn: GroupTurn, watch: @escaping @MainActor (GroupStep) -> Void) async throws -> String
}

/// Passagem de trabalho escrita por um bot: uma linha "@Nome: pedido".
enum GroupHandoff {
  static func split(_ answer: String, colleagues: [String]) -> (said: String, passes: [(name: String, request: String)]) {
    var said: [Substring] = [], passes: [(String, String)] = []
    let longest = colleagues.sorted { $0.count > $1.count }
    for line in answer.split(separator: "\n", omittingEmptySubsequences: false) {
      let text = line.trimmingCharacters(in: CharacterSet(charactersIn: " *-\t\r"))
      guard text.hasPrefix("@"),
        let name = longest.first(where: { text.dropFirst().range(of: $0, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil })
      else { said.append(line); continue }
      let rest = text.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces)
      // Só a forma combinada passa trabalho; citar um colega no meio da resposta, não.
      guard rest.hasPrefix(":") else { said.append(line); continue }
      let request = rest.dropFirst().trimmingCharacters(in: CharacterSet(charactersIn: " *"))
      if request.isEmpty { said.append(line) } else { passes.append((name, request)) }
    }
    // A linha tirada deixa um buraco no texto.
    let text = said.joined(separator: "\n").replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
    return (text.trimmingCharacters(in: .whitespacesAndNewlines), passes)
  }
}

/// Faz os grupos responderem: a Diretoria (equipe fixa) e os bots de cada projeto.
@MainActor final class GroupWorker: ProjectEngine {
  /// Passagens entre bots por pedido: sem teto, dois bots poderiam se chamar sem fim.
  static let maxPasses = 4
  /// Uma sprint passa por mais mãos: plano, telas, código, teste, conserto, novo teste e revisão.
  static let maxSprintPasses = 12
  static let maxHistory = 40

  private let model: ProjectsViewModel
  private let runner: any GroupTurnRunning
  private let attachments: AttachmentStore
  private let team: @MainActor (LocalChatPersona) async -> String
  private var tasks: [String: Task<Void, Never>] = [:]

  init(
    model: ProjectsViewModel, runner: any GroupTurnRunning, attachments: AttachmentStore = .shared,
    team: @escaping @MainActor (LocalChatPersona) async -> String = EngineChatGenerator.productionInstructions
  ) {
    self.model = model
    self.runner = runner
    self.attachments = attachments
    self.team = team
  }

  private static var live: GroupWorker?
  /// Liga ou desliga conforme a preferência do motor. Desligado, os grupos avisam que não respondem.
  static func connect(defaults: UserDefaults = .standard) {
    let on = defaults.bool(forKey: CompanionPreferences.useAgentEngineKey)
    if on, live == nil { live = GroupWorker(model: .shared, runner: EngineHost.shared) }
    let engine = on ? live : nil
    if ProjectsViewModel.shared.engine !== engine { ProjectsViewModel.shared.engine = engine }
  }

  func send(_ text: String, group: String, to called: [AgentRef]) {
    guard tasks[group] == nil else { return }
    let members = model.members(of: group)
    let first = called.isEmpty ? fallback(group, members) : members.filter { called.contains($0.ref) }
    guard !first.isEmpty else { return }
    model.setWriting(first[0].author, in: group)
    tasks[group] = Task { [weak self] in
      await self?.work(text, group: group, first: first)
      self?.model.setWriting(nil, in: group)
      self?.tasks[group] = nil
    }
  }

  func stop(_ group: String) { tasks[group]?.cancel() }

  /// Espera o grupo terminar (testes).
  func finish(_ group: String) async { await tasks[group]?.value }

  /// Sem @: na Diretoria, o Chomp; no projeto, quem falou por último. Conversa nova: quem planeja a sprint, ou o primeiro bot.
  private func fallback(_ group: String, _ members: [ProjectsViewModel.Member]) -> [ProjectsViewModel.Member] {
    if group == ProjectBook.board { return Array(members.prefix(1)) }
    let last = model.messages(group).last { message in message.kind == .said && members.contains { $0.author == message.author } }
    let project = model.project(group)
    let planner = project?.sprints == true ? project?.bots.first { $0.job == .product }?.id : nil
    return Array((members.filter { $0.author == last?.author } + members.filter { $0.id == planner } + members).prefix(1))
  }

  private struct Job { var member: ProjectsViewModel.Member; var text: String; var from: ProjectsViewModel.Member? }

  private func work(_ text: String, group: String, first: [ProjectsViewModel.Member]) async {
    var queue = first.map { Job(member: $0, text: text, from: nil) }, passes = 0
    let most = model.project(group)?.sprints == true ? Self.maxSprintPasses : Self.maxPasses
    while !queue.isEmpty, !Task.isCancelled {
      let job = queue.removeFirst()
      if let notice = model.limitNotice(group) {
        say(notice, by: job.member.author, .failed, in: group)
        break
      }
      // Projeto ou bot apagado no meio: não responde por quem não existe mais.
      guard let turn = await turn(job, group: group) else { continue }
      let author = job.member.author
      model.setWriting(author, in: group)
      model.setState(.working(""), for: job.member.ref.id)
      model.setDoing(job.text, for: job.member.ref.id)
      var delegated = false, use = GroupUse()
      do {
        let answer = try await runner.groupTurn(turn) { [weak self] step in
          guard let self else { return }
          switch step {
          case .waiting(let on): self.model.setState(on ? .waiting : .working(""), for: job.member.ref.id)
          case .used(let value): use = value
          case .passed(let persona, let question):
            delegated = true
            self.say(question, by: author, .passed(to: .team(persona)), in: group)
            self.model.setWriting(.team(persona), in: group)
          case .answered(let persona, let reply, let failed):
            self.say(reply, by: .team(persona), failed ? .failed : .said, in: group)
            self.model.setWriting(author, in: group)
          }
        }
        try Task.checkCancellation()
        var said = answer, next: [Job] = []
        if group != ProjectBook.board {
          let colleagues = model.members(of: group).filter { $0.id != job.member.id }
          let (rest, asked) = GroupHandoff.split(answer, colleagues: colleagues.map(\.name))
          said = rest
          for (name, request) in asked {
            guard let colleague = colleagues.first(where: { $0.name == name }) else { continue }
            next.append(Job(member: colleague, text: request, from: job.member))
          }
        }
        if !said.isEmpty { say(said, by: author, delegated ? .summary : .said, in: group) }
        model.record(use, bot: job.member.ref.id, request: job.text, answer: said, failed: false, in: group)
        for pass in next {
          guard passes < most else {
            say(tr("Parei aqui: este pedido já foi passado \(most) vezes. Me diga se continuo.", "I stopped here: this request was already passed on \(most) times. Tell me if I should go on."), by: author, .failed, in: group)
            break
          }
          passes += 1
          say(pass.text, by: author, .passed(to: pass.member.author), in: group)
          if case .bot(let id) = author { model.note(tr("passou trabalho para \(pass.member.name)", "passed work to \(pass.member.name)"), bot: id, in: group) }
          queue.append(pass)
        }
      } catch {
        // Parado pela pessoa não é falha.
        model.record(use, bot: job.member.ref.id, request: job.text, answer: Task.isCancelled ? tr("Parado por você.", "Stopped by you.") : error.localizedDescription, failed: true, in: group)
        if !Task.isCancelled { say(error.localizedDescription, by: author, .failed, in: group) }
      }
      model.setState(.free, for: job.member.ref.id)
      model.setDoing(nil, for: job.member.ref.id)
    }
  }

  private func say(_ text: String, by author: GroupMessage.Author, _ kind: GroupMessage.Kind, in group: String) {
    model.receive(GroupMessage(author: author, text: text, date: .now, kind: kind), in: group)
  }

  // MARK: O que cada um recebe

  private func turn(_ job: Job, group: String) async -> GroupTurn? {
    let history = transcript(group, for: job)
    let attached = attachments.recent(model.messages(group).filter { $0.author == .you }.map { $0.attachments ?? [] })
    switch job.member.author {
    case .you: return nil
    case .team(let persona):
      let agent = AgentRef(role: job.member.ref.role, id: job.member.ref.id, project: group)
      return GroupTurn(
        agent: agent, text: job.text, transcript: history,
        instructions: await team(persona)
          + "\nEsta é a Diretoria, o grupo da equipe toda com o usuário. As mensagens dos outros vêm com o nome de quem falou. Responda só por você, sem escrever o seu nome na frente e sem repetir o que já foi dito.",
        attached: attached)
    case .bot(let id):
      guard let project = model.project(group), let bot = project.bots.first(where: { $0.id == id }) else { return nil }
      return GroupTurn(
        agent: job.member.ref, text: job.text, transcript: history,
        instructions: Self.instructions(bot, in: project, from: job.from?.name), folder: project.folder,
        choice: bot.model, work: bot.job.work, access: bot.access, delegated: true,
        avoidsBilled: project.monthlyLimit != nil, attached: attached)
    }
  }

  static func instructions(_ bot: ProjectBot, in project: Project, from: String?) -> String {
    let others = project.bots.filter { $0.id != bot.id }
    var lines = [
      "Você é \(bot.name), bot do projeto \(project.name) no HeyChomp. Função: \(bot.job.title(false)).",
      "O que você faz, nas palavras do usuário: \(bot.brief.isEmpty ? "não descrito; siga a sua função" : bot.brief)",
    ]
    if !project.about.isEmpty { lines.append("Sobre o projeto: \(project.about)") }
    lines.append(project.folder.map { "Pasta do projeto: \($0). Trabalhe só nela. Para criar, editar, abrir, mover ou apagar arquivos use write_file, edit_file, open_file, move_file, make_folder e delete_file, com o caminho dentro da pasta: o app mostra o pedido e a pessoa permite. Para testar, compilar, usar git ou instalar algo, use run_command. Faça em vez de mandar colar comandos no Terminal, mesmo que antes na conversa alguém tenha dito que não dava. Só diga que não conseguiu depois de tentar." }
      ?? "O projeto não tem pasta escolhida: você não enxerga arquivos. Se precisar, peça ao usuário para escolher uma em Projetos.")
    if !others.isEmpty {
      lines.append("Colegas no grupo: " + others.map { "\($0.name) (\($0.job.title(false))\($0.brief.isEmpty ? "" : ": \($0.brief)"))" }.joined(separator: "; ") + ".")
      lines.append("Quando uma parte do trabalho for de um colega, faça a sua e termine com uma linha só, neste formato: @Nome: pedido completo. Não use isso para agradecer, avisar ou devolver o que já está pronto.")
    }
    if project.sprints { lines.append(sprint(bot, in: project)) }
    lines.append(AdaAgentInstructions.plainReply)
    if let from { lines.append("Este pedido veio de \(from), seu colega, e não direto do usuário.") }
    lines.append("As mensagens dos outros vêm com o nome de quem falou. Responda no idioma do usuário, direto, sem o seu nome na frente. Nunca diga que fez, leu ou testou algo que não fez; se faltar acesso ou ferramenta, diga o que falta.")
    lines.append("Agora: \(Date().formatted(.iso8601.timeZone(separator: .colon))), fuso \(TimeZone.current.identifier).")
    return lines.joined(separator: "\n")
  }

  /// O ritmo da equipe: cada função sabe quando entra, o que entrega e para quem passa.
  static func sprint(_ bot: ProjectBot, in project: Project) -> String {
    func name(_ job: BotJob) -> String? { project.bots.first { $0.job == job }?.name }
    let po = name(.product) ?? "", dev = name(.developer) ?? "", qa = name(.quality) ?? ""
    let builds = [name(.architecture).map { "\($0) decide como fazer" }, name(.design).map { "\($0) descreve a tela, se a tarefa muda uma" }].compactMap { $0 }
    var lines = [
      "Esta equipe trabalha em sprint, como em uma empresa. Ordem: \(([ "\(po) planeja e o usuário aprova" ] + builds + ["\(dev) faz", "\(qa) testa"] + (name(.architecture).map { ["\($0) revisa"] } ?? []) + ["\(po) fecha"]).joined(separator: "; ")). Pule quem não tem o que fazer na tarefa.",
      project.folder == nil ? "Sem pasta, o quadro da sprint fica na própria conversa."
        : "O quadro é o arquivo SPRINT.md na pasta do projeto: a meta e as tarefas, cada uma com critério de pronto, responsável e estado (a fazer, fazendo, em teste, pronta). Leia antes de começar e mude só o que você fez.",
    ]
    switch bot.job {
    case .product:
      lines.append("A sua parte: em pedido novo, escreva a meta e até cinco tarefas pequenas, mostre ao usuário e PARE para ele aprovar, sem chamar ninguém. Aprovado, passe a primeira tarefa a \(name(.architecture) ?? dev). Tarefa pronta e revisada: passe a próxima. Na última, feche a sprint: o que ficou pronto, o que não foi testado e o que o usuário precisa decidir.")
    case .architecture:
      lines.append("A sua parte: antes do código, diga em poucas linhas quais arquivos mudar, o caminho mais simples e os riscos, e passe a \(name(.design).map { "\($0) se a tela muda, ou direto a " } ?? "")\(dev). Depois do teste, revise a mudança. Erro que importa volta para \(dev); se estiver certo, passe a \(po).")
    case .design:
      lines.append("A sua parte: leia como o app já é, descreva a tela da tarefa com os textos exatos e passe a \(dev).")
    case .developer:
      lines.append("A sua parte: só a tarefa que recebeu. Mude os arquivos, rode o que der para testar e passe a \(qa) dizendo o que mudou e como conferir.")
    case .quality:
      lines.append("A sua parte: rode os testes de verdade e tente quebrar a tarefa pelo critério de pronto. Falhou: devolva a \(dev) com os passos para repetir. Se a mesma falha voltar duas vezes, pare e conte ao usuário. Passou: passe a \(name(.architecture) ?? po) dizendo o que viu funcionar e o que não deu para testar.")
    case .content, .research:
      lines.append("Você entra quando um colega ou o usuário chamar, e devolve o resultado a quem pediu.")
    }
    lines.append("Commit, push e publicação só quando o usuário pedir.")
    return lines.joined(separator: "\n")
  }

  private func transcript(_ group: String, for job: Job) -> [TranscriptEntry] {
    var messages = model.messages(group).filter { $0.kind != .failed }
    // O pedido que abre o turno vai separado; aqui só entra se alguém já respondeu a ele.
    if let last = messages.last, last.text == job.text { messages.removeLast() }
    let names = Dictionary(model.members(of: group).map { ($0.author, $0.name) }, uniquingKeysWith: { first, _ in first })
    return messages.suffix(Self.maxHistory).map { message in
      let own = message.author == job.member.author
      let who = message.author == .you ? "Usuário" : name(message.author, names)
      var text = message.text
      if case .passed(let to) = message.kind { text = "passou para \(name(to, names)): \(text)" }
      return TranscriptEntry(id: message.id, role: own ? "assistant" : "user", text: own ? text : "\(who): \(text)", date: message.date)
    }
  }
  private func name(_ author: GroupMessage.Author, _ names: [GroupMessage.Author: String]) -> String {
    if case .team(let persona) = author { return persona.title }
    return names[author] ?? "Bot removido"
  }
}

extension BotJob {
  /// O tipo de trabalho que decide o modelo no Automático.
  var work: WorkKind {
    switch self {
    case .developer, .quality: .code
    case .architecture: .hard
    case .research: .research
    case .content: .writing
    case .product, .design: .everyday
    }
  }
}
