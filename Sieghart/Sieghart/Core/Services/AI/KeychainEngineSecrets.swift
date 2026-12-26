import Foundation
import Security

/// Armazenamento de segredos por serviço e conta. Injetável para que os testes
/// nunca toquem o Keychain real.
protocol KeychainStore: Sendable {
  func read(service: String, account: String) -> Data?
  func write(_ data: Data, service: String, account: String) throws
  func delete(service: String, account: String) throws
}

enum KeychainStoreError: Error, Equatable {
  case emptyKey
  case failed(OSStatus)
}

/// Keychain real (`kSecClassGenericPassword`). Nunca registra valores.
struct SystemKeychainStore: KeychainStore {
  init() {}

  private func identity(_ service: String, _ account: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
  }

  func read(service: String, account: String) -> Data? {
    var query = identity(service, account)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
    return result as? Data
  }

  func write(_ data: Data, service: String, account: String) throws {
    let status = SecItemUpdate(
      identity(service, account) as CFDictionary,
      [kSecValueData as String: data] as CFDictionary)
    if status == errSecSuccess { return }
    guard status == errSecItemNotFound else { throw KeychainStoreError.failed(status) }
    var item = identity(service, account)
    item[kSecValueData as String] = data
    item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let added = SecItemAdd(item as CFDictionary, nil)
    guard added == errSecSuccess else { throw KeychainStoreError.failed(added) }
  }

  func delete(service: String, account: String) throws {
    let status = SecItemDelete(identity(service, account) as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw KeychainStoreError.failed(status)
    }
  }
}

/// Quais provedores têm chave, guardado em memória: a detecção antes de cada turno não
/// volta ao Keychain. `invalidate` força a releitura (chave salva ou removida).
final class EngineKeyPresence: @unchecked Sendable {
  private let lock = NSLock()
  private var known: [ProviderID: Bool] = [:]
  private var generation = 0
  private let read: @Sendable (ProviderID) -> Bool

  init(read: @escaping @Sendable (ProviderID) -> Bool) { self.read = read }

  func hasKey(_ provider: ProviderID) -> Bool {
    let (cached, started) = lock.withLock { (known[provider], generation) }
    if let cached { return cached }
    let value = read(provider)
    // Uma invalidação durante a leitura vale mais que o valor lido antes dela.
    lock.withLock { if generation == started { known[provider] = value } }
    return value
  }

  func invalidate() {
    lock.withLock {
      known = [:]
      generation += 1
    }
  }
}

/// Chaves de API do motor, uma por provedor, só no Keychain.
struct KeychainEngineSecrets: EngineSecrets {
  static let service = "com.heychomp.engine.api-key"
  private let store: any KeychainStore

  init(store: any KeychainStore = SystemKeychainStore()) {
    self.store = store
  }

  func apiKey(for provider: ProviderID) async -> String? {
    readKey(for: provider)
  }

  func hasKey(for provider: ProviderID) -> Bool {
    readKey(for: provider) != nil
  }

  func save(_ key: String, for provider: ProviderID) throws {
    let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { throw KeychainStoreError.emptyKey }
    try store.write(Data(trimmed.utf8), service: Self.service, account: provider.rawValue)
  }

  func remove(for provider: ProviderID) throws {
    try store.delete(service: Self.service, account: provider.rawValue)
  }

  private func readKey(for provider: ProviderID) -> String? {
    guard let data = store.read(service: Self.service, account: provider.rawValue),
      let text = String(data: data, encoding: .utf8), !text.isEmpty
    else { return nil }
    return text
  }
}
