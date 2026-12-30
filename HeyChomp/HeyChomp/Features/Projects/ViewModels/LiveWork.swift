import SwiftUI

/// Quem trabalha agora, em quê, e cada passo que já deu. Fica fora do `ProjectsViewModel` para um passo novo
/// redesenhar só o painel, e não a conversa inteira.
@MainActor final class LiveWork: ObservableObject {
    struct Row: Identifiable, Equatable {
        /// De quem é a vez. Quem fala por ela pode ser um colega respondendo a uma pergunta.
        let id: String
        var author: GroupMessage.Author
        /// A tarefa de cada um que fala por esta vez.
        var tasks: [GroupMessage.Author: String] = [:]
        var since: Date
        var gesture = WorkGesture.thinking
        var log: [GroupMessage.Author: [WorkStep]] = [:]
        /// A IA de cada um que fala por esta vez, e a última troca no meio do trabalho.
        var models: [GroupMessage.Author: ModelRef] = [:]
        var swap: Swap?
        /// Terminou: para quem passou o trabalho.
        var done: [GroupMessage.Author]?
        var steps: [WorkStep] { log[author] ?? [] }
        var task: String { tasks[author] ?? "" }
        var model: ModelRef? { models[author] }
        var now: WorkStep? { steps.last { $0.state == .going } }
        /// A cena acompanha o passo; pensando, fica a do último.
        var act: WorkStep.Act { now?.act ?? (gesture == .answering ? .changing : steps.last?.act ?? .checking) }
    }
    struct Swap: Equatable { var at = Date.now; var cause: FailureCause }
    @Published private(set) var rows: [String: [Row]] = [:]
    private let farewell: Duration
    init(farewell: Duration = .seconds(4)) { self.farewell = farewell }

    func enter(_ id: String, _ author: GroupMessage.Author, task: String? = nil, in group: String) {
        let task = task.map(Self.short)
        if let old = rows[group]?.first(where: { $0.id == id }), old.done == nil {
            change(id, in: group) { row in
                if row.author != author { row.author = author; row.since = .now; row.gesture = .thinking; row.swap = nil }
                if let task { row.tasks[author] = task }
            }
        } else {
            rows[group, default: []].removeAll { $0.id == id }
            rows[group, default: []].append(Row(id: id, author: author, tasks: task.map { [author: $0] } ?? [:], since: .now))
        }
    }
    /// O nome que a própria IA deu para cada apelido ("opus"), para mostrar a versão certa desde o começo.
    private(set) var known: [ModelRef: ModelRef] = [:]
    func model(_ model: ModelRef, cause: FailureCause? = nil, of id: String, in group: String) {
        change(id, in: group) { row in
            if let old = row.model, old != model, cause == nil, old.provider == model.provider, known[model] == nil, !known.values.contains(old) { known[old] = model }
            row.models[row.author] = known[model] ?? model
            if let cause { row.swap = Swap(cause: cause) }
        }
    }
    /// Curto, para caber na linha: "Opus 5.6", "GPT-6.2 Sol". Vazio enquanto a IA não disse qual é.
    static func name(_ model: ModelRef?) -> String {
        guard var model, model.model != "default", !model.model.isEmpty else { return "" }
        model.model = model.model.replacingOccurrences(of: #"(\[\w+\]|-20\d{6})$"#, with: "", options: .regularExpression)
        let title = ModelName.title(model)
        return title.hasPrefix("Claude ") ? String(title.dropFirst(7)) : title
    }
    static func why(_ cause: FailureCause, _ en: Bool) -> String {
        switch cause {
        case .usageLimit, .rateLimit: en ? "Limit reached, switched AI" : "Limite acabou, trocou de IA"
        case .noCredit: en ? "Out of credit, switched AI" : "Crédito acabou, trocou de IA"
        case .authentication: en ? "Signed out, switched AI" : "Conta saiu, trocou de IA"
        case .contextLimit: en ? "Request too long, switched AI" : "Pedido não coube, trocou de IA"
        default: en ? "AI failed, switched to another" : "A IA falhou, trocou por outra"
        }
    }
    func gesture(_ next: WorkGesture, of id: String, in group: String) { change(id, in: group) { $0.gesture = next } }
    func step(_ step: WorkStep, of id: String, in group: String) {
        change(id, in: group) { row in
            var list = row.steps
            if let at = list.lastIndex(where: { $0.id == step.id }) {
                // Quem avisa o fim às vezes não repete o que era.
                var next = step; if next.targets.isEmpty { next.targets = list[at].targets }; if next.note.isEmpty { next.note = list[at].note }
                list[at] = next
                if at > 0, let one = list[at - 1].joins(next) { list[at - 1] = one; list.remove(at: at) }
            } else { list.append(step) }
            row.log[row.author] = list
        }
    }
    /// Um passo que só avisa que acabou, pelo número dele.
    func ended(_ step: String, failed: Bool, of id: String, in group: String) {
        guard var one = rows[group]?.first(where: { $0.id == id })?.steps.last(where: { $0.id == step }) else { return }
        one.state = failed && one.act != .checking ? .failed : .done
        self.step(one, of: id, in: group)
    }
    /// Terminou bem: comemora um instante e sai. Parado ou com falha, sai na hora: a conversa já diz por quê.
    func finish(_ id: String, to: [GroupMessage.Author], in group: String) {
        change(id, in: group) { $0.done = to }
        let farewell = farewell
        Task { [weak self] in
            try? await Task.sleep(for: farewell)
            guard let self, rows[group]?.first(where: { $0.id == id })?.done != nil else { return }
            leave(id, in: group)
        }
    }
    func leave(_ id: String, in group: String) {
        guard rows[group]?.contains(where: { $0.id == id }) == true else { return }
        rows[group]?.removeAll { $0.id == id }
        if rows[group]?.isEmpty == true { rows[group] = nil }
    }
    /// O grupo parou: só quem está se despedindo fica.
    func close(_ group: String) { for row in rows[group] ?? [] where row.done == nil { leave(row.id, in: group) } }

    private func change(_ id: String, in group: String, _ edit: (inout Row) -> Void) {
        guard let at = rows[group]?.firstIndex(where: { $0.id == id }), var row = rows[group]?[at] else { return }
        edit(&row)
        if rows[group]?[at] != row { rows[group]?[at] = row }
    }

    /// A tarefa em uma linha: sem segredos, sem os nomes marcados no começo nem marcas de texto.
    static func short(_ text: String) -> String {
        for line in WorkStep.hide(text).split(whereSeparator: \.isNewline) {
            var line = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t#*->`"))
            while let name = line.range(of: #"^@\S+\s*"#, options: .regularExpression) { line.removeSubrange(name) }
            line = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "").trimmingCharacters(in: CharacterSet(charactersIn: " :,"))
            if !line.isEmpty { return line.count > 140 ? line.prefix(140) + "…" : line }
        }
        return ""
    }
}
