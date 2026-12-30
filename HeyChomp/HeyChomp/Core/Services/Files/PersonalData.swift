import Foundation

/// Everything HeyChomp keeps about the person on this Mac, in one place, so that
/// "Download my data" and "Delete account" cannot disagree.
///
/// A new feature that saves personal content adds its preference key here.
enum PersonalData {
    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("HeyChomp", isDirectory: true)
    }

    /// Preferences with the person's content. The rest are app settings, and some hold the
    /// original macOS values to restore (pointer speed, Spaces), so they are never wiped.
    static let preferenceKeys = [
        "companion.userName", "companion.userRole", AboutPerson.likesKey, AboutPerson.choresKey, VoiceVocabulary.key,
        "heychomp.conversation.context", "heychomp.weather.context", "heychomp.tasks.v1", "heychomp.routines.v1", "tasks.seen", FocusLog.key,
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
    var legacyDomain = LegacyName.identifier

    var isPending: Bool { defaults.bool(forKey: Self.pendingKey) }

    @MainActor
    func schedule(credentials: any AdaGitHubCredentialStoring, engineKeys: any EngineSecretsWriting) async throws {
        for provider in ProvidersViewModel.keyProviders { try engineKeys.remove(for: provider) }
        try await credentials.clear()
        // Apagar a conta apaga também o que ela guardou no iCloud. Sem rede, para aqui e a pessoa tenta de novo.
        if let cloud = CloudSync.mac, await !cloud.turnOff(erasing: true), let problem = cloud.problem, problem != .noAccount { throw problem }
        defaults.set(true, forKey: Self.pendingKey)
    }

    /// `finishing` is true at start, when nothing can write the data back.
    @discardableResult
    func runIfPending(finishing: Bool) -> String? {
        guard isPending else { return nil }
        var problem: String?
        for key in PersonalData.preferenceKeys + PersonalData.resetKeys { defaults.removeObject(forKey: key) }
        if var old = defaults.persistentDomain(forName: legacyDomain) {
            for key in PersonalData.preferenceKeys + PersonalData.resetKeys { old[key] = nil }
            defaults.setPersistentDomain(old, forName: legacyDomain)
        }
        let files = FileManager.default
        do { if files.fileExists(atPath: directory.path) { try files.removeItem(at: directory) }; problem = nil } catch { problem = error.localizedDescription }
        if finishing, !files.fileExists(atPath: directory.path) { defaults.removeObject(forKey: Self.pendingKey) }
        return problem
    }

    /// Com algo ainda por apagar, o app não abre: mostraria os dados que a pessoa mandou embora,
    /// e uma tentativa futura apagaria o que ela criasse agora.
    func finishBeforeOpening(ask: (String?) -> Bool = Self.askToRetry, quit: () -> Void = { exit(0) }) {
        var problem = runIfPending(finishing: true)
        while isPending {
            guard ask(problem) else { quit(); return }
            problem = runIfPending(finishing: true)
        }
    }

    /// Aviso do sistema: aqui ainda não existe janela nem `NSApplication`.
    private static func askToRetry(_ problem: String?) -> Bool {
        let en = AppLanguage.english
        var answer: CFOptionFlags = 0
        let failed = CFUserNotificationDisplayAlert(
            0, kCFUserNotificationStopAlertLevel, nil, nil, nil,
            (en ? "HeyChomp could not delete everything" : "O HeyChomp não conseguiu apagar tudo") as CFString,
            ((en ? "Your data is still on this Mac, so the app won't open yet." : "Seus dados ainda estão neste Mac, então o app não abre por enquanto.") + (problem.map { "\n\n" + $0 } ?? "")) as CFString,
            (en ? "Try again" : "Tentar de novo") as CFString, (en ? "Quit" : "Fechar") as CFString, nil, &answer)
        return failed == 0 && answer & 3 == kCFUserNotificationDefaultResponse
    }
}
