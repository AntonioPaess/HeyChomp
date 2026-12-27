import CloudKit
import Foundation

extension CloudProblem: LocalizedError {
    var errorDescription: String? { self == .offline ? "iCloud: offline" : "iCloud" }
}

/// Um item guardado: o conteúdo e a marca da versão que o iCloud conhece.
struct CloudItem: Codable, Equatable, Sendable { var body: Data; var tag: Data }

struct CloudNews: Sendable {
    var items: [String: CloudItem] = [:]
    var removed: [String] = []
    var token: Data?
    /// A lista inteira, e não só o que mudou.
    var isWhole = false
}

enum CloudProblem: Error, Equatable, Sendable {
    case noAccount, full, offline, other
    /// A pessoa apagou o que estava no iCloud, por outro aparelho ou pelos Ajustes.
    case erased
    /// Outro aparelho salvou antes: ler de novo e juntar.
    case conflict
}

protocol CloudStore: Sendable {
    /// Quem está no iCloud deste aparelho, em um código que só vale para este app.
    func account() async throws -> String
    func changes(since token: Data?) async throws -> CloudNews
    /// Tudo ou nada. Devolve a marca nova de cada item.
    func save(_ items: [String: CloudItem], removing: [String]) async throws -> [String: Data]
    func erase() async throws
}

/// O que o Mac tem a dizer a um iPhone com o app fechado.
enum CloudRing: String, CaseIterable, Sendable {
    case answer = "Aviso-resposta", permit = "Aviso-permissao"
    fileprivate var zone: CKRecordZone.ID { CKRecordZone.ID(zoneName: rawValue) }
    /// Texto fixo: nada da conversa passa pelo aviso.
    func words(_ en: Bool) -> (title: String, body: String) {
        switch self {
        case .answer: en ? ("Your Mac answered", "Open to read it.") : ("Seu Mac respondeu", "Abra para ler.")
        case .permit: en ? ("Your Mac needs you", "Someone on the team asked for permission.") : ("Seu Mac precisa de você", "Alguém da equipe pediu permissão.")
        }
    }
    fileprivate func name(_ en: Bool) -> String { rawValue + (en ? "-en" : "-pt") }
}

/// A área privada da pessoa no iCloud. O conteúdo vai cifrado pelo próprio CloudKit; nós não temos acesso.
struct PrivateCloud: CloudStore {
    static let container = "iCloud.com.heychomp"
    private static let kind = "Item", field = "body"
    static let projects = "HeyChomp", asks = "Pedidos", talks = "Conversas"
    private let zone: CKRecordZone.ID
    init(zone: String = Self.projects) { self.zone = CKRecordZone.ID(zoneName: zone) }
    private var database: CKDatabase { CKContainer(identifier: Self.container).privateCloudDatabase }

    /// Sem a permissão na assinatura, o CloudKit derruba o app em vez de devolver um erro.
    static var isAvailable: Bool {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return false }
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        return (SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-container-identifiers" as CFString, nil) as? [String])?.contains(container) == true
        #elseif targetEnvironment(simulator)
        return false
        #else
        return true
        #endif
    }

    func account() async throws -> String {
        try await translating {
            let box = CKContainer(identifier: Self.container)
            guard try await box.accountStatus() == .available else { throw CloudProblem.noAccount }
            return try await box.userRecordID().recordName
        }
    }

    func changes(since saved: Data?) async throws -> CloudNews {
        var token = saved.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }
        var news = CloudNews(isWhole: token == nil)
        do {
            var more = true
            while more {
                let page = try await database.recordZoneChanges(inZoneWith: zone, since: token)
                for (id, result) in page.modificationResultsByID {
                    let record = try result.get().record
                    guard let body = record.encryptedValues[Self.field] as? Data else { continue }
                    news.items[id.recordName] = CloudItem(body: body, tag: Self.tag(record)); news.removed.removeAll { $0 == id.recordName }
                }
                for gone in page.deletions { news.items[gone.recordID.recordName] = nil; news.removed.append(gone.recordID.recordName) }
                token = page.changeToken; more = page.moreComing
            }
        } catch let error as CKError where error.code == .changeTokenExpired && saved != nil {
            return try await changes(since: nil)
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            guard saved == nil else { throw CloudProblem.erased }
            _ = try await translating { try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zone)], deleting: []).saveResults[zone]?.get() }
            return CloudNews(isWhole: true)
        } catch { throw Self.translate(error) }
        news.token = token.flatMap { try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) }
        return news
    }

    func save(_ items: [String: CloudItem], removing: [String]) async throws -> [String: Data] {
        let records = items.map { name, item in
            let record = Self.record(item.tag) ?? CKRecord(recordType: Self.kind, recordID: CKRecord.ID(recordName: name, zoneID: zone))
            record.encryptedValues[Self.field] = item.body
            return record
        }
        return try await translating {
            let result = try await database.modifyRecords(saving: records, deleting: removing.map { CKRecord.ID(recordName: $0, zoneID: zone) }, savePolicy: .ifServerRecordUnchanged, atomically: true)
            // Em um envio atômico, todos falham juntos: vale o motivo de verdade, não o "os outros falharam".
            let failures = result.saveResults.values.compactMap { if case .failure(let error) = $0 { error } else { nil } } + result.deleteResults.values.compactMap { if case .failure(let error) = $0 { error } else { nil } }
            if let cause = failures.first(where: { ($0 as? CKError)?.code != .batchRequestFailed }) ?? failures.first { throw cause }
            return try Dictionary(uniqueKeysWithValues: result.saveResults.map { ($0.key.recordName, Self.tag(try $0.value.get())) })
        }
    }

    /// Tudo o que o app tem no iCloud da pessoa: projetos, pedidos e conversas.
    func erase() async throws {
        for zone in ([Self.projects, Self.asks, Self.talks] + CloudRing.allCases.map(\.rawValue)).map({ CKRecordZone.ID(zoneName: $0) }) {
            do { _ = try await database.modifyRecordZones(saving: [], deleting: [zone]).deleteResults[zone]?.get() }
            catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {}
            catch { throw Self.translate(error) }
        }
    }

    // MARK: Avisos

    /// No Mac: regrava o único item da campainha, e a Apple avisa os outros aparelhos da pessoa.
    static func ring(_ ring: CloudRing) async throws {
        let database = CKContainer(identifier: container).privateCloudDatabase
        func press() async throws {
            let id = CKRecord.ID(recordName: "aviso", zoneID: ring.zone), record = CKRecord(recordType: kind, recordID: id)
            record.encryptedValues[field] = Data(UUID().uuidString.utf8)
            _ = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys).saveResults[id]?.get()
        }
        do {
            do { try await press() } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
                _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: ring.zone)], deleting: []).saveResults[ring.zone]?.get()
                try await press()
            }
        } catch { throw translate(error) }
    }

    /// No iPhone: pede à Apple para avisar quando a campainha tocar, no idioma do app.
    static func listen(english: Bool) async throws {
        let database = CKContainer(identifier: container).privateCloudDatabase
        do {
            for result in try await database.modifyRecordZones(saving: CloudRing.allCases.map { CKRecordZone(zoneID: $0.zone) }, deleting: []).saveResults.values { _ = try result.get() }
            let wanted = CloudRing.allCases.map { ring in
                let subscription = CKRecordZoneSubscription(zoneID: ring.zone, subscriptionID: ring.name(english)), info = CKSubscription.NotificationInfo(), words = ring.words(english)
                info.title = words.title; info.alertBody = words.body; info.soundName = "default"
                // Acorda o app para já deixar a resposta na conversa.
                info.shouldSendContentAvailable = true
                subscription.notificationInfo = info
                return subscription
            }
            // Apagar uma assinatura que não existe falha só nela.
            for result in try await database.modifySubscriptions(saving: wanted, deleting: CloudRing.allCases.map { $0.name(!english) }).saveResults.values { _ = try result.get() }
        } catch { throw translate(error) }
    }

    static func stopListening() async {
        _ = try? await CKContainer(identifier: container).privateCloudDatabase.modifySubscriptions(saving: [], deleting: CloudRing.allCases.flatMap { [$0.name(true), $0.name(false)] })
    }

    private static func tag(_ record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder); coder.finishEncoding()
        return coder.encodedData
    }
    private static func record(_ tag: Data) -> CKRecord? {
        guard !tag.isEmpty, let coder = try? NSKeyedUnarchiver(forReadingFrom: tag) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }

    private func translating<Value>(_ work: () async throws -> Value) async throws -> Value { do { return try await work() } catch { throw Self.translate(error) } }
    static func translate(_ error: any Error) -> CloudProblem {
        if let known = error as? CloudProblem { return known }
        guard let error = error as? CKError else { return .other }
        switch error.code {
        case .notAuthenticated, .accountTemporarilyUnavailable, .managedAccountRestricted: return .noAccount
        case .quotaExceeded: return .full
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy, .serverResponseLost: return .offline
        case .serverRecordChanged, .unknownItem: return .conflict
        case .zoneNotFound, .userDeletedZone: return .erased
        case .partialFailure: return error.partialErrorsByItemID?.values.map { translate($0) }.first { $0 != .other } ?? .other
        default: return .other
        }
    }
}
