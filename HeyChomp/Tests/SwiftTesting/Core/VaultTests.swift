import AppKit
import Foundation
import Testing

extension LogicTests {
  @Suite(.serialized) @MainActor struct VaultTests {
    private final class Keys: KeychainStore, @unchecked Sendable {
      private let lock = NSLock(); private var data: [String: Data] = [:]
      func read(service: String, account: String) -> Data? { lock.withLock { data[service + account] } }
      func write(_ value: Data, service: String, account: String) throws { lock.withLock { data[service + account] = value } }
      func delete(service: String, account: String) throws { _ = lock.withLock { data.removeValue(forKey: service + account) } }
    }
    private final class Answers: @unchecked Sendable {
      private let lock = NSLock(); private var list: [(ActionRequest, AccessEntry.Answer)] = []
      func withLock<T>(_ work: (inout [(ActionRequest, AccessEntry.Answer)]) -> T) -> T { lock.withLock { work(&list) } }
    }
    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("cofre-" + UUID().uuidString, isDirectory: true) }

    @Test("Cofre · no disco não há senha nem nome em texto, e outro Mac sem a chave não abre") func sealed() throws {
      let folder = folder(), keys = Keys(); defer { try? FileManager.default.removeItem(at: folder) }
      let store = VaultStore(folder: folder, keys: keys)
      #expect(try store.load().isEmpty)
      let item = VaultItem(kind: .password, title: "Banco Azul", detail: "ana@exemplo.com", secret: "segredo-123", addedAt: .now)
      try store.save([item]); try store.add(document: Data("passaporte AB123".utf8), id: "doc")
      for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
        let raw = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        #expect(!raw.contains("segredo") && !raw.contains("Azul") && !raw.contains("passaporte"))
      }
      let read = try store.load(), document = try store.document("doc")
      #expect(read == [item] && document == Data("passaporte AB123".utf8))
      // Sem a chave, nunca nasce outra por cima do que já existe.
      let other = VaultStore(folder: folder, keys: Keys())
      #expect(throws: VaultError.noKey) { try other.load() }
      #expect(throws: VaultError.noKey) { try other.save([]) }
      #expect(try store.load() == [item])
    }

    @Test("Cofre · arquivo trocado ou estragado no disco não passa por bom") func swapped() throws {
      let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
      let store = VaultStore(folder: folder, keys: Keys())
      try store.save([]); try store.add(document: Data("a".utf8), id: "a"); try store.add(document: Data("b".utf8), id: "b")
      try Data(contentsOf: folder.appendingPathComponent("a.dat")).write(to: folder.appendingPathComponent("b.dat"))
      #expect(throws: VaultError.damaged) { try store.document("b") }
      #expect(throws: VaultError.tooBig) { try store.add(document: Data(count: VaultStore.maxDocument + 1), id: "c") }
    }

    @Test("Cofre · só abre com a confirmação da pessoa, e trancado não guarda nem mostra nada") func locks() async throws {
      let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
      var yes = false
      let vault = VaultViewModel(store: VaultStore(folder: folder, keys: Keys())) { _ in yes }
      await vault.open(false)
      #expect(!vault.isOpen && !vault.addPassword(title: "Banco", user: "", secret: "x"))
      yes = true; await vault.open(false)
      #expect(vault.isOpen && vault.addPassword(title: " Banco ", user: "ana", secret: "segredo") && !vault.addPassword(title: " ", user: "", secret: "x"))
      let source = folder.appendingPathComponent("contrato.pdf"); try Data("pdf".utf8).write(to: source)
      #expect(vault.addDocument(source) && vault.items.map(\.title) == ["Banco", "contrato"])
      let board = NSPasteboard(name: .init("cofre-teste-" + UUID().uuidString)); defer { board.releaseGlobally() }
      vault.copy(vault.items[0], to: board, clearsAfter: .milliseconds(50))
      #expect(board.string(forType: .string) == "segredo" && board.types?.contains(.init("org.nspasteboard.ConcealedType")) == true)
      try await Task.sleep(for: .milliseconds(300))
      #expect(board.string(forType: .string) == nil)
      let document = vault.items[1], out = folder.appendingPathComponent("saida.pdf")
      #expect(vault.export(document, to: out)); let saved = try Data(contentsOf: out)
      #expect(saved == Data("pdf".utf8))
      vault.shown = vault.items[0].id; vault.lock()
      #expect(!vault.isOpen && vault.items.isEmpty && vault.shown == nil && !vault.export(document, to: out))
      await vault.open(false); vault.remove(document)
      #expect(vault.items.count == 1 && !FileManager.default.fileExists(atPath: folder.appendingPathComponent(document.id + ".dat").path))
    }

    @Test("Acessos · o portão registra quem pediu e a resposta, e gasto nunca passa sem pergunta") func log() async throws {
      let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
      let log = AccessLog(url: folder.appendingPathComponent("acessos.json"))
      let box = Answers()
      let gate = ActionGate(policy: SimpleActionPolicy(), state: GateState(levels: ["ada": .readAllowed], standingGrants: [], completedKeys: []), now: { .now }, onAnswer: { request, answer in box.withLock { $0.append((request, answer)) } })
      func request(_ tool: String, _ kind: ActionKind, _ key: String) -> ActionRequest {
        ActionRequest(agent: AgentRef(role: .ada, id: "ada"), tool: tool, kind: kind, target: "", summary: tool, idempotencyKey: key, userInitiated: false, background: false, requestedAt: .now)
      }
      #expect(await gate.check(request("read_file", .read, "1")) == .allow)
      let write = request("write_file", .write, "2"), buy = request("buy", .spend, "3")
      #expect(await gate.check(write) == .ask); #expect(box.withLock { $0.count } == 1)
      await gate.answer(write, allow: true, always: false)
      #expect(await gate.check(buy) == .ask); await gate.answer(buy, allow: false, always: false)
      for (request, answer) in box.withLock({ $0 }) { log.add(request, answer) }
      #expect(log.entries.map(\.answer) == [.denied, .person, .standing] && log.today() == 3)
      try await Task.sleep(for: .milliseconds(700))
      #expect(AccessLog(url: folder.appendingPathComponent("acessos.json")).entries == log.entries)
    }
  }
}
