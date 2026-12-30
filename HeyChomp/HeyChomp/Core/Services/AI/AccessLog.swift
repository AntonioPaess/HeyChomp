import Combine
import Foundation

/// Uma decisão de permissão: quem pediu, o quê e o que aconteceu.
struct AccessEntry: Codable, Equatable, Identifiable, Sendable {
  enum Answer: String, Codable, Sendable { case person, standing, denied }
  var id = UUID().uuidString
  var date: Date
  var agent: String
  var tool: String
  var kind: ActionKind
  /// O resumo do cartão, já sem segredos.
  var summary: String
  var answer: Answer
}

/// Últimos acessos da equipe, neste Mac. Todo pedido com efeito passa pelo portão de permissões, e é de lá que vem.
@MainActor
final class AccessLog: ObservableObject {
  static let shared = AccessLog(url: PersonalData.directory.appendingPathComponent("Engine/acessos.json"))
  static let limit = 400

  @Published private(set) var entries: [AccessEntry] = []
  private let url: URL
  private var saving: Task<Void, Never>?

  init(url: URL) {
    self.url = url
    entries = (try? JSONDecoder().decode([AccessEntry].self, from: Data(contentsOf: url))) ?? []
  }

  func add(_ request: ActionRequest, _ answer: AccessEntry.Answer) {
    // Quem lê dez arquivos seguidos não apaga a história do dia: a mesma ferramenta em sequência vira uma linha.
    let entry = AccessEntry(date: request.requestedAt, agent: request.agent.id, tool: request.tool, kind: request.kind, summary: String(SecretRedactor.redact(request.summary).prefix(160)), answer: answer)
    if answer == .standing, let last = entries.first, last.agent == entry.agent, last.tool == entry.tool, last.answer == .standing, entry.date.timeIntervalSince(last.date) < 60 { entries[0] = entry }
    else { entries.insert(entry, at: 0) }
    entries = Array(entries.prefix(Self.limit))
    save()
  }

  func clear() { entries = []; save() }

  func today(_ now: Date = .now) -> Int { entries.filter { Calendar.current.isDate($0.date, inSameDayAs: now) }.count }

  private func save() {
    saving?.cancel()
    let entries = entries, url = url
    saving = Task.detached(priority: .utility) {
      try? await Task.sleep(for: .milliseconds(300))
      guard !Task.isCancelled else { return }
      try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? JSONEncoder().encode(entries).write(to: url, options: [.atomic])
    }
  }
}
