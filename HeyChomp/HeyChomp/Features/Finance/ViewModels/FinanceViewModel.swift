import Foundation

/// Elinor's data on this Mac: one file inside the app's folder, so "Download my data" and
/// "Delete account" already cover it. Nothing here talks to a bank or moves money.
@MainActor
final class FinanceViewModel: ObservableObject {
    static let shared = FinanceViewModel()

    @Published private(set) var book = FinanceBook()
    @Published private(set) var saveFailed = false
    private var file: GuardedFile
    private let now: () -> Date

    init(url: URL = PersonalData.directory.appendingPathComponent("Finance/finance.json"), now: @escaping () -> Date = { .now }) {
        self.now = now
        file = GuardedFile(url: url, now: now)
        if let saved = file.load(FinanceBook.self) { book = saved }
        saveFailed = file.isLocked
    }

    func change(_ edit: (inout FinanceBook) -> Void) {
        if file.isLocked, let saved = file.load(FinanceBook.self) { book = saved }
        guard !file.isLocked else { saveFailed = true; return }
        var copy = book
        edit(&copy)
        copy.recordNetWorth(on: now())
        guard copy != book else { return }
        book = copy
        saveFailed = !file.save(copy)
    }

    /// O arquivo existe e não abriu.
    var isUnreadable: Bool { file.isLocked }

    func readStatement(_ file: URL) throws -> ParsedStatement {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 20_000_000,
              let data = try? Data(contentsOf: file) else { throw StatementError.unreadable }
        return try StatementParser.parse(data)
    }
}
