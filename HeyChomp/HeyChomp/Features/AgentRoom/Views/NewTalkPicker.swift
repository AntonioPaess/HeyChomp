import SwiftUI

/// Com quem começar uma conversa: alguém da equipe, o grupo de um projeto ou um bot dele em particular.
struct NewTalkPicker: View {
    @ObservedObject var projects = ProjectsViewModel.shared
    let en: Bool
    let person: (LocalChatPersona) -> Void
    /// O grupo de um projeto, a Diretoria ou "bot/<id>".
    let group: (String) -> Void
    @State private var query = ""
    @State private var hovered: String?
    @FocusState private var searching: Bool

    static let team: [LocalChatPersona] = [.sig, .rita, .ada, .gantt, .elinor, .toni]
    static func matches(_ query: String, _ texts: [String]) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || texts.contains { $0.localizedStandardContains(term) }
    }
    private var people: [LocalChatPersona] { Self.team.filter { Self.matches(query, [$0.title, CompanionTeamCopy.short($0, en: en)]) } }
    /// Quem procura o nome do projeto vê todos os bots dele.
    private var found: [(project: Project, bots: [ProjectBot])] {
        projects.book.projects.compactMap { project in
            let bots = Self.matches(query, [project.name]) ? project.bots : project.bots.filter { Self.matches(query, [$0.name, $0.title(en)]) }
            return bots.isEmpty ? nil : (project, bots)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PageTitle(en ? "Who do you want to talk to?" : "Com quem você quer falar?")
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                TextField(en ? "Name, role or project" : "Nome, função ou projeto", text: $query).textFieldStyle(.plain).font(.system(size: 13)).focused($searching)
                    .onSubmit { if let first = people.first { person(first) } else if let bot = found.first?.bots.first { group(ProjectsViewModel.privately(bot.id)) } }
            }.padding(.horizontal, 12).frame(height: 32).background(CompanionStyle.edge.opacity(0.06), in: SoftRect())
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !people.isEmpty {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .top), count: 3), spacing: 6) {
                            ForEach(people, id: \.self) { item in
                                pick(item.rawValue, { person(item) }) {
                                    VStack(spacing: 6) {
                                        AgentRingAvatar(persona: item, size: 46)
                                        Text(verbatim: item.title).font(.system(size: 13, weight: .medium))
                                        Text(verbatim: CompanionTeamCopy.short(item, en: en)).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).multilineTextAlignment(.center).lineLimit(2)
                                    }.padding(.vertical, 10).padding(.horizontal, 4).frame(maxWidth: .infinity)
                                }
                            }
                        }
                    }
                    ForEach(found, id: \.project.id) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: item.project.name).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).padding(.horizontal, 8).padding(.bottom, 2)
                            ForEach(item.bots) { bot in
                                pick(bot.id, { group(ProjectsViewModel.privately(bot.id)) }) {
                                    HStack(spacing: 10) {
                                        BotRingAvatar(look: bot.look, size: 32)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(verbatim: bot.name).font(.system(size: 13, weight: .medium))
                                            Text(verbatim: bot.title(en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                                        }.lineLimit(1)
                                        Spacer(minLength: 0)
                                    }.padding(.horizontal, 8).frame(height: 46)
                                }
                            }
                            if item.bots.count > 1 {
                                pick("g" + item.project.id, { group(item.project.id) }) {
                                    HStack(spacing: 10) {
                                        Image(systemName: "person.2").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).frame(width: 32, height: 32)
                                        Text(en ? "Everyone in the project" : "Todos do projeto juntos").font(.system(size: 13))
                                        Spacer(minLength: 0)
                                    }.padding(.horizontal, 8).frame(height: 42)
                                }
                            }
                        }
                    }
                    if people.isEmpty, found.isEmpty { Text(en ? "Nobody with that name." : "Ninguém com esse nome.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).frame(maxWidth: .infinity).padding(.vertical, 24) }
                }
            }.scrollIndicators(.hidden).frame(maxHeight: 440).fixedSize(horizontal: false, vertical: true)
        }.padding(16).frame(width: 340).onAppear { searching = true }
    }

    private func pick(_ id: String, _ action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            label().background(CompanionStyle.edge.opacity(hovered == id ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous)).contentShape(Rectangle())
        }.buttonStyle(PressScale()).focusEffectDisabled().onHover { hovered = $0 ? id : hovered == id ? nil : hovered }
    }
}
