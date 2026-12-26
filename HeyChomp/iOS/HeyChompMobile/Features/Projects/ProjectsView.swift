import SwiftUI

struct ProjectsView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        ScreenScroll {
            Text(tr("Projetos", "Projects")).font(Typography.title).accessibilityAddTraits(.isHeader)
            ForEach(app.archive.projects) { project in
                Button { router.push(.project(project.id)) } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        CardTitle(title: project.name, trailing: project.bots.count == 1 ? "1 bot" : "\(project.bots.count) bots")
                        if !project.bots.isEmpty { HStack(spacing: 8) { ForEach(project.bots.prefix(6)) { BotFace($0, size: 42) } } }
                    }
                    .card()
                }
                .buttonStyle(.hapticPlain)
            }
            if app.archive.projects.isEmpty {
                Text(tr("Crie um projeto e monte bots com um trabalho só deles. Eles conversam com você neste iPhone, em particular ou em grupo.", "Create a project and set up bots, each with its own job. They talk to you on this iPhone, privately or in a group."))
                    .font(.subheadline).foregroundStyle(Palette.muted)
            }
            Button(tr("Novo projeto", "New project")) { router.sheet = .newProject }.buttonStyle(.chompLargeNeutral)
        }
    }
}

struct NewProjectView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @FocusState private var isTyping: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(tr("Novo projeto", "New project")).font(.title2)
            TextField(tr("Nome do projeto", "Project name"), text: $name).focused($isTyping).submitLabel(.done).onSubmit(create)
                .padding(15).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.raised))
            Button(tr("Criar", "Create"), action: create).buttonStyle(.chompLarge).disabled(trimmed.isEmpty)
        }
        .padding(22).presentationDetents([.height(250)]).presentationBackground(Color(hex: 0x1C1C1E))
        .onAppear { isTyping = true }
    }

    private func create() {
        guard !trimmed.isEmpty else { return }
        let project = Project(name: String(trimmed.prefix(60)))
        app.archive.projects.append(project)
        Haptics.success()
        dismiss()
        router.push(.project(project.id))
    }
}

struct ProjectView: View {
    let id: UUID
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var confirmsDelete = false

    var body: some View {
        ScreenScroll {
            if let project = app.archive.projects.first(where: { $0.id == id }) {
                if project.bots.isEmpty {
                    EmptyCard(title: tr("Nenhum bot ainda", "No bots yet"), text: tr("Dê um nome, um rosto e um trabalho. Quanto mais claro o trabalho, melhor ele responde.", "Give it a name, a face and a job. The clearer the job, the better it answers."), action: tr("Criar bot", "Create bot")) { router.sheet = .newBot(project: id) }
                } else {
                    Button { router.push(.chat(.project(id))) } label: { ValueRow(title: tr("Conversa do grupo", "Group chat"), detail: tr("Chame alguém com @nome", "Call someone with @name"), opens: true).card() }.buttonStyle(.hapticPlain)
                    VStack(spacing: 4) {
                        ForEach(project.bots) { bot in
                            Button { router.push(.bot(bot.id)) } label: {
                                HStack(spacing: 12) { BotFace(bot, size: 44); ValueRow(title: bot.name, detail: bot.job, opens: true).lineLimit(2) }
                            }
                            .buttonStyle(.hapticPlain)
                        }
                    }
                    .card()
                    Button(tr("Novo bot", "New bot")) { router.sheet = .newBot(project: id) }.buttonStyle(.chompLargeNeutral)
                }
                Text(tr("Neste iPhone os bots só conversam. Usar arquivos, código e contas vai depender do Mac, em breve.", "On this iPhone bots only talk. Using files, code and accounts will depend on the Mac, coming soon.")).font(.footnote).foregroundStyle(Palette.muted)
                Button(tr("Apagar projeto", "Delete project"), role: .destructive) { confirmsDelete = true }.foregroundStyle(Palette.destructive).frame(maxWidth: .infinity).padding(.top, 10)
            }
        }
        .navigationTitle(app.title(of: .project(id))).navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(tr("Apagar o projeto, os bots e as conversas deles?", "Delete the project, its bots and their chats?"), isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button(tr("Apagar", "Delete"), role: .destructive) {
                router.path.removeAll()
                app.clear(.project(id))
                app.archive.projects.first { $0.id == id }?.bots.forEach { app.clear(.bot($0.id)) }
                app.archive.projects.removeAll { $0.id == id }
            }
        }
    }
}

struct NewBotView: View {
    let projectID: UUID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var job = ""
    @State private var color = Bot.colors[2]
    @State private var trait = Bot.Trait.headphones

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
                    TextField(tr("O que ele faz? Ex.: escreve roteiros curtos para vídeos de receita", "What does it do? E.g. writes short scripts for recipe videos"), text: $job, axis: .vertical).lineLimit(3...8)
                }
                .card()
                Text(tr("Ele responde com o modelo da Apple, neste iPhone, e só conversa.", "It answers with Apple's model, on this iPhone, and only talks.")).font(.footnote).foregroundStyle(Palette.muted)
            }
            .buttonStyle(.hapticPlain)
            .navigationTitle(tr("Novo bot", "New bot")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Criar", "Create"), action: create).disabled(!canCreate) }
            }
        }
    }

    private func create() {
        guard let index = app.archive.projects.firstIndex(where: { $0.id == projectID }) else { return }
        app.archive.projects[index].bots.append(Bot(name: String(name.trimmingCharacters(in: .whitespaces).prefix(40)), job: String(job.trimmingCharacters(in: .whitespacesAndNewlines).prefix(600)), color: color, trait: trait))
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
    @State private var confirmsDelete = false

    var body: some View {
        ScreenScroll {
            if let bot = app.bot(id) {
                VStack(spacing: 8) {
                    BotFace(bot, size: 110)
                    Text(bot.name).font(.title2)
                    Text(app.archive.projects.first { $0.bots.contains { $0.id == id } }?.name ?? "").font(.subheadline).foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("O que faz", "What it does")).font(.footnote).foregroundStyle(Palette.muted)
                    Text(bot.job).font(.body)
                }
                .card()
                Button(tr("Conversar", "Chat")) { router.push(.chat(.bot(id))) }.buttonStyle(.chompLarge)
                Button(tr("Apagar bot", "Delete bot"), role: .destructive) { confirmsDelete = true }.foregroundStyle(Palette.destructive).frame(maxWidth: .infinity).padding(.top, 10)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(tr("Apagar o bot e a conversa dele?", "Delete the bot and its chat?"), isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button(tr("Apagar", "Delete"), role: .destructive) {
                router.path.removeAll { $0 == .bot(id) || $0 == .chat(.bot(id)) }
                app.clear(.bot(id))
                for index in app.archive.projects.indices { app.archive.projects[index].bots.removeAll { $0.id == id } }
            }
        }
    }
}
