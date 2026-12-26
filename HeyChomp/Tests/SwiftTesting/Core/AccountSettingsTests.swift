import AuthenticationServices
import Foundation
import Testing

extension LogicTests {
    @Suite(.tags(.interactions)) struct AccountSettingsTests {
        @Test("G35.01 legal links: only a complete https address becomes a link")
        func legalAddress() {
            #expect(LegalDocument.publicPage("") == nil)
            #expect(LegalDocument.publicPage("https://") == nil)
            #expect(LegalDocument.publicPage("http://example.com/privacy") == nil)
            #expect(LegalDocument.publicPage("example.com/privacy") == nil)
            #expect(LegalDocument.publicPage(" https://example.com/privacy \n")?.absoluteString == "https://example.com/privacy")
        }

        @Test("G35.02 initials: one word gives two letters, more words give first and last")
        func initials() {
            #expect(PersonInitials.text("Alex") == "AL")
            #expect(PersonInitials.text("ana maria lima") == "AL")
            #expect(PersonInitials.text("É") == "É")
            #expect(PersonInitials.text("  ") == nil)
            #expect(MacAccount.firstName("Ana Maria Lima") == "Ana" && MacAccount.firstName("  ").isEmpty)
        }

        @Test("G35.03 export: a private zip with every saved file and personal preference, replacing an older one, and nothing to export is an error")
        func export() throws {
            let files = FileManager.default
            let root = files.temporaryDirectory.appendingPathComponent("account-export-\(UUID().uuidString)")
            defer { try? files.removeItem(at: root) }
            let source = root.appendingPathComponent("HeyChomp"), out = root.appendingPathComponent("out")
            let zip = out.appendingPathComponent("data.zip")
            try files.createDirectory(at: source.appendingPathComponent("Chat"), withIntermediateDirectories: true)
            try files.createDirectory(at: out, withIntermediateDirectories: true)
            try Data("{\"id\":1}".utf8).write(to: source.appendingPathComponent("Chat/history.json"))
            try Data("[]".utf8).write(to: source.appendingPathComponent("files.json"))
            try Data("old".utf8).write(to: zip)

            let suite = FileManager.default.temporaryDirectory.path + "/HeyChompTests-account-export-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            defaults.set(Data("[\"oi\"]".utf8), forKey: "heychomp.conversation.context")
            defaults.set("Alex", forKey: "companion.userName")
            defaults.set(["evento": Date(timeIntervalSince1970: 0)], forKey: "calendar.snoozedEventKeys")
            defaults.set(true, forKey: "island.setting")

            try PersonalDataExport.write(to: zip, from: source, defaults: defaults)

            let mode = try files.attributesOfItem(atPath: zip.path)[.posixPermissions] as? Int
            #expect(mode == 0o600)
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-xk", zip.path, root.appendingPathComponent("read").path]
            try unzip.run(); unzip.waitUntilExit()
            #expect(unzip.terminationStatus == 0)
            let read = root.appendingPathComponent("read/HeyChomp")
            #expect(try Data(contentsOf: read.appendingPathComponent("Chat/history.json")) == Data("{\"id\":1}".utf8))
            #expect(try Data(contentsOf: read.appendingPathComponent("files.json")) == Data("[]".utf8))
            #expect(try files.contentsOfDirectory(atPath: out.path) == ["data.zip"])
            let saved = read.appendingPathComponent("Preferences")
            #expect(try Set(files.contentsOfDirectory(atPath: saved.path)) == ["heychomp.conversation.context.json", "companion.userName.json", "calendar.snoozedEventKeys.json"])
            #expect(try Data(contentsOf: saved.appendingPathComponent("heychomp.conversation.context.json")) == Data("[\"oi\"]".utf8))
            for name in try files.contentsOfDirectory(atPath: saved.path) {
                #expect(throws: Never.self) { try JSONSerialization.jsonObject(with: Data(contentsOf: saved.appendingPathComponent(name)), options: .fragmentsAllowed) }
            }

            let empty = try #require(UserDefaults(suiteName: suite + ".empty"))
            #expect(throws: PersonalDataExport.Failure.self) {
                try PersonalDataExport.write(to: zip, from: root.appendingPathComponent("missing"), defaults: empty)
            }
        }

        @Test("G35.04 sign in: name and e-mail survive later logins, and nothing is offered before setup")
        @MainActor func signIn() {
            let fixture = AccountFixture(signedIn: false)
            let model = fixture.model()
            #expect(model.signIn(.init(userID: "u1", name: "Alex Lima", email: "x@privaterelay.appleid.com", code: "c")))
            #expect(model.signIn(.init(userID: "u1")))
            #expect(fixture.store.value == AppleAccount(userID: "u1", name: "Alex Lima", email: "x@privaterelay.appleid.com"))
            #expect(model.account?.summary(english: false) == "Entrou com a Apple · e-mail oculto pela Apple")
            #expect(model.signIn(.init(userID: "u2")))
            #expect(model.account == AppleAccount(userID: "u2", name: "", email: nil))
            model.signOut()
            #expect(model.account == nil && fixture.store.value == nil && !fixture.log.contains("erase"))

            #expect(!AppleSignInSetup.isReady)
            let off = AccountFixture(signedIn: true).model(available: false)
            #expect(off.account == nil && !off.signIn(.init(userID: "u1")))
        }

        @Test("G35.12 sign in: closing Apple's sheet is not an error, a failure is, and a login clears both")
        @MainActor func signInOutcome() {
            let model = AccountFixture(signedIn: false).model(), asks = model.signInNote(english: false)
            #expect(!model.finishSignIn(.failure(ASAuthorizationError(.failed))) && model.issue == .signIn && !model.signInCancelled)
            #expect(!model.finishSignIn(.failure(ASAuthorizationError(.canceled))) && model.issue == nil && model.signInCancelled)
            #expect(Set([asks, model.signInNote(english: false), AccountViewModel.Issue.signIn.message(english: false)]).count == 3)
            #expect(model.signIn(.init(userID: "u1", name: "Alex Lima")) && !model.signInCancelled && model.signInNote(english: false) == asks)
            #expect(model.account?.givenName == "Alex" && AppleAccount(userID: "u", name: " ").givenName.isEmpty)
        }

        @Test("G35.05 typed confirmation: only the exact word unlocks deletion")
        @MainActor func typedConfirmation() {
            #expect(AccountViewModel.confirms(" APAGAR ", english: false))
            #expect(AccountViewModel.confirms("DELETE", english: true))
            for typed in ["", "apagar", "APAGA", "APAGAR TUDO", "DELETE"] { #expect(!AccountViewModel.confirms(typed, english: false)) }
        }

        @Test("G35.06 delete: confirms with Apple, erases, revokes, then forgets the account")
        @MainActor func deletion() async {
            let fixture = AccountFixture(signedIn: true), model = fixture.model()
            await model.delete()
            #expect(fixture.log == ["confirm u1", "erase", "revoke code", "clear"])
            #expect(model.account == nil && model.deletion == .deleted && model.issue == nil && !model.isDeleting)
        }

        @Test("G35.07 delete: closing Apple's sheet, another account or a failed erase leave the account whole")
        @MainActor func deletionStops() async {
            let cancelled = AccountFixture(signedIn: true); cancelled.confirmation = .failure(CancellationError())
            let refused = AccountFixture(signedIn: true); refused.confirmation = .failure(URLError(.unknown))
            let other = AccountFixture(signedIn: true); other.confirmation = .success(.init(userID: "u2", code: "code"))
            let locked = AccountFixture(signedIn: true); locked.eraseFails = true
            for (fixture, issue) in [(cancelled, nil), (refused, .confirmation), (other, .differentAccount), (locked, .erase)] as [(AccountFixture, AccountViewModel.Issue?)] {
                let model = fixture.model()
                await model.delete()
                #expect(model.issue == issue)
                #expect(model.account != nil && fixture.store.value != nil && model.deletion == nil && !model.isDeleting)
                #expect(!fixture.log.contains("revoke code"))
            }
        }

        @Test("G35.08 delete: when revoking fails the data still goes and the person is told how to finish")
        @MainActor func revocationFails() async {
            let offline = AccountFixture(signedIn: true); offline.revokeFails = true
            let noCode = AccountFixture(signedIn: true); noCode.confirmation = .success(.init(userID: "u1"))
            for fixture in [offline, noCode] {
                let model = fixture.model()
                await model.delete()
                #expect(fixture.log.contains("erase") && model.account == nil && fixture.store.value == nil)
                #expect(model.deletion == .deletedWithoutRevoking)
                #expect(model.deletion?.message(english: false) != nil)
            }
        }

        @Test("G35.09 a login revoked in Apple's settings signs out here and keeps the data")
        @MainActor func revokedElsewhere() async {
            let fixture = AccountFixture(signedIn: true), model = fixture.model()
            await model.refresh()
            #expect(model.account != nil)
            fixture.authorized = false
            await model.refresh()
            #expect(model.account == nil && fixture.log == ["clear"])
        }

        @Test("G35.10 eraser: waits for the mark, spares settings, and only a start removes the mark")
        @MainActor func eraser() async throws {
            let files = FileManager.default, id = UUID().uuidString
            let folder = files.temporaryDirectory.appendingPathComponent("account-erase-\(id)")
            let suite = FileManager.default.temporaryDirectory.path + "/HeyChompTests-account-erase-\(id)", legacy = suite + ".legacy"
            let defaults = try #require(UserDefaults(suiteName: suite))
            defer {
                try? files.removeItem(at: folder)
                defaults.removePersistentDomain(forName: suite); defaults.removePersistentDomain(forName: legacy)
            }
            let eraser = PersonalDataEraser(defaults: defaults, directory: folder, legacyDomain: legacy)
            func fill() throws {
                try files.createDirectory(at: folder.appendingPathComponent("Chat"), withIntermediateDirectories: true)
                try Data("[]".utf8).write(to: folder.appendingPathComponent("Chat/history.json"))
                for key in PersonalData.preferenceKeys { defaults.set("x", forKey: key) }
            }
            try fill()
            defaults.set(1.5, forKey: "input.pointer.acceleration.savedOriginal")
            defaults.setPersistentDomain(["companion.userName": "Alex", "island.tools": ["Files"]], forName: legacy)

            eraser.runIfPending(finishing: true)
            #expect(files.fileExists(atPath: folder.path) && defaults.string(forKey: "companion.userName") == "x")

            let credentials = AccountCredentials()
            let engineKeys = AccountEngineKeys()
            try await eraser.schedule(credentials: credentials, engineKeys: engineKeys)
            #expect(engineKeys.removed == ProvidersViewModel.keyProviders)
            #expect(await credentials.cleared)
            eraser.runIfPending(finishing: false)
            #expect(!files.fileExists(atPath: folder.path) && eraser.isPending)

            // A screen writes its copy back while the app is quitting; the next start removes it.
            try fill()
            eraser.runIfPending(finishing: true)
            #expect(!files.fileExists(atPath: folder.path) && !eraser.isPending)
            for key in PersonalData.preferenceKeys { #expect(defaults.object(forKey: key) == nil) }
            #expect(defaults.double(forKey: "input.pointer.acceleration.savedOriginal") == 1.5)
            #expect(defaults.persistentDomain(forName: legacy)?.keys.sorted() == ["island.tools"])
        }

        @Test("G35.11 revocation request: posts only the app id and the code, as JSON")
        func revocationRequest() throws {
            let endpoint = try #require(URL(string: "https://example.com/revoke"))
            let request = try AppleLoginRevoker.request(to: endpoint, client: "com.heychomp.ios", code: "c1")
            #expect(request.httpMethod == "POST" && request.url == endpoint)
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
            #expect(try JSONDecoder().decode([String: String].self, from: #require(request.httpBody)) == ["client": "com.heychomp.ios", "code": "c1"])
        }
    }
}

private actor AccountCredentials: AdaGitHubCredentialStoring {
    private(set) var cleared = false
    func load() -> String? { nil }
    func save(_ token: String) {}
    func clear() { cleared = true }
}

/// Stands in for Apple, the Keychain and the function, and records the order of the steps.
@MainActor
private final class AccountFixture {
    final class Store: AppleAccountStoring, @unchecked Sendable {
        var value: AppleAccount?
        var onClear: (() -> Void)?
        func load() -> AppleAccount? { value }
        func save(_ account: AppleAccount) { value = account }
        func clear() { value = nil; onClear?() }
    }
    final class Authorizer: AppleAuthorizing {
        unowned let fixture: AccountFixture
        init(_ fixture: AccountFixture) { self.fixture = fixture }
        func confirm(userID: String) async throws -> AppleAuthorization {
            fixture.log.append("confirm \(userID)")
            return try fixture.confirmation.get()
        }
        func isStillAuthorized(userID: String) async -> Bool { fixture.authorized }
    }
    struct Revoker: AppleLoginRevoking {
        let run: @MainActor @Sendable (String) throws -> Void
        func revoke(code: String) async throws { try await run(code) }
    }

    let store = Store()
    var log: [String] = []
    var confirmation: Result<AppleAuthorization, Error> = .success(.init(userID: "u1", code: "code"))
    var authorized = true, eraseFails = false, revokeFails = false

    init(signedIn: Bool) {
        if signedIn { store.value = AppleAccount(userID: "u1", name: "Alex", email: nil) }
        store.onClear = { [unowned self] in MainActor.assumeIsolated { log.append("clear") } }
    }

    func model(available: Bool = true) -> AccountViewModel {
        AccountViewModel(isAvailable: available, store: store, authorizer: Authorizer(self), revoker: Revoker { [unowned self] code in
            log.append("revoke \(code)")
            if revokeFails { throw URLError(.notConnectedToInternet) }
        }, erase: { [unowned self] in
            log.append("erase")
            if eraseFails { throw CocoaError(.fileWriteNoPermission) }
        })
    }
}

private final class AccountEngineKeys: EngineSecretsWriting, @unchecked Sendable {
    private let lock = NSLock()
    private var _removed: Set<ProviderID> = []
    var removed: Set<ProviderID> { lock.withLock { _removed } }
    func hasKey(for provider: ProviderID) -> Bool { !removed.contains(provider) }
    func save(_ key: String, for provider: ProviderID) throws {}
    func remove(for provider: ProviderID) throws { lock.withLock { _ = _removed.insert(provider) } }
}
