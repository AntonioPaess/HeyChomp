import Foundation
import Testing

extension MacContractsTests {
  @Suite(.tags(.activity, .isolated)) @MainActor
  struct OnboardingPreferenceTests {
    @Test("G08.08 a troca de identificador antigo para com.heychomp.mac preserva as preferências uma única vez")
    func legacyIdentifierMigration() throws {
      let fixture = try TestDefaults()
      let defaults = fixture.value
      let legacy = FileManager.default.temporaryDirectory.appendingPathComponent("HeyChompTests-legacy-\(UUID().uuidString)").path
      defer { fixture.cleanup(); defaults.removePersistentDomain(forName: legacy) }
      defaults.setPersistentDomain(["companion.onboardingComplete": true, "awake.active": true, "shared": "antigo"], forName: legacy)
      defaults.set("novo", forKey: "shared")

      LegacyName.preferences(defaults, legacy: legacy, current: "com.heychomp.mac")
      #expect(defaults.bool(forKey: "companion.onboardingComplete"))
      #expect(defaults.bool(forKey: "awake.active"))
      #expect(defaults.string(forKey: "shared") == "novo", "A value already in the new domain wins")
      #expect(defaults.bool(forKey: LegacyName.doneKey))

      defaults.setPersistentDomain(["late": 1], forName: legacy)
      LegacyName.preferences(defaults, legacy: legacy, current: "com.heychomp.mac")
      #expect(defaults.object(forKey: "late") == nil, "The migration runs only once")
    }

    @Test("G08.09 conversas e projetos passam para a pasta com o nome novo, sem passar por cima do que já está lá")
    func folder() throws {
      let files = FileManager.default, support = files.temporaryDirectory.appendingPathComponent("nome-\(UUID().uuidString)")
      defer { try? files.removeItem(at: support) }
      let old = support.appendingPathComponent(LegacyName.folder), new = support.appendingPathComponent("HeyChomp")
      func write(_ text: String, _ url: URL) throws {
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
      }
      func read(_ path: String) -> String? { try? String(contentsOf: new.appendingPathComponent(path), encoding: .utf8) }
      LegacyName.moveFolder(in: support)
      #expect(!files.fileExists(atPath: new.path))
      try write("conversa", old.appendingPathComponent("Chat/history.json"))
      LegacyName.moveFolder(in: support)
      #expect(read("Chat/history.json") == "conversa" && !files.fileExists(atPath: old.path))
      try write("velha", old.appendingPathComponent("Chat/history.json"))
      try write("projeto", old.appendingPathComponent("Projects/projects.json"))
      LegacyName.moveFolder(in: support)
      #expect(read("Chat/history.json") == "conversa" && read("Projects/projects.json") == "projeto")
      #expect(files.fileExists(atPath: old.appendingPathComponent("Chat/history.json").path))
    }

    @Test("G08.10 tarefas, rotinas e avisos dispensados guardados com o apelido antigo continuam valendo")
    func keys() throws {
      let fixture = try TestDefaults(), defaults = fixture.value; defer { fixture.cleanup() }
      defaults.set(Data("a".utf8), forKey: "sieg.tasks.v1"); defaults.set(Data("b".utf8), forKey: "sieg.routines.v1")
      defaults.set(Data("nova".utf8), forKey: "heychomp.routines.v1")
      defaults.set(["sieghart.event.a.1", "heychomp.event.b.2"], forKey: "calendar.scheduledEventKeys")
      defaults.set(["sieghart.event.c.3"], forKey: "calendar.dismissedEventKeys")
      defaults.set(["sieghart.event.d.4": Date(timeIntervalSince1970: 9)], forKey: "calendar.snoozedEventKeys")
      LegacyName.preferences(defaults, legacy: "nenhum.\(UUID().uuidString)", current: "com.heychomp.mac")
      #expect(defaults.data(forKey: "heychomp.tasks.v1") == Data("a".utf8) && defaults.data(forKey: "heychomp.routines.v1") == Data("nova".utf8))
      #expect(defaults.object(forKey: "sieg.tasks.v1") == nil)
      #expect(LegacyName.keysOfAlerts(defaults) == ["sieghart.event.a.1"] && LegacyName.keysOfAlerts(defaults).isEmpty)
      #expect(defaults.stringArray(forKey: "calendar.scheduledEventKeys") == ["heychomp.event.b.2"])
      #expect(defaults.stringArray(forKey: "calendar.dismissedEventKeys") == ["heychomp.event.c.3"])
      #expect((defaults.dictionary(forKey: "calendar.snoozedEventKeys") as? [String: Date]) == ["heychomp.event.d.4": Date(timeIntervalSince1970: 9)])
    }

    @Test("G08.07 first run has six characters and legacy avatar restores Sig")
    func onboarding() throws {
      let fixture = try TestDefaults()
      let defaults = fixture.value
      defer { fixture.cleanup() }
      let prefs = CompanionPreferences(defaults: defaults)
      #expect(
        !prefs.onboardingComplete && CompanionAvatar.allCases.count == 6,
        "First run introduces Sig and five specialists")
      defaults.set("coast-buddy", forKey: "appearance.avatar")
      prefs.onboardingComplete = true
      let restored = CompanionPreferences(defaults: defaults)
      #expect(
        restored.onboardingComplete && restored.avatar == .sig,
        "Finishing onboarding preserves consent and fixes Sig as principal")
    }

  }
}
