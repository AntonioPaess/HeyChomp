import Foundation

/// A norma de quem revisa e de quem decide. Quem acha um defeito não manda corrigir: passa a quem
/// decide, que compara com o pedido. Sem isso, uma tarefa simples volta para sempre por casos cada vez mais raros.
enum TeamTriage {
  /// Voltas de correção antes de perguntar à pessoa.
  static let rounds = 2
  /// Onde fica o que não é para agora.
  static func list(_ project: Project) -> String { project.isStudy ? "PENDENCIAS.md" : "BUG_REPORT.md" }

  /// Uma ficha por tarefa: quem recebe o trabalho lê uma página, em vez de juntar o pedido pela conversa.
  static let sheet = "Cada tarefa tem uma ficha, um arquivo só dela em docs/tarefas/, com link no quadro: problema, resultado esperado, requisitos, critérios de aceite (até cinco, que se conferem com sim ou não), fora do escopo, arquivos, riscos, como testar, decisões e andamento. Quem planeja cria; quem decide como fazer completa os arquivos e os riscos. Leia a ficha da sua tarefa antes de começar e, ao terminar, troque só o andamento. Faltou informação: pergunte e escreva a resposta na ficha, sem inventar. O que está fora do escopo não reprova a tarefa. Se o projeto já guarda isso em outro lugar, use o de lá."

  private static func serious(_ project: Project) -> String {
    project.isStudy ? "afirmação sem fonte ou com fonte que não diz aquilo, dado ou conta errada, método que não responde à pergunta, plágio ou risco ético"
      : "em uso normal, quebra o que foi pedido, piora algo que funcionava, perde dado ou expõe segredo"
  }

  static func norm(for bot: ProjectBot, in project: Project) -> String? {
    let place = project.folder == nil ? "na conversa, numa lista chamada Para depois" : "em \(list(project)), na pasta do projeto (crie se não existir): título, como repetir, o que acontece e a prioridade"
    if bot.checks {
      let judge = project.judge(for: bot)
      return "Norma da sua função: confira a tarefa pelo pedido e pelo critério de pronto. Para cada achado, diga como repetir, quem é afetado em uso normal e a gravidade: grave (\(serious(project))) ou menor. "
        + (judge.map { "Passe todos os achados de uma vez a \($0.name), com uma linha @\($0.name): e nunca direto a quem fez: \($0.name) decide o que se corrige agora. " }
          ?? "Só o que é grave volta para quem fez, tudo de uma vez e com os passos para repetir. O menor você anota \(place), e a tarefa segue. ")
        + "Depois de uma correção, confira só o que foi corrigido e o que ela pode ter quebrado; não comece outra revisão do zero. Caso raro não reprova a tarefa."
    }
    guard bot.id == project.triager?.id, project.bots.contains(where: { $0.id != bot.id && $0.makes }),
      bot.duty == .architecture || project.bots.contains(where: \.checks) else { return nil }
    return """
      Norma da sua função, a triagem: todo achado de quem testa ou revisa passa por você antes de virar correção. Quem procura defeito sempre acha mais um; você decide se vale a pena agora.
      Antes de o trabalho começar, confira se a tarefa tem critério de pronto com até cinco casos; se não tem, escreva. Ao receber achados, compare cada um com o pedido do usuário e com esse critério e responda com uma linha por achado, com o destino em negrito e o motivo:
      - **Corrigir agora**: \(serious(project)).
      - **Anotar**: é real, mas raro, fora do pedido ou caro demais para o que resolve. Registre \(place). A tarefa segue sem ele.
      - **Perguntar**: a dúvida muda o que o usuário vai receber. Pergunte a ele e pare.
      Mande corrigir só o que é para agora, tudo em um pedido só, dizendo a quem devolver. São no máximo \(rounds) voltas de correção por tarefa. Se nada for para agora, a tarefa está aceita: se o commit e o PR forem com você, faça; se não, passe a quem faz, dizendo que não precisa revisar nem testar de novo, ou conte ao usuário que terminou.
      """
  }

  /// Tarefa que começa agora não conta como correção da anterior.
  static func isNew(_ request: String) -> Bool { request.range(of: "tarefa nova", options: [.anchored, .caseInsensitive]) != nil }

  /// O que muda na vez em que os achados chegam.
  static func now(asked: String, round: Int) -> String {
    let goal = asked.trimmingCharacters(in: .whitespacesAndNewlines)
    return "Chegaram achados: faça a triagem agora. Se for passar outra tarefa, que não é correção desta, comece o pedido com “Tarefa nova:”."
      + (goal.isEmpty ? "" : " O último pedido do usuário foi: “\(goal.prefix(1_200))”.")
      + (round == 0 ? "" : " Esta tarefa já voltou para correção \(round == 1 ? "uma vez" : "\(round) vezes"). Agora só vale corrigir defeito da própria correção ou do que foi pedido; achado novo e raro vai para a lista.")
  }

  static func question(_ left: String, rounds: Int) -> String {
    tr("Esta tarefa já voltou para correção \(rounds) vezes, então paro aqui e pergunto. Ainda falta:\n\n\(left)\n\nCorrijo mais uma vez, ou anoto e encerro?",
       "This task already went back for fixes \(rounds) times, so I'm stopping to ask. Still open:\n\n\(left)\n\nShould I fix it once more, or write it down and close?")
  }
}
