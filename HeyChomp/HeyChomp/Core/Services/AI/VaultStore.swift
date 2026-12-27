import CryptoKit
import Foundation

/// O que a pessoa guardou. A senha só existe dentro do arquivo cifrado.
struct VaultItem: Codable, Equatable, Identifiable, Sendable {
  enum Kind: String, Codable, Sendable { case password, document }
  var id = UUID().uuidString
  var kind: Kind
  var title: String
  /// E-mail ou usuário da senha; nome do arquivo no documento.
  var detail: String
  var secret: String?
  var size: Int?
  var addedAt: Date
}

enum VaultError: Error, Equatable { case noKey, damaged, tooBig, disk }

/// Arquivos cifrados com AES-GCM em disco; a chave fica no Keychain deste Mac e não sai dele.
/// Nenhum agente recebe este objeto.
struct VaultStore: Sendable {
  static let service = "com.heychomp.vault"
  static let maxDocument = 50_000_000
  let folder: URL
  let keys: any KeychainStore

  init(folder: URL = PersonalData.directory.appendingPathComponent("Vault", isDirectory: true), keys: any KeychainStore = SystemKeychainStore()) {
    self.folder = folder; self.keys = keys
  }

  private var index: URL { folder.appendingPathComponent("cofre.dat") }
  private func file(_ id: String) -> URL { folder.appendingPathComponent(id + ".dat") }

  /// Uma chave nova só nasce com o cofre vazio: com arquivo no disco e sem chave, criar outra perderia tudo em silêncio.
  private func key() throws -> SymmetricKey {
    if let data = keys.read(service: Self.service, account: "key") {
      guard data.count == 32 else { throw VaultError.noKey }
      return SymmetricKey(data: data)
    }
    guard !FileManager.default.fileExists(atPath: index.path) else { throw VaultError.noKey }
    let new = SymmetricKey(size: .bits256)
    do { try keys.write(new.withUnsafeBytes { Data($0) }, service: Self.service, account: "key") } catch { throw VaultError.noKey }
    return new
  }

  func load() throws -> [VaultItem] {
    guard FileManager.default.fileExists(atPath: index.path) else { return [] }
    let clear = try open(index, as: "cofre")
    guard let items = try? JSONDecoder().decode([VaultItem].self, from: clear) else { throw VaultError.damaged }
    return items
  }

  func save(_ items: [VaultItem]) throws { try seal(JSONEncoder().encode(items), to: index, as: "cofre") }

  func add(document data: Data, id: String) throws {
    guard data.count <= Self.maxDocument else { throw VaultError.tooBig }
    try seal(data, to: file(id), as: id)
  }
  func document(_ id: String) throws -> Data { try open(file(id), as: id) }
  func remove(document id: String) { try? FileManager.default.removeItem(at: file(id)) }

  /// O nome entra na conta: trocar um arquivo por outro no disco não passa.
  private func seal(_ data: Data, to url: URL, as name: String) throws {
    let key = try key()
    guard let box = try? AES.GCM.seal(data, using: key, authenticating: Data(name.utf8)).combined else { throw VaultError.damaged }
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      try box.write(to: url, options: [.atomic])
      try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    } catch { throw VaultError.disk }
  }

  private func open(_ url: URL, as name: String) throws -> Data {
    guard let data = try? Data(contentsOf: url) else { throw VaultError.disk }
    let key = try key()
    guard let box = try? AES.GCM.SealedBox(combined: data), let clear = try? AES.GCM.open(box, using: key, authenticating: Data(name.utf8)) else { throw VaultError.damaged }
    return clear
  }
}
