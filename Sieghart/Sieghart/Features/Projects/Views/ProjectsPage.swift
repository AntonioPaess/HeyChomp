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
    enum Sheet: Identifiable {
        case project(Project), bot(ProjectBot, Project)
        var id: String { switch self { case .project(let project): project.id; case .bot(let bot, _): bot.id } }
    }

    var body: some View {
        Group {
            if model.book.projects.isEmpty { empty }
            else {
                HStack(alignment: .top, spacing: PageGrid.gap) {
                    list.frame(width: 216)
                    if let project = model.project { page(project) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .project(let project): ProjectEditor(project: project, isNew: model.project(project.id) == nil, en: en) { model.save($0) }
            case .bot(let bot, let project):
                BotEditor(bot: bot, project: project, models: models, en: en, animates: animates) { saved in
                    let isNew = !project.bots.contains { $0.id == saved.id }
                    model.save(saved, in: project.id, entry: isNew ? (en ? "joined the project" : "entrou no projeto") : nil)
                }
            }
        }
        .confirmationDialog(en ? "Delete “\(deleting?.name ?? "")”?" : "Apagar “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button(en ? "Delete project" : "Apagar projeto", role: .destructive) { if let deleting { model.delete(deleting) } }
        } message: { Text(en ? "Its bots and group conversation go with it. The files in the folder stay." : "Os bots e a conversa do grupo vão junto. Os arquivos da pasta ficam.") }
    }

    // MARK: Lista

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                PageTitle(en ? "Projects" : "Projetos")
                Spacer()
                Button { sheet = .project(Project()) } label: { Image(systemName: "plus").font(.system(size: 13)).frame(width: 32, height: 32).background(Color.white.opacity(0.08), in: SoftRect()).contentShape(SoftRect()) }
                    .buttonStyle(PressScale()).help(en ? "New project" : "Novo projeto").accessibilityLabel(en ? "New project" : "Novo projeto")
            }.padding(.leading, 6)
            ScrollView {
                VStack(spacing: 4) { ForEach(model.book.projects) { row($0) } }
            }.scrollIndicators(.hidden)
            Text(en ? "Each project is a closed box: files, access and memory stay inside. The fixed team sees all of them." : "Cada projeto é uma caixa fechada: arquivos, acessos e memória ficam lá dentro. A equipe fixa enxerga todos.")
                .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(14).frame(maxHeight: .infinity, alignment: .top).dashCard()
    }

    private func row(_ project: Project) -> some View {
        let on = model.selected == project.id, busy = project.bots.filter { if case .working = model.state($0) { true } else { false } }.count
        return Button { model.selected = project.id } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Circle().fill(busy > 0 ? CompanionStyle.accent : Color.white.opacity(0.3)).frame(width: 7, height: 7).offset(y: -1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: project.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                    Text(verbatim: Self.count(project.bots.count, en) + (busy > 0 ? (en ? " · \(busy) working" : " · \(busy) trabalhando") : "")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 12).frame(height: 56).background(Color.white.opacity(on ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
        }.buttonStyle(PressScale()).focusEffectDisabled().accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            .contextMenu { Button(en ? "Edit…" : "Editar…") { sheet = .project(project) }; Button(en ? "Delete…" : "Apagar…", role: .destructive) { deleting = project } }
    }
    static func count(_ bots: Int, _ en: Bool) -> String { bots == 0 ? (en ? "No bots" : "Nenhum bot") : bots == 1 ? "1 bot" : "\(bots) bots" }

    // MARK: Projeto

    private func page(_ project: Project) -> some View {
        GeometryReader { area in
            let columns = area.size.width >= 720 || project.bots.count == 4 ? 4 : 3, slots = max(project.bots.count, 1), rows = Int(ceil(Double(slots) / Double(columns)))
            let figure = min(rows == 1 ? 168 : 116, (area.size.width / CGFloat(columns) - 14) * 0.72), card = figure * 0.9 + 118, below = area.size.height - 92 - CGFloat(rows) * (card + 14)
            ScrollView {
                VStack(alignment: .leading, spacing: PageGrid.gap) {
                    HStack(alignment: .bottom, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: project.name).font(.system(size: 40, weight: .thin)).lineLimit(1).minimumScaleFactor(0.6)
                            Text(verbatim: subtitle(project)).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).lineLimit(1).truncationMode(.middle)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Menu {
                            Button(en ? "Edit project…" : "Editar projeto…") { sheet = .project(project) }
                            if let folder = project.folder { Button(en ? "Show folder in Finder" : "Mostrar pasta no Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: folder)]) } }
                            Divider()
                            Button(en ? "Delete project…" : "Apagar projeto…", role: .destructive) { deleting = project }
                        } label: { Image(systemName: "ellipsis").font(.system(size: 13)).frame(width: 34, height: 34).background(Color.white.opacity(0.08), in: SoftRect()) }
                            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel(en ? "More" : "Mais")
                        Button(en ? "Open group" : "Abrir o grupo") { openGroup(project.id) }.buttonStyle(IslandActionStyle(height: 34)).fixedSize()
                        Button(en ? "New bot" : "Novo bot") { sheet = .bot(fresh(project), project) }.buttonStyle(IslandActionStyle(primary: true, height: 34)).fixedSize()
                    }.frame(height: 78)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: PageGrid.gap), count: columns), spacing: PageGrid.gap) {
                        ForEach(project.bots) { bot($0, project, figure: figure).frame(height: card) }
                        if project.bots.isEmpty { newBot(project).frame(height: card) }
                    }
                    PageRow(height: max(250, below)) { activity(project); limits(project).frame(width: max(250, min(420, area.size.width * 0.52))) }
                }
            }.scrollIndicators(.hidden)
        }.id(project.id)
    }

    private func subtitle(_ project: Project) -> String {
        [project.about, project.folder.map { (en ? "folder " : "pasta ") + ($0 as NSString).abbreviatingWithTildeInPath }].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
    }

    private func bot(_ bot: ProjectBot, _ project: Project, figure: CGFloat) -> some View {
        let state = model.state(bot)
        return Button { sheet = .bot(bot, project) } label: {
            VStack(spacing: 4) {
                FollowingPointer(enabled: animates) { pointer in BotFigure(look: bot.look, size: figure, mood: state.mood, animates: animates, gaze: pointer) }.frame(height: figure * 0.9)
                Text(verbatim: bot.name).font(.system(size: 16, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8).padding(.top, 6)
                Text(verbatim: bot.job.title(en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Text(verbatim: state.text(en)).font(.system(size: 12)).foregroundStyle(state.active ? CompanionStyle.accent : state == .waiting ? CompanionStyle.ink : CompanionStyle.muted).lineLimit(1)
                    .padding(.horizontal, 10).frame(height: 24).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }.padding(14).frame(maxWidth: .infinity, maxHeight: .infinity).dashCard().contentShape(Rectangle())
        }.buttonStyle(PressScale()).focusEffectDisabled().accessibilityLabel("\(bot.name), \(bot.job.title(en)), \(state.text(en))")
            .contextMenu { Button(en ? "Edit…" : "Editar…") { sheet = .bot(bot, project) }; Button(en ? "Remove bot" : "Remover bot", role: .destructive) { model.delete(bot, in: project.id) } }
    }

    private func fresh(_ project: Project) -> ProjectBot { ProjectBot(look: .next(after: project.bots), access: project.access) }
    private func newBot(_ project: Project) -> some View {
        Button { sheet = .bot(fresh(project), project) } label: {
            VStack(spacing: 10) {
                Image(systemName: "plus").font(.system(size: 20, weight: .light)).frame(width: 48, height: 48).background(CompanionStyle.accent, in: SoftRect()).foregroundStyle(CompanionStyle.accentOnFill)
                Text(en ? "New bot" : "Novo bot").font(.system(size: 14, weight: .medium))
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [5, 5])) }.contentShape(Rectangle())
        }.buttonStyle(PressScale()).focusEffectDisabled()
    }

    private func activity(_ project: Project) -> some View {
        PageCard(title: en ? "Activity" : "Atividade") {
            if project.entries.isEmpty {
                Text(en ? "What each bot does shows up here." : "O que cada bot fizer aparece aqui.").foregroundStyle(CompanionStyle.muted)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(project.entries) { entry in
                            let author = project.bots.first { $0.id == entry.bot }
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(verbatim: Self.when(entry.date, en)).font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted).frame(width: 46, alignment: .leading)
                                (Text(verbatim: author.map { $0.name + " " } ?? "").fontWeight(.medium) + Text(verbatim: entry.text)).fixedSize(horizontal: false, vertical: true)
                            }.accessibilityElement(children: .combine)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.scrollIndicators(.hidden)
            }
        }
    }
    static func when(_ date: Date, _ en: Bool) -> String {
        let locale = Locale(identifier: en ? "en_US" : "pt_BR")
        return Calendar.current.isDateInToday(date) ? date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().locale(locale)) : Calendar.current.isDateInYesterday(date) ? (en ? "yest." : "ontem") : date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
    }

    private func limits(_ project: Project) -> some View {
        let spent = model.spent[project.id]
        return PageCard(title: en ? "Project limits" : "Limites do projeto") {
            VStack(alignment: .leading, spacing: 8) {
                HStack { Text(en ? "Spent this month" : "Gasto do mês").foregroundStyle(CompanionStyle.muted); Spacer(minLength: 6)
                    Text(verbatim: spent.map { Money.text($0) + (project.monthlyLimit.map { (en ? " of " : " de ") + Money.text($0) } ?? "") } ?? project.monthlyLimit.map { (en ? "limit " : "limite ") + Money.text($0) } ?? (en ? "no limit" : "sem limite")).monospacedDigit() }
                    .font(.system(size: 12)).lineLimit(1)
                if let spent, let limit = project.monthlyLimit, limit > 0 {
                    let part = min(1, max(0, NSDecimalNumber(decimal: spent / limit).doubleValue))
                    GeometryReader { bar in RoundedRectangle(cornerRadius: 2.5).fill(Color.white.opacity(0.12)).overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2.5).fill(CompanionStyle.accent).frame(width: bar.size.width * part) } }.frame(height: 5)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(en ? "Access of new bots" : "Acesso dos bots novos").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                AccessPicker(level: Binding(get: { project.access }, set: { level in var copy = project; copy.access = level; model.save(copy) }), en: en)
                Text(verbatim: project.access.explained(en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
            }
            if project.monthlyLimit != nil {
                Text(en ? "With a limit, bots skip models billed by API key: the app can't measure that spending yet." : "Com limite, os bots não usam modelos cobrados por chave de API: o app ainda não mede esse gasto.")
                    .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if !model.ready {
                Label(en ? "Turn on the agent engine in Settings, AI models, for the bots to answer." : "Para os bots responderem, ligue o motor de agentes em Ajustes, Modelos de IA.", systemImage: "info.circle").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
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
