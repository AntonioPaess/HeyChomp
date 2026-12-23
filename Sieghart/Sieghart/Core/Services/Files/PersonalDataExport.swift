import Foundation

/// "Download my data": a .zip with what HeyChomp keeps on this Mac.
///
/// Two sources: the app's folder (conversations, results, clipboard history, shelf list) and the
/// preferences listed in `PersonalData` (voice conversation, tasks, routines, reminders, name).
/// Keychain secrets (tokens, API keys) are left out on purpose.
enum PersonalDataExport {
    enum Failure: Error { case nothingSaved }

    static func suggestedName(on date: Date = .now, calendar: Calendar = .current) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "HeyChomp-%04d-%02d-%02d.zip", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    /// Copies the folder first, so the archive is one moment in time and unpacks as "HeyChomp".
    static func write(to destination: URL, from source: URL = PersonalData.directory, defaults: UserDefaults = .standard) throws {
        let files = FileManager.default
        let hasFolder = (try? files.contentsOfDirectory(atPath: source.path)).map { !$0.isEmpty } ?? false
        let preferences = PersonalData.preferenceKeys.compactMap { key in defaults.object(forKey: key).map { (key, $0) } }
        guard hasFolder || !preferences.isEmpty else { throw Failure.nothingSaved }
        let staging = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true)
        defer { try? files.removeItem(at: staging) }
        let folder = staging.appendingPathComponent("HeyChomp", isDirectory: true)
        if hasFolder { try files.copyItem(at: source, to: folder) }
        else { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        if !preferences.isEmpty {
            let saved = folder.appendingPathComponent("Preferences", isDirectory: true)
            try files.createDirectory(at: saved, withIntermediateDirectories: true)
            for (key, value) in preferences { try contents(of: value).write(to: saved.appendingPathComponent(key + ".json")) }
        }

        // Reading a folder "for uploading" makes the system hand back a zip of it.
        var coordination: NSError?
        var result: Result<Void, Error> = .success(())
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordination) { archive in
            result = Result {
                let ready = staging.appendingPathComponent("ready.zip")
                try files.copyItem(at: archive, to: ready)
                // Conversations and copies are private: only this user can read the file.
                try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: ready.path)
                if files.fileExists(atPath: destination.path) { _ = try files.replaceItemAt(destination, withItemAt: ready, options: .usingNewMetadataOnly) }
                else { try files.moveItem(at: ready, to: destination) }
            }
        }
        if let coordination { throw coordination }
        try result.get()
    }

    /// Features already store their content as JSON data; plain values become JSON here.
    private static func contents(of value: Any) throws -> Data {
        if let data = value as? Data { return data }
        let plain = (value as? [String: Date])?.mapValues { $0.ISO8601Format() } ?? value
        guard JSONSerialization.isValidJSONObject([plain]) else { throw CocoaError(.fileWriteUnknown) }
        return try JSONSerialization.data(withJSONObject: plain, options: [.fragmentsAllowed, .prettyPrinted, .sortedKeys])
    }
}
