# Motor de agentes — plano 3: ferramentas, conversa, permissões e telas

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Tornar o motor usável de verdade. Ele lembra a conversa e fala com a persona do agente. Oferece as ferramentas do Mac a todo provedor: function calling nas APIs, uma ferramenta do FoundationModels na Apple e um servidor MCP local para as CLIs. Pede permissão por um cartão, deixa escolher o modelo e ganha a tela Provedores. Fecha as pendências que impediam ligar `useAgentEngine`.

**Architecture:**
- **Catálogo de ferramentas.** Fica em `Core/Engine/`, só com Foundation: uma `ToolSession` por turno passa cada chamada com efeito pelo `ActionGate` e grava os passos.
- **Formatos por provedor.** Cada driver traduz a mesma sessão para o seu formato:
  - OpenAI: `tools` e `tool_calls`;
  - Apple: um `Tool` genérico;
  - CLIs: um servidor MCP HTTP em `127.0.0.1`, com token.
- **Lado do app.** O executor das ferramentas do Mac, o servidor de rede e as telas ficam em `Core/Services/AI/` e `Features/`.

**Tech Stack:** Swift 6, Foundation, Network (`NWListener`, só fora do motor), FoundationModels (só fora do motor), SwiftUI com os componentes atuais do `DesignSystem`, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-01-motor-de-agentes-design.md`, seções 2 (itens 1, 2, 4, 5 e 7), 7.1, 7.2, 7.5, 8 (itens 1, 2, 5 e 7) e 9 (itens 1, 5 e 6). Pendências do plano 2: `docs/superpowers/plans/2026-12-08-motor-drivers-pendencias.md`.

**Fica para depois:**
- **Plano 4:** driver ACP (Gemini, Grok, Cursor e OpenCode) e drivers nativos de Anthropic e Google.
- **Plano 5:** voz com qualquer modelo e OpenAI Realtime.
- **PCC:** quando o App ID tiver o perfil.

## Global Constraints

- **Branch e commits.**
  - Branch `feature/motor-ferramentas`, criada a partir de `feature/motor-integracao` (PR #16).
  - Commits só locais; o controlador decide o push.
  - Mensagens em português, sem coautoria de IA nem "Generated with".
  - Não incluir `CURRENT_WORK.md`, `RESEARCH_INDEX.md`, `research_notes/` nem o `bots-sem-fundo.zip` (trabalho de outro chat).
- **Arquivos.** Novos `.swift` podem ser LF. Depois de criá-los, rode `python3 HeyChomp/Tools/update-project-sources.py`: só esse script altera o `project.pbxproj`.
- **Imports.** Nada em `Core/Engine/` importa SwiftUI, AppKit, FoundationModels, Security ou Network.
- **Tipos da fronteira.** `Codable`, `Sendable` e `Equatable`. A exceção é `ToolSession`, que é um ator e compara por identidade.
- **Testes.**
  - Swift Testing em `extension LogicTests { @Suite(.tags(.engine)) struct … }`, com títulos "G33.NN …".
  - Sem rede real, sem processos externos, sem o Keychain real, sem o modelo da Apple real e sem microfone.
  - O servidor MCP é testado pelo tratador de mensagens. O `NWListener` só pode escutar em `127.0.0.1`, numa porta efêmera.
- **Comando de testes.** `cd Sieghart && xcodebuild -project HeyChomp.xcodeproj -scheme HeyChomp-Checks -derivedDataPath /private/tmp/claude-501/s/087132125590/scratchpad/dd test -only-testing:HeyChompTests/LogicTests/<Suite> 2>&1 | grep -E "Test run with|TEST SUCCEEDED|TEST FAILED|✘|error: .*\.swift"`.
  - Base: 646 testes.
  - Suíte completa no máximo 3 vezes por tarefa.
  - Tarefas que mexem em UI também precisam do build do esquema `HeyChomp`.
- **Segredos.** O modelo nunca recebe segredos (spec §4):
  - todo resultado de ferramenta passa pelo `SecretRedactor` antes de voltar ao modelo;
  - a chave de API nunca é mostrada de volta na tela;
  - o token do servidor MCP é um segredo local da sessão: nunca vai para argumentos de processo, logs nem histórico.
- **Permissões (spec §7.5 e §9.5).**
  - Níveis: "só perguntar" (padrão), "liberado para leitura" e "liberado".
  - "Sempre para este bot" grava uma permissão por ferramenta.
  - Gasto sempre pergunta.
  - Um pedido explícito do usuário para ler a tela vale como permissão naquele turno.
  - Cartões de pedidos em segundo plano expiram em 30 min.
- **Textos fixos.**
  - Botões do cartão: "Permitir uma vez", "Sempre para este bot" e "Negar". O botão "Sempre para este bot" não aparece em pedidos de gasto.
  - Seletor de modelo: a primeira opção se chama "Automático".
  - Níveis por agente: "Só perguntar", "Liberado para leitura" e "Liberado".
- **Visual.** Telas funcionais e simples, com os componentes atuais do `DesignSystem`, sem assets novos (spec §9.6). A sessão de design aplica o visual depois.
- **Ambiente.** Nesta máquina não há `codex`, `claude`, `ollama` nem LM Studio. As flags das CLIs ficam marcadas para conferir na Task 10.
- **Ligar o motor.** `useAgentEngine` continua com padrão `false`, e desligado o chat é exatamente o de hoje. A voz não muda neste plano.

## Review Focus

1. **Modelo que chama ferramenta sem parar.** No máximo 12 chamadas por turno. A 13ª devolve "Limite de ferramentas deste turno atingido.", e o turno termina com a resposta do modelo (Tasks 1 e 4).
2. **Troca de modelo depois de uma ferramenta com efeito.** O modelo reserva não repete a ação. A chave de idempotência sai do turno, da ferramenta e dos argumentos, nunca da tentativa, então a segunda chamada igual vira "Ação já executada" (Task 1).
3. **Segredo na saída de uma ferramenta.** Por exemplo, a tela mostrando uma chave `sk-…`: o texto devolvido ao modelo chega mascarado (Task 1).
4. **Outro processo do Mac chamando o servidor MCP.** Sem o token, ou com token de outro driver, recebe 401 e nenhuma ferramenta roda (Task 6).
5. **Usuário troca de modelo no meio da conversa.** O Codex não reaproveita uma thread de outro modelo: abre uma nova com a conversa até ali (Task 2).

---

### Task 1: Catálogo de ferramentas e sessão por turno

**Files:**
- Create: `HeyChomp/HeyChomp/Core/Engine/ToolCatalog.swift`
- Modify: `HeyChomp/HeyChomp/Core/Engine/ProviderDriver.swift`, `HeyChomp/HeyChomp/Core/Engine/TurnRunner.swift`
- Test: `HeyChomp/Tests/SwiftTesting/Core/EngineToolTests.swift`

**Interfaces:**
- Consumes: `ActionGate`, `ActionRequest`, `ActionKind`, `CompletedStep`, `TranscriptEntry`, `SecretRedactor`, o mecanismo de `.permission` e `respond` já existente no `TurnRunner`.
- Produces:
  - `indirect enum JSONValue: Codable, Sendable, Equatable { case string(String), number(Double), bool(Bool), object([String: JSONValue]), array([JSONValue]), null }`.
  - `struct EngineToolSpec: Codable, Sendable, Equatable { var name: String; var description: String; var parameters: JSONValue; var effect: ActionKind? }`. `parameters` é um JSON Schema de objeto, e `effect == nil` quer dizer sem efeito fora do app.
  - `struct ToolOutcome: Sendable, Equatable { var text: String; var confirmed: Bool? }`.
  - `protocol ToolExecutor: Sendable { func execute(_ name: String, arguments: [String: JSONValue], agent: AgentRef, userText: String) async -> ToolOutcome }`.
  - `protocol ToolProvider: Sendable { func specs(for agent: AgentRef) async -> [EngineToolSpec]; var executor: any ToolExecutor { get } }`.
  - `actor ToolSession`:
    - propriedades `nonisolated let specs: [EngineToolSpec]` e `nonisolated let turnID: String`;
    - `init(turnID: String, specs: [EngineToolSpec], agent: AgentRef, userText: String, history: [TranscriptEntry], executor: any ToolExecutor, authorize: @Sendable @escaping (ActionRequest) async -> Bool, record: @Sendable @escaping (CompletedStep) async -> Void)`;
    - `func call(_ name: String, argumentsJSON: String) async -> String`;
    - `static let maxCalls = 12`.
    - Ferramentas internas, sempre em `specs` e sem efeito:
      - `history_search` com `{query: string}`: até 5 entradas que contêm o termo, sem diferenciar maiúsculas nem acentos, no formato `"[<id>] <role>: <texto até 400>"`;
      - `history_read` com `{id: string}`: o texto completo de uma entrada, ou "Entrada não encontrada.".
  - `DriverTurnInput` ganha `var tools: ToolSession?`. O `==` compara `tools` por identidade (`===`).
  - `TurnRunner.init(…, tools: (any ToolProvider)? = nil)`. Cada turno cria uma `ToolSession` com `turnID` fixo para o turno inteiro, inclusive entre tentativas e trocas, e a passa a todas as tentativas.
- Regras de `call`, nesta ordem:
  1. Passou de `maxCalls`: devolve "Limite de ferramentas deste turno atingido.".
  2. Nome fora de `specs`: devolve "Ferramenta desconhecida: <nome>.".
  3. JSON que não é objeto: devolve "Argumentos inválidos para <nome>.".
  4. Se `effect != nil`, monta um `ActionRequest`:
     - `tool` = nome e `kind` = `effect`;
     - `target` = `arguments["target"]` ou `arguments["query"]` como texto; se não houver, o nome;
     - `summary` = nome mais os argumentos redigidos e cortados em 200 caracteres;
     - `idempotencyKey` = `"tool|<turnID>|<nome>|<hash estável dos argumentos com chaves ordenadas>"`;
     - `userInitiated: false`, `background: false`.
     Chama `authorize`. Se negar, devolve "Negado pelo usuário." e não executa.
  5. Executa e marca a chave como concluída no gate (o `authorize` do runner cuida disso).
  6. Grava `CompletedStep(tool:summary:idempotencyKey:hadEffect: effect != nil && outcome.confirmed != false)`.
  7. Devolve `SecretRedactor.redact(outcome.text)`, cortado em 5.000 caracteres.

- [ ] **Step 1: Testes que falham** (executor e autorização simulados)
  - `G33.01 ferramenta sem efeito executa sem pedir permissão`: `authorize` nunca é chamado, e o texto do executor volta.
  - `G33.02 ferramenta com efeito negada não executa`: `authorize` devolve `false`. O resultado é "Negado pelo usuário.", e o executor não foi chamado.
  - `G33.03 décima terceira chamada atinge o limite`: 12 chamadas executam; a 13ª devolve o texto do limite.
  - `G33.04 chave de idempotência não depende da tentativa`: duas sessões com o mesmo `turnID`, a mesma ferramenta e argumentos iguais em ordem diferente de chaves produzem a mesma `idempotencyKey`.
  - `G33.05 segredo na saída é mascarado`: o executor devolve `"token sk-abc123def456ghi789jkl"`, e o resultado não contém `sk-abc123`.
  - `G33.06 history_search encontra sem acento`: entradas `["Reunião com Ana", "Outra coisa"]`, busca `"reuniao"` → o resultado contém o id da primeira e não o da segunda.
  - `G33.07 runner passa a mesma sessão a reserva`: o primário recebe a sessão e falha por `.network` depois de produzir algo; o reserva recebe uma sessão com o mesmo `turnID` e a mesma identidade.
  - `G33.08 ferramenta com efeito no runner usa o cartão`: com o nível "só perguntar", a chamada emite `.permission`, e `respond(key, allow: true, always: false)` libera a execução.
- [ ] **Step 2: Rodar e ver falhar.**
- [ ] **Step 3: Implementar.** O `authorize` do runner chama `gate.check`:
  - `.allow`: segue;
  - `.deny`: falso;
  - `.ask`: emite `.permission(request)` e espera a resposta pelo mesmo caminho usado hoje para `.toolRequest`, com a mesma expiração de 30 min em segundo plano.
  Depois de executar, chama `gate.markCompleted(key)`.
- [ ] **Step 4: Rodar e ver passar** (`EngineToolTests`, `EngineTurnRunnerTests`).
- [ ] **Step 5: Commit** `feat(motor): catálogo de ferramentas e sessão por turno`.

### Task 2: Conversa e persona chegam ao modelo

**Files:**
- Create: `HeyChomp/HeyChomp/Core/Engine/ConversationWindow.swift`
- Modify: `ProviderDriver.swift`, `OpenAICompatibleDriver.swift`, `ClaudeCodeDriver.swift`, `CodexDriver.swift` (em `Core/Engine/`), `Core/Services/AI/AppleEngineDriver.swift`, `Core/Services/AI/EngineChatGenerator.swift`, `Core/Services/AI/EngineHost.swift`
- Test: `HeyChomp/Tests/SwiftTesting/Core/EngineConversationTests.swift`

**Interfaces:**
- Consumes: `TranscriptEntry`, `HandoffPack.budget(contextTokens:)`, `SecretRedactor`.
- Produces:
  - `DriverTurnInput` ganha `var history: [TranscriptEntry]` e `var conversationID: String?`.
  - `enum ConversationWindow`:
    - `static func recent(_ entries: [TranscriptEntry], limitChars: Int) -> [TranscriptEntry]`: as mais novas que cabem, na ordem original e redigidas;
    - `static func block(_ entries: [TranscriptEntry]) -> String`: `"Conversa até agora:\n<Usuário|Assistente>: <texto>\n…"`, ou vazio sem entradas.
    - O limite é `min(24_000, HandoffPack.budget(contextTokens: capacidade do modelo))`.
  - Como cada driver usa o histórico:
    - **OpenAI-compatível:** `messages` com `system` (instruções e handoff), depois cada entrada como `user` ou `assistant`, e por fim o pedido.
    - **Claude Code e Apple:** o `block` antes do pedido, dentro do prompt.
    - **Codex:** guarda `conversationID → (threadID, model)`, no máximo 32 (descarta a mais antiga). Mesma conversa e mesmo modelo: reaproveita a thread e manda só o pedido. Senão: `thread/start` e o primeiro input leva o `block` e o pedido.
  - `EngineChatGenerator.init(host: any EngineChatHosting, instructions: @MainActor @escaping (LocalChatPersona) async -> String)`:
    - manda as mensagens anteriores como histórico;
    - `conversationID` = id da primeira mensagem do histórico;
    - a produção monta as instruções com `AdaAgentInstructions.make(persona:githubConnected:)`, `CompanionSpecialistInstructions.make(_:language:)` e o contexto de `SpatialAssistantCoordinator.activeInstance?.specialistContextProvider`, igual a `AppleLocalChatEngine.swift:136-141`.
  - `EngineChatHosting.turn(…)` e `EngineHost.send(…)` passam a receber `instructions: String` e `conversationID: String?`.

- [ ] **Step 1: Testes que falham**
  - `G33.09 janela guarda as mais novas na ordem`: 3 entradas de 10 caracteres com limite 25 → as duas últimas, na ordem original.
  - `G33.10 driver OpenAI manda o histórico como mensagens`: o corpo capturado pelo HTTP simulado tem `messages[0].role == "system"`, depois `"user"` e `"assistant"` do histórico, e por último o pedido.
  - `G33.11 Codex reaproveita a thread na mesma conversa`: dois turnos com o mesmo `conversationID` e o mesmo modelo → um único `thread/start`, e o segundo `turn/start` usa o mesmo `threadId`.
  - `G33.12 Codex abre thread nova quando o modelo muda`: mesmo `conversationID` com outro modelo → um segundo `thread/start`, e o input contém "Conversa até agora:".
  - `G33.13 gerador manda a persona e o histórico`: com um host simulado, para a persona `.rita` o host recebe as instruções devolvidas pelo provedor de instruções, e `transcript.count == history.count - 1`.
- [ ] **Step 2–4.** Suítes `EngineConversationTests`, `EngineOpenAIDriverTests`, `EngineCodexDriverTests` e `EngineHostTests`.
- [ ] **Step 5: Commit** `feat(motor): conversa e persona chegam ao modelo`.

### Task 3: Ferramentas do Mac para todos os provedores

**Files:**
- Create: `HeyChomp/HeyChomp/Core/Services/AI/MacToolCatalog.swift`
- Modify: `Core/Services/AI/EngineHost.swift`, que passa `MacToolCatalog` como `tools` ao `TurnRunner`
- Test: `HeyChomp/Tests/SwiftTesting/Core/EngineMacToolsTests.swift`

**Interfaces:**
- Consumes: `ToolProvider`, `ToolExecutor`, `EngineToolSpec`, e a execução que já existe em `SpatialAssistantCoordinator.executeModelTool(_:query:minutes:original:)`. É a mesma usada pelo `SiegDesktopBridge`, que já aplica a regra de pedido explícito do Keep Awake.
- Produces: `struct MacToolCatalog: ToolProvider` com `init(run: @MainActor @Sendable @escaping (String, String, Int, String) async -> String)`. Na produção, `run` chama `SpatialAssistantCoordinator.activeInstance?.executeModelTool`; sem coordenador, devolve "O HeyChomp ainda está abrindo.". As ferramentas, e a operação que cada uma chama, são:

| Ferramenta | Parâmetros | `effect` | Operação |
|---|---|---|---|
| `app_info` | `query` | nil | `app_info` |
| `weather` | `query` (cidade) | nil | `weather` |
| `specialist_context` | `query` (agente) | nil | `specialist_context` |
| `ask_agent` | `agent`, `query` | nil | `ask_<agent>` (ada, rita, gantt, elinor, toni) |
| `read_screen` | — | `.screenRead` | `read_screen` |
| `screen_controls` | — | `.screenRead` | `screen_controls` |
| `read_file` | `query` (nome exato) | `.read` | `read_file` |
| `draw` | `query` | `.screenControl` | `draw` |
| `screen_action` | `query` (id) | `.screenControl` | `screen_action` |
| `keep_awake` | `minutes` (0…1440) | `.write` | `keep_awake` |
| `stop_keep_awake` | — | `.write` | `stop_keep_awake` |
| `start_break` | `minutes` | `.write` | `start_break` |
| `add_reminder` | `query` | `.write` | `add_reminder` |

  - O executor passa `query` (até 300 caracteres), `minutes` (0 quando ausente) e `userText` como `original`.
  - `confirmed` fica nil (desconhecido). Confirmar o efeito fica para quando os recibos do coordenador forem estruturados.
  - Um `read_screen` pedido explicitamente pelo usuário vale como permissão naquele turno: o `ActionRequest` de `read_screen` leva `userInitiated` verdadeiro quando o pedido casa com `SearchVoiceParser`/"olha minha tela". Use a mesma detecção que o coordenador já usa para "ler a tela", se ela existir; senão, a regra simples `(tela|screen)` mais um verbo de olhar ou ler.

  - **Aviso de tela fora do Mac (spec §9.5):**
    - quando `read_screen` ou `screen_controls` roda num turno cujo modelo atual não é `.appleOnDevice`, `.ollama` nem `.lmStudio`, o `EngineHost` publica `@Published var screenSharedWith: ProviderID?` por 10 s;
    - para isso, a `ToolSession` recebe também `currentProvider: @Sendable () async -> ProviderID?`, que o runner fornece;
    - o indicador na ilha só observa esse valor, e o visual fica com a sessão de design. Neste plano basta um ponto simples na ilha, se houver um lugar óbvio; senão, só o valor publicado.

- [ ] **Step 1: Testes que falham**
  - `G33.14 catálogo descreve treze ferramentas com o efeito certo`: confere os nomes e os `effect` da tabela.
  - `G33.17b tela lida por modelo de fora publica o aviso`: com o modelo atual `.claudeCode`, `read_screen` define `screenSharedWith == .claudeCode`. Com `.appleOnDevice`, o valor continua nil.
  - `G33.15 executor traduz ask_agent`: `ask_agent {agent:"rita", query:"x"}` chama `run("ask_rita", "x", 0, userText)`.
  - `G33.16 keep_awake leva minutos e o pedido original`: `run` recebe `("keep_awake", "", 30, "deixa o mac acordado 30 min")`.
  - `G33.17 pedido explícito de tela não pede cartão`: com o nível "só perguntar" e o pedido "olha minha tela", `read_screen` executa sem `.permission`.
- [ ] **Step 2–4.** Suítes `EngineMacToolsTests` e `EngineHostTests`.
- [ ] **Step 5: Commit** `feat(motor): ferramentas do Mac para todos os provedores`.

### Task 4: Function calling no driver compatível com OpenAI

**Files:**
- Modify: `HeyChomp/HeyChomp/Core/Engine/OpenAICompatibleDriver.swift`
- Test: `HeyChomp/Tests/SwiftTesting/Core/EngineOpenAIDriverTests.swift`

**Interfaces:**
- Consumes: `DriverTurnInput.tools`.
- Produces: com uma sessão presente, o corpo leva `"tools": [{"type":"function","function":{"name","description","parameters"}}]`.
  - Os deltas `choices[0].delta.tool_calls[i]` (`id`, `function.name`, `function.arguments` em pedaços) são juntados por índice.
  - Com `finish_reason == "tool_calls"`, o driver:
    1. chama `session.call` para cada chamada, na ordem;
    2. acrescenta a mensagem `assistant` com `tool_calls` e uma mensagem `{"role":"tool","tool_call_id","content"}` por resultado;
    3. faz um novo pedido.
  - No máximo 8 rodadas por turno. Na 9ª, o pedido vai sem `tools` para forçar a resposta final.
  - Cada chamada emite `.activity`. O texto do modelo continua saindo como `.text`, e o turno termina com um único `.finished`.

- [ ] **Step 1: Testes que falham**
  - `G33.18 chamada de ferramenta e resposta final`: o primeiro stream simulado traz `tool_calls` de `weather {"query":"Recife"}` em dois pedaços e `finish_reason: "tool_calls"`; o segundo traz o texto "Faz sol". A sessão recebe `weather` com os argumentos completos, o segundo corpo tem a mensagem `tool` com o `tool_call_id`, e o turno termina com `.finished("Faz sol")`.
  - `G33.19 sem sessão o corpo não leva tools`.
  - `G33.20 nona rodada vai sem tools`: o servidor simulado sempre pede ferramenta; o nono corpo não tem `tools`, e o driver termina sem travar.
- [ ] **Step 2–4.** Suíte `EngineOpenAIDriverTests`.
- [ ] **Step 5: Commit** `feat(motor): function calling nas APIs compatíveis com OpenAI`.

### Task 5: Ferramentas no modelo da Apple

**Files:**
- Modify: `HeyChomp/HeyChomp/Core/Services/AI/AppleEngineDriver.swift`
- Test: `HeyChomp/Tests/SwiftTesting/Core/EngineAppleDriverTests.swift`

**Interfaces:**
- Produces:
  - `AppleTextGenerating.stream(instructions: String, prompt: String, tools: ToolSession?) -> AsyncThrowingStream<String, Error>`.
  - `enum AppleToolBridge`:
    - `static func describe(_ specs: [EngineToolSpec]) -> String`: uma linha `"- <nome>: <descrição> (parâmetros: <chaves>)"` por ferramenta;
    - `static func forward(_ session: ToolSession, tool: String, input: String) async -> String`: chama `session.call(tool, argumentsJSON: input.isEmpty ? "{}" : input)`.
  - O `SystemAppleTextGenerator` registra um `Tool` do FoundationModels:
    - nome `"heychomp_tools"`;
    - descrição: "Ferramentas reais do HeyChomp." seguida de `describe(specs)`;
    - `@Generable struct Arguments { @Guide(description: "Nome exato da ferramenta") var tool: String; @Guide(description: "Argumentos em JSON, por exemplo {\"query\":\"Recife\"}") var input: String }`;
    - `call` usa `forward`.

- [ ] **Step 1: Testes que falham**
  - `G33.21 driver passa a sessão ao gerador`: o gerador simulado recebe a mesma instância de `ToolSession` do input.
  - `G33.22 describe lista nome e parâmetros`: para `weather` com `query`, a linha é `"- weather: <descrição> (parâmetros: query)"`.
  - `G33.23 forward com input vazio manda {}`: uma sessão com executor simulado recebe argumentos vazios.
- [ ] **Step 2–4.** Suíte `EngineAppleDriverTests` e build do esquema `HeyChomp`.
- [ ] **Step 5: Commit** `feat(motor): ferramentas no modelo da Apple`.

### Task 6: Servidor MCP local para as CLIs

**Files:**
- Create: `HeyChomp/HeyChomp/Core/Engine/MCPToolEndpoint.swift`, `HeyChomp/HeyChomp/Core/Services/AI/LocalMCPServer.swift`
- Modify: `Core/Engine/CodexDriver.swift`, `Core/Engine/ClaudeCodeDriver.swift`, `Core/Engine/ChildEnvironment.swift`, `Core/Services/AI/EngineHost.swift`
- Test: `HeyChomp/Tests/SwiftTesting/Core/EngineMCPTests.swift`

**Interfaces:**
- Produces:
  - `actor MCPToolEndpoint`:
    - `func newToken() -> String`: 32 bytes aleatórios em hex, um por driver;
    - `func bind(_ token: String, to session: ToolSession?)`;
    - `func handle(token: String?, body: Data) async -> (status: Int, body: Data?)`.
    - JSON-RPC 2.0. `initialize` responde com `protocolVersion` (o mesmo valor que o cliente pediu), `capabilities.tools = {}` e `serverInfo.name = "heychomp"`.
    - `tools/list` lista os `specs` da sessão ligada, no formato `{name, description, inputSchema}`.
    - `tools/call` responde `{content:[{type:"text", text}], isError:false}` usando `session.call`.
    - `ping` responde `{}`, e notificações sem `id` respondem 202 sem corpo.
    - Token ausente ou desconhecido: 401. Token sem sessão ligada: `tools/list` vazio, e `tools/call` devolve "Nenhum turno ativo.".
  - `final class LocalMCPServer`, no app:
    - `NWListener` só em `127.0.0.1`, numa porta efêmera, com HTTP/1.1 mínimo (só `POST /mcp`);
    - lê o token de `Authorization: Bearer …`;
    - corpo até 1 MiB; acima disso, 413;
    - `var url: URL?`, `start()`, `stop()`;
    - o `EngineHost` o inicia junto e o encerra no `shutdown`.
  - Drivers:
    - `CodexDriver.init(…, mcp: MCPLink?)` e `ClaudeCodeDriver.init(…, mcp: MCPLink?)`, com `struct MCPLink: Sendable { var url: URL; var token: String; var endpoint: MCPToolEndpoint }`.
    - O driver liga a sessão do turno (`bind`) no começo do turno e solta (`bind(token, to: nil)`) no fim.
    - **Codex:** o `app-server` sobe com `-c mcp_servers.heychomp.url="<url>"` e `-c mcp_servers.heychomp.bearer_token_env_var="HEYCHOMP_MCP_TOKEN"`. O token vai só na variável de ambiente `HEYCHOMP_MCP_TOKEN`, que entra na lista permitida do `ChildEnvironment` só para esse driver.
    - **Claude Code:** um arquivo `mcp-<uuid>.json` com permissão 0600 numa pasta 0700 em `stateDirectory/tmp`, com `{"mcpServers":{"heychomp":{"type":"http","url":…,"headers":{"Authorization":"Bearer …"}}}}`. Os argumentos ganham `--mcp-config <caminho> --allowedTools mcp__heychomp`, e o arquivo é apagado no fim do processo.
    - As formas exatas das flags ficam para conferir com as CLIs reais na Task 10.

- [ ] **Step 1: Testes que falham** (pelo `handle`, sem rede)
  - `G33.24 initialize e tools/list com token ligado`: `tools/list` devolve os nomes dos `specs`.
  - `G33.25 sem token ou com token errado responde 401 e não executa`: o executor não é chamado.
  - `G33.26 tools/call executa pela sessão e passa pela tomada`: uma ferramenta com efeito chama `authorize`.
  - `G33.27 Codex sobe com o servidor MCP e o token só no ambiente`: os argumentos contêm `mcp_servers.heychomp.url`, nenhum argumento contém o token, e o ambiente contém `HEYCHOMP_MCP_TOKEN`.
  - `G33.28 Claude Code recebe o arquivo de configuração e ele some no fim`: o caminho está nos argumentos, o arquivo tem permissão 0600 durante o turno e não existe depois.
  - `G33.29 servidor real escuta só em localhost`: inicia o `LocalMCPServer` e confere que `url.host == "127.0.0.1"`. É o único teste que abre um socket, e só local.
- [ ] **Step 2–4.** Suítes `EngineMCPTests`, `EngineCodexDriverTests` e `EngineClaudeDriverTests`.
- [ ] **Step 5: Commit** `feat(motor): servidor MCP local para as CLIs`.

### Task 7: Modelos de cada provedor e ajustes do motor

**Files:**
- Create: `HeyChomp/HeyChomp/Core/Engine/ModelCatalog.swift`, `HeyChomp/HeyChomp/Core/Engine/EngineSettings.swift`
- Modify: `Core/Engine/ModelRouter.swift`, `Core/Services/AI/EngineHost.swift`
- Test: `HeyChomp/Tests/SwiftTesting/Core/EngineModelCatalogTests.swift`

**Interfaces:**
- Produces:
  - `struct ModelCatalog: Sendable`:
    - `init(http: any EngineHTTP, secrets: any EngineSecrets)`;
    - `func models(for provider: DetectedProvider) async -> [String]`.
    - Ollama: `GET http://127.0.0.1:11434/api/tags` → `models[].name`.
    - LM Studio: `GET http://127.0.0.1:1234/v1/models` → `data[].id`.
    - OpenAI, xAI e OpenRouter: `GET <base>/models` com a chave → `data[].id`.
    - Codex e Claude Code: `["default"]`, que quer dizer o padrão da CLI.
    - Apple: `["default"]`.
    - Falha: `[]`.
  - `struct EngineSettings: Codable, Sendable, Equatable { var disabledProviders: Set<ProviderID>; var defaultModel: [ProviderID: String]; var agentModel: [String: ModelRef]; var accessLevels: [String: AccessLevel] }`.
    - Fica em `stateDirectory/engine-settings.json`, com escrita atômica e permissão 0600.
    - Os níveis de acesso continuam valendo no `GateState`: o host copia `accessLevels` para `GateState.levels` ao carregar e ao mudar.
  - `ModelRouter.plan(…)` resolve `"default"`: provedores de API e locais usam `defaultModel[provider]` ou o primeiro de `ModelCatalog`; sem modelo, o provedor sai do plano. As CLIs e a Apple continuam com `"default"`.
  - Provedores em `disabledProviders` não entram no plano.
  - `agentModel[agent.id]` vira a escolha do usuário quando o pedido não traz `userChoice`.
  - No `EngineHost`:
    - `func models() async -> [ProviderID: [String]]`, com cache de 5 min;
    - `func update(_ settings: EngineSettings) async`, que grava e força um `refresh()`;
    - `var settings: EngineSettings`.

- [ ] **Step 1: Testes que falham**
  - `G33.30 Ollama lista os modelos instalados`: resposta simulada `{"models":[{"name":"qwen3:8b"}]}` → `["qwen3:8b"]`.
  - `G33.31 rota com default usa o primeiro modelo do Ollama`: o plano de `.chat` com só o Ollama pronto tem `model == "qwen3:8b"`.
  - `G33.32 provedor desligado sai do plano`.
  - `G33.33 escolha por agente vale sem escolha no pedido`.
  - `G33.34 ajustes sobrevivem a reiniciar o host e têm 0600`.
- [ ] **Step 2–4.** Suítes `EngineModelCatalogTests`, `EngineRouterTests` e `EngineHostTests`.
- [ ] **Step 5: Commit** `feat(motor): modelos de cada provedor e ajustes do motor`.

### Task 8: Cartão de permissão e escolha de modelo na conversa

**Files:**
- Create: `HeyChomp/HeyChomp/Core/Services/AI/EnginePermissionCenter.swift`, `HeyChomp/HeyChomp/Features/AgentRoom/Views/EnginePermissionCard.swift`, `HeyChomp/HeyChomp/Features/AgentRoom/Views/EngineModelPicker.swift`
- Modify: `Core/Services/AI/EngineChatGenerator.swift`, `Features/AgentRoom/ViewModels/LocalChatViewModel.swift` e a view que mostra a conversa e o campo de mensagem (`LocalChatPrompt.swift`)
- Test: `HeyChomp/Tests/SwiftTesting/Core/EnginePermissionTests.swift`

**Interfaces:**
- Produces:
  - `@MainActor final class EnginePermissionCenter: ObservableObject`:
    - `@Published private(set) var pending: [ActionRequest]`;
    - `func ask(_ request: ActionRequest) async -> (allow: Bool, always: Bool)`;
    - `func answer(_ key: String, allow: Bool, always: Bool)`;
    - `func expire(_ key: String)`;
    - `static let shared`.
  - O `EngineChatGenerator` deixa de negar sozinho. Em `.permission(request)`, chama `center.ask` e repassa a resposta a `host.respond(key, allow:, always:)`. Em `.denied`, chama `center.expire`, e a linha discreta diz "Pedido expirou sem resposta.".
  - `EnginePermissionCard(request:onAnswer:)`:
    - mostra o agente, a ferramenta, o alvo e o resumo;
    - botões "Permitir uma vez", "Sempre para este bot" (só se `kind != .spend`) e "Negar";
    - aparece acima do campo de mensagem enquanto `pending` não estiver vazio.
  - `EngineModelPicker`:
    - um menu com "Automático" e depois `Provedor · modelo` de `EngineHost.models()`;
    - a escolha fica por conversa no `LocalChatViewModel` (`engineChoice: [String: ModelRef]`, chave = id da conversa) e vai como `userChoice`;
    - só aparece com `useAgentEngine` ligado.

- [ ] **Step 1: Testes que falham**
  - `G33.35 ask espera a resposta`: `answer(key, allow: true, always: true)` → `ask` devolve `(true, true)`, e `pending` fica vazio.
  - `G33.36 gerador repassa a resposta do cartão ao host`: com um host simulado que emite `.permission`, `respond` recebe `allow: false` depois de `center.answer(key, allow: false, always: false)`.
  - `G33.37 gasto não oferece sempre`: a função pura `EnginePermissionCard.choices(for: .spend)` devolve só "Permitir uma vez" e "Negar".
  - `G33.38 escolha de modelo vai como userChoice`: o host simulado recebe o `ModelRef` escolhido para aquela conversa, e nil em outra conversa.
- [ ] **Step 2–4.** Suíte `EnginePermissionTests` e build do esquema `HeyChomp`.
- [ ] **Step 5: Commit** `feat(motor): cartão de permissão e escolha de modelo na conversa`.

### Task 9: Tela Provedores

**Files:**
- Create: `HeyChomp/HeyChomp/Features/Providers/ViewModels/ProvidersViewModel.swift`, `HeyChomp/HeyChomp/Features/Providers/Views/ProvidersView.swift`
- Modify: `Features/Workspace/ViewModels/WorkspaceViewModel.swift` (`AppSection.providers = "Providers"`, título em português "Provedores", no grupo do Chomp, depois de `.settings`), `Features/Workspace/Views/WorkspaceView.swift` (o `case .providers` mostra `ProvidersView`), `Shared/Resources/pt-BR.lproj` se as strings da barra lateral vierem de lá
- Test: `HeyChomp/Tests/SwiftTesting/Core/EngineProvidersScreenTests.swift`

**Interfaces:**
- Consumes: `EngineHost.refresh()`, `providers`, `models()`, `settings`, `update(_:)`, `KeychainEngineSecrets`, `CompanionPreferences.useAgentEngineKey`.
- Produces: `@MainActor final class ProvidersViewModel: ObservableObject`, com `init(host: any EngineHostControlling, secrets: any EngineSecretsWriting, defaults: UserDefaults)`. Os protocolos pequenos `EngineHostControlling` e `EngineSecretsWriting` existem para o teste.
  - `rows: [ProviderRow]`, com `ProviderRow { id, title, state: String, enabled: Bool, needsKey: Bool, hasKey: Bool, models: [String], defaultModel: String? }`. O estado vem de `availability`:
    - `.ready`: "Pronto";
    - `.needsLogin`: "Faça login na CLI";
    - `.needsKey`: "Falta a chave";
    - `.notInstalled`: "Não instalado";
    - `.unavailable(m)`: `m`.
  - `func setEnabled(_ id: ProviderID, _ on: Bool) async`.
  - `func saveKey(_ id: ProviderID, _ key: String) async -> String?`:
    - corta os espaços; vazio devolve "A chave está vazia.";
    - grava no Keychain e faz `refresh`;
    - o campo é sempre limpo depois, e a chave nunca é lida de volta para a tela.
  - `func removeKey(_ id: ProviderID) async`.
  - `func setDefaultModel(_ id: ProviderID, _ model: String) async`.
  - `func setAccess(_ agent: LocalChatPersona, _ level: AccessLevel) async`.
  - `var engineOn: Bool`: lê e grava `useAgentEngine`. A troca vale sem reabrir o app (Task 10).
  - `ProvidersView`:
    - uma lista com nome, estado, interruptor "Ativar", um `SecureField` com "Salvar" e "Remover" para quem usa chave, e um seletor de modelo padrão quando há modelos;
    - uma seção "Acesso dos agentes" com o nível de cada persona;
    - um interruptor "Usar o motor de agentes no chat";
    - componentes atuais do `DesignSystem`.

- [ ] **Step 1: Testes que falham**
  - `G33.39 linhas mostram o estado em português`: provedores simulados `.ready`, `.needsKey` e `.notInstalled` → "Pronto", "Falta a chave" e "Não instalado".
  - `G33.40 chave vazia não é salva`: `saveKey(.openAI, "   ")` devolve "A chave está vazia.", e o Keychain simulado não é chamado.
  - `G33.41 salvar chave grava e atualiza`: depois de salvar, `hasKey == true`, e o host recebeu `refresh`.
  - `G33.42 nível de acesso vai para os ajustes`: `setAccess(.rita, .readAllowed)` faz `settings.accessLevels["rita"] == .readAllowed`.
- [ ] **Step 2–4.** Suíte `EngineProvidersScreenTests` e build do esquema `HeyChomp`.
- [ ] **Step 5: Commit** `feat(motor): tela Provedores`.

### Task 10: Pendências para ligar o motor

**Files:**
- Modify: `Core/Engine/EngineIO.swift`, `Core/Services/AI/EngineHost.swift`, `Core/Services/AI/EngineChatGenerator.swift`, `Features/AgentRoom/ViewModels/LocalChatViewModel.swift`, `App/ResidentAppDelegate.swift`, e `Tests/SwiftTesting/Core/EngineHostTests.swift` (títulos G32.33 repetidos viram G32.33b e G32.33c)
- Create: `docs/superpowers/checklists/motor-clis-reais.md`
- Test: `HeyChomp/Tests/SwiftTesting/Core/EngineHostTests.swift`, `HeyChomp/Tests/SwiftTesting/Core/EngineIOTests.swift`

**Interfaces e regras:**
- **Um host só.** `EngineHost.shared`, @MainActor e preguiçoso. `EngineChatGenerator.production()`, `ProvidersViewModel` e o encerramento usam esse host.
- **Prontidão real.** `EngineChatGenerator.readiness` fica `.available` se algum provedor está pronto; senão, `.unavailable("Nenhum provedor pronto. Abra Provedores.")`, usando o caso que `LocalChatReadiness` já tiver para indisponível.
- **Preferência ao vivo.** O `LocalChatViewModel` observa `useAgentEngine` (`UserDefaults.didChangeNotification` ou `@AppStorage`) e troca o gerador e o prazo antes do próximo envio, sem reabrir o app. Um turno em andamento termina no gerador antigo.
- **Grupo de processos.** `SystemEngineProcess` passa a iniciar o filho com `posix_spawn`, usando `POSIX_SPAWN_SETPGROUP` e o pgid 0. O `terminate` manda SIGTERM ao grupo (`kill(-pgid, SIGTERM)`) e, 1 s depois, SIGKILL ao grupo. Pipes, ambiente, pasta de trabalho e limite de linha continuam iguais.
- **Sem Keychain no main actor a cada turno.**
  - O host guarda `hasKey` por provedor e só relê ao salvar ou remover uma chave, ou a cada `refresh` forçado.
  - O `refresh()` automático antes de cada turno respeita um cache de 30 s.
  - Mudanças de ajustes forçam o `refresh`.
- **Encerramento.** `EngineHost.shutdownAll()` roda antes do `guard let clipboard` em `applicationShouldTerminate`, nos dois caminhos.
- **Conferência com as CLIs reais.** Criar `docs/superpowers/checklists/motor-clis-reais.md` com os passos manuais para quando houver `codex` e `claude` instalados:
  - flags do Claude (`-p --output-format stream-json --verbose --permission-mode plan --mcp-config --allowedTools`);
  - EOF do stdin;
  - se o modo `plan` responde conversa;
  - resposta de permissão do Codex e `codexErrorInfo`;
  - `-c mcp_servers…`;
  - thread persistida.
  Cada item tem o comando a rodar e o resultado esperado. **Não rodar agora.**

- [ ] **Step 1: Testes que falham**
  - `G33.43 um único host é compartilhado`: duas chamadas a `EngineChatGenerator.production()` usam o mesmo `EngineHost.shared`, comparado por identidade.
  - `G33.44 prontidão indisponível sem provedor`: o host simulado não tem provedores prontos → `readiness` não é `.available`.
  - `G33.45 ligar a preferência troca o gerador sem reabrir`: com `UserDefaults` de teste, ligar `useAgentEngine` faz o próximo envio usar o gerador do motor (fábrica injetada).
  - `G33.46 terminate encerra o grupo inteiro`: com o `SystemEngineProcess` real, `/bin/sh -c "sleep 30 & wait"` → depois de `terminate`, o neto não existe mais (`kill(pid, 0)` falha). É o único teste com processo real, e só usa `/bin/sh`.
  - `G33.47 refresh automático respeita o cache de 30 s`: dois envios seguidos fazem uma só detecção; `update(settings)` força uma nova.
- [ ] **Step 2–4.** Suítes `EngineHostTests`, `EngineIOTests` e `EngineProvidersScreenTests`, suíte completa uma vez e build do esquema `HeyChomp`.
- [ ] **Step 5: Commit** `fix(motor): pendências para ligar o motor`.

---

## Depois deste plano

- **Plano 4:** driver ACP (Gemini CLI, Grok, Cursor Agent e OpenCode), com detecção dos binários e a tomada para as ações deles, e drivers nativos de Anthropic e Google com ferramentas.
- **Plano 5:** voz com qualquer modelo (pipeline atual ligado ao roteador) e OpenAI Realtime com o catálogo de ferramentas.
- **Conferir com as CLIs reais:** seguir `docs/superpowers/checklists/motor-clis-reais.md` assim que `codex` e `claude` estiverem instalados, antes de ligar o motor para alguém.
