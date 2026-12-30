import SwiftUI
import AppKit

/// Campo de formulário: nome em cima, controle em um bloco igual aos outros.
struct FormField<Control: View>: View {
    let title: String
    var height: CGFloat = 38
    @ViewBuilder var control: Control
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: title).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            control.font(.system(size: 13)).padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
                .background(CompanionStyle.edge.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.10), lineWidth: 1) }
        }
    }
}

private struct SheetHeading: View {
    let title: String, detail: String, en: Bool
    let close: () -> Void
    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: title).font(.system(size: 30, weight: .thin)).lineLimit(1).minimumScaleFactor(0.7)
                Text(verbatim: detail).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            Button(action: close) { Image(systemName: "xmark").font(.system(size: 12)).frame(width: 32, height: 32).background(CompanionStyle.edge.opacity(0.08), in: SoftRect()).contentShape(SoftRect()) }
                .buttonStyle(PressScale()).accessibilityLabel(en ? "Close" : "Fechar")
        }
    }
}

private struct FormMenu<Items: View>: View {
    let value: String
    @ViewBuilder var items: Items
    var body: some View {
        Menu { items } label: {
            HStack { Text(verbatim: value).lineLimit(1); Spacer(minLength: 4); Image(systemName: "chevron.down").font(.system(size: 10)).foregroundStyle(CompanionStyle.muted) }.contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    }
}

struct ProjectEditor: View {
    @State var project: Project
    let isNew: Bool
    let en: Bool
    let save: (Project) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var limit = ""
    /// A moeda do campo; o limite é guardado em real. Sem mexer no campo, o valor guardado não muda.
    @State private var currency = DisplayUnits().shown(from: .brl)
    @State private var untouched = ""
    @State var template = ProjectTemplate.blank
    private var name: String { project.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SheetHeading(title: isNew ? (en ? "New project" : "Novo projeto") : (en ? "Edit project" : "Editar projeto"),
                         detail: en ? "The bots you add later only see what is inside it. Terminal commands that reach outside it ask you first." : "Os bots que você criar depois só enxergam o que está dentro dele. Comando do Terminal que sai da pasta pergunta antes.", en: en) { dismiss() }
            if isNew {
                VStack(alignment: .leading, spacing: 8) {
                    Text(en ? "Start from" : "Começar de").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                    PageChoices(values: ProjectTemplate.allCases, selection: $template, columns: 4, height: 34) { $0.title(en) }
                        // Trocar de modelo troca as regras, menos as que a pessoa escreveu.
                        .onChange(of: template) { old, now in if project.rules == nil || project.rules == old.rules(en) { project.rules = now.rules(en) } }
                    team
                }
            }
            FormField(title: en ? "Name" : "Nome") { TextField(en ? "Company X" : "Empresa X", text: $project.name).textFieldStyle(.plain) }
            FormField(title: en ? "What it is" : "Sobre o que é") { TextField(en ? "Delivery app" : "App de entregas", text: $project.about).textFieldStyle(.plain) }
            FormField(title: en ? "Rules for the whole team" : "Regras para a equipe toda", height: 92) {
                TextEditor(text: Binding(get: { project.rules ?? "" }, set: { project.rules = $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }))
                    .font(.system(size: 13)).scrollContentBackground(.hidden).padding(.leading, -5).padding(.vertical, 8).frame(height: 92)
                    .overlay(alignment: .topLeading) {
                        if project.rules == nil { Text(en ? "What every bot must follow, one per line." : "O que todos os bots precisam seguir, uma por linha.").foregroundStyle(CompanionStyle.muted).padding(.vertical, 8).allowsHitTesting(false) }
                    }
            }
            HStack(alignment: .top, spacing: 14) {
                FormField(title: en ? "Folder" : "Pasta") {
                    Button { pick() } label: {
                        HStack { Text(verbatim: project.folder.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? (en ? "Choose…" : "Escolher…")).lineLimit(1).truncationMode(.middle); Spacer(minLength: 4); Image(systemName: "folder").foregroundStyle(CompanionStyle.muted) }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                FormField(title: (en ? "Monthly limit" : "Limite por mês") + " (\(currency.symbol))") { TextField(en ? "No limit" : "Sem limite", text: $limit).textFieldStyle(.plain).monospacedDigit() }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(en ? "Access of new bots" : "Acesso dos bots novos").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                AccessPicker(level: $project.access, en: en)
                Text(verbatim: project.access.explained(en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            }
            HStack {
                Spacer()
                Button(en ? "Cancel" : "Cancelar") { dismiss() }.buttonStyle(IslandActionStyle(height: 36)).keyboardShortcut(.cancelAction)
                Button(isNew ? (en ? "Create project" : "Criar projeto") : (en ? "Save" : "Salvar")) {
                    project.name = name; if limit != untouched { project.monthlyLimit = Self.amount(limit).map { DisplayUnits().convert($0, from: currency, to: .brl) } }
                    if isNew { project.bots = template.bots(en, access: project.access) }
                    save(project); dismiss()
                }.buttonStyle(IslandActionStyle(primary: true, height: 36)).disabled(name.isEmpty || (!limit.trimmingCharacters(in: .whitespaces).isEmpty && Self.amount(limit) == nil)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(26).frame(width: 540).background(CompanionStyle.background).foregroundStyle(CompanionStyle.ink)
        .onAppear {
            limit = project.monthlyLimit.map { value in
                var exact = DisplayUnits().convert(value, from: .brl, to: currency), cents = Decimal(); NSDecimalRound(&cents, &exact, 2, .plain)
                return "\(cents)".replacingOccurrences(of: ".", with: ",")
            } ?? ""
            untouched = limit
        }
    }
    /// A equipe do modelo escolhido, antes de criar.
    @ViewBuilder private var team: some View {
        let bots = template.bots(en, access: project.access)
        if bots.isEmpty {
            Text(en ? "Starts without bots. You create each one." : "Começa sem bots. Você cria cada um.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
        } else if bots.count > 3 {
            // Equipe grande em duas colunas: com as descrições, os botões da folha saíam da tela.
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), alignment: .leading, spacing: 10) {
                    ForEach(bots) { bot in
                        HStack(spacing: 10) {
                            BotRingAvatar(look: bot.look, size: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: bot.name).font(.system(size: 13, weight: .medium))
                                Text(verbatim: bot.title(en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                            }.lineLimit(1)
                        }.help(bot.brief).accessibilityElement(children: .combine).accessibilityHint(bot.brief)
                    }
                }
                Text(template == .thesis ? (en ? "Sources, drafts and a demanding examiner. What it finds goes through the Advisor." : "Fontes, rascunhos e uma banca exigente. O que ela acha passa pela Orientação.")
                     : (en ? "They work in sprints: plan, your approval, build, test and review." : "Trabalham em sprint: plano, sua aprovação, construção, teste e revisão.")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(CompanionStyle.edge.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(bots) { bot in
                    HStack(alignment: .top, spacing: 10) {
                        BotRingAvatar(look: bot.look, size: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: bot.name).font(.system(size: 13, weight: .medium))
                            Text(verbatim: bot.brief).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(CompanionStyle.edge.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
    /// "1.200,50" e "300" valem; letra, negativo e zero não.
    static func amount(_ text: String) -> Decimal? {
        let clean = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        guard !clean.isEmpty, clean.allSatisfy({ $0.isASCII && $0.isNumber || $0 == "." }), clean.filter({ $0 == "." }).count <= 1, let value = Decimal(string: clean, locale: Locale(identifier: "en_US_POSIX")), value > 0 else { return nil }
        return value
    }
    private func pick() { Self.pickFolder(en) { project.folder = $0 } }
    static func pickFolder(_ en: Bool, _ done: @escaping (String) -> Void) {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.prompt = en ? "Choose" : "Escolher"
        FilePanel.show(panel) { if let path = panel.url?.path { done(path) } }
    }
}

/// Novo bot: o personagem reage enquanto a pessoa escolhe função, traço e cor.
struct BotEditor: View {
    @State var bot: ProjectBot
    let project: Project
    let models: [ModelRef]
    let en: Bool
    let animates: Bool
    let save: (ProjectBot) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pickedTrait = false
    /// Ferramentas com “Sempre para este bot”.
    @State private var always: [String] = []
    private var isNew: Bool { !project.bots.contains { $0.id == bot.id } }
    private var name: String { bot.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var taken: Bool { project.bots.contains { $0.id != bot.id && $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame } }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SheetHeading(title: isNew ? (en ? "New bot in \(project.name)" : "Novo bot em \(project.name)") : bot.name,
                         detail: en ? "Same family as Chomp and the team: the body and eyes are equal, the trait and colour are its own." : "Da mesma família do Chomp e da equipe: o corpo e os olhos são iguais, o traço e a cor são dele.", en: en) { dismiss() }
            HStack(alignment: .top, spacing: 26) {
                preview.frame(width: 264)
                fields
            }.fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .center, spacing: 12) {
                Text(en ? "Spending always asks. Sending, deleting and publishing ask until you choose “Always” on the card. A bot can't change its own access." : "Gastar sempre pergunta. Enviar, apagar e publicar perguntam até você escolher “Sempre” no cartão. O bot não muda o próprio acesso.")
                    .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Button(en ? "Cancel" : "Cancelar") { dismiss() }.buttonStyle(IslandActionStyle(height: 36)).keyboardShortcut(.cancelAction)
                Button(isNew ? (en ? "Create bot" : "Criar bot") : (en ? "Save" : "Salvar")) { bot.name = name; bot.role = bot.role?.trimmingCharacters(in: .whitespacesAndNewlines); save(bot); dismiss() }
                    .buttonStyle(IslandActionStyle(primary: true, height: 36)).disabled(name.isEmpty || taken || !hasDuty).keyboardShortcut(.defaultAction)
            }
        }
        .padding(26).frame(width: 860).background(CompanionStyle.background).foregroundStyle(CompanionStyle.ink)
        .onAppear { if isNew { bot.look.trait = bot.job.trait } }
        .task { always = await EngineHost.shared.standingGrants()[bot.id] ?? [] }
    }

    private var preview: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 8)
            FollowingPointer(enabled: animates) { pointer in BotFigure(look: bot.look, size: 226, animates: animates, gaze: pointer) }
            Text(verbatim: name.isEmpty ? (en ? "No name yet" : "Ainda sem nome") : name).font(.system(size: 20, weight: .light)).lineLimit(1).minimumScaleFactor(0.7).padding(.top, 6)
            Text(verbatim: bot.title(en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).padding(.top, 3)
            Spacer(minLength: 14)
            HStack(spacing: 7) { ForEach([LocalChatPersona.sig, .rita, .ada, .gantt, .elinor, .toni], id: \.self) { AgentRingAvatar(persona: $0, size: 32) } }
            Text(en ? "The family" : "A família").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).padding(.top, 8)
        }
        .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity).background(CompanionStyle.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.08), lineWidth: 1) }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                FormField(title: taken ? (en ? "Name (already used here)" : "Nome (já existe neste projeto)") : (en ? "Name" : "Nome")) { TextField("Dev Bot", text: $bot.name).textFieldStyle(.plain) }
                FormField(title: en ? "Role" : "Função") {
                    HStack(spacing: 6) {
                        TextField(en ? "Write or choose" : "Escreva ou escolha", text: duty).textFieldStyle(.plain)
                        Menu {
                            ForEach(BotJob.allCases, id: \.self) { job in Button(job.title(en)) { take(job) } }
                        } label: { Image(systemName: "chevron.down").font(.system(size: 10)).foregroundStyle(CompanionStyle.muted).frame(width: 24, height: 24).contentShape(Rectangle()) }
                            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel(en ? "Suggested roles" : "Funções sugeridas")
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(en ? "Trait" : "Traço").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                HStack(spacing: 8) { ForEach(BotLook.Trait.allCases, id: \.self) { trait($0) } }
            }
            HStack(spacing: 10) {
                Text(en ? "Colour" : "Cor").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                ForEach(BotLook.Paint.allCases, id: \.self) { paint in
                    let on = bot.look.paint == paint
                    Button { bot.look.paint = paint } label: {
                        Circle().fill(paint.light).frame(width: 22, height: 22).padding(4).overlay { Circle().strokeBorder(CompanionStyle.edge.opacity(on ? 0.9 : 0), lineWidth: 1.5) }.contentShape(Circle())
                    }.buttonStyle(PressScale()).accessibilityLabel(paint.title(en)).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).help(paint.title(en))
                }
                Text(en ? "only on the trait and the ring" : "só no traço e no anel").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
            }
            FormField(title: en ? "What it does" : "O que ele faz", height: 66) {
                TextField(en ? "Writes and reviews the app's code. Opens a branch per task." : "Escreve e revisa o código do app. Abre uma branch por tarefa.", text: $bot.brief, axis: .vertical).textFieldStyle(.plain).lineLimit(3...3).padding(.vertical, 8)
            }
            FormField(title: en ? "Model" : "Modelo") {
                FormMenu(value: bot.model.map(Self.title) ?? (en ? "Automatic: the best one for each task" : "Automático: o melhor para cada tarefa")) {
                    Button(en ? "Automatic" : "Automático") { bot.model = nil }
                    if !models.isEmpty { Divider(); ForEach(models, id: \.self) { model in Button(Self.title(model)) { bot.model = model } } }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(en ? "Access" : "Acesso").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                AccessPicker(level: $bot.access, en: en)
                Text(verbatim: bot.access.explained(en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                if !always.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(verbatim: (en ? "Always allowed: " : "Sempre permitido: ") + Array(Set(always.map { EnginePermissionCard.toolTitle($0, english: en) })).sorted().joined(separator: ", "))
                            .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                        Button(en ? "Ask again" : "Voltar a perguntar") { Task { await EngineHost.shared.revokeGrants(bot.id); always = [] } }.buttonStyle(IslandActionStyle()).fixedSize()
                    }
                }
            }
            if !others.isEmpty { rules }
        }
    }

    // MARK: Quem passa tarefa a quem

    private var others: [ProjectBot] { project.bots.filter { $0.id != bot.id } }
    /// O projeto como fica com este bot salvo: a função muda a regra que ele segue sozinho.
    private var after: Project {
        var project = project
        if let at = project.bots.firstIndex(where: { $0.id == bot.id }) { project.bots[at] = bot } else { project.bots.append(bot) }
        return project
    }
    private var rules: some View {
        let receivers = after.receivers(of: bot), rival = after.rival(of: bot)
        let all = receivers.count == others.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 14) {
                FormField(title: en ? "Hands tasks to" : "Passa tarefa para") {
                    FormMenu(value: receivers.isEmpty ? (en ? "Nobody" : "Ninguém") : all ? (en ? "Any teammate" : "Qualquer colega") : receivers.map(\.name).joined(separator: ", ")) {
                        Button(en ? "Any teammate" : "Qualquer colega") { bot.passesTo = [ProjectBot.anyone] }
                        Button(en ? "Nobody" : "Ninguém") { bot.passesTo = [] }
                        Divider()
                        ForEach(others) { other in
                            Toggle(other.name, isOn: Binding(get: { receivers.contains { $0.id == other.id } }, set: { on in
                                bot.passesTo = others.map(\.id).filter { id in id == other.id ? on : receivers.contains { $0.id == id } }
                            }))
                        }
                    }
                }
                FormField(title: en ? "Uses a different AI from" : "Usa IA diferente de") {
                    FormMenu(value: rival?.name ?? (en ? "It doesn't matter" : "Tanto faz")) {
                        Button(en ? "It doesn't matter" : "Tanto faz") { bot.differsFrom = "" }
                        Divider()
                        ForEach(others) { other in Button(other.name) { bot.differsFrom = other.id } }
                    }
                }
            }
            Toggle(en ? "Wait for my OK before handing on" : "Esperar o meu ok antes de passar", isOn: Binding(get: { bot.asksFirst == true }, set: { bot.asksFirst = $0 ? true : nil }))
                .toggleStyle(.checkbox).font(.system(size: 13))
            Text(en ? "Anyone can ask a question. The task stays with its owner." : "Perguntar é livre entre todos. A tarefa continua com o dono.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
        }
    }

    /// Escrever o nome de uma função da lista vale como escolhê-la; qualquer outro texto é uma função própria.
    private var duty: Binding<String> {
        Binding(get: { bot.title(en) }, set: { text in
            if let job = BotJob.allCases.first(where: { $0.title(en).compare(text.trimmingCharacters(in: .whitespaces), options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) { take(job) } else { bot.role = text }
        })
    }
    private func take(_ job: BotJob) { bot.job = job; bot.role = nil; if !pickedTrait { bot.look.trait = job.trait } }
    private var hasDuty: Bool { bot.role.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? true }
    static func title(_ model: ModelRef) -> String { TurnRunner.providerName(model.provider) + (model.model == "default" ? "" : " · " + model.model) }

    private func trait(_ trait: BotLook.Trait) -> some View {
        let on = bot.look.trait == trait, shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button { pickedTrait = true; bot.look.trait = trait } label: {
            VStack(spacing: 2) {
                BotFigure(look: BotLook(trait: trait, paint: bot.look.paint), size: 54, animates: false)
                Text(verbatim: trait.title(en)).font(.system(size: 11)).foregroundStyle(on ? CompanionStyle.ink : CompanionStyle.muted).lineLimit(1).minimumScaleFactor(0.8)
            }.padding(.vertical, 8).frame(maxWidth: .infinity).background(CompanionStyle.edge.opacity(on ? 0.12 : 0.05), in: shape)
                .overlay { shape.strokeBorder(CompanionStyle.edge.opacity(on ? 0.6 : 0.06), lineWidth: 1) }.contentShape(shape)
        }.buttonStyle(PressScale()).accessibilityLabel(trait.title(en)).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}
