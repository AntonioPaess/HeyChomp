import SwiftUI

/// O que a última tarefa mudou na pasta, no fim da conversa do grupo.
struct TaskCard: View {
    @ObservedObject var ledger = WorkLedger.shared
    let task: TeamTask
    let en: Bool
    /// Alguém trabalhando agora: nada que mexa na pasta fica à mão.
    let busy: Bool
    let open: () -> Void
    let fix: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: Self.count(task.files, en) + (task.undone == nil ? "" : en ? ", undone" : ", desfeito")).font(.system(size: 14))
                    HStack(spacing: 8) { Text(verbatim: "+\(task.added)").foregroundStyle(CompanionStyle.accent); Text(verbatim: "−\(task.removed)").foregroundStyle(CompanionStyle.negative); Text(verbatim: task.title).foregroundStyle(CompanionStyle.muted).lineLimit(1) }.font(.system(size: 12)).monospacedDigit()
                }
                Spacer(minLength: 8)
                if let pull = task.pull, let url = URL(string: pull.url) { Link(destination: url) { Text(verbatim: "PR \(pull.number)" + Self.state(pull, en)) }.font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
                Button(en ? "What changed" : "O que mudou", action: open).buttonStyle(IslandActionStyle(primary: task.pull?.waiting.isEmpty != false)).fixedSize()
            }
            if let pull = task.pull, pull.open, !pull.waiting.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(pull.waiting.prefix(4).enumerated()), id: \.offset) { _, issue in
                        Text(verbatim: issue.kind == .check ? (en ? "The check \(issue.who) failed." : "O teste \(issue.who) falhou.") : "\(issue.who): \(issue.text)").font(.system(size: 13)).lineLimit(2)
                    }
                    if pull.waiting.count > 4 { Text(verbatim: en ? "and \(pull.waiting.count - 4) more" : "e mais \(pull.waiting.count - 4)").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
                    if pull.tries < TeamTask.Pull.maxTries {
                        HStack(spacing: 8) {
                            Button(en ? "Ask for the fix" : "Pedir a correção", action: fix).buttonStyle(IslandActionStyle(primary: true)).disabled(busy)
                            Button(en ? "Not now" : "Agora não") { ledger.change(task.id) { $0.pull?.waiting = [] } }.buttonStyle(IslandActionStyle())
                        }.fixedSize()
                    } else {
                        Text(en ? "Three fixes were already tried on this pull request. Now it needs you." : "Já foram três correções neste PR. Agora ele precisa de você.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                    }
                }.padding(.top, 2)
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).dashCard()
    }
    static func count(_ files: Int, _ en: Bool) -> String { files == 1 ? (en ? "1 file changed" : "1 arquivo mudou") : (en ? "\(files) files changed" : "\(files) arquivos mudaram") }
    static func state(_ pull: TeamTask.Pull, _ en: Bool) -> String {
        guard pull.open else { return en ? " · closed" : " · fechado" }
        return pull.passing.map { $0 ? (en ? " · checks passed" : " · testes passaram") : (en ? " · a check failed" : " · teste falhou") } ?? ""
    }
}

/// Por que o Desfazer parou: os arquivos que mudaram ou voltaram a existir depois da tarefa, e que ficaram como estão.
struct ClashNote: View {
    let files: [String]
    /// Era para trazer a tarefa de volta, e não para tirar.
    let redo: Bool
    let en: Bool
    let close: () -> Void
    /// Até aqui a lista aparece inteira; com mais, ela rola.
    static let most = 3

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: Self.title(redo, en)).font(.system(size: 14))
                    Text(verbatim: Self.reason(files.count, en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
                }
                if files.count > Self.most { ScrollView { list }.frame(height: 132) } else { list }
                Text(en ? "Say in the chat which version stays." : "Diga na conversa qual versão fica.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            }
            Button(action: close) { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).frame(width: 24, height: 24).contentShape(Rectangle()) }.buttonStyle(PressScale()).foregroundStyle(CompanionStyle.muted).accessibilityLabel(en ? "Close notice" : "Fechar aviso")
        }.padding(.horizontal, 20).padding(.vertical, 14)
    }
    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(files, id: \.self) { path in
                let folder = (path as NSString).deletingLastPathComponent
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: (path as NSString).lastPathComponent).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                    if !folder.isEmpty { Text(verbatim: folder).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).lineLimit(1).truncationMode(.middle) }
                }.frame(maxWidth: .infinity, alignment: .leading).help(path).accessibilityElement(children: .ignore).accessibilityLabel(path)
            }
        }.textSelection(.enabled)
    }
    static func title(_ redo: Bool, _ en: Bool) -> String { redo ? (en ? "Nothing was redone" : "Nada foi refeito") : (en ? "Nothing was undone" : "Nada foi desfeito") }
    static func reason(_ count: Int, _ en: Bool) -> String {
        count == 1 ? (en ? "This file was changed or created again after the task. It was kept as it is, and no other file was touched." : "Este arquivo foi mudado ou criado de novo depois da tarefa. Ele ficou como está, e nenhum outro foi tocado.")
            : (en ? "These \(count) files were changed or created again after the task. They were kept as they are, and no other file was touched." : "Estes \(count) arquivos foram mudados ou criados de novo depois da tarefa. Eles ficaram como estão, e nenhum outro foi tocado.")
    }
}

/// As mudanças de uma tarefa: ler, comentar na linha, entender, desfazer e entregar.
struct ChangesSheet: View {
    @ObservedObject var ledger = WorkLedger.shared
    @ObservedObject var model = ProjectsViewModel.shared
    @State var id: String
    let en: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var changes: [FileChange]
    @State private var loading = true
    @State private var file: String?
    @State private var writing: FileChange.Line?
    @State private var words = ""
    @State private var notice: String?
    /// Os arquivos que impediram o último Desfazer ou Refazer.
    @State private var clash: [String]
    @State private var working = false
    @State private var undoing = false
    @State private var delivering = false
    @State private var showsNote = false

    /// `changes` e `clash` já prontos servem às provas de tela; no uso, a folha descobre sozinha.
    init(id: String, en: Bool, ledger: WorkLedger = .shared, model: ProjectsViewModel = .shared, changes: [FileChange] = [], clash: [String] = []) {
        _id = State(initialValue: id); self.en = en; _clash = State(initialValue: clash); _ledger = ObservedObject(wrappedValue: ledger); _model = ObservedObject(wrappedValue: model)
        _changes = State(initialValue: changes); _file = State(initialValue: changes.first?.path)
    }
    private var task: TeamTask? { ledger.task(id) }
    private var busy: Bool { task.map { model.writing[$0.group] != nil || model.writing[$0.project] != nil } ?? true }

    var body: some View {
        VStack(spacing: 0) {
            if let task {
                top(task).padding(.horizontal, 20).padding(.vertical, 14)
                line
                if let notice { Text(verbatim: notice).font(.system(size: 12.5)).foregroundStyle(CompanionStyle.negative).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 10) }
                if !clash.isEmpty { ClashNote(files: clash, redo: task.undone != nil, en: en) { clash = [] }; line }
                HStack(spacing: 0) {
                    files(task).frame(width: 250)
                    CompanionStyle.separator.frame(width: 1)
                    if showsNote { note(task) } else { reading(task) }
                }.frame(maxHeight: .infinity)
                line
                bottom(task).padding(.horizontal, 20).padding(.vertical, 12)
            }
        }
        .frame(minWidth: 820, idealWidth: 980, minHeight: 520, idealHeight: 680).background(CompanionStyle.background).foregroundStyle(CompanionStyle.ink)
        .task(id: (task?.before ?? "") + (task?.after ?? "")) { await load() }
        .sheet(isPresented: $delivering) { if let task { DeliverySheet(task: task, changes: changes, ledger: ledger, en: en) } }
    }
    private var line: some View { CompanionStyle.separator.frame(height: 1) }

    private func top(_ task: TeamTask) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(en ? "What changed" : "O que mudou").font(.system(size: 20, weight: .light))
                let all = ledger.list(task.project)
                Menu {
                    ForEach(all) { item in Button { id = item.id; writing = nil; notice = nil; clash = []; showsNote = false } label: { Text(verbatim: "\(item.title) · \(item.began.formatted(date: .abbreviated, time: .shortened))") } }
                } label: { Text(verbatim: task.title + " · " + task.began.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 12)).lineLimit(1) }
                    .menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true).foregroundStyle(CompanionStyle.muted).disabled(all.count < 2)
            }
            Spacer(minLength: 12)
            if working { ProgressView().controlSize(.small) }
            if task.explained == nil {
                Button(en ? "Explain" : "Explicar") { explain(task) }.buttonStyle(IslandActionStyle()).disabled(working || busy || GroupWorker.live == nil).help(en ? "Another AI reads the changes and tells you what they do" : "Outra IA lê as mudanças e conta o que elas fazem")
            } else {
                Button(showsNote ? (en ? "Changes" : "Mudanças") : (en ? "Explanation" : "Explicação")) { showsNote.toggle() }.buttonStyle(IslandActionStyle())
            }
            Button(task.undone == nil ? (en ? "Undo…" : "Desfazer…") : (en ? "Redo…" : "Refazer…")) { undoing = true }.buttonStyle(IslandActionStyle()).disabled(working || busy)
                .confirmationDialog(task.undone == nil ? (en ? "Undo this task?" : "Desfazer esta tarefa?") : (en ? "Bring this task back?" : "Trazer esta tarefa de volta?"), isPresented: $undoing) {
                    Button(task.undone == nil ? (en ? "Undo" : "Desfazer") : (en ? "Redo" : "Refazer")) { toggle(task) }
                } message: { Text(en ? "Only what the task changed goes back. What was changed later stays. If both touch the same place, nothing changes and I tell you where." : "Só volta o que a tarefa mudou. O que veio depois fica. Se as duas coisas mexem no mesmo lugar, nada muda e eu digo onde.") }
            Button(en ? "Deliver…" : "Entregar…") { delivering = true }.buttonStyle(IslandActionStyle(primary: true)).disabled(working || busy || loading || task.undone != nil)
            Button(en ? "Close" : "Fechar") { dismiss() }.buttonStyle(IslandActionStyle()).keyboardShortcut(.cancelAction)
        }.fixedSize(horizontal: false, vertical: true)
    }

    private func files(_ task: TeamTask) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(changes) { change in
                    Button { file = change.path; writing = nil; showsNote = false } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: (change.path as NSString).lastPathComponent).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                            HStack(spacing: 6) {
                                Text(verbatim: Self.kind(change, en)).foregroundStyle(CompanionStyle.muted)
                                if !change.binary { Text(verbatim: "+\(change.added)").foregroundStyle(CompanionStyle.accent); Text(verbatim: "−\(change.removed)").foregroundStyle(CompanionStyle.negative) }
                                Spacer(minLength: 4)
                                if let who = task.author(of: change.path), let bot = model.project(task.project)?.bots.first(where: { $0.id == who }) { Text(verbatim: bot.name).foregroundStyle(CompanionStyle.muted).lineLimit(1) }
                            }.font(.system(size: 11)).monospacedDigit()
                        }.padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                            .background(CompanionStyle.edge.opacity(file == change.path && !showsNote ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 10, style: .continuous)).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(change.path).accessibilityAddTraits(file == change.path ? .isSelected : [])
                }
            }.padding(10)
        }
    }
    static func kind(_ change: FileChange, _ en: Bool) -> String {
        switch change.kind { case .added: en ? "new" : "novo"; case .deleted: en ? "deleted" : "apagado"; case .moved: en ? "moved" : "movido"; case .modified: en ? "changed" : "mudou" }
    }

    private static let most = 4_000
    @ViewBuilder private func reading(_ task: TeamTask) -> some View {
        if let change = changes.first(where: { $0.path == file }) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: change.oldPath.map { "\($0) → \(change.path)" } ?? change.path).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).textSelection(.enabled).padding(.horizontal, 14).padding(.vertical, 10)
                    if change.binary { Text(en ? "This file is not text." : "Este arquivo não é de texto.").font(.system(size: 13)).padding(14) }
                    else if change.hunks.isEmpty { Text(en ? "The text did not change." : "O texto não mudou.").font(.system(size: 13)).padding(14) }
                    ForEach(change.hunks) { hunk in
                        if hunk.id > 0 { Text(verbatim: "···").font(.system(size: 12, design: .monospaced)).foregroundStyle(CompanionStyle.muted).padding(.leading, 14).padding(.vertical, 6) }
                        ForEach(hunk.lines) { item in if item.id <= Self.most { row(item, change, task) } }
                    }
                    if (change.hunks.last?.lines.last?.id ?? 0) > Self.most { Text(en ? "Long file: only the first \(Self.most) lines are shown." : "Arquivo longo: aqui aparecem só as primeiras \(Self.most) linhas.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).padding(14) }
                }.padding(.bottom, 20)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack { if loading { ProgressView().controlSize(.small) } else { Text(en ? "Nothing to show here." : "Nada para mostrar aqui.").foregroundStyle(CompanionStyle.muted) } }.font(.system(size: 13)).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    private func row(_ item: FileChange.Line, _ change: FileChange, _ task: TeamTask) -> some View {
        let sign = item.kind == .into ? "+" : item.kind == .out ? "−" : " "
        let number = item.new ?? item.old ?? 0, notes = task.comments.filter { $0.file == change.path && $0.line == number && $0.removed == (item.kind == .out) }
        return VStack(alignment: .leading, spacing: 0) {
            Button { writing = writing == item ? nil : item; words = "" } label: {
                HStack(alignment: .top, spacing: 0) {
                    Text(verbatim: "\(number)").frame(width: 46, alignment: .trailing).foregroundStyle(CompanionStyle.muted)
                    Text(verbatim: sign).frame(width: 24).foregroundStyle(item.kind == .into ? CompanionStyle.accent : CompanionStyle.negative)
                    Text(verbatim: item.text.isEmpty ? " " : String(item.text.prefix(2_000))).foregroundStyle(item.kind == .out ? CompanionStyle.negative : CompanionStyle.ink).frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
                }.font(.system(size: 12, design: .monospaced)).padding(.vertical, 1.5).padding(.trailing, 12)
                    .background(item.kind == .into ? CompanionStyle.accent.opacity(0.09) : item.kind == .out ? CompanionStyle.edge.opacity(0.05) : .clear).contentShape(Rectangle())
            }.buttonStyle(.plain).help(en ? "Comment on this line" : "Comentar nesta linha").accessibilityLabel("\(sign) \(number) \(item.text)")
            ForEach(notes) { comment in
                HStack(alignment: .top, spacing: 8) {
                    Text(verbatim: comment.text).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
                    Button { ledger.change(task.id) { $0.comments.removeAll { $0.id == comment.id } } } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).frame(width: 20, height: 20).contentShape(Rectangle()) }.buttonStyle(PressScale()).accessibilityLabel(en ? "Remove comment" : "Tirar comentário")
                }.padding(.horizontal, 12).padding(.vertical, 8).background(CompanionStyle.edge.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous)).padding(.leading, 70).padding(.trailing, 12).padding(.vertical, 6)
            }
            if writing == item {
                HStack(spacing: 8) {
                    TextField("", text: $words, prompt: Text(en ? "What should change here?" : "O que mudar aqui?").foregroundStyle(CompanionStyle.muted), axis: .vertical).lineLimit(1...5).textFieldStyle(BoardFieldStyle()).onSubmit { keep(item, number, change, task) }
                    Button(en ? "Comment" : "Comentar") { keep(item, number, change, task) }.buttonStyle(IslandActionStyle(primary: true, height: 34)).fixedSize().disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.padding(.leading, 70).padding(.trailing, 12).padding(.vertical, 8)
            }
        }
    }
    private func keep(_ item: FileChange.Line, _ number: Int, _ change: FileChange, _ task: TeamTask) {
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        ledger.change(task.id) { $0.comments.append(.init(file: change.path, line: number, removed: item.kind == .out, quote: item.text, text: text)) }
        writing = nil; words = ""
    }

    private func note(_ task: TeamTask) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                AgentMarkdownView(markdown: task.explained ?? "", shops: false)
                if let by = task.explainedBy {
                    Text(verbatim: (en ? "Explained by \(by)" : "Explicado por \(by)") + (task.sameMaker == true ? (en ? ", from the same maker as the AI that did the work: it was the only one ready." : ", da mesma empresa da IA que fez o trabalho: era a única pronta.") : (en ? ", which did not do the work." : ", que não fez o trabalho.")))
                        .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                }
            }.padding(20).frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func bottom(_ task: TeamTask) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: task.comments.isEmpty ? (en ? "Click a line to comment. Files that Git ignores don't appear, and anything you changed in the folder during the task does." : "Clique numa linha para comentar. O que o Git ignora não aparece; o que você mudou na pasta durante a tarefa aparece junto.")
                : task.comments.count == 1 ? (en ? "1 comment to send" : "1 comentário para enviar") : (en ? "\(task.comments.count) comments to send" : "\(task.comments.count) comentários para enviar"))
                .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if !task.comments.isEmpty { Button(en ? "Send to who did it" : "Enviar a quem fez") { send(task) }.buttonStyle(IslandActionStyle(primary: true)).fixedSize().disabled(!model.ready) }
        }.frame(minHeight: 30)
    }

    // MARK: Ações

    private func load() async {
        guard let task, !task.before.isEmpty else { loading = false; return }
        loading = true; defer { loading = false }
        do {
            let found = try await FolderHistory.off { () throws -> [FileChange] in
                guard let history = FolderHistory.find(task.folder) else { throw FolderHistory.Failure(text: tr("A pasta do projeto não está mais no lugar.", "The project folder is no longer there.")) }
                return try history.changes(from: task.before, to: task.after)
            }
            guard !Task.isCancelled else { return }
            changes = found
            if !found.contains(where: { $0.path == file }) { file = found.first?.path }
        } catch { if !Task.isCancelled { changes = []; notice = error.localizedDescription } }
    }
    private func toggle(_ task: TeamTask) {
        working = true; notice = nil; clash = []
        Task {
            defer { working = false }
            do {
                // Quem trocou de tarefa enquanto o Git trabalhava não vê o aviso da outra.
                if case .clash(let files) = try await ledger.toggle(task.id), id == task.id { clash = files }
            } catch { if id == task.id { notice = error.localizedDescription } }
        }
    }
    private func explain(_ task: TeamTask) {
        guard let worker = GroupWorker.live else { return }
        working = true; notice = nil
        Task { defer { working = false }; do { try await worker.explain(task.id); showsNote = true } catch { notice = error.localizedDescription } }
    }
    private func send(_ task: TeamTask) {
        let bots = model.project(task.project)?.bots ?? []
        guard let text = WorkLedger.request(task, names: Dictionary(bots.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }), fallback: Self.main(task, bots)?.name), model.send(text, in: task.group) else { return }
        ledger.change(task.id) { $0.comments = [] }
        dismiss()
    }
    /// Quem mais mexeu na tarefa.
    static func main(_ task: TeamTask, _ bots: [ProjectBot]) -> ProjectBot? {
        var count: [String: Int] = [:]
        for step in task.steps { if let bot = step.bot { count[bot, default: 0] += step.files.count } }
        return bots.filter { count[$0.id] != nil }.max { count[$0.id]! < count[$1.id]! }
    }
}

/// Commit, envio e PR, com o texto na mão da pessoa.
struct DeliverySheet: View {
    let task: TeamTask
    let changes: [FileChange]
    @ObservedObject var ledger: WorkLedger
    let en: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var spot: FolderHistory.Spot?
    @State private var branch = ""
    @State private var title = ""
    @State private var text = ""
    @State private var base = ""
    @State private var step: String?
    @State private var notice: String?
    @State private var asking = false
    @State private var done: String?
    @State private var link: URL?

    init(task: TeamTask, changes: [FileChange], ledger: WorkLedger, en: Bool, spot: FolderHistory.Spot? = nil) {
        self.task = task; self.changes = changes; _ledger = ObservedObject(wrappedValue: ledger); self.en = en
        _spot = State(initialValue: spot); _title = State(initialValue: task.title); _branch = State(initialValue: spot.map { Self.branch($0, task) } ?? ""); _base = State(initialValue: spot?.base ?? "")
        _text = State(initialValue: task.explained ?? changes.map { "- \($0.path)" }.joined(separator: "\n"))
    }
    private static func branch(_ spot: FolderHistory.Spot, _ task: TeamTask) -> String { spot.isTrunk ? FolderHistory.branch(for: task.title) : spot.branch ?? "" }
    /// Um PR que já existe para esta branch: o envio atualiza ele.
    private var pull: TeamTask.Pull? { ledger.tasks.compactMap(\.pull).first { $0.open && $0.branch == branch && $0.repository == spot?.repository } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(en ? "Deliver" : "Entregar").font(.system(size: 20, weight: .light))
            if let done {
                Text(verbatim: done).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                HStack { if let link { Link(destination: link) { Text(en ? "Open on GitHub" : "Abrir no GitHub") }.font(.system(size: 13)).foregroundStyle(CompanionStyle.accent) }; Spacer(); Button(en ? "Done" : "Pronto") { dismiss() }.buttonStyle(IslandActionStyle(primary: true, height: 34)).keyboardShortcut(.defaultAction) }
            } else {
                Text(verbatim: (en ? "Only the task's files go, as they are now: " : "Vão só os arquivos da tarefa, como estão agora: ") + changes.prefix(6).map { ($0.path as NSString).lastPathComponent }.joined(separator: ", ") + (changes.count > 6 ? (en ? " and \(changes.count - 6) more." : " e mais \(changes.count - 6).") : "."))
                    .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
                field(en ? "Title" : "Título") { TextField("", text: $title) }
                field(en ? "Description" : "Descrição") {
                    TextEditor(text: $text).font(.system(size: 13)).scrollContentBackground(.hidden).padding(8).frame(height: 150).background(CompanionStyle.edge.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                HStack(alignment: .top, spacing: 12) {
                    field("Branch") { TextField("", text: $branch).disabled(spot?.isTrunk == false) }
                    if let bases = spot?.bases, !bases.isEmpty, pull == nil {
                        field(en ? "Goes into" : "Entra em") { Picker("", selection: $base) { ForEach(bases, id: \.self) { Text(verbatim: $0).tag($0) } }.labelsHidden().frame(height: 34) }.frame(width: 150)
                    }
                }
                if spot?.repository == nil, spot != nil { Text(en ? "This folder has no GitHub address: only the commit is available." : "Esta pasta não tem endereço do GitHub: dá para fazer só o commit.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
                if let notice { Text(verbatim: notice).font(.system(size: 12.5)).foregroundStyle(CompanionStyle.negative).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                HStack(spacing: 8) {
                    if let step { ProgressView().controlSize(.small); Text(verbatim: step).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
                    Spacer()
                    Button(en ? "Cancel" : "Cancelar") { dismiss() }.buttonStyle(IslandActionStyle(height: 34)).keyboardShortcut(.cancelAction).disabled(step != nil)
                    Button(en ? "Commit only" : "Só o commit") { go(publish: false) }.buttonStyle(IslandActionStyle(height: 34)).disabled(blocked)
                    if spot?.repository != nil {
                        Button(pull.map { en ? "Send to PR \($0.number)…" : "Enviar para o PR \($0.number)…" } ?? (en ? "Send and open PR…" : "Enviar e abrir PR…")) { asking = true }.buttonStyle(IslandActionStyle(primary: true, height: 34)).disabled(blocked)
                            .confirmationDialog(en ? "Publish to \(spot?.repository ?? "")?" : "Publicar em \(spot?.repository ?? "")?", isPresented: $asking) { Button(en ? "Publish" : "Publicar") { go(publish: true) } } message: {
                                Text(verbatim: pull.map { en ? "The branch \(branch) goes to GitHub and pull request \($0.number) is updated." : "A branch \(branch) vai para o GitHub e o PR \($0.number) é atualizado." }
                                    ?? (en ? "The branch \(branch) goes to GitHub and a pull request into \(base) is opened. Whoever can see the repository will see it." : "A branch \(branch) vai para o GitHub e um PR para \(base) é aberto. Quem vê o repositório vê isso."))
                            }
                    }
                }.fixedSize(horizontal: false, vertical: true)
            }
        }.textFieldStyle(BoardFieldStyle()).padding(24).frame(width: 560).background(CompanionStyle.background).foregroundStyle(CompanionStyle.ink)
            .task {
                guard spot == nil else { return }
                do {
                    let task = task
                    let found = try await FolderHistory.off { () throws -> FolderHistory.Spot? in try FolderHistory.find(task.folder)?.spot() }
                    spot = found; if let found { branch = Self.branch(found, task); base = found.base }
                } catch { notice = error.localizedDescription }
            }
    }
    private var blocked: Bool { step != nil || spot == nil || title.trimmingCharacters(in: .whitespaces).isEmpty || branch.trimmingCharacters(in: .whitespaces).isEmpty }
    private func field(_ name: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) { Text(verbatim: name).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted); content().accessibilityLabel(name) }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func go(publish: Bool) {
        guard let spot else { return }
        let task = task, title = title.trimmingCharacters(in: .whitespacesAndNewlines), text = text.trimmingCharacters(in: .whitespacesAndNewlines), branch = branch.trimmingCharacters(in: .whitespaces), base = base
        let paths = changes.flatMap { [$0.path] + ($0.oldPath.map { [$0] } ?? []) }, existing = pull, fresh = spot.isTrunk ? branch : nil
        notice = nil; step = en ? "Saving the commit" : "Fazendo o commit"
        Task {
            defer { step = nil }
            do {
                let saved = try await FolderHistory.off { () throws -> String? in
                    guard let history = FolderHistory.find(task.folder) else { throw FolderHistory.Failure(text: tr("A pasta do projeto não está mais no lugar.", "The project folder is no longer there.")) }
                    return try history.save(paths, message: title + (text.isEmpty ? "" : "\n\n" + text), newBranch: fresh)
                }
                // A branch já existe: tentar de novo não cria outra.
                self.spot?.branch = branch
                guard publish, let repository = spot.repository else {
                    done = saved == nil ? (en ? "Everything was already committed on \(branch)." : "Tudo já estava em um commit na \(branch).") : (en ? "Committed on \(branch). Nothing left this Mac." : "Commit feito na \(branch). Nada saiu deste Mac.")
                    return
                }
                step = en ? "Sending to GitHub" : "Enviando para o GitHub"
                try await FolderHistory.off { try FolderHistory.find(task.folder)?.send(branch) }
                if let existing { done = en ? "Pull request \(existing.number) updated." : "PR \(existing.number) atualizado."; link = URL(string: existing.url); return }
                step = en ? "Opening the pull request" : "Abrindo o PR"
                let made = try await FolderHistory.off { try FolderHistory.find(task.folder)?.openPull(gh: GitHubAccount.installed(), repository: repository, head: branch, base: base, title: title, body: text) ?? nil }
                if let made {
                    ledger.change(task.id) { $0.pull = .init(repository: made.repository, number: made.number, branch: branch) }
                    link = URL(string: made.url); done = en ? "Pull request \(made.number) is open. Ada will review it." : "PR \(made.number) aberto. A Ada vai revisar."
                    GroupWorker.live?.review(made, in: task.project, by: ChangesSheet.main(task, ProjectsViewModel.shared.project(task.project)?.bots ?? [])?.id)
                } else {
                    link = FolderHistory.page(repository: repository, head: branch, base: base, title: title, body: text)
                    done = en ? "The branch is on GitHub. I could not open the pull request from here: finish it on the page, already filled in." : "A branch está no GitHub. Não consegui abrir o PR daqui: termine na página, que já vai preenchida."
                }
            } catch { notice = error.localizedDescription }
        }
    }
}
