import Foundation

/// Saúde neste Mac: o último quadro que o iPhone mandou, num arquivo dentro da pasta do app, para
/// "Baixar meus dados" e "Apagar conta" já valerem. O Mac não lê o app Saúde. A Rita só
/// usa isto na conversa se a pessoa permitir (`teamUses`), porque a resposta vem da IA conectada, que é de fora.
///
/// Quem chama `receive` é a ligação direta com o iPhone (`PhoneLinkViewModel`). Sem ela, `snapshot`
/// é vazio e nenhuma tela mostra saúde.
@MainActor
final class HealthViewModel: ObservableObject {
    static let shared = HealthViewModel()

    enum Receipt: Equatable { case saved, older, unsupported, failed }

    @Published private(set) var snapshot: HealthSnapshot?
    @Published private(set) var eraseFailed = false
    /// A permissão mora ao lado dos dados: apagar um apaga o outro.
    @Published private(set) var teamUses = false
    private let url: URL
    private var permission: URL { url.deletingLastPathComponent().appendingPathComponent("rita-pode-usar") }

    init(url: URL = PersonalData.directory.appendingPathComponent("Health/health.json")) {
        self.url = url
        guard let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(HealthSnapshot.self, from: data),
              saved.version <= HealthSnapshot.currentVersion, !saved.isEmpty else { return }
        snapshot = saved
        teamUses = FileManager.default.fileExists(atPath: permission.path)
    }

    func letTeamUse(_ allowed: Bool) {
        guard snapshot != nil else { return }
        if allowed { teamUses = FileManager.default.createFile(atPath: permission.path, contents: Data(), attributes: [.posixPermissions: 0o600]) }
        else { teamUses = false; try? FileManager.default.removeItem(at: permission) }
    }

    /// Pedidos do iPhone em andamento. A resposta deles passa pelo iCloud, onde saúde nunca entra.
    static var phoneWork = 0
    /// O que os bots recebem no lugar da saúde enquanto isso.
    static let away = "Health: not available now. A request from the user's iPhone is running and its answer goes through iCloud, where health data never goes. Tell the user to ask Rita directly on the iPhone or on this Mac. Never invent measurements."
    /// Por onde a saúde chega aos bots.
    func share() -> String {
        guard Self.phoneWork == 0 else { return Self.away }
        if snapshot != nil, teamUses { Self.sharedAt = .now }
        return brief()
    }
    /// Quando a saúde foi entregue a uma resposta pela última vez. O que saiu disso não vai para o iCloud.
    static var sharedAt: Date?
    static func wasShared(since date: Date) -> Bool { sharedAt.map { $0 >= date } ?? false }
    /// Quando a pessoa deu a permissão; antes disso nenhuma conversa teve saúde.
    var allowedAt: Date? { teamUses ? (try? FileManager.default.attributesOfItem(atPath: permission.path))?[.creationDate] as? Date : nil }

    /// O que a Rita recebe quando alguém pergunta de saúde.
    func brief(now: Date = .now) -> String {
        guard let snapshot else { return "Health: no data on this Mac. The user can link the iPhone in Settings, General, iPhone, and turn on health there. Never invent measurements." }
        guard teamUses else { return "Health: this Mac has the user's health data, but the user has not allowed you to use it. Say so and point to the \"Allow\" button (in Portuguese \"Permitir\") at the top of Rita's page. Never invent measurements." }
        let lines = snapshot.insights(now: now).brief(aerobic: snapshot.aerobic, weight: snapshot.weight, facts: snapshot.facts ?? [], true)
        return "Health data from the user's \(snapshot.device), read \(snapshot.readAt.formatted(.iso8601)), shared by the user for this answer. Use only these numbers and never diagnose.\n" + lines.joined(separator: "\n")
    }

    /// Fica com o quadro inteiro mais novo. Um quadro vazio limpa: a pessoa desligou a leitura no iPhone.
    @discardableResult
    func receive(_ new: HealthSnapshot) -> Receipt {
        guard new.version <= HealthSnapshot.currentVersion else { return .unsupported }
        if let snapshot, new.readAt <= snapshot.readAt { return .older }
        if new.isEmpty { return erase() ? .saved : .failed }
        do {
            let folder = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(new).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch { return .failed }
        snapshot = new; eraseFailed = false
        return .saved
    }

    /// Tira do Mac. O app Saúde do iPhone não muda.
    @discardableResult
    func erase() -> Bool {
        if FileManager.default.fileExists(atPath: url.path) {
            do { try FileManager.default.removeItem(at: url) } catch { eraseFailed = true; return false }
        }
        letTeamUse(false)
        snapshot = nil; eraseFailed = false
        return true
    }
}
