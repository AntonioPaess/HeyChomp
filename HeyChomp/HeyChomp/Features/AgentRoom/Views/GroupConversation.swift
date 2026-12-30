import SwiftUI

/// A conversa de um grupo: a equipe fixa ou os bots de um projeto. As falas chegam pelo motor;
/// sem ele, a tela explica quem está no grupo e deixa o envio desligado.
struct GroupConversation: View {
    @ObservedObject var model = ProjectsViewModel.shared
    @ObservedObject var permissions = EnginePermissionCenter.shared
    @ObservedObject var ledger = WorkLedger.shared
    let group: String
    let en: Bool
    let animates: Bool
    let openProject: () -> Void
    @State private var caret = 0
    /// Linha marcada na lista de menções, e a menção que a pessoa fechou com Esc.
    @State private var marked = 0
    @State private var closed: Int?
    @State private var pilot = ComposerPilot()
    @State private var rules = false
    @State private var clearing = false
    @State private var showing: TeamTask?
    /// Até onde a conversa chega na tela. Muda a cada rolagem, sem redesenhar nada.
    private final class Reach {
        var top: CGFloat = 0, height: CGFloat = 0, tall: CGFloat = 0
        /// Com a altura de antes da mudança, a pessoa estava vendo o fim?
        func atEnd(_ tall: CGFloat) -> Bool { height > 0 && top + tall <= height + 40 }
    }
    @State private var reach = Reach()
    /// O acesso de cada um que responde aqui.
    private var seats: [AccessSeat] {
        members.compactMap { member -> AccessSeat? in
            switch member.author {
            case .team(let person): return isBoard ? .team(person) : nil
            case .bot(let id):
                guard let home, let bot = home.bots.first(where: { $0.id == id }) else { return nil }
                return AccessSeat(id: id, name: bot.name, face: .bot(bot.look), level: bot.access) { level in var copy = bot; copy.access = level; model.save(copy, in: home.id, entry: nil) }
            default: return nil
            }
        }
    }
    private var members: [ProjectsViewModel.Member] { model.members(of: group) }
    private var isBoard: Bool { group == ProjectBook.board }
    /// Conversa particular com um bot, que começou no iPhone.
    private var isPrivate: Bool { ProjectsViewModel.bot(in: group) != nil }
    private var name: String { isPrivate ? members.first?.name ?? "" : isBoard ? (en ? "The team" : "Diretoria") : model.project(group)?.name ?? "" }
    static func title(_ group: String, model: ProjectsViewModel, en: Bool) -> String { ProjectsViewModel.bot(in: group) != nil ? model.members(of: group).first?.name ?? "" : group == ProjectBook.board ? (en ? "The team" : "Diretoria") : model.project(group)?.name ?? "" }

    var body: some View {
        let messages = model.messages(group)
        VStack(spacing: 0) {
            header.padding(.bottom, 12)
            if messages.isEmpty { cast }
            else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(messages) { message($0).id($0.id) }
                            NowPanel(live: model.live, model: model, group: group, en: en, animates: animates, asking: Set(permissions.pending.filter { $0.agent.project == group }.map(\.agent.id)), who: who, cast: cast)
                                .padding(.leading, 52)
                            if let offers = model.offers[group] { ForEach(offers) { offer($0) } }
                            if !busy, let task = ledger.latest(in: group) { TaskCard(ledger: ledger, task: task, en: en, busy: busy, open: { showing = task }, fix: { fix(task) }) }
                            // O pedido é a última fala: rola junto com a conversa e nunca toma o lugar da leitura.
                            if let pending { permission(pending).id("pedido") }
                            Color.clear.frame(height: 1).id("fim")
                        }.padding(.vertical, 14).frame(maxWidth: WorkspaceMetrics.chatWidth).frame(maxWidth: .infinity)
                            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .scrollView).minY } action: { reach.top = $0 }
                            // O cartão da equipe cresce e encolhe: quem estava no fim da conversa continua no fim.
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall in
                                let was = reach.tall; reach.tall = tall
                                if reach.atEnd(was) { Task { reader.scrollTo("fim", anchor: .bottom) } }
                            }
                    }.scrollIndicators(.hidden)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { reach.height = $0 }
                        .onChange(of: messages.count, initial: true) { if !messages.isEmpty { withAnimation(animates ? .easeOut(duration: 0.25) : nil) { reader.scrollTo("fim", anchor: .bottom) } } }
                        .onChange(of: pending?.idempotencyKey, initial: true) { _, now in if now != nil { Task { withAnimation(animates ? .easeOut(duration: 0.25) : nil) { reader.scrollTo("pedido", anchor: .bottom) } } } }
                }
            }
            if messages.isEmpty, let pending { permission(pending).frame(maxWidth: WorkspaceMetrics.chatWidth).padding(.top, 12) }
            // A lista flutua sobre a conversa: nada muda de lugar enquanto a pessoa escreve.
            composer.overlay(alignment: .top) { Color.clear.frame(height: 0).overlay(alignment: .bottom) { if let token { mentions(token).padding(.bottom, 8) } } }
                .padding(.top, 12).frame(maxWidth: WorkspaceMetrics.chatWidth).zIndex(1)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: group, initial: true) { before, now in permissions.onScreen.remove(before); permissions.onScreen.insert(now) }
            .onDisappear { permissions.onScreen.remove(group) }
            .sheet(item: $showing) { ChangesSheet(id: $0.id, en: en, ledger: ledger, model: model) }
            .dropDestination(for: URL.self) { urls, _ in urls.forEach { attach(.file($0)) }; return !urls.isEmpty }
    }

    private var pending: ActionRequest? { permissions.pending.first { $0.agent.project == group } }
    private func permission(_ request: ActionRequest) -> some View {
        EnginePermissionCard(request: request) { choice in
            permissions.answer(request.idempotencyKey, allow: choice != .deny, always: choice == .always)
        }.id(request.idempotencyKey)
    }

    private var header: some View {
        HStack(spacing: 12) {
            HStack(spacing: -9) { ForEach(members.prefix(4)) { face($0.author, size: 32) } }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name).font(.system(size: 16, weight: .medium)).lineLimit(1)
                Text(verbatim: isPrivate ? (en ? "Private · " : "Em particular · ") + (model.project(group)?.name ?? "") : isBoard ? (en ? "Group · Chomp hands out the work" : "Grupo · o Chomp distribui") : (en ? "Group · " : "Grupo · ") + ProjectsPage.count(members.count, en) + (en ? " and you" : " e você")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            if isPrivate {
                Button(en ? "Delete…" : "Apagar…") { clearing = true }.buttonStyle(IslandActionStyle()).fixedSize()
                    .confirmationDialog(en ? "Delete the conversation with \(name)?" : "Apagar a conversa com \(name)?", isPresented: $clearing) {
                        Button(en ? "Delete" : "Apagar", role: .destructive) { model.clear(group) }
                    } message: { Text(en ? "It also leaves your iPhone, if iCloud is on. The bot stays." : "Ela sai também do iPhone, se o iCloud estiver ligado. O bot continua.") }
            } else {
                Button(en ? "Members and rules" : "Membros e regras") { rules = true }.buttonStyle(IslandActionStyle()).fixedSize()
                    .popover(isPresented: $rules, arrowEdge: .bottom) { rulesCard }
            }
        }.padding(.horizontal, 16).frame(height: 60).dashCard()
    }

    private var rulesCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageTitle(en ? "Members and rules" : "Membros e regras")
            ForEach(members) { member in
                HStack(spacing: 10) {
                    face(member.author, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: member.name).font(.system(size: 13))
                        Text(verbatim: role(member.author)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                    }
                    Spacer(minLength: 12)
                    if case .bot(let id) = member.author, let bot = model.project(group)?.bots.first(where: { $0.id == id }) { Text(verbatim: bot.access.name(en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
                }
            }
            Text(isBoard ? (en ? "Without a name, Chomp decides who answers. With @, only the one you called." : "Sem nome, o Chomp decide quem responde. Com @, responde só quem você chamou.")
                         : (en ? "With @, the bot you called answers. Without it, whoever called you or spoke last. They talk to each other while they work, and tag you when they need you. The files stay in the project's folder." : "Com @, responde o bot que você chamou. Sem @, quem te marcou ou falou por último. Eles conversam entre si enquanto trabalham e marcam você quando precisam. Os arquivos ficam na pasta do projeto."))
                .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
        }.padding(18).frame(width: 300)
    }
    private func role(_ author: GroupMessage.Author) -> String {
        switch author {
        case .you: ""
        case .team(let person): CompanionTeamCopy.short(person, en: en)
        case .bot(let id): model.project(group)?.bots.first { $0.id == id }?.title(en) ?? ""
        }
    }

    /// Grupo ainda sem falas: o elenco inteiro, de pé, e o que ele faz.
    private var cast: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            if members.isEmpty {
                BotFigure(look: BotLook(trait: .sprout, paint: .teal), size: 150, animates: animates)
                Text(en ? "This project has no bots yet." : "Este projeto ainda não tem bots.").font(.system(size: 26, weight: .thin))
                Button(en ? "Open project" : "Abrir o projeto", action: openProject).buttonStyle(IslandActionStyle(primary: true, height: 34))
            } else if isPrivate, let bot = members.first, let who = cast(bot.author) {
                TeamScene(cast: who, scale: 1.7, ink: .mac, calm: !animates, lasts: 120)
                words
            } else {
                GeometryReader { area in
                    let shown = members.prefix(6), size = min(190, area.size.width / CGFloat(max(3, shown.count)) * 1.24)
                    HStack(alignment: .bottom, spacing: -size * 0.02) {
                        ForEach(shown) { member in
                            VStack(spacing: 8) {
                                switch member.author {
                                case .team(let person): IslandActor(persona: person, animation: .idle, size: size, animates: animates)
                                default: BotFigure(look: member.look ?? BotLook(), size: size * 0.82, animates: animates)
                                }
                                Text(verbatim: member.name).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).lineLimit(1).minimumScaleFactor(0.7)
                            }
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }.frame(height: 196).frame(maxWidth: 860)
                words
            }
            Spacer(minLength: 0)
        }.padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var words: some View {
        VStack(spacing: 8) {
            Text(isPrivate ? (en ? "Just you and \(name)" : "Só você e \(name)") : isBoard ? (en ? "The whole team in one conversation" : "A equipe toda em uma conversa só") : (en ? "\(name), all together" : "\(name), todo mundo junto")).font(.system(size: 30, weight: .thin)).lineLimit(1).minimumScaleFactor(0.6)
            Text(isPrivate ? (en ? "It works in the project's folder, with the access you gave it." : "Ele trabalha na pasta do projeto, com o acesso que você deu.") : isBoard ? (en ? "You ask once, Chomp splits the work and brings it back together." : "Você pede uma vez, o Chomp divide o trabalho e junta tudo no fim.")
                         : (en ? "Call one with @ and they hand the work to each other, by the rules you set." : "Chame um com @ e eles passam o trabalho entre si, pelas regras que você definiu."))
                .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).multilineTextAlignment(.center)
        }
    }

    // MARK: Falas

    /// A fala é uma tela à parte, que só se refaz quando ela mesma muda: escrever no campo não redesenha a conversa.
    private func message(_ message: GroupMessage) -> some View {
        var other: GroupMessage.Author? = message.calls
        if case .passed(let to) = message.kind { other = to }; if case .asked(let to) = message.kind { other = to }
        var folder: String?
        if case .bot = message.author { folder = home?.folder }
        return GroupMessageRow(message: message, name: who(message.author), look: look(message.author), otherName: other.map(who) ?? "", otherLook: other.map(look) ?? nil,
                               folder: folder, busy: folder != nil && busy, reader: reader(message), en: en).equatable()
    }
    private func look(_ author: GroupMessage.Author) -> BotLook? { if case .bot(let id) = author { model.project(group)?.bots.first { $0.id == id }?.look } else { nil } }
    /// Os bots de projeto usam a voz do Chomp. A voz é pela internet: saúde e bot com IA privada não vão para ela.
    private func reader(_ message: GroupMessage) -> LocalChatPersona? {
        Self.reader(for: message, in: group, model: model)
    }
    static func reader(for message: GroupMessage, in group: String, model: ProjectsViewModel) -> LocalChatPersona? {
        let bot: ProjectBot?
        if case .bot(let id) = message.author {
            bot = (model.project(group) ?? model.book.projects.first { $0.bots.contains { $0.id == id } })?.bots.first { $0.id == id }
        } else {
            bot = nil
        }
        return ReadAloud.reader(for: message, botModel: bot?.model, botExists: bot != nil)
    }
    private func offer(_ offer: ProjectsViewModel.Offer) -> some View {
        let from = who(.bot(offer.from)), to = who(.bot(offer.to))
        return VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: en ? "Can \(from) hand work to \(to) from now on?" : "\(from) pode passar tarefas para \(to) a partir de agora?").font(.system(size: 13, weight: .semibold))
            Text(verbatim: offer.text).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(3)
            HStack(spacing: 8) {
                Button(en ? "Allow and hand over" : "Pode, e passar esta") { model.answer(offer, include: true, in: group) }.buttonStyle(IslandActionStyle()).fixedSize()
                Button(en ? "Not now" : "Agora não") { model.answer(offer, include: false, in: group) }.buttonStyle(IslandActionStyle()).fixedSize()
            }
        }.padding(14).frame(maxWidth: 560, alignment: .leading)
            .background(CompanionStyle.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.12), lineWidth: 0.75) }.padding(.leading, 52)
    }
    private func fix(_ task: TeamTask) {
        let bots = model.project(task.project)?.bots ?? []
        guard let text = PullWatch.request(task, bot: ChangesSheet.main(task, bots)?.name), model.send(text, in: task.group) else { return }
        ledger.change(task.id) { $0.pull?.tries += 1; $0.pull?.waiting = [] }
    }
    private func cast(_ author: GroupMessage.Author) -> SceneCast? {
        switch author {
        case .team(let person): SceneCast(person)
        case .bot(let id): SceneCast(members.first { $0.author == author }?.look ?? BotLook(), id: "\(id)")
        case .you: nil
        }
    }
    private func who(_ author: GroupMessage.Author) -> String { author == .you ? (en ? "You" : "Você") : members.first { $0.author == author }?.name ?? (en ? "Removed bot" : "Bot removido") }
    private var busy: Bool { model.writing[group] != nil }
    @ViewBuilder private func face(_ author: GroupMessage.Author, size: CGFloat) -> some View {
        switch author {
        case .team(let person): AgentRingAvatar(persona: person, size: size)
        case .bot(let id): BotRingAvatar(look: model.project(group)?.bots.first { $0.id == id }?.look ?? BotLook(), size: size)
        case .you: EmptyView()
        }
    }

    // MARK: Campo

    private var draft: String { model.drafts[group] ?? "" }
    private var token: GroupMention.Token? {
        let found = GroupMention.token(in: draft, caret: caret, among: members.map(\.name))
        return found?.range.location == closed ? nil : found
    }
    private func matches(_ token: GroupMention.Token) -> [ProjectsViewModel.Member] { members.filter { GroupMention.matches($0.name, token.query) } }
    private func pick(_ member: ProjectsViewModel.Member) {
        guard let token else { return }
        pilot.replace(token.range, with: "@" + member.name + " ")
    }
    private func key(_ key: ComposerKey) -> Bool {
        guard let token else { return false }
        let found = matches(token)
        guard !found.isEmpty else { return false }
        switch key {
        case .up: marked = (min(marked, found.count - 1) + found.count - 1) % found.count
        case .down: marked = (min(marked, found.count - 1) + 1) % found.count
        case .pick: pick(found[min(marked, found.count - 1)])
        case .close: closed = token.range.location
        }
        return true
    }
    private func mentions(_ token: GroupMention.Token) -> some View {
        let found = matches(token)
        return ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(Array(found.enumerated()), id: \.element.id) { index, member in
                        Button { pick(member) } label: {
                            HStack(spacing: 10) {
                                face(member.author, size: 28)
                                Text(verbatim: member.name).font(.system(size: 13)).lineLimit(1)
                                Text(verbatim: role(member.author)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                                Spacer(minLength: 0)
                            }.padding(.horizontal, 10).frame(height: 40)
                                .background(CompanionStyle.edge.opacity(index == min(marked, found.count - 1) ? 0.12 : 0), in: SoftRect()).contentShape(SoftRect())
                        }.buttonStyle(PressScale()).onHover { if $0 { marked = index } }.id(index)
                            .accessibilityAddTraits(index == marked ? .isSelected : [])
                    }
                }.padding(8)
            }.scrollBounceBehavior(.basedOnSize).frame(height: min(6, CGFloat(found.count)) * 42 + 14)
                .onChange(of: marked) { _, now in reader.scrollTo(now) }
        }.background(CompanionStyle.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.12), lineWidth: 0.75) }
    }
    /// O projeto dos bots daqui, também numa conversa particular.
    private var home: Project? { model.project(group) ?? model.book.projects.first { project in members.contains { member in project.bots.contains { $0.id == member.id } } } }
    private func attach(_ item: PastedAttachment) {
        Task { await model.attach(to: group) { try await item.load(SpatialAssistantCoordinator.activeInstance?.responseLanguage ?? "pt-BR") } }
    }

    private var composer: some View {
        let files = model.attachments[group] ?? [], reading = model.attaching[group] ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            if let notice = model.notices[group] {
                HStack(spacing: 8) {
                    Text(verbatim: notice).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                    Button { model.notices[group] = nil } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).frame(width: 20, height: 20).contentShape(Rectangle()) }.buttonStyle(PressScale()).accessibilityLabel(en ? "Dismiss" : "Fechar")
                }.foregroundStyle(CompanionStyle.muted).padding(.leading, 14)
            }
            VStack(alignment: .leading, spacing: 10) {
                if !files.isEmpty || reading > 0 {
                    ScrollView(.horizontal) { AttachmentStrip(documents: files, loading: reading, en: en, disabled: false) { model.removeAttachment(at: $0, from: group) } }.scrollIndicators(.hidden).frame(height: 36)
                }
                AgentChatComposer(text: Binding(get: { model.drafts[group] ?? "" }, set: { model.drafts[group] = $0 }), focusID: group,
                                  placeholder: en ? "Message \(name), @ to call someone" : "Mensagem para \(name), @ para chamar alguém",
                                  pilot: pilot, caret: { place in if caret != place { caret = place } }, key: key, paste: { $0.forEach(attach) }, submit: send).frame(minHeight: 24)
                    .onChange(of: token) { old, now in
                        if old?.query != now?.query { marked = 0 }
                        if now == nil, closed != nil, GroupMention.token(in: draft, caret: caret, among: members.map(\.name)) == nil { closed = nil }
                    }
                HStack(spacing: 10) {
                    AttachButton(types: CompanionDocument.attachable, en: en, add: { attach(.file($0)) }, seats: { seats })
                    Text(verbatim: model.ready ? busy ? (en ? "You can write while they work" : "Pode escrever enquanto trabalham") : (isBoard ? (en ? "Chomp hands it out" : "O Chomp distribui") : (en ? "With @, answers who you call" : "Com @, responde quem você chamar")) : (en ? "Turn on the agent engine in Settings, AI models, for groups to answer." : "Para os grupos responderem, ligue o motor de agentes em Ajustes, Modelos de IA.")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    if model.ready, !members.isEmpty { LiveCallButton(name: name, en: en, isHere: { $0.isIn(group: group) }, press: { $0.press(group: group) }) }
                    DictationButton(id: "group." + group, en: en, disabled: false, read: { model.drafts[group] ?? "" }, write: { model.drafts[group] = $0 }, fail: { model.notices[group] = NSLocalizedString($0, comment: "") })
                    if busy {
                        Button { model.stop(group) } label: { Image(systemName: "stop.fill").font(.system(size: 12)).foregroundStyle(CompanionStyle.ink).frame(width: 32, height: 32).background(CompanionStyle.edge.opacity(0.14), in: SoftRect()).contentShape(SoftRect()) }
                            .buttonStyle(PressScale()).accessibilityLabel(en ? "Stop" : "Parar").help(en ? "Stop" : "Parar")
                    }
                    if !busy || canSend {
                    Button(action: send) { Image(systemName: "arrow.up").font(.system(size: 13, weight: .medium)).foregroundStyle(canSend ? CompanionStyle.accentOnFill : CompanionStyle.muted).frame(width: 32, height: 32).background(canSend ? CompanionStyle.accent : CompanionStyle.edge.opacity(0.08), in: SoftRect()).contentShape(SoftRect()) }
                        .buttonStyle(PressScale()).disabled(!canSend).accessibilityLabel(en ? "Send" : "Enviar")
                    }
                }
            }.padding(14).dashCard()
        }
    }
    private var canSend: Bool {
        model.ready && !members.isEmpty && model.attaching[group] == nil
            && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.attachments[group]?.isEmpty == false)
    }
    private func send() { if model.send(draft, in: group) { model.drafts[group] = "" } }
}

/// Uma fala do grupo, só com valores.
private struct GroupMessageRow: View, Equatable {
    let message: GroupMessage
    let name: String, look: BotLook?
    /// Para quem ela foi passada, ou quem ela marca.
    let otherName: String, otherLook: BotLook?
    let folder: String?
    let busy: Bool
    let reader: LocalChatPersona?
    let en: Bool

    @ViewBuilder var body: some View {
        switch message.kind {
        case .passed(let to), .asked(let to):
            let asked = message.kind == .asked(to: to)
            HStack(spacing: 8) {
                face(message.author, look, size: 20); Image(systemName: "arrow.right").font(.system(size: 10)); face(to, otherLook, size: 20)
                Text(verbatim: "\(name) \(asked ? (en ? "asked" : "perguntou a") : (en ? "handed to" : "passou para")) \(otherName): \(message.text)").lineLimit(2)
            }.font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
        case .summary:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) { face(message.author, look, size: 22); Text(verbatim: "\(name) · " + (en ? "summary" : "resumo")).font(.system(size: 13, weight: .medium)) }
                AgentMarkdownView(markdown: message.text, shops: [.team(.toni), .team(.sig)].contains(message.author))
                MessageBar(id: message.id, text: message.text, reader: reader).padding(.leading, -8)
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading).dashCard()
        case .failed:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.circle").font(.system(size: 12))
                Text(verbatim: "\(name): \(message.text)").font(.system(size: 13)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }.foregroundStyle(CompanionStyle.muted).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
        case .said:
            if message.author == .you {
                VStack(alignment: .trailing, spacing: 6) {
                if let files = message.attachments { MessageAttachments(items: files) }
                OwnWords(text: message.text).padding(.horizontal, 14).padding(.vertical, 10)
                    .background(CompanionStyle.edge.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).frame(maxWidth: 520, alignment: .trailing)
                MessageBar(id: message.id, text: message.text, date: message.date)
                }.frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    face(message.author, look, size: 34)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) { Text(verbatim: name).font(.system(size: 13, weight: .medium)); Text(verbatim: ProjectsPage.when(message.date, en)).font(.system(size: 11)).monospacedDigit().foregroundStyle(CompanionStyle.muted)
                            if let to = message.calls { Text(verbatim: to == .you ? (en ? "for you" : "para você") : (en ? "for " : "para ") + otherName).font(.system(size: 11, weight: .medium)).foregroundStyle(to == .you ? CompanionStyle.accent : CompanionStyle.muted) }
                        }
                        AgentMarkdownView(markdown: message.text, shops: [.team(.toni), .team(.sig)].contains(message.author))
                        if let folder { ReplyMediaView(text: message.text, folder: folder, busy: busy, en: en) }
                        MessageBar(id: message.id, text: message.text, note: message.by, reader: reader).padding(.leading, -8)
                    }
                    Spacer(minLength: 0)
                }.accessibilityElement(children: .contain)
            }
        }
    }
    @ViewBuilder private func face(_ author: GroupMessage.Author, _ look: BotLook?, size: CGFloat) -> some View {
        switch author {
        case .team(let person): AgentRingAvatar(persona: person, size: size)
        case .bot: BotRingAvatar(look: look ?? BotLook(), size: size)
        case .you: EmptyView()
        }
    }
}
