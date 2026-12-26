import Foundation

/// Um projeto pronto para começar: a equipe já vem com nome, função e o que cada um faz.
/// Tudo pode ser mudado depois. Quem revisa é separado de quem faz, e nada sai sem
/// aprovação. A de app é uma equipe de produto inteira e trabalha em sprint.
enum ProjectTemplate: String, CaseIterable, Sendable {
    case blank, app, content, idea, clients, study

    func title(_ en: Bool) -> String {
        switch self {
        case .blank: en ? "Blank" : "Em branco"
        case .app: en ? "App or site" : "App ou site"
        case .content: en ? "Content" : "Conteúdo"
        case .idea: en ? "Test an idea" : "Validar uma ideia"
        case .clients: en ? "Clients and sales" : "Clientes e vendas"
        case .study: en ? "Studies" : "Estudos"
        }
    }

    private struct Seat { var name: String, job: BotJob, brief: String }

    private func seats(_ en: Bool) -> [Seat] {
        switch self {
        case .blank: []
        case .app: [
            Seat(name: "PO", job: .product, brief: en ? "Turns my request into a sprint: one goal and up to five small tasks, with what done means for each. Shows the plan, waits for my approval and closes the sprint with a summary." : "Transforma o meu pedido em uma sprint: uma meta e até cinco tarefas pequenas, com o que precisa estar pronto em cada uma. Mostra o plano, espera a minha aprovação e fecha a sprint com um resumo."),
            Seat(name: "CTO", job: .architecture, brief: en ? "Decides how to build it with the least change, points out risks and splits the work. Reviews the code at the end, citing file and line. Does not rewrite." : "Decide como fazer com a menor mudança, aponta os riscos e divide o trabalho. No fim, revisa o código e cita arquivo e linha. Não reescreve."),
            Seat(name: "Designer", job: .design, brief: en ? "Describes each screen before the code: what appears, in what order, and the empty, loading and error states. Follows the look the app already has." : "Descreve cada tela antes do código: o que aparece, em que ordem, e como fica vazia, carregando e com erro. Segue o visual que o app já tem."),
            Seat(name: "Dev", job: .developer, brief: en ? "Does one task at a time in as few files as possible. Tests it and says what changed and what could not be tested." : "Faz uma tarefa por vez, no menor número de arquivos. Testa e diz o que mudou e o que não conseguiu testar."),
            Seat(name: "QA", job: .quality, brief: en ? "Runs the tests and tries to break what Dev made. Reports each failure with the steps to repeat it. Approves only what it saw working." : "Roda os testes e tenta quebrar o que o Dev fez. Relata cada falha com o passo a passo para repetir. Só aprova o que viu funcionar."),
        ]
        case .content: [
            Seat(name: en ? "Researcher" : "Pesquisador", job: .research, brief: en ? "Gathers facts on the topic, each with its source and date. Flags what could not be confirmed." : "Junta fatos sobre o tema, cada um com a fonte e a data. Avisa o que não conseguiu confirmar."),
            Seat(name: en ? "Writer" : "Redator", job: .content, brief: en ? "Writes from the research, in my voice. Delivers three different openings and one finished text per network I ask for." : "Escreve a partir da pesquisa, no meu tom. Entrega três começos diferentes e um texto pronto para cada rede pedida."),
            Seat(name: en ? "Reviewer" : "Revisor", job: .product, brief: en ? "Checks the text against the sources and cuts what has no proof. Lists the corrections before I publish." : "Confere o texto contra as fontes e corta o que não tem prova. Lista as correções antes de eu publicar."),
        ]
        case .idea: [
            Seat(name: en ? "Market" : "Mercado", job: .research, brief: en ? "Finds competitors, prices and what customers complain about, with a source for each fact." : "Levanta concorrentes, preços e o que os clientes reclamam deles, com a fonte de cada dado."),
            Seat(name: en ? "Skeptic" : "Cético", job: .product, brief: en ? "Looks for why the idea would fail. Names the biggest doubt and the cheapest test to settle it." : "Procura o motivo de a ideia não funcionar. Diz qual é a maior dúvida e o teste mais barato para tirar essa dúvida."),
            Seat(name: en ? "Pitch" : "Página", job: .content, brief: en ? "Writes the page and the message for the first ten prospects, using only what was confirmed." : "Escreve a página e a mensagem para os dez primeiros interessados, só com o que já foi confirmado."),
        ]
        case .clients: [
            Seat(name: en ? "Support" : "Atendimento", job: .content, brief: en ? "Drafts the reply to the client from the documents in the folder. Never promises a date or price that is not written." : "Rascunha a resposta ao cliente a partir dos documentos da pasta. Nunca promete prazo ou preço que não está escrito."),
            Seat(name: en ? "Contacts" : "Contatos", job: .product, brief: en ? "Keeps the client list in the folder: last contact, next step and who is waiting for a reply." : "Mantém a lista de clientes na pasta: última conversa, próximo passo e quem está sem resposta."),
            Seat(name: en ? "Proposals" : "Propostas", job: .research, brief: en ? "Builds proposals and quotes from what the client asked and points out what is still missing." : "Monta propostas e orçamentos com o que o cliente pediu e aponta o que ainda falta perguntar."),
        ]
        case .study: [
            Seat(name: "Tutor", job: .research, brief: en ? "Explains step by step from the material in the folder, asks questions and corrects without giving the answer away." : "Explica passo a passo com o material da pasta, faz perguntas e corrige sem dar logo a resposta."),
            Seat(name: en ? "Review" : "Revisão", job: .content, brief: en ? "Turns the material into a one-page summary and ten questions. Repeats the ones I get wrong." : "Transforma o material em resumo de uma página e dez perguntas. Repete as que eu errar."),
        ]
        }
    }

    /// Quem falta para o projeto ter a equipe deste modelo, sem mexer em quem já está.
    func missing(in project: Project, _ en: Bool) -> [ProjectBot] {
        let jobs = Set(project.bots.compactMap(\.duty)), names = Set(project.bots.map { $0.name.lowercased() })
        return bots(en, access: project.access).filter { !jobs.contains($0.job) && !names.contains($0.name.lowercased()) }
    }

    func bots(_ en: Bool, access: AccessLevel) -> [ProjectBot] {
        let paints = BotLook.Paint.allCases
        return seats(en).enumerated().map { index, seat in
            ProjectBot(name: seat.name, job: seat.job, look: BotLook(trait: seat.job.trait, paint: paints[index % paints.count]), brief: seat.brief, access: access)
        }
    }
}
