import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct LocalChatPrompt: View {
    @ObservedObject var chat: LocalChatViewModel
    @ObservedObject private var permissions = EnginePermissionCenter.shared
    @ObservedObject private var dictation = DictationController.shared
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
                if let attachments = chat.attachments[conversation.id], !attachments.isEmpty {
                    Group {
                        if preview { attachmentChips(attachments).frame(maxWidth: .infinity, alignment: .leading).clipped() }
                        else { ScrollView(.horizontal) { attachmentChips(attachments) }.scrollIndicators(.hidden) }
                    }.frame(height: 30)
                }
                if !preview, chat.usesEngine { EngineScreenNotice(host: .shared) }
                if !preview, let request = permissions.pending.first {
                    EnginePermissionCard(request: request) { choice in
                        permissions.answer(request.idempotencyKey, allow: choice != .deny, always: choice == .always)
                    }.id(request.idempotencyKey)
                }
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
            guard !working, !urls.isEmpty else { return false }
            for url in urls.prefix(2) { Task { await chat.attach(url, to: conversation.id) } }
            return true
        }
        .onChange(of: notebookResult) { previous, current in
            notebookMessageID = active && previous.conversationID == current.conversationID ? current.messageID : nil
        }
        .onChange(of: active) { _, visible in if !visible { notebookMessageID = nil } }
        .onDisappear { notebookMessageID = nil }
        .animation(preview || reduceMotion ? nil : AdaRoomTheme.springAnimation, value: conversation.messages.count)
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            ZStack {
                if conversation.persona == .ada { AgentChatCompanion(
                    state: chat.states[conversation.id] ?? .ready,
                    active: active,
                    size: compact ? 26 : 40,
                    conversationID: conversation.id,
                    failureID: chat.failures[conversation.id],
                    submissionID: chat.submitted[conversation.id]
                )
                .allowsHitTesting(false)
                } else {
                    PersonaChatAvatar(persona: conversation.persona, working: working, active: active && !reduceMotion && !preview, size: compact ? 26 : 40)
                        .allowsHitTesting(false)
                }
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
                    .accessibilityValue(working ? (en ? "Preparing reply" : "Preparando resposta") : chat.readiness.available ? (en ? "Ready" : "Pronto") : (en ? "Model unavailable" : "Modelo indisponível"))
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
                            .frame(maxWidth: 760).frame(maxWidth: .infinity)
                    }
                    .onChange(of: conversation.messages) { _, _ in if followsReply { proxy.scrollTo("chat-bottom", anchor: .bottom) } }
                    .onChange(of: conversation.id) { _, _ in scrollToSelection(proxy) }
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
                    PersonaChatAvatar(persona: conversation.persona, working: working, active: active && !reduceMotion && !preview, size: 120)
                        .frame(height: 130)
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
                AgentChatBubble(message: CodingMessage(id: message.id, role: message.role == .user ? .user : .assistant, text: message.text + (message.attachedFiles.map { "\n\n📎 " + $0.joined(separator: " · ") } ?? "")),
                    isStreaming: working && message.id == conversation.messages.last?.id)
                if let author = message.answeredBy {
                    Text(en ? "Answered by \(author)" : "Respondido por \(author)")
                        .font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).padding(.leading, 10)
                }
                if chat.canSaveReply(message.id, in: conversation.id) {
                    if preview {
                        Label(en ? "Save" : "Salvar", systemImage: "bookmark")
                            .font(.caption).foregroundStyle(CompanionStyle.muted).padding(.leading, 10)
                    } else {
                    Menu {
                        Button(en ? "Save reply" : "Salvar resposta") { chat.saveReply(message.id, in: conversation.id) }
                        let blocks = CompanionArtifactLibrary.codeBlocks(in: message.text)
                        ForEach(blocks.indices, id: \.self) { index in
                            Button(en ? "Save code \(index + 1) · \(blocks[index].language)" : "Salvar código \(index + 1) · \(blocks[index].language)") {
                                chat.saveReply(message.id, in: conversation.id, codeBlock: index)
                            }
                        }
                    } label: { Label(en ? "Save" : "Salvar", systemImage: "bookmark") }
                    .menuStyle(.borderlessButton).fixedSize().font(.caption)
                    .foregroundStyle(CompanionStyle.muted).padding(.leading, 10)
                    .accessibilityLabel(en ? "Save reply to library" : "Salvar resposta na biblioteca")
                    }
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
                HStack {
                    if active { AgentTypingDots() }
                    Text(en ? "\(conversation.persona.title) is preparing your reply…" : "\(conversation.persona.title) está preparando sua resposta…")
                        .font(AdaRoomTheme.badgeFont(size: 11))
                    if let started = chat.generationStartedAt { Text(started, style: .relative).font(.caption2).foregroundStyle(.secondary) }
                    Spacer(minLength: 32)
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
        if compact { recoverySections }
        Color.clear.frame(height: 1).id("chat-bottom")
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
    private func attachmentChips(_ documents: [CompanionDocument]) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(documents.enumerated()), id: \.offset) { index, document in
                HStack(spacing: 6) {
                    Image(systemName: "doc.text").foregroundStyle(CompanionStyle.accentInk)
                    Text(document.name).lineLimit(1).truncationMode(.middle).frame(maxWidth: 180)
                    Button { chat.removeAttachment(at: index, from: conversation.id) } label: {
                        Image(systemName: "xmark.circle.fill")
                    }.buttonStyle(.plain).disabled(working)
                        .accessibilityLabel(en ? "Remove \(document.name)" : "Remover \(document.name)")
                }.font(.caption).padding(.horizontal, 9).padding(.vertical, 6)
                    .background(CompanionStyle.edge.opacity(0.06), in: SoftRect()).help(document.name)
            }
        }.fixedSize(horizontal: true, vertical: false)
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
    private var picker: some View {
        Group {
            if preview {
                pickerLabel
            } else {
                Menu {
                    ForEach(chat.conversations) { value in Button(value.title) { chat.select(value.id) } }
                    Divider()
                    Menu("New chat with…") {
                        ForEach(LocalChatPersona.allCases, id: \.rawValue) { persona in
                            Button(persona.title) { Task { _ = await chat.create(persona) } }
                        }
                    }
                    Button("Delete this conversation", role: .destructive) { Task { await chat.delete(conversation.id) } }
                } label: { pickerLabel }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            }
        }
    }
    private var pickerLabel: some View {
        Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).foregroundStyle(CompanionStyle.ink.opacity(0.85))
            .frame(width: 32, height: 32)
            .background(Color.white.opacity(0.07), in: Circle())
            .overlay { Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75) }
            .help(en ? "Conversations and options" : "Conversas e opções")
    }
    private var dictationButton: some View {
        let on = dictation.isActive(conversation.id), id = conversation.id
        let title = !on ? (en ? "Dictate" : "Ditar") : dictation.phase == .listening ? (en ? "Listening. Click to stop." : "Ouvindo. Clique para parar.") : (en ? "One moment…" : "Um momento…")
        return Button {
            dictation.toggle(id, language: SpatialAssistantCoordinator.activeInstance?.responseLanguage ?? "pt-BR",
                             read: { chat.drafts[id] ?? "" }, write: { chat.drafts[id] = $0 }, fail: { chat.notice = $0 })
        } label: {
            Image(systemName: on ? "waveform" : "mic").font(.system(size: 13, weight: .semibold))
                .symbolEffect(.variableColor.iterative, isActive: dictation.phase == .listening && on && !reduceMotion)
                .foregroundStyle(on ? CompanionStyle.accentOnFill : CompanionStyle.ink)
                .frame(width: 30, height: 30)
                .background(on ? CompanionStyle.accent : Color.white.opacity(0.07), in: Circle())
        }
        .buttonStyle(PressScale()).disabled(working || dictation.phase == .finishing).help(title).accessibilityLabel(title)
        .onDisappear { if dictation.isActive(id) { dictation.cancel() } }
        .onChange(of: working) { _, now in if now, dictation.isActive(id) { dictation.cancel() } }
        .onChange(of: id) { old, _ in if dictation.isActive(old) { dictation.cancel() } }
    }
    private var composer: some View {
        // Like the reference chat apps: a rounded glass box, the text on top and the controls under it.
        VStack(alignment: .leading, spacing: 8) {
            if preview {
                Text(chat.drafts[conversation.id].flatMap { $0.isEmpty ? nil : $0 } ?? promptPlaceholder)
                    .font(.system(size: 14)).foregroundStyle(CompanionStyle.muted).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                AgentChatComposer(text: Binding(get: { chat.drafts[conversation.id] ?? "" }, set: { chat.drafts[conversation.id] = $0 }),
                    focusID: conversation.id, placeholder: promptPlaceholder) { chat.send(to: conversation.id) }
                    .frame(minHeight: 30)
            }
            HStack(spacing: 10) {
                Button {
                    let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
                    panel.allowedContentTypes = [.pdf, .plainText, .sourceCode, .json, .commaSeparatedText]
                    if panel.runModal() == .OK, let url = panel.url { Task { await chat.attach(url, to: conversation.id) } }
                } label: {
                    Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).frame(width: 30, height: 30)
                        .background(Color.white.opacity(0.07), in: Circle())
                }.buttonStyle(PressScale()).disabled(working).help(en ? "Attach document" : "Anexar documento")
                if chat.usesEngine && !preview {
                    Spacer(minLength: 8)
                    EngineModelPicker(chat: chat, conversationID: conversation.id)
                } else {
                    Text(en ? chat.modelName : chat.modelName.replacingOccurrences(of: "On this Mac", with: "Neste Mac"))
                        .font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                    Spacer(minLength: 8)
                }
                if !preview { dictationButton }
                if working {
                    Button { chat.stop() } label: { Image(systemName: "stop.fill").font(.system(size: 11)) }
                        .buttonStyle(AgentChatSendStyle()).help(en ? "Stop reply" : "Interromper resposta").accessibilityLabel(en ? "Stop reply" : "Interromper resposta")
                } else {
                    Button { chat.send(to: conversation.id) } label: { Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)) }
                        .buttonStyle(AgentChatSendStyle()).disabled(!chat.canSend).opacity(chat.canSend ? 1 : 0.4)
                        .help(chat.generatingID == nil ? (en ? "Send message  ↩" : "Enviar mensagem  ↩") : (en ? "Another conversation is replying. Wait or stop that reply." : "Outra conversa está respondendo. Aguarde ou interrompa a resposta."))
                        .accessibilityLabel(en ? "Send message to \(conversation.persona.title)" : "Enviar mensagem para \(conversation.persona.title)")
                }
            }
        }
        .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 10)
        .glassPanel(radius: 22, live: !compact)
        .frame(maxWidth: compact ? .infinity : 760).frame(maxWidth: .infinity)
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
    let working: Bool
    let active: Bool
    var size: CGFloat = 40
    @State private var motion: CompanionAnimation?
    @State private var replay = 0
    var body: some View {
        CompanionCharacter(size: size, avatar: persona.avatar, animates: active, animation: active ? motion : nil, replay: replay)
            .onAppear { play(PersonaChatMotion.greeting(persona)) }
            .onChange(of: working) { _, now in play(now ? PersonaChatMotion.thinking(persona) : PersonaChatMotion.done(persona)) }
            .onChange(of: persona) { _, _ in play(PersonaChatMotion.greeting(persona)) }
            .accessibilityHidden(true)
    }
    private func play(_ next: CompanionAnimation) { motion = next; replay += 1 }
}
