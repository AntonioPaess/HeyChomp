import Foundation
import Testing

extension MacContractsTests {
    @MainActor @Suite struct ProjectBookTests {
        private func model() -> (ProjectsViewModel, URL) {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("projects-\(UUID())/projects.json")
            return (ProjectsViewModel(url: url), url)
        }
        @Test func mentionsPreferTheLongestName() {
            #expect(GroupMention.called(in: "@Dev Bot Dois e @dev bot", among: ["Dev Bot", "Dev Bot Dois"]) == ["Dev Bot Dois", "Dev Bot"])
            #expect(GroupMention.token(in: "oi @De", caret: 6, among: ["Dev Bot"]) == .init(range: NSRange(location: 3, length: 3), query: "De"))
            #expect(GroupMention.token(in: "oi @Dev Bot ", caret: 12, among: ["Dev Bot"]) == nil)
        }
        @Test func projectsAndBotsSurviveARestart() {
            let (first, url) = model(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            let project = Project(name: "Empresa X")
            first.save(project); first.save(ProjectBot(name: "Dev Bot"), in: project.id, entry: "entrou")
            let again = ProjectsViewModel(url: url)
            #expect(again.project?.bots.map(\.name) == ["Dev Bot"])
            #expect(again.project?.entries.first?.text == "entrou")
        }
        @Test func withoutAnEngineNothingIsSent() {
            let (model, url) = model(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            #expect(!model.send("oi", in: ProjectBook.board))
            #expect(model.messages(ProjectBook.board).isEmpty)
        }
        @Test func theMonthlyLimitReadsBrazilianNumbers() {
            #expect(ProjectEditor.amount("1.200,50") == Decimal(string: "1200.5"))
            #expect(ProjectEditor.amount("-3") == nil)
            #expect(ProjectEditor.amount("abc") == nil)
        }
    }
}
