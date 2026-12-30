import Foundation

/// Eventos do turno para a interface. Todo turno termina com exatamente um
/// `.finished` ou `.failed`.
/// Só o nome da ferramenta e o colega chamado: nada do pedido nem do conteúdo.
struct ToolUse: Codable, Sendable, Equatable {
  var name: String
  var agent: String? = nil
}

enum EngineEvent: Codable, Sendable, Equatable {
  case started(ModelRef)
  case text(String)
  case switched(from: ModelRef, to: ModelRef, cause: FailureCause)
  case waiting(reason: String, until: Date)
  case permission(ActionRequest)
  /// Ferramenta negada sem resposta do usuário (cartão em segundo plano que expirou).
  case denied(ActionRequest, reason: String)
  /// O que o modelo consumiu, quando informa. Pode vir mais de uma vez no turno.
  case spent(ModelRef, TurnSpend)
  /// Ferramenta que começou a rodar; `agent` é o colega chamado. `nil`: voltou a pensar.
  case tool(ToolUse?)
  /// Cada passo, com o arquivo ou o comando já sem segredos: só para a tela.
  /// O nome verdadeiro do modelo em uso, quando a IA diz.
  case model(ModelRef)
  case step(WorkStep)
  case stepEnded(String, failed: Bool)
  case finished(String, FinishVerdict)
  case failed(String)
}

/// Executa um turno: escolhe o modelo, repassa os eventos do driver, troca de modelo
/// em falha (com pacote de contexto se já houve trabalho), espera quando todos
/// descansam, passa ferramentas pela tomada e confere a conclusão.
actor TurnRunner {
  static let maxContinuations = 2
  static var stayedPrivate: String { tr("O pedido não foi para outro modelo.", "The request did not go to another model.") }
  /// Esperas seguidas sem modelo pronto antes de desistir (protege contra um `sleep`
  /// que volta cedo e um relógio parado).
  static let maxWaits = 8
  /// Espera antes da nova tentativa curta no mesmo modelo (rede, timeout, falha ao iniciar).
  static let shortRetryDelay: Duration = .seconds(3)
  static var expiredReason: String { tr("O pedido expirou: ninguém respondeu ao cartão em 30 min.", "The request expired: nobody answered the card in 30 min.") }
  static var abandonedReason: String { tr("O pedido foi abandonado antes da resposta.", "The request was abandoned before an answer.") }
  static let defaultIdleTimeout: Duration = .seconds(300)

  private let drivers: [ProviderID: any ProviderDriver]
  private let gate: ActionGate
  private let judge: (any FinishJudge)?
  private let clock: @Sendable () -> Date
  private let sleep: @Sendable (Duration) async -> Void
  private let contextWindow: @Sendable (ModelRef) -> Int
  /// Silêncio máximo do driver entre eventos antes de a tentativa virar `.timeout`.
  private let idleTimeout: Duration
  /// Leitura de uso para a troca preventiva no início do turno.
  private let usage: GatedUsage?
  /// Fuso da hora mostrada no texto de espera.
  private let timeZone: TimeZone
  private let tools: (any ToolProvider)?
  private let screenShared: (@Sendable (ProviderID) -> Void)?
  private let drill: LimitDrill?
  private(set) var ledger: RestLedger
  private var permissionWaiters: [String: Waiter] = [:]
  private var nextWaiterToken: UInt64 = 0

  private struct PermissionAnswer: Sendable {
    var allow: Bool
    var always: Bool
    var expired: Bool
  }

  private struct Waiter {
    var token: UInt64
    var continuation: CheckedContinuation<PermissionAnswer, Never>
    /// Prazo do cartão de pedido em segundo plano.
    var timer: Task<Void, Never>?

    func resume(_ answer: PermissionAnswer) {
      timer?.cancel()
      continuation.resume(returning: answer)
    }
  }

  init(
    drivers: [ProviderID: any ProviderDriver], gate: ActionGate, judge: (any FinishJudge)?,
    clock: @Sendable @escaping () -> Date, sleep: @Sendable @escaping (Duration) async -> Void,
    contextWindow: @Sendable @escaping (ModelRef) -> Int = { _ in 32_768 },
    ledger: RestLedger = RestLedger(), idleTimeout: Duration = TurnRunner.defaultIdleTimeout,
    usage: GatedUsage? = nil, timeZone: TimeZone = .current,
    tools: (any ToolProvider)? = nil,
    screenShared: (@Sendable (ProviderID) -> Void)? = nil, drill: LimitDrill? = nil
  ) {
    self.drivers = drivers
    self.gate = gate
    self.judge = judge
    self.clock = clock
    self.sleep = sleep
    self.contextWindow = contextWindow
    self.ledger = ledger
    self.idleTimeout = idleTimeout
    self.usage = usage
    self.timeZone = timeZone
    self.tools = tools
    self.screenShared = screenShared
    self.drill = drill
  }

  nonisolated func run(
    _ request: RouteRequest, plan: FallbackPlan, transcript: [TranscriptEntry],
    instructions: String = "", workingDirectory: String? = nil, conversationID: String? = nil
  ) -> AsyncStream<EngineEvent> {
    AsyncStream { continuation in
      let task = Task {
        let scope = ToolScope()
        let terminal = await self.execute(
          request, plan: plan, transcript: transcript, instructions: instructions,
          workingDirectory: workingDirectory, conversationID: conversationID, scope: scope,
          emit: { _ = continuation.yield($0) })
        await self.closeTools(scope)
        continuation.yield(terminal)
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  /// Resposta do usuário ao cartão de permissão da chave `key`.
  func respond(_ key: String, allow: Bool, always: Bool) async {
    permissionWaiters.removeValue(forKey: key)?.resume(
      PermissionAnswer(allow: allow, always: always, expired: false))
  }

  /// Fim do descanso manual de um modelo (por exemplo, depois de entrar de novo na conta).
  func release(_ model: ModelRef) {
    ledger.release(model)
  }

  private func expirePermission(_ key: String, token: UInt64) {
    guard permissionWaiters[key]?.token == token else { return }
    permissionWaiters.removeValue(forKey: key)?.resume(
      PermissionAnswer(allow: false, always: false, expired: true))
  }

  // MARK: Turn

  private enum Pick {
    case model(ModelRef)
    case stop(String)
  }

  private enum Attempt {
    /// `unconfirmed`: ferramentas liberadas sem `stepCompleted` correspondente.
    case finished(String, unconfirmed: [ActionRequest])
    case failed(ProviderFailure, produced: Bool, unconfirmed: [ActionRequest])
    case cancelled
  }

  private static let cancelledMessage = "Turno cancelado."

  /// Devolve o evento final; os demais saem por `emit`.
  private func execute(
    _ request: RouteRequest, plan: FallbackPlan, transcript: [TranscriptEntry],
    instructions: String, workingDirectory: String?, conversationID: String?, scope: ToolScope,
    emit: @Sendable @escaping (EngineEvent) -> Void
  ) async -> EngineEvent {
    var current: ModelRef
    // Uso lido só na fronteira do turno; as trocas dentro do turno seguem o registro.
    let snapshot = await readUsage(plan.order)
    if plan.exclusive {
      // Escolha privada: tenta mesmo em descanso, em vez de esperar calado ou trocar.
      current = plan.primary
    } else {
      switch await pickModel(plan, usage: snapshot, emit: emit) {
      case .model(let model): current = model
      case .stop(let message): return .failed(message)
      }
    }
    emit(.started(current))

    // Passos das ferramentas do turno chegam por aqui e entram em `steps` após cada tentativa.
    let toolSteps = StepBox()
    let activity = ToolActivity()
    let currentProvider = ProviderBox()
    let session = await makeToolSession(
      request, transcript: transcript, toolSteps: toolSteps, activity: activity,
      currentProvider: currentProvider, scope: scope, emit: emit)
    scope.session = session
    var input = DriverTurnInput(
      model: current, agent: request.agent, instructions: instructions, handoff: nil,
      userText: request.text, attached: request.attached, workingDirectory: workingDirectory, tools: session,
      history: window(transcript, for: current), conversationID: conversationID)
    var steps: [CompletedStep] = []
    var switches = 0
    var continuations = 0
    var producedInTurn = false
    var lastAnswer: String?
    /// O pedido e as respostas deste turno, quando ele continua.
    var asked = request.text
    var followed: [TranscriptEntry] = []
    /// Modelos que já tiveram a nova tentativa curta neste turno.
    var retried: Set<ModelRef> = []
    let maxSwitches = 2 * plan.order.count

    while true {
      if Task.isCancelled { return .failed(Self.cancelledMessage) }
      currentProvider.set(current.provider)
      activity.reset()
      var written = ""
      let result = await attempt(input, steps: &steps, written: &written, activity: activity, emit: emit)
      // Ferramenta ainda rodando quando o driver parou: pode ter efeito.
      let toolRunning = activity.busy
      let drained = toolSteps.drain()
      steps += drained
      // Efeito feito pela sessão de ferramentas conta como trabalho: sem repetir no mesmo modelo.
      let sessionEffect = drained.contains { $0.hadEffect }
      if sessionEffect { producedInTurn = true }
      switch result {
      case .cancelled:
        return .failed(Self.cancelledMessage)

      case .finished(let text, let unconfirmed):
        producedInTurn = true
        lastAnswer = text
        // Liberada sem confirmação: a continuação não pode repeti-la.
        await settleUnconfirmed(unconfirmed, steps: &steps)
        ledger.recordSuccess(current)
        guard let judge, judge.checks(request, model: current, answer: text, steps: steps) else { return .finished(text, .done) }
        let result = await FinishCheck.run(
          request: request.text, answer: text, steps: steps, judge: judge, after: current,
          spent: { emit(.spent($0, $1)) })
        if Task.isCancelled { return .failed(Self.cancelledMessage) }
        guard result.verdict == .continue, continuations < Self.maxContinuations else {
          // Tentou de novo e ainda falta: a pessoa fica sabendo, em vez de ler um "terminei".
          if result.verdict == .continue, let missing = result.missing {
            return .finished(text + "\n\n" + tr("Conferi, e ainda falta: \(missing)", "I checked, and this is still missing: \(missing)"), .continue)
          }
          return .finished(text, result.verdict)
        }
        continuations += 1
        // Quem continua precisa saber o que foi pedido e o que já fez, para não repetir.
        let done = steps.suffix(FinishCheck.maxSteps).map { "- \($0.tool): \($0.summary)" }.joined(separator: "\n")
        followed.append(TranscriptEntry(id: UUID().uuidString, role: "user", text: asked, date: clock()))
        followed.append(TranscriptEntry(id: UUID().uuidString, role: "assistant", text: done.isEmpty ? text : text + "\n\nPassos já feitos, não repita:\n" + done, date: clock()))
        asked = "Continue: \(result.missing ?? "")"
        input = DriverTurnInput(
          model: current, agent: request.agent,
          instructions: instructions + "\nVocê está terminando um pedido que ficou pela metade. No fim, responda com o resultado completo, porque só esta última resposta aparece para o usuário.",
          handoff: nil,
          userText: asked, workingDirectory: workingDirectory,
          tools: session, history: window(transcript + followed, for: current),
          conversationID: conversationID)

      case .failed(let failure, let driverProduced, let unconfirmed):
        let produced = driverProduced || sessionEffect || toolRunning
        if produced { producedInTurn = true }
        // Rede, timeout ou falha ao iniciar sem nada feito: uma nova tentativa curta no
        // mesmo modelo antes de trocar. Com texto ou passo, troca direto (sem repetir efeitos).
        if Self.retriesShortly(failure.cause), !produced, !retried.contains(current) {
          retried.insert(current)
          await sleep(Self.shortRetryDelay)
          continue
        }
        guard failure.cause.switchesModel else {
          return .failed("\(Self.name(current)) parou (\(failure.cause.rawValue)): \(failure.message)")
        }
        ledger.record(failure, for: current, now: clock())
        if plan.exclusive {
          return .failed(tr("\(Self.name(current)) não respondeu. \(failure.message) \(Self.stayedPrivate)", "\(Self.name(current)) didn't answer. \(failure.message) \(Self.stayedPrivate)"))
        }
        guard switches < maxSwitches else {
          return .failed(tr("Muitas trocas de modelo neste turno. Tente de novo mais tarde.", "Too many model switches for this request. Try again later."))
        }
        switches += 1
        await settleUnconfirmed(unconfirmed, steps: &steps)
        var next = plan.modelAfterFailure(of: current, ledger: ledger, now: clock())
        if next == nil, failure.cause == .contextLimit { return .failed(failure.message) }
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
              summary: summary, entries: transcript, openPlan: [], note: await tools?.workNote(), unfinished: written,
              changedFiles: steps.changedFiles, commands: steps.commands, steps: steps, interrupted: (current, failure),
              targetContextTokens: contextWindow(next)))
        }
        // Sem texto nem passo, o reserva recebe o mesmo pedido (com o pacote que já havia).
        input.model = next
        input.history = window(transcript + followed, for: next)
        current = next
      }
    }
  }

  /// Conversa que cabe na janela de contexto do modelo.
  private func window(_ transcript: [TranscriptEntry], for model: ModelRef) -> [TranscriptEntry] {
    ConversationWindow.recent(
      transcript, limitChars: ConversationWindow.limit(contextTokens: contextWindow(model)))
  }

  /// Passos gravados pelas ferramentas da sessão, à espera de entrar na lista do turno.
  private final class StepBox: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [CompletedStep] = []
    func append(_ step: CompletedStep) { lock.withLock { items.append(step) } }
    func drain() -> [CompletedStep] {
      lock.withLock {
        defer { items = [] }
        return items
      }
    }
  }

  /// Provedor do modelo da tentativa em andamento (lido pelas ferramentas da sessão).
  private final class ProviderBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: ProviderID?
    func set(_ provider: ProviderID) { lock.withLock { value = provider } }
    func get() -> ProviderID? { lock.withLock { value } }
  }

  /// Chamadas de ferramenta da sessão em andamento (cartão aberto ou executor lento):
  /// enquanto houver alguma, o prazo de silêncio do driver não corre.
  private final class ToolActivity: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var epoch = 0
    private var onChange: (@Sendable () -> Void)?
    var busy: Bool { lock.withLock { count > 0 } }
    func setHandler(_ handler: (@Sendable () -> Void)?) { lock.withLock { onChange = handler } }
    /// Tentativa nova: chamada presa da anterior não desliga o prazo de silêncio desta.
    func reset() {
      lock.withLock {
        count = 0
        epoch += 1
      }
    }
    /// Devolve a tentativa a que a chamada pertence, para `end`.
    func begin() -> Int {
      let (handler, current) = lock.withLock { () -> ((@Sendable () -> Void)?, Int) in
        count += 1
        return (onChange, epoch)
      }
      handler?()
      return current
    }
    func end(_ started: Int) {
      let handler = lock.withLock { () -> (@Sendable () -> Void)? in
        guard started == epoch else { return nil }
        count -= 1
        return onChange
      }
      handler?()
    }
  }

  /// Executor que avisa o prazo de silêncio enquanto uma ferramenta roda.
  private struct TrackedExecutor: ToolExecutor {
    let base: any ToolExecutor
    let activity: ToolActivity
    let emit: @Sendable (EngineEvent) -> Void
    func execute(
      _ name: String, arguments: [String: JSONValue], agent: AgentRef, userText: String
    ) async -> ToolOutcome {
      let started = activity.begin(), step = WorkStep(tool: name, arguments: arguments, id: UUID().uuidString)
      if let step { emit(.step(step)) }
      emit(.tool(ToolUse(name: name, agent: name == "ask_agent" ? arguments["agent"]?.plainText : nil)))
      defer {
        activity.end(started)
        if !activity.busy { emit(.tool(nil)) }
      }
      let outcome = await base.execute(name, arguments: arguments, agent: agent, userText: userText)
      if let step { emit(.stepEnded(step.id, failed: outcome.confirmed == false || outcome.clean == false)) }
      return outcome
    }
  }

  private func makeToolSession(
    _ request: RouteRequest, transcript: [TranscriptEntry], toolSteps: StepBox,
    activity: ToolActivity, currentProvider: ProviderBox, scope: ToolScope,
    emit: @Sendable @escaping (EngineEvent) -> Void
  ) async -> ToolSession? {
    guard let tools else { return nil }
    let specs = await tools.specs(for: request.agent)
    let gate = self.gate
    let screenShared = self.screenShared
    return ToolSession(
      turnID: UUID().uuidString, specs: specs, agent: request.agent, userText: request.text,
      history: transcript, executor: TrackedExecutor(base: tools.executor(for: request), activity: activity, emit: emit),
      authorize: { [weak self] action in
        guard let self else { return false }
        let started = activity.begin()
        defer { activity.end(started) }
        return await self.authorizeTool(action, scope: scope, emit: emit)
      },
      record: { step in
        toolSteps.append(step)
        if step.hadEffect { await gate.markCompleted(step.idempotencyKey) }
      },
      userInitiated: tools.userInitiated,
      currentProvider: { currentProvider.get() },
      screenShared: { screenShared?($0) })
  }

  /// Mesma tomada e mesmo cartão das ferramentas dos drivers. Devolve se foi liberada.
  private func authorizeTool(
    _ request: ActionRequest, scope: ToolScope? = nil, emit: @Sendable (EngineEvent) -> Void
  ) async -> Bool {
    switch await gate.check(request) {
    case .allow: return true
    case .deny: return false
    case .ask:
      // Mesmo ator de `closeTools`: ou o turno já fechou, ou a chave entra antes de ele fechar.
      if let scope {
        guard !scope.closed else {
          await gate.answer(request, allow: false, always: false)
          return false
        }
        scope.keys.insert(request.idempotencyKey)
      }
      let answer = await waitForAnswer(request, emit: emit)
      await gate.answer(request, allow: answer.allow, always: answer.always)
      if answer.expired {
        emit(.denied(request, reason: Self.expiredReason))
      } else if !answer.allow, Task.isCancelled || scope?.closed == true {
        // Quem pediu desistiu: o cartão sai da tela.
        emit(.denied(request, reason: Self.abandonedReason))
      }
      return answer.allow
    }
  }

  /// O que um turno deixa aberto nas ferramentas. Só este ator lê e escreve.
  private final class ToolScope: @unchecked Sendable {
    var session: ToolSession?
    var keys: Set<String> = []
    var closed = false
  }

  /// Fim do turno: a sessão não aceita mais chamadas e os cartões abertos viram "negado".
  private func closeTools(_ scope: ToolScope) async {
    scope.closed = true
    await scope.session?.close()
    for key in scope.keys { await respond(key, allow: false, always: false) }
  }

  /// Leitura de uso do início do turno. Cancelar o turno devolve `nil` na hora, sem esperar
  /// a leitura (que pode abrir um processo); a leitura solta termina sozinha no seu prazo.
  func readUsage(_ models: [ModelRef]) async -> [ModelRef: [UsageWindow]]? {
    guard let usage, !Task.isCancelled else { return nil }
    let slot = UsageSlot()
    return await withTaskCancellationHandler {
      await withCheckedContinuation { (continuation: CheckedContinuation<[ModelRef: [UsageWindow]]?, Never>) in
        slot.install(continuation)
        Task { slot.resolve(await usage.snapshot(for: models)) }
      }
    } onCancel: {
      slot.resolve(nil)
    }
  }

  /// Entrega o resultado uma única vez, venha ele da leitura ou do cancelamento.
  private final class UsageSlot: @unchecked Sendable {
    typealias Reading = [ModelRef: [UsageWindow]]?
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Reading, Never>?
    private var value: Reading = nil
    private var done = false

    func install(_ continuation: CheckedContinuation<Reading, Never>) {
      let finished = lock.withLock { () -> Bool in
        if done { return true }
        self.continuation = continuation
        return false
      }
      if finished { continuation.resume(returning: lock.withLock { value }) }
    }

    func resolve(_ reading: Reading) {
      let pending = lock.withLock { () -> CheckedContinuation<Reading, Never>? in
        guard !done else { return nil }
        done = true
        value = reading
        let pending = continuation
        continuation = nil
        return pending
      }
      pending?.resume(returning: reading)
    }
  }

  /// Ferramenta liberada sem confirmação pode ter rodado: a repetição fica negada
  /// (todo tipo, leitura inclusive) e o passo entra como "em dúvida".
  private func settleUnconfirmed(_ unconfirmed: [ActionRequest], steps: inout [CompletedStep]) async {
    for request in unconfirmed {
      await gate.markCompleted(request.idempotencyKey)
      steps.append(
        CompletedStep(
          tool: request.tool,
          summary:
            "\(request.tool) — pode ter sido executado (sem confirmação); confira o estado antes de continuar",
          idempotencyKey: request.idempotencyKey, hadEffect: true))
    }
  }

  private static func retriesShortly(_ cause: FailureCause) -> Bool {
    cause == .network || cause == .timeout || cause == .startFailure
  }

  private func attempt(
    _ input: DriverTurnInput, steps: inout [CompletedStep], written: inout String, activity: ToolActivity,
    emit: @Sendable (EngineEvent) -> Void
  ) async -> Attempt {
    guard let driver = drivers[input.model.provider] else {
      return .failed(
        ProviderFailure(
          cause: .startFailure, message: tr("Sem driver para \(input.model.provider.rawValue).", "No driver for \(input.model.provider.rawValue)."),
          resetsAt: nil),
        produced: false, unconfirmed: [])
    }
    if let failure = drill?.take(now: clock()) { return .failed(failure, produced: false, unconfirmed: []) }
    var produced = false
    var unconfirmed: [ActionRequest] = []
    // Eventos do driver e avisos de silêncio chegam pelo mesmo canal. A guarda só corre
    // enquanto se espera o próximo evento (não durante o cartão de permissão).
    let (ticks, sink) = AsyncStream<Tick>.makeStream(bufferingPolicy: .unbounded)
    let events = driver.run(input)
    let forward = Task {
      for await event in events { sink.yield(.event(event)) }
      sink.yield(.end)
    }
    var watchdog: Task<Void, Never>?
    // Início e fim de chamada de ferramenta reiniciam a espera (o prazo só corre sem chamada).
    activity.setHandler { sink.yield(.event(.activity)) }
    // Sair da tentativa abandona o stream do driver (o driver encerra o processo).
    defer {
      activity.setHandler(nil)
      watchdog?.cancel()
      forward.cancel()
      sink.finish()
    }
    var generation: UInt64 = 0
    var iterator = ticks.makeAsyncIterator()
    while true {
      generation += 1
      let current = generation
      let sleep = self.sleep
      let idle = idleTimeout
      if !activity.busy {
        watchdog = Task {
          await sleep(idle)
          if !Task.isCancelled { sink.yield(.idle(current)) }
        }
      }
      let tick = await iterator.next()
      watchdog?.cancel()
      watchdog = nil
      if Task.isCancelled { return .cancelled }
      let event: DriverEvent
      switch tick {
      case nil, .end?:
        return .failed(
          ProviderFailure(cause: .unknown, message: "O modelo encerrou sem concluir o turno.", resetsAt: nil),
          produced: produced, unconfirmed: unconfirmed)
      case .idle(let stamp)?:
        guard stamp == current else { continue }
        return .failed(
          ProviderFailure(
            cause: .timeout,
            message: "O modelo ficou \(idle.components.seconds) s sem responder.", resetsAt: nil),
          produced: produced, unconfirmed: unconfirmed)
      case .event(let next)?:
        event = next
      }
      switch event {
      case .activity:
        // Só prova que o driver está vivo: o laço reinicia o prazo de silêncio.
        continue
      case .step(let step):
        emit(.step(step))
        continue
      case .model(let name):
        emit(.model(ModelRef(provider: input.model.provider, model: name, account: input.model.account)))
        continue
      case .stepEnded(let id, let failed):
        emit(.stepEnded(id, failed: failed))
        continue
      case .spent(let spend):
        emit(.spent(input.model, spend))
        continue
      case .text(let text):
        produced = true
        written += text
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
        return .finished(text, unconfirmed: unconfirmed)
      case .failed(let failure):
        return .failed(failure, produced: produced, unconfirmed: unconfirmed)
      }
    }
  }

  private enum Tick: Sendable {
    case event(DriverEvent)
    case end
    /// Silêncio de `idleTimeout` na espera de número `generation`.
    case idle(UInt64)
  }

  /// Devolve se a ferramenta foi liberada.
  private func handleTool(
    _ request: ActionRequest, driver: any ProviderDriver, emit: @Sendable (EngineEvent) -> Void
  ) async -> Bool {
    let allowed = await authorizeTool(request, emit: emit)
    await driver.toolResult(request.idempotencyKey, allowed: allowed)
    return allowed
  }

  /// Pedido do usuário espera a resposta; pedido em segundo plano expira em
  /// `ActionGate.backgroundTimeout` e vira "negado".
  private func waitForAnswer(
    _ request: ActionRequest, emit: @Sendable (EngineEvent) -> Void
  ) async -> PermissionAnswer {
    let key = request.idempotencyKey
    if Task.isCancelled { return PermissionAnswer(allow: false, always: false, expired: false) }
    return await withTaskCancellationHandler {
      await withCheckedContinuation { (continuation: CheckedContinuation<PermissionAnswer, Never>) in
        nextWaiterToken += 1
        let token = nextWaiterToken
        var timer: Task<Void, Never>?
        if request.background {
          let sleep = self.sleep
          // Criado depois de guardar o cartão: o prazo só corre quando o ator fica livre.
          timer = Task {
            await sleep(.seconds(ActionGate.backgroundTimeout))
            if Task.isCancelled { return }
            await self.expirePermission(key, token: token)
          }
        }
        // Um cartão antigo com a mesma chave vira "negado".
        permissionWaiters.updateValue(
          Waiter(token: token, continuation: continuation, timer: timer), forKey: key)?
          .resume(PermissionAnswer(allow: false, always: false, expired: false))
        emit(.permission(request))
      }
    } onCancel: {
      Task { await self.respond(key, allow: false, always: false) }
    }
  }

  /// Modelo pronto do plano; se todos descansam, avisa e espera o primeiro voltar.
  /// Com `usage`, pula os modelos sem folga; se nenhum tem folga, vale só o registro
  /// (falta de folga nunca vira "faça login de novo").
  private func pickModel(
    _ plan: FallbackPlan, usage: [ModelRef: [UsageWindow]]? = nil,
    emit: @Sendable (EngineEvent) -> Void
  ) async -> Pick {
    var waits = 0
    while true {
      if Task.isCancelled { return .stop(Self.cancelledMessage) }
      let now = clock()
      if let usage, let model = plan.modelForNewTurn(ledger: ledger, usage: usage, now: now) {
        return .model(model)
      }
      if let model = plan.modelForNewTurn(ledger: ledger, now: now) { return .model(model) }
      guard let until = ledger.earliestReturn(in: plan.order, now: now), until < .distantFuture else {
        return .stop(
          tr("Nenhum modelo disponível: é preciso fazer login de novo no provedor. Entre na conta e tente outra vez.", "No model available: you need to log in to the provider again. Sign in and try again."))
      }
      guard waits < Self.maxWaits else {
        return .stop(tr("Os modelos continuam em descanso. Tente de novo mais tarde.", "The models are still resting. Try again later."))
      }
      waits += 1
      let first = plan.order.first { ledger.restingUntil($0, now: now) == until } ?? plan.primary
      emit(.waiting(reason: tr("aguardando reset do \(Self.name(first)) às \(clockTime(until))", "waiting for \(Self.name(first)) to reset at \(clockTime(until))"), until: until))
      await sleep(.seconds(max(0, until.timeIntervalSince(now))))
    }
  }

  /// Nome para o usuário: provedor e modelo, por exemplo "Codex (gpt-5)".
  static func name(_ model: ModelRef) -> String {
    model.model == "default" ? providerName(model.provider) : "\(providerName(model.provider)) (\(ModelName.title(model)))"
  }

  static func providerName(_ provider: ProviderID) -> String {
    switch provider {
    case .codex: "Codex"
    case .claudeCode: "Claude Code"
    case .antigravity: "Antigravity"
    case .gemini: "Gemini"
    case .grok: "Grok"
    case .cursor: "Cursor"
    case .opencode: "OpenCode"
    case .openAI: "OpenAI"
    case .anthropic: "Anthropic"
    case .google: "Google"
    case .xai: "xAI"
    case .openRouter: "OpenRouter"
    case .ollama: "Ollama"
    case .lmStudio: "LM Studio"
    case .appleOnDevice: tr("Apple no aparelho", "Apple on device")
    case .applePCC: "Apple Private Cloud"
    default: provider.rawValue
    }
  }

  /// Hora local "HH:mm" no fuso do executor.
  private func clockTime(_ date: Date) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
  }
}
