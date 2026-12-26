import Foundation
import Network
import Security

/// O par: um Mac e um iPhone que dividem uma chave sorteada no Mac e passada pela câmera.
/// A chave nunca sai dos dois Keychains.
struct LinkPairing: Codable, Equatable, Sendable {
    /// Também é o nome na rede local. Sorteado: não diz de quem é o aparelho.
    var id: String
    var key: Data
    var mac: String

    static func make(mac: String) -> LinkPairing? {
        var bytes = [UInt8](repeating: 0, count: 48)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return nil }
        return LinkPairing(id: bytes[32...].map { String(format: "%02x", $0) }.joined(), key: Data(bytes[..<32]), mac: mac)
    }

    private static let mark = "heychomp-link-2:"
    /// O que vai no código: a chave, o nome sorteado e o nome do Mac. Curto, para os pontos saírem grandes.
    var code: String { Self.mark + (key + Self.bytes(id) + Data(mac.prefix(24).utf8)).base64EncodedString() }

    init(id: String, key: Data, mac: String) { self.id = id; self.key = key; self.mac = mac }

    init?(code: String) {
        guard code.count < 400, code.hasPrefix(Self.mark), let data = Data(base64Encoded: String(code.dropFirst(Self.mark.count))), data.count >= 48,
              let mac = String(data: data.dropFirst(48), encoding: .utf8) else { return nil }
        self.init(id: data.dropFirst(32).prefix(16).map { String(format: "%02x", $0) }.joined(), key: Data(data.prefix(32)), mac: mac)
    }

    private static func bytes(_ hex: String) -> Data {
        let digits = hex.compactMap(\.hexDigitValue)
        return Data(stride(from: 0, to: digits.count - 1, by: 2).map { UInt8(digits[$0] * 16 + digits[$0 + 1]) })
    }
}

/// O que o iPhone manda. Sem `health`, a saúde fica como estava no Mac; um quadro vazio apaga.
struct LinkRequest: Codable, Sendable {
    var version = 1
    var device: String
    var health: HealthSnapshot?
    /// A última vez que a pessoa andou ou ficou de pé. Só vai com a saúde ligada.
    var movedAt: Date?
}

struct LinkReply: Codable, Sendable {
    var version = 1
    var mac: String
    var usage: MacUsage?
    var tookHealth = false
}

enum LinkError: Error, Equatable { case unreachable, refused, tooLarge, unreadable }

/// Rede local, com TLS e chave combinada: sem a chave do QR, ninguém completa a conexão.
enum DeviceLink {
    static let service = "_heychomp._tcp"
    static let largest = 8 * 1024 * 1024

    static func parameters(_ pairing: LinkPairing) -> NWParameters {
        let tls = NWProtocolTLS.Options(), options = tls.securityProtocolOptions
        func dispatch(_ data: Data) -> __DispatchData { data.withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData }
        sec_protocol_options_add_pre_shared_key(options, dispatch(pairing.key), dispatch(Data(pairing.id.utf8)))
        sec_protocol_options_append_tls_ciphersuite(options, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 8
        let value = NWParameters(tls: tls, tcp: tcp)
        // Só a rede em que os dois estão: nunca pela internet do celular.
        value.prohibitedInterfaceTypes = [.cellular]
        // Perto um do outro, falam direto pelo rádio, como no AirDrop, mesmo sem Wi-Fi em comum.
        value.includePeerToPeer = true
        return value
    }

    /// Um pedido, uma resposta, e a conexão fecha.
    static func ask(_ request: LinkRequest, pairing: LinkPairing, at endpoint: NWEndpoint? = nil, timeout: Duration = .seconds(15)) async throws -> LinkReply {
        let wire = LinkWire(NWConnection(to: endpoint ?? .service(name: pairing.id, type: service, domain: "local.", interface: nil), using: parameters(pairing)))
        let watchdog = Task { try await Task.sleep(for: timeout); wire.cancel() }
        defer { watchdog.cancel(); wire.cancel() }
        return try await withTaskCancellationHandler {
            try await wire.open()
            try await wire.send(JSONEncoder().encode(request))
            guard let reply = try? JSONDecoder().decode(LinkReply.self, from: try await wire.receive()) else { throw LinkError.unreadable }
            return reply
        } onCancel: { wire.cancel() }
    }
}

/// Mensagens inteiras sobre a conexão: quatro bytes de tamanho e o conteúdo.
final class LinkWire: Sendable {
    private let connection: NWConnection
    private static let queue = DispatchQueue(label: "heychomp.link")

    init(_ connection: NWConnection) { self.connection = connection }

    func open() async throws {
        let once = Once()
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: if once.first() { done.resume() }
                // Chave errada: o TLS recusa.
                case .waiting(.tls), .failed(.tls): if once.first() { done.resume(throwing: LinkError.refused) }
                case .failed, .cancelled: if once.first() { done.resume(throwing: LinkError.unreachable) }
                default: break
                }
            }
            connection.start(queue: Self.queue)
        }
    }

    func send(_ data: Data) async throws {
        guard data.count <= DeviceLink.largest else { throw LinkError.tooLarge }
        var whole = withUnsafeBytes(of: UInt32(data.count).bigEndian) { Data($0) }
        whole.append(data)
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            connection.send(content: whole, completion: .contentProcessed { error in
                if error == nil { done.resume() } else { done.resume(throwing: LinkError.unreachable) }
            })
        }
    }

    func receive() async throws -> Data {
        let size = try await take(4).reduce(0) { $0 << 8 | Int($1) }
        guard size > 0, size <= DeviceLink.largest else { throw LinkError.tooLarge }
        return try await take(size)
    }

    private func take(_ count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { done in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, _ in
                if let data, data.count == count { done.resume(returning: data) } else { done.resume(throwing: LinkError.unreachable) }
            }
        }
    }

    func cancel() { connection.cancel() }
}

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var used = false
    func first() -> Bool { lock.withLock { defer { used = true }; return !used } }
}

/// O lado do Mac: espera o iPhone na rede local e responde.
final class LinkServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "heychomp.link.server")
    private var open = 0
    private let answer: @Sendable (LinkRequest) async -> LinkReply?

    init(_ pairing: LinkPairing, answer: @escaping @Sendable (LinkRequest) async -> LinkReply?) throws {
        self.answer = answer
        listener = try NWListener(using: DeviceLink.parameters(pairing))
        listener.service = NWListener.Service(name: pairing.id, type: DeviceLink.service)
    }

    /// Volta com a porta, ou `nil` se o sistema não deixou esperar conexões.
    func start() async -> NWEndpoint.Port? {
        let once = Once()
        return await withCheckedContinuation { done in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready: if once.first() { done.resume(returning: listener.port) }
                case .failed, .cancelled: if once.first() { done.resume(returning: nil) }
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] in self?.serve($0) }
            listener.start(queue: queue)
        }
    }

    func stop() { listener.cancel() }

    private func serve(_ connection: NWConnection) {
        // Na fila do `listener`: poucos de cada vez, para um aparelho da rede não ocupar o Mac.
        guard open < 4 else { connection.cancel(); return }
        open += 1
        let wire = LinkWire(connection), answer = answer
        Task {
            let watchdog = Task { try await Task.sleep(for: .seconds(20)); wire.cancel() }
            do {
                try await wire.open()
                if let request = try? JSONDecoder().decode(LinkRequest.self, from: try await wire.receive()), let reply = await answer(request) {
                    try await wire.send(JSONEncoder().encode(reply))
                    // Espera o iPhone fechar: cancelar agora cortaria a resposta no meio.
                    _ = try? await wire.receive()
                }
            } catch {}
            watchdog.cancel(); wire.cancel()
            queue.async { self.open -= 1 }
        }
    }
}

/// O par no Keychain, só neste aparelho.
enum LinkKeychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.heychomp.link", kSecAttrAccount as String: "pairing"]
    }

    static func load() -> LinkPairing? {
        var item: CFTypeRef?
        let ask = query.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(ask as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(LinkPairing.self, from: data)
    }

    static func save(_ pairing: LinkPairing) -> Bool {
        guard let data = try? JSONEncoder().encode(pairing), clear() else { return false }
        let item = query.merging([kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func clear() -> Bool { [errSecSuccess, errSecItemNotFound].contains(SecItemDelete(query as CFDictionary)) }
}
