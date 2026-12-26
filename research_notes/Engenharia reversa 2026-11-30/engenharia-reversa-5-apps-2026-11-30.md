# Engenharia reversa: Grok Bot, OpenBot, Orca, Codync e Herdr → HeyChomp

30/11/2026. **Fase 2:** os 5 apps instalados em `/Applications`. Complementa a fase 1 (`engenharia-reversa-openbot-grokbot-2026-11-30.md`, que entra no `research_notes/` junto com este).

**Ferramentas usadas:**
- **REA 6.10.1** pela CLI, rodando em Node 24 (`brew install node@24`, instalado à parte; o `node` padrão continua sendo o 25).
- **Script próprio** para ler o índice dos arquivos `app.asar`.
- **`otool` e `strings`** para os binários nativos. A análise nativa da REA (decompilar) precisa de Hopper ou Ghidra, que não estão instalados.
- **Pesquisa web** dos projetos open source, com as fontes citadas.

**O que foi feito em cada app (e o que não foi):**
- Nenhum app foi aberto: nada foi executado nem logado. Tudo foi análise estática.
- **Grok Bot é fechado.** O código JavaScript empacotado foi analisado, e o que está aqui vem de nomes de RPC, ferramentas e dependências do app. Vale como evidência de arquitetura, não de comportamento.

---

## Inventário

| App | Versão | Empresa / ID | Base | Tamanho | Licença |
|---|---|---|---|---|---|
| **Grok Bot** | 1.3.0 | Anysphere (Cursor) / SpaceXAI, `com.anysphere.sand` (codinome **"sand"**) | Electron | 355 MB | Fechado |
| **OpenBot** | 0.81.3 | Nightly Labs, `app.openbot.desktop` | Electron + Bun + SolidJS | 621 MB | PolyForm Noncommercial (pode estudar, não pode copiar) |
| **Orca** | 1.4.284 | Stably AI, `com.stablyai.orca` | Electron + helpers em Swift | 663 MB | **MIT** |
| **Codync** | 2.55.0 | leepokai, `com.pokai.Codync` | Electron + host em **Rust** + helpers em Swift | 711 MB | **Apache 2.0** |
| **Herdr** | 0.1.18 | herdrdev, `dev.herdr.app` | **Nativo em Rust**, sem Electron (Metal, AppKit) | 59 MB | **Apache 2.0** |

Quatro dos cinco são Electron, de 355 a 711 MB. O HeyChomp nativo em Swift já sai na frente em peso, consumo e integração com o Mac. Só o Herdr segue o mesmo caminho.

---

## 1. Grok Bot por dentro (análise estática)

### Arquitetura
- O app de Mac é um **cliente fino**. O "cérebro" fica nos servidores da Cursor (`api2.cursor.sh`, `api.origin.cursor.com`), acessados por gRPC/Connect (`proto.cjs`, serviço `aiserver.v1.GrokBotService`).
- **452 chamadas RPC** só no `GrokBotService`.
- **Cada usuário tem uma "SandBox":** um pod na nuvem com loja de arquivos própria (escrita via URLs pré-assinadas e manifesto versionado) e snapshots. Chamadas relacionadas: `EnsureSandBox`, `HibernateSandBox`, `SnapshotSandBoxStore`, `RestoreSandBoxStoreSnapshot`, `ScheduleSandBoxUpgrade`.
- **Ponte com o computador local:** a nuvem pede ações ao seu Mac (`WatchGrokBotUserComputerRequests`, `PollGrokBotUserComputerRequests`), o app executa e devolve (`SubmitGrokBotUserComputerResponses`). Cada ferramenta local passa por uma permissão (`ResolveGrokBotLocalToolPermission`).
- **Processos no Mac:**
  - `electron-main`: o app em si.
  - `local-exec-daemon`: executa as ações locais.
  - `node-agent-coordinator`: coordena os agentes.
  - Módulos nativos próprios: `sand-window-capture`, `sand-card-text-recognition` (lê cartão de crédito por foto), `sand-address-lookup`, `sand-devicecheck`, `sand-notification-settings`, `sand-webauthn-signer` (passkey para aprovar gastos) e `cursor-proclist`.

### O que ele controla no Mac (ferramentas do `local-exec-daemon`)
- **Computer use:**
  - `computer_screenshot`, `computer_click`, `computer_move`, `computer_drag`, `computer_type`, `computer_key`, `computer_scroll`, `computer_wait`;
  - leitura da interface por acessibilidade: `computer_apps`, `computer_app_state`, `computer_set_value`, `computer_app_action`;
  - permissões checadas: Screen Capture, Automation, Calendars, Reminders, Contacts.
- **Apps da Apple:**
  - **Mail:** rascunho e envio;
  - **Mensagens (iMessage):** envio com confirmação, com erros mapeados como `messages_send_unconfirmed` e `messages_automation_denied`;
  - **Notas, Lembretes, Calendário, Contatos.**
- **Outros:** área de transferência (`clipboard_*`, respeitando itens ocultos de gerenciadores de senha), shell local e navegador com subagente próprio.
- **Detalhe de qualidade:** cada ação tem um estado "não confirmado" (`mail_write_unconfirmed`, `notes_write_unconfirmed`, `notes_quit_mid_write`). O app não assume que uma escrita funcionou.

### Recursos que a documentação pública não mostra (revelados pelos nomes de RPC)
- **Compras:**
  - carrinho (`StartGrokBotCartCheckout`);
  - provador virtual de roupas (`GenerateGrokBotTryOnImage`);
  - produtos parecidos;
  - **cartões virtuais** (`RaiseGrokBotVirtualCard`);
  - limite de gasto e **aprovação de compra por passkey** (`BeginGrokBotSpendApproval`, `SetGrokBotPurchaseSpendLimit`, `SetGrokBotPurchaseAutoApprove`).
- **Viagens:** voos, lugares, detalhes de viagem.
- **Telefone:** ligações feitas pelo Bot (`HangUpGrokBotOutboundCall`, `TransferGrokBotOutboundCall`), iMessage, SMS e vínculo de telefone.
- **E-mail próprio do Bot:** caixas de entrada criadas para ele (`CreateGrokBotEmailInbox`).
- **Reuniões:** agenda observada (`WatchGrokBotCalendarEvents`) e um bot local de reunião (`StartGrokBotLocalPitman`).
- **Credenciais:** integração com **1Password** (`ApproveOnePasswordCredentialRequest`), cofre de logins e cartões, "secret cards" que o modelo não vê.
- **Memória:**
  - **"Dream"** (`AdminStartGrokBotDream`): consolidação de memória em segundo plano;
  - memórias promovidas do usuário para a equipe (`PromoteGrokBotMemoriesToTeam`).
- **Agentes e templates:**
  - agentes temporários (`CreateGrokBotTemporalAgent`);
  - subagentes silenciosos (`StartGrokBotSilentSubagentInternal`);
  - "Rooms" com turnos por membro;
  - templates e marketplace com versões.
- **Rotinas e automações:** rodar agora, sugestões de automação e compra por rotina (`SetGrokBotRoutinePurchase`).

### Leitura crítica
- **Bom:**
  - produto muito completo;
  - aprovações sérias (passkey para gastos, cofre fora do modelo);
  - ações locais com confirmação de resultado;
  - permissão por ferramenta local.
- **Ruim para o seu caso:**
  - tudo depende da nuvem da Cursor, e a sandbox, a memória e as transcrições ficam lá;
  - é pago;
  - não usa as suas assinaturas de Codex e Claude;
  - o modelo não é visível;
  - pela documentação, separar Bots não isola nada.

---

## 2. OpenBot
O código foi detalhado na fase 1. No app instalado, conferi que versão (0.81.3) e `main` (`out/main/start.js`) batem com o código lido. **Pontos-chave:**
- drivers das CLIs (Codex via `app-server`, Claude via Agent SDK, ACP);
- modelos reserva por agente, com rodízio de contas antes de bater o limite;
- verificação de conclusão;
- revisão de memória em segundo plano;
- voz que delega por `ask_agent`;
- computer use pelo `cua-driver`.

**Fraquezas:** peso, segurança permissiva e troca entre provedores só antes de o turno agir.

## 3. Orca (stablyai/orca, MIT)
Fontes: `github.com/stablyai/orca`, `orca.dev/docs/cli/computer-use`, `orca.dev/docs/bots/security`. São 147 mil estrelas e cerca de 6,2 mil issues abertas.

- **O que é:** "Bots inside your agent IDE". É uma IDE para rodar vários agentes em paralelo, cada um em seu **worktree**, usando qualquer CLI (Claude Code, Codex, Grok, Cursor, Copilot, Gemini, OpenCode…). O mesmo agente pode ser usado como chat ou como terminal cru.
- **Orquestração:** um agente divide a tarefa, cria trabalhadores em worktrees e junta os resultados.
- **Bots:** recebem pedidos do Slack, Linear e GitHub e devolvem um PR testado, usando a sua assinatura. Esses gatilhos passam pela Orca Cloud.
- **Memória em Markdown:** `SOUL.md` (personalidade) e `MEMORY.md`, mais uma "arrumação" noturna da memória sem ferramentas.
- **Contas:** mostra uso e reset de cada assinatura e troca de conta sem deslogar ("Codex hot-swap"). Não achei fallback automático entre provedores.
- **Computer use nativo em Swift**, conferido no binário:
  - `Orca Computer Use.app` usa Accessibility e ScreenCaptureKit;
  - usa a API privada `_AXUIElementCreateWithRemoteToken`, que permite agir em segundo plano sem roubar o foco.
- **Outros helpers:** `Orca Menu Bar.app`, `Orca Agents.app` (cerca de 98 MB), `orca-provider-exec`, `agent-browser`.
- **Fraquezas:**
  - permissão padrão dos bots é **"Full access"**;
  - as regras para conteúdo não confiável são só recomendações;
  - telemetria ligada por padrão;
  - crash em loop do `crashpad` no macOS (#53400);
  - muitos bugs no Windows.

## 4. Codync (leepokai/Codync, Apache 2.0)
Fontes: `codync.dev`, `github.com/leepokai/Codync`. São 2,6 mil estrelas e 114 issues abertas. É o único dos cinco com **código reaproveitável e licença comercial**.

- **O que é:** "A alternativa open source ao Grok Bot". Os agentes de código locais viram bots com nome, e você conversa com eles pelo iPhone, Android, Mac ou terminal.
- **Host em Rust** (`codync-host`, 96 MB) que fala **ACP** com cada agente. O app desktop é Electron, e os helpers nativos são em Swift:
  - `codync-speech`: Speech + AVFoundation, ditado local;
  - `CodyncScreen.app`: login item com ScreenCaptureKit, para ver a tela remotamente pelo iPhone.
- **Fallback entre provedores no mesmo turno** ("Codex depois de Claude Code continua o mesmo turno"). É o mais completo dos cinco: resumo de até cerca de 20 mil tokens, descanso conforme a causa e retorno ao agente principal na fronteira do turno.
- **Grupos:** até 3 rodadas de resposta, e os bots pedem ajuda uns aos outros por um MCP `team`.
- **Outros recursos:**
  - worktree por thread quando duas tarefas mexeriam no mesmo checkout;
  - rotinas por agenda ou webhook;
  - cartões de aprovação;
  - pareamento por QR e túnel ponta a ponta;
  - memória em Markdown por bot.
- **Fraquezas** (issues):
  - ferramentas do chat em grupo falhando (#714);
  - resultado de subagente perdido depois da delegação (#725);
  - não há nível de aprovação "seguro dentro deste repositório" (#718);
  - não dá para escolher o agente por thread (#727).

## 5. Herdr (herdrdev/herdr e herdr-app, Apache 2.0)
Fontes: `herdr.dev`, `herdr.dev/core`, `github.com/herdrdev/herdr` (53,7 mil estrelas) e `github.com/herdrdev/herdr-app`.

- **O que é:** "o runtime onde os seus agentes vivem". Um multiplexador de terminais (no estilo do tmux) para agentes de código, **sem Electron**: binário único em Rust de 61 MB, com Metal, AppKit e CloudKit.
- **Não embrulha os agentes:** o Herdr é dono dos terminais. Os agentes rodam num servidor em segundo plano (`herdr-core`) que sobrevive ao fechar a janela.
- **Protocolo de status aberto (OSC 7501):** o agente informa o próprio estado ao terminal. O OSC 7577 serve para retomar a sessão.
- **Orquestração pela CLI:** `hc run --bg`, `hc send`, `hc wait`. O resultado volta para a entrada do agente que delegou.
- **Remoto:** máquinas SSH na barra lateral e apps de iPhone e Android, sem conta nem relay (SSH ou Tailscale).
- **Fraquezas:**
  - não troca de modelo, não tem memória e não tem computer use;
  - telemetria ligada por padrão;
  - quebra com mudanças do Codex (#4649);
  - consumo de CPU por painel no Windows.

---

## 6. Quadro comparativo

| Capacidade | Grok Bot | OpenBot | Orca | Codync | Herdr | **HeyChomp hoje** |
|---|---|---|---|---|---|---|
| Onde roda o cérebro | Nuvem Cursor | Local | Local (+ nuvem para bots) | Local | Local | Local + AFM |
| Usa as suas assinaturas | Não | Sim | Sim | Sim | Sim | Parcial (Codex/Claude na Ada) |
| Fallback entre provedores | Escondido | Sim, se o turno não agiu | Só troca de conta | **Sim, no mesmo turno** | Não | Não |
| Troca antes de bater o limite | ? | Entre contas | Não | Não | Não | **Base pronta (`CodexUsage.swift`)** |
| Memória | Por Bot + "Dream" | Revisão em segundo plano | SOUL/MEMORY.md + arrumação noturna | Markdown por bot | Não | Histórico de conversa |
| Verificação de conclusão | ? | **Sim (finish check)** | ? | ? | Não | Não |
| Aprovações | **Passkey para gastos, cofre, 1Password** | 3 níveis (doc diz acesso total) | Full access padrão | Cartões | Não | Regras de voz/microfone |
| Computer use | Daemon local | `cua-driver` | **Swift nativo (AX + SCK)** | ScreenCaptureKit | Não | **Swift nativo (OCR, tela, janelas)** |
| Apps da Apple | **Mail, iMessage, Notas, Lembretes, Calendário, Contatos** | AppleScript | ? | ? | Não | Calendário, Lembretes |
| Voz | Chamada com 1 Bot | Realtime + `ask_agent` | Ditado | Ditado local | Não | **Voz com personagens** |
| Interface no Mac | Janela + menu bar | Janela | IDE | Janela | Terminal | **Ilha/notch + personagens + faísca** |
| Peso | 355 MB | 621 MB | 663 MB | 711 MB | 59 MB | Nativo |

---

## 7. O que o HeyChomp pega de cada um, e onde fica melhor

**Do Grok Bot (experiência):**
- O Chomp como colega proativo.
- **Toda ação local com estado "confirmado / não confirmado".**
- Permissão por ferramenta local.
- Cofre com passkey para aprovar gastos (Elinor).
- Ferramentas nativas de Mail, Mensagens, Notas, Lembretes e Contatos para Gantt e Toni.
- Memória que se consolida sozinha (o "Dream").

**Do OpenBot (mecânica):**
- Drivers das CLIs: Codex via `app-server` (JSON-RPC) e Claude via Agent SDK.
- **Verificação de conclusão.**
- Revisão de memória em segundo plano no modelo barato.
- Leitura de uso com ritmo controlado, para não tomar erro 429.

**Do Codync (código reaproveitável, Apache 2.0):**
- **Fallback no mesmo turno, com resumo e retorno ao agente principal na fronteira do turno.**
- MCP `team` para os bots pedirem ajuda uns aos outros.
- Pareamento com o iPhone por QR.

**Do Orca (MIT):**
- Worktree por tarefa da Ada.
- Memória em Markdown (`SOUL.md` / `MEMORY.md`) por agente.
- **Computer use em segundo plano via AX**, sem roubar o foco.

**Do Herdr (Apache 2.0):**
- O agente sobrevive ao fechar a janela (servidor em segundo plano).
- Protocolo de status aberto (OSC 7501), que dá para usar para animar o personagem conforme o estado real do agente.
- Delegação `run/send/wait`.

**Onde o HeyChomp fica melhor que todos:**
1. **Troca antes de bater o limite entre provedores** (ninguém faz) + retomada no meio do turno (Codync) + verificação de conclusão (OpenBot).
2. **Revisão de memória e verificação de conclusão no Apple Foundation Models local:** zero custo de token, enquanto OpenBot e Orca gastam a cota do usuário.
3. **Segurança por agente de verdade:** Keychain separado, Elinor isolada, passkey para gastos. Ninguém isola agentes (o Grok Bot admite isso, e o Orca e o OpenBot usam acesso total como padrão).
4. **Nativo:** ilha/notch, personagens que reagem ao estado real (estilo OSC 7501), app leve.
5. **Pessoal, não de equipe:** os outros miram Slack, Teams e PRs. O HeyChomp é a vida da pessoa (finanças, saúde, agenda, arquivos).

## 8. Próximos passos sugeridos
1. **Decidir o escopo do produto** (com você): qual parte desse quadro entra no HeyChomp e em que ordem.
2. **Protótipo P0 na Ada:**
   - driver Codex `app-server` + Claude Agent SDK;
   - fallback no estilo do Codync;
   - troca antes de bater o limite usando o `CodexUsage.swift`;
   - verificação de conclusão no AFM.
3. **Opcional:** instalar Ghidra (gratuito) para a REA decompilar os helpers nativos do Grok Bot (`sand-window-capture`, `sand-webauthn-signer`).
4. **Opcional:** rodar o OpenBot e o Codync de verdade, com o seu login, para observar com a REA (`capture-electron-scenario`) o que acontece na prática.

---

## Anexo: o que a análise da REA trouxe sobre o Grok Bot (`analyze-javascript-application`)

- **Execução:** cerca de 18,5 minutos. Foram 724 arquivos JavaScript analisados, sem nenhuma falha de leitura, 7,4 milhões de nós de AST e 17.793 achados. A cobertura semântica ficou parcial por limite de orçamento (331 incógnitas no grafo do app e 75 mil no grafo semântico).
- **Evidência completa:** `grokbot-evidence.json` (270 MB) no scratchpad da sessão, temporário. O hash do `app.asar` analisado é `e4ee91c2…`.
- **Arquitetura confirmada:**
  - O processo principal tem **zero handlers `ipcMain`**. A interface fala com o coordenador de agentes por **MessagePort** (`sand:coordinator-port`, `sand:render-trace-port`).
  - Os outros canais são só de inicialização (`sand:renderer-boot-gate-*`, `sand:boot-snapshot-sync`).
  - O preload expõe 12 APIs (21 membros) e há 6 módulos nativos ligados.
  - Ou seja: a interface conversa direto com o processo `node-agent-coordinator`, e o processo principal do Electron fica só com janelas e com o sistema operacional.
- **"Contradições de integridade":** a REA marcou 12. São os módulos `.node` que ficam fora do pacote (`app.asar.unpacked`), cujo hash declarado não bate com o conteúdo lido de dentro do pacote. É o esperado para arquivos que ficam fora dele, e não indica adulteração. Não foi conferido byte a byte.
- **Limite:** sem Hopper ou Ghidra, os módulos nativos (`sand-window-capture`, `sand-webauthn-signer` etc.) não foram decompilados.
