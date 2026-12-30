import SwiftUI

struct ChatView: View {
    let kind: Conversation.Kind
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var draft = ""
    @State private var confirmsClear = false
    @FocusState private var isTyping: Bool
    /// A tela acompanha a resposta enquanto ela se escreve, até a pessoa rolar ou o começo do texto ir sumir.
    @State private var follows = true
    @State private var base: CGFloat = 0
    @State private var position = ScrollPosition(edge: .bottom)

    private var messages: [ChatMessage] { app.conversation(kind).messages }
    private var names: [String] { app.members(of: kind).map(\.name) }
    private var isGroup: Bool { switch kind { case .team, .project: true; default: false } }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if messages.isEmpty { opening }
                ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                    if index == 0 || !Calendar.current.isDate(message.date, inSameDayAs: messages[index - 1].date) {
                        Text(Self.day(message.date)).font(.footnote).foregroundStyle(Palette.muted).frame(maxWidth: .infinity)
                    }
                    MessageRow(message: message, showsSpeaker: isGroup, names: names)
                }
                if let work = app.macWork[kind] { MacWorkRow(kind: kind, work: work) } else if app.thinking == kind { typing } else { MacNowRow(kind: kind) }
                ForEach(Array((app.waitingTexts[kind] ?? []).enumerated()), id: \.offset) { index, text in
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(text).font(.body).foregroundStyle(Palette.muted).padding(.horizontal, 14).padding(.vertical, 10).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.glass))
                        Button(tr("Vai quando esta resposta acabar · tirar", "Goes when this reply ends · take back")) { if let text = app.takeBack(index, in: kind) { draft = [draft, text].filter { !$0.isEmpty }.joined(separator: "\n") } }
                            .font(.footnote).foregroundStyle(Palette.muted).frame(minHeight: 44).buttonStyle(.hapticPlain)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                Color.clear.frame(height: 1).id("fim")
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .defaultScrollAnchor(.bottom).scrollPosition($position)
        .onScrollGeometryChange(for: [CGFloat].self) { [$0.contentSize.height, $0.containerSize.height - $0.contentInsets.top - $0.contentInsets.bottom, $0.contentOffset.y] } action: { old, new in
            if app.fresh.isEmpty { base = new[0] }
            guard follows, new[0] != old[0] || new[1] != old[1] else { return }
            // Resposta maior que a tela: para no começo dela, para dar para ler.
            if new[0] - base < new[1] * 0.8 { position.scrollTo(edge: .bottom) } else { position.scrollTo(y: new[2]); follows = false }
        }
        .onScrollPhaseChange { _, phase, context in
            if phase == .interacting { follows = false }
            if phase == .idle { follows = context.geometry.visibleRect.maxY >= context.geometry.contentSize.height - 60 }
        }
        .onChange(of: messages.count) { if messages.last?.speaker == .person { follows = true }; if follows { withAnimation(Motion.page) { position.scrollTo(edge: .bottom) } } }
        .onChange(of: isTyping) { follows = true; position.scrollTo(edge: .bottom) }
        .screen()
        .safeAreaInset(edge: .bottom, spacing: 0) { VStack(spacing: 0) { mentions; composer }.background(Palette.page.ignoresSafeArea()) }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if let text = router.draft { router.draft = nil; draft = text; isTyping = true } }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Button(action: openProfile) {
                    HStack(spacing: 8) { SpeakerFace(kind: kind, size: 30); Text(app.title(of: kind)).font(.headline).lineLimit(1) }
                }
                .buttonStyle(.hapticPlain)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if app.canCall(kind) { Button(tr("Ligar", "Call"), systemImage: "phone") { router.dictates = false; router.voice = kind } }
                    Button(app.canCall(kind) ? tr("Falar sem ligação", "Talk without a call") : tr("Falar", "Talk"), systemImage: "mic") { router.dictates = true; router.voice = kind }
                    if let agent = kind.agent { Button(tr("Nova conversa", "New chat"), systemImage: "square.and.pencil") { router.path.removeLast(); router.push(.chat(.chat(agent, UUID()))) } }
                    Button(tr("Apagar conversa", "Delete conversation"), systemImage: "trash", role: .destructive) { confirmsClear = true }.disabled(messages.isEmpty)
                } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel(tr("Mais", "More"))
            }
        }
        .confirmationDialog(app.cloud.isOn ? tr("Apagar esta conversa? Ela sai também do Mac. Não dá para desfazer.", "Delete this conversation? It also leaves your Mac. This can't be undone.") : tr("Apagar esta conversa? Não dá para desfazer.", "Delete this conversation? This can't be undone."), isPresented: $confirmsClear, titleVisibility: .visible) {
            Button(tr("Apagar", "Delete"), role: .destructive) { app.clear(kind) }
        }
    }

    private func openProfile() {
        switch kind {
        case .agent(let agent), .chat(let agent, _): router.push(.agent(agent))
        case .bot(let id): router.push(.bot(id))
        case .project(let id): router.push(.project(id))
        case .team: break
        }
    }

    /// Conversa nova: exemplos do que dá para pedir de verdade.
    private var opening: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !app.runsOnMac(kind), let problem = TeamBrain.problem {
                EmptyCard(title: tr("Ainda não dá para conversar", "You can't chat yet"), text: problem)
            } else {
                SpeakerScene(kind: kind, scale: 1.4, lasts: 120).frame(maxWidth: .infinity).padding(.bottom, 8)
                Text(prompts.isEmpty ? tr("Escreva para começar.", "Write to begin.") : tr("Experimente", "Try")).font(.footnote).foregroundStyle(Palette.muted)
                ForEach(prompts, id: \.self) { prompt in
                    Button { draft = prompt; isTyping = true } label: {
                        Text(prompt).font(.callout).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.glass))
                    }
                    .buttonStyle(.hapticPlain)
                }
            }
        }
        .padding(.top, 20)
    }

    private var prompts: [String] {
        switch kind {
        case .agent(.gantt), .chat(.gantt, _): [tr("Como está meu dia?", "How is my day looking?"), tr("Me lembra de ligar para a escola amanhã às 9h", "Remind me to call the school tomorrow at 9 AM")]
        case .agent(.rita), .chat(.rita, _): [tr("Começa um foco de 25 minutos", "Start a 25 minute focus"), tr("Me lembra de beber água a cada 2 horas", "Remind me to drink water every 2 hours")]
        case .agent(.elinor), .chat(.elinor, _): [tr("Quanto posso gastar até o salário?", "How much can I spend until payday?"), tr("Guarda a conta de luz de 180 reais, dia 15, todo mês", "Save the 180 power bill, on the 15th, every month")]
        case .agent(.toni), .chat(.toni, _): [tr("Acha um restaurante japonês perto", "Find a Japanese restaurant nearby"), tr("Escreve uma mensagem avisando que vou atrasar 15 minutos", "Write a message saying I'll be 15 minutes late")]
        case .agent(.ada), .chat(.ada, _): [tr("Me explica o que é um rebase", "Explain what a rebase is"), tr("Escreve uma regex para CEP", "Write a regex for ZIP codes")]
        case .agent(.chomp), .chat(.chomp, _), .team: [tr("Como está meu dia e quanto posso gastar?", "How is my day looking and how much can I spend?"), tr("@Rita como foi meu sono?", "@Rita how did I sleep?")]
        case .bot, .project: []
        }
    }

    @State private var typingSince = Date.now
    private var typing: some View {
        ChompWait(plays: kind.agent == .chomp && app.thinkingAgent == nil, since: typingSince, word: tr("pensando", "thinking")) { HStack(spacing: 10) {
            SpeakerScene(kind: app.thinkingAgent.map { .agent($0) } ?? kind).id(app.thinkingAgent)
            WorkPhraseText(step: app.thinkingAgent == nil && (isGroup || kind.agent == .chomp) ? tr("escolhendo quem responde", "choosing who answers") : tr("pensando", "thinking"), since: typingSince, prefix: app.thinkingAgent.map { $0.name + " · " } ?? "").font(.footnote)
        } }
        .accessibilityElement(children: .combine).onAppear { typingSince = .now }
    }

    private var placeholder: String {
        switch kind {
        case .agent(let agent), .chat(let agent, _): agent.askPrompt
        case .team: tr("Mensagem, @ para chamar alguém", "Message · @ calls just one")
        case .project: tr("Mensagem · @ para um bot", "Message · @ for a bot")
        case .bot: tr("Pergunte ao \(app.title(of: kind))", "Ask \(app.title(of: kind))")
        }
    }

    private var composer: some View {
        let isBusy = app.isBusy(kind), text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 0) { HStack(alignment: .bottom, spacing: 6) {
            if isGroup, !names.isEmpty {
                Button(action: startMention) { Image(systemName: "at").font(.body).foregroundStyle(Palette.muted).frame(width: 44, height: 50).contentShape(Rectangle()) }
                    .buttonStyle(.hapticPlain).accessibilityLabel(tr("Marcar alguém", "Mention someone"))
            }
            TextField(placeholder, text: $draft, axis: .vertical).lineLimit(1...5).focused($isTyping)
                .padding(.leading, isGroup && !names.isEmpty ? 0 : 16).padding(.vertical, 14)
            if app.thinking == kind || app.macWork[kind] != nil {
                round("stop.fill", Palette.raised, Palette.ink, tr("Parar", "Stop")) { app.stop(kind) }
                if !text.isEmpty { round("arrow.up", Palette.ink, Palette.page, tr("Enviar", "Send")) { if app.send(text, to: kind) { draft = "" } } }
            } else if text.isEmpty {
                round(app.canCall(kind) ? "phone.fill" : "mic", Palette.accent, Palette.onAccent, app.canCall(kind) ? tr("Ligar", "Call") : tr("Falar", "Talk")) { isTyping = false; router.voice = kind }.disabled(isBusy)
            } else {
                round("arrow.up", Palette.ink, Palette.page, tr("Enviar", "Send")) { if app.send(text, to: kind) { draft = "" } }.disabled(isBusy)
            }
        }
            if app.canUseMac(kind) { ModelChip(kind: kind).padding(.leading, 6).padding(.bottom, 6) }
        }
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Palette.bubble))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Palette.hairline))
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private var token: GroupMention.Token? { isTyping ? GroupMention.token(in: draft, caret: (draft as NSString).length, among: names) : nil }

    /// Ao digitar @, quem dá para chamar. Tocar completa o nome.
    @ViewBuilder private var mentions: some View {
        let found = token.map { token in app.members(of: kind).filter { GroupMention.matches($0.name, token.query) } } ?? []
        if let token, !found.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(found) { member in
                        Button { draft = (draft as NSString).replacingCharacters(in: token.range, with: "@\(member.name) ") } label: {
                            HStack(spacing: 8) { face(member.speaker); Text(member.name).font(.callout) }
                                .padding(.leading, 6).padding(.trailing, 14).frame(height: 44)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.raised))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.hapticPlain).accessibilityLabel(tr("Marcar \(member.name)", "Mention \(member.name)"))
                    }
                }
                .padding(.horizontal, 12).padding(.top, 8)
            }
            .scrollIndicators(.hidden)
        }
    }

    @ViewBuilder private func face(_ speaker: Speaker) -> some View {
        switch speaker {
        case .agent(let agent): SpeakerFace(kind: .agent(agent), size: 32)
        case .bot(let id): SpeakerFace(kind: .bot(id), size: 32)
        case .person, .notice: EmptyView()
        }
    }

    private func startMention() {
        isTyping = true
        guard token == nil else { return }
        draft += draft.isEmpty || draft.last?.isWhitespace == true ? "@" : " @"
    }

    private func round(_ symbol: String, _ fill: Color, _ ink: Color, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(ink).frame(width: 38, height: 38).background(Circle().fill(fill)).padding(6)
        }
        .buttonStyle(.hapticPlain).accessibilityLabel(label)
    }

    private static func day(_ date: Date) -> String {
        tr("\(Calendar.current.isDateInToday(date) ? "Hoje" : Calendar.current.isDateInYesterday(date) ? "Ontem" : Clock.day(date).capitalizedFirst) \(Clock.time(date))", "\(Calendar.current.isDateInToday(date) ? "Today" : Calendar.current.isDateInYesterday(date) ? "Yesterday" : Clock.day(date).capitalizedFirst) \(Clock.time(date))")
    }
}

struct MessageRow: View {
    let message: ChatMessage
    var showsSpeaker = false
    var names: [String] = []
    @Environment(AppModel.self) private var app

    var body: some View {
        switch message.speaker {
        case .person:
            Text(marked).font(.body).padding(.horizontal, 15).padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.bubble))
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 50)
                .textSelection(.enabled)
        case .notice:
            Text(message.text).font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.horizontal, 20)
        case .agent(let agent): answer(face: AnyView(AgentAvatar(agent: agent, size: 30, showsRing: false)), name: agent.name, tint: agent.tint)
        case .bot(let id):
            let bot = app.bot(id)
            answer(face: bot.map { AnyView(BotFace($0, size: 30)) } ?? AnyView(EmptyView()), name: bot?.name ?? tr("Bot apagado", "Deleted bot"), tint: Palette.muted)
        }
    }

    /// Compras são do Toni; o Chomp às vezes entrega o que ele achou.
    private var shops: Bool { message.speaker == .agent(.toni) || message.speaker == .agent(.chomp) }

    /// Os nomes marcados ficam em menta.
    private var marked: AttributedString {
        var text = AttributedString(message.text)
        for name in GroupMention.called(in: message.text, among: names) {
            var from = text.startIndex
            while let range = text[from...].range(of: "@" + name, options: [.caseInsensitive, .diacriticInsensitive]) { text[range].foregroundColor = Palette.accent; from = range.upperBound }
        }
        return text
    }

    private func answer(face: AnyView, name: String, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if showsSpeaker { face }
            VStack(alignment: .leading, spacing: 8) {
                if showsSpeaker { Text(name).font(.footnote).foregroundStyle(tint) }
                WrittenReply(text: message.text, isFresh: app.fresh.contains(message.id), finished: { app.fresh.remove(message.id) }) { shown, tail in
                    let pieces = Array(ReplyTable.split(shown).enumerated())
                    ForEach(pieces, id: \.offset) { index, piece in
                        switch piece {
                        case .text(let text): Text(WrittenReply<EmptyView>.fading(ReplyTable.shown(text), index == pieces.count - 1 ? tail : 0)).font(.body).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        case .table(let table): ReplyTableView(table: table, size: 15, ink: Palette.ink, muted: Palette.muted, line: Palette.track, fill: Palette.card)
                        }
                    }
                }
                let products = !shops || app.fresh.contains(message.id) ? [] : ReplyProduct.find(message.text)
                if !products.isEmpty { ReplyProductsView(products: products, en: AppLanguage.english, size: 15, ink: Palette.ink, muted: Palette.muted, line: Palette.track, fill: Palette.card) }
                if let by = message.by, !app.fresh.contains(message.id) { Text(by).font(.caption).foregroundStyle(Palette.muted) }
                // Com o Mac ligado, a pessoa precisa saber quando não foi o modelo dele.
                else if message.by == nil, message.remote != true, message.speaker != .notice, app.cloud.isOn, app.cloud.offer?.asks == true { Text((message.helper.map { tr("Dados: ", "Data: ") + $0.name + " · " } ?? "") + tr("Modelo da Apple, neste iPhone", "Apple's model, on this iPhone")).font(.caption).foregroundStyle(Palette.muted) }
                ForEach(message.actions) { ActionCard(action: $0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// O que o agente preparou, com Permitir e Negar, e o resultado depois.
struct ActionCard: View {
    let action: ProposedAction
    @Environment(AppModel.self) private var app
    @State private var isRunning = false
    @State private var reply = PermitReply()
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if action.state == .waiting { PermitStage(scene: action.scene, reply: reply, ink: .phone, calm: calm) { SceneActor(kind: .agent(action.agent)) } }
            VStack(alignment: .leading, spacing: 3) {
                Text(action.verb).font(.footnote).foregroundStyle(Palette.muted)
                Text(action.title).font(.body)
                if !action.detail.isEmpty { Text(action.detail).font(.footnote).foregroundStyle(Palette.muted) }
            }
            switch action.state {
            case .waiting:
                if reply.isAnswered { PermitAnswer(allowed: reply.allowed) } else {
                    HStack(spacing: 8) {
                        Button(tr("Permitir", "Allow")) { answer(true) }.buttonStyle(.chompPrimary)
                        Button(tr("Negar", "Deny")) { answer(false) }.buttonStyle(.chompSecondary)
                    }
                    .disabled(isRunning)
                }
            case .done:
                HStack {
                    Label(action.doneText, systemImage: "checkmark").foregroundStyle(Palette.accent)
                    Spacer()
                    if action.canUndo, action.resultID != nil { Button(tr("Desfazer", "Undo")) { run { await app.undo(action) } }.foregroundStyle(Palette.muted).disabled(isRunning) }
                }
                .font(.subheadline)
            case .undone: Text(tr("Desfeito", "Undone")).font(.subheadline).foregroundStyle(Palette.muted)
            case .denied: Text(tr("Você negou", "You denied it")).font(.subheadline).foregroundStyle(Palette.muted)
            case .failed(let reason): Text(reason).font(.subheadline).foregroundStyle(Palette.destructive)
            }
        }
        .card(padding: 14)
        .animation(calm ? nil : Motion.page, value: action.state)
        .onDisappear { reply.deliver() }
    }

    private func answer(_ allow: Bool) { reply.answer(allow, calm: calm) { run { await app.decide(action.id, allow: allow) } } }
    private func run(_ work: @escaping () async -> Void) {
        guard !isRunning else { return }
        isRunning = true
        Task { await work(); isRunning = false }
    }
}

/// Folha de aprovação, aberta em Hoje.
struct RequestSheet: View {
    let id: UUID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var isRunning = false
    @State private var reply = PermitReply()
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let action = app.waiting.first(where: { $0.id == id })?.action {
                PermitStage(scene: action.scene, reply: reply, ink: .phone, calm: calm) { SceneActor(kind: .agent(action.agent)) }
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(action.verb).font(.title3)
                        Text(tr("\(action.agent.name) · roda neste iPhone", "\(action.agent.name) · runs on this iPhone")).font(.footnote).foregroundStyle(Palette.muted)
                    }
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(action.title).font(.body)
                        if !action.detail.isEmpty { Text(action.detail).font(.subheadline).foregroundStyle(Palette.muted) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.raised))
                }
                .scrollBounceBehavior(.basedOnSize)
                Button(tr("Permitir uma vez", "Allow once")) { decide(true) }.buttonStyle(.chompLarge)
                Button(tr("Negar", "Deny")) { decide(false) }.buttonStyle(.chompLargeNeutral)
            } else {
                Text(tr("Este pedido já foi respondido.", "This request was already answered.")).foregroundStyle(Palette.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .disabled(isRunning)
        .onDisappear { reply.deliver() }
        .padding(20)
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible).presentationBackground(Palette.sheet)
    }

    private func decide(_ allow: Bool) {
        isRunning = true
        reply.answer(allow, calm: calm) { Task { await app.decide(id, allow: allow); dismiss() } }
    }
}

extension SceneCast {
    init(_ agent: Agent) {
        self = switch agent { case .chomp: .chomp; case .rita: .rita; case .ada: .ada; case .gantt: .gantt; case .elinor: .elinor; case .toni: .toni }
    }
    init(_ bot: Bot) { self = .bot(Color(hex: bot.color), Wear(rawValue: bot.trait.rawValue) ?? .cap, seed: Self.seed(bot.id.uuidString)) }
}

/// Quem fala, fazendo o dele: no lugar do rosto enquanto a resposta não chega, e no chat que ainda está vazio.
struct SpeakerScene: View {
    let kind: Conversation.Kind
    var scale = 0.8
    var lasts = Double.infinity
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        if let cast { TeamScene(cast: cast, scale: scale, ink: .phone, calm: calm, lasts: lasts) } else { SpeakerFace(kind: kind, size: 30) }
    }

    private var cast: SceneCast? {
        switch kind {
        case .agent(let agent), .chat(let agent, _): SceneCast(agent)
        case .team: .chomp
        case .bot(let id): app.bot(id).map { SceneCast($0) }
        case .project(let id): app.archive.projects.first { $0.id == id }?.bots.first.map { SceneCast($0) }
        }
    }
}

extension SceneInk {
    static let phone = SceneInk(ink: Palette.ink, muted: Palette.muted, card: Palette.card, accent: Palette.accent, onAccent: Palette.onAccent)
}

/// Quem pediu, de pé na cena do cartão.
struct SceneActor: View {
    let kind: Conversation.Kind
    var body: some View {
        if let agent = kind.agent { Image(decorative: agent.figure).resizable().scaledToFit().frame(width: 78, height: 78, alignment: .bottom).padding(.bottom, 3) }
        else { SpeakerFace(kind: kind, size: 72).padding(.bottom, 6) }
    }
}

/// O lugar dos botões depois da resposta.
struct PermitAnswer: View {
    let allowed: Bool
    var body: some View {
        Label(allowed ? tr("Permitido", "Allowed") : tr("Negado", "Denied"), systemImage: allowed ? "checkmark" : "arrow.uturn.backward")
            .font(.subheadline.weight(.medium)).foregroundStyle(allowed ? Palette.accent : Palette.muted).padding(.vertical, 10)
    }
}

extension ProposedAction {
    /// Só o que o pedido traz: nome, hora, duração e valor de verdade.
    var scene: PermitScene {
        switch kind {
        case .reminder, .event: date == nil ? PermitScene(.gate, title) : PermitScene(.day, title, start: date, minutes: minutes ?? (kind == .event ? 60 : 30))
        case .journal: PermitScene(.gate, title)
        case .focus: PermitScene(.ring, minutes: minutes ?? 25)
        case .repeating: PermitScene(.ring, minutes: minutes ?? 120)
        case .bill: PermitScene(.coin, [title, amount.map { Money.shown($0, cents: true) }].compactMap { $0 }.joined(separator: " · "))
        case .call, .message, .place: PermitScene(.plane, title)
        }
    }
}
