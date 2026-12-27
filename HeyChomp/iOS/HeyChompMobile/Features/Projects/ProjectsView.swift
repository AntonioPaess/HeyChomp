import SwiftUI

/// Lista do sistema com a cara do app: é ela que dá o gesto de deslizar para editar e apagar.
private struct CardList<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        List {
            Group(content: content)
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 6, leading: Metrics.screenPadding, bottom: 6, trailing: Metrics.screenPadding))
        }
        .listStyle(.plain).scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, 0)
        .contentMargins(.vertical, 6, for: .scrollContent)
        .screen()
    }
}

private extension View {
    /// Deslizar para a esquerda, como no Mail. Apagar sempre confirma; tocar e segurar dá o mesmo.
    func editable(edit: @escaping () -> Void, delete: @escaping () -> Void) -> some View {
        swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(tr("Apagar", "Delete"), systemImage: "trash", action: delete).tint(Palette.destructive)
            Button(tr("Editar", "Edit"), systemImage: "pencil", action: edit).tint(Color(hex: 0x4A4A50))
        }
        .contextMenu {
            Button(tr("Editar", "Edit"), systemImage: "pencil", action: edit)
            Button(tr("Apagar", "Delete"), systemImage: "trash", role: .destructive, action: delete)
        }
    }
}

private func answersText(_ count: Int) -> String {
    count == 1 ? tr("1 resposta", "1 answer") : tr("\(count) respostas", "\(count) answers")
}

struct ProjectsView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var deleting: Project?

    var body: some View {
        CardList {
            Text(tr("Projetos", "Projects")).font(Typography.title).accessibilityAddTraits(.isHeader)
            let bots = app.archive.projects.flatMap(\.bots)
            if bots.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 18) {
                        ForEach(bots) { bot in
                            Button { router.push(.bot(bot.id)) } label: {
                                VStack(spacing: 6) {
                                    BotFace(bot, size: 64).overlay(alignment: .bottomTrailing) { if app.isWorking(bot.id) { Circle().fill(Palette.accent).frame(width: 12, height: 12).overlay(Circle().strokeBorder(Palette.page, lineWidth: 2)) } }
                                    Text(bot.name).font(.footnote).lineLimit(1).frame(maxWidth: 76)
                                }
                                .contentShape(Rectangle()).accessibilityElement(children: .combine)
                            }
                            .buttonStyle(.hapticPlain)
                        }
                    }
                }
            }
            ForEach(app.archive.projects) { project in
                Button { router.push(.project(project.id)) } label: { card(project) }
                    .buttonStyle(.hapticPlain)
                    .editable { router.sheet = .editProject(project.id) } delete: { deleting = project }
            }
            if app.archive.projects.isEmpty {
                Text(tr("Crie um projeto e monte bots com um trabalho só deles. Eles conversam com você neste iPhone, em particular ou em grupo.", "Create a project and set up bots, each with its own job. They talk to you on this iPhone, privately or in a group."))
                    .font(.subheadline).foregroundStyle(Palette.muted)
            }
            Button(tr("Novo projeto", "New project")) { router.sheet = .newProject }.buttonStyle(.chompLargeNeutral)
            UsageLink()
        }
        .deletesProject($deleting)
    }

    private func card(_ project: Project) -> some View {
        let working = project.bots.count { app.isWorking($0.id) }, spent = app.macUsage?.groups.first { $0.id == project.id.uuidString }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(project.name).font(.headline.weight(.medium)).lineLimit(1)
                Spacer(minLength: 8)
                Text(working > 0 ? tr("\(working) trabalhando", "\(working) working") : project.bots.count == 1 ? "1 bot" : "\(project.bots.count) bots").font(.subheadline).foregroundStyle(working > 0 ? Palette.accent : Palette.muted)
            }
            if let about = project.about, !about.isEmpty { Text(about).font(.subheadline).foregroundStyle(Palette.muted).lineLimit(2) }
            if !project.bots.isEmpty { HStack(spacing: 8) { ForEach(project.bots.prefix(6)) { BotFace($0, size: 42) } } }
            if let spent {
                if let part = spent.limitPart { ProgressTrack(progress: part, tint: part >= 0.8 ? Palette.warning : Palette.accent) }
                Text(spent.limit.map { tr("\(spent.value) de \($0) este mês", "\(spent.value) of \($0) this month") } ?? tr("\(spent.value) este mês", "\(spent.value) this month")).font(.footnote).foregroundStyle(Palette.muted)
            } else if let date = app.lastTalk(in: project) {
                Text(tr("Última conversa: ", "Last chat: ") + "\(Clock.day(date)), \(Clock.time(date))").font(.footnote).foregroundStyle(Palette.muted)
            }
        }
        .card()
    }
}

extension AppModel {
    func isWorking(_ bot: UUID) -> Bool {
        macWork[.bot(bot)] != nil || macWork.values.contains { $0.reply?.bot == bot.uuidString } || (board?.working ?? []).contains { $0.who == bot.uuidString }
    }
    /// Respostas na semana: as do Mac, ou as daqui quando não há Mac.
    func weekAnswers(_ bot: UUID) -> Int { board?.bot(bot)?.week.answers ?? answers(of: bot) }
}

private struct ProjectDeletion: ViewModifier {
    @Binding var project: Project?
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    func body(content: Content) -> some View {
        content.alert(tr("Apagar “\(project?.name ?? "")”?", "Delete “\(project?.name ?? "")”?"), isPresented: Binding(get: { project != nil }, set: { if !$0 { project = nil } }), presenting: project) { item in
            Button(tr("Apagar", "Delete"), role: .destructive) { router.path.removeAll(); app.deleteProject(item.id) }
            Button(tr("Cancelar", "Cancel"), role: .cancel) {}
        } message: { _ in Text(tr(app.cloud.isOn ? "Os bots e as conversas dele também são apagados, aqui e no Mac." : "Os bots e as conversas dele também são apagados.", app.cloud.isOn ? "Its bots and their chats are deleted too, here and on your Mac." : "Its bots and their chats are deleted too.")) }
    }
}

private struct BotDeletion: ViewModifier {
    @Binding var bot: Bot?
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    func body(content: Content) -> some View {
        content.alert(tr("Apagar “\(bot?.name ?? "")”?", "Delete “\(bot?.name ?? "")”?"), isPresented: Binding(get: { bot != nil }, set: { if !$0 { bot = nil } }), presenting: bot) { item in
            Button(tr("Apagar", "Delete"), role: .destructive) {
                router.path.removeAll { $0 == .bot(item.id) || $0 == .chat(.bot(item.id)) }
                app.deleteBot(item.id)
            }
            Button(tr("Cancelar", "Cancel"), role: .cancel) {}
        } message: { _ in Text(tr(app.cloud.isOn ? "A conversa com ele também é apagada. Ele sai do Mac também." : "A conversa com ele também é apagada.", app.cloud.isOn ? "Your chat with it is deleted too. It leaves the Mac as well." : "Your chat with it is deleted too.")) }
    }
}

private extension View {
    func deletesProject(_ project: Binding<Project?>) -> some View { modifier(ProjectDeletion(project: project)) }
    func deletesBot(_ bot: Binding<Bot?>) -> some View { modifier(BotDeletion(bot: bot)) }
}

struct ProjectForm: View {
    var editing: Project?
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var about = ""
    @State private var team = StarterTeam.blank
    @FocusState private var isTyping: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScreenScroll(spacing: 18) {
                VStack(alignment: .leading, spacing: 14) {
                    TextField(tr("Nome do projeto", "Project name"), text: $name).focused($isTyping)
                    Divider()
                    TextField(tr("Sobre o que é? Ex.: app de entregas do bairro", "What is it about? E.g. a neighborhood delivery app"), text: $about, axis: .vertical).lineLimit(2...5)
                }
                .card()
                if editing == nil {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(tr("Começar de", "Start from")).font(.footnote).foregroundStyle(Palette.muted)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(StarterTeam.allCases) { item in
                                Button { team = item } label: {
                                    Text(item.title).font(.subheadline).foregroundStyle(item == team ? Palette.ink : Palette.muted).frame(maxWidth: .infinity, minHeight: 44)
                                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(item == team ? Palette.raised : Palette.card))
                                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(item == team ? Palette.muted : Palette.hairline))
                                }
                                .buttonStyle(.hapticPlain).accessibilityAddTraits(item == team ? .isSelected : [])
                            }
                        }
                        ForEach(team.bots) { bot in
                            HStack(spacing: 12) { BotFace(bot, size: 38); ValueRow(title: bot.name, detail: bot.title) }
                        }
                    }
                }
                Text(tr("Pasta, modelo, acesso e limite de gasto existem só no Mac: aqui os bots conversam com o modelo da Apple, sem custo.", "Folder, model, access and spending limit exist only on the Mac: here bots talk with Apple's model, at no cost."))
                    .font(.footnote).foregroundStyle(Palette.muted)
            }
            .navigationTitle(editing == nil ? tr("Novo projeto", "New project") : tr("Editar projeto", "Edit project")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(editing == nil ? tr("Criar", "Create") : tr("Salvar", "Save"), action: save).disabled(trimmed.isEmpty) }
            }
        }
        .onAppear {
            if let editing { name = editing.name; about = editing.about ?? "" } else { isTyping = true }
        }
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        let name = String(trimmed.prefix(60)), about = String(about.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
        Haptics.success()
        dismiss()
        if let editing {
            guard let index = app.archive.projects.firstIndex(where: { $0.id == editing.id }) else { return }
            app.archive.projects[index].name = name; app.archive.projects[index].about = about
        } else {
            let project = Project(name: name, bots: team.bots, about: about)
            app.archive.projects.append(project)
            router.push(.project(project.id))
        }
    }
}

struct ProjectView: View {
    let id: UUID
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var deleting: Project?
    @State private var deletingBot: Bot?

    var body: some View {
        CardList {
            if let project = app.project(id) {
                if let about = project.about, !about.isEmpty { Text(about).font(.subheadline).foregroundStyle(Palette.muted) }
                if project.bots.isEmpty {
                    EmptyCard(title: tr("Nenhum bot ainda", "No bots yet"), text: tr("Dê um nome, um rosto e um trabalho. Quanto mais claro o trabalho, melhor ele responde.", "Give it a name, a face and a job. The clearer the job, the better it answers."), action: tr("Criar bot", "Create bot")) { router.sheet = .newBot(project: id) }
                } else {
                    HStack(spacing: 12) {
                        let spent = app.macUsage?.groups.first { $0.id == id.uuidString }
                        StatCard(label: app.board == nil ? tr("Respostas", "Answers") : tr("Respostas · 7 dias", "Answers · 7 days"), value: "\(project.bots.reduce(0) { $0 + app.weekAnswers($1.id) })", detail: spent == nil ? tr("no grupo e em particular", "in the group and private") : spent?.limit.map { tr("\(spent?.value ?? "") de \($0) no mês", "\(spent?.value ?? "") of \($0) this month") } ?? tr("\(spent?.value ?? "") no mês", "\(spent?.value ?? "") this month"), progress: spent?.limitPart)
                        StatCard(label: tr("Última conversa", "Last chat"), value: app.lastTalk(in: project).map { Clock.time($0) } ?? tr("Nenhuma", "None"), detail: app.lastTalk(in: project).map { Clock.day($0) })
                    }
                    Button { router.push(.chat(.project(id))) } label: { ValueRow(title: tr("Conversa do grupo", "Group chat"), detail: tr("Chame alguém com @nome", "Call someone with @name"), opens: true).card() }.buttonStyle(.hapticPlain)
                    ForEach(project.bots) { bot in
                        Button { router.push(.bot(bot.id)) } label: { row(bot) }
                            .buttonStyle(.hapticPlain)
                            .editable { router.sheet = .editBot(bot.id, project: id) } delete: { deletingBot = bot }
                    }
                    Button(tr("Novo bot", "New bot")) { router.sheet = .newBot(project: id) }.buttonStyle(.chompLargeNeutral)
                }
                Text(app.canUseMac(.project(id)) ? tr("Os bots trabalham no seu Mac, na pasta do projeto, com as IAs que ele tem. O que apagar, enviar ou rodar pede a sua permissão aqui.", "Bots work on your Mac, in the project folder, with the AIs it has. Anything that deletes, sends or runs asks for your permission here.") : tr("Sem o Mac, os bots só conversam. Abra o HeyChomp no Mac, com o iCloud ligado, para usarem arquivos e código.", "Without the Mac, bots only talk. Open HeyChomp on your Mac, with iCloud on, so they can use files and code.")).font(.footnote).foregroundStyle(Palette.muted)
            }
        }
        .navigationTitle(app.title(of: .project(id))).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let project = app.project(id) {
                Menu(tr("Mais", "More"), systemImage: "ellipsis") {
                    Button(tr("Editar projeto", "Edit project"), systemImage: "pencil") { router.sheet = .editProject(id) }
                    Button(tr("Apagar projeto", "Delete project"), systemImage: "trash", role: .destructive) { deleting = project }
                }
            }
        }
        .deletesProject($deleting).deletesBot($deletingBot)
    }

    private func row(_ bot: Bot) -> some View {
        HStack(spacing: 14) {
            BotFace(bot, size: 54)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(bot.name).font(.headline.weight(.medium))
                    if app.isWorking(bot.id) { Text(tr("trabalhando", "working")).font(.footnote).foregroundStyle(Palette.accent) }
                }
                Text([bot.title, answersText(app.weekAnswers(bot.id)), app.board?.bot(bot.id)?.week.cost].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(Palette.muted)
                Text(app.board?.working.first { $0.who == bot.id.uuidString }?.text ?? bot.job).font(.subheadline).foregroundStyle(Palette.muted).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted)
        }
        .card(padding: 14).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

struct BotForm: View {
    let projectID: UUID
    var editing: Bot?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var job = ""
    @State private var color = Bot.colors[2]
    @State private var trait = Bot.Trait.glasses
    @State private var role: Bot.Role? = .developer
    @State private var model: BotModelRef?

    /// O modelo escolhido continua na lista mesmo que o Mac não o tenha mais.
    private var choices: [CloudOffer.Choice] {
        let offered = app.cloud.offer?.models ?? []
        guard let model, !offered.contains(where: { $0.ref == model }) else { return offered }
        return [.init(ref: model, title: model.model)] + offered
    }
    private var canCreate: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && !job.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            ScreenScroll(spacing: 18) {
                BotFace(color: color, trait: trait, size: 130).frame(maxWidth: .infinity)
                HStack {
                    ForEach(Bot.Trait.allCases, id: \.self) { item in
                        Button { trait = item } label: {
                            BotFace(color: item == trait ? color : 0x6B6B70, trait: item, size: 42).frame(maxWidth: .infinity)
                        }
                        .accessibilityLabel(Self.label(item)).accessibilityAddTraits(item == trait ? .isSelected : [])
                    }
                }
                HStack(spacing: 16) {
                    ForEach(Bot.colors, id: \.self) { item in
                        Button { color = item } label: {
                            Circle().fill(Color(hex: item)).frame(width: 30, height: 30).padding(4).overlay { if item == color { Circle().strokeBorder(Palette.ink, lineWidth: 2) } }
                        }
                        .accessibilityLabel(tr("Cor \((Bot.colors.firstIndex(of: item) ?? 0) + 1)", "Color \((Bot.colors.firstIndex(of: item) ?? 0) + 1)")).accessibilityAddTraits(item == color ? .isSelected : [])
                    }
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 14) {
                    TextField(tr("Nome", "Name"), text: $name)
                    Divider()
                    HStack {
                        Text(tr("Função", "Role"))
                        Spacer()
                        Picker(tr("Função", "Role"), selection: Binding(get: { role }, set: { role = $0; if let new = $0 { trait = new.trait } })) {
                            if let custom = editing?.customRole { Text(custom).tag(Bot.Role?.none) }
                            ForEach(Bot.Role.allCases) { Text($0.title).tag(Bot.Role?.some($0)) }
                        }
                            .labelsHidden().tint(Palette.muted)
                    }
                    Divider()
                    TextField(tr("O que ele faz? Ex.: escreve roteiros curtos para vídeos de receita", "What does it do? E.g. writes short scripts for recipe videos"), text: $job, axis: .vertical).lineLimit(3...8)
                }
                .card()
                if app.cloud.offer != nil || model != nil {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(tr("Modelo no Mac", "Model on the Mac"))
                            Spacer()
                            Picker(tr("Modelo no Mac", "Model on the Mac"), selection: $model) {
                                Text(tr("Automático", "Automatic")).tag(BotModelRef?.none)
                                ForEach(choices) { Text($0.title).tag(BotModelRef?.some($0.ref)) }
                            }
                            .labelsHidden().tint(Palette.muted)
                        }
                        Text(tr("É o que ele usa quando trabalha no Mac. A lista vem dos modelos que o seu Mac tem.", "It is what the bot uses when working on the Mac. The list comes from the models your Mac has.")).font(.footnote).foregroundStyle(Palette.muted)
                    }
                    .card()
                }
                if app.cloud.offer?.asks != true { Text(tr("Sem o Mac, ele responde com o modelo da Apple, neste iPhone, e só conversa.", "Without the Mac, it answers with Apple's model, on this iPhone, and only talks.")).font(.footnote).foregroundStyle(Palette.muted) }
            }
            .buttonStyle(.hapticPlain)
            .navigationTitle(editing == nil ? tr("Novo bot", "New bot") : tr("Editar bot", "Edit bot")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(editing == nil ? tr("Criar", "Create") : tr("Salvar", "Save"), action: save).disabled(!canCreate) }
            }
        }
        .onAppear {
            guard let editing else { return }
            name = editing.name; job = editing.job; color = editing.color; trait = editing.trait; role = editing.customRole == nil ? editing.role ?? .developer : nil; model = editing.model
        }
    }

    private func save() {
        guard let index = app.archive.projects.firstIndex(where: { $0.id == projectID }) else { return }
        var bot = editing ?? Bot(name: "", job: "", color: color, trait: trait)
        bot.name = String(name.trimmingCharacters(in: .whitespaces).prefix(40)); bot.job = String(job.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4000))
        bot.color = color; bot.trait = trait; bot.model = model
        if let role { bot.role = role; bot.customRole = nil }
        if let place = app.archive.projects[index].bots.firstIndex(where: { $0.id == bot.id }) { app.archive.projects[index].bots[place] = bot }
        else { app.archive.projects[index].bots.append(bot) }
        Haptics.success()
        dismiss()
    }

    private static func label(_ trait: Bot.Trait) -> String {
        switch trait { case .glasses: tr("Óculos", "Glasses"); case .headphones: tr("Fones", "Headphones"); case .cap: tr("Boné", "Cap"); case .sprout: tr("Broto", "Sprout"); case .tie: tr("Gravata", "Tie"); case .pencil: tr("Lápis", "Pencil") }
    }
}

struct BotView: View {
    let id: UUID
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var deleting: Bot?

    var body: some View {
        ScreenScroll {
            if let bot = app.bot(id) {
                let info = app.board?.bot(id), jobs = info?.jobs ?? [], running = app.board?.working.filter { $0.who == id.uuidString } ?? []
                VStack(spacing: 8) {
                    BotFace(bot, size: 128)
                    Text(bot.name).font(.title.weight(.light))
                    Text([bot.title, app.project(of: id)?.name].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity).padding(.bottom, 6)
                Button(tr("Conversar", "Chat")) { router.push(.chat(.bot(id))) }.buttonStyle(.chompLarge)
                if let work = app.macWork[.bot(id)] { MacWorkCard(kind: .bot(id), work: work) }
                else if let row = running.first {
                    VStack(alignment: .leading, spacing: 6) { CardTitle(title: tr("Fazendo agora", "Doing now"), trailing: tr("no Mac", "on the Mac")); Text(row.text ?? "").font(.subheadline).foregroundStyle(Palette.muted) }.card()
                }
                HStack(spacing: Metrics.spacing) {
                    StatCard(label: info == nil ? tr("Respostas", "Answers") : tr("Tarefas · 7 dias", "Tasks · 7 days"), value: "\(app.weekAnswers(id))", detail: (info?.week.failed ?? 0) > 0 ? tr("\(info?.week.failed ?? 0) falharam", "\(info?.week.failed ?? 0) failed") : nil)
                    if let info { StatCard(label: tr("Custo · 7 dias", "Cost · 7 days"), value: info.week.cost ?? "–", detail: info.week.cost == nil ? tr("sem valor medido", "no measured cost") : tr("estimado", "estimated")) }
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    CardTitle(title: tr("O que faz", "What it does"))
                    Text(bot.job).font(.callout).foregroundStyle(Palette.muted)
                }
                .card()
                VStack(alignment: .leading, spacing: 4) {
                    ValueRow(title: tr("Modelo", "Model"), value: model(bot), tint: Palette.muted)
                    if let info {
                        ValueRow(title: tr("Permissão", "Permission"), value: Self.access(info.access), tint: Palette.muted)
                        ValueRow(title: tr("Pasta no Mac", "Folder on the Mac"), value: info.folder ?? tr("nenhuma", "none"), tint: Palette.muted)
                        ValueRow(title: tr("Memória", "Memory"), value: info.notes == 1 ? tr("1 anotação", "1 note") : tr("\(info.notes) anotações", "\(info.notes) notes"), tint: Palette.muted)
                        Text(tr("Permissão, pasta e memória mudam no Mac.", "Permission, folder and memory change on the Mac.")).font(.footnote).foregroundStyle(Palette.muted)
                    }
                }
                .card()
                if !jobs.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        CardTitle(title: tr("Últimas tarefas", "Latest tasks"))
                        ForEach(jobs) { job in ValueRow(title: job.text ?? "", detail: job.date.map { Clock.ago($0, now: .now) }, value: job.failed == true ? tr("falhou", "failed") : "", tint: Palette.destructive).lineLimit(2) }
                    }
                    .card()
                }
                if info == nil { NoMacCard() }
            }
        }
        .refreshable { await app.syncCloud() }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let bot = app.bot(id), let project = app.project(of: id) {
                Menu(tr("Mais", "More"), systemImage: "ellipsis") {
                    Button(tr("Editar bot", "Edit bot"), systemImage: "pencil") { router.sheet = .editBot(id, project: project.id) }
                    Button(tr("Apagar bot", "Delete bot"), systemImage: "trash", role: .destructive) { deleting = bot }
                }
            }
        }
        .deletesBot($deleting)
    }

    private func model(_ bot: Bot) -> String {
        guard let ref = bot.model else { return tr("Automático", "Automatic") }
        return app.cloud.offer?.models.first { $0.ref == ref }?.title ?? ref.model
    }
    private static func access(_ level: String) -> String {
        switch level {
        case "allowed": tr("Liberado", "Allowed")
        case "readAllowed": tr("Lê sem perguntar", "Reads without asking")
        default: tr("Sempre perguntar", "Always ask")
        }
    }
}
