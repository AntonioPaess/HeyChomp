# Handoff do motor de agentes — 22/12/2026

Para quem continuar o back-end (motor, drivers e ferramentas). O front-end segue em outra sessão. Este documento basta para retomar: ele diz o que existe, onde o trabalho parou, por que cada decisão foi tomada e o que falta até o motor ficar completo.

## 1. Comece por aqui

1. Leia `AGENTS.md`, `HANDOFF.md`, `CURRENT_WORK.md` e `KNOWN_ISSUES.md` (regras do projeto).
2. Leia a spec: `docs/superpowers/specs/2026-12-01-motor-de-agentes-design.md`. **Em conflito, a spec manda sobre o plano.**
3. O plano 3 (`docs/superpowers/plans/2026-12-08-motor-ferramentas-e-telas.md`) está pronto: 10 tarefas, revisão final e correções. O próximo trabalho está na seção 8.
4. Leia o registro do plano 3, com todas as decisões e pendências: `docs/superpowers/handoffs/2026-12-22-motor-plano3/ledger-plano3.md`.

Checkout: `/Users/antoniopaesdeandrade/.codex/worktrees/heychomp-design/heychomp-pr11.7y6x55`, branch `feature/motor-ferramentas`. Os commits do plano 3 são locais, sem push. Nunca trabalhe aqui ao mesmo tempo que outra IA.

## 2. O que é o motor

O HeyChomp é "uma empresa dentro de um buddy no notch": agentes (Chomp, Toni, Elinor, Gantt, Rita, Ada…) que conversam e agem no Mac. O motor fica em `Sieghart/Sieghart/Core/Engine/` (só Foundation; precisa continuar portável para Linux, porque o usuário quer poder rodar os bots 24 h numa VPS) e escolhe, por turno, qual provedor responde:

- APIs compatíveis com OpenAI (OpenAI, xAI, OpenRouter, Ollama, LM Studio);
- Codex CLI (`codex app-server`) e Claude Code CLI (`claude -p --output-format stream-json`);
- o modelo da Apple no dispositivo (FoundationModels).

Ele cai para outro provedor quando um falha ou estoura o limite, sem repetir ações já feitas. Toda ação com efeito passa pela `ActionGate` (permissão). O código do app (Keychain, Network, FoundationModels, telas) fica em `Core/Services/AI/` e `Features/`.

## 3. Histórico e estado das branches

| Etapa | Branch | PR | Estado |
|---|---|---|---|
| Plano 1: núcleo (fallback, tomada de permissão, executor de turnos) | `feature/motor-de-agentes` | [#15](https://github.com/AntonioPaess/HeyChomp/pull/15) → main | aberto, aguardando merge do usuário |
| Plano 2: drivers reais, uso, chat por preferência | `feature/motor-integracao` | [#16](https://github.com/AntonioPaess/HeyChomp/pull/16) → `feature/motor-de-agentes` | aberto, mergear depois do #15 |
| Plano 3: ferramentas, conversa, permissões, telas | `feature/motor-ferramentas` (de `4299508`) | nenhum | pronto, 10 de 10 tarefas, com commit **local, sem push** |

Pendências herdadas do plano 2: `docs/superpowers/plans/2026-12-08-motor-drivers-pendencias.md`.

## 4. Plano 3 — o que já está feito

Cada tarefa teve implementação com TDD, revisão independente e uma rodada de correção. Testes: 646 → 687, todos passando no `6e3f55b`. Relatórios das tarefas em `docs/superpowers/handoffs/2026-12-22-motor-plano3/task-N-report.md`.

| Task | Commits | O que entrega | Correção feita na revisão (e por quê) |
|---|---|---|---|
| 1. Catálogo e sessão por turno | `2211471`, `1855100` | `ToolCatalog.swift`: `JSONValue`, `EngineToolSpec`, `ToolSession` (ator por turno): passa efeitos pela tomada, chave de idempotência `tool|<turno>|<nome>|<hash>`, redação de segredos e corte em 5000 caracteres, limite de 12 chamadas, ferramentas internas `history_search`/`history_read` | O cartão de permissão demorando disparava a guarda de 90 s e repetia o pedido → a guarda pausa durante chamadas. Efeito da sessão não contava como "produzido", e o fallback podia repetir a ação → passa a contar. |
| 2. Conversa e persona | `1e56d32`, `26a6f65` | `ConversationWindow.swift`; `DriverTurnInput.history` e `conversationID`; `EngineChatGenerator(host:instructions:)` | O Codex reaproveitava a thread mesmo quando outro modelo tinha respondido turnos no meio. Spec §2.2 ("qualquer modelo pode assumir") manda: só reaproveita se a thread viu a conversa toda. |
| 3. Ferramentas do Mac | `f4057ad`, `226d067` | `MacToolCatalog.swift`, com 13 ferramentas que embrulham `SpatialAssistantCoordinator.executeModelTool(…, usesAudio: false)`; `EngineHost` publica `screenSharedWith` por 10 s | Havia um segundo detector de "olha minha tela" que divergia do coordenador → um só detector, `ScreenSemanticInspector.isScreenInspectionIntent`, com as frases exatas "olha/olhe (a) minha tela". |
| 4. Function calling OpenAI | `2118514`, `5a2ff07` | `tools`/`tool_calls`, até 8 rodadas; a 9ª vai sem ferramentas | O texto das rodadas saía grudado ("Vou verificar.Faz sol") → "\n\n" entre rodadas. |
| 5. Ferramentas na Apple | `6e3f55b` | `AppleTextGenerating.stream(instructions:prompt:tools:)`, `AppleToolBridge`, ferramenta FM `heychomp_tools {tool, input}` | Revisão limpa (só testada por compilação: o modelo real não roda em teste). |

### Decisões (rulings) que valem para o resto

- **A:** `ToolSession.init` ganhou `currentProvider` com valor padrão (não quebra testes antigos).
- **B:** `ToolSession.init` ganhou `userInitiated: (spec, args) -> Bool`. Um pedido explícito do usuário para ler a tela conta como permissão naquele turno (spec §9.5 manda sobre o texto literal do plano).
- **C:** só dois testes podem fazer I/O real: G33.29 (socket em 127.0.0.1) e G33.46 (`/bin/sh`).
- **D:** `Core/Engine` portável para Linux: `#if canImport(Darwin) import Darwin #else import Glibc`; `Network` só no lado do app.
- **E:** id de teste já usado ganha sufixo de letra (G33.09c…). Confira com grep antes.
- **F:** ferramentas chamadas pelo chat digitado usam `usesAudio: false` (regra do projeto: chat digitado não tem áudio).
- **G/H:** um único detector de pedido de tela, o `ScreenSemanticInspector`.

## 5. O que entrou depois da Task 5

| Task | Commit | O que entrega |
|---|---|---|
| 6. Servidor MCP local | `1846bb4` | `MCPToolEndpoint` e `LocalMCPServer`: Codex e Claude Code usam as ferramentas do Mac por `127.0.0.1`, com um token por driver |
| 7. Modelos e ajustes | `710aa08` | `ModelCatalog`, `EngineSettings` (`engine-settings.json`, 0600) e o roteador resolvendo `"default"` |
| 8. Permissão e modelo na conversa | `9ba9801` | `EnginePermissionCenter`, `EnginePermissionCard`, `EngineModelPicker` |
| 9. Tela Provedores | `38b8e25` | `ProvidersViewModel` e `ProvidersView`, em `AppSection.providers` |
| 10. Pendências para ligar | `eb1a1d5`, `d410541` | prontidão real, troca sem reabrir o app, grupo de processos, caches, lista de conferência das CLIs |
| Revisão final | commit "correções da revisão final" | ver abaixo |

**Estado dos testes:** 735 passando, e o esquema `HeyChomp` compila. Tudo com provedores simulados: nenhum modelo, CLI ou chave real foi usado, e as telas novas não foram vistas no app aberto.

### Decisões da revisão final

- **APIs pagas pedem um modelo escolhido.** OpenAI, xAI e OpenRouter não entram no plano sem modelo padrão; a tela Provedores mostra "Escolha um modelo".
- **A rota geral fecha todo plano.** Um pedido de código com só o Ollama pronto vai para o Ollama.
- **O contexto do app saiu das instruções.** Agenda, gastos e tarefas só chegam ao modelo por `specialist_context` ou `ask_agent`, que agora pedem permissão (spec §9.5). O custo é um cartão na primeira vez, inclusive no modelo da Apple.
- **Permissões permanentes:** aparecem em Provedores com "Revogar" e somem quando o agente sai de um nível liberado e volta para "Só perguntar".
- **Resposta longa:** cortada em 15 mil bytes com aviso, porque `LocalChatStore` só aceita 16 KB por mensagem e um app mais antigo recusaria o arquivo. Para guardar mais, é preciso migrar esse arquivo.
- **`FailureCause.contextLimit`:** troca de modelo sem descanso. O driver da Apple antes tenta com menos conversa.

## 7. Pendências menores registradas (triar na revisão final)

**Avaliar:**
- `githubConnected` está fixo em `false`.
- Textos de recusa contam como efeito ou tela compartilhada.
- Substrings largas no detector de tela ("na minha tela", "on my screen").
- A 9ª requisição OpenAI mantém `tool_calls` no histórico sem `tools` (conferir com Ollama e LM Studio).
- Sem checagem de cancelamento no topo do laço de ferramentas.
- A ferramenta FM não tem teste de registro nem de cancelamento.
- G32.24 (`EngineUsageSourceTests`) é instável desde antes; se falhar, rode de novo uma vez e registre em `KNOWN_ISSUES.md`.

A lista completa, com contexto, está no ledger (linhas "minor (deferred)").

## 8. Para terminar o motor inteiro (depois do plano 3)

1. **Merges:** #15, depois #16, depois o PR do plano 3 (o usuário decide o push e o merge).
2. **Conferir com as CLIs reais:** seguir `docs/superpowers/checklists/motor-clis-reais.md` (criado na Task 10) com `codex` e `claude` instalados: flags, EOF do stdin, modo `plan`, `-c mcp_servers…`, aprovações do Codex, thread persistida. Só então ligar `useAgentEngine` para alguém.
3. **Plano 4 (ainda não escrito):** driver ACP (Gemini CLI, Grok, Cursor Agent, OpenCode), com detecção dos binários e as ações deles passando pela tomada; drivers nativos de Anthropic e Google com ferramentas.
4. **Plano 5 (ainda não escrito):** voz com qualquer modelo (o pipeline de voz atual ligado ao roteador) e OpenAI Realtime com o catálogo de ferramentas.
5. **PCC (Private Cloud Compute):** quando o App ID tiver o perfil.
6. **Etapa 3 da spec, bots 24 h numa VPS:** manter `Core/Engine` portável agora para isso ser possível depois.

## 9. Regras de trabalho

- **Commits:**
  - Commits locais, em português, sem coautoria de IA e sem "Generated with…".
  - Push ou PR só com o OK do usuário.
- **Fontes do projeto:** arquivos `.swift` novos → `python3 Sieghart/Tools/update-project-sources.py`. Só esse script mexe no `project.pbxproj`.
- **Imports:** nada em `Core/Engine/` importa SwiftUI, AppKit, FoundationModels, Security ou Network.
- **Testes:**
  - Swift Testing, `extension LogicTests { @Suite(.tags(.engine)) struct … }`, títulos "G33.NN …".
  - Sem rede, processos, Keychain ou modelo Apple reais (exceções na decisão C).
- **Comando de testes:** troque o `-derivedDataPath` por uma pasta sua.
  ```
  cd Sieghart && xcodebuild -project HeyChomp.xcodeproj -scheme HeyChomp-Checks -derivedDataPath <pasta> test -only-testing:HeyChompTests/LogicTests/<Suite> 2>&1 | grep -E "Test run with|TEST SUCCEEDED|TEST FAILED|✘|error: .*\.swift"
  ```
  Tarefas com UI também precisam do build do esquema `HeyChomp`.
- **Segredos:** o modelo nunca recebe segredos. Todo resultado de ferramenta passa pelo `SecretRedactor`. O token MCP nunca vai para argumentos, logs nem histórico.
- **Permissões:** gasto sempre pergunta; cartões em segundo plano expiram em 30 min.
- **Não fazer:** não testar microfone nem reproduzir voz sem autorização; não copiar código do OpenBot.
- **App instalado:** `/Applications/HeyChomp.app`, sempre aberto pelo script do projeto via LaunchServices.
- **Ao fim de cada lote:** atualize `CURRENT_WORK.md`.
