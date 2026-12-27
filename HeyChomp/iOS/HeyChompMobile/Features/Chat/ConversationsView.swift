import SwiftUI

struct ConversationsView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var isSearching = false
    @State private var query = ""
    @State private var showsAll = false
    @FocusState private var searchFocused: Bool
    /// Conversas começadas no Mac que aparecem antes de "Ver mais".
    private static let few = 5
    private var others: [Conversation] {
        app.archive.conversations.filter { if case .chat = $0.kind { true } else { false } }.sorted { ($0.messages.last?.date ?? .distantPast) > ($1.messages.last?.date ?? .distantPast) }
    }

    /// Todos da equipe aparecem sempre; quem conversou por último vem primeiro.
    private var kinds: [Conversation.Kind] {
        var all: [Conversation.Kind] = [.team] + Agent.allCases.map { .agent($0) }
        all += app.archive.projects.filter { !$0.bots.isEmpty }.map { .project($0.id) } + app.archive.projects.flatMap(\.bots).map { .bot($0.id) }
        all += others.prefix(showsAll || isSearching ? .max : Self.few).map(\.kind)
        let term = query.trimmingCharacters(in: .whitespaces)
        if !term.isEmpty {
            all = all.filter { kind in app.title(of: kind).localizedStandardContains(term) || app.conversation(kind).messages.contains { $0.text.localizedStandardContains(term) } }
        }
        let dates = Dictionary(uniqueKeysWithValues: all.map { ($0, app.conversation($0).messages.last?.date ?? .distantPast) })
        return all.enumerated().sorted { (dates[$1.element]!, $0.offset) < (dates[$0.element]!, $1.offset) }.map(\.element)
    }

    var body: some View {
        ScreenScroll(spacing: 4) {
            HStack {
                Text(tr("Conversas", "Chats")).font(Typography.title).accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    withAnimation(Motion.feedback) { isSearching.toggle() }
                    query = ""; searchFocused = isSearching
                } label: { Image(systemName: isSearching ? "xmark" : "magnifyingglass").frame(width: 40, height: 40).background(Circle().fill(Palette.card)) }
                    .buttonStyle(.hapticPlain).accessibilityLabel(isSearching ? tr("Fechar busca", "Close search") : tr("Buscar", "Search"))
            }
            if isSearching {
                TextField(tr("Buscar nas conversas", "Search chats"), text: $query).focused($searchFocused).submitLabel(.search)
                    .padding(13).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.glass)).padding(.vertical, 6)
            }
            ForEach(kinds) { kind in
                Button { router.push(.chat(kind)) } label: { row(kind) }.buttonStyle(.hapticPlain)
            }
            if !isSearching, others.count > Self.few {
                Button(showsAll ? tr("Ver menos", "Show less") : tr("Ver mais \(others.count - Self.few)", "Show \(others.count - Self.few) more")) { withAnimation(Motion.feedback) { showsAll.toggle() } }
                    .font(.subheadline).foregroundStyle(Palette.accent).frame(maxWidth: .infinity, minHeight: 44).buttonStyle(.hapticPlain)
            }
            if kinds.isEmpty { Text(tr("Nada com “\(query)”.", "Nothing with “\(query)”.")).foregroundStyle(Palette.muted).padding(.top, 30).frame(maxWidth: .infinity) }
        }
    }

    private func row(_ kind: Conversation.Kind) -> some View {
        let last = app.conversation(kind).messages.last
        return HStack(spacing: 14) {
            SpeakerFace(kind: kind, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(app.title(of: kind)).font(.body.weight(.semibold)).lineLimit(1)
                    Spacer()
                    if app.macWork[kind]?.permits.isEmpty == false { Text(tr("precisa de você", "needs you")).font(.footnote).foregroundStyle(Palette.warning) }
                    else if app.thinking == kind || app.macWork[kind] != nil { Text(tr("respondendo", "answering")).font(.footnote).foregroundStyle(Palette.accent) }
                    else if let last { Text(Self.stamp(last.date)).font(.footnote).foregroundStyle(Palette.muted) }
                }
                Text(preview(kind, last)).font(.subheadline).foregroundStyle(Palette.muted).lineLimit(1)
            }
        }
        .padding(.vertical, 9).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func preview(_ kind: Conversation.Kind, _ last: ChatMessage?) -> String {
        guard let last else {
            switch kind {
            case .team: return tr("Pergunte a todos de uma vez", "Ask everyone at once")
            case .agent(let agent), .chat(let agent, _): return agent.role.capitalizedFirst
            case .bot(let id): return app.bot(id)?.job ?? ""
            case .project: return tr("Grupo do projeto", "Project group")
            }
        }
        return last.speaker == .person ? tr("Você: \(last.text)", "You: \(last.text)") : last.text
    }

    static func stamp(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return Clock.time(date) }
        if Calendar.current.isDateInYesterday(date) { return tr("ontem", "yesterday") }
        return date.formatted(.dateTime.day().month(.twoDigits).locale(AppLanguage.locale))
    }
}
