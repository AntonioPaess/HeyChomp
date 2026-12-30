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

/// O que o Mac tem a dizer a um iPhone com o app fechado: quem respondeu ou precisa da pessoa.
struct CloudRing: Hashable, Sendable {
    /// Só os nomes da equipe, que são iguais para todo mundo, aparecem no aviso que passa pela Apple.
    /// O nome de um bot ou projeto é da pessoa: o app o escreve depois, no próprio iPhone.
    enum Who: String, CaseIterable, Sendable { case chomp, rita, ada, gantt, elinor, toni, team, bot, project }
    var who: Who, needs = false
    static let all = Who.allCases.flatMap { [CloudRing(who: $0), CloudRing(who: $0, needs: true)] }

    init(who: Who, needs: Bool = false) { self.who = who; self.needs = needs }
    init(_ ask: CloudAsk, needs: Bool = false) {
        self.init(who: ask.bot != nil ? .bot : ask.talk == CloudLine.team ? .team : ask.agent.flatMap(Who.init(rawValue:)) ?? .project, needs: needs)
    }

    init(bot: String?, agent: String?, needs: Bool = false) { self.init(who: bot != nil ? .bot : agent.flatMap(Who.init(rawValue:)) ?? .bot, needs: needs) }

    func words(_ en: Bool) -> (title: String, body: String) {
        let name = switch who {
        case .team: en ? "The team" : "A equipe"
        case .bot: en ? "Your bot" : "Seu bot"
        case .project: en ? "Your project" : "Seu projeto"
        default: who.rawValue.capitalized
        }
        return Self.words(name, needs: needs, en)
    }
    static func words(_ name: String, needs: Bool, _ en: Bool) -> (title: String, body: String) {
        if needs { return en ? ("\(name) needs you", "There's a permission to answer.") : ("\(name) precisa de você", "Há uma permissão para responder.") }
        return en ? ("\(name) answered you", "Open to read it.") : ("\(name) te respondeu", "Abra para ler.")
    }

    var place: String { "Aviso-\(who.rawValue)-\(needs ? "permissao" : "resposta")" }
    fileprivate var zone: CKRecordZone.ID { CKRecordZone.ID(zoneName: place) }
    fileprivate func name(_ en: Bool) -> String { place + (en ? "-en" : "-pt") }
    /// Só acorda o iPhone para o widget e a conversa acompanharem; a pessoa não vê nem ouve nada.
    fileprivate static let quiet = CKRecordZone.ID(zoneName: "Aviso-andamento"), quietName = "Aviso-andamento", quietPush = "Aviso-andamento-2"
    /// As da 187, que não diziam quem.
    fileprivate static let old = ["Aviso-resposta", "Aviso-permissao"]
}

/// A área privada da pessoa no iCloud. O conteúdo vai cifrado pelo próprio CloudKit; nós não temos acesso.
struct PrivateCloud: CloudStore {
    static let container = "iCloud.com.heychomp"
    private static let kind = "Item", field = "body"
    static let projects = "HeyChomp", asks = "Pedidos", talks = "Conversas", life = "Vida"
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

    /// Tudo o que o app tem no iCloud da pessoa: projetos, pedidos, conversas, finanças, diário e foco.
    func erase() async throws {
        let zones = ([Self.projects, Self.asks, Self.talks, Self.life] + CloudRing.all.map(\.place) + CloudRing.old + [CloudRing.quietName]).map { CKRecordZone.ID(zoneName: $0) }
        try await Self.erase(zones, delete: { _ = try await database.modifyRecordZones(saving: [], deleting: [$0]).deleteResults[$0]?.get() },
                             status: { try await CKContainer(identifier: Self.container).accountStatus() })
    }

    /// `noAccount` libera apagar o aparelho sem o iCloud. Por isso só sai daqui quando o próprio iCloud diz que
    /// não há conta: indisponível, restrita ou sem resposta é uma falha, e nada some.
    static func erase(_ zones: [CKRecordZone.ID], delete: (CKRecordZone.ID) async throws -> Void, status: () async throws -> CKAccountStatus) async throws {
        for zone in zones {
            do { try await delete(zone) }
            catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {}
            catch {
                let problem = Self.translate(error)
                guard problem == .noAccount else { throw problem }
                let account: CKAccountStatus
                do { account = try await status() } catch { throw Self.translate(error) == .offline ? CloudProblem.offline : .other }
                throw account == .noAccount ? CloudProblem.noAccount : .other
            }
        }
    }

    // MARK: Avisos

    /// No Mac: regrava o único item da campainha, e a Apple avisa os outros aparelhos da pessoa.
    static func ring(_ ring: CloudRing) async throws { try await press(ring.zone) }
    static func nudge() async throws { try await press(CloudRing.quiet) }
    private static func press(_ zone: CKRecordZone.ID) async throws {
        let database = CKContainer(identifier: container).privateCloudDatabase
        func press() async throws {
            let id = CKRecord.ID(recordName: "aviso", zoneID: zone), record = CKRecord(recordType: kind, recordID: id)
            record.encryptedValues[field] = Data(UUID().uuidString.utf8)
            _ = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys).saveResults[id]?.get()
        }
        do {
            do { try await press() } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
                _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zone)], deleting: []).saveResults[zone]?.get()
                try await press()
            }
        } catch { throw translate(error) }
    }

    /// No iPhone: pede à Apple para avisar quando a campainha tocar, no idioma do app.
    static func listen(english: Bool) async throws {
        let database = CKContainer(identifier: container).privateCloudDatabase
        _ = try? await database.modifyRecordZones(saving: [], deleting: CloudRing.old.map { CKRecordZone.ID(zoneName: $0) })
        do {
            for result in try await database.modifyRecordZones(saving: (CloudRing.all.map(\.zone) + [CloudRing.quiet]).map { CKRecordZone(zoneID: $0) }, deleting: []).saveResults.values { _ = try result.get() }
            var wanted = CloudRing.all.map { ring in
                let subscription = CKRecordZoneSubscription(zoneID: ring.zone, subscriptionID: ring.name(english)), info = CKSubscription.NotificationInfo(), words = ring.words(english)
                info.title = words.title; info.alertBody = words.body; info.soundName = "default"
                // Acorda o app para já deixar a resposta na conversa.
                info.shouldSendContentAvailable = true
                subscription.notificationInfo = info
                return subscription
            }
            let quiet = CKRecordZoneSubscription(zoneID: CloudRing.quiet, subscriptionID: CloudRing.quietPush), silent = CKSubscription.NotificationInfo()
            silent.shouldSendContentAvailable = true
            // Sem texto, som nem número, o iCloud manda em prioridade baixa, e o iOS pode segurar o aviso até a
            // pessoa abrir o app. O número no ícone é zerado assim que o app acorda.
            silent.shouldBadge = true
            quiet.notificationInfo = silent
            wanted.append(quiet)
            // Apagar uma assinatura que não existe falha só nela.
            for result in try await database.modifySubscriptions(saving: wanted, deleting: CloudRing.all.map { $0.name(!english) } + [CloudRing.quietName]).saveResults.values { _ = try result.get() }
        } catch { throw translate(error) }
    }

    static func stopListening() async {
        _ = try? await CKContainer(identifier: container).privateCloudDatabase.modifySubscriptions(saving: [], deleting: CloudRing.all.flatMap { [$0.name(true), $0.name(false)] } + [CloudRing.quietName, CloudRing.quietPush])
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
