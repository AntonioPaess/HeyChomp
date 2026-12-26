import Foundation
import Testing

extension LogicTests {
  @MainActor @Suite("Idioma do app") struct AppLanguageTests {
    @Test("Uma escolha muda telas, fala e respostas juntas")
    func oneChoice() throws {
      let f = try PresentationFixture(); defer { f.cleanup() }
      let voice = try f.activation()
      #expect(voice.voiceLanguage == "pt_BR" && f.notch.preferences.language == .portuguese)
      f.notch.preferences.language = .english
      #expect(voice.voiceLanguage == "en_US" && f.notch.spatialAssistant.responseLanguage == "en-US")
      #expect(f.defaults.string(forKey: AppLanguage.key) == "en_US" && f.defaults.string(forKey: "appearance.introductionLanguage") == "en")
      f.notch.preferences.language = .portuguese
      #expect(voice.voiceLanguage == "pt_BR" && f.notch.spatialAssistant.responseLanguage == "pt-BR")
    }

    @Test("Quem tinha dois idiomas diferentes fica com o que mudava as telas")
    func conflict() throws {
      let store = try TestDefaults(); defer { store.cleanup() }
      store.value.set("pt_BR", forKey: AppLanguage.key)
      store.value.set("en", forKey: "appearance.introductionLanguage")
      #expect(CompanionPreferences(defaults: store.value).language == .portuguese)
      #expect(store.value.string(forKey: "appearance.introductionLanguage") == "pt-BR")
    }

    @Test("Textos, datas e números seguem o app, e não o Mac", arguments: [("en_US", "Dec 25, 2026", "12,345", "Today"), ("pt_BR", "25 de dez. de 2026", "12.345", "Hoje")])
    func everything(_ code: String, _ day: String, _ number: String, _ today: String) throws {
      let date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 12)))
      AppLanguage.$fixed.withValue(code == "en_US") {
      #expect(date.formatted(date: .abbreviated, time: .omitted) == day)
      #expect(date.formatted(.dateTime.day().month(.abbreviated).year()) == day)
      #expect(date.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "fr_FR"))) == "vendredi")
      #expect(12_345.formatted() == number)
      #expect(tr("Hoje", "Today") == today)
      }
    }
  }
}
