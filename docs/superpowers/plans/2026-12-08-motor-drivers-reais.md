# Motor de agentes — plano 2: drivers reais, uso e chat ligado ao motor

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** O motor do plano 1 passa a conversar com modelos de verdade (Codex, Claude Code, APIs compatíveis com OpenAI, Ollama, LM Studio e o modelo da Apple), usa a leitura de uso para trocar antes do limite e atende o chat do Chomp e dos especialistas por trás de uma chave de preferência.

**Architecture:** Os drivers de CLI e HTTP ficam em `Core/Engine/` (só Foundation), com processo e HTTP injetáveis para testes sem rede. O driver da Apple fica fora do motor (`Core/Services/AI/`), porque o motor não pode importar FoundationModels. Um `EngineHost` no app monta catálogo, roteador, drivers e `TurnRunner`, guarda o estado em disco e se apresenta ao chat atual como um `LocalChatGenerating`.

**Tech Stack:** Swift 6, Foundation (`Process`, `URLSession`), Security (Keychain, só fora do motor), FoundationModels (só fora do motor), Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-01-motor-de-agentes-design.md` (seções 2, 7.1–7.4, 8 e 9). Pendências do plano 1: `docs/superpowers/plans/2026-12-07-motor-nucleo-pendencias.md`.

## Global Constraints

- **Branch:** `feature/motor-integracao` (sai de `feature/motor-de-agentes`). Commits só locais; o controlador decide o push.
- **Arquivos:** novos `.swift` podem ser LF. Depois de criá-los, rode `python3 Sieghart/Tools/update-project-sources.py` (só ele altera o `project.pbxproj`). `CURRENT_WORK.md` é CRLF: preserve.
- **Imports:** nada em `Core/Engine/` importa SwiftUI, AppKit, FoundationModels ou Security. Keychain e Apple ficam em `Core/Services/AI/`.
- **Tipos da fronteira:** `Codable`, `Sendable`, `Equatable`.
- **Testes:** Swift Testing em `extension LogicTests { @Suite(.tags(.engine)) struct … }`, títulos "G32.NN …". Sem rede, sem processos externos reais, sem microfone: processo, HTTP, relógio, sono e Keychain entram por protocolo injetável.
- **Comando de testes:** `cd Sieghart && xcodebuild -project HeyChomp.xcodeproj -scheme HeyChomp-Checks -derivedDataPath /private/tmp/claude-501/s/087132125590/scratchpad/dd test 2>&1 | grep -E "Test run with|TEST SUCCEEDED|TEST FAILED|error:|✘"`. Base: 574 testes. Rode em primeiro plano; no máximo 3 rodadas completas por tarefa; prefira `-only-testing`.
- **Commits:** em português, sem coautoria de IA nem "Generated with". Uma linha em `CURRENT_WORK.md` por commit.
- **Segredos:** chaves de API só no Keychain; nunca em arquivo, log, `DriverTurnInput`, histórico ou pacote de contexto. O app nunca lê nem guarda tokens OAuth dos provedores (spec §9.4).
- **Ambiente:** o app é aberto pelo LaunchServices com PATH mínimo. Nesta máquina não há `codex`, `claude`, `ollama` nem LM Studio instalados; os drivers são verificados com processos e HTTP simulados.
- **Valores do spec usados aqui:** troca preventiva com folga de 15% (janelas ≤ 1440 min) e 5% (maiores); leitura de uso no máximo a cada 4 min por conta, com espera de 5, 10, 20, 40 e 60 min após falhas; "Rede / timeout / falha ao iniciar" = nova tentativa curta, depois trocar; toda espera mostra o motivo, por exemplo "aguardando reset do Codex às 14h".

## Review Focus

1. **Driver que trava sem emitir nada** (CLI pendurada, HTTP sem resposta). O turno não pode ficar mudo: depois de 90 s sem nenhum evento, a tentativa vira `.failed(.timeout)` e segue o fluxo normal (Task 1).
2. **Chave de API vazando.** A chave nunca aparece em `DriverTurnInput`, em argumentos de processo, em logs nem no texto devolvido; um erro HTTP que ecoe a chave passa pelo `SecretRedactor` antes de virar `ProviderFailure.message` (Tasks 2 e 3).
3. **Todos os modelos sem folga de uso.** O turno usa a escolha só pelo registro de descanso, sem mostrar "faça login de novo" (Task 6).
4. **Codex devolvendo limite como texto comum.** "You've hit your usage limit…" dentro da resposta vira `.failed(.usageLimit)`, com reset quando o texto trouxer horário (Task 4).
5. **Chave desligada.** Com a preferência do motor desligada, o chat atual funciona exatamente como antes (Task 8).

---

### Task 1: Processo e HTTP injetáveis + guarda de travamento

**Files:**
- Create: `Sieghart/Sieghart/Core/Engine/EngineIO.swift`
- Modify: `Sieghart/Sieghart/Core/Engine/TurnRunner.swift`
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineIOTests.swift`, `Sieghart/Tests/SwiftTesting/Core/EngineTurnRunnerTests.swift`

**Interfaces:**
- Produces:
  - `protocol EngineProcess: Sendable { func start(executable: String, arguments: [String], environment: [String: String], workingDirectory: String?) throws -> any EngineProcessHandle }`
  - `protocol EngineProcessHandle: Sendable { var lines: AsyncStream<String> { get }; func write(_ line: String) async throws; func terminate() async }` — `lines` é o stdout dividido em linhas (stderr descartado, nunca exposto); termina quando o processo sai.
  - `struct SystemEngineProcess: EngineProcess` sobre `Foundation.Process`, com escrita não bloqueante e `terminate` que manda SIGTERM e, 1 s depois, SIGKILL (mesma ideia de `AgentRPCProcess`, sem `@MainActor`). Limite de 8 MiB por linha: linha maior encerra o processo.
  - `protocol EngineHTTP: Sendable { func stream(_ request: URLRequest) async throws -> (status: Int, headers: [String: String], lines: AsyncThrowingStream<String, Error>) }` e `struct SystemEngineHTTP: EngineHTTP` sobre `URLSession.bytes`.
  - `TurnRunner.init(…, idleTimeout: Duration = .seconds(90))`.
  - `SystemEngineEnvironment.searchPath` ganha `~/.npm-global/bin`, `~/.bun/bin` e `/Applications/Codex.app/Contents/Resources`.

- [ ] **Step 1: Testes que falham**
  - `G32.01 linhas do processo simulado chegam na ordem e o stream termina`: um `FakeEngineProcess` (no arquivo de teste) entrega `["a","b"]`; o consumidor lê exatamente `["a","b"]` e depois o fim.
  - `G32.02 driver sem eventos vira timeout`: um driver cujo stream nunca emite; com `idleTimeout: .seconds(90)`, `ManualClock` e sleep injetado, o `TurnRunner` registra `.failed(.timeout)` para esse modelo, aplica a nova tentativa curta (já existente) e, sem reserva, termina com `.failed` — nunca fica pendurado. O teste avança o tempo pelo sleep injetado, sem esperar 90 s reais.
  - `G32.03 driver que emite texto e depois trava também vira timeout`: depois de `.text("oi")`, silêncio de 90 s → a tentativa falha com `produced == true` e segue para a troca com pacote de contexto, sem nova tentativa curta.
- [ ] **Step 2: Rodar e ver falhar.**
- [ ] **Step 3: Implementar.** No `TurnRunner.attempt`, cada espera pelo próximo evento disputa com `sleep(idleTimeout)`; vence o primeiro. Use o `sleep` injetado (o mesmo do runner), nunca `Task.sleep` direto.
- [ ] **Step 4: Rodar e ver passar** (suites `EngineIOTests` e `EngineTurnRunnerTests`).
- [ ] **Step 5: Commit** `feat(motor): processo e HTTP injetáveis e guarda de travamento`.

### Task 2: Driver compatível com OpenAI (APIs, Ollama, LM Studio)

**Files:**
- Create: `Sieghart/Sieghart/Core/Engine/OpenAICompatibleDriver.swift`
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineOpenAIDriverTests.swift`

**Interfaces:**
- Consumes: `EngineHTTP`, `FailureClassifier.classify(statusCode:message:resetsAt:)`, `SecretRedactor.redact`.
- Produces:
  - `protocol EngineSecrets: Sendable { func apiKey(for provider: ProviderID) async -> String? }` (neste arquivo; a implementação Keychain vem na Task 3).
  - `struct OpenAICompatibleDriver: ProviderDriver` com `init(provider: ProviderID, baseURL: URL, http: any EngineHTTP, secrets: any EngineSecrets)`.
  - `static func baseURL(for provider: ProviderID) -> URL?`: `openAI` → `https://api.openai.com/v1`, `xai` → `https://api.x.ai/v1`, `openRouter` → `https://openrouter.ai/api/v1`, `ollama` → `http://127.0.0.1:11434/v1`, `lmStudio` → `http://127.0.0.1:1234/v1`; outros → nil.

Comportamento: `POST {base}/chat/completions` com `stream: true`, `model: input.model.model`, mensagens `system` = `instructions` + (`handoff` se houver) e `user` = `userText`. Cabeçalho `Authorization: Bearer <chave>` só quando houver chave; Ollama e LM Studio funcionam sem chave. Lê SSE (`data: {json}` até `data: [DONE]`), emite `.text(delta)` para cada `choices[0].delta.content` e `.finished(textoCompleto)` no fim. Status ≠ 2xx → lê o corpo (até 4 KiB), passa pelo `SecretRedactor` e emite `.failed(FailureClassifier.classify(statusCode:message:resetsAt:))`, com `resetsAt` do cabeçalho `retry-after` (segundos) quando existir. Erro de transporte → `.failed(.network)`. Ferramentas ficam para o plano 3: `toolResult` não faz nada.

- [ ] **Step 1: Testes que falham** (com `FakeEngineHTTP` e `FakeSecrets` no arquivo de teste)
  - `G32.04 SSE vira texto incremental e finished com o texto completo`: linhas `data: {"choices":[{"delta":{"content":"Ol"}}]}`, `data: {"choices":[{"delta":{"content":"á"}}]}`, `data: [DONE]` → eventos `[.text("Ol"), .text("á"), .finished("Olá")]`.
  - `G32.05 pedido leva modelo, system com handoff e Bearer só com chave`: inspeciona o `URLRequest` capturado: URL termina em `/chat/completions`, corpo tem `"model":"gpt-x"`, `"stream":true`, mensagem `system` contendo o handoff, cabeçalho `Authorization` igual a `Bearer k-123`; para `ollama` sem chave, não há cabeçalho `Authorization`.
  - `G32.06 429 vira rateLimit e retry-after vira resetsAt`: status 429, cabeçalho `retry-after: 30` → `.failed` com `cause == .rateLimit` e `resetsAt` 30 s depois do `now` injetado.
  - `G32.07 erro que ecoa a chave sai redigido`: status 401 com corpo contendo `sk-proj-ABCDEFGHIJKLMNOPQRSTUV` → `.failed(.authentication)` cuja `message` não contém `sk-proj-ABCDEFGHIJKLMNOPQRSTUV`.
  - `G32.08 baseURL por provedor`: confere os 5 endereços acima e nil para `codex`.
- [ ] **Step 2–4:** falhar, implementar (`init` também recebe `clock: @Sendable () -> Date = Date.init` para o `retry-after`), passar.
- [ ] **Step 5: Commit** `feat(motor): driver compatível com OpenAI para APIs, Ollama e LM Studio`.

### Task 3: Chaves de API no Keychain

**Files:**
- Create: `Sieghart/Sieghart/Core/Services/AI/KeychainEngineSecrets.swift`
- Modify: `Sieghart/Sieghart/Core/Engine/ProviderCatalog.swift` (`SystemEngineEnvironment` recebe as chaves por injeção)
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineSecretsTests.swift`

**Interfaces:**
- Consumes: `EngineSecrets` (Task 2).
- Produces:
  - `protocol KeychainStore: Sendable { func read(service: String, account: String) -> Data?; func write(_ data: Data, service: String, account: String) throws; func delete(service: String, account: String) throws }` e `struct SystemKeychainStore: KeychainStore` (Security, `kSecClassGenericPassword`, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
  - `struct KeychainEngineSecrets: EngineSecrets` com `init(store: any KeychainStore = SystemKeychainStore())`, `func save(_ key: String, for provider: ProviderID) throws`, `func remove(for provider: ProviderID) throws`, `func hasKey(for provider: ProviderID) -> Bool`. Serviço `com.heychomp.engine.api-key`, conta = `provider.rawValue`. `save` apara espaços e recusa string vazia.
  - `SystemEngineEnvironment.init(hasKey: @Sendable @escaping (ProviderID) -> Bool = { _ in false })`; `hasStoredAPIKey` passa a usar essa closure.

- [ ] **Step 1: Testes que falham** (com `MemoryKeychainStore` no teste)
  - `G32.09 salvar, ler, apagar`: `save("  k-1 \n", for: .openAI)` → `apiKey(for: .openAI) == "k-1"`, `hasKey(for: .openAI)`; depois `remove` → nil e `false`.
  - `G32.10 chave vazia é recusada e não grava nada`.
  - `G32.11 catálogo vê a chave guardada`: `ProviderCatalog(environment:)` com um ambiente cujo `hasStoredAPIKey(.openAI) == true` → `openAI` com `availability == .ready`; sem chave → `.needsKey`.
- [ ] **Step 2–4.**
- [ ] **Step 5: Commit** `feat(motor): chaves de API no Keychain`.

### Task 4: Driver do Codex (`codex app-server`)

**Files:**
- Create: `Sieghart/Sieghart/Core/Engine/CodexDriver.swift`
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineCodexDriverTests.swift`

**Interfaces:**
- Consumes: `EngineProcess`, `FailureClassifier`, `ActionRequest`/`ActionKind`.
- Produces: `actor CodexDriver: ProviderDriver` com `init(executable: String, process: any EngineProcess, clock: @Sendable () -> Date = Date.init)`.

Protocolo (o mesmo que `Core/Services/AI/CodexCodingAgent.swift` já usa; leia o `receive` de lá antes de escrever): sobe `app-server --listen stdio://`; manda `initialize` (clientInfo `heychomp_engine`), a notificação `initialized`, `account/read` com `refreshToken: false` (sem conta → `.failed(.authentication)`), `thread/start` com `cwd` = `workingDirectory` (ou a pasta temporária) e `turn/start` com o texto (`instructions` + `handoff` + `userText`). Mapeia `item/agentMessage/delta` → `.text`, `turn/completed` → `.finished`, `error`/falha de turno → `.failed` via `FailureClassifier`. Pedidos `item/commandExecution/requestApproval`, `item/fileChange/requestApproval` e `item/permissions/requestApproval` → `.toolRequest(ActionRequest)` com chave de idempotência = id do item; `toolResult(key, allowed:)` responde ao servidor com aceitar/recusar. Um processo por driver, reaproveitado entre turnos; reinicia se tiver caído.

**Limite como texto comum (spec §7.3):** se a resposta final casar com `usage limit`, `rate limit` ou `try again at` (sem diferenciar maiúsculas), o driver emite `.failed` em vez de `.finished`: `usageLimit` para "usage limit" e `rateLimit` para o resto, com `resetsAt` lido de "try again at H:MM AM/PM" ou "HH:MM" no fuso local quando houver (se o horário já passou hoje, é amanhã).

- [ ] **Step 1: Testes que falham** (com `FakeEngineProcess` que roteiriza respostas JSON-RPC por método)
  - `G32.12 handshake e turno com deltas`: o fake responde `initialize`, `account/read` (com conta), `thread/start` e `turn/start`, depois emite dois `item/agentMessage/delta` e `turn/completed` → eventos `[.text(a), .text(b), .finished(a+b)]`; o processo recebeu `app-server --listen stdio://`.
  - `G32.13 sem conta vira authentication`.
  - `G32.14 pedido de aprovação vira toolRequest e a resposta volta ao servidor`: um `item/commandExecution/requestApproval` → `.toolRequest` com `kind` de execução e a chave do item; após `toolResult(key, allowed: false)`, a última linha escrita no processo é a resposta de recusa para aquele id.
  - `G32.15 limite em texto comum vira usageLimit com reset`: resposta final "You've hit your usage limit. Try again at 2:30 PM." com relógio às 10:00 → `.failed(.usageLimit)` com `resetsAt` às 14:30 do mesmo dia.
  - `G32.16 processo que cai no meio vira network`: o stream de linhas termina sem `turn/completed` → `.failed(.network)`.
- [ ] **Step 2–4.**
- [ ] **Step 5: Commit** `feat(motor): driver do Codex pelo app-server`.

### Task 5: Driver do Claude Code (CLI em streaming JSON)

**Files:**
- Create: `Sieghart/Sieghart/Core/Engine/ClaudeCodeDriver.swift`
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineClaudeDriverTests.swift`

**Interfaces:**
- Produces: `struct ClaudeCodeDriver: ProviderDriver` com `init(executable: String, process: any EngineProcess, clock: @Sendable () -> Date = Date.init)`.

Comportamento: um processo por turno, `claude -p --output-format stream-json --verbose --model <modelo>` (modelo omitido quando `input.model.model` for `"default"`), prompt por stdin (`instructions` + `handoff` + `userText`), `cwd` = `workingDirectory`. Para o chat (sem pasta de trabalho) acrescente `--permission-mode plan` para que a CLI não execute ferramentas com efeito; com pasta de trabalho, as aprovações da CLI ficam para o plano 3 (ponte MCP), e o driver só roda leitura (`--permission-mode plan`) nesta entrega. **Confira os nomes exatos das opções com `claude --help` da versão instalada pelo usuário quando existir; se divergirem, siga a ajuda e registre no relatório.** Eventos: linhas `{"type":"assistant",…}` com blocos de texto → `.text`; `{"type":"result","subtype":"success","result":…}` → `.finished`; `result` com `is_error: true` → `.failed` classificado pelo texto (o classificador já reconhece limite, autenticação, sobrecarga). O ambiente do processo remove `ANTHROPIC_API_KEY` e `CLAUDE_CODE_OAUTH_TOKEN` herdados para usar o login da própria CLI.

- [ ] **Step 1: Testes que falham**
  - `G32.17 stream-json vira texto e finished`: linhas `system/init`, `assistant` com `[{"type":"text","text":"Oi"}]`, `result/success` com `"result":"Oi"` → `[.text("Oi"), .finished("Oi")]`; argumentos contêm `-p`, `--output-format`, `stream-json` e `--permission-mode`, `plan`; o prompt foi escrito no stdin.
  - `G32.18 resultado de erro de limite vira usageLimit`: `{"type":"result","is_error":true,"result":"Claude AI usage limit reached|1765213200"}` → `.failed(.usageLimit)`; quando o texto terminar em `|<epoch>`, `resetsAt` = esse epoch.
  - `G32.19 ambiente sem tokens herdados`: o ambiente passado ao processo não tem `ANTHROPIC_API_KEY` nem `CLAUDE_CODE_OAUTH_TOKEN`.
  - `G32.20 processo que sai sem result vira startFailure` quando nada foi emitido, e `network` quando já houve texto.
- [ ] **Step 2–4.**
- [ ] **Step 5: Commit** `feat(motor): driver do Claude Code pela CLI`.

### Task 6: Fonte de uso e troca preventiva no executor

**Files:**
- Create: `Sieghart/Sieghart/Core/Engine/UsageSource.swift`, `Sieghart/Sieghart/Core/Services/AI/CodexEngineUsage.swift`
- Modify: `Sieghart/Sieghart/Core/Engine/TurnRunner.swift`
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineUsageSourceTests.swift`, `Sieghart/Tests/SwiftTesting/Core/EngineTurnRunnerTests.swift`

**Interfaces:**
- Consumes: `UsageWindow`, `UsageHeadroom`, `UsageReadGate`, `FallbackPlan.modelForNewTurn(ledger:usage:now:)`, `LocalCodexUsage` (app).
- Produces:
  - `protocol UsageSource: Sendable { func windows(for model: ModelRef) async throws -> [UsageWindow]? }` (nil = não há leitura para esse provedor).
  - `actor GatedUsage` com `init(source: any UsageSource, clock: @Sendable () -> Date)` e `func snapshot(for models: [ModelRef]) async -> [ModelRef: [UsageWindow]]`: respeita `UsageReadGate` por conta (`provider.rawValue + (account ?? "")`), devolve a última leitura boa quando o portão segura, e registra falha no portão quando a fonte lança erro.
  - `struct CodexEngineUsage: UsageSource` (app): para `codex`, converte `LocalCodexUsage.fetch()` (`primary`/`secondary`) em `UsageWindow`; outros provedores → nil. A leitura roda fora da main actor.
  - `TurnRunner.init(…, usage: GatedUsage? = nil)`. Ao escolher o modelo do turno: com `usage`, usa `modelForNewTurn(ledger:usage:now:)`; se der nil **e** `ledger.firstReady` tiver modelo, usa a escolha só pelo registro (spec: troca preventiva nunca vira "faça login de novo").
  - Texto de espera específico (pendência do plano 1): `.waiting(reason:until:)` passa a dizer o modelo e a hora, no formato `"aguardando reset do <Nome> às <HH:mm>"`, com o nome do primeiro modelo que volta.

- [ ] **Step 1: Testes que falham**
  - `G32.21 troca preventiva começa no reserva`: plano `[codex, claude]`, uso do codex `usedPercent: 90, windowMinutes: 300` → evento `.started(claude)` e o driver do codex nunca é chamado.
  - `G32.22 todos sem folga usa o registro de descanso`: ambos com 99% → `.started(codex)` (primeiro pronto no registro), sem `.failed`.
  - `G32.23 portão segura leituras repetidas`: duas chamadas a `snapshot` em 60 s → a fonte é lida uma vez e a segunda devolve a mesma leitura.
  - `G32.24 falha da fonte registra no portão e não derruba o turno`: a fonte lança erro → `snapshot` devolve vazio para o modelo e o turno segue no primário.
  - `G32.25 texto de espera nomeia modelo e hora`: só o codex, descansando até 14:00 → `.waiting` com `reason` contendo `Codex` e `14:00`.
- [ ] **Step 2–4.**
- [ ] **Step 5: Commit** `feat(motor): leitura de uso e troca preventiva no executor`.

### Task 7: Driver da Apple (no dispositivo)

**Files:**
- Create: `Sieghart/Sieghart/Core/Services/AI/AppleEngineDriver.swift`
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineAppleDriverTests.swift`

**Interfaces:**
- Produces:
  - `protocol AppleTextGenerating: Sendable { func stream(instructions: String, prompt: String) -> AsyncThrowingStream<String, Error> }` (cada item é o texto completo até agora, como o `LanguageModelSession.streamResponse` entrega).
  - `struct SystemAppleTextGenerator: AppleTextGenerating` com `@available(macOS 27.0, *)` dentro, usando `SystemLanguageModel.default` e `LanguageModelSession`; indisponível → o stream termina com erro.
  - `struct AppleEngineDriver: ProviderDriver` (`provider == .appleOnDevice`) com `init(generator: any AppleTextGenerating)`: converte snapshots em deltas `.text`, termina com `.finished`; erro de janela de contexto → `.failed(.outputLimit)`; indisponível → `.failed(.startFailure)`. PCC continua desligado (spec §9.7).

- [ ] **Step 1: Testes que falham** (gerador simulado)
  - `G32.26 snapshots viram deltas`: snapshots `"Ol"`, `"Olá"` → `[.text("Ol"), .text("á"), .finished("Olá")]`.
  - `G32.27 indisponível vira startFailure` e `G32.28 estouro de contexto vira outputLimit` (o gerador lança um erro marcado como contexto; defina `AppleEngineError.contextWindowExceeded` e mapeie o erro real do FoundationModels para ele no gerador do sistema).
- [ ] **Step 2–4.**
- [ ] **Step 5: Commit** `feat(motor): driver do modelo da Apple no dispositivo`.

### Task 8: `EngineHost` e o chat ligado ao motor

**Files:**
- Create: `Sieghart/Sieghart/Core/Services/AI/EngineHost.swift`, `Sieghart/Sieghart/Core/Services/AI/EngineChatGenerator.swift`
- Modify: o ponto onde `LocalChatViewModel` recebe o gerador (`Features/AgentRoom/ViewModels/LocalChatViewModel.swift`) e a preferência em `Shared/Services/Preferences/`
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineHostTests.swift`

**Interfaces:**
- Consumes: tudo acima, `ProviderCatalog`, `ModelRouter`, `RoutingTable.default`, `KeywordTriage`, `ActionGate`, `SimpleActionPolicy`, `FinishCheck`, `TurnRunner`, `LocalChatGenerating`, `LocalChatMessage`.
- Produces:
  - `@MainActor final class EngineHost` com `init(environment: any EngineEnvironment, process: any EngineProcess, http: any EngineHTTP, secrets: KeychainEngineSecrets, apple: any AppleTextGenerating, usage: (any UsageSource)?, stateDirectory: URL, clock: @Sendable @escaping () -> Date = Date.init, sleep: @Sendable @escaping (Duration) async -> Void)`.
    - `func refresh() async` — roda `ProviderCatalog.detect()` e monta o dicionário de drivers só com provedores `.ready`.
    - `func send(_ text: String, agent: AgentRef, transcript: [TranscriptEntry], userChoice: ModelRef?) -> AsyncStream<EngineEvent>` — monta o plano com `ModelRouter` e roda o `TurnRunner`.
    - `func respond(_ key: String, allow: Bool, always: Bool) async` e `func release(_ model: ModelRef) async` repassam ao runner.
    - Estado em disco: `RestLedger` e `GateState` em `stateDirectory/engine-ledger.json` e `stateDirectory/engine-gate.json` (escrita atômica, permissões 0600), carregados no `init` e salvos ao fim de cada turno.
  - `@MainActor final class EngineChatGenerator: LocalChatGenerating` sobre o `EngineHost`: converte `[LocalChatMessage]` em `[TranscriptEntry]` (o último `user` vira o pedido), repassa `.text` acumulado em `onSnapshot`, devolve o texto do `.finished`; `.switched` vira uma linha discreta no fim da resposta ("trocou para <Nome>: <causa>"); `.waiting` aparece como snapshot com o motivo; `.failed` lança erro com a mensagem; `.permission` neste plano responde negar e mostra "Este pedido precisa de permissão (cartões chegam no próximo plano)."
  - Preferência `useAgentEngine` (padrão `false`). Desligada, o `LocalChatViewModel` usa o gerador de hoje, sem nenhuma mudança de comportamento. Ligada, usa o `EngineChatGenerator`. Voz continua no caminho de hoje (plano 4).

- [ ] **Step 1: Testes que falham** (drivers e catálogo simulados, `stateDirectory` no diretório temporário do teste)
  - `G32.29 host monta drivers só dos provedores prontos`: catálogo com `ollama` pronto e `codex` `.notInstalled` → `send` usa o ollama.
  - `G32.30 registro de descanso sobrevive a reiniciar o host`: um turno em que o primário falha por `usageLimit` com reset futuro; um segundo `EngineHost` com o mesmo `stateDirectory` começa no reserva.
  - `G32.31 arquivos de estado com permissão 0600`.
  - `G32.32 gerador de chat entrega snapshots acumulados e o texto final`: eventos `.text("Ol")`, `.text("á")`, `.finished("Olá", …)` → snapshots `["Ol","Olá"]`, retorno `"Olá"`.
  - `G32.33 troca aparece como linha discreta`: `.switched(from: codex, to: claude, cause: .usageLimit)` antes do texto → o texto final termina com uma linha contendo `Claude`.
  - `G32.34 preferência desligada mantém o gerador antigo`: com `useAgentEngine == false`, a fábrica do gerador do `LocalChatViewModel` devolve o mesmo tipo de hoje.
- [ ] **Step 2–4.**
- [ ] **Step 5: Commit** `feat(motor): host do motor e chat ligado por preferência`.

---

## Depois deste plano

- **Plano 3:** catálogo de ferramentas do Mac + servidor MCP local para as CLIs + function calling nas APIs, cartão de permissão, tela Provedores (chaves de API, ativar), escolha de modelo na conversa, driver ACP (Gemini, Grok, Cursor, OpenCode) e drivers nativos de Anthropic e Google.
- **Plano 4:** voz com qualquer modelo (pipeline atual ligado ao roteador; depois OpenAI Realtime).
- **PCC:** quando o App ID `com.heychomp.mac` tiver o perfil com Private Cloud Compute.
