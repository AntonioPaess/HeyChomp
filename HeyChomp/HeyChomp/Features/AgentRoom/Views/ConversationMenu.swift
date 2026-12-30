import SwiftUI

/// Os três pontos do chat: começar com alguém, voltar a uma conversa, apagar esta.
struct ConversationMenu: View {
    @ObservedObject var chat: LocalChatViewModel
    let conversationID: String
    let en: Bool
    @State private var open = false
    var body: some View {
        Button { open.toggle() } label: { ConversationMenuDots(open: open) }.buttonStyle(PressScale())
            .help(en ? "Conversations and options" : "Conversas e opções").accessibilityLabel(en ? "Conversations and options" : "Conversas e opções")
            .popover(isPresented: $open, arrowEdge: .bottom) {
                ConversationMenuPanel(conversations: chat.matchingConversations(), current: conversationID, en: en,
                    select: { chat.select($0); open = false },
                    create: { person in open = false; Task { _ = await chat.create(person) } },
                    delete: { open = false; Task { await chat.delete(conversationID) } })
            }
    }
}
struct ConversationMenuDots: View {
    var open = false
    var body: some View {
        Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).foregroundStyle(CompanionStyle.ink.opacity(0.85))
            .frame(width: 32, height: 32).background(CompanionStyle.edge.opacity(open ? 0.16 : 0.07), in: Circle())
            .overlay { Circle().strokeBorder(CompanionStyle.edge.opacity(0.12), lineWidth: 0.75) }.contentShape(Circle())
    }
}

struct ConversationMenuPanel: View {
    let conversations: [LocalChatConversation]
    let current: String
    let en: Bool
    let select: (String) -> Void
    let create: (LocalChatPersona) -> Void
    let delete: () -> Void
    @State private var confirms = false
    @State private var hovered: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(en ? "New conversation with" : "Nova conversa com")
            HStack(spacing: 0) {
                ForEach([LocalChatPersona.sig, .rita, .ada, .gantt, .elinor, .toni], id: \.rawValue) { person in
                    Button { create(person) } label: {
                        VStack(spacing: 5) {
                            AgentRingAvatar(persona: person, size: 36)
                            Text(verbatim: person.title).font(.system(size: 11)).foregroundStyle(hovered == person.rawValue ? CompanionStyle.ink : CompanionStyle.muted).lineLimit(1)
                        }.frame(maxWidth: .infinity).padding(.vertical, 7)
                            .background(CompanionStyle.edge.opacity(hovered == person.rawValue ? 0.10 : 0), in: SoftRect()).contentShape(SoftRect())
                    }.buttonStyle(PressScale()).onHover { hover(person.rawValue, $0) }
                        .accessibilityLabel(en ? "New conversation with \(person.title)" : "Nova conversa com \(person.title)")
                }
            }.padding(.horizontal, 8).padding(.bottom, 8)
            line
            heading(en ? "Conversations" : "Conversas")
            ScrollView {
                LazyVStack(spacing: 2) { ForEach(conversations) { row($0) } }.padding(.horizontal, 8)
            }.scrollBounceBehavior(.basedOnSize).frame(height: min(6, CGFloat(max(1, conversations.count))) * 42)
            line.padding(.top, 8)
            footer.padding(8)
        }.frame(width: 348).foregroundStyle(CompanionStyle.ink).background(CompanionStyle.surface)
    }
    private var line: some View { Rectangle().fill(CompanionStyle.separator).frame(height: 1) }
    private func heading(_ text: String) -> some View { Text(verbatim: text).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).padding(.horizontal, 18).padding(.top, 13).padding(.bottom, 6) }
    private func hover(_ id: String, _ inside: Bool) { if inside { hovered = id } else if hovered == id { hovered = nil } }

    private func row(_ chat: LocalChatConversation) -> some View {
        Button { select(chat.id) } label: {
            HStack(spacing: 10) {
                AgentRingAvatar(persona: chat.persona, size: 26)
                Text(verbatim: chat.shownTitle(en)).font(.system(size: 13)).lineLimit(1)
                Spacer(minLength: 8)
                if chat.id == current { Circle().fill(CompanionStyle.accent).frame(width: 6, height: 6).accessibilityHidden(true) }
                else { Text(verbatim: ProjectsPage.when(chat.updatedAt, en)).font(.system(size: 11)).monospacedDigit().foregroundStyle(CompanionStyle.muted) }
            }.padding(.horizontal, 10).frame(height: 40)
                .background(CompanionStyle.edge.opacity(hovered == chat.id ? 0.10 : 0), in: SoftRect()).contentShape(SoftRect())
        }.buttonStyle(PressScale()).onHover { hover(chat.id, $0) }.accessibilityAddTraits(chat.id == current ? .isSelected : [])
    }
    @ViewBuilder private var footer: some View {
        if confirms {
            HStack(spacing: 8) {
                Text(en ? "Delete for good?" : "Apagar de vez?").font(.system(size: 13)).padding(.leading, 10)
                Spacer(minLength: 8)
                Button(en ? "Cancel" : "Cancelar") { confirms = false }.buttonStyle(IslandActionStyle())
                Button(en ? "Delete" : "Apagar", action: delete).buttonStyle(IslandActionStyle(primary: true))
            }.frame(height: 36)
        } else {
            Button { confirms = true } label: {
                HStack(spacing: 10) { Image(systemName: "trash").font(.system(size: 12)).frame(width: 26); Text(en ? "Delete this conversation" : "Apagar esta conversa").font(.system(size: 13)); Spacer(minLength: 0) }
                    .foregroundStyle(Color(red: 0.95, green: 0.52, blue: 0.47)).padding(.horizontal, 10).frame(height: 36)
                    .background(CompanionStyle.edge.opacity(hovered == "delete" ? 0.10 : 0), in: SoftRect()).contentShape(SoftRect())
            }.buttonStyle(PressScale()).onHover { hover("delete", $0) }
        }
    }
}
extension LocalChatConversation {
    /// Conversas criadas sem fala têm um título de sistema em inglês.
    func shownTitle(_ en: Bool) -> String { title == "Chat with " + persona.title ? (en ? title : "Conversa com \(persona.title)") : title }
}
