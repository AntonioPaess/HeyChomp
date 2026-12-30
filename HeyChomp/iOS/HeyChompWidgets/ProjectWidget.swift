import AppIntents
import SwiftUI
import WidgetKit

// MARK: O projeto escolhido

struct ProjectChoice: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { TypeDisplayRepresentation(name: "Projeto") }
    static let defaultQuery = ProjectChoices()
    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct ProjectChoices: EntityQuery {
    private var all: [ProjectChoice] { (JSONFile<TeamSnapshot>("resumo", shared: true).load()?.teams ?? []).map { ProjectChoice(id: $0.id, name: $0.name) } }
    func entities(for identifiers: [UUID]) async throws -> [ProjectChoice] { all.filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [ProjectChoice] { all }
    func defaultResult() async -> ProjectChoice? { all.first }
}

struct ChooseProject: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Projeto"
    static let description = IntentDescription("Escolha o projeto que aparece no widget.")
    @Parameter(title: "Projeto") var project: ProjectChoice?
}

extension ProjectEntry: TimelineEntry {}

struct ProjectProvider: AppIntentTimelineProvider {
    private func team(_ intent: ChooseProject, _ snapshot: TeamSnapshot?) -> SnapshotTeam? {
        let all = snapshot?.teams ?? []
        return all.first { $0.id == intent.project?.id } ?? all.first
    }
    func placeholder(in context: Context) -> ProjectEntry { ProjectEntry(date: .now, team: nil, stage: .team) }
    func snapshot(for intent: ChooseProject, in context: Context) async -> ProjectEntry { ProjectEntry(date: .now, team: team(intent, JSONFile<TeamSnapshot>("resumo", shared: true).load()), stage: .team) }

    func timeline(for intent: ChooseProject, in context: Context) async -> Timeline<ProjectEntry> {
        let snapshot = await MacReader.snapshot(), team = team(intent, snapshot), now = Date.now
        return Timeline(entries: ProjectScript.entries(team, from: now), policy: .after(now.addingTimeInterval(MacReader.pause(snapshot))))
    }
}

// MARK: O widget

struct ProjectWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "projeto", intent: ChooseProject.self, provider: ProjectProvider()) { entry in
            ProjectContent(entry: entry).dark(entry.team.flatMap { URL(string: "heychomp://projeto/\($0.id.uuidString)") } ?? URL(string: "heychomp://hoje")!)
        }
        .configurationDisplayName(tr("Projeto", "Project")).description(tr("Os bots de um projeto: quem foi chamado, em que passo está e quando termina.", "A project's bots: who was called, which step they are on and when they finish."))
        .supportedFamilies([.systemSmall, .systemMedium]).contentMarginsDisabled()
    }
}

