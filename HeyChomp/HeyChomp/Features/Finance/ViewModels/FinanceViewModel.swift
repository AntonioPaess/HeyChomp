import Foundation

/// Elinor's data on this Mac: one file inside the app's folder, so "Download my data" and
/// "Delete account" already cover it. Nothing here talks to a bank or moves money.
@MainActor
final class FinanceViewModel: ObservableObject {
    static let shared = FinanceViewModel()

    @Published private(set) var book = FinanceBook()
    @Published private(set) var saveFailed = false
    private let url: URL
    private let now: () -> Date

    init(url: URL = PersonalData.directory.appendingPathComponent("Finance/finance.json"), now: @escaping () -> Date = { .now }) {
        self.url = url; self.now = now
        guard let data = try? Data(contentsOf: url) else { return }
        if let saved = try? JSONDecoder().decode(FinanceBook.self, from: data) { book = saved }
        // Unreadable: keep a copy before the next save writes over it.
        else { try? data.write(to: url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(now().timeIntervalSince1970)).json"), options: .atomic) }
    }

    func change(_ edit: (inout FinanceBook) -> Void) {
        var copy = book
        edit(&copy)
        copy.recordNetWorth(on: now())
        guard copy != book else { return }
        book = copy
        do {
            let folder = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(copy).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            saveFailed = false
        } catch { saveFailed = true }
    }

    func readStatement(_ file: URL) throws -> ParsedStatement {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 20_000_000,
              let data = try? Data(contentsOf: file) else { throw StatementError.unreadable }
        return try StatementParser.parse(data)
    }
}
