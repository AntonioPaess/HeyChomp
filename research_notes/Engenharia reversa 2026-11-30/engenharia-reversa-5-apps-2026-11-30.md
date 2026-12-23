# Engenharia reversa: Grok Bot, OpenBot, Orca, Codync, Herdr e Perssua → HeyChomp

30/11/2026. **Fase 2:** os 5 apps instalados em `/Applications`. Complementa a fase 1 (`engenharia-reversa-openbot-grokbot-2026-11-30.md`, que entra no `research_notes/` junto com este).

08/12/2026. **Fase 3:** Perssua 0.28.3 (seção 6). A pesquisa web sobre o produto já estava em `research_notes/Referências de orquestração para HeyChomp/perssua.md`. Esta seção traz o que só a leitura do app mostra e fecha lacunas daquela nota: a API real de invisibilidade, os fornecedores de telemetria e pagamento, e onde ficam as chaves.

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
| **Perssua** | 0.28.3 (canary, 11/11) | Montano Productions B.V. (Lucas Montano, time `8QHUN6GY8F`), `com.perssua.beta` | Electron + React 19 + helpers em Swift + llama.cpp/whisper.cpp | 716 MB | Fechado (o driver de áudio é fork GPL-3.0 do BlackHole) |

Cinco dos seis são Electron, de 355 a 716 MB. O HeyChomp nativo em Swift já sai na frente em peso, consumo e integração com o Mac. Só o Herdr segue o mesmo caminho.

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

## 6. Perssua (fase 3, 08/12/2026)

**Como foi feito:** análise estática do `/Applications/Perssua.app`, sem abrir o app nesta sessão. O DMG em `~/Downloads` (`Perssua-0.28.3-arm64.dmg`) foi montado só para leitura: o `app.asar` dele tem o mesmo SHA-256 do app instalado (`b47683ff…`), então é o mesmo build. O `app.asar` (413 MB, 46.690 arquivos) foi extraído com o script próprio. A REA analisou os 358 arquivos do próprio app (processo principal + bundles da interface), sem o `node_modules` (anexo no fim). Os binários nativos foram lidos com `otool`, `nm` e `strings`.

**Não é um app de agentes.** É um **copiloto de conversa ao vivo**: escuta o microfone ("ME") e o áudio da chamada ("THEY"), transcreve, lê a tela quando pedido e mostra sugestões numa bolha no notch. A descrição no `package.json` ainda diz "Your AI companion for LeetCode". Ele entra nesta análise pelo que tem em comum com o HeyChomp: notch, voz, transcrição local, leitura da tela e a ponte com Codex, Claude e Grok.

### Arquitetura
- **Um código, vários produtos ("flavors")** em `electron/flavors.js`: `full` (Perssua), `cody` ("System Design & LeetCode Coach", `com.perssua.cody`), `notetaker` e `reuniao`. Cada flavor liga ou desliga cerca de 30 recursos e remove do pacote o que não usa. O build instalado é o `full`, com tudo ligado, inclusive `stealthMode`.
- **Processo principal com 208 handlers `ipcMain`**, em 26 módulos (`ipc/*`): áudio, Apple Speech, Whisper local, LLM local, captura de tela, OCR, Codex OAuth, MCP OAuth, Obsidian, banco, janela etc. É o desenho oposto ao do Grok Bot, que tem zero `ipcMain` e usa MessagePort.
- **A interface é servida por um servidor HTTPS local** (`https://localhost:<porta fixa>`, com certificado autoassinado gerado pelo próprio app via `selfsigned` e `express`), e não por `file://`. As janelas usam `contextIsolation: true` e `nodeIntegration: false`.
- **Banco local SQLite** (`conversations.db`, via `better-sqlite3`), com as tabelas `sessions`, `messages` (mais um índice de busca de texto FTS5) e `transcriptions` (cada linha com `speaker` `ME` ou `THEY`).
- **Nuvem:** Firebase/GCP, projeto `strawberry-cb687` (Cloud Functions em `us-central1`). Login pelo navegador (`createDesktopLoginRequest` / `exchangeDesktopLoginCode`, retorno em `localhost:17657-17661`), Firestore (`users`, `assistants`, `feedback`, `usage`), Remote Config para ligar e desligar recursos e trocar prompts sem novo build. Pagamento pelo **Stripe**.
- **Telemetria:** PostHog (região EU), Sentry e Firebase Analytics. Isso responde a uma lacuna da nota web: a política de privacidade não nomeia esses fornecedores.

### Modelos
- **Provedores:** OpenAI (chave de API **ou login do ChatGPT**), Gemini (chave, inclusive a Live API por WebSocket), OpenRouter (chave própria ou crédito de teste dado pelo Perssua), API compatível qualquer (Ollama, LM Studio) e **LLM local** (`llama-server` do llama.cpp embutido, com Qwen 2.5 de 0,5B e 1,5B e Qwen3-VL 2B no catálogo). **Não há Claude como provedor.**
- **Login do ChatGPT:** `electron/codexAuth.js` refaz o OAuth com PKCE da Codex CLI. Usa o mesmo `client_id` público, as mesmas portas de retorno (1455 e 1457) e se identifica como `originator: codex_cli_rs`. Depois chama `chatgpt.com/backend-api/codex`. O token fica cifrado com `safeStorage` em `codex-auth.dat`. **É diferente do OpenBot**, que roda a própria `codex app-server` instalada pelo usuário. O Perssua se passa pela CLI, o que pode quebrar a qualquer mudança da OpenAI e é uma zona cinzenta dos termos de uso.
- **Modelo rápido para a primeira resposta** (`fastFirstInsight`): a primeira sugestão da sessão sai de um modelo pequeno (`gpt-5.4-mini`, ou `gemini-3.1-flash-lite`), com raciocínio desligado e teto de 420 tokens. A imagem da tela é reduzida para 1024 px. Os turnos seguintes usam o modelo escolhido. Com o login do ChatGPT não há troca, porque esse caminho não tem um modelo mini.
- **Modelo separado por tarefa:** análise, transcrição (`gpt-4o-transcribe`, `gpt-live-transcribe`, `gemini-3.5-transcribe`, Whisper local, Apple Speech), tradução e resumo ao vivo.
- **Compatibilidade por provedor:** `providerParameterContracts.js` e `providerCompatibility*` guardam quais parâmetros cada modelo aceita (temperatura, nível de raciocínio, teto de tokens) e aprendem com o erro, sem repetir a mesma chamada que falhou. `modelMigrations.js` troca sozinho os modelos aposentados.

### Voz e áudio (a parte mais próxima do HeyChomp)
- **Áudio do sistema por Core Audio Process Tap** (`perssua-audio-helper`, Swift, macOS 14.2+, `AudioHardwareCreateProcessTap` + dispositivo agregado). Não precisa de Gravação de Tela, só de `NSAudioCaptureUsageDescription`. **O HeyChomp já faz o mesmo** em `AudioEngine.swift` (`CATapDescription`).
- **Driver virtual como alternativa:** `Perssua.driver` é um **fork do BlackHole 0.6.1 (GPL-3.0)**, com a licença e o README dentro do bundle. O helper também cria um dispositivo "Multi-Output" para o usuário continuar ouvindo enquanto o áudio é desviado. O driver não está instalado nesta máquina (`/Library/Audio/Plug-Ins/HAL` só tem o do Parrot).
- **Três motores de transcrição local:**
  1. **Apple Speech** (`AppleSpeechHelper.app`, Swift): usa o `SpeechTranscriber` novo (macOS 26, preset `progressiveTranscription`), com gestão de idiomas instalados e do limite de idiomas reservados. Em Macs mais antigos, cai para o `SFSpeechRecognizer`. O HeyChomp usa o `DictationTranscriber` + `SpeechDetector` em `SpeechAnalyzerPipeline.swift`.
  2. **whisper.cpp** (`whisper-server` com Metal) + VAD **Silero v5.1.2** já incluído no pacote.
  3. Transcrição na nuvem (OpenAI, Gemini, OpenRouter).
- **Quem falou:** não há diarização. "ME" é o microfone e "THEY" é o áudio do sistema. Simples e bom o bastante para chamadas.
- **Cancelamento de eco** em WebAssembly (`webrtcaec3.js`), para o microfone não transcrever de novo o que sai do alto-falante.

### Tela, seleção e notch
- **Bolha no notch** (`notchBubble.js`, cerca de 850 linhas + preload de 720): janela transparente no topo da tela, que se expande e recolhe e pode ser fixada no notch ou solta. Clique atravessa a área vazia (formato nativo da janela, ou alternância de `setIgnoreMouseEvents` conforme o cursor). Tem histórico navegável, perguntas de continuação, idioma da resposta e um controle de **"eagerness"** (com que frequência a bolha se oferece sozinha), além de um tempo mínimo de exibição.
- **Gatilhos automáticos da bolha:** início da sessão, nova seleção de texto, pedido digitado ou intervalo periódico, cada um com seu teto de tokens. A tela só é capturada nesses momentos, não continuamente.
- **Texto selecionado:** por AppleScript (`osascript` lendo `AXSelectedText` do elemento focado), com coordenador e cooldown para não disparar várias vezes. Usa a permissão de Acessibilidade.
- **OCR:** chama o **Tesseract, se estiver instalado** (Homebrew), e não o Vision da Apple. Sem Tesseract, a imagem vai direto para o modelo.
- **Área de transferência:** quando ligado, lê o texto copiado **a cada 500 ms** e manda para a interface.
- **Haptics:** um módulo nativo mínimo (`haptics.m`, com o código-fonte junto no pacote) chama `NSHapticFeedbackManager` com o padrão "alignment" nos controles deslizantes do notch.

### Modo invisível ("stealth")
Isso fecha a lacuna da nota web ("nenhuma fonte diz a API usada"). Em `ipc/window-management/stealthModeApplication.js`:
- `setContentProtection(true)` em todas as janelas (no Mac vira `NSWindow.sharingType = .none`);
- esconde o ícone do Dock (`app.dock.hide()`), tira a janela da lista de janelas e apaga o título;
- janela sempre por cima no nível `screen-saver`, mostrada sem pegar o foco (`showInactive`).

**Limite:** desde o macOS 15, captura via ScreenCaptureKit pode incluir janelas com `.none` (ver a nota web, seção 2). Por isso os termos não garantem invisibilidade. **O HeyChomp não deve copiar isso.** Esconder a janela de quem está do outro lado da chamada é o recurso que mais traz risco de reputação e conflita com a regra do projeto de não esconder a captura do usuário.

### Ponte com Codex, Claude, Cursor e Grok (MCP)
- **Instalador de MCP** (`agentMcpInstaller.js`): adiciona o servidor `perssua` (`npx -y @perssua/mcp`, pacote npm separado, fora do app) em `~/.codex/config.toml`, `~/.claude.json`, `claude_desktop_config.json`, `~/.cursor/mcp.json` (por deep link do Cursor) e `~/.grok/config.toml`, com um comentário que marca a linha e permite remover depois. **Nesta máquina, nenhuma dessas configurações tem o `perssua`.**
- **Passagem de sessão** (`externalSessionHandoff.js`): o MCP grava um JSON de uso único em `<userData>/external-handoffs/<id>.json` e abre `perssua://session/start?handoff=<id>`. O app só lê ids validados dessa pasta, com teto de 2 MB e 15 minutos, e apaga o arquivo depois de ler. **Links com o pedido no próprio URL nunca enviam sozinhos**: qualquer página pode abrir `perssua://`, então o usuário sempre confirma.
- **Descoberta:** `~/.perssua/bridge.json` diz ao MCP onde ficam as pastas, o PID e o que esta versão aceita (`session-start`, `session-files`, `create-assistant`…). O arquivo existe nesta máquina, porque o app já foi aberto.
- **Ferramentas conectadas:** Notion (`mcp.notion.com/mcp`), Google Workspace (o OAuth passa por Cloud Functions do Perssua: `googleMcp`, `googleMcpOAuthToken`) e Obsidian (procura o plugin Local REST API nas portas 27123 e 27124). O uso de ferramentas segue três prompts configuráveis (decidir se usa, interpretar o resultado, próxima ação) e compactação automática por limite de tokens.

### Segurança e qualidade (o que achei)
| Ponto | Evidência | Leitura |
|---|---|---|
| **Chaves de API em texto puro.** As chaves de OpenAI, Gemini, OpenRouter e da API própria ficam no `localStorage` e em `settings.json`, sem cifra. Só o token do ChatGPT e o crédito de teste do OpenRouter usam `safeStorage`. | `settingsStore.js` (`openai_api_key`… gravados com `writeFileSync`), bundles da interface | Qualquer processo do usuário lê as chaves. O HeyChomp usa o Keychain. |
| ATS liberado (`NSAllowsArbitraryLoads: true`) | `Info.plist` | Desnecessário: o app só fala HTTPS, fora o localhost. |
| `disable-executable-page-protection` + `allow-jit`, sem sandbox | entitlements | Mais permissivo que o necessário para Electron. |
| Dependências de servidor no cliente: `firebase-admin`, `resend`, `react-scripts` | `package.json`, `node_modules` (1.107 pacotes) | Peso. Não achei chave de conta de serviço nem segredo privado: as únicas chaves embutidas são a do PostHog e a do Firebase Web, que são públicas por desenho. |
| Driver GPL-3.0 dentro de app fechado | `Perssua.driver/Contents/Resources/LICENSE` | O driver é um plug-in separado, então pode contar como "agregado". Mesmo assim, a GPL exige oferecer o código-fonte do fork. Não verifiquei se isso é oferecido. |
| Login do ChatGPT fingindo ser a Codex CLI | `codexAuth.js` | Frágil e com risco de termos de uso. |
| OCR depende do Tesseract externo | `ocrContext.js` | Sem Tesseract, perde o OCR. O Vision da Apple faria isso sem instalar nada. |
| Assinatura e notarização | `codesign`, `spctl` | OK: Developer ID, Hardened Runtime, notarizado. |

### O que o HeyChomp pega do Perssua
- **Modelo rápido para a primeira resposta:** responder primeiro com um modelo pequeno (ou o AFM local) e deixar o modelo grande para os turnos seguintes. Serve para a voz do Chomp.
- **Gatilhos e "eagerness" da ilha:** o usuário escolhe o quanto a ilha se oferece sozinha (seleção de texto, intervalo, início de sessão), com tempo mínimo de exibição e cooldown por gatilho.
- **ME/THEY por fonte de áudio:** microfone × Process Tap, sem diarização. Junto com o cancelamento de eco, é o caminho mais barato para um modo "reunião" do Gantt.
- **Gestão de idiomas do `SpeechTranscriber`:** instalar, listar e liberar idiomas e tratar o limite de reserva. Vale para o `SpeechAnalyzerPipeline`.
- **Passagem de sessão por arquivo de uso único + deep link com confirmação:** é o desenho certo para "o Claude ou o Codex mandam uma tarefa para o HeyChomp". Também vale o `bridge.json` dizendo quais capacidades a versão aceita.
- **Tabela de compatibilidade por modelo** que aprende com o erro de parâmetro, sem repetir a chamada.
- **Haptics no notch:** é a pendência de haptics do Mac (lote de 17/11) com uma implementação de 20 linhas.

**Onde o HeyChomp já é melhor:** nativo (contra 716 MB), Keychain em vez de chaves em texto puro, Vision em vez de Tesseract, AFM local em vez de baixar o llama.cpp e modelos Qwen, e nenhum modo invisível.

---

## 7. Quadro comparativo

| Capacidade | Grok Bot | OpenBot | Orca | Codync | Herdr | Perssua | **HeyChomp hoje** |
|---|---|---|---|---|---|---|---|
| Onde roda o cérebro | Nuvem Cursor | Local | Local (+ nuvem para bots) | Local | Local | Local + nuvem (Firebase) | Local + AFM |
| Usa as suas assinaturas | Não | Sim | Sim | Sim | Sim | ChatGPT (fingindo ser a Codex CLI) ou chaves | Parcial (Codex/Claude na Ada) |
| Fallback entre provedores | Escondido | Sim, se o turno não agiu | Só troca de conta | **Sim, no mesmo turno** | Não | Não (troca o modelo só na primeira resposta) | Não |
| Troca antes de bater o limite | ? | Entre contas | Não | Não | Não | Não | **Base pronta (`CodexUsage.swift`)** |
| Memória | Por Bot + "Dream" | Revisão em segundo plano | SOUL/MEMORY.md + arrumação noturna | Markdown por bot | Não | Histórico local + busca FTS5 | Histórico de conversa |
| Verificação de conclusão | ? | **Sim (finish check)** | ? | ? | Não | Não | Não |
| Aprovações | **Passkey para gastos, cofre, 1Password** | 3 níveis (doc diz acesso total) | Full access padrão | Cartões | Não | Confirmação nos links `perssua://` | Regras de voz/microfone |
| Computer use | Daemon local | `cua-driver` | **Swift nativo (AX + SCK)** | ScreenCaptureKit | Não | Captura de tela + seleção via AppleScript + Tesseract | **Swift nativo (OCR, tela, janelas)** |
| Apps da Apple | **Mail, iMessage, Notas, Lembretes, Calendário, Contatos** | AppleScript | ? | ? | Não | Google Workspace, Notion, Obsidian (MCP) | Calendário, Lembretes |
| Voz | Chamada com 1 Bot | Realtime + `ask_agent` | Ditado | Ditado local | Não | **Transcrição ao vivo ME/THEY (Apple Speech, whisper.cpp, nuvem)** | **Voz com personagens** |
| Interface no Mac | Janela + menu bar | Janela | IDE | Janela | Terminal | Overlay + **bolha no notch** (com modo invisível) | **Ilha/notch + personagens + faísca** |
| Peso | 355 MB | 621 MB | 663 MB | 711 MB | 59 MB | 716 MB | Nativo |

---

## 8. O que o HeyChomp pega de cada um, e onde fica melhor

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

**Do Perssua (fechado: só o comportamento):**
- Modelo rápido para a primeira resposta, e o modelo grande para os turnos seguintes.
- Gatilhos e "eagerness" da ilha, com tempo mínimo de exibição.
- ME/THEY por fonte de áudio (microfone × Process Tap) + cancelamento de eco, para o modo reunião.
- Passagem de sessão por arquivo de uso único + deep link com confirmação.
- **Não pegar:** modo invisível, chaves em texto puro e login fingindo ser a Codex CLI.

**Onde o HeyChomp fica melhor que todos:**
1. **Troca antes de bater o limite entre provedores** (ninguém faz) + retomada no meio do turno (Codync) + verificação de conclusão (OpenBot).
2. **Revisão de memória e verificação de conclusão no Apple Foundation Models local:** zero custo de token, enquanto OpenBot e Orca gastam a cota do usuário. O Perssua embute llama.cpp e modelos Qwen para ter um modelo local; o HeyChomp já tem o AFM no sistema.
3. **Segurança por agente de verdade:** Keychain separado, Elinor isolada, passkey para gastos. Ninguém isola agentes (o Grok Bot admite isso, e o Orca e o OpenBot usam acesso total como padrão).
4. **Nativo:** ilha/notch, personagens que reagem ao estado real (estilo OSC 7501), app leve.
5. **Pessoal, não de equipe:** os outros miram Slack, Teams e PRs. O HeyChomp é a vida da pessoa (finanças, saúde, agenda, arquivos).

## 9. Próximos passos sugeridos
1. **Decidir o escopo do produto** (com você): qual parte desse quadro entra no HeyChomp e em que ordem.
2. **Protótipo P0 na Ada:**
   - driver Codex `app-server` + Claude Agent SDK;
   - fallback no estilo do Codync;
   - troca antes de bater o limite usando o `CodexUsage.swift`;
   - verificação de conclusão no AFM.
3. **Opcional:** instalar Ghidra (gratuito) para a REA decompilar os helpers nativos do Grok Bot (`sand-window-capture`, `sand-webauthn-signer`).
4. **Opcional:** rodar o OpenBot e o Codync de verdade, com o seu login, para observar com a REA (`capture-electron-scenario`) o que acontece na prática.
5. **Perssua, se valer a pena:** ler o pacote npm `@perssua/mcp` (fora do app) para ver as ferramentas que ele dá ao Codex e ao Claude. Precisa do seu OK para baixar.
6. **HeyChomp, a partir do Perssua:** haptics no notch (`NSHapticFeedbackManager`), "eagerness" da ilha e modelo rápido na primeira resposta da voz. São mudanças pequenas e cabem em lotes separados.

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

---

## Anexo: o que a análise da REA trouxe sobre o Perssua (`analyze-javascript-application`, 08/12/2026)

- **Execução:** cerca de 5 minutos (306 s). Foram 358 arquivos JavaScript do próprio app (processo principal `electron/` + bundles da interface `build/static/js/`), sem nenhuma falha de leitura: 2,1 milhões de nós de AST, 885 módulos e 9.530 achados. Os outros 42.800 arquivos do pacote (`node_modules`) ficaram fora de propósito.
- **Evidência completa:** `perssua-evidence.json` (642 MB), no scratchpad da sessão, temporário. O SHA-256 do `app.asar` analisado é `b47683ff…`, o mesmo do DMG.
- **Cobertura parcial:** a cobertura semântica bateu no teto de 100 mil incógnitas, e a REA não conseguiu provar quem carrega cada arquivo como Electron ("electron_applicability" desconhecida em todos). Por isso o resumo de fronteiras do Electron dela saiu **zerado** (0 janelas, 0 preloads, 0 handlers provados). **Os números de IPC desta seção (208 handlers `ipcMain`, 26 módulos) vêm da leitura direta do código, não da REA.** Na próxima rodada, apontar a REA para `electron/main.js` como entrada e aumentar `semantic_precision.alias_selections` pode fechar isso.
- **"Contradições de integridade":** a REA marcou 6, todas em módulos `.node` que ficam fora do pacote (`app.asar.unpacked`: `better-sqlite3`, `fsevents`, `skia`). É o mesmo caso do Grok Bot: o esperado para arquivos fora do pacote, sem indicar adulteração. A assinatura do app passou no `codesign` e no `spctl` (notarizado).
- **Limite:** os helpers nativos (`apple-speech-helper`, `perssua-audio-helper`, `Perssua.driver`) não foram decompilados (não há Hopper nem Ghidra). O que está na seção 6 sobre eles vem de `otool -L`, `nm -u` (símbolos importados do framework Speech) e `strings`.
