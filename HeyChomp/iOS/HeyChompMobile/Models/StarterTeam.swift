import Foundation

/// As mesmas equipes prontas do Mac. O trabalho de cada um é o que dá para fazer conversando:
/// no iPhone os bots não abrem arquivos nem rodam código.
enum StarterTeam: String, CaseIterable, Identifiable {
    case blank, app, content, idea, clients, study
    var id: Self { self }

    var title: String {
        switch self {
        case .blank: tr("Em branco", "Blank")
        case .app: tr("App ou site", "App or site")
        case .content: tr("Conteúdo", "Content")
        case .idea: tr("Validar uma ideia", "Test an idea")
        case .clients: tr("Clientes e vendas", "Clients and sales")
        case .study: tr("Estudos", "Studies")
        }
    }

    private var seats: [(name: String, role: Bot.Role, job: String)] {
        switch self {
        case .blank: []
        case .app: [
            ("PO", .product, tr("Transforma o meu pedido em até cinco tarefas pequenas e diz o que precisa estar pronto em cada uma.", "Turns my request into up to five small tasks and says what done means for each.")),
            ("CTO", .architecture, tr("Sugere como fazer com a menor mudança, compara caminhos e aponta os riscos.", "Suggests how to build it with the least change, compares paths and points out risks.")),
            ("Designer", .design, tr("Descreve cada tela: o que aparece, em que ordem, e como fica vazia, carregando e com erro.", "Describes each screen: what appears, in what order, and the empty, loading and error states.")),
            ("Dev", .developer, tr("Tira dúvidas de código e escreve trechos curtos, dizendo o que não foi testado.", "Answers code questions and writes short snippets, saying what was not tested.")),
            ("QA", .quality, tr("Monta o roteiro de teste de cada tarefa e lembra os casos que costumam falhar.", "Writes the test script for each task and recalls the cases that usually fail.")),
        ]
        case .content: [
            (tr("Pesquisador", "Researcher"), .research, tr("Levanta perguntas e ângulos sobre o tema e avisa o que precisa ser conferido em uma fonte.", "Raises questions and angles on the topic and flags what must be checked against a source.")),
            (tr("Redator", "Writer"), .content, tr("Escreve no meu tom, com três começos diferentes e um texto pronto.", "Writes in my voice, with three different openings and one finished text.")),
            (tr("Revisor", "Reviewer"), .quality, tr("Corta o que não tem prova e lista as correções antes de eu publicar.", "Cuts what has no proof and lists the corrections before I publish.")),
        ]
        case .idea: [
            (tr("Mercado", "Market"), .research, tr("Lista o que preciso descobrir sobre clientes, preços e concorrentes, e como descobrir.", "Lists what I need to learn about customers, prices and competitors, and how to learn it.")),
            (tr("Cético", "Skeptic"), .product, tr("Procura o motivo de a ideia não funcionar e o teste mais barato para tirar a dúvida.", "Looks for why the idea would fail and the cheapest test to settle it.")),
            (tr("Página", "Pitch"), .content, tr("Escreve a página e a mensagem para os dez primeiros interessados.", "Writes the page and the message for the first ten prospects.")),
        ]
        case .clients: [
            (tr("Atendimento", "Support"), .content, tr("Rascunha a resposta ao cliente. Nunca promete prazo ou preço que eu não disse.", "Drafts the reply to the client. Never promises a date or price I did not give.")),
            (tr("Propostas", "Proposals"), .research, tr("Monta propostas com o que o cliente pediu e aponta o que falta perguntar.", "Builds proposals from what the client asked and points out what is still missing.")),
        ]
        case .study: [
            ("Tutor", .research, tr("Explica passo a passo, faz perguntas e corrige sem dar logo a resposta.", "Explains step by step, asks questions and corrects without giving the answer away.")),
            (tr("Revisão", "Review"), .content, tr("Transforma o que eu contar em um resumo curto e dez perguntas. Repete as que eu errar.", "Turns what I tell it into a short summary and ten questions. Repeats the ones I get wrong.")),
        ]
        }
    }

    var bots: [Bot] {
        seats.enumerated().map { index, seat in
            Bot(name: seat.name, job: seat.job, color: Bot.colors[index % Bot.colors.count], trait: seat.role.trait, role: seat.role)
        }
    }
}
