# Núcleo do motor de agentes: plano de implementação

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Construir o núcleo do motor de agentes do HeyChomp sem nenhuma dependência de rede, de microfone ou de provedor real. São os tipos, a detecção de provedores, o fallback, a troca preventiva, o pacote de contexto, o roteador, a tomada de permissões e a verificação de conclusão, todos coordenados por um executor de turnos e testados com drivers simulados.

**Architecture:** Código Swift puro em `Sieghart/Sieghart/Core/Engine/`, dentro do target do app, sem importar SwiftUI nem AppKit. A fronteira com o app são tipos `Codable` e `Sendable`, para que a etapa 2 leve tudo para um serviço em segundo plano trocando só o transporte. Cada responsabilidade fica num arquivo. Provedores reais (Codex, Claude, ACP, OpenAI-compatível, Apple), o catálogo de ferramentas, a voz e as telas ficam para os planos seguintes. Este plano entrega o protocolo `ProviderDriver` que esses planos implementam.

**Tech Stack:** Swift 6 com concorrência estrita, Foundation, Swift Testing. Sem pacotes externos.

**Spec:** `docs/superpowers/specs/2026-12-01-motor-de-agentes-design.md`

## Global Constraints

- **Arquivos:** CRLF. Edite preservando CRLF. Depois de criar `.swift` novos, rode `python3 Sieghart/Tools/update-project-sources.py` para registrá-los no `project.pbxproj`. Só ele altera o pbxproj.
- **Imports:** nada em `Core/Engine/` importa SwiftUI, AppKit ou FoundationModels.
- **Tipos da fronteira:** `Codable`, `Sendable` e `Equatable`.
- **Testes:** Swift Testing, em `extension LogicTests { @Suite(.tags(.engine)) struct … }`, com títulos "G31.NN …" (a numeração G31 está livre). Adicione `@Tag static var engine: Self` em `Sieghart/Tests/Support/TestSupport.swift`.
- **Sem rede, sem microfone e sem processos externos reais nos testes.** Tempo, sistema de arquivos e processos entram por protocolos injetáveis.
- **Comando de testes:** `cd Sieghart && xcodebuild -project HeyChomp.xcodeproj -scheme HeyChomp-Checks -derivedDataPath /private/tmp/claude-501/s/087132125590/scratchpad/dd test 2>&1 | grep -E "Test run with|TEST SUCCEEDED|TEST FAILED|error:"`. Passou se aparecer `TEST SUCCEEDED` e a contagem for 528 mais os testes novos.
- **Commits:** em português, sem coautoria de IA, na branch `feature/motor-de-agentes`. Atualize `CURRENT_WORK.md` (uma linha) a cada commit.
- **Valores do spec** (use exatamente estes):
  - descanso: limite de uso → até `resetsAt`, ou 1 h sem reset; sem crédito → 6 h; rate limit/sobrecarga → 1, 5, 25 e 60 min, escalonado por falhas seguidas; rede/timeout/falha ao iniciar → 10 min; autenticação → até liberação manual.
  - recusa e limite de saída não trocam de modelo.
  - folga preventiva: 15% em janelas de até 24 h (1440 min) e 5% nas maiores.
  - leitura de uso: no máximo uma a cada 4 min por conta; depois de falhar, espera 5, 10, 20, 40 e 60 min.
  - pacote de contexto: teto de `min(32_000, contextWindowTokens * 4 / 10)` caracteres (um décimo da janela, a cerca de 4 caracteres por token); 24 000 para mensagens recentes, 4 000 para trechos antigos, 2 000 para passos e 2 000 para o cabeçalho, escalados proporcionalmente quando o teto for menor.
  - verificação de conclusão: prazo de 30 s.

## Review Focus

1. **Todos os modelos da lista em descanso ao mesmo tempo.** O turno não pode ficar parado em silêncio: emite `.waiting(reason:until:)` com o horário do primeiro modelo a voltar e tenta de novo nesse horário (Task 9).
2. **Falha depois de uma ferramenta com efeito já executada.** O modelo reserva recebe no pacote os passos concluídos e não pode reexecutar a mesma ação. A chave de idempotência da tomada recusa a repetição (Tasks 5, 7 e 9).
3. **Relógio voltando ou reset no passado.** Um `resetsAt` já vencido vira o descanso escalonado, e um descanso nunca fica negativo nem infinito (Task 3).
4. **Pacote de contexto com mensagem gigante** (um log colado de 200 KB). O pacote respeita o teto cortando no meio com o marcador `[… omitido; use history_read com o id …]`, sem quebrar um caractere UTF-16 composto (Task 5).
5. **Cartão de permissão que ninguém responde.** Pedidos feitos em segundo plano expiram em 30 min e viram "negado" com motivo, sem deixar o bot preso (Task 7).

---

### Task 1: Tipos da fronteira e classificação de falhas

**Files:**
- Create: `Sieghart/Sieghart/Core/Engine/EngineTypes.swift`
- Create: `Sieghart/Sieghart/Core/Engine/FailureClassifier.swift`
- Modify: `Sieghart/Tests/Support/TestSupport.swift` (tag `engine`)
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineFailureTests.swift`

**Interfaces:**
- Produces:
  - `struct ProviderID: RawRepresentable, Hashable, Codable, Sendable` com as constantes `.codex`, `.claudeCode`, `.gemini`, `.grok`, `.cursor`, `.opencode`, `.openAI`, `.anthropic`, `.google`, `.xai`, `.openRouter`, `.ollama`, `.lmStudio`, `.appleOnDevice`, `.applePCC`.
  - `struct ModelRef: Hashable, Codable, Sendable { var provider: ProviderID; var model: String; var account: String? }`.
  - `struct ProviderCapabilities: Codable, Sendable, Equatable { var tools: Bool; var streaming: Bool; var vision: Bool; var realtimeVoice: Bool; var contextWindowTokens: Int; var needsNetwork: Bool; var needsLogin: Bool }`.
  - `enum AgentRole: String, Codable, Sendable { case chomp, rita, ada, gantt, elinor, toni, bot }`.
  - `struct AgentRef: Hashable, Codable, Sendable { var role: AgentRole; var id: String; var project: String? }`.
  - `enum FailureCause: String, Codable, Sendable { case usageLimit, noCredit, rateLimit, overloaded, authentication, network, timeout, startFailure, refusal, outputLimit, unknown }`.
  - `struct ProviderFailure: Codable, Sendable, Equatable { var cause: FailureCause; var message: String; var resetsAt: Date? }`.
  - `enum FailureClassifier { static func classify(statusCode: Int?, message: String, resetsAt: Date?) -> ProviderFailure }`.
  - `extension FailureCause { var switchesModel: Bool }`: `false` só para `.refusal` e `.outputLimit`.

- [ ] **Step 1: Write the failing tests.** Em `EngineFailureTests.swift`:
  - `@Test("G31.01 classifica falhas por status e texto")`:
    - `(429, "Rate limit exceeded")` → `.rateLimit`;
    - `(529, "overloaded")` → `.overloaded`;
    - `(401, "invalid x-api-key")` → `.authentication`;
    - `(402, "credit balance is too low")` → `.noCredit`;
    - `(nil, "You've hit your usage limit")` com `resetsAt` → `.usageLimit`, preservando `resetsAt`;
    - `(nil, "The request timed out")` → `.timeout`;
    - `(nil, "could not connect to the server")` → `.network`;
    - `(400, "I can't help with that")` → `.refusal`;
    - `(nil, "max_tokens reached")` → `.outputLimit`;
    - `(500, "boom")` → `.unknown`.
  - `@Test("G31.02 só recusa e limite de saída não trocam de modelo")`: percorre `FailureCause.allCases` (torne o enum `CaseIterable`) e espera `switchesModel == false` exatamente para `.refusal` e `.outputLimit`.
  - `@Test("G31.03 tipos da fronteira fazem ida e volta em JSON")`: codifica e decodifica `ModelRef(provider: .ollama, model: "qwen3:14b", account: nil)` e `ProviderFailure(cause: .usageLimit, message: "x", resetsAt: Date(timeIntervalSince1970: 1_800_000_000))` e compara com `==`.
- [ ] **Step 2: Run tests.** Rode o comando de testes. Esperado: erro de compilação "cannot find 'FailureClassifier'".
- [ ] **Step 3: Implement.** Os tipos e o classificador, pelas regras do teste: status primeiro, depois palavras-chave sem diferenciar maiúsculas (inglês e português: "limite de uso", "sem crédito", "tempo esgotado").
- [ ] **Step 4: Register sources and run tests.** Rode `python3 Sieghart/Tools/update-project-sources.py` e depois o comando de testes. Esperado: `TEST SUCCEEDED`.
- [ ] **Step 5: Commit.** `git commit -m "feat(motor): tipos da fronteira e classificação de falhas"`.

### Task 2: Detecção de provedores instalados

**Files:**
- Create: `Sieghart/Sieghart/Core/Engine/ProviderCatalog.swift`
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineCatalogTests.swift`

**Interfaces:**
- Consumes: `ProviderID`, `ProviderCapabilities` (Task 1).
- Produces:
  - `protocol EngineEnvironment: Sendable`, com:
    - `func isExecutable(_ path: String) -> Bool`
    - `func fileExists(_ path: String) -> Bool`
    - `var homeDirectory: String { get }`
    - `var searchPath: [String] { get }`
    - `func localEndpointResponds(_ url: URL) async -> Bool`
    - `func hasStoredAPIKey(_ provider: ProviderID) -> Bool`
    - `var macOSSupportsFoundationModels: Bool { get }`
    - `var pccEntitled: Bool { get }`
  - `enum ProviderAvailability: Codable, Sendable, Equatable { case ready, needsLogin, needsKey, notInstalled, unavailable(String) }`.
  - `struct DetectedProvider: Codable, Sendable, Equatable { var id: ProviderID; var availability: ProviderAvailability; var executable: String?; var capabilities: ProviderCapabilities }`.
  - `struct ProviderCatalog: Sendable { init(environment: any EngineEnvironment); func detect() async -> [DetectedProvider] }`.

- [ ] **Step 1: Write the failing tests.** Use um `FakeEnvironment` (struct de teste com dicionários) com home `/Users/t` e PATH `["/opt/homebrew/bin", "/usr/local/bin"]`.
  - `@Test("G31.04 detecta CLIs instaladas e logadas")`:
    - `codex` executável em `/opt/homebrew/bin/codex` + arquivo `/Users/t/.codex/auth.json` → `.ready`;
    - `claude` executável + `/Users/t/.claude/.credentials.json` ausente e `/Users/t/.claude.json` presente → `.ready`;
    - `gemini` executável sem `/Users/t/.gemini/oauth_creds.json` → `.needsLogin`;
    - `grok` ausente → `.notInstalled`.
  - `@Test("G31.05 detecta Ollama e LM Studio pelos endpoints locais")`: `http://127.0.0.1:11434/api/tags` responde → `.ollama` `.ready` com `needsNetwork == false`; `http://127.0.0.1:1234/v1/models` não responde → `.lmStudio` `.notInstalled`.
  - `@Test("G31.06 APIs exigem chave e Apple depende do sistema")`:
    - `.openAI` sem chave → `.needsKey`; com chave → `.ready`;
    - `.appleOnDevice` com `macOSSupportsFoundationModels == false` → `.unavailable` (motivo não vazio);
    - `.applePCC` com `pccEntitled == false` → `.unavailable`; com `true` → `.ready` e `needsNetwork == true`.
- [ ] **Step 2: Run tests.** Rode o comando de testes. Esperado: falha de compilação.
- [ ] **Step 3: Implement `ProviderCatalog.detect()`.**
  - Uma tabela estática por provedor: nomes de binário (`codex`, `claude`, `gemini`, `grok`, `cursor-agent`, `opencode`), arquivos de login (os do teste) e capacidades padrão.
  - `contextWindowTokens`: Codex 272 000, Claude Code 200 000, Gemini 1 000 000, Ollama/LM Studio 32 768, Apple 4 096, PCC 32 768, APIs 128 000.
  - Também é um `struct SystemEngineEnvironment: EngineEnvironment` real: `FileManager`, `ProcessInfo.environment["PATH"]` e `URLSession` com timeout de 0,5 s, só para `127.0.0.1`.
- [ ] **Step 4: Register sources and run tests.** Esperado: `TEST SUCCEEDED`.
- [ ] **Step 5: Commit.** `git commit -m "feat(motor): detecção de provedores instalados"`.

### Task 3: Descanso dos modelos e escolha do reserva

**Files:**
- Create: `Sieghart/Sieghart/Core/Engine/RestLedger.swift`
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineFallbackTests.swift`

**Interfaces:**
- Consumes: `ModelRef`, `ProviderFailure`, `FailureCause` (Task 1).
- Produces:
  - `struct RestLedger: Codable, Sendable`, com:
    - `mutating func record(_ failure: ProviderFailure, for model: ModelRef, now: Date)`
    - `mutating func recordSuccess(_ model: ModelRef)`
    - `mutating func release(_ model: ModelRef)` (fim do descanso manual, para autenticação)
    - `func restingUntil(_ model: ModelRef, now: Date) -> Date?` (`nil` = disponível; `Date.distantFuture` para autenticação)
    - `func firstReady(in order: [ModelRef], now: Date) -> ModelRef?`
    - `func earliestReturn(in order: [ModelRef], now: Date) -> Date?`
  - `struct FallbackPlan: Codable, Sendable, Equatable { var primary: ModelRef; var backups: [ModelRef] }`.
  - `extension FallbackPlan`:
    - `func modelForNewTurn(ledger: RestLedger, now: Date) -> ModelRef?`: volta ao `primary` assim que ele está disponível (retorno só na fronteira do turno);
    - `func modelAfterFailure(of current: ModelRef, ledger: RestLedger, now: Date) -> ModelRef?`: o próximo disponível depois de `current` na ordem `[primary] + backups`, dando a volta.

- [ ] **Step 1: Write the failing tests.**
  - `@Test("G31.07 descanso por causa")`, com `now = 1_800_000_000`:
    - `usageLimit` com `resetsAt = now + 7200` → descansa até `now + 7200`;
    - `usageLimit` sem reset → `now + 3600`;
    - `usageLimit` com `resetsAt = now - 60` (no passado) → `now + 3600`;
    - `noCredit` → `now + 21600`;
    - `network` → `now + 600`;
    - `authentication` → `.distantFuture` até `release`.
  - `@Test("G31.08 rate limit escala 1, 5, 25 e 60 minutos e zera com sucesso")`: quatro `rateLimit` seguidos dão 60, 300, 1500 e 3600 s; o quinto continua em 3600; `recordSuccess` zera e o próximo volta a 60.
  - `@Test("G31.09 reserva e retorno na fronteira do turno")`, com o plano `codex` → `[claude, ollama]`:
    - Codex em descanso → `modelAfterFailure(codex)` é Claude;
    - Claude também em descanso → Ollama;
    - `modelForNewTurn` com Codex disponível de novo → Codex;
    - todos em descanso → `nil` e `earliestReturn` é o menor horário.
  - `@Test("G31.10 recusa não coloca o modelo em descanso")`: `record(.refusal)` deixa `restingUntil == nil`.
- [ ] **Step 2: Run tests.** Esperado: falha de compilação.
- [ ] **Step 3: Implement `RestLedger` e `FallbackPlan`** com os valores das Global Constraints. As falhas seguidas de rate limit/sobrecarga ficam contadas por `ModelRef`.
- [ ] **Step 4: Register sources and run tests.** Esperado: `TEST SUCCEEDED`.
- [ ] **Step 5: Commit.** `git commit -m "feat(motor): descanso por causa e escolha do modelo reserva"`.

### Task 4: Troca preventiva e ritmo de leitura de uso

**Files:**
- Create: `Sieghart/Sieghart/Core/Engine/UsageHeadroom.swift`
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineUsageTests.swift`

**Interfaces:**
- Consumes: `ModelRef` (Task 1), `FallbackPlan` e `RestLedger` (Task 3).
- Produces:
  - `struct UsageWindow: Codable, Sendable, Equatable { var usedPercent: Double; var windowMinutes: Int?; var resetsAt: Date? }`.
  - `enum UsageHeadroom { static func isUsable(_ windows: [UsageWindow], now: Date) -> Bool }`: usável se toda janela não vencida tem `usedPercent < 100 - folga`, com folga de 15 para `windowMinutes ≤ 1440` ou `nil`, e de 5 acima disso. Janela com `resetsAt ≤ now` conta como 0%.
  - `extension FallbackPlan { func modelForNewTurn(ledger: RestLedger, usage: [ModelRef: [UsageWindow]], now: Date) -> ModelRef? }`: como o da Task 3, mas pula modelos sem folga.
  - `struct UsageReadGate: Sendable`, com:
    - `mutating func mayRead(account: String, now: Date) -> Bool` (no máximo uma leitura a cada 240 s por conta);
    - `mutating func recordFailure(account: String, now: Date)` (espera 300, 600, 1200, 2400 e 3600 s);
    - `mutating func recordSuccess(account: String, now: Date)`.

- [ ] **Step 1: Write the failing tests.**
  - `@Test("G31.11 folga de 15% em janelas curtas e 5% nas longas")`:
    - janela de 300 min a 84% → usável; a 85% → não;
    - janela de 10 080 min a 94% → usável; a 95% → não;
    - janela vencida a 100% → usável.
  - `@Test("G31.12 o turno novo começa no reserva quando o principal está sem folga")`: plano Codex → `[claude]`, Codex a 90% numa janela de 300 min → Claude; Codex a 10% → Codex.
  - `@Test("G31.13 leitura de uso respeita o ritmo e a espera crescente")`:
    - primeira leitura liberada; outra 100 s depois negada; a 241 s, liberada;
    - depois de duas falhas seguidas, a próxima só a 600 s da última falha;
    - um sucesso volta ao intervalo de 240 s.
- [ ] **Step 2: Run tests.** Esperado: falha de compilação.
- [ ] **Step 3: Implement** pelas regras acima.
- [ ] **Step 4: Register sources and run tests.** Esperado: `TEST SUCCEEDED`.
- [ ] **Step 5: Commit.** `git commit -m "feat(motor): troca preventiva pela folga de uso e ritmo de leitura"`.

### Task 5: Pacote de contexto da troca

**Files:**
- Create: `Sieghart/Sieghart/Core/Engine/HandoffPack.swift`
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineHandoffTests.swift`

**Interfaces:**
- Consumes: `ModelRef`, `ProviderFailure` (Task 1).
- Produces:
  - `struct TranscriptEntry: Codable, Sendable, Equatable { var id: String; var role: String; var text: String; var date: Date }`.
  - `struct CompletedStep: Codable, Sendable, Equatable { var tool: String; var summary: String; var idempotencyKey: String; var hadEffect: Bool }`.
  - `struct HandoffInput: Sendable { var summary: String?; var entries: [TranscriptEntry]; var openPlan: [String]; var changedFiles: [String]; var commands: [String]; var steps: [CompletedStep]; var interrupted: (model: ModelRef, failure: ProviderFailure)?; var targetContextTokens: Int }`.
  - `enum HandoffPack { static func build(_ input: HandoffInput) -> String; static func budget(contextTokens: Int) -> Int }`. `budget` = `min(32_000, contextTokens * 4 / 10)`.
  - `enum SecretRedactor { static func redact(_ text: String) -> String }`.

- [ ] **Step 1: Write the failing tests.**
  - `@Test("G31.14 teto do pacote")`: `budget(272_000) == 32_000`; `budget(32_768) == 13_107`; para uma entrada com 300 mensagens de 1 000 caracteres, `build(...).count <= budget(...)`.
  - `@Test("G31.15 mensagem gigante é cortada no meio com marcador e id")`: uma entrada de 200 000 caracteres terminando em emoji (👍🏽) → o pacote contém `[… omitido; use history_read com o id m1 …]`, termina com o fim original e não tem UTF-16 inválido (`String(decoding: Array(s.utf16), as: UTF16.self) == s`).
  - `@Test("G31.16 troca no meio do turno informa quem parou e o que já foi feito")`: com `interrupted = (codex, .usageLimit)` e dois `CompletedStep` (um com `hadEffect = true`), o pacote contém o modelo, a causa, os resumos dos dois passos, a frase "Não repita passos com efeito; confira o estado antes de continuar" e as chaves de idempotência.
  - `@Test("G31.17 segredos são removidos")`: `sk-ant-api03-abc…`, `sk-proj-…`, `ghp_…`, `xoxb-…`, `AKIA…` e `Bearer eyJ…` viram `[segredo removido]`.
- [ ] **Step 2: Run tests.** Esperado: falha de compilação.
- [ ] **Step 3: Implement.**
  - Seções em ordem: cabeçalho (troca e motivo), resumo, plano em aberto, arquivos e comandos, passos concluídos, mensagens recentes (das mais novas para trás até 24 000 escalados) e trechos antigos (4 000).
  - Cada mensagem é precedida de `[id: …]`.
  - Os cortes respeitam `Character`, não UTF-16 solto.
- [ ] **Step 4: Register sources and run tests.** Esperado: `TEST SUCCEEDED`.
- [ ] **Step 5: Commit.** `git commit -m "feat(motor): pacote de contexto da troca com teto e remoção de segredos"`.

### Task 6: Roteador por tipo de tarefa

**Files:**
- Create: `Sieghart/Sieghart/Core/Engine/ModelRouter.swift`
- Create: `Sieghart/Sieghart/Resources/Engine/routing-table.json`
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineRouterTests.swift`

**Interfaces:**
- Consumes: `ModelRef`, `AgentRef`, `DetectedProvider` (Tasks 1 e 2), `FallbackPlan` (Task 3).
- Produces:
  - `enum TaskKind: String, Codable, Sendable, CaseIterable { case triage, chat, code, script, research, summary, screen, voice }`.
  - `protocol TaskTriage: Sendable { func classify(_ request: String) async -> TaskKind }`.
  - `struct KeywordTriage: TaskTriage`: a regra simples usada sem o modelo da Apple.
  - `struct RoutingTable: Codable, Sendable { var version: Int; var routes: [TaskKind: [ModelRef]] }`.
  - `struct RouteRequest: Sendable { var text: String; var agent: AgentRef; var isVoice: Bool; var online: Bool; var userChoice: ModelRef? }`.
  - `struct ModelRouter: Sendable { init(table: RoutingTable, triage: any TaskTriage, overrides: [AgentRole: [ModelRef]]); func plan(for request: RouteRequest, available: [DetectedProvider]) async -> FallbackPlan? }`.

- [ ] **Step 1: Write the failing tests.**
  - `@Test("G31.18 palavras levam ao tipo certo")`: `KeywordTriage` — "escreve o roteiro do vídeo" → `.script`; "corrige esse bug no Swift" → `.code`; "resume esse e-mail" → `.summary`; "o que tem na minha tela?" → `.screen`; "oi" → `.chat`.
  - `@Test("G31.19 o plano segue a tabela, só com provedores prontos")`: a tabela tem `.script: [gemini, claudeCode, ollama]`; com só Claude e Ollama `.ready` → `primary = claudeCode`, `backups = [ollama]`.
  - `@Test("G31.20 a escolha do usuário e as preferências do agente vêm antes da tabela")`: `userChoice = ollama` → `primary = ollama`; sem escolha e com override de `.ada: [codex, claudeCode]` para `.code` → `primary = codex`.
  - `@Test("G31.21 offline só usa o que não precisa de rede")`: `online = false` → só `appleOnDevice`, `ollama` e `lmStudio` entram; se nenhum estiver pronto → `nil`.
  - `@Test("G31.22 a tabela empacotada decodifica e cobre todos os tipos")`: `routing-table.json` do bundle decodifica e tem rota para cada `TaskKind.allCases`.
- [ ] **Step 2: Run tests.** Esperado: falha de compilação.
- [ ] **Step 3: Implement** `ModelRouter.plan` e o `routing-table.json` inicial:
  - `triage: [appleOnDevice, ollama]`
  - `chat: [appleOnDevice, applePCC, claudeCode, codex]`
  - `code: [codex, claudeCode, gemini]`
  - `script: [gemini, claudeCode, openAI]`
  - `research: [claudeCode, gemini, codex]`
  - `summary: [appleOnDevice, applePCC, ollama]`
  - `screen: [appleOnDevice, claudeCode, openAI]`
  - `voice: [appleOnDevice, openAI, claudeCode]`

  Os modelos ficam com o nome padrão de cada provedor (`"default"`). Confira se o `update-project-sources.py` registra recursos em `Resources/`; se não registrar, adicione o JSON ao target pelo mesmo script ou embuta a tabela como literal Swift e anote a decisão no `CURRENT_WORK.md`.
- [ ] **Step 4: Register sources and run tests.** Esperado: `TEST SUCCEEDED`.
- [ ] **Step 5: Commit.** `git commit -m "feat(motor): roteador por tipo de tarefa com tabela e preferências"`.

### Task 7: Tomada de permissões (`ActionGate`) e regra simples

**Files:**
- Create: `Sieghart/Sieghart/Core/Engine/ActionGate.swift`
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineGateTests.swift`

**Interfaces:**
- Consumes: `AgentRef` (Task 1).
- Produces:
  - `enum ActionKind: String, Codable, Sendable { case read, screenRead, write, send, delete, publish, spend, shell, screenControl }`.
  - `struct ActionRequest: Codable, Sendable, Equatable { var agent: AgentRef; var tool: String; var kind: ActionKind; var target: String; var summary: String; var idempotencyKey: String; var userInitiated: Bool; var background: Bool; var requestedAt: Date }`.
  - `enum ActionDecision: Codable, Sendable, Equatable { case allow, ask, deny(String) }`.
  - `enum AccessLevel: String, Codable, Sendable { case askAlways, readAllowed, allowed }`.
  - `protocol ActionPolicy: Sendable { func decide(_ request: ActionRequest, state: GateState) -> ActionDecision }`. É aqui que o Aegis vai plugar.
  - `struct GateState: Codable, Sendable { var levels: [String: AccessLevel]; var standingGrants: Set<String>; var completedKeys: Set<String> }`. A chave de `levels` é `AgentRef.id`; a de `standingGrants` é `"\(agentID)|\(tool)"`.
  - `struct SimpleActionPolicy: ActionPolicy`.
  - `actor ActionGate { init(policy: any ActionPolicy, state: GateState, now: @Sendable @escaping () -> Date); func check(_ request: ActionRequest) -> ActionDecision; func answer(_ request: ActionRequest, allow: Bool, always: Bool); func markCompleted(_ key: String); func expireStale() -> [ActionRequest]; func pending() -> [ActionRequest] }`.

- [ ] **Step 1: Write the failing tests.**
  - `@Test("G31.23 padrão é perguntar; ler é livre no nível de leitura")`:
    - agente sem nível → `write` dá `.ask`;
    - `readAllowed` → `read` e `screenRead` dão `.allow` e `send` dá `.ask`;
    - `allowed` → `shell` dá `.allow`;
    - `spend` dá `.ask` em qualquer nível.
  - `@Test("G31.24 'sempre para este bot' vale só para aquela ferramenta")`: `answer(allow: true, always: true)` para `send_email` → a próxima `send_email` dá `.allow` e `delete_file` continua `.ask`.
  - `@Test("G31.25 pedido do usuário libera leitura de tela naquele turno")`: `screenRead` com `userInitiated = true` → `.allow` mesmo sem nível.
  - `@Test("G31.26 chave de idempotência impede repetir ação concluída")`: depois de `markCompleted("k1")`, qualquer pedido com `k1` dá `.deny` com motivo contendo "já executada".
  - `@Test("G31.27 pedidos em segundo plano expiram em 30 minutos")`: um pedido `background` que virou `.ask` às 10:00 → `expireStale()` às 10:29 retorna vazio; às 10:31 retorna o pedido, e `pending()` fica vazio.
- [ ] **Step 2: Run tests.** Esperado: falha de compilação.
- [ ] **Step 3: Implement** `SimpleActionPolicy` e o actor `ActionGate`.
- [ ] **Step 4: Register sources and run tests.** Esperado: `TEST SUCCEEDED`.
- [ ] **Step 5: Commit.** `git commit -m "feat(motor): tomada de permissões com regra simples e idempotência"`.

### Task 8: Verificação de conclusão

**Files:**
- Create: `Sieghart/Sieghart/Core/Engine/FinishCheck.swift`
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineFinishCheckTests.swift`

**Interfaces:**
- Consumes: `CompletedStep` (Task 5).
- Produces:
  - `enum FinishVerdict: String, Codable, Sendable { case done, `continue`, needsUser, blocked }`.
  - `struct FinishResult: Codable, Sendable, Equatable { var verdict: FinishVerdict; var missing: String? }`.
  - `protocol FinishJudge: Sendable { func judge(prompt: String) async throws -> String }` (o modelo barato responde JSON).
  - `enum FinishCheck`:
    - `static func prompt(request: String, answer: String, steps: [CompletedStep]) -> String`
    - `static func parse(_ raw: String) -> FinishResult`
    - `static func run(request: String, answer: String, steps: [CompletedStep], judge: any FinishJudge, timeout: Duration = .seconds(30)) async -> FinishResult`

- [ ] **Step 1: Write the failing tests.**
  - `@Test("G31.28 lê o veredito em JSON, mesmo com texto em volta")`:
    - `{"verdict":"continue","missing":"faltou anexar o PDF"}` → `.continue` + motivo;
    - "Claro! ```json {\"verdict\":\"done\"} ```" → `.done`;
    - lixo → `.done` (em caso de dúvida, não prende o agente).
  - `@Test("G31.29 juiz lento ou com erro não trava o turno")`: um juiz que dorme 31 s (com `timeout: .milliseconds(50)` no teste) → `.done`; um juiz que lança erro → `.done`.
  - `@Test("G31.30 o prompt corta pedido e resposta longos")`: pedido de 10 000 e resposta de 20 000 caracteres → o prompt tem no máximo 2 000 do pedido e 4 000 da resposta, mais no máximo 40 passos.
- [ ] **Step 2: Run tests.** Esperado: falha de compilação.
- [ ] **Step 3: Implement.** Use `withThrowingTaskGroup` para o prazo.
- [ ] **Step 4: Register sources and run tests.** Esperado: `TEST SUCCEEDED`.
- [ ] **Step 5: Commit.** `git commit -m "feat(motor): verificação de conclusão com prazo"`.

### Task 9: Executor de turnos com drivers simulados

**Files:**
- Create: `Sieghart/Sieghart/Core/Engine/ProviderDriver.swift`
- Create: `Sieghart/Sieghart/Core/Engine/TurnRunner.swift`
- Test: `Sieghart/Tests/SwiftTesting/Core/EngineTurnRunnerTests.swift`

**Interfaces:**
- Consumes: tudo acima.
- Produces:
  - `struct DriverTurnInput: Sendable { var model: ModelRef; var instructions: String; var handoff: String?; var userText: String; var workingDirectory: String? }`.
  - `enum DriverEvent: Sendable, Equatable { case text(String), toolRequest(ActionRequest), stepCompleted(CompletedStep), finished(String), failed(ProviderFailure) }`.
  - `protocol ProviderDriver: Sendable { var provider: ProviderID { get }; func run(_ input: DriverTurnInput) -> AsyncStream<DriverEvent>; func toolResult(_ key: String, allowed: Bool) async }`. Os planos seguintes implementam este protocolo para cada provedor.
  - `enum EngineEvent: Codable, Sendable, Equatable { case started(ModelRef), text(String), switched(from: ModelRef, to: ModelRef, cause: FailureCause), waiting(reason: String, until: Date), permission(ActionRequest), finished(String, FinishVerdict), failed(String) }`.
  - `actor TurnRunner { init(drivers: [ProviderID: any ProviderDriver], gate: ActionGate, judge: (any FinishJudge)?, clock: @Sendable @escaping () -> Date, sleep: @Sendable @escaping (Duration) async -> Void); func run(_ request: RouteRequest, plan: FallbackPlan, transcript: [TranscriptEntry]) -> AsyncStream<EngineEvent>; var ledger: RestLedger { get } }`.

- [ ] **Step 1: Write the failing tests.** Use um `ScriptedDriver` que devolve uma lista fixa de `DriverEvent`.
  - `@Test("G31.31 falha antes de agir troca de modelo em silêncio para o usuário, com aviso discreto")`: Codex emite `.failed(.rateLimit)` antes de qualquer texto e Claude emite `.text("ok")` e `.finished("ok")` → os eventos são `.started(codex)`, `.switched(codex → claude, .rateLimit)`, `.started(claude)`, `.text("ok")` e `.finished("ok", .done)`. O ledger registra o descanso do Codex.
  - `@Test("G31.32 falha no meio do turno passa o pacote com os passos feitos")`: Codex emite `.stepCompleted(k1, hadEffect: true)` e depois `.failed(.usageLimit)` → o `DriverTurnInput.handoff` recebido pelo Claude contém "k1" e a frase de não repetir.
  - `@Test("G31.33 todos em descanso avisa e espera em vez de travar")`: plano com um único modelo já em descanso até `now + 600` → emite `.waiting(reason:until: now + 600)`, chama `sleep` uma vez e depois roda. Nenhum fim sem evento.
  - `@Test("G31.34 ação com efeito passa pela tomada e repetição é negada")`: o driver pede `send` com a chave `k2` → emite `.permission`; depois de `gate.answer(allow: true)` o driver recebe `toolResult("k2", allowed: true)`. Um segundo pedido com `k2` recebe `allowed: false` sem novo cartão.
  - `@Test("G31.35 recusa do modelo não troca de modelo")`: `.failed(.refusal)` → `.failed("…")` sem `.switched`.
  - `@Test("G31.36 verificação de conclusão faz o agente continuar uma vez")`: com um juiz que responde `continue` na primeira vez e `done` na segunda, o driver é chamado duas vezes (a segunda com o texto "Continue: <missing>"), e no máximo 2 continuações por turno.
- [ ] **Step 2: Run tests.** Esperado: falha de compilação.
- [ ] **Step 3: Implement `TurnRunner.run`.**
  - Escolhe o modelo com `modelForNewTurn`.
  - Repassa os eventos do driver.
  - Em falha que troca de modelo: registra no ledger e escolhe com `modelAfterFailure`. Se ainda não houve texto nem passo, reenvia o mesmo pedido; se houve, monta o `HandoffPack` com `interrupted`.
  - Sem modelo pronto: `.waiting` + `sleep` até `earliestReturn`.
  - Pedidos de ferramenta vão ao `ActionGate`. Com `.ask`, emite `.permission` e espera `answer`, exposto como `func respond(_ key: String, allow: Bool, always: Bool)` no runner.
  - Ao terminar, roda `FinishCheck.run` se houver juiz.
- [ ] **Step 4: Register sources and run tests.** Esperado: `TEST SUCCEEDED`, com 528 + 36 testes.
- [ ] **Step 5: Commit and push.** `git commit -m "feat(motor): executor de turnos com fallback, tomada e verificação"` e `git push`.

---

## Planos seguintes (fora deste)

1. **Drivers reais:** Codex (`app-server`), Claude Code (CLI em streaming JSON), ACP, OpenAI-compatível (APIs, Ollama, LM Studio), Anthropic, Google e Apple (no dispositivo e PCC).
2. **Catálogo de ferramentas do Mac e adaptadores:** `Tool` do FoundationModels, servidor MCP local e function calling.
3. **Voz:** pipeline ligado ao roteador e driver OpenAI Realtime.
4. **Telas:** Provedores, escolha de modelo e cartão de permissão, no visual aprovado. Depois, ligar o `TurnRunner` às conversas do Chomp e às salas da Ada.
