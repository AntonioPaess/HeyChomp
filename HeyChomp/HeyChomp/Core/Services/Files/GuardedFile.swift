import Foundation

/// Um arquivo JSON que nunca é trocado sem ter sido lido. Se ele existe e a leitura falhou, ou a
/// cópia de um arquivo ilegível não foi criada, fica trancado até uma leitura dar certo.
struct GuardedFile {
    let url: URL
    var now: () -> Date = { .now }
    private(set) var isLocked = false

    init(url: URL, now: @escaping () -> Date = { .now }) { self.url = url; self.now = now }

    mutating func load<Value: Decodable>(_ type: Value.Type) -> Value? {
        isLocked = false
        let data: Data
        do { data = try Data(contentsOf: url) } catch {
            isLocked = (error as? CocoaError)?.code != .fileReadNoSuchFile
            return nil
        }
        if let value = try? JSONDecoder().decode(type, from: data) { return value }
        let copy = url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(now().timeIntervalSince1970)).json")
        do { try data.write(to: copy, options: .atomic) } catch { isLocked = true }
        return nil
    }

    func save(_ value: some Encodable) -> Bool {
        guard !isLocked else { return false }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(value).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch { return false }
    }
}
