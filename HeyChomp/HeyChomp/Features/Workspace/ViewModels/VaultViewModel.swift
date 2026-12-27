import AppKit
import Combine
import LocalAuthentication

/// O cofre na tela: fechado até a pessoa provar que é ela, e fechado de novo ao sair da página.
@MainActor
final class VaultViewModel: ObservableObject {
  static let shared = VaultViewModel(store: VaultStore())

  @Published private(set) var isOpen = false
  @Published private(set) var items: [VaultItem] = []
  @Published private(set) var problem: VaultError?
  @Published private(set) var copied: String?
  /// Senha à mostra, uma por vez.
  @Published var shown: String?
  private let store: VaultStore
  private let unlock: @MainActor (String) async -> Bool
  private var closing: Task<Void, Never>?
  static let openFor: Duration = .seconds(300)

  init(store: VaultStore, unlock: @escaping @MainActor (String) async -> Bool = VaultViewModel.system) {
    self.store = store; self.unlock = unlock
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.lock() } }
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.lock() } }
  }

  /// Touch ID, Apple Watch ou a senha do Mac.
  static func system(_ reason: String) async -> Bool { (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) == true }

  func open(_ en: Bool) async {
    guard !isOpen, await unlock(en ? "open your vault" : "abrir o seu cofre") else { return }
    do { items = try store.load(); problem = nil; isOpen = true; stayOpen() } catch { problem = error as? VaultError ?? .damaged }
  }

  func lock() { closing?.cancel(); isOpen = false; items = []; shown = nil }

  private func stayOpen() {
    closing?.cancel()
    closing = Task { [weak self] in try? await Task.sleep(for: Self.openFor); if !Task.isCancelled { self?.lock() } }
  }

  func addPassword(title: String, user: String, secret: String) -> Bool {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard isOpen, !title.isEmpty, !secret.isEmpty else { return false }
    return change(items + [VaultItem(kind: .password, title: title, detail: user.trimmingCharacters(in: .whitespacesAndNewlines), secret: secret, addedAt: .now)])
  }

  /// O original continua onde está: o cofre guarda uma cópia cifrada.
  func addDocument(_ url: URL) -> Bool {
    guard isOpen else { return false }
    let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
    let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
    guard size <= VaultStore.maxDocument else { problem = .tooBig; return false }
    guard let data = try? Data(contentsOf: url) else { problem = .disk; return false }
    let item = VaultItem(kind: .document, title: url.deletingPathExtension().lastPathComponent, detail: url.lastPathComponent, size: data.count, addedAt: .now)
    do { try store.add(document: data, id: item.id) } catch { problem = error as? VaultError ?? .disk; return false }
    if change(items + [item]) { return true }
    store.remove(document: item.id); return false
  }

  /// Uma cópia aberta sai do cofre: a pessoa escolhe onde.
  func export(_ item: VaultItem, to url: URL) -> Bool {
    guard isOpen, let data = try? store.document(item.id) else { problem = .damaged; return false }
    do { try data.write(to: url, options: [.atomic]); return true } catch { problem = .disk; return false }
  }

  func remove(_ item: VaultItem) { if change(items.filter { $0.id != item.id }), item.kind == .document { store.remove(document: item.id) } }

  /// Marcada como secreta, para históricos de cópia não guardarem, e apagada em um minuto se ninguém copiou outra coisa.
  func copy(_ item: VaultItem, to board: NSPasteboard = .general, clearsAfter: Duration = .seconds(60)) {
    guard isOpen, let secret = item.secret else { return }
    board.clearContents(); board.setString(secret, forType: .string); board.setString("", forType: .init("org.nspasteboard.ConcealedType"))
    copied = item.id
    let mark = board.changeCount
    Task { [weak self] in
      try? await Task.sleep(for: clearsAfter)
      if board.changeCount == mark { board.clearContents() }
      if self?.copied == item.id { self?.copied = nil }
    }
  }

  private func change(_ new: [VaultItem]) -> Bool {
    do { try store.save(new); items = new; problem = nil; stayOpen(); return true } catch { problem = error as? VaultError ?? .disk; return false }
  }
}
