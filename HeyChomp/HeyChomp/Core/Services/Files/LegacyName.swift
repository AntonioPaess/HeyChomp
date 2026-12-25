import Foundation
import UserNotifications

/// O app se chamou Sieghart até 17/11/2026. **Este é o único arquivo que ainda diz esse nome**: ele
/// leva para HeyChomp o que ficou gravado com o nome antigo neste Mac. Roda antes de tudo, e pode
/// rodar de novo sem estrago.
enum LegacyName {
    static let identifier = "com.sieghart.app"
    static let keychainService = "com.sieghart.app.github"
    static let folder = "Sieghart"
    static let doneKey = "migration.legacyIdentifier.done"
    /// Preferências que levavam o apelido antigo no nome.
    static let keys = ["conversation.context", "weather.context", "tasks.v1", "routines.v1"]

    static func cleaned(_ text: String) -> String {
        text.replacingOccurrences(of: #"\bSieg(?:hart)?\b"#, with: "Chomp", options: .regularExpression)
    }

    static func run() {
        preferences()
        let old = keysOfAlerts()
        if !old.isEmpty { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: old) }
        moveFolder(in: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
    }

    /// O UserDefaults é separado por identificador: copia o que ainda não existe no domínio novo.
    static func preferences(_ defaults: UserDefaults = .standard, legacy: String = identifier, current: String? = Bundle.main.bundleIdentifier) {
        guard current != legacy else { return }
        if !defaults.bool(forKey: doneKey) {
            for (key, value) in defaults.persistentDomain(forName: legacy) ?? [:] where defaults.object(forKey: key) == nil { defaults.set(value, forKey: key) }
            defaults.set(true, forKey: doneKey)
        }
        for key in keys {
            guard let value = defaults.object(forKey: "sieg." + key) else { continue }
            if defaults.object(forKey: "heychomp." + key) == nil { defaults.set(value, forKey: "heychomp." + key) }
            defaults.removeObject(forKey: "sieg." + key)
        }
    }

    /// Avisos de compromisso marcados com o nome antigo: o aviso dispensado ou adiado continua assim.
    /// Devolve os que o macOS ainda guarda, para tirar; a Agenda marca de novo com o nome novo.
    static func keysOfAlerts(_ defaults: UserDefaults = .standard) -> [String] {
        func renamed(_ key: String) -> String { key.hasPrefix("sieghart.") ? "heychomp." + key.dropFirst(9) : key }
        let scheduled = defaults.stringArray(forKey: "calendar.scheduledEventKeys") ?? []
        let old = scheduled.filter { $0.hasPrefix("sieghart.") }
        if !old.isEmpty { defaults.set(scheduled.filter { !old.contains($0) }, forKey: "calendar.scheduledEventKeys") }
        if let gone = defaults.stringArray(forKey: "calendar.dismissedEventKeys"), gone.contains(where: { $0 != renamed($0) }) {
            defaults.set(gone.map(renamed), forKey: "calendar.dismissedEventKeys")
        }
        if let later = defaults.dictionary(forKey: "calendar.snoozedEventKeys"), later.keys.contains(where: { $0 != renamed($0) }) {
            defaults.set(Dictionary(later.map { (renamed($0), $1) }, uniquingKeysWith: { new, _ in new }), forKey: "calendar.snoozedEventKeys")
        }
        return old
    }

    /// Conversas, projetos e arquivos. Troca o nome da pasta; se a nova já existe, leva só o que falta
    /// nela e nunca passa por cima.
    static func moveFolder(in support: URL) {
        let files = FileManager.default, old = support.appendingPathComponent(folder), new = support.appendingPathComponent("HeyChomp")
        guard files.fileExists(atPath: old.path) else { return }
        guard files.fileExists(atPath: new.path) else { try? files.moveItem(at: old, to: new); return }
        for item in (try? files.contentsOfDirectory(at: old, includingPropertiesForKeys: nil)) ?? [] {
            let target = new.appendingPathComponent(item.lastPathComponent)
            if !files.fileExists(atPath: target.path) { try? files.moveItem(at: item, to: target) }
        }
        // Sobrou só o arquivo do Finder: a pasta antiga vai embora.
        if (try? files.contentsOfDirectory(atPath: old.path).filter { $0 != ".DS_Store" })?.isEmpty == true { try? files.removeItem(at: old) }
    }
}
