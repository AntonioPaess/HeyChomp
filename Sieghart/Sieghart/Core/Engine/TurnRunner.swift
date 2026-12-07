import Foundation

/// Eventos do turno para a interface. Todo turno termina com exatamente um
/// `.finished` ou `.failed`.
enum EngineEvent: Codable, Sendable, Equatable {
  case started(ModelRef)
  case text(String)
  case switched(from: ModelRef, to: ModelRef, cause: FailureCause)
  case waiting(reason: String, until: Date)
  case permission(ActionRequest)
  case finished(String, FinishVerdict)
  case failed(String)
}

/// Executa um turno: escolhe o modelo, repassa os eventos do driver, troca de modelo
/// em falha (com pacote de contexto se já houve trabalho), espera quando todos
/// descansam, passa ferramentas pela tomada e confere a conclusão.
actor TurnRunner {
  static let maxContinuations = 2
  /// Esperas seguidas sem modelo pronto antes de desistir (protege contra um `sleep`
  /// que volta cedo e um relógio parado).
  static let maxWaits = 8

  private let drivers: [ProviderID: any ProviderDriver]
  private let gate: ActionGate
  private let judge: (any FinishJudge)?
  private let clock: @Sendable () -> Date
  private let sleep: @Sendable (Duration) async -> Void
  private let contextWindow: @Sendable (ModelRef) -> Int
  private(set) var ledger: RestLedger
  private var permissionWaiters: [String: CheckedContinuation<(allow: Bool, always: Bool), Never>] = [:]

  init(
    drivers: [ProviderID: any ProviderDriver], gate: ActionGate, judge: (any FinishJudge)?,
    clock: @Sendable @escaping () -> Date, sleep: @Sendable @escaping (Duration) async -> Void,
    contextWindow: @Sendable @escaping (ModelRef) -> Int = { _ in 32_768 },
    ledger: RestLedger = RestLedger()
  ) {
    self.drivers = drivers
    self.gate = gate
    self.judge = judge
    self.clock = clock
    self.sleep = sleep
    self.contextWindow = contextWindow
    self.ledger = ledger
  }

  nonisolated func run(
    _ request: RouteRequest, plan: FallbackPlan, transcript: [TranscriptEntry],
    instructions: String = "", workingDirectory: String? = nil
  ) -> AsyncStream<EngineEvent> {
    AsyncStream { continuation in
      let task = Task {
        let terminal = await self.execute(
          request, plan: plan, transcript: transcript, instructions: instructions,
          workingDirectory: workingDirectory, emit: { _ = continuation.yield($0) })
        continuation.yield(terminal)
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  /// Resposta do usuário ao cartão de permissão da chave `key`.
  func respond(_ key: String, allow: Bool, always: Bool) async {
    permissionWaiters.removeValue(forKey: key)?.resume(returning: (allow, always))
  }

  // MARK: Turn

  private enum Pick {
    case model(ModelRef)
    case stop(String)
  }

  private enum Attempt {
    case finished(String)
    /// `unconfirmed`: ferramentas liberadas sem `stepCompleted` correspondente.
    case failed(ProviderFailure, produced: Bool, unconfirmed: [ActionRequest])
    case cancelled
  }

  private static let cancelledMessage = "Turno cancelado."

  /// Devolve o evento final; os demais saem por `emit`.
  private func execute(
    _ request: RouteRequest, plan: FallbackPlan, transcript: [TranscriptEntry],
    instructions: String, workingDirectory: String?, emit: @Sendable (EngineEvent) -> Void
  ) async -> EngineEvent {
    var current: ModelRef
    switch await pickModel(plan, emit: emit) {
    case .model(let model): current = model
    case .stop(let message): return .failed(message)
    }
    emit(.started(current))

    var input = DriverTurnInput(
      model: current, instructions: instructions, handoff: nil, userText: request.text,
      workingDirectory: workingDirectory)
    var steps: [CompletedStep] = []
    var switches = 0
    var continuations = 0
    var producedInTurn = false
    var lastAnswer: String?
    let maxSwitches = 2 * plan.order.count

    while true {
      if Task.isCancelled { return .failed(Self.cancelledMessage) }
      switch await attempt(input, steps: &steps, emit: emit) {
      case .cancelled:
        return .failed(Self.cancelledMessage)

      case .finished(let text):
        producedInTurn = true
        lastAnswer = text
        ledger.recordSuccess(current)
        guard let judge else { return .finished(text, .done) }
        let result = await FinishCheck.run(
          request: request.text, answer: text, steps: steps, judge: judge)
        if Task.isCancelled { return .failed(Self.cancelledMessage) }
        guard result.verdict == .continue, continuations < Self.maxContinuations else {
          return .finished(text, result.verdict)
        }
        continuations += 1
        input = DriverTurnInput(
          model: current, instructions: instructions, handoff: nil,
          userText: "Continue: \(result.missing ?? "")", workingDirectory: workingDirectory)

      case .failed(let failure, let produced, let unconfirmed):
        if produced { producedInTurn = true }
        guard failure.cause.switchesModel else {
          return .failed("\(Self.name(current)) parou (\(failure.cause.rawValue)): \(failure.message)")
        }
        ledger.record(failure, for: current, now: clock())
        guard switches < maxSwitches else {
          return .failed("Muitas trocas de modelo neste turno. Tente de novo mais tarde.")
        }
        switches += 1
        // Liberada sem confirmação: pode ter rodado. Repetição fica negada e o
        // reserva recebe o passo como "em dúvida".
        for request in unconfirmed {
          await gate.markCompleted(request.idempotencyKey)
          steps.append(
            CompletedStep(
              tool: request.tool,
              summary:
                "\(request.tool) — pode ter sido executado (sem confirmação); confira o estado antes de continuar",
              idempotencyKey: request.idempotencyKey, hadEffect: true))
        }
        var next = plan.modelAfterFailure(of: current, ledger: ledger, now: clock())
        if next == nil {
          switch await pickModel(plan, emit: emit) {
          case .model(let model): next = model
          case .stop(let message): return .failed(message)
          }
        }
        guard let next else { return .failed(Self.cancelledMessage) }
        if next != current { emit(.switched(from: current, to: next, cause: failure.cause)) }
        emit(.started(next))
        if producedInTurn || !steps.isEmpty || continuations > 0 {
          var summary = "Pedido original: \(request.text)"
          if let lastAnswer { summary += "\nÚltima resposta: \(lastAnswer)" }
          input.handoff = HandoffPack.build(
            HandoffInput(
              summary: summary, entries: transcript, openPlan: [], changedFiles: [], commands: [],
              steps: steps, interrupted: (current, failure),
              targetContextTokens: contextWindow(next)))
        }
        // Sem texto nem passo, o reserva recebe o mesmo pedido (com o pacote que já havia).
        input.model = next
        current = next
      }
    }
  }

  private func attempt(
    _ input: DriverTurnInput, steps: inout [CompletedStep], emit: @Sendable (EngineEvent) -> Void
  ) async -> Attempt {
    guard let driver = drivers[input.model.provider] else {
      return .failed(
        ProviderFailure(
          cause: .startFailure, message: "Sem driver para \(input.model.provider.rawValue).",
          resetsAt: nil),
        produced: false, unconfirmed: [])
    }
    var produced = false
    var unconfirmed: [ActionRequest] = []
    for await event in driver.run(input) {
      if Task.isCancelled { return .cancelled }
      switch event {
      case .text(let text):
        produced = true
        emit(.text(text))
      case .toolRequest(let request):
        if await handleTool(request, driver: driver, emit: emit) {
          produced = true
          unconfirmed.removeAll { $0.idempotencyKey == request.idempotencyKey }
          unconfirmed.append(request)
        }
      case .stepCompleted(let step):
        produced = true
        steps.append(step)
        unconfirmed.removeAll { $0.idempotencyKey == step.idempotencyKey }
        if step.hadEffect { await gate.markCompleted(step.idempotencyKey) }
      case .finished(let text):
        return .finished(text)
      case .failed(let failure):
        return .failed(failure, produced: produced, unconfirmed: unconfirmed)
      }
    }
    if Task.isCancelled { return .cancelled }
    return .failed(
      ProviderFailure(cause: .unknown, message: "O modelo encerrou sem concluir o turno.", resetsAt: nil),
      produced: produced, unconfirmed: unconfirmed)
  }

  /// Devolve se a ferramenta foi liberada.
  private func handleTool(
    _ request: ActionRequest, driver: any ProviderDriver, emit: @Sendable (EngineEvent) -> Void
  ) async -> Bool {
    let key = request.idempotencyKey
    switch await gate.check(request) {
    case .allow:
      await driver.toolResult(key, allowed: true)
      return true
    case .deny:
      await driver.toolResult(key, allowed: false)
      return false
    case .ask:
      let answer = await waitForAnswer(request, emit: emit)
      await gate.answer(request, allow: answer.allow, always: answer.always)
      await driver.toolResult(key, allowed: answer.allow)
      return answer.allow
    }
  }

  private func waitForAnswer(
    _ request: ActionRequest, emit: @Sendable (EngineEvent) -> Void
  ) async -> (allow: Bool, always: Bool) {
    let key = request.idempotencyKey
    if Task.isCancelled { return (false, false) }
    return await withTaskCancellationHandler {
      await withCheckedContinuation { (continuation: CheckedContinuation<(allow: Bool, always: Bool), Never>) in
        // Um cartão antigo com a mesma chave vira "negado".
        permissionWaiters.updateValue(continuation, forKey: key)?.resume(returning: (false, false))
        emit(.permission(request))
      }
    } onCancel: {
      Task { await self.respond(key, allow: false, always: false) }
    }
  }

  /// Modelo pronto do plano; se todos descansam, avisa e espera o primeiro voltar.
  private func pickModel(_ plan: FallbackPlan, emit: @Sendable (EngineEvent) -> Void) async -> Pick {
    var waits = 0
    while true {
      if Task.isCancelled { return .stop(Self.cancelledMessage) }
      let now = clock()
      if let model = plan.modelForNewTurn(ledger: ledger, now: now) { return .model(model) }
      guard let until = ledger.earliestReturn(in: plan.order, now: now), until < .distantFuture else {
        return .stop(
          "Nenhum modelo disponível: é preciso fazer login de novo no provedor. Entre na conta e tente outra vez.")
      }
      guard waits < Self.maxWaits else {
        return .stop("Os modelos continuam em descanso. Tente de novo mais tarde.")
      }
      waits += 1
      emit(.waiting(reason: "Todos os modelos deste pedido estão em descanso.", until: until))
      await sleep(.seconds(max(0, until.timeIntervalSince(now))))
    }
  }

  private static func name(_ model: ModelRef) -> String {
    "\(model.provider.rawValue)/\(model.model)"
  }
}
