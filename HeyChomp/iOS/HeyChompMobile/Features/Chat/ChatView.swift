import SwiftUI

struct ChatView: View {
    let kind: Conversation.Kind
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var draft = ""
    @State private var confirmsClear = false
    @FocusState private var isTyping: Bool

    private var messages: [ChatMessage] { app.conversation(kind).messages }
    private var isGroup: Bool { switch kind { case .team, .project, .agent(.chomp): true; default: false } }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if messages.isEmpty { opening }
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        if index == 0 || !Calendar.current.isDate(message.date, inSameDayAs: messages[index - 1].date) {
                            Text(Self.day(message.date)).font(.footnote).foregroundStyle(Palette.muted).frame(maxWidth: .infinity)
                        }
                        MessageRow(message: message, showsSpeaker: isGroup)
                    }
                    if app.thinking == kind { typing }
                    Color.clear.frame(height: 1).id("fim")
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom)
            .onChange(of: messages.count) { withAnimation(Motion.page) { proxy.scrollTo("fim", anchor: .bottom) } }
            .onChange(of: isTyping) { proxy.scrollTo("fim", anchor: .bottom) }
        }
        .screen()
        .safeAreaInset(edge: .bottom, spacing: 0) { composer }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Button(action: openProfile) {
                    HStack(spacing: 8) { SpeakerFace(kind: kind, size: 30); Text(app.title(of: kind)).font(.headline) }
                }
                .buttonStyle(.hapticPlain)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Falar", systemImage: "mic") { router.voice = kind }
                    Button("Apagar conversa", systemImage: "trash", role: .destructive) { confirmsClear = true }.disabled(messages.isEmpty)
                } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("Mais")
            }
        }
        .confirmationDialog("Apagar esta conversa? Não dá para desfazer.", isPresented: $confirmsClear, titleVisibility: .visible) {
            Button("Apagar", role: .destructive) { app.clear(kind) }
        }
    }

    private func openProfile() {
        switch kind {
        case .agent(let agent): router.push(.agent(agent))
        case .bot(let id): router.push(.bot(id))
        case .project(let id): router.push(.project(id))
        case .team: break
        }
    }

    /// Conversa nova: exemplos do que dá para pedir de verdade.
    private var opening: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let problem = TeamBrain.problem {
                EmptyCard(title: "Ainda não dá para conversar", text: problem)
            } else {
                Text(prompts.isEmpty ? "Escreva para começar." : "Experimente").font(.footnote).foregroundStyle(Palette.muted)
                ForEach(prompts, id: \.self) { prompt in
                    Button { draft = prompt; isTyping = true } label: {
                        Text(prompt).font(.callout).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.card))
                    }
                    .buttonStyle(.hapticPlain)
                }
            }
        }
        .padding(.top, 20)
    }

    private var prompts: [String] {
        switch kind {
        case .agent(.gantt): ["Como está meu dia?", "Me lembra de ligar para a escola amanhã às 9h"]
        case .agent(.rita): ["Começa um foco de 25 minutos", "Me lembra de beber água a cada 2 horas"]
        case .agent(.elinor): ["Quanto posso gastar até o salário?", "Guarda a conta de luz de 180 reais, dia 15, todo mês"]
        case .agent(.toni): ["Acha um restaurante japonês perto", "Escreve uma mensagem avisando que vou atrasar 15 minutos"]
        case .agent(.ada): ["Me explica o que é um rebase", "Escreve uma regex para CEP"]
        case .agent(.chomp), .team: ["Como está meu dia e quanto posso gastar?", "@Rita como foi meu sono?"]
        case .bot, .project: []
        }
    }

    private var typing: some View {
        HStack(spacing: 10) {
            SpeakerFace(kind: app.thinkingAgent.map { .agent($0) } ?? kind, size: 30)
            ProgressView().controlSize(.small)
            Text(app.thinkingAgent == nil && isGroup ? "Escolhendo quem responde" : "Pensando no iPhone").font(.footnote).foregroundStyle(Palette.muted)
        }
        .accessibilityElement(children: .combine)
    }

    private var placeholder: String {
        switch kind {
        case .agent(let agent): agent.askPrompt
        case .team: "Mensagem · @ chama um só"
        case .project: "Mensagem · @ para um bot"
        case .bot: "Pergunte ao \(app.title(of: kind))"
        }
    }

    private var composer: some View {
        let isBusy = app.thinking != nil, text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return HStack(alignment: .bottom, spacing: 6) {
            TextField(placeholder, text: $draft, axis: .vertical).lineLimit(1...5).focused($isTyping)
                .padding(.leading, 16).padding(.vertical, 14)
            if app.thinking == kind {
                round("stop.fill", Palette.raised, Palette.ink, "Parar") { app.cancelReply() }
            } else if text.isEmpty {
                round("mic", Palette.accent, Palette.onAccent, "Falar") { isTyping = false; router.voice = kind }.disabled(isBusy)
            } else {
                round("arrow.up", Palette.ink, .black, "Enviar") { app.send(text, to: kind); draft = "" }.disabled(isBusy)
            }
        }
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(hex: 0x1A1A1D)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Palette.hairline))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Palette.page.ignoresSafeArea())
    }

    private func round(_ symbol: String, _ fill: Color, _ ink: Color, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(ink).frame(width: 38, height: 38).background(Circle().fill(fill)).padding(6)
        }
        .buttonStyle(.hapticPlain).accessibilityLabel(label)
    }

    private static func day(_ date: Date) -> String {
        "\(Calendar.current.isDateInToday(date) ? "Hoje" : Calendar.current.isDateInYesterday(date) ? "Ontem" : Clock.day(date).capitalizedFirst) \(Clock.time(date))"
    }
}

struct MessageRow: View {
    let message: ChatMessage
    var showsSpeaker = false
    @Environment(AppModel.self) private var app

    var body: some View {
        switch message.speaker {
        case .person:
            Text(message.text).font(.body).padding(.horizontal, 15).padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(hex: 0x1F1F22)))
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 50)
                .textSelection(.enabled)
        case .notice:
            Text(message.text).font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.horizontal, 20)
        case .agent(let agent): answer(face: AnyView(AgentAvatar(agent: agent, size: 30, showsRing: false)), name: agent.name, tint: agent.tint)
        case .bot(let id):
            let bot = app.bot(id)
            answer(face: bot.map { AnyView(BotFace($0, size: 30)) } ?? AnyView(EmptyView()), name: bot?.name ?? "Bot apagado", tint: Palette.muted)
        }
    }

    private func answer(face: AnyView, name: String, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if showsSpeaker { face }
            VStack(alignment: .leading, spacing: 8) {
                if showsSpeaker { Text(name).font(.footnote).foregroundStyle(tint) }
                Text(message.text).font(.body).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(action.verb).font(.footnote).foregroundStyle(Palette.muted)
                Text(action.title).font(.body)
                if !action.detail.isEmpty { Text(action.detail).font(.footnote).foregroundStyle(Palette.muted) }
            }
            switch action.state {
            case .waiting:
                HStack(spacing: 8) {
                    Button("Permitir") { run { await app.decide(action.id, allow: true) } }.buttonStyle(.chompPrimary)
                    Button("Negar") { run { await app.decide(action.id, allow: false) } }.buttonStyle(.chompSecondary)
                }
                .disabled(isRunning)
            case .done:
                HStack {
                    Label(action.doneText, systemImage: "checkmark").foregroundStyle(Palette.accent)
                    Spacer()
                    if action.canUndo, action.resultID != nil { Button("Desfazer") { run { await app.undo(action) } }.foregroundStyle(Palette.muted).disabled(isRunning) }
                }
                .font(.subheadline)
            case .undone: Text("Desfeito").font(.subheadline).foregroundStyle(Palette.muted)
            case .denied: Text("Você negou").font(.subheadline).foregroundStyle(Palette.muted)
            case .failed(let reason): Text(reason).font(.subheadline).foregroundStyle(Palette.destructive)
            }
        }
        .card(padding: 14)
    }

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

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let action = app.waiting.first(where: { $0.id == id })?.action {
                HStack(spacing: 14) {
                    AgentAvatar(agent: action.agent, size: 48)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(action.verb).font(.title3)
                        Text("\(action.agent.name) · roda neste iPhone").font(.footnote).foregroundStyle(Palette.muted)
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
                Button("Permitir uma vez") { decide(true) }.buttonStyle(.chompLarge)
                Button("Negar") { decide(false) }.buttonStyle(.chompLargeNeutral)
            } else {
                Text("Este pedido já foi respondido.").foregroundStyle(Palette.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .disabled(isRunning)
        .padding(20)
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible).presentationBackground(Color(hex: 0x1C1C1E))
    }

    private func decide(_ allow: Bool) {
        isRunning = true
        Task { await app.decide(id, allow: allow); dismiss() }
    }
}
