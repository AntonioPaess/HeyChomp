import Foundation

/// O traço que diferencia um bot da família: corpo e olhos são sempre os mesmos.
struct BotLook: Codable, Equatable, Sendable {
    enum Trait: String, Codable, CaseIterable, Sendable { case glasses, phones, cap, tie, pencil, sprout
        func title(_ en: Bool) -> String {
            switch self {
            case .glasses: en ? "Glasses" : "Óculos"
            case .phones: en ? "Headphones" : "Fone"
            case .cap: en ? "Cap" : "Boné"
            case .tie: en ? "Tie" : "Gravata"
            case .pencil: en ? "Pencil" : "Lápis"
            case .sprout: en ? "Sprout" : "Broto"
            }
        }
    }
    enum Paint: String, Codable, CaseIterable, Sendable { case blue, coral, gold, pink, teal
        func title(_ en: Bool) -> String {
            switch self {
            case .blue: en ? "Blue" : "Azul"
            case .coral: "Coral"
            case .gold: en ? "Gold" : "Dourado"
            case .pink: en ? "Pink" : "Rosa"
            case .teal: en ? "Teal" : "Verde-água"
            }
        }
    }
    var trait: Trait = .glasses
    var paint: Paint = .blue
}

enum BotJob: String, Codable, CaseIterable, Sendable {
    case developer, architecture, product, design, quality, review, content, research
    func title(_ en: Bool) -> String {
        switch self {
        case .developer: en ? "Developer" : "Desenvolvedor"
        case .architecture: en ? "Architecture" : "Arquitetura"
        case .product: en ? "Product" : "Produto"
        case .design: "Design"
        case .quality: en ? "Quality" : "Qualidade"
        case .review: en ? "Reviewer" : "Revisor"
        case .content: en ? "Content" : "Conteúdo"
        case .research: en ? "Research" : "Pesquisa"
        }
    }
    /// O traço sugerido pela função; a pessoa pode trocar.
    var trait: BotLook.Trait {
        switch self { case .developer: .glasses; case .architecture: .cap; case .product: .tie; case .design: .pencil; case .quality: .sprout; case .review: .glasses; case .content: .phones; case .research: .sprout }
    }
}

struct ProjectBot: Identifiable, Codable, Equatable, Sendable {
    var id = UUID().uuidString
    var name = ""
    var job = BotJob.developer
    var look = BotLook()
    /// O que ele faz, nas palavras da pessoa. Vira a instrução do bot.
    var brief = ""
    /// `nil` é o Automático.
    var model: ModelRef?
    var access = AccessLevel.askAlways
    /// A função escrita pela pessoa. Vazia, vale a da lista (`job`).
    var role: String?
    /// A quem ele passa tarefa (ids; `anyone` é qualquer colega). `nil` segue a função.
    var passesTo: [String]?
    /// O colega cuja IA ele não pode usar; "" é tanto faz. `nil` segue a função.
    var differsFrom: String?
    /// Espera a pessoa permitir antes de passar a tarefa adiante.
    var asksFirst: Bool?
    static let anyone = "*"
    /// A função da lista; quem tem função própria não tem uma.
    var duty: BotJob? { role == nil ? job : nil }
    func title(_ en: Bool) -> String { role ?? job.title(en) }
    /// Testa ou revisa o trabalho dos outros.
    var checks: Bool { duty == .quality || duty == .review }
    /// Faz o que é entregue: código, tela ou texto. Vale também para quem tem função própria.
    var makes: Bool { [.developer, .design, .content].contains(job) }
}

/// Um pedido que um bot atendeu: o que foi pedido, quem respondeu e o que consumiu.
struct BotRun: Identifiable, Codable, Equatable, Sendable {
    /// O consumo em um modelo. `usd` é preço de tabela; `brl`, o mesmo valor no câmbio do dia.
    struct Use: Codable, Equatable, Sendable {
        var provider: ProviderID
        var model: String
        var tokens: Int?
        /// Do total, o que o bot leu (pedido, conversa, memória, arquivos) e o que veio do cache.
        var read: Int?
        var cached: Int?
        var usd: Decimal?
        var brl: Decimal?
        var ref: ModelRef { ModelRef(provider: provider, model: model, account: nil) }
    }
    var id = UUID().uuidString
    var date: Date
    var bot: String
    var request: String
    var answer: String
    var seconds: Double
    var failed = false
    var uses: [Use] = []
    /// Quem passou o trabalho; vazio quando a pessoa pediu direto.
    var from: String? = nil
    /// A conversa do pedido; apagada a conversa, o texto some daqui.
    var conversation: String? = nil
    var brl: Decimal { uses.compactMap(\.brl).reduce(0, +) }
    var tokens: Int { uses.compactMap(\.tokens).reduce(0, +) }
}

/// O uso de um projeto em um mês, somado dos pedidos guardados.
struct ProjectUsage: Equatable {
    struct Line: Equatable, Identifiable { var ref: ModelRef; var answers = 0; var tokens = 0; var brl = Decimal(0); var unpriced = 0; var id: String { ref.provider.rawValue + "/" + ref.model } }
    var brl = Decimal(0)
    var answers = 0
    /// Respostas sem preço informado: aparecem na conta, mas não no valor.
    var unpriced = 0
    /// Respostas de antes da medição: ninguém sabe quanto usaram.
    var unmeasured = 0
    /// Nada a somar, mas houve uso: mostrar zero seria mentira.
    var unknown: Bool { brl == 0 && unmeasured + unpriced > 0 }
    var lines: [Line] = []
    /// Por bot, do que mais usou para o que menos usou.
    struct Share: Equatable, Identifiable { var id: String; var brl = Decimal(0); var tokens = 0; var answers = 0; var failures = 0; var average: Decimal { answers > 0 ? brl / Decimal(answers) : 0 } }
    var bots: [Share] = []
    var failures = 0
    /// Do consumo informado, a parte que foi leitura.
    var readPart: Double?
    /// Valor por dia do mês, do dia 1 até hoje.
    var days: [Decimal] = []

    init(_ runs: [BotRun], month: Date, calendar: Calendar = .current) {
        days = Array(repeating: 0, count: calendar.component(.day, from: month))
        var byModel: [String: Line] = [:], byBot: [String: Share] = [:], read = 0, measured = 0
        for run in runs where calendar.isDate(run.date, equalTo: month, toGranularity: .month) {
            if run.failed { failures += 1 } else { answers += 1 }
            var share = byBot[run.bot] ?? Share(id: run.bot)
            if run.failed { share.failures += 1 } else { share.answers += 1 }
            if run.uses.isEmpty, !run.failed { unmeasured += 1 }
            if run.uses.contains(where: { $0.brl == nil }) { unpriced += 1 }
            let day = calendar.component(.day, from: run.date) - 1
            for use in run.uses {
                var line = Line(ref: use.ref); line = byModel[line.id] ?? line
                line.answers += 1; line.tokens += use.tokens ?? 0
                if let value = use.brl { line.brl += value; brl += value; if days.indices.contains(day) { days[day] += value } } else { line.unpriced += 1 }
                byModel[line.id] = line
                share.brl += use.brl ?? 0; share.tokens += use.tokens ?? 0
                if let part = use.read { read += part; measured += use.tokens ?? 0 }
            }
            byBot[run.bot] = share
        }
        readPart = measured > 0 ? Double(read) / Double(measured) : nil
        bots = byBot.values.sorted { ($0.brl, $0.tokens, $1.id) > ($1.brl, $1.tokens, $0.id) }
        lines = byModel.values.sorted { ($0.brl, $0.tokens, $0.answers, $1.id) > ($1.brl, $1.tokens, $1.answers, $0.id) }
    }
}

struct Project: Identifiable, Codable, Equatable, Sendable {
    struct Entry: Identifiable, Codable, Equatable, Sendable { var id = UUID().uuidString; var date: Date; var bot: String?; var text: String }
    var id = UUID().uuidString
    var name = ""
    var about = ""
    /// O que vale para todos os bots, escrito pela pessoa ou trazido pelo modelo. Ausente antes da 203.
    var rules: String?
    var folder: String?
    var bots: [ProjectBot] = []
    /// O acesso com que cada bot novo começa.
    var access = AccessLevel.askAlways
    var monthlyLimit: Decimal?
    var entries: [Entry] = []
    /// Do mais novo para o mais antigo. Ausente nos projetos criados antes da 143.
    var runs: [BotRun]?
    var history: [BotRun] { runs ?? [] }
    /// O último bilhete de cada bot: o que fez e o que falta. Só neste Mac.
    struct Note: Codable, Equatable, Sendable { var date: Date; var text: String }
    var notes: [String: Note]?
    /// Com quem planeja, quem faz e quem testa, a equipe trabalha em sprint.
    var sprints: Bool { Set(bots.compactMap(\.duty)).isSuperset(of: [.product, .developer, .quality]) }
    func bot(_ duty: BotJob) -> ProjectBot? { bots.first { $0.duty == duty } }

    /// Quem pode receber tarefa deste bot. Perguntar é livre; tarefa só anda por aqui.
    func receivers(of bot: ProjectBot) -> [ProjectBot] {
        let open = chosenReceivers(of: bot)
        // Norma da função: o que o revisor achou passa por quem decide, não vai direto a quem fez.
        guard !open.isEmpty, let judge = judge(for: bot) else { return open }
        return open.filter { !$0.makes && $0.id != judge.id } + [judge]
    }
    /// Quem decide o que fazer com os achados deste bot. Só o revisor tem um: teste que falha volta direto a quem fez.
    func judge(for bot: ProjectBot) -> ProjectBot? { bot.duty == .review ? triager : nil }
    /// A arquitetura; sem ela, quem planeja.
    var triager: ProjectBot? { self.bot(.architecture) ?? self.bot(.product) }
    private func chosenReceivers(of bot: ProjectBot) -> [ProjectBot] {
        let others = bots.filter { $0.id != bot.id }
        if let chosen = bot.passesTo { return chosen.contains(ProjectBot.anyone) ? others : others.filter { chosen.contains($0.id) } }
        guard sprints, let duty = bot.duty else { return others }
        let flow: [BotJob]
        switch duty {
        case .product: flow = self.bot(.architecture) == nil ? [.design, .developer] : [.architecture]
        case .architecture: flow = [.design, .developer, .review, .product]
        case .design: flow = [.developer]
        case .developer: flow = [.quality, .review]
        case .quality: flow = [.design, .developer, .review, self.bot(.architecture) == nil ? .product : .architecture]
        case .review: flow = [.design, .developer, self.bot(.architecture) == nil ? .product : .architecture]
        case .content, .research: return others
        }
        // Quem está fora do ritmo da sprint (pesquisa, conteúdo, função própria) pode ser chamado por todos.
        let paced: Set<BotJob> = [.product, .architecture, .design, .developer, .quality, .review]
        return others.filter { other in other.duty.map { flow.contains($0) || !paced.contains($0) } ?? true }
    }

    /// O colega cuja IA este bot evita. Na sprint, quem testa ou revisa não usa a IA de quem fez.
    func rival(of bot: ProjectBot) -> ProjectBot? {
        if let chosen = bot.differsFrom { return bots.first { $0.id == chosen && $0.id != bot.id } }
        return sprints && bot.checks ? self.bot(.developer) : nil
    }
    /// Só o que a tela de edição muda. Bots, atividade e consumo continuam os de agora.
    mutating func edit(from form: Project) {
        name = form.name; about = form.about; rules = form.rules; folder = form.folder; access = form.access; monthlyLimit = form.monthlyLimit
    }
}

/// Uma fala dentro de um grupo.
struct GroupMessage: Identifiable, Codable, Equatable, Sendable {
    enum Author: Codable, Equatable, Hashable, Sendable { case you, team(LocalChatPersona), bot(String) }
    enum Kind: Codable, Equatable, Sendable { case said, passed(to: Author), asked(to: Author), summary, failed }
    var id = UUID().uuidString
    var author: Author
    var text: String
    var date: Date
    var kind = Kind.said
    /// Quem esta fala marca: a pessoa, que recebe um aviso, ou um colega.
    var calls: Author? = nil
    var attachments: [ChatAttachment]? = nil
    /// Usou dados de saúde: fica só neste Mac.
    var stays: Bool? = nil
    /// Na pergunta, o próprio id. Nas falas da equipe, o id da pergunta que iniciou o turno.
    /// O histórico antigo e as falas recebidas pela nuvem podem não ter esse vínculo.
    var questionID: String? = nil
    /// Um aviso durante o trabalho não confirma que a pergunta foi respondida.
    var progress: Bool? = nil
    var isAnswer: Bool { author != .you && progress != true && (kind == .said || kind == .summary) && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// Pergunta à Diretoria cujo trabalho não terminou: a saúde ainda pode entrar, então o par fica neste Mac.
    /// Se o trabalho parou, falhou ou o app fechou no meio, continua assim.
    var pending: Bool? = nil
    /// O modelo que respondeu, quando a fala veio do iPhone.
    var by: String? = nil
}

struct ProjectBook: Codable, Equatable, Sendable {
    /// Registros gravados antes da 154 podiam guardar uma chave escrita no pedido.
    func cleaned() -> ProjectBook {
        func clean(_ run: BotRun) -> BotRun { var run = run; run.request = SecretRedactor.redact(run.request); run.answer = SecretRedactor.redact(run.answer); return run }
        var book = self
        book.team = team?.map(clean)
        for at in book.projects.indices {
            book.projects[at].runs = book.projects[at].runs?.map(clean)
            for entry in book.projects[at].entries.indices { book.projects[at].entries[entry].text = SecretRedactor.redact(book.projects[at].entries[entry].text) }
        }
        return book
    }
    /// O grupo da equipe fixa.
    static let board = "diretoria"
    var projects: [Project] = []
    /// Por grupo: `board` ou o id do projeto.
    var messages: [String: [GroupMessage]] = [:]
    /// O que a equipe fixa fez, do mais novo para o mais antigo. Ausente antes da 145.
    var team: [BotRun]?
}
