import SwiftUI

// Chomp owns these conversations. Coucou's MIT chat layout and interaction are
// reused through AgentChatBackground, AgentChatBubble and AgentChatComposer;
// generation uses Apple's on-device model or Private Cloud Compute with thinking.
struct AgentRoomView: View {
    @ObservedObject var model: AgentRoomViewModel
    var compact = false
    var observesActivity = true

    var body: some View {
        LocalAgentRoomView(room: model, chat: model.localChat, compact: compact, active: observesActivity)
    }
}

private struct LocalAgentRoomView: View {
    @ObservedObject var room: AgentRoomViewModel
    @ObservedObject var chat: LocalChatViewModel
    var compact: Bool
    var active: Bool
    @Environment(\.islandPreview) private var preview
    @State private var settings = false
    @Environment(\.pageFit) private var fit
    @Environment(\.locale) private var locale
    private var en: Bool { locale.language.languageCode?.identifier == "en" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                PageChoices(values: [true, false], selection: Binding(get: { room.page == .room }, set: { list in
                    if list { room.page = .room } else { Task { if chat.selected == nil { _ = await chat.create() }; room.page = .chat } }
                }), columns: 2, height: 30) { $0 ? (en ? "Conversations" : "Conversas") : (en ? "Chat" : "Conversa") }.frame(maxWidth: 230)

                Spacer(minLength: 0)

                HStack(spacing: 5) {
                    Image(systemName: "apple.intelligence")
                        .foregroundStyle(CompanionStyle.muted)
                    if !fit.slim { Text(en ? chat.configuration.mode.shortTitle : (chat.configuration.mode == .privateCloudThinking ? "Apple Cloud" : "Neste Mac"))
                        .font(AdaRoomTheme.badgeFont(size: 10.5))
                        .foregroundStyle(CompanionStyle.ink.opacity(0.85)) }
                }
                .padding(.horizontal, fit.slim ? 2 : 9)
                .padding(.vertical, 4)
                .help(Text(LocalizedStringKey(chat.configuration.mode.explanation)))

                Button { settings = true } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(CompanionStyle.ink.opacity(0.85))
                        .frame(width: 24, height: 24)
                        .background(CompanionStyle.edge.opacity(0.07), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(en ? "Conversation settings · model and GitHub" : "Configurações das conversas · modelo e GitHub")
                .accessibilityLabel(en ? "Conversation settings" : "Configurações das conversas")
            }.frame(height: 30)
            if room.page == .room {
                LocalChatRooms(chat: chat, compact: compact) { id in chat.select(id); room.page = .chat }
                    .frame(height: compact ? nil : 370)
            } else if let selected = chat.selected {
                LocalChatPrompt(chat: chat, conversation: selected, compact: compact, active: active)
            } else {
                VStack(spacing: 12) {
                    CompanionCharacter(size: 56, avatar: .sig, animates: false)
                    Text(en ? "A small next step, together." : "Um próximo passo, juntos.")
                        .font(AdaRoomTheme.titleFont(size: 15))
                    Button(en ? "New chat" : "Nova conversa") { Task { _ = await chat.create(); room.page = .chat } }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(CompanionStyle.ink)
        .frame(maxWidth: .infinity, maxHeight: compact ? .infinity : nil, alignment: .topLeading)
        .tint(CompanionStyle.accentInk)
        .buttonStyle(CompanionButtonStyle(compact: true))
        .focusEffectDisabled()
        .task { if !preview { await chat.prepare() } }
        .sheet(isPresented: $settings) { AdaChatSettingsView(chat: chat) }
    }
}

private struct LocalChatRooms: View {
    @ObservedObject var chat: LocalChatViewModel
    var compact: Bool
    var open: (String) -> Void
    @Environment(\.locale) private var locale
    @Environment(\.islandPreview) private var preview
    private var en: Bool { locale.language.languageCode?.identifier == "en" }
    @State private var page = 0
    @Environment(\.pageFit) private var fit
    private let pageSize = 5
    private var pages: Int { max(1, (chat.conversations.count + pageSize - 1) / pageSize) }
    private var visible: [LocalChatConversation] { Array(chat.conversations.dropFirst(page * pageSize).prefix(pageSize)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if !fit.column { Text("Choose a conversation, or start a new one.")
                    .font(AdaRoomTheme.bodyFont(size: 11.5))
                    .foregroundStyle(CompanionStyle.muted) }
                if preview {
                    Label(en ? "Talk to…" : "Conversar com…", systemImage: "chevron.down")
                        .font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.accentInk)
                } else {
                    Menu("Talk to…") {
                        ForEach(LocalChatPersona.allCases, id: \.rawValue) { persona in
                            Button(persona.title + " · " + persona.avatar.subtitle) {
                                Task { if let id = await chat.create(persona) { open(id) } }
                            }
                        }
                    }.menuStyle(.borderlessButton).fixedSize()
                }
                Spacer(minLength: 0)
                if pages > 1 {
                    Button { page = max(0, page - 1) } label: { Image(systemName: "chevron.left") }.disabled(page == 0)
                    Text("\(page + 1) / \(pages)").font(AdaRoomTheme.badgeFont(size: 10))
                    Button { page = min(pages - 1, page + 1) } label: { Image(systemName: "chevron.right") }.disabled(page + 1 >= pages)
                }
            }.frame(height: 22)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: fit.slim ? 2 : 3), spacing: 10) {
                ForEach(visible) { conversation in
                    Button { open(conversation.id) } label: { card(conversation) }.buttonStyle(.plain)
                        .contextMenu {
                            Button("Delete conversation", role: .destructive) { Task { await chat.delete(conversation.id) } }
                        }
                }
                Button {
                    Task { if let id = await chat.create() { open(id) } }
                } label: {
                    VStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(CompanionStyle.edge.opacity(0.06))
                                .frame(width: 38, height: 38)
                            Image(systemName: "plus")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(CompanionStyle.accentInk)
                        }
                        Text(en ? "New chat" : "Nova conversa")
                            .font(AdaRoomTheme.badgeFont(size: 11.5))
                            .foregroundStyle(CompanionStyle.ink.opacity(0.85))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: compact ? 120 : 150)
                    .modifier(WorkspaceSurface(radius: 16))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                CompanionStyle.edge.opacity(0.15),
                                style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                            )
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }.buttonStyle(.plain).disabled(chat.loading).accessibilityLabel(en ? "Create a new conversation with Chomp" : "Criar uma nova conversa com o Chomp")
            }
            if let notice = chat.notice {
                Text(notice)
                    .font(AdaRoomTheme.badgeFont(size: 11))
                    .foregroundStyle(CompanionStyle.muted)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
            if chat.conversations.isEmpty && chat.loading {
                SkeletonLines(lines: 3, height: 10)
            } else if chat.conversations.isEmpty {
                Text(chat.loading ? (en ? "Reading saved conversations…" : "Lendo suas conversas…") : (en ? "Start with Chomp. Your specialists are a conversation away." : "Comece com o Chomp. Seus especialistas estão a uma conversa de distância."))
                    .font(AdaRoomTheme.bodyFont(size: 11.5))
                    .foregroundStyle(CompanionStyle.muted)
            }
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onChange(of: chat.conversations.count) { _, _ in page = min(page, pages - 1) }
    }
    private func card(_ conversation: LocalChatConversation) -> some View {
        let isSelected = chat.selectedID == conversation.id
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Spacer()
                CompanionCharacter(size: compact ? 38 : 48, avatar: conversation.persona.avatar, animates: false)
                Spacer()
            }.frame(height: compact ? 50 : 66)
            Text(verbatim: conversation.shownTitle(en))
                .font(AdaRoomTheme.titleFont(size: 11.5))
                .foregroundStyle(CompanionStyle.ink)
                .lineLimit(1)
            Text(chat.generatingID == conversation.id ? (en ? "Replying…" : "Respondendo…") : conversation.messages.last?.text ?? (en ? "Start a conversation with \(conversation.persona.title)." : "Comece uma conversa com \(conversation.persona.title)."))
                .font(AdaRoomTheme.bodyFont(size: 10.5))
                .foregroundStyle(CompanionStyle.muted)
                .lineLimit(2)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: compact ? 120 : 150)
        .modifier(WorkspaceSurface(selected: isSelected, radius: 16))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Sem conversa aberta: a equipe inteira, de pé, para escolher com quem falar.
struct WhoToTalkTo: View {
    let en: Bool
    let start: (LocalChatPersona) -> Void
    /// Escreveu direto: o Chomp recebe e chama quem for preciso.
    var ask: (String) -> Void = { _ in }
    @State private var text = ""
    @EnvironmentObject private var preferences: CompanionPreferences
    @State private var hovered: LocalChatPersona?
    private var ready: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private func send() { guard ready else { return }; ask(text); text = "" }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(en ? "Who do you want to talk to?" : "Com quem você quer falar?").font(.system(size: 28, weight: .thin))
                Text(en ? "Not sure? Chomp calls the right person." : "Na dúvida, o Chomp chama a pessoa certa.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
            }
            Grid(horizontalSpacing: 12, verticalSpacing: 12) { ForEach([[LocalChatPersona.sig, .rita, .ada], [.gantt, .elinor, .toni]], id: \.self) { line in GridRow {
                ForEach(line, id: \.self) { person in
                    Button { start(person) } label: {
                        VStack(spacing: 10) {
                            IslandActor(persona: person, animation: hovered == person ? .hello : .idle, size: 124, animates: preferences.characterMotion && !preferences.usesReducedMotion)
                            VStack(spacing: 2) {
                                Text(verbatim: person.title).font(.system(size: 16, weight: .regular))
                                Text(verbatim: CompanionTeamCopy.short(person, en: en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(2).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            }.padding(.horizontal, 8)
                        }
                        .frame(maxWidth: .infinity, minHeight: 190, maxHeight: 340).background(CompanionStyle.edge.opacity(hovered == person ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 24, style: .continuous)).dashCard()
                        .contentShape(Rectangle())
                    }.buttonStyle(PressScale()).focusEffectDisabled().onHover { hovered = $0 ? person : hovered == person ? nil : hovered }
                    .accessibilityLabel(en ? "Talk to \(person.title)" : "Falar com \(person.title)")
                }
            } } }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                AgentChatComposer(text: $text, placeholder: en ? "Message Chomp…" : "Mensagem para o Chomp…", submit: send).padding(.vertical, 12)
                Button(action: send) { Image(systemName: "arrow.up").font(.system(size: 13, weight: .medium)).foregroundStyle(ready ? CompanionStyle.accentOnFill : CompanionStyle.muted).frame(width: 32, height: 32).background(ready ? CompanionStyle.accent : CompanionStyle.edge.opacity(0.08), in: SoftRect()).contentShape(SoftRect()) }
                    .buttonStyle(PressScale()).disabled(!ready).accessibilityLabel(en ? "Send" : "Enviar")
            }.padding(.leading, 16).padding(.trailing, 10).frame(minHeight: 52).dashCard(radius: 18)
        }.frame(maxWidth: 860).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Conversas on the workspace page, in the iPhone app's language: a list of cards with
/// the teammates' faces on the left and the open conversation on the right, so the
/// page is used edge to edge instead of a small chat in a large empty area.
struct WorkspaceConversations: View {
    @ObservedObject var room: AgentRoomViewModel
    @ObservedObject var chat: LocalChatViewModel
    var openProject: (String) -> Void = { _ in }
    @ObservedObject private var projects = ProjectsViewModel.shared
    @EnvironmentObject private var preferences: CompanionPreferences
    @State private var onlyGroups = false
    @State private var query = ""
    @State private var hovered: String?
    /// Conversas marcadas; `nil` fora do modo de seleção.
    @State private var picked: Set<String>?
    @State private var archived = false
    @State private var choosing = false
    @State private var doomed: Set<String> = []
    @State private var settings = false
    @Environment(\.locale) private var locale
    @Environment(\.islandPreview) private var preview
    private var en: Bool { locale.language.languageCode?.identifier == "en" }
    private var items: [LocalChatConversation] {
        chat.matchingConversations(query, archived: archived).sorted {
            ($0.pinned == true ? 1 : 0, $0.updatedAt) > ($1.pinned == true ? 1 : 0, $1.updatedAt)
        }
    }

    var body: some View {
        // Like the reference chat apps: a roster of conversations on the left and the chat
        // filling the rest of the window. No page title, nothing scrolls but the lists.
        HStack(alignment: .top, spacing: 14) {
            list.frame(width: 300)
            conversation
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task { if !preview { await chat.prepare() } }
        .onChange(of: chat.selectedID) { projects.openGroup = nil }
        .sheet(isPresented: $settings) { AdaChatSettingsView(chat: chat) }
        .confirmationDialog(doomed.count == 1 ? (en ? "Delete this conversation?" : "Apagar esta conversa?")
                                : (en ? "Delete \(doomed.count) conversations?" : "Apagar \(doomed.count) conversas?"),
                            isPresented: Binding(get: { !doomed.isEmpty }, set: { if !$0 { doomed = [] } })) {
            Button(en ? "Delete" : "Apagar", role: .destructive) {
                let ids = doomed
                doomed = []; picked = nil
                Task { await chat.delete(ids) }
            }
            Button(en ? "Cancel" : "Cancelar", role: .cancel) { doomed = [] }
        } message: { Text(en ? "This cannot be undone. Results saved to the library stay." : "Não dá para desfazer. O que foi salvo na biblioteca continua lá.") }
    }

    private var selectionBar: some View {
        let marked = picked ?? [], shown = Set(items.map(\.id)), all = !shown.isEmpty && shown.isSubset(of: marked)
        return HStack(spacing: 12) {
            Button(all ? (en ? "Clear" : "Limpar") : (en ? "Select all" : "Selecionar tudo")) { picked = all ? marked.subtracting(shown) : marked.union(shown) }
                .disabled(shown.isEmpty)
            Spacer(minLength: 0)
            Button(archived ? (en ? "Unarchive" : "Desarquivar") : (en ? "Archive" : "Arquivar")) {
                picked = nil
                Task { for id in marked { await chat.setArchived(id, !archived) } }
            }.disabled(marked.isEmpty)
            Button(marked.isEmpty ? (en ? "Delete" : "Apagar") : (en ? "Delete \(marked.count)" : "Apagar \(marked.count)")) { doomed = marked }
                .foregroundStyle(marked.isEmpty ? CompanionStyle.muted : Color.red).disabled(marked.isEmpty)
        }
        .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).frame(height: 24)
    }

    /// A prévia mostra palavras, sem as marcas de negrito e de título.
    nonisolated static func preview(_ text: String) -> String {
        let line = text.split(separator: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map(String.init) ?? ""
        return ReplyTable.plain(line.replacing(/^\s*(?:#{1,6}|[-*+>])\s+/, with: ""))
    }
    private func groupRow(_ group: String) -> some View {
        let on = projects.openGroup == group, members = projects.members(of: group), last = projects.messages(group).last
        return Button { projects.openGroup = group } label: {
            HStack(spacing: 10) {
                ZStack {
                    ForEach(Array(members.prefix(2).enumerated()), id: \.element.id) { index, member in
                        Group {
                            if case .team(let person) = member.author { AgentRingAvatar(persona: person, size: 25) } else { BotRingAvatar(look: member.look ?? BotLook(), size: 25) }
                        }.offset(x: members.count == 1 ? 0 : index == 0 ? -5 : 5, y: members.count == 1 ? 0 : index == 0 ? -4 : 5)
                    }
                    if members.isEmpty { Image(systemName: "briefcase").font(.system(size: 14)).foregroundStyle(CompanionStyle.muted) }
                }.frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: GroupConversation.title(group, model: projects, en: en)).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(verbatim: last.map { Self.preview($0.text) } ?? (group == ProjectBook.board ? (en ? "Group · the whole team" : "Grupo · a equipe toda") : (en ? "Group · " : "Grupo · ") + ProjectsPage.count(members.count, en).lowercased())).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                if projects.calls.contains(where: { $0.group == group }) { Circle().fill(CompanionStyle.accent).frame(width: 8, height: 8).accessibilityLabel(en ? "Waiting for you" : "Esperando você") }
            }.padding(.horizontal, 10).frame(height: 54).background(CompanionStyle.edge.opacity(on ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
        }.buttonStyle(PressScale()).focusEffectDisabled().accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(archived ? (en ? "Archived" : "Arquivadas") : (en ? "Conversations" : "Conversas")).font(.system(size: 20, weight: .light))
                Spacer()
                if picked != nil || !items.isEmpty {
                    Button(picked == nil ? (en ? "Select" : "Selecionar") : (en ? "Done" : "Concluir")) { picked = picked == nil ? [] : nil }
                        .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(CompanionStyle.ink)
                        .help(en ? "Select several conversations" : "Selecionar várias conversas")
                }
                Menu {
                    Button(en ? "Model and GitHub…" : "Modelo e GitHub…") { settings = true }
                } label: { Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).foregroundStyle(CompanionStyle.muted).frame(width: 28, height: 32).contentShape(Rectangle()) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help(en ? "More" : "Mais")
                Button { choosing = true } label: {
                    Image(systemName: "square.and.pencil").font(.system(size: 13, weight: .semibold)).foregroundStyle(CompanionStyle.ink)
                        .frame(width: 32, height: 32).background(CompanionStyle.edge.opacity(0.08), in: Circle())
                        .overlay { Circle().strokeBorder(CompanionStyle.edge.opacity(0.12), lineWidth: 0.75) }
                }
                .buttonStyle(PressScale()).help(en ? "New conversation" : "Nova conversa")
                .popover(isPresented: $choosing, arrowEdge: .bottom) {
                    NewTalkPicker(en: en) { person in
                        choosing = false; archived = false
                        Task { _ = await chat.create(person); projects.openGroup = nil; room.page = .chat }
                    } group: { choosing = false; archived = false; projects.openGroup = $0; room.page = .chat }
                }
            }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                TextField(en ? "Search" : "Buscar", text: $query).textFieldStyle(.plain).font(.system(size: 13))
            }
            .padding(.horizontal, 12).frame(height: 32)
            .background(CompanionStyle.edge.opacity(0.06), in: SoftRect())
            if picked != nil { selectionBar }
            else if !archived { PageChoices(values: [false, true], selection: $onlyGroups, columns: 2, height: 28) { $0 ? (en ? "Groups" : "Grupos") : (en ? "All" : "Todas") } }
            ScrollView {
                LazyVStack(spacing: 2) {
                    if picked == nil, !archived, query.isEmpty { ForEach([ProjectBook.board] + projects.book.projects.map(\.id) + (onlyGroups ? [] : projects.privateTalks), id: \.self) { groupRow($0) } }
                    if !onlyGroups || archived || picked != nil { ForEach(Array(items.enumerated()), id: \.element.id) { index, item in row(item).cascade(min(index, 8)) } }
                    if items.isEmpty && (!onlyGroups || archived) {
                        Text(archived && query.isEmpty ? (en ? "Nothing archived." : "Nada arquivado.") : query.isEmpty
                             ? (en ? "No conversations yet. Start one with the pencil above." : "Nenhuma conversa ainda. Comece uma no lápis acima.")
                             : (en ? "Nothing matches that search." : "Nada combina com essa busca."))
                            .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).padding(.top, 12)
                    }
                }
            }.scrollIndicators(.hidden)
            // Quem arquivou precisa achar de novo, para ler ou apagar.
            let kept = chat.conversations.count { $0.archived == true }
            if archived || kept > 0 {
                Button { archived.toggle(); picked = nil } label: {
                    HStack(spacing: 8) {
                        Image(systemName: archived ? "chevron.left" : "archivebox").font(.system(size: 12))
                        Text(archived ? (en ? "Back to conversations" : "Voltar às conversas") : (en ? "Archived" : "Arquivadas")).font(.system(size: 13))
                        Spacer(minLength: 0)
                        if !archived { Text(verbatim: "\(kept)").font(.system(size: 12).monospacedDigit()) }
                    }.foregroundStyle(CompanionStyle.muted).padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle())
                }.buttonStyle(PressScale()).focusEffectDisabled()
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .glassPanel(radius: 24, live: true)
    }

    private func row(_ item: LocalChatConversation) -> some View {
        let isOn = projects.openGroup == nil && chat.selected?.id == item.id
        let working = chat.generatingID == item.id
        let marked = picked?.contains(item.id) == true
        return Button {
            if picked == nil { projects.openGroup = nil; chat.select(item.id); room.page = .chat }
            else if marked { picked?.remove(item.id) } else { picked?.insert(item.id) }
        } label: {
            HStack(alignment: .center, spacing: 10) {
                if picked != nil {
                    Image(systemName: marked ? "checkmark.circle.fill" : "circle").font(.system(size: 16))
                        .foregroundStyle(marked ? CompanionStyle.accent : CompanionStyle.muted)
                }
                AgentRingAvatar(persona: item.persona, size: 34, working: working ? true : nil)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.persona.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        if item.pinned == true { Image(systemName: "pin.fill").font(.system(size: 8)).foregroundStyle(CompanionStyle.muted) }
                        Spacer(minLength: 4)
                        Text(item.updatedAt.formatted(.dateTime.hour().minute().locale(locale)))
                            .font(.system(size: 10).monospacedDigit()).foregroundStyle(CompanionStyle.muted)
                    }
                    Text(working ? (en ? "Working…" : "Trabalhando…") : item.shownTitle(en))
                        .font(.system(size: 12)).foregroundStyle(working ? CompanionStyle.accent : CompanionStyle.muted).lineLimit(1)
                }
            }
            .padding(.horizontal, 10).frame(height: 54)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isOn ? CompanionStyle.edge.opacity(0.12) : hovered == item.id ? CompanionStyle.edge.opacity(0.05) : .clear,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale()).focusEffectDisabled()
        .padding(.trailing, archived && picked == nil ? 34 : 0)
        .overlay(alignment: .trailing) {
            if archived, picked == nil {
                Button { doomed = [item.id] } label: { Image(systemName: "trash").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).frame(width: 32, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(PressScale()).focusEffectDisabled().help(en ? "Delete" : "Apagar").accessibilityLabel(en ? "Delete" : "Apagar")
            }
        }
        .onHover { hovered = $0 ? item.id : nil }
        .accessibilityAddTraits(marked ? .isSelected : [])
        .contextMenu {
            Button(item.pinned == true ? (en ? "Unpin" : "Desafixar") : (en ? "Pin" : "Fixar")) { Task { await chat.setPinned(item.id, item.pinned != true) } }
            Button(archived ? (en ? "Unarchive" : "Desarquivar") : (en ? "Archive" : "Arquivar")) { Task { await chat.setArchived(item.id, !archived) } }.disabled(working)
            Button(en ? "Select" : "Selecionar") { picked = (picked ?? []).union([item.id]) }
            Divider()
            Button(en ? "Delete…" : "Apagar…", role: .destructive) { doomed = [item.id] }
        }
    }

    /// Chomp always takes the request; a specialist who joined sits in front of him.
    private func faces(_ persona: LocalChatPersona) -> some View {
        ZStack(alignment: .bottomTrailing) {
            AgentRingAvatar(persona: .sig, size: persona == .sig ? 34 : 26)
                .offset(x: persona == .sig ? 0 : -8, y: persona == .sig ? 0 : -6)
            if persona != .sig { AgentRingAvatar(persona: persona, size: 26) }
        }.frame(width: 36, height: 34)
    }

    @ViewBuilder private var conversation: some View {
        Group {
            if let group = projects.openGroup {
                GroupConversation(group: group, en: en, animates: preferences.characterMotion && !preferences.usesReducedMotion, openProject: { openProject(group) }).id(group)
            } else if let selected = chat.selected {
                LocalChatPrompt(chat: chat, conversation: selected, compact: false, active: true)
            } else {
                WhoToTalkTo(en: en, start: { person in Task { _ = await chat.create(person); room.page = .chat } }, ask: { text in
                    Task { if let id = await chat.create(.sig) { chat.drafts[id] = text; chat.send(to: id); room.page = .chat } }
                })
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, 4)
    }
}
