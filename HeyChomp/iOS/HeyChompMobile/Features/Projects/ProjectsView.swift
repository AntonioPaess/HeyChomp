import SwiftUI

struct ProjectsView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        ScreenScroll {
            Text("Projetos").font(Typography.title).accessibilityAddTraits(.isHeader)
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
                Text("Crie um projeto e monte bots com um trabalho só deles. Eles conversam com você neste iPhone, em particular ou em grupo.")
                    .font(.subheadline).foregroundStyle(Palette.muted)
            }
            Button("Novo projeto") { router.sheet = .newProject }.buttonStyle(.chompLargeNeutral)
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
            Text("Novo projeto").font(.title2)
            TextField("Nome do projeto", text: $name).focused($isTyping).submitLabel(.done).onSubmit(create)
                .padding(15).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.raised))
            Button("Criar", action: create).buttonStyle(.chompLarge).disabled(trimmed.isEmpty)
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
                    EmptyCard(title: "Nenhum bot ainda", text: "Dê um nome, um rosto e um trabalho. Quanto mais claro o trabalho, melhor ele responde.", action: "Criar bot") { router.sheet = .newBot(project: id) }
                } else {
                    Button { router.push(.chat(.project(id))) } label: { ValueRow(title: "Conversa do grupo", detail: "Chame alguém com @nome", opens: true).card() }.buttonStyle(.hapticPlain)
                    VStack(spacing: 4) {
                        ForEach(project.bots) { bot in
                            Button { router.push(.bot(bot.id)) } label: {
                                HStack(spacing: 12) { BotFace(bot, size: 44); ValueRow(title: bot.name, detail: bot.job, opens: true).lineLimit(2) }
                            }
                            .buttonStyle(.hapticPlain)
                        }
                    }
                    .card()
                    Button("Novo bot") { router.sheet = .newBot(project: id) }.buttonStyle(.chompLargeNeutral)
                }
                Text("Neste iPhone os bots só conversam. Usar arquivos, código e contas vai depender do Mac, em breve.").font(.footnote).foregroundStyle(Palette.muted)
                Button("Apagar projeto", role: .destructive) { confirmsDelete = true }.foregroundStyle(Palette.destructive).frame(maxWidth: .infinity).padding(.top, 10)
            }
        }
        .navigationTitle(app.title(of: .project(id))).navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Apagar o projeto, os bots e as conversas deles?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Apagar", role: .destructive) {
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
                        .accessibilityLabel("Cor \((Bot.colors.firstIndex(of: item) ?? 0) + 1)").accessibilityAddTraits(item == color ? .isSelected : [])
                    }
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 14) {
                    TextField("Nome", text: $name)
                    Divider()
                    TextField("O que ele faz? Ex.: escreve roteiros curtos para vídeos de receita", text: $job, axis: .vertical).lineLimit(3...8)
                }
                .card()
                Text("Ele responde com o modelo da Apple, neste iPhone, e só conversa.").font(.footnote).foregroundStyle(Palette.muted)
            }
            .buttonStyle(.hapticPlain)
            .navigationTitle("Novo bot").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Criar", action: create).disabled(!canCreate) }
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
        switch trait { case .glasses: "Óculos"; case .headphones: "Fones"; case .cap: "Boné"; case .sprout: "Broto"; case .tie: "Gravata"; case .pencil: "Lápis" }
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
                    Text("O que faz").font(.footnote).foregroundStyle(Palette.muted)
                    Text(bot.job).font(.body)
                }
                .card()
                Button("Conversar") { router.push(.chat(.bot(id))) }.buttonStyle(.chompLarge)
                Button("Apagar bot", role: .destructive) { confirmsDelete = true }.foregroundStyle(Palette.destructive).frame(maxWidth: .infinity).padding(.top, 10)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Apagar o bot e a conversa dele?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Apagar", role: .destructive) {
                router.path.removeAll { $0 == .bot(id) || $0 == .chat(.bot(id)) }
                app.clear(.bot(id))
                for index in app.archive.projects.indices { app.archive.projects[index].bots.removeAll { $0.id == id } }
            }
        }
    }
}
