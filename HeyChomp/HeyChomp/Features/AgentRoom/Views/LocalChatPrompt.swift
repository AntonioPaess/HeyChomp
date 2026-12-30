import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct LocalChatPrompt: View {
    @ObservedObject var chat: LocalChatViewModel
    @ObservedObject private var permissions = EnginePermissionCenter.shared
    let conversation: LocalChatConversation
    var compact: Bool
    var active: Bool
    @Environment(\.islandPreview) private var preview
    @Environment(\.islandReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @State private var followsReply = true
    @State private var notebookMessageID: String?
    private struct NotebookResult: Equatable {
        let conversationID: String
        let messageID: String?
    }
    private var notebookResult: NotebookResult {
        let message = conversation.messages.last
        let ready = conversation.persona == .ada && chat.states[conversation.id] == .completed
        let id = ready && message?.role == .assistant && message?.text.isEmpty == false ? message?.id : nil
        return NotebookResult(conversationID: conversation.id, messageID: id)
    }
    private var working: Bool { chat.generatingID == conversation.id }
    private var en: Bool { locale.language.languageCode?.identifier == "en" }
    private var promptPlaceholder: String {
        if en { return "Ask \(conversation.persona.title)…" }
        let article = [.sig, .gantt].contains(conversation.persona) ? "ao" : "à"
        return "Pergunte \(article) \(conversation.persona.title)…"
    }
    private var needsScreenPermission: Bool {
        guard let reply = conversation.messages.last, reply.role == .assistant else { return false }
        return [false, true].contains { reply.text == ScreenInspectionFailure.permission.message(english: $0) }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            AgentChatBackground()
            VStack(alignment: .leading, spacing: 8) {
                headerBar
                transcript
                if !compact { recoverySections }
                let attached = chat.attachments[conversation.id] ?? [], reading = chat.attaching[conversation.id] ?? 0
                if !attached.isEmpty || reading > 0 {
                    let strip = AttachmentStrip(documents: attached, loading: reading, en: en) { chat.removeAttachment(at: $0, from: conversation.id) }
                    Group {
                        if preview { strip.frame(maxWidth: .infinity, alignment: .leading).clipped() }
                        else { ScrollView(.horizontal) { strip }.scrollIndicators(.hidden) }
                    }.frame(height: 36)
                }
                if !preview, chat.usesEngine { EngineScreenNotice(host: .shared) }
                if !preview, !compact, chat.usesEngine { LimitNotice(chat: chat, host: .shared, conversation: conversation, en: en) }
                composer
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 12)
        }
        .frame(minHeight: compact ? nil : 320)
        .frame(maxHeight: compact ? .infinity : nil)
        .padding(.bottom, 10)
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            for url in urls { Task { await chat.attach(url, to: conversation.id) } }
            return true
        }
        .onChange(of: notebookResult) { previous, current in
            notebookMessageID = active && previous.conversationID == current.conversationID ? current.messageID : nil
        }
        .onChange(of: active) { _, visible in if !visible { notebookMessageID = nil } }
        .onDisappear { notebookMessageID = nil; if !compact, !preview { permissions.onScreen.remove("") } }
        .onChange(of: working && !compact && !preview, initial: true) { _, shows in if shows { permissions.onScreen.insert("") } else if !compact, !preview { permissions.onScreen.remove("") } }
        .animation(preview || reduceMotion ? nil : AdaRoomTheme.springAnimation, value: conversation.messages.count)
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            ZStack {
                PersonaChatAvatar(persona: conversation.persona, gesture: working ? chat.gesture : nil, state: chat.states[conversation.id] ?? .ready,
                                  active: active && !reduceMotion && !preview, size: compact ? 26 : 40)
                    .allowsHitTesting(false)
            }.frame(width: compact ? 30 : 46, height: compact ? 30 : 46)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(conversation.persona.title)
                        .font(.system(size: compact ? 12.5 : 16, weight: .semibold)).lineLimit(1).fixedSize()
                        .foregroundStyle(AdaRoomTheme.assistantTextColor(for: colorScheme))
                    Circle()
                        .fill(working ? CompanionStyle.accent : chat.readiness.available ? CompanionStyle.wash(conversation.persona) : Color.secondary.opacity(0.5))
                        .frame(width: 5.5, height: 5.5).accessibilityHidden(true)
                }.accessibilityElement(children: .combine)
                    .accessibilityValue(working ? chat.gesture.title(en) : chat.readiness.available ? (en ? "Ready" : "Pronto") : (en ? "Model unavailable" : "Modelo indisponível"))
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            picker
            Button {
                followsReply.toggle()
            } label: {
                Image(systemName: followsReply ? "arrow.down.to.line.compact" : "pause")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(followsReply ? CompanionStyle.ink : CompanionStyle.muted)
                    .frame(width: 26, height: 24)
                    .background(CompanionStyle.edge.opacity(followsReply ? 0.08 : 0.04), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(en ? "Auto-scroll" : "Acompanhar")
            .help(en ? "Automatically follow new replies" : "Acompanhar novas respostas automaticamente")
        }
    }

    private var transcript: some View {
        Group {
            if preview {
                GeometryReader { size in
                    VStack(alignment: .leading, spacing: 6) { rows }
                        .frame(width: size.size.width, alignment: .topLeading).fixedSize(horizontal: false, vertical: true)
                        .frame(height: size.size.height, alignment: followsReply ? .bottom : .top).clipped()
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 14) { rows }.padding(.vertical, 8)
                            .frame(maxWidth: WorkspaceMetrics.chatWidth).frame(maxWidth: .infinity)
                    }
                    .onChange(of: conversation.messages) { _, _ in if followsReply { proxy.scrollTo("chat-bottom", anchor: .bottom) } }
                    .onChange(of: conversation.id) { _, _ in scrollToSelection(proxy) }
                    .onChange(of: pending?.idempotencyKey) { _, now in if now != nil { Task { proxy.scrollTo("chat-bottom", anchor: .bottom) } } }
                    .onChange(of: chat.messageFocus) { _, _ in scrollToSelection(proxy) }
                    .onChange(of: chat.notice) { _, _ in if compact && followsReply { proxy.scrollTo("chat-bottom", anchor: .bottom) } }
                    .onChange(of: chat.readiness) { _, _ in if compact && followsReply { proxy.scrollTo("chat-bottom", anchor: .bottom) } }
                    .onAppear { scrollToSelection(proxy) }
                }
            }
        }.frame(minHeight: compact ? 88 : 160).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func scrollToSelection(_ proxy: ScrollViewProxy) {
        if let focus = chat.messageFocus, focus.chatID == conversation.id {
            followsReply = false; proxy.scrollTo(focus.messageID, anchor: .center)
        } else {
            followsReply = true; proxy.scrollTo("chat-bottom", anchor: .bottom)
        }
    }
    /// O pedido de um bot fica na conversa dele, não na de quem estiver aberta.
    private var pending: ActionRequest? { preview || !working ? nil : permissions.pending.first { $0.agent.project == nil } }
    static func reader(for message: LocalChatMessage, in conversation: LocalChatConversation, chat: LocalChatViewModel) -> LocalChatPersona? {
        ReadAloud.reader(for: message, persona: conversation.persona, conversationIsPrivate: chat.keepsPrivate(conversation.id))
    }
    @ViewBuilder private var rows: some View {
        if conversation.messages.isEmpty {
            if compact {
                VStack(alignment: .leading, spacing: 6) {
                    Text(en ? "A small next step, together." : "Um próximo passo, juntos.")
                        .font(AdaRoomTheme.titleFont(size: 14))
                        .foregroundStyle(AdaRoomTheme.assistantTextColor(for: colorScheme))
                    Text(en ? "Ask, attach something, or tell me where you’re stuck." : "Pergunte, anexe um documento ou me diga onde você travou.")
                        .font(AdaRoomTheme.bodyFont(size: 12))
                        .foregroundStyle(CompanionStyle.muted)
                }.padding(.top, 18)
            } else {
                // Each specialist greets you in their own way, says who they are and offers a start.
                VStack(spacing: 12) {
                    TeamScene(cast: SceneCast(conversation.persona), scale: 1.7, ink: .mac, calm: reduceMotion || !active || preview, lasts: 120)
                        .id(conversation.id).padding(.bottom, 8)
                    Text(CompanionTeamProfile.of(conversation.persona, en: en).intro)
                        .font(.system(size: 15)).multilineTextAlignment(.center).frame(maxWidth: 460)
                    HStack(spacing: 8) {
                        ForEach(PersonaChatMotion.suggestions(conversation.persona, en: en), id: \.self) { suggestion in
                            Button(suggestion) { chat.drafts[conversation.id] = suggestion }
                                .buttonStyle(CompanionButtonStyle(compact: true))
                        }
                    }.padding(.top, 4)
                }
                .frame(maxWidth: .infinity).padding(.top, 36)
            }
        }
        ForEach(conversation.messages.filter { $0.role != .system }) { message in
            VStack(alignment: .leading, spacing: 4) {
                if notebookMessageID == message.id {
                    CompanionCharacter(size: 64, avatar: .ada, animates: active, animation: .completed)
                        .id(message.id)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, 8)
                }
                if let files = message.attachments, !files.isEmpty { MessageAttachments(items: files).frame(maxWidth: .infinity, alignment: .trailing) }
                AgentChatBubble(message: CodingMessage(id: message.id, role: message.role == .user ? .user : .assistant, text: message.text + (message.attachedFiles.map { "\n\n📎 " + $0.joined(separator: " · ") } ?? "")),
                    isStreaming: working && message.id == conversation.messages.last?.id, shops: [.toni, .sig].contains(conversation.persona))
                if message.byCall == true {
                    Label(en ? "Said on the call" : "Dito na chamada", systemImage: "phone").font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
                        .padding(.trailing, 10).frame(maxWidth: .infinity, alignment: .trailing)
                }
                let writing = working && message.id == conversation.messages.last?.id
                if !preview, !message.text.isEmpty, !writing {
                    let mine = message.role == .user, text = mine ? message.text : AdaThoughtDisclosure.parse(message.text).visibleReply
                    MessageBar(id: message.id, text: text, date: message.date, note: message.answeredBy.map { en ? "Answered by \($0)" : "Respondido por \($0)" },
                               // A voz é pela internet: saúde e conversa com IA privada não vão para ela.
                               reader: Self.reader(for: message, in: conversation, chat: chat),
                               fork: mine || compact ? nil : { Task { await chat.fork(conversation.id, at: message.id) } }) { save(message) }
                        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
                }
            }
            .padding(3)
            .background(CompanionStyle.edge.opacity(chat.messageFocus?.chatID == conversation.id && chat.messageFocus?.messageID == message.id ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 18))
            .id(message.id)
            if let handoff = message.handoff {
                Button { chat.select(handoff.conversationID) } label: { Label(en ? "Continue with \(handoff.persona.title)" : "Continuar com \(handoff.persona.title)", systemImage: "arrow.up.right") }.buttonStyle(.bordered)
            }
            if let receipt = message.utilityReceipt, let awake = chat.awakeStatusProvider?() {
                KeepAwakeInlineCard(model: awake, receipt: receipt)
            }
        }
        if working && conversation.messages.last?.text.isEmpty == true {
            VStack(alignment: .leading, spacing: 6) {
                let since = chat.generationStartedAt ?? .now, chomp = conversation.persona == .sig && !compact && !preview
                WaitSkitLine(since: since, word: chat.gesture.title(en), ink: .mac, calm: reduceMotion || !chomp || pending != nil) {
                    HStack(spacing: 10) {
                        if active { TeamScene(cast: SceneCast(conversation.persona), scale: compact ? 0.6 : 0.8, ink: .mac, calm: reduceMotion || preview) }
                        WorkPhraseText(step: chat.gesture.title(en), since: since, prefix: conversation.persona.title + " · ", showsTime: true)
                            .font(AdaRoomTheme.badgeFont(size: 11))
                        Spacer(minLength: 32)
                    }
                } chomp: { SceneActor(agent: AgentRef(role: .chomp, id: LocalChatPersona.sig.rawValue, project: nil), calm: true) } elinor: { SceneActor(agent: AgentRef(role: .elinor, id: LocalChatPersona.elinor.rawValue, project: nil), happy: true, calm: true) }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
        // O pedido é a última fala: rola junto com a conversa e nunca toma o lugar da leitura.
        if let pending {
            EnginePermissionCard(request: pending) { choice in
                permissions.answer(pending.idempotencyKey, allow: choice != .deny, always: choice == .always)
            }.id(pending.idempotencyKey)
        }
        ForEach(Array((chat.waiting[conversation.id] ?? []).enumerated()), id: \.offset) { index, text in
            VStack(alignment: .trailing, spacing: 4) {
                Text(verbatim: text + (chat.waitingFiles(index, in: conversation.id).map { "\n" + $0 } ?? "")).font(.system(size: compact ? 12.5 : 14)).foregroundStyle(CompanionStyle.muted).padding(.horizontal, 14).padding(.vertical, 10)
                    .background(CompanionStyle.edge.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                Button(en ? "Goes when this reply ends · take back" : "Vai quando esta resposta acabar · tirar") { chat.takeBack(index, in: conversation.id) }
                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted)
            }.frame(maxWidth: .infinity, alignment: .trailing)
        }
        if compact { recoverySections }
        Color.clear.frame(height: 1).id("chat-bottom")
    }
    /// Com código na resposta, dá para escolher só um trecho dele.
    @ViewBuilder private func save(_ message: LocalChatMessage) -> some View {
        if chat.canSaveReply(message.id, in: conversation.id) {
            let blocks = CompanionArtifactLibrary.codeBlocks(in: message.text), name = en ? "Save reply to library" : "Salvar resposta na biblioteca"
            if blocks.isEmpty {
                Button { chat.saveReply(message.id, in: conversation.id) } label: { MessageBarIcon(symbol: "bookmark") }.help(name).accessibilityLabel(name)
            } else {
                Menu {
                    Button(en ? "Save reply" : "Salvar resposta") { chat.saveReply(message.id, in: conversation.id) }
                    ForEach(blocks.indices, id: \.self) { index in
                        Button(en ? "Save code \(index + 1) · \(blocks[index].language)" : "Salvar código \(index + 1) · \(blocks[index].language)") {
                            chat.saveReply(message.id, in: conversation.id, codeBlock: index)
                        }
                    }
                } label: { MessageBarIcon(symbol: "bookmark") }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help(name).accessibilityLabel(name)
            }
        }
    }
    @ViewBuilder private var recoverySections: some View {
        if !chat.readiness.available { availability }
        if let notice = chat.notice { noticeCard(notice) }
        if needsScreenPermission {
            ScreenPermissionHelp(language: en ? "en-US" : "pt-BR", retry: {
                chat.retryScreenRequest(in: conversation.id)
            }, isRetrying: chat.generatingID != nil).padding(10)
        }
    }
    private var availability: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Model unavailable", systemImage: "apple.intelligence").font(.caption.weight(.semibold))
            Text(LocalizedStringKey(chat.readiness.reason ?? "The on-device model is unavailable."))
                .font(.caption).foregroundStyle(CompanionStyle.muted)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { availabilityActions }
                VStack(alignment: .leading, spacing: 8) { availabilityActions }
            }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(CompanionStyle.edge.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
    }
    @ViewBuilder private var availabilityActions: some View {
        Button("Check again") { Task { await chat.prepare() } }.buttonStyle(CompanionButtonStyle(compact: true)).disabled(chat.loading)
        if !chat.usesEngine {
            Button("Apple Intelligence settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension")!) }
                .buttonStyle(CompanionButtonStyle(compact: true))
        }
    }
    private func noticeCard(_ notice: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill").foregroundStyle(CompanionStyle.accentInk).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(LocalizedStringKey(notice)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                if let detail = chat.noticeDetail {
                    DisclosureGroup("Technical details") {
                        ScrollView { Text(detail).font(.caption).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                            .frame(maxHeight: 80)
                    }.id(notice + detail)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button { chat.notice = nil } label: { Image(systemName: "xmark") }
                .buttonStyle(.plain).padding(3).accessibilityLabel("Dismiss notice")
        }.font(.caption).foregroundStyle(CompanionStyle.muted).padding(10)
            .background(CompanionStyle.edge.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
    }
    @ViewBuilder private var picker: some View {
        if preview { ConversationMenuDots() } else { ConversationMenu(chat: chat, conversationID: conversation.id, en: en) }
    }
    private var composer: some View {
        // Like the reference chat apps: a rounded glass box, the text on top and the controls under it.
        VStack(alignment: .leading, spacing: 8) {
            if preview {
                Text(chat.drafts[conversation.id].flatMap { $0.isEmpty ? nil : $0 } ?? promptPlaceholder)
                    .font(.system(size: 14)).foregroundStyle(CompanionStyle.muted).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                AgentChatComposer(text: Binding(get: { chat.drafts[conversation.id] ?? "" }, set: { chat.drafts[conversation.id] = $0 }),
                    focusID: conversation.id, placeholder: promptPlaceholder,
                    paste: { items in for item in items { Task { await chat.attach(to: conversation.id) { try await item.load(SpatialAssistantCoordinator.activeInstance?.responseLanguage ?? "pt-BR") } } } }) { chat.send(to: conversation.id) }
                    .frame(minHeight: 30)
            }
            HStack(spacing: 10) {
                AttachButton(types: chat.usesEngine ? CompanionDocument.attachable : CompanionDocument.readable, en: en, add: { url in Task { await chat.attach(url, to: conversation.id) } },
                             seats: { chat.usesEngine ? [.team(conversation.persona)] : [] })
                if chat.usesEngine && !preview {
                    Spacer(minLength: 8)
                    EngineModelPicker(chat: chat, conversationID: conversation.id)
                } else {
                    Text(en ? chat.modelName : chat.modelName.replacingOccurrences(of: "On this Mac", with: "Neste Mac"))
                        .font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                    Spacer(minLength: 8)
                }
                if !preview {
                    let id = conversation.id
                    if !compact, chat.usesEngine { LiveCallButton(name: conversation.persona.title, en: en, isHere: { $0.isIn(conversation.id) }, press: { $0.press(conversation, chat) }) }
                    DictationButton(id: id, en: en, disabled: false, read: { chat.drafts[id] ?? "" }, write: { chat.drafts[id] = $0 }, fail: { chat.notice = $0 })
                }
                if working {
                    Button { chat.stop() } label: { Image(systemName: "stop.fill").font(.system(size: 11)) }
                        .buttonStyle(AgentChatSendStyle()).help(en ? "Stop reply" : "Interromper resposta").accessibilityLabel(en ? "Stop reply" : "Interromper resposta")
                }
                if !working || chat.canWait {
                    let sends = chat.canSend || chat.canWait
                    Button { chat.send(to: conversation.id) } label: { Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)) }
                        .buttonStyle(AgentChatSendStyle()).disabled(!sends).opacity(sends ? 1 : 0.4)
                        .help(chat.generatingID == nil ? (en ? "Send message  ↩" : "Enviar mensagem  ↩") : (en ? "It goes as soon as the current reply ends." : "Vai assim que a resposta de agora terminar."))
                        .accessibilityLabel(en ? "Send message to \(conversation.persona.title)" : "Enviar mensagem para \(conversation.persona.title)")
                }
            }
        }
        .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 10)
        .glassPanel(radius: 22, live: !compact)
        .frame(maxWidth: compact ? .infinity : WorkspaceMetrics.chatWidth).frame(maxWidth: .infinity)
            // While a reply is prepared, the specialist climbs onto the composer and works there.
            .perched(conversation.persona, animates: active && !reduceMotion, size: 40, enabled: working && !compact && !preview)
            .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.3), value: working)
    }
}

/// Each character's own moves in a conversation: a greeting when the chat opens, a
/// "thinking" loop while the reply is prepared, and a reaction when it is ready.
enum PersonaChatMotion {
    static func greeting(_ persona: LocalChatPersona) -> CompanionAnimation {
        switch persona { case .sig: .hello; case .rita: .wink; case .ada: .proud; case .gantt: .approval; case .elinor: .yawn; case .toni: .dance }
    }
    static func thinking(_ persona: LocalChatPersona) -> CompanionAnimation {
        switch persona { case .sig: .thinking; case .rita: .searching; case .ada: .working; case .gantt: .question; case .elinor: .voiceThinking; case .toni: .listening }
    }
    /// Só comemora resposta entregue. Falha tem gesto de falha, e parar a pedido não tem gesto.
    static func next(_ persona: LocalChatPersona, gesture: WorkGesture?, state: CodingAgentState) -> CompanionAnimation? {
        if let gesture { return gesture.animation(persona) }
        return switch state { case .completed: done(persona); case .failed: .failure; default: nil }
    }
    static func done(_ persona: LocalChatPersona) -> CompanionAnimation {
        switch persona { case .sig: .happy; case .rita: .love; case .ada: .completed; case .gantt: .proud; case .elinor: .understood; case .toni: .happy }
    }
    static func suggestions(_ persona: LocalChatPersona, en: Bool) -> [String] {
        switch persona {
        case .sig: en ? ["Plan my day", "Explain what's on screen", "Help me start a project"] : ["Organize meu dia", "Explique o que está na tela", "Me ajude a começar um projeto"]
        case .rita: en ? ["Start a 25 min focus", "When should I take a break?", "How was my focus today?"] : ["Comece um foco de 25 min", "Quando devo fazer uma pausa?", "Como foi meu foco hoje?"]
        case .ada: en ? ["Explain this code", "Review my last change", "Write a test for this"] : ["Explique este código", "Revise minha última mudança", "Escreva um teste para isto"]
        case .gantt: en ? ["What's on today?", "Add a meeting at 3 pm", "How did my day go?"] : ["O que tenho hoje?", "Crie um evento às 15h", "Como foi o meu dia?"]
        case .elinor: en ? ["How much did I spend on AI this month?", "Where is my money going?", "Help me plan this month's budget"] : ["Quanto gastei com IA este mês?", "Para onde está indo meu dinheiro?", "Me ajude a planejar o orçamento do mês"]
        case .toni: en ? ["Find a file", "Summarize this document", "Write a short email"] : ["Encontre um arquivo", "Resuma este documento", "Escreva um e-mail curto"]
        }
    }
}

struct PersonaChatAvatar: View {
    let persona: LocalChatPersona
    /// `nil`: não está respondendo.
    let gesture: WorkGesture?
    let state: CodingAgentState
    let active: Bool
    var size: CGFloat = 40
    @State private var motion: CompanionAnimation?
    @State private var replay = 0
    var body: some View {
        CompanionCharacter(size: size, avatar: persona.avatar, animates: active, animation: active ? motion : nil, replay: replay)
            .onAppear {
                // Quem aparece no meio do trabalho já aparece trabalhando.
                play(gesture.flatMap { PersonaChatMotion.next(persona, gesture: $0, state: state) } ?? PersonaChatMotion.greeting(persona))
            }
            .onChange(of: gesture) { _, now in if let next = PersonaChatMotion.next(persona, gesture: now, state: state) { play(next) } else { motion = nil } }
            .onChange(of: persona) { _, _ in play(PersonaChatMotion.greeting(persona)) }
            .accessibilityHidden(true)
    }
    private func play(_ next: CompanionAnimation) { motion = next; replay += 1 }
}
