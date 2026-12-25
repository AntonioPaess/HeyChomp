import Foundation

/// Saúde neste Mac: o último quadro que o iPhone mandou, num arquivo dentro da pasta do app, para
/// "Baixar meus dados" e "Apagar conta" já valerem. O Mac não lê o app Saúde e nada daqui vai
/// para a equipe nem para a internet.
///
/// A ligação entre os aparelhos ainda não existe (ROADMAP, fase 4). Quando existir, ela só precisa
/// chamar `receive`; até lá `snapshot` é vazio e nenhuma tela mostra saúde.
@MainActor
final class HealthViewModel: ObservableObject {
    static let shared = HealthViewModel()

    enum Receipt: Equatable { case saved, older, unsupported, failed }

    @Published private(set) var snapshot: HealthSnapshot?
    @Published private(set) var eraseFailed = false
    private let url: URL

    init(url: URL = PersonalData.directory.appendingPathComponent("Health/health.json")) {
        self.url = url
        guard let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(HealthSnapshot.self, from: data),
              saved.version <= HealthSnapshot.currentVersion, !saved.isEmpty else { return }
        snapshot = saved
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
        snapshot = nil; eraseFailed = false
        return true
    }
}
