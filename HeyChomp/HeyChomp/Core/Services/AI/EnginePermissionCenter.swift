import Combine
import Foundation

/// Pedidos de permissão do motor à espera do usuário. O gerador de chat pergunta aqui e o
/// cartão da conversa responde.
@MainActor final class EnginePermissionCenter: ObservableObject {
  static let shared = EnginePermissionCenter()

  @Published private(set) var pending: [ActionRequest] = []
  /// As conversas abertas na janela, onde o cartão já aparece: o projeto do grupo, ou vazio para a equipe em particular.
  var onScreen: Set<String> = []
  private var waiters: [String: [CheckedContinuation<(allow: Bool, always: Bool), Never>]] = [:]

  /// Mostra o cartão e espera a resposta. O mesmo pedido feito duas vezes usa um cartão só.
  func ask(_ request: ActionRequest) async -> (allow: Bool, always: Bool) {
    await withCheckedContinuation { continuation in
      let key = request.idempotencyKey
      waiters[key, default: []].append(continuation)
      if !pending.contains(where: { $0.idempotencyKey == key }) { pending.append(request) }
    }
  }

  /// Resposta do usuário. Gasto nunca vira permissão permanente.
  func answer(_ key: String, allow: Bool, always: Bool) {
    let isSpend = pending.first { $0.idempotencyKey == key }?.kind == .spend
    resolve(key, (allow, allow && always && !isSpend))
  }

  /// O pedido deixou de valer (prazo vencido ou turno encerrado): o cartão some como negado.
  func expire(_ key: String) {
    resolve(key, (false, false))
  }

  private func resolve(_ key: String, _ answer: (allow: Bool, always: Bool)) {
    pending.removeAll { $0.idempotencyKey == key }
    for waiter in waiters.removeValue(forKey: key) ?? [] { waiter.resume(returning: answer) }
  }
}
