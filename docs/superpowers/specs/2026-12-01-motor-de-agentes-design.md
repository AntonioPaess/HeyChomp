# Motor de agentes do HeyChomp: design

01/12/2026. Branch `feature/motor-de-agentes`. Status: **aprovado pelo usuário em 05/12/2026** ("mete bala").

Leitura de apoio: `research_notes/Engenharia reversa 2026-11-30/` (engenharia reversa de Grok Bot, OpenBot, Orca, Codync e Herdr).

## 1. Intenção

O HeyChomp está virando "uma empresa dentro de um buddy no notch": o Chomp e os cinco especialistas (Rita, Ada, Gantt, Elinor, Toni) cuidam da vida pessoal e de empresas e projetos, e criam bots como no Grok Bot e no OpenBot. O usuário quer que o HeyChomp seja o melhor entre esses apps: usar **qualquer provedor ou modelo**, ter **o melhor fallback** e **pedir permissão antes de agir**.

O motor de agentes é a fundação de tudo isso. Hoje cada provedor é uma ilha:
- **Codex:** roda pelo `codex app-server` (`CodexCodingAgent.swift`).
- **Claude:** usa o Agent SDK num processo Node e exige que o usuário aponte a pasta do SDK e uma chave de API (`ClaudeCodingAgent.swift`).
- **Modelo da Apple:** serve só para o chat e a voz do Chomp (`AppleLocalChatEngine.swift`).
- **Ferramentas do Mac:** ler a tela, desenhar e Keep Awake existem só como ferramenta do modelo da Apple (`SiegDesktopTool.swift`).
- **Não existe:** camada comum aos provedores, escolha de modelo por tarefa, fallback ou ponto de verificação de ações.

## 2. Objetivos (desta entrega)

1. **Uma camada única de provedores, plug-and-play.** O app detecta sozinho o que já está instalado e logado e ativa com um clique. Entram nesta entrega:
   - **Assinaturas via CLI:** Codex (`app-server`), Claude Code (CLI ou Agent SDK, detectado sem o usuário apontar pastas), Gemini CLI, Grok (CLI da xAI), Cursor Agent e OpenCode. Os que falam ACP entram por um driver ACP comum.
   - **Chaves de API:** OpenAI, Anthropic, Google, xAI, OpenRouter e qualquer endpoint compatível com a API da OpenAI.
   - **Modelos locais:** Ollama e LM Studio (por exemplo, Qwen), pelos endpoints locais compatíveis com OpenAI.
   - **Apple:** modelo no dispositivo e Private Cloud Compute (`FoundationModels`).
2. **A conversa pertence ao app, não ao provedor.** O histórico e o resumo de contexto ficam no HeyChomp. Qualquer modelo pode assumir uma conversa.
3. **Fallback de primeira**, juntando o melhor de Codync e OpenBot:
   - lista ordenada de modelos reserva por agente;
   - troca ao detectar limite de uso, rate limit, sobrecarga, autenticação, rede, timeout ou falha ao iniciar;
   - "descanso" do modelo que falhou conforme a causa (até o reset informado, ou escalonado: 1, 5, 25 e 60 min);
   - **continuação no meio do turno:** o modelo novo recebe o que já foi feito e verifica antes de refazer;
   - volta ao modelo principal só na fronteira do próximo turno;
   - **troca preventiva**, antes de bater o limite, usando a leitura de uso que o app já faz (`CodexUsage.swift` e o uso do Claude).
4. **Escolha de modelo por tarefa.** Uma tabela "tipo de tarefa → modelo preferido" (roteiro, código, pesquisa, triagem, resumo…), com preferência por agente e por bot. A triagem do pedido roda no modelo da Apple. A tabela é um arquivo de dados que a pesquisa mensal da Ada vai atualizar numa entrega futura.
5. **Um catálogo único de ferramentas**, oferecido a todos os provedores. As ferramentas do Mac (ler a tela, desenhar, Keep Awake, clima, contexto dos especialistas, perguntar à Ada) deixam de ser exclusivas do modelo da Apple. Cada tipo de provedor as recebe no seu formato:
   - `Tool` do FoundationModels;
   - um servidor MCP local para as CLIs;
   - function calling para APIs e voz em tempo real.
6. **Voz com qualquer modelo.** Dois caminhos:
   - **Pipeline:** reconhecimento de fala da Apple → modelo escolhido → voz do Chomp (o que já existe, mas ligado ao roteador em vez de só ao modelo da Apple).
   - **Tempo real (fala direto com fala):** OpenAI Realtime, como o HeyClicky usa, com o catálogo de ferramentas, para que a voz também mexa na tela e desenhe. Gemini Live fica para depois.
   - Comportamento: o Chomp responde na hora (modelo rápido) e passa o trabalho longo a um especialista por trás, como o `ask_agent` do OpenBot.
7. **A tomada de permissões.** Toda ação com efeito fora do app (enviar, apagar, publicar, gastar, escrever arquivo, controlar a tela) passa por um único ponto de verificação antes de acontecer. Nesta entrega, a regra é simples:
   - pergunta ao usuário, com um cartão "permitir uma vez / sempre para este bot / negar";
   - ou libera conforme o nível de acesso que o usuário deu ao bot.
   - **O Aegis (nome a mudar), TCC do usuário, entra depois no lugar dessa regra**, plugado nessa tomada. **Não desenvolver o Aegis agora.**
8. **Verificação de conclusão.** Ao fim de um turno, uma chamada barata (modelo da Apple primeiro) julga se o pedido foi atendido ("feito / continuar / precisa do usuário / bloqueado"). Se faltar algo, o agente continua sozinho.
9. **Nunca travar em silêncio.** Toda espera mostra o motivo ("aguardando reset do Codex às 14h", "trocou para Claude"), e uma fila parada tem nova tentativa automática.

## 3. Fora desta entrega

- O Aegis em si: política, detecção, laboratório. Só a tomada entra.
- O cofre de senhas e credenciais (é o item seguinte do roadmap). A tomada só precisa aceitar, no futuro, referências a segredos em vez dos segredos em si.
- Projetos, sandboxes, criação de bots e conselho (item 3 do roadmap). O motor só não pode impedir isso: precisa aceitar "agente" e "projeto" como parâmetros.
- App do iPhone, conectores (YouTube, anúncios, e-mail, Saúde, Apple Pay), modo de tampa fechada e a automação da pesquisa mensal.
- O visual Gelo, que está na sessão paralela (`design/visual-gelo`).
- Gemini Live e outros modelos de voz em tempo real além da OpenAI.

## 4. O que não pode acontecer (anti-objetivos)

- Dar acesso total a um bot por padrão.
- Entregar segredos (senhas, tokens, chaves) ao modelo.
- Copiar código do OpenBot. A licença dele é não comercial; serve só como referência de comportamento. Codync e Herdr (Apache 2.0) e Orca (MIT) podem ser reaproveitados com atribuição.
- Fila parada sem explicação; resposta perdida; trocar de modelo no meio de uma ação já executada sem avisar o modelo novo.
- Quebrar o que já funciona: salas da Ada com Codex e Claude, chat e voz do Chomp, ferramentas do Mac. Os 528 testes atuais continuam passando.
- Abrir o microfone ou reproduzir voz em teste sem autorização atual do usuário.

## 5. Restrições

- **App:** Swift e SwiftUI, macOS (o código atual usa `@available(macOS 27.0, *)` para o FoundationModels). Identificador `com.heychomp.mac`, time `JZ8TU3BZ38`.
- **PCC:** o entitlement está liberado para a conta. O App ID `com.heychomp.mac` precisa ser registrado no portal, com a capacidade ativada. Até lá, o motor trata o PCC como "indisponível" sem quebrar.
- **Offline:** o PCC roda nos servidores da Apple e precisa de internet. Sem rede, só o modelo no dispositivo e os modelos locais (Ollama, LM Studio) funcionam. O roteador precisa saber disso.
- **Arquivos:** CRLF. O `project.pbxproj` não usa grupos sincronizados, então cada `.swift` novo dentro do target precisa ser registrado à mão.
- **Paralelismo:** a sessão de design trabalha em outro worktree e mexe em Views, `DesignSystem.swift` e assets. O motor deve mexer o mínimo possível em Views. A interface nova desta entrega (lista de provedores, escolha de modelo, cartão de permissão) é pequena e precisa ser combinada com a sessão de design.
- **Regras do projeto:** uma IA por checkout; commits sem coautoria de IA; `CURRENT_WORK.md` atualizado a cada lote; instalação só pelo fluxo que preserva o Keep Awake.

## 6. Abordagens consideradas

| | Como é | Ganha | Perde |
|---|---|---|---|
| **A. Motor dentro do app** | Camada única em Swift rodando no processo do HeyChomp | Mais rápido de entregar; reaproveita tudo | Fechar ou travar o app derruba os bots; atrapalha bots 24 h, Mac fechado e iPhone |
| **B. Motor como serviço em segundo plano** | Processo próprio que liga com o Mac e é dono de bots, filas e rotinas; app, ilha e iPhone são só telas | Bots sobrevivem ao app; casa com tampa fechada e iPhone; a tomada de permissões fica isolada (bom para o Aegis); é o mesmo serviço que um dia sobe para a nuvem | Mais trabalho no começo: comunicação entre processos, ciclo de vida, assinatura do helper |
| **C. Embutir o host do Codync** | Sidecar em Rust (Apache 2.0) | Muitas funções de saída | Arquitetura alheia, 96 MB, difícil integrar Apple e Aegis, foge do Swift |

**Escolhida pelo usuário: B, em etapas.**
- **Etapa 1 (esta entrega):** o motor é escrito como uma biblioteca separada, com fronteira por mensagens (pedidos e eventos codificáveis), e **roda dentro do app**.
- **Etapa 2:** o mesmo motor passa a rodar num serviço em segundo plano (LaunchAgent via `SMAppService`, comunicação por XPC), sem reescrever a lógica. App, ilha e, depois, o iPhone viram clientes.
- **Etapa 3, futura:** o mesmo serviço numa sandbox na nuvem por projeto.

## 7. Desenho

### 7.1 Peças

```text
 App (telas, ilha, voz)  ──pedidos/eventos──►  ChompEngine
                                                 ├─ Catálogo de provedores (detecção + drivers)
                                                 ├─ Conversas e pacote de contexto (dono do histórico)
                                                 ├─ Roteador (tipo de tarefa → modelo; triagem no modelo da Apple)
                                                 ├─ Fallback (gatilhos, descanso, retorno, troca preventiva)
                                                 ├─ Catálogo de ferramentas (Mac) → adaptadores por provedor
                                                 ├─ Tomada de permissões (ActionGate) ← regra simples hoje, Aegis depois
                                                 └─ Verificação de conclusão
```

- **ChompEngine:** biblioteca Swift (pacote local no repositório), sem dependência de SwiftUI. A fronteira com o app são tipos `Codable` (pedidos, eventos, estados), para que a etapa 2 só troque o transporte.
- **Drivers de provedor:** um protocolo comum. Cada driver declara as suas capacidades (ferramentas, streaming, visão, voz em tempo real, janela de contexto, custo, se precisa de rede, se exige login) e se está disponível agora.
  - **Codex:** reaproveitar o `codex app-server` já existente.
  - **Claude Code:** detectar o `claude` instalado e logado. Preferir a CLI em modo de streaming JSON (sem exigir a pasta do SDK); manter o Agent SDK como alternativa.
  - **Gemini, Grok, Cursor e OpenCode:** um driver ACP comum, mais detecção dos binários.
  - **APIs e locais:** um driver "compatível com OpenAI" (OpenAI, xAI, OpenRouter, Ollama, LM Studio) e drivers nativos para Anthropic e Google.
  - **Apple:** driver do FoundationModels (no dispositivo e PCC).
- **Chaves de API:** guardadas no Keychain, nunca em arquivo nem no histórico. Configurá-las é a única interface de credencial desta entrega; o cofre completo vem depois.

### 7.2 Conversa, contexto e troca de modelo

- O histórico vive no app. A sessão nativa de cada provedor é só "o que o modelo lembra agora".
- **Pacote de contexto na troca:** último resumo, mensagens recentes, plano em aberto, arquivos alterados, comandos executados e, se a troca for no meio do turno, quem parou, por quê e o que cada um fez. Teto de tamanho (referência: cerca de 32 mil caracteres, ou um décimo da janela de contexto do modelo de destino, o que for menor). Segredos são removidos.
- Uma ferramenta `history_read` / `history_search` deixa o modelo buscar o que ficou de fora.
- **Retorno:** o agente volta ao modelo principal só no início de um turno. Uma troca manual feita durante um turno fica pendente até o próximo.

### 7.3 Fallback e troca preventiva

| Causa | Ação | Descanso do modelo que falhou |
|---|---|---|
| Limite de uso do plano | Trocar para o próximo da lista | Até o reset informado (ou 1 h) |
| Sem crédito | Trocar | 6 h |
| Rate limit / sobrecarga | Trocar | 1, 5, 25, 60 min (escalonado) |
| Autenticação | Trocar e avisar o usuário | Até o usuário relogar |
| Rede / timeout / falha ao iniciar | Nova tentativa curta, depois trocar | 10 min |
| Recusa do modelo, limite de saída | **Não troca** | — |

- **Troca preventiva:** quando a leitura de uso indicar que o modelo atual está perto do limite, o próximo turno já começa no reserva. Referência inicial: folga de 15% em janelas de até 24 h e de 5% nas maiores; calibrar com uso real.
- **Ritmo de leitura de uso:** no máximo uma leitura a cada cerca de 4 min por conta, com espera crescente após falha, porque o endpoint do Claude bloqueia por mais de uma hora quando consultado demais.
- **Codex:** ele devolve rate limit e sobrecarga como texto comum de resposta. A troca preventiva cobre esse ponto cego; reconhecer esses textos é um extra.
- Toda troca aparece na conversa numa linha discreta ("Ada trocou para Claude: limite do Codex até 14h").

### 7.4 Roteador

- **Entrada:** pedido, agente (e, no futuro, projeto/bot), se é voz, se há rede.
- **Triagem:** o modelo da Apple classifica o tipo de tarefa. Sem modelo da Apple, uma regra simples por palavras.
- **Tabela:** arquivo de dados versionado (tipo de tarefa → lista ordenada de modelos), começando com valores definidos à mão. Preferências do usuário por agente sobrepõem a tabela.
- **Saída:** modelo principal + lista de reservas para aquele turno.

### 7.5 Ferramentas e a tomada de permissões

- O catálogo descreve cada ferramenta uma vez (nome, descrição, parâmetros, **se tem efeito fora do app**), e cada adaptador traduz para o formato do provedor.
- **Ferramentas com efeito passam obrigatoriamente pelo `ActionGate`** antes de executar:
  - entrada: agente, ferramenta, alvo, parâmetros resumidos, chave de idempotência;
  - saída: permitir, perguntar ou negar.
- **Regra simples desta entrega:**
  - cada agente tem um nível: "só perguntar" (padrão), "liberado para leitura" ou "liberado".
  - "sempre para este bot" grava uma permissão por ferramenta;
  - cartões de pedidos feitos em segundo plano expiram.
- **Ponto de troca:** a regra simples é uma implementação do protocolo `ActionPolicy`. O Aegis será outra implementação, sem mudar o resto.
- **Ações locais são confirmadas.** Depois de executar, a ferramenta informa se o efeito foi confirmado ou não, como faz o Grok Bot.

### 7.6 Voz

- **Pipeline (padrão):** o `SpeechAnalyzerPipeline` atual entrega o texto ao roteador. A resposta volta para a voz do Chomp (`SigVoiceSynthesizer` / Edge).
- **Tempo real (opcional):** um driver OpenAI Realtime, com o catálogo de ferramentas, para conversa natural que também mexe na tela.
  - Usa a chave da OpenAI do usuário. O login do ChatGPT/Codex, como o OpenBot faz, só pode ser usado se os termos permitirem; isso precisa ser conferido.
  - Funciona só com rede.
- Pedidos digitados continuam sem áudio. Os por microfone recebem resposta visual e em áudio (regra do projeto).

### 7.7 Etapa 2 (desenho, não implementação)

O motor roda num LaunchAgent do próprio app (`SMAppService`), e app, ilha e iPhone falam com ele por XPC (iPhone por um canal pareado, futuro). A tomada de permissões fica dentro desse serviço. Os cartões de pedido aparecem no app, na ilha ou no iPhone, onde o usuário estiver.

## 8. Como saber que a etapa 1 está pronta

1. A tela "Provedores" lista o que foi detectado no Mac (Codex, Claude Code, Gemini, Grok, Cursor, OpenCode, Ollama, LM Studio, Apple) e aceita chaves de API, cada um com estado e "ativar".
2. Numa conversa com a Ada ou o Chomp, dá para escolher o modelo, e o roteador escolhe sozinho quando o usuário não escolhe.
3. Com o Codex sem cota (simulado em teste), a conversa continua no Claude **sem perder o contexto**, com a linha de aviso, e volta ao Codex no turno seguinte ao reset.
4. Uma falha no meio do turno continua no reserva, que recebe a lista do que já foi feito.
5. Um modelo do Ollama responde no chat e usa uma ferramenta do Mac (por exemplo, ler a tela).
6. A voz responde usando um modelo que não é o da Apple.
7. Toda ferramenta com efeito mostra o cartão de permissão no nível padrão, e "sempre para este bot" é respeitado.
8. A verificação de conclusão faz o agente continuar quando o pedido não foi atendido (testado com respostas simuladas).
9. Os 528 testes atuais passam, mais testes novos para fallback, roteador, pacote de contexto e tomada.

## 9. Decisões da revisão (01/12)

Um revisor leu o documento como quem vai construir. As respostas abaixo valem como parte do desenho. As marcadas **(decisão do Claude)** podem ser revistas pelo usuário.

1. **A tomada também cobre as ferramentas próprias das CLIs (decisão do Claude).** Shell, edição de arquivos e demais ações do Codex, do Claude Code e dos agentes ACP chegam hoje ao app como pedidos de aprovação (`CodingApproval`). Cada driver passa a encaminhar esses pedidos ao `ActionGate`, com o mesmo cartão e a mesma regra. "Liberado" num bot de código significa rodar comandos sem perguntar *naquela pasta*. Num fallback, o modelo novo não repete uma ação já aprovada sem passar de novo pela tomada: a chave de idempotência impede a repetição. **Decisão do usuário (22/12):** no nível "Liberado", enviar, apagar e publicar também perguntam; "Sempre para este bot" continua valendo por ferramenta.
2. **Salas de código da Ada (decisão do Claude).** As threads continuam nativas do provedor (Codex e Claude guardam as delas, e o app mostra como hoje). O motor guarda, por sala, um registro próprio dos turnos (pedido, passos, arquivos alterados via `git status`, comandos), usado só para montar o pacote de contexto. Na troca, o modelo reserva abre uma thread nova **na mesma pasta e no mesmo nível de acesso**, recebe o pacote e a instrução de conferir o estado do repositório antes de continuar. O chat do Chomp e dos especialistas usa o histórico do app.
3. **Conversas existentes (decisão do Claude).** Não há migração. As conversas do Chomp (`LocalChatConversation`) já são do app e passam a ser o histórico do motor no mesmo formato e local. As salas da Ada seguem como no item 2. Na etapa 2, o serviço em segundo plano passa a ser o dono desses arquivos, no mesmo formato.
4. **Leitura de uso do Claude (decisão do Claude).** Só fontes locais, sem token: o arquivo do app Claude e o que a própria CLI informar. Como o arquivo não traz o horário de reset, a troca preventiva do Claude é por estimativa, e "descanso até o reset" vira o escalonado da tabela. O app nunca lê nem guarda tokens OAuth dos provedores.
5. **Ler a tela é ação sensível, mas não leva cartão a cada turno (decisão do Claude).** Na primeira vez, cada agente pede permissão para ler a tela, arquivos e agenda ("liberado para leitura" cobre esses três). Um pedido explícito do usuário ("olha minha tela") vale como permissão naquele turno. Quando o conteúdo da tela vai para um modelo fora do Mac, a ilha mostra um indicador.
6. **Telas desta entrega (decisão do Claude).** A branch do motor faz telas funcionais e simples (Provedores, escolha de modelo, cartão de permissão) com os componentes atuais do `DesignSystem`. A sessão de design aplica o visual novo depois. Pequenos conflitos com `design/visual-gelo` são aceitos e resolvidos no merge.
7. **PCC:** o build padrão continua com as permissões atuais até o usuário registrar o App ID `com.heychomp.mac` com o PCC ativo. Depois disso, o build passa a usar `HeyChomp.PrivateCloud.entitlements`, e o driver da Apple ativa o PCC.
8. **Assinaturas para todos os agentes (decisão do Claude, após o "mete bala" do usuário em 05/12).** Usar o login de assinatura (Claude Code, Codex, Gemini) para o Chomp, a voz e bots que não programam pode esbarrar nos termos de cada provedor. O OpenBot e o Codync fazem isso rodando as CLIs oficiais, e o app nunca toca nos tokens. O HeyChomp segue o mesmo caminho: as assinaturas podem servir a qualquer agente pelas CLIs oficiais. Antes do lançamento público, os termos de cada provedor precisam ser conferidos; se algum proibir, aquele provedor fica restrito aos agentes de código.

## 10. Fica a critério de quem constrói

- Layout interno do pacote, nomes dos tipos e a forma exata do protocolo de drivers.
- Formato do arquivo da tabela de roteamento.
- Biblioteca ou implementação própria do cliente MCP local e do ACP.
- Limiares exatos de descanso e de troca preventiva (partir das referências acima).
- Estratégia de testes, desde que fallback, roteador, pacote de contexto e tomada tenham testes sem rede e sem microfone.
- A ordem em que os drivers entram, desde que Codex, Claude Code, Apple e Ollama venham primeiro.
