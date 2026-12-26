import Foundation
import Security

/// Who signed in with Apple on this device. Compiled by the Mac and the iPhone projects.
///
/// Apple hands over the name and e-mail only on the first authorization, so they are kept
/// here. Codes and tokens are never stored.
struct AppleAccount: Codable, Equatable, Sendable {
    var userID: String
    var name: String
    var email: String?

    var hidesEmail: Bool { email?.lowercased().hasSuffix("@privaterelay.appleid.com") ?? false }

    /// First name, to call the person by.
    var givenName: String { name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? "" }

    func summary(english: Bool) -> String {
        let base = english ? "Signed in with Apple" : "Entrou com a Apple"
        guard let email else { return base }
        return "\(base) · \(hidesEmail ? (english ? "e-mail hidden by Apple" : "e-mail oculto pela Apple") : email)"
    }
}

protocol AppleAccountStoring: Sendable {
    func load() throws -> AppleAccount?
    func save(_ account: AppleAccount) throws
    func clear() throws
}

/// Keychain, this device only: the record does not travel in backups or iCloud Keychain.
struct KeychainAppleAccountStore: AppleAccountStoring {
    struct Failure: Error { let status: OSStatus }

    private var identity: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.heychomp.account", kSecAttrAccount as String: "apple"]
    }

    func load() throws -> AppleAccount? {
        var query = identity
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Failure(status: status) }
        return try JSONDecoder().decode(AppleAccount.self, from: data)
    }

    func save(_ account: AppleAccount) throws {
        let values: [String: Any] = [kSecValueData as String: try JSONEncoder().encode(account),
                                     kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(identity as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(identity.merging(values) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func clear() throws {
        let status = SecItemDelete(identity as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}
