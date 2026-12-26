import Foundation

/// Um cartão que a IA preenche para qualquer assunto. Ela só escreve o conteúdo;
/// tamanho, lugar, cor e movimento são do app.
enum LessonBoard: Sendable, Equatable {
    struct Mark: Sendable, Equatable { let year: Int, fact: String }
    struct Figure: Sendable, Equatable { let value: Double, label: String, prefix: String, unit: String }
    struct Bar: Sendable, Equatable { let name: String, value: Double, written: String }
    enum Term: Sendable, Equatable { case text(String), fraction(String, String) }
    struct Step: Sendable, Equatable { let terms: [Term], note: String }
    /// Desenhos que o app já sabe fazer; a IA só chama pelo nome.
    enum Drawing: String, Sendable, Equatable, CaseIterable { case engine = "motor", solar = "sistema", dna, gradient = "gradiente", curved = "espaco", disk = "disco" }

    case person(name: String, dates: String, what: String)
    case timeline([Mark])
    case points(title: String, [String])
    case steps([String])
    case compare(sides: [String], rows: [[String]])
    case figures([Figure])
    case bars([Bar])
    case curve(from: String, to: String, value: String, note: String, [Double])
    case layers([String])
    case place(name: String, what: String, latitude: Double, longitude: Double)
    case sum([Step])
    case code([String], focus: Int?, output: String)
    case ideas(center: String, [String])
    case likeness([[String]])
    case drawing(Drawing)

    /// Datas, números e lugares saem da memória da IA, e a curva mostra só a forma: o cartão avisa.
    func caution(_ en: Bool) -> String? {
        switch self {
        case .person(_, let dates, _) where !dates.isEmpty: en ? "from memory" : "de memória"
        case .timeline, .figures, .bars, .place: en ? "from memory" : "de memória"
        case .curve: en ? "sketch" : "ilustração"
        default: nil
        }
    }

    func title(_ en: Bool) -> String {
        switch self {
        case .person: en ? "Who it is" : "Quem é"
        case .timeline: en ? "Timeline" : "Linha do tempo"
        case .points: en ? "Main points" : "Pontos principais"
        case .steps: en ? "How it works" : "Como funciona"
        case .compare: en ? "Side by side" : "Lado a lado"
        case .figures: en ? "In numbers" : "Em números"
        case .bars: en ? "Sizes" : "Tamanhos"
        case .curve: en ? "How it changes" : "Como varia"
        case .layers: en ? "Inside" : "Por dentro"
        case .place: en ? "Where it is" : "Onde fica"
        case .sum: en ? "The math" : "Conta"
        case .code: en ? "Code" : "Código"
        case .ideas: en ? "Connected ideas" : "Ideias ligadas"
        case .likeness: en ? "It's like this" : "É como se fosse"
        case .drawing(let kind):
            switch kind {
            case .engine: en ? "Four-stroke engine" : "Motor a quatro tempos"
            case .solar: en ? "Solar system" : "Sistema solar"
            case .dna: "DNA"
            case .gradient: en ? "Learning from the error" : "Aprender com o erro"
            case .curved: en ? "Curved space" : "Espaço curvo"
            case .disk: en ? "Disk of light" : "Disco de luz"
            }
        }
    }
}
