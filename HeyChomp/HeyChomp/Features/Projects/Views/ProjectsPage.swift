import SwiftUI
import AppKit

extension AccessLevel {
    func name(_ en: Bool) -> String {
        switch self {
        case .askAlways: en ? "Always ask" : "Só perguntar"
        case .readAllowed: en ? "Can read" : "Só leitura"
        case .allowed: en ? "Allowed" : "Liberado"
        }
    }
    func explained(_ en: Bool) -> String {
        switch self {
        case .askAlways: en ? "Asks before everything, even reading." : "Pede antes de tudo, até de ler."
        case .readAllowed: en ? "Reads alone and asks before changing anything." : "Lê sozinho e pede antes de mudar qualquer coisa."
        case .allowed: en ? "Works alone inside the folder." : "Trabalha sozinho dentro da pasta."
        }
    }
}

/// Projetos: a lista à esquerda e o projeto aberto, com os bots, a atividade e os limites.
struct ProjectsPage: View {
    @ObservedObject var model = ProjectsViewModel.shared
    let models: [ModelRef]
    let en: Bool
    let animates: Bool
    let openGroup: (String) -> Void
    @State private var sheet: Sheet?
    @State private var deleting: Project?
    @State private var lostFolder: String?
    @AppStorage("projects.listCompact") private var compact = false
    enum Sheet: Identifiable {
        case project(Project), bot(ProjectBot, Project), history(ProjectBot, Project)
        var id: String { switch self { case .project(let project): project.id; case .bot(let bot, _): bot.id; case .history(let bot, _): "history-" + bot.id } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.saveFailed {
                Text(en ? "I couldn't read or save your projects. Nothing was replaced. Check the free space and reopen HeyChomp." : "Não consegui ler ou salvar seus projetos. Nada foi trocado. Confira o espaço livre e reabra o HeyChomp.")
                    .font(.system(size: 13)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if model.book.projects.isEmpty { empty }
            else {
                HStack(alignment: .top, spacing: PageGrid.gap) {
                    if compact { rail.frame(width: 64) } else { list.frame(width: 216) }
                    if let project = model.project { page(project) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .project(let project): ProjectEditor(project: project, isNew: model.project(project.id) == nil, en: en) { model.save($0) }
            case .history(let bot, let project):
                BotHistory(model: model, bot: bot, project: project, en: en, animates: animates, edit: { self.sheet = .bot(bot, project) }, openGroup: { openGroup(project.id) }) { model.delete(bot, in: project.id) }
            case .bot(let bot, let project):
                BotEditor(bot: bot, project: project, models: models, en: en, animates: animates) { saved in
                    let isNew = !project.bots.contains { $0.id == saved.id }
                    model.save(saved, in: project.id, entry: isNew ? (en ? "joined the project" : "entrou no projeto") : nil)
                }
            }
        }
        .confirmationDialog(en ? "Delete “\(deleting?.name ?? "")”?" : "Apagar “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button(en ? "Delete project" : "Apagar projeto", role: .destructive) { if let deleting { model.delete(deleting) } }
        } message: { Text(en ? "Its bots and group conversation go with it" + (CloudSync.mac?.isOn == true ? ", here and on your iPhone" : "") + ". The files in the folder stay." : "Os bots e a conversa do grupo vão junto" + (CloudSync.mac?.isOn == true ? ", aqui e no iPhone" : "") + ". Os arquivos da pasta ficam.") }
    }

    // MARK: Lista

    private func square(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 13)).frame(width: 32, height: 32).background(CompanionStyle.edge.opacity(0.08), in: SoftRect()).contentShape(SoftRect()) }
            .buttonStyle(PressScale()).help(label).accessibilityLabel(label)
    }

    /// A lista recolhida: só a inicial de cada projeto, e o espaço fica para o projeto aberto.
    private var rail: some View {
        VStack(spacing: 10) {
            square("sidebar.left", en ? "Show the project list" : "Mostrar a lista de projetos") { compact = false }
            square("plus", en ? "New project" : "Novo projeto") { sheet = .project(Project()) }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(model.book.projects) { project in
                        let on = model.selected == project.id
                        Button { model.selected = project.id } label: {
                            Text(verbatim: String(project.name.prefix(1)).uppercased()).font(.system(size: 15, weight: .medium)).frame(width: 40, height: 40)
                                .background(CompanionStyle.edge.opacity(on ? 0.16 : 0.05), in: SoftRect()).foregroundStyle(on ? CompanionStyle.ink : CompanionStyle.muted).contentShape(SoftRect())
                        }.buttonStyle(PressScale()).focusEffectDisabled().help(project.name).accessibilityLabel(project.name).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                    }
                }
            }.scrollIndicators(.hidden)
        }.padding(.vertical, 14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).dashCard()
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                PageTitle(en ? "Projects" : "Projetos")
                Spacer()
                square("sidebar.left", en ? "Collapse the list" : "Recolher a lista") { compact = true }
                square("plus", en ? "New project" : "Novo projeto") { sheet = .project(Project()) }
            }.padding(.leading, 6)
            ScrollView {
                VStack(spacing: 4) { ForEach(model.book.projects) { row($0) } }
            }.scrollIndicators(.hidden)
            Text(en ? "Each project is a closed box: files, access and memory stay inside. The fixed team sees all of them." : "Cada projeto é uma caixa fechada: arquivos, acessos e memória ficam lá dentro. A equipe fixa enxerga todos.")
                .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(CompanionStyle.edge.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(14).frame(maxHeight: .infinity, alignment: .top).dashCard()
    }

    private func row(_ project: Project) -> some View {
        let on = model.selected == project.id, busy = project.bots.filter { if case .working = model.state($0) { true } else { false } }.count
        return Button { model.selected = project.id } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Circle().fill(busy > 0 ? CompanionStyle.accent : CompanionStyle.edge.opacity(0.3)).frame(width: 7, height: 7).offset(y: -1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: project.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                    Text(verbatim: Self.count(project.bots.count, en) + (busy > 0 ? (en ? " · \(busy) working" : " · \(busy) trabalhando") : "")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 12).frame(height: 56).background(CompanionStyle.edge.opacity(on ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
        }.buttonStyle(PressScale()).focusEffectDisabled().accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            .contextMenu { Button(en ? "Edit…" : "Editar…") { sheet = .project(project) }; Button(en ? "Delete…" : "Apagar…", role: .destructive) { deleting = project } }
    }
    static func count(_ bots: Int, _ en: Bool) -> String { bots == 0 ? (en ? "No bots" : "Nenhum bot") : bots == 1 ? "1 bot" : "\(bots) bots" }

    // MARK: Projeto

    private func page(_ project: Project) -> some View {
        GeometryReader { area in
            let grid = BotGrid(slots: project.bots.count + 1, width: area.size.width, height: area.size.height)
            ScrollView {
                VStack(alignment: .leading, spacing: PageGrid.gap) {
                    // O texto e a pasta têm a linha inteira; ao lado dos botões os dois saíam cortados na janela pequena.
                    VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center, spacing: 10) {
                        Text(verbatim: project.name).font(.system(size: 40, weight: .thin)).lineLimit(1).minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Menu {
                            Button(en ? "Edit project…" : "Editar projeto…") { sheet = .project(project) }
                            if project.rules == nil, let rules = (project.isStudy ? ProjectTemplate.thesis : .app).rules(en), project.bots.contains(where: { $0.duty == .developer }) {
                                Button(en ? "Add the ready-made rules" : "Pôr as regras prontas") { var copy = project; copy.rules = rules; model.save(copy); sheet = .project(copy) }
                            }
                            if project.bots.contains(where: { $0.duty == .developer }) {
                                let missing = (project.isStudy ? ProjectTemplate.thesis : .app).missing(in: project, en)
                                if !missing.isEmpty { Button((en ? "Complete the team: " : "Completar a equipe: ") + missing.map(\.name).joined(separator: ", ")) { for bot in missing { model.save(bot, in: project.id, entry: en ? "joined the project" : "entrou no projeto") } } }
                            }
                            if let folder = project.folder { Button(en ? "Show folder in Finder" : "Mostrar pasta no Finder") { open(folder) } }
                            Divider()
                            Button(en ? "Delete project…" : "Apagar projeto…", role: .destructive) { deleting = project }
                        } label: { Image(systemName: "ellipsis").font(.system(size: 13)).frame(width: 34, height: 34).background(CompanionStyle.edge.opacity(0.08), in: SoftRect()) }
                            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel(en ? "More" : "Mais")
                        Button(en ? "Open group" : "Abrir o grupo") { openGroup(project.id) }.buttonStyle(IslandActionStyle(height: 34)).fixedSize()
                        Button(en ? "New bot" : "Novo bot") { sheet = .bot(fresh(project), project) }.buttonStyle(IslandActionStyle(primary: true, height: 34)).fixedSize()
                    }
                        HStack(spacing: 10) {
                            if !project.about.isEmpty { Text(verbatim: project.about).lineLimit(1).truncationMode(.tail) }
                            folder(project)
                            Spacer(minLength: 0)
                        }.font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                    }.frame(height: 78)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: PageGrid.gap), count: grid.columns), spacing: PageGrid.gap) {
                        ForEach(project.bots) { bot($0, project, grid: grid).frame(height: grid.card) }
                        newBot(project, small: grid.small).frame(height: grid.card)
                    }
                    if !model.ready {
                        Label(en ? "Turn on the agent engine in Settings, AI models, for the bots to answer." : "Para os bots responderem, ligue o motor de agentes em Ajustes, Modelos de IA.", systemImage: "info.circle").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                    }
                    PageRow(height: max(250, area.size.height - 92 - grid.total - PageGrid.gap)) {
                        activity(project)
                        ProjectUsageCard(model: model, usage: model.usage(project), names: Dictionary(project.bots.map { ($0.id, $0.name) } + [(LocalChatPersona.ada.rawValue, LocalChatPersona.ada.title)], uniquingKeysWith: { a, _ in a }), limit: project.monthlyLimit, en: en) { sheet = .project(project) }.frame(width: max(290, min(440, area.size.width * 0.5)))
                    }
                }
            }.scrollIndicators(.hidden)
        }.id(project.id)
    }

    /// A pasta abre no Finder com um clique; sem pasta, o mesmo lugar escolhe uma.
    private func folder(_ project: Project) -> some View {
        Button {
            if let folder = project.folder { open(folder) }
            else { ProjectEditor.pickFolder(en) { var copy = project; copy.folder = $0; model.save(copy) } }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: project.folder == nil ? "folder.badge.plus" : "folder").font(.system(size: 12))
                Text(verbatim: project.folder.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? (en ? "Choose folder" : "Escolher pasta")).lineLimit(1).truncationMode(.middle)
            }.font(.system(size: 12)).padding(.horizontal, 9).frame(height: 26).background(CompanionStyle.edge.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous)).contentShape(Rectangle())
        }.buttonStyle(PressScale()).help(project.folder == nil ? (en ? "The bots work inside this folder" : "Os bots trabalham dentro desta pasta") : (en ? "Open in Finder" : "Abrir no Finder"))
            .alert(en ? "Folder not found" : "Pasta não encontrada", isPresented: Binding(get: { lostFolder != nil }, set: { if !$0 { lostFolder = nil } })) { Button("OK") {} } message: {
                Text(verbatim: (lostFolder ?? "") + (en ? "\nIt was moved or deleted. Choose another in Edit project." : "\nEla foi movida ou apagada. Escolha outra em Editar projeto."))
            }
    }
    private func open(_ folder: String) {
        if FileManager.default.fileExists(atPath: folder) { NSWorkspace.shared.open(URL(fileURLWithPath: folder, isDirectory: true)) } else { lostFolder = folder }
    }

    private func bot(_ bot: ProjectBot, _ project: Project, grid: BotGrid) -> some View {
        let state = model.state(bot), figure = grid.figure
        return Button { sheet = .history(bot, project) } label: {
            VStack(spacing: 4) {
                FollowingPointer(enabled: animates) { pointer in BotFigure(look: bot.look, size: figure, mood: state.mood, animates: animates, gaze: pointer) }.frame(height: figure * 0.9)
                Text(verbatim: bot.name).font(.system(size: grid.small ? 13 : 16, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8).padding(.top, grid.small ? 2 : 6)
                let mark = state.active ? CompanionStyle.accent : state == .waiting ? CompanionStyle.ink : CompanionStyle.muted
                if grid.small {
                    Text(verbatim: state == .free ? bot.title(en) : state.text(en)).font(.system(size: 11)).foregroundStyle(mark).lineLimit(1).minimumScaleFactor(0.85)
                } else {
                    Text(verbatim: bot.title(en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1).minimumScaleFactor(0.85)
                    Spacer(minLength: 4)
                    Text(verbatim: state.text(en)).font(.system(size: 12)).foregroundStyle(mark).lineLimit(1)
                        .padding(.horizontal, 10).frame(height: 24).background(CompanionStyle.edge.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }.padding(grid.small ? 10 : 14).frame(maxWidth: .infinity, maxHeight: .infinity).dashCard().contentShape(Rectangle())
        }.buttonStyle(PressScale()).focusEffectDisabled().accessibilityLabel("\(bot.name), \(bot.title(en)), \(state.text(en))")
            .contextMenu { Button(en ? "What it has done" : "O que ele já fez") { sheet = .history(bot, project) }; Button(en ? "Edit…" : "Editar…") { sheet = .bot(bot, project) }; Button(en ? "Remove bot" : "Remover bot", role: .destructive) { model.delete(bot, in: project.id) } }
    }

    private func fresh(_ project: Project) -> ProjectBot { ProjectBot(look: .next(after: project.bots), access: project.access) }
    private func newBot(_ project: Project, small: Bool) -> some View {
        Button { sheet = .bot(fresh(project), project) } label: {
            VStack(spacing: small ? 6 : 10) {
                Image(systemName: "plus").font(.system(size: small ? 15 : 20, weight: .light)).frame(width: small ? 34 : 48, height: small ? 34 : 48).background(CompanionStyle.accent, in: SoftRect()).foregroundStyle(CompanionStyle.accentOnFill)
                Text(en ? "New bot" : "Novo bot").font(.system(size: small ? 12 : 14, weight: .medium))
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [5, 5])) }.contentShape(Rectangle())
        }.buttonStyle(PressScale()).focusEffectDisabled()
    }

    /// Poucas linhas de cada vez: a lista inteira passava do cartão.
    @State private var shownEntries = 6
    private func activity(_ project: Project) -> some View {
        PageCard(title: en ? "Activity" : "Atividade") {
            if project.entries.isEmpty {
                Text(en ? "What each bot does shows up here." : "O que cada bot fizer aparece aqui.").foregroundStyle(CompanionStyle.muted)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(project.entries.prefix(shownEntries)) { entry in
                            let author = project.bots.first { $0.id == entry.bot }
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(verbatim: Self.when(entry.date, en)).font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted).frame(width: 46, alignment: .leading)
                                (Text(verbatim: author.map { $0.name + " " } ?? "").fontWeight(.medium) + Text(verbatim: entry.text)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                            }.accessibilityElement(children: .combine)
                        }
                        if project.entries.count > shownEntries {
                            Button(en ? "See more (\(project.entries.count - shownEntries))" : "Ver mais (\(project.entries.count - shownEntries))") { shownEntries += 20 }.buttonStyle(IslandActionStyle()).fixedSize()
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.scrollIndicators(.hidden)
            }
        }
    }
    static func when(_ date: Date, _ en: Bool) -> String {
        let locale = Locale(identifier: en ? "en_US" : "pt_BR")
        return Calendar.current.isDateInToday(date) ? date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(locale)) : Calendar.current.isDateInYesterday(date) ? (en ? "yest." : "ontem") : date.formatted(.dateTime.day(.twoDigits).month(.twoDigits).locale(locale))
    }

    // MARK: Vazio

    private var empty: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: -6) {
                ForEach(Array([BotLook(trait: .pencil, paint: .pink), .init(trait: .glasses, paint: .blue), .init(trait: .cap, paint: .coral), .init(trait: .phones, paint: .teal), .init(trait: .tie, paint: .gold)].enumerated()), id: \.offset) { index, look in
                    FollowingPointer(enabled: animates) { pointer in BotFigure(look: look, size: index == 2 ? 156 : 116, animates: animates, gaze: pointer) }.zIndex(index == 2 ? 1 : 0)
                }
            }
            VStack(spacing: 8) {
                Text(en ? "Build a team for each project" : "Monte uma equipe para cada projeto").font(.system(size: 36, weight: .thin)).multilineTextAlignment(.center)
                Text(en ? "Each project is a closed box: its files, access and memory stay inside. You choose the bots, what each one does and how far it can go." : "Cada projeto é uma caixa fechada: arquivos, acessos e memória ficam lá dentro. Você escolhe os bots, o que cada um faz e até onde pode ir.")
                    .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).multilineTextAlignment(.center).lineSpacing(3).frame(maxWidth: 480)
            }
            Button(en ? "Create project" : "Criar projeto") { sheet = .project(Project()) }.buttonStyle(IslandActionStyle(primary: true, height: 38))
            Spacer(minLength: 0)
        }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity).dashCard()
    }
}

/// Quantos bots couberem: os cartões encolhem para a equipe toda aparecer sem rolar, até o
/// tamanho em que o personagem ainda se reconhece.
struct BotGrid: Equatable {
    var columns = 3, rows = 1, figure: CGFloat = 0, small = false
    var card: CGFloat { figure * 0.9 + (small ? 72 : 118) }
    var total: CGFloat { CGFloat(rows) * card + CGFloat(rows - 1) * PageGrid.gap }

    init(slots: Int, width: CGFloat, height: CGFloat) {
        let room = min(458, max(270, height * 0.52)), gap = PageGrid.gap
        for columns in 3...8 {
            let rows = Int(ceil(Double(max(1, slots)) / Double(columns))), wide = (width - gap * CGFloat(columns - 1)) / CGFloat(columns), tall = (room - gap * CGFloat(rows - 1)) / CGFloat(rows)
            guard columns == 3 || wide >= 104 else { break }
            let small = tall < 200 || wide < 140
            let figure = max(52, min(rows == 1 ? 168 : 116, wide * 0.72, (tall - (small ? 72 : 118)) / 0.9))
            // Uma fileira a menos vale mais que um personagem um pouco maior: sobra tela para os dados.
            if columns == 3 || figure > self.figure + 0.5 || (rows < self.rows && figure > self.figure * 0.8) { (self.columns, self.rows, self.figure, self.small) = (columns, rows, figure, small) }
            // Todos no tamanho mínimo: mais colunas deixam menos para rolar.
            else if figure == 52, self.figure == 52, rows < self.rows { (self.columns, self.rows, self.small) = (columns, rows, small) }
        }
    }
}

extension ProjectsViewModel.BotState {
    var mood: BotFigure.Mood { switch self { case .free: .calm; case .working: .working; case .waiting: .asking } }
    var active: Bool { if case .working = self { true } else { false } }
    func text(_ en: Bool) -> String {
        switch self {
        case .free: en ? "Free" : "Livre"
        case .working(let what): what.isEmpty ? (en ? "Working" : "Trabalhando") : what
        case .waiting: en ? "Waiting for you" : "Esperando você"
        }
    }
}

extension BotLook {
    /// Traço e cor que o projeto ainda não usa.
    static func next(after bots: [ProjectBot]) -> BotLook {
        BotLook(trait: Trait.allCases.first { trait in !bots.contains { $0.look.trait == trait } } ?? .glasses, paint: Paint.allCases.first { paint in !bots.contains { $0.look.paint == paint } } ?? .blue)
    }
}

/// Os três níveis do motor, em blocos iguais.
struct AccessPicker: View {
    @Binding var level: AccessLevel
    let en: Bool
    var body: some View { PageChoices(values: [.askAlways, .readAllowed, .allowed], selection: $level, columns: 3, height: 34) { $0 == .askAlways ? (en ? "Ask" : "Perguntar") : $0.name(en) } }
}
