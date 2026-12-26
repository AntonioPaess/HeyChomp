import Foundation
import Testing

private final class MemoryKeychainStore: KeychainStore, @unchecked Sendable {
  private let lock = NSLock()
  private var items: [String: Data] = [:]

  func read(service: String, account: String) -> Data? {
    lock.withLock { items["\(service)|\(account)"] }
  }
  func write(_ data: Data, service: String, account: String) throws {
    lock.withLock { items["\(service)|\(account)"] = data }
  }
  func delete(service: String, account: String) throws {
    _ = lock.withLock { items.removeValue(forKey: "\(service)|\(account)") }
  }
  var count: Int { lock.withLock { items.count } }
}

private struct KeyEnvironment: EngineEnvironment {
  var keys: Set<ProviderID> = []
  var homeDirectory = "/Users/t"
  var searchPath: [String] = []
  var macOSSupportsFoundationModels = true
  var pccEntitled = false
  func isExecutable(_ path: String) -> Bool { false }
  func fileExists(_ path: String) -> Bool { false }
  func localEndpointResponds(_ url: URL) async -> Bool { false }
  func hasStoredAPIKey(_ provider: ProviderID) -> Bool { keys.contains(provider) }
}

extension LogicTests {
  @Suite(.tags(.engine))
  struct EngineSecretsTests {
    @Test("G32.09 salvar, ler, apagar")
    func saveReadRemove() async throws {
      let secrets = KeychainEngineSecrets(store: MemoryKeychainStore())
      try secrets.save("  k-1 \n", for: .openAI)
      #expect(await secrets.apiKey(for: .openAI) == "k-1")
      #expect(secrets.hasKey(for: .openAI))
      try secrets.remove(for: .openAI)
      #expect(await secrets.apiKey(for: .openAI) == nil)
      #expect(!secrets.hasKey(for: .openAI))
    }

    @Test("G32.10 chave vazia é recusada e não grava nada")
    func emptyRejected() throws {
      let store = MemoryKeychainStore()
      let secrets = KeychainEngineSecrets(store: store)
      #expect(throws: KeychainStoreError.emptyKey) {
        try secrets.save(" \n\t ", for: .openAI)
      }
      #expect(store.count == 0)
      #expect(!secrets.hasKey(for: .openAI))
    }

    @Test("G32.11 catálogo vê a chave guardada")
    func catalogSeesKey() async {
      var env = KeyEnvironment()
      env.keys = [.openAI]
      let withKey = await ProviderCatalog(environment: env).detect()
      #expect(withKey.first { $0.id == .openAI }?.availability == .ready)
      let without = await ProviderCatalog(environment: KeyEnvironment()).detect()
      #expect(without.first { $0.id == .openAI }?.availability == .needsKey)
    }
  }
}
