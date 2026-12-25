import Foundation

/// Everything HeyChomp keeps about the person on this Mac, in one place, so that
/// "Download my data" and "Delete account" cannot disagree.
///
/// A new feature that saves personal content adds its preference key here.
enum PersonalData {
    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Sieghart", isDirectory: true)
    }

    /// Preferences with the person's content. The rest are app settings, and some hold the
    /// original macOS values to restore (pointer speed, Spaces), so they are never wiped.
    static let preferenceKeys = [
        "companion.userName", "companion.userRole", AboutPerson.likesKey, AboutPerson.choresKey, VoiceVocabulary.key,
        "sieg.conversation.context", "sieg.weather.context", "sieg.tasks.v1", "sieg.routines.v1", "tasks.seen", FocusLog.key,
        "input.guards.snippets",
        "calendar.reminders", "calendar.scheduledEventKeys", "calendar.dismissedEventKeys", "calendar.snoozedEventKeys", "calendar.excludedIDs",
        "integrations.usageLedger", "integrations.claudeReport", "integrations.antigravityReport", "integrations.codexLastReading",
    ]
    /// Connections and first use: reset on deletion, pointless in a download.
    static let resetKeys = ["integrations.claudeUsage", "integrations.codexUsage", "integrations.antigravityUsage", "integrations.autoDetect",
                            "onboarding.completed.v1", OnboardingViewModel.stepKey]
}

/// Deletes the person's data from this Mac.
///
/// Open screens keep copies in memory and would write them back, so the work is only scheduled
/// while the app runs. It happens as the app quits and again at the next start, before anything
/// is loaded; the mark is removed only by a start that found everything gone.
struct PersonalDataEraser {
    static let pendingKey = "account.erasePending"

    var defaults: UserDefaults = .standard
    var directory: URL = PersonalData.directory
    /// Preferences written under the identifier used until 17/11/2026.
    var legacyDomain = LegacyIdentifierMigration.legacyIdentifier

    var isPending: Bool { defaults.bool(forKey: Self.pendingKey) }

    @MainActor
    func schedule(credentials: any AdaGitHubCredentialStoring, engineKeys: any EngineSecretsWriting) async throws {
        for provider in ProvidersViewModel.keyProviders { try engineKeys.remove(for: provider) }
        try await credentials.clear()
        defaults.set(true, forKey: Self.pendingKey)
    }

    /// `finishing` is true at start, when nothing can write the data back.
    func runIfPending(finishing: Bool) {
        guard isPending else { return }
        for key in PersonalData.preferenceKeys + PersonalData.resetKeys { defaults.removeObject(forKey: key) }
        if var old = defaults.persistentDomain(forName: legacyDomain) {
            for key in PersonalData.preferenceKeys + PersonalData.resetKeys { old[key] = nil }
            defaults.setPersistentDomain(old, forName: legacyDomain)
        }
        let files = FileManager.default
        try? files.removeItem(at: directory)
        if finishing, !files.fileExists(atPath: directory.path) { defaults.removeObject(forKey: Self.pendingKey) }
    }
}
