# Engenharia reversa: OpenBot e Grok Bot → HeyChomp

30/11/2026. Fase 1: leitura do código-fonte (OpenBot) e da documentação pública (Grok Bot).

**Como foi feito:**
- **OpenBot:** código público, commit `3b65eaa` (30/11/2026), versão 0.81.3. São cerca de 520 mil linhas de TypeScript: backend com 182 mil, main com 146 mil e renderer com 188 mil.
- **Grok Bot:** páginas públicas do produto, da documentação e do changelog, mais as notas de 18/11 em `research_notes/`. O app não foi usado, porque exige plano pago.
- **REA:** ainda não foi usada. A ferramenta não está instalada nesta máquina; ver "Próximos passos".

**Licenças:**
- OpenBot: PolyForm Noncommercial. Dá para estudar o funcionamento, mas não copiar o código.
- Grok Bot: produto fechado. Só o comportamento pode servir de referência.

---

## 1. OpenBot: o que existe por dentro

### Arquitetura
- O app é Electron com SolidJS na interface e Bun e Effect no backend. Os dados ficam em SQLite (`openbot.db`), que é a fonte da verdade de agentes, conversas, filas e vínculos de sessão com cada provedor.
- **O OpenBot não tem modelo próprio.** Ele controla as CLIs que o usuário já paga:
  - **Codex:** sobe `codex app-server` e fala JSON-RPC (`thread/start`, `thread/resume`, `thread/fork`, `turn/start`, `turn/steer`, `turn/interrupt`). Arquivo: `src/backend/app-server-client.ts`.
  - **Claude:** usa o Claude Agent SDK, que inicia o executável do Claude Code num grupo de processos próprio. Arquivo: `src/backend/claude-client.ts`, com 4,3 mil linhas.
  - **Outros:** Grok, Gemini, OpenCode, Kimi, Cursor, Copilot, Pi, OpenRouter, DeepSeek e outros, pelo protocolo ACP (`acp-*.ts`).
- Os logins ficam nas pastas das próprias CLIs (`~/.codex`, `~/.claude`…). O OpenBot não copia credenciais.

### Troca de modelo (o ponto que mais interessa à Ada)
Tudo está em `docs/architecture/providers.md`, na seção "Backup models and failover", e no código.

1. **Lista de modelos reserva por agente:** até 8, guardada em `AgentBackupModels`.
2. **Limite de uso do plano:**
   - O `UsageLimitGate` segura a fila de todos os agentes naquela conta e modelo até o reset.
   - Enquanto isso, o agente vai para o primeiro modelo reserva livre.
   - O modelo original fica guardado em `usageLimitReturn`, e o agente volta para ele quando o bloqueio termina.
3. **Erro do provedor:**
   - Causas tratadas: billing, indisponibilidade, rate limit, autenticação, rede e timeout.
   - **Só troca se o turno ainda não fez nada** (nenhum texto, nenhuma ferramenta). Nesse caso a mensagem volta para a fila e roda de novo no modelo reserva, sem banner de erro. O modelo que falhou fica fora por 10 minutos.
   - **Se o turno já agiu, ele falha normalmente.** É um trade-off: evita fazer o mesmo trabalho duas vezes, mas não salva o turno.
4. **Rodízio entre contas do mesmo provedor, antes de bater o limite** (`provider-account-pool.ts`):
   - Uma conta só é usável enquanto tem folga de 15% (janelas de até 24 h) ou de 5% (janelas maiores).
   - Escolhe a conta menos usada.
   - **O "troca preventiva" que o relatório de 18/11 sugeria como ideia nova já existe aqui, entre contas.** Entre provedores diferentes, continua reativo.
5. **Troca pedida no meio do trabalho:** fica pendente em `pendingRuntime` e só vale no próximo turno. Antes disso, as sessões antigas são encerradas e cada conversa recebe um pacote de contexto no provedor novo.
6. **Pacote de contexto da troca** (`agent/handoff-history.ts`):
   - Teto de 32 mil caracteres: 24 mil para mensagens recentes, 4 mil para as antigas, 2 mil para passos e 2 mil para o cabeçalho.
   - Rotinas usam um teto de 8 mil caracteres.
   - Segredos são apagados do texto, e cada mensagem leva um ID para o agente buscar o resto com `history_read`.
7. **Leitura de uso com cuidado:** no máximo uma leitura por conta a cada cerca de 4 minutos. Depois de uma falha, espera 5, 10, 20 e 40 minutos, até 1 hora. Motivo: o endpoint de uso do Claude devolve erro 429 por mais de uma hora se for consultado demais.

### Ferramentas que os agentes recebem
- **Coordenação:** `send_message`, `start_task`, `wait_for`, `interrupt_agent`, `list_agents`, `create_agent`, `update_agents`, `update_profile`.
- **Memória e histórico:** `remember`, `search_memories`, `list_memories`, `history_search`, `history_read`.
- **Skills:** `create_skill`, `revise_skill`, `install_local_skill`, `list_local_skills`.
- **MCP e rotinas:** `save_mcp_server`, `test_mcp_server`, `create_routine`, `routine_no_update`, `routine_report_failure`.
- **Busca de ferramentas sob demanda:** `tool_search`, `tool_describe`, `tool_call`. O modelo não recebe o catálogo inteiro de uma vez.
- **Extras:** um CRM (`crm_*`) e uma camada de dados com tabelas (`query_data`, `execute_data`).

### Peças que vale estudar
- **Verificação de conclusão** (`agent/finish-check.ts`): depois da resposta, uma chamada curta avalia se o pedido foi atendido. Responde done, continue, user, blocked ou waiting, mais o que falta, com prazo de 30 s. Se faltar algo, o agente continua sozinho. **Isso corrige o defeito clássico de "o agente disse que fez e não fez".**
- **Revisão de memória em segundo plano** (`agent/memory-review.ts`):
  - Roda a cada 20 turnos, ou após 15 minutos parado com 3 ou mais turnos novos, ou quando o chat é limpo.
  - É uma chamada sem ferramentas no modelo mais barato do mesmo provedor e lê até 200 mensagens.
  - Transforma correções do usuário em skills ou memórias.
  - O agente principal fica proibido de gastar o turno salvando memória. Na medição deles, o turno de correção caiu de cerca de 63 mil para 20 mil tokens.
- **Compactação de contexto** (`agent/context-compaction.ts`): começa a 80% da janela e para se compactar não estiver resolvendo.
- **Rotinas silenciosas:** a execução pode terminar com `[[no-update]]`, e ninguém é notificado.
- **Voz ao vivo** (`agent/live-voice.ts`): usa o Realtime da OpenAI pela conta do Codex do usuário. O áudio vai direto do cliente à OpenAI, e a voz chama uma ferramenta `ask_agent` que repassa a pergunta ao agente. **É exatamente o desenho "a voz fala com o Chomp e ele delega".**
- **Computer Use:** usa o `cua-driver`, um binário MIT de terceiros, rodando como daemon iniciado diretamente pelo app. Assim a permissão de Gravação de Tela e Acessibilidade fica atribuída ao OpenBot. É o mesmo problema de responsabilidade TCC que o HeyChomp já enfrentou (lançar só via LaunchServices).
- **Permissões por agente:** três níveis, "Workspace only", "Ask first" e "Full access". O agente não consegue aumentar o próprio acesso.

### Pontos fracos do OpenBot (onde o HeyChomp ganha)
| Problema | Evidência | O que o HeyChomp faz melhor |
|---|---|---|
| Segurança fraca por padrão. O `SECURITY.md` ainda diz `danger-full-access` + `approvalPolicy: never`, enquanto o código já tem três níveis: documentação contraditória. | `SECURITY.md` × `docs/architecture/structure.md` | Cartões de aprovação nativos, credenciais no Keychain por agente e nada de "acesso total" como caminho comum |
| Peso: Electron com cerca de 520 mil linhas, versão nova quase todo dia e nenhum backport. | `SECURITY.md`, contagem de linhas | App nativo em Swift: leve, com notch/ilha, energia, Keep Awake e controle real do Mac |
| A troca entre provedores só acontece se o turno ainda não agiu. Um turno longo que cai no meio se perde. | `providers.md` | Retomada do meio do turno: o agente novo verifica os passos já feitos antes de refazer (ideia do Codync) |
| Troca preventiva só entre contas, não entre provedores | `provider-account-pool.ts` | Troca preventiva Codex→Claude usando a leitura do `CodexUsage.swift` |
| Tarefas no mesmo workspace sem trava de arquivo (está documentado) | `agents.md` | Uma tarefa de escrita por pasta, ou worktree por tarefa |
| Controle de tela via binário de terceiros | `computer-use.md` | APIs nativas (Accessibility, ScreenCaptureKit, EventKit) já usadas no HeyChomp |
| Foco em equipe e servidor (Slack, Discord, Telegram, WhatsApp, Stripe, Cloudflare) | `structure.md` | Foco pessoal e local, com personagens e a ilha como interface |

---

## 2. Grok Bot: o que dá para saber sem pagar

Fontes: `grok.com/product/bot`, `docs.grok.com/grok-bot`, `grok.com/news/grok-bot-1-0` e `grok.com/product/bot/changelog`, lidas em 30/11.

**O que é e onde roda:**
- "Colegas de IA" que trabalham em **um computador na nuvem** compartilhado, com navegador, sistema de arquivos e terminal. Cada Bot tem a própria tela.
- O Bot principal é o ponto de contato e coordena os outros. Também pode passar trabalho de código para os Cursor Cloud Agents.
- Plataformas: macOS e iOS. Pelo changelog também há Windows e Linux. É feito com a Cursor; o download aponta para `api2.cursor.sh`, e em 30/11 a "Cursor virou Grok Build".
- Versão 1.2.0 em 16/11. Não achei mudanças depois de 18/11.

**Recursos:**
- Slack e Teams com Bots "multiplayer".
- Participação em chamadas (Meet, Zoom, Teams).
- Aprender uma tarefa por demonstração.
- Sugestões proativas.
- Marketplace de Bots.
- Aprovação antes de enviar, gastar, apagar ou publicar.
- Cofre (Vault) para logins e cartões, fora do alcance do modelo.

**No computador local** (pelo changelog): automações que controlam o desktop, conectores locais ("Runs on your computer"), comandos de shell e Quick Chat que enxerga a página aberta.

**Memória:**
- Por Bot: preferências, regras e diário de trabalho com datas.
- Uma parte compartilhada entre todos ("About you": nome, fuso).
- O próprio Bot decide o que lembrar, e a documentação avisa que a memória pode ficar desatualizada.

**Modelo:** não há seletor nem fallback visível. O usuário não sabe qual modelo respondeu.

**Pontos fracos para o caso do HeyChomp:**
- Tudo na nuvem deles: os dados e as sessões ficam no backend da xAI/Cursor.
- Pago: Premium, Super ou Ultra.
- A documentação admite que **"Bots separados não são uma fronteira de segurança"**: todos compartilham o mesmo computador, os mesmos logins e o mesmo cofre.
- Não usa as assinaturas que o usuário já tem (Codex, Claude).

**Pontos fortes que vale copiar:** a experiência de "colega" (proativo, entrega trabalho pronto), aprender por demonstração, rotinas por Bot com gatilho, cofre de credenciais e cartões de aprovação.

---

## 3. Síntese para o HeyChomp: juntar os dois e melhorar

| Camada | Pegar do Grok Bot | Pegar do OpenBot | Melhorar no HeyChomp |
|---|---|---|---|
| Interface | Bot principal como "colega" proativo | — | Chomp na ilha/notch, faísca no cursor, voz que delega |
| Modelos | — | Drivers de CLI (Codex `app-server`, Claude Agent SDK, ACP); reservas por agente; rodízio de contas | Troca preventiva entre provedores e retomada no meio do turno |
| Contexto | — | Pacote de contexto com teto e `history_read` | Mesmo pacote, com a lista de passos já concluídos |
| Memória | Memória por Bot + "About you" | Revisão em segundo plano no modelo barato | Revisão feita localmente pelo Apple Foundation Models (sem custo de token) |
| Qualidade | — | Verificação de conclusão | Verificação local no AFM antes de avisar "pronto" |
| Rotinas | Rotinas por Bot com gatilho | `no_update` / `report_failure` | Rotinas que aparecem na ilha só quando há novidade |
| Segurança | Cofre, aprovação para enviar/gastar | Níveis de acesso por agente | Keychain por agente, Elinor isolada, pagamento sempre com confirmação |
| Controle do Mac | Automação de desktop | `cua-driver` | APIs nativas em Swift, que o HeyChomp já tem |

---

## 4. Próximos passos sugeridos

1. **Instalar a REA** (`npx rea-agents setup`), que adiciona um servidor MCP na configuração do Claude Code. Precisa do seu OK.
2. **Grok Bot com a REA, sem pagar:** o app de Mac pode ser baixado. Analisar o pacote (provavelmente Electron, vindo da Cursor) mostra sem login como ele faz controle local, conectores e a ponte com a nuvem. Precisa do seu OK para baixar.
3. **OpenBot rodando:** instalar o app (você autorizou) e observar com a REA o tráfego, os processos que sobem e as permissões. Isso confirma o que o código diz.
4. **Protótipo P0 na Ada:** driver do Codex via `app-server` + Claude via Agent SDK, com reserva e pacote de contexto. Começar depois que a sessão do redesign terminar o push.
