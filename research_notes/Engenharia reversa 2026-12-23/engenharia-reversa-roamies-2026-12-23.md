# Engenharia reversa do Roamies, 23/12/2026

**Alvo:** `github.com/KenKaiii/Roamies`, versão 0.1.65, commit `ce779ad` (15/12/2026).
**Pedido:** coletar as features e entender como ele faz cada uma, com foco no que lembra o HeyClicky.
**Método:** seguiu a skill `reverse-engineer-anything`. Como o repositório tem o código completo, ela manda ler a fonte com ferramentas normais em vez de usar a REA em binário. Leitura estática: o app **não foi instalado nem executado**. Também foram vistos os GIFs do README e a transcrição do vídeo de demonstração.
**Licença:** AGPL-3.0. Este relatório descreve comportamento; nenhum código foi copiado para o HeyChomp.

Marcação: **[O]** observado no código ou no README; **[I]** inferido; **[?]** desconhecido.
Caminhos relativos a `showcase/`. Abreviações: `sc/` = `tauri/sidecar/`, `mac/` = `tauri/src-tauri/`.

## Resumo

1. **O segredo do efeito "ele explica na tela" é um roteiro de falas e marcas.** O modelo chama uma única ferramenta, `draw`, com até 12 passos. Cada passo tem uma frase falada, as marcas daquela frase e, se preciso, "espere o clique". O app valida, acha o lugar e desenha.
2. **O desenho segue o áudio que já tocou.** Se a voz engasga, o desenho espera; se o desenho atrasa, a caneta acelera. É a peça que mais falta no HeyChomp.
3. **A posição não depende só do palpite do modelo.** A ordem é: texto exato na tela, controle de acessibilidade, e por último coordenada da captura ajustada ao que existe ali.
4. **A voz parece rápida por preparação:** conexão aberta enquanto o usuário ainda fala, fala por frase e frases curtas pré-gravadas.
5. **Ele não tem iPhone nem Watch.** Só Mac, Windows e Linux. A parte móvel do HeyChomp é criação nossa.

## 1. Arquitetura [O]

| Parte | Onde | Função |
|---|---|---|
| Casca | `mac/` (Tauri 2, Rust) | Janelas, atalhos, atualização, processos |
| Cérebro | `sc/sidekick.mjs` (Node) | Conversa, ferramentas, modelos; fala com a casca por JSON em linhas (`:1-6`) |
| Tela | `roamies/*.js` | Personagem, balões, desenho, cartões, cápsula do notch |
| Voz no Mac | `mac/voice/*.swift` | Atalho, microfone, transcrição, caneta do usuário |
| Mãos no Mac | `mac/hands/main.swift` | Captura, acessibilidade, clique e digitação |

O personagem que só segue o cursor é desenhado em Swift nativo, porque repintar uma página web a 120 Hz custa muito mais (`mac/voice/buddy.swift:1-8`). O HeyChomp já é nativo e não precisa dessa ponte.

## 2. Catálogo de features

### Presença
| Feature | Como funciona | Estado |
|---|---|---|
| Ao lado do cursor | Mola criticamente amortecida, sem tremor; troca de lado só quando falta espaço; pisca a cada poucos segundos (`buddy.swift:156-204`) | [O] |
| Três tamanhos | Normal, pequeno e em forma de cursor pixelado com rosto | [O] |
| Cápsula no notch | Dois estilos: "drop" escorre do notch como gota e "spread" alarga para os lados. Mostra o rosto, a onda real da voz e o texto (`notch.js:1-13`) | [O] |
| Visual pixelado | Forma sombreada passa por um filtro ordenado (dither) para uma paleta de cinco cores; cada ponto vira 3x3 com um vão (`10-dither.js:1-2,87`; `minis.js:1`) | [O] |
| Oito aparências | Cada uma com nome, voz e jeito de falar próprios (`sidekick.mjs:172-203`) | [O] |
| Emoções | O modelo escreve etiquetas invisíveis (`[hype]`, `[wave]`); o app tira do texto e anima (`reply.mjs:1-5`). O rosto acompanha o sentimento da frase sendo dita (`speaker.mjs:312-313`) | [O] |
| Modo jogo | Cartões empilham numa lateral | [O] |

### Conversa
| Feature | Como funciona | Estado |
|---|---|---|
| Segurar ⌃⌥ | Fala enquanto segura; toque rápido escuta até uma pausa | [O] |
| Tocar ⌥⌘ | Campo de texto junto do cursor (`ask-bar.js`) | [O] |
| Circular falando | Com ⌃⌥ apertado, o cursor vira caneta. O traço só conta quando fecha em volta de algo, com som e toque no trackpad. Só um círculo por fala; a área vai junto com a frase (`mac/voice/ink.swift:1-7`) | [O] |
| "Hey Roamies" | Desligado de fábrica, com nome personalizável. Reconhecimento só no aparelho; o registro nunca guarda as palavras (`voice/main.swift:303, 1071`) | [O] |
| Conversa contínua | "Let's talk" abre; o microfone volta após cada resposta, espera 12 s, e encerra após 60 s parado, com Esc ou um tchau (`live.mjs:1-19`) | [O] |
| Interromper | Falar por cima corta resposta, voz e desenho (`sidekick.mjs:2523`) | [O] |

### Mostrar na tela
| Grupo | Tipos |
|---|---|
| Marcas na tela real | alvo, círculo, moldura, sublinhado, seta, ligação com pontos correndo, número, etiqueta, texto, holofote, rolagem, certo/errado |
| Cartões de texto | nota, lista marcável, fontes, legenda, trecho para copiar, mapa mental |
| Dados | barras, gráfico, tabela, linha do tempo, mapa |
| Ensino | fluxo, matemática passo a passo, geometria, molécula, modelo 3D com peças em movimento, foto com partes nomeadas, quiz |
| Ações | digitar, copiar, abrir, botão, passar para um agente |

Todos **[O]** em `sc/tools.mjs:1071-1086`. O texto da ferramenta também ensina **quando** usar cada um: funcionamento físico pede modelo 3D, comparação pede tabela, processo pede fluxo. Data, placar ou opinião não geram desenho (`sidekick.mjs`, prompt em `:862`).

### Trabalho
| Feature | Como funciona | Estado |
|---|---|---|
| Usar apps | Lê a janela por acessibilidade e executa uma lista de passos de uma vez | [O] |
| Agentes em segundo plano | Processo e pasta próprios; até 3 ao mesmo tempo, 30 min, 80 turnos; para se congelar 1 min ou ficar 3 min sem avanço (`agents.mjs:239, 477-479`) | [O] |
| Equipe de especialistas | Cada tipo pode usar um modelo diferente (`subagents.mjs`) | [O] |
| Agendamentos | Até 30; se o computador dormiu, roda uma vez para recuperar (`jobs.mjs:1-3, 10`) | [O] |
| Prateleira "feito" | Mini personagem trabalha no canto e, ao acabar, os arquivos viram blocos clicáveis (`agent-home.js`) | [O] |
| Skills | Aprende um passo a passo após tarefa longa que deu certo, ou instala de um link (`brain.mjs:146-148`, `skills.mjs`) | [O] |
| Conexões | MCP com duas ferramentas fixas, para o prompt não crescer a cada conexão (`mcp.mjs:349-351`) | [O] |

### Vida pessoal
Compromissos com repetição e adiamento, resumo da manhã, bloco de foco que olha a janela a cada 20 s e só cutuca após dois desvios seguidos, no máximo a cada 3 min (`focus.mjs:3-5`), fatos aprendidos com opção de apagar, e sincronização cifrada pela pasta do usuário, sem servidor (`sync.mjs:1-8`). Tudo **[O]**.

### Modelos
Várias marcas e modelos locais, modelo diferente por tipo de tarefa, dois reservas quando o limite acaba e retorno automático (`route.mjs`, `limits.mjs:1-5`). Na troca, o próximo modelo recebe **as palavras exatas do usuário**, não um resumo que pode distorcer (`quote.mjs:1-2`). **[O]**

## 3. Como as partes importantes funcionam

### 3.1 Fala e desenho juntos [O]
1. O modelo manda o roteiro inteiro numa chamada só.
2. O app valida e tolera erros comuns, como lista enviada como texto. Quando rejeita, explica em palavras que o modelo consegue corrigir (`draw.mjs`, `tidyDraw` e `checkDraw`).
3. Cada passo vai para a tela assim que seus alvos são achados, sem esperar os outros (`tools.mjs:734` em diante).
4. O desenho espera a voz começar, por até 8 s. Depois anda pelos caracteres já ditos, medidos pelo áudio **efetivamente tocado**; a velocidade da voz é aprendida a cada resposta (`ink.js`, `voiceStart`, `untilSaid`, `runBeat`).
5. As marcas ocupam os primeiros 80% da frase. Se atrasar, a caneta acelera até 2,5x.
6. Sem voz, usa cerca de 2,6 palavras por segundo.
7. Com "espere o clique", a marca pulsa até o usuário clicar, por até 2 min; só então procura o próximo alvo, porque a tela mudou.
8. No fim, a ferramenta devolve ao modelo o que já foi dito, para ele não repetir.

### 3.2 Acertar o alvo [O]
Ordem: texto exato > controle lido por acessibilidade > ponto na captura. O ponto é tratado como **centro** da coisa e ajustado ao que há ali (`draw.mjs:409-417`). Antes de agir por um número de controle, o app relê a janela e confere se ainda é o mesmo (`pointing.mjs:52-54`). Captura velha ou de outra janela é refeita. Se a janela muda, as marcas somem.

### 3.3 Voz fluida [O]
- Conexão com a voz aberta enquanto o usuário ainda fala: evita 0,4 a 1,4 s. Com ela aberta, o primeiro som leva cerca de 0,4 s, **segundo o autor** (`fish.mjs:2-4`); não medimos.
- Cada frase é enviada assim que fica pronta.
- Antes de uma tarefa lenta, toca uma frase curta já gravada. São 34 por voz (`beats/index.json`), ~20 MB somando todas.
- Listas, código, links e caminhos aparecem na tela e não são lidos (`speech.mjs:1-6`).
- Reconhecimento no Mac: SpeechAnalyzer da Apple no aparelho. A fala sai pela Fish Audio (paga, na nuvem), Gemini, ou VoiceStudio local.
- Se o fone é Bluetooth, a escuta da palavra de ativação usa o microfone do Mac, para não derrubar a qualidade da música (`voice/main.swift:394-395`).

### 3.4 Segurança
- Três respostas para toda ação: segura, perguntar ou bloquear; na dúvida, pergunta (`safety.mjs:1-12`). **[O]**
- Senhas, chaves e cookies nunca são lidos, mesmo por atalhos ou nomes montados no terminal. **[O]**
- Clique em "apagar", "pagar", "enviar" ou "sair" pede permissão, com palavras em português também. A regra existe nos dois lados, no cérebro e no ajudante nativo (`safety.mjs:119`, `hands/main.swift:371`). **[O]**
- Texto de páginas, arquivos e agentes é tratado como dado, não ordem. **[O]** no prompt; a eficácia não foi testada **[?]**.
- Editar arquivos, rodar comandos e controlar apps vêm desligados (`sidekick.mjs:128`). **[O]**
- Existe a opção de pular as perguntas (`skipAllow`). No HeyChomp, gastar, enviar, apagar e publicar continuam perguntando sempre.

## 4. Roamies, HeyClicky e HeyChomp

Coluna do HeyClicky: dossiê existente em `Sieghart/Sieghart-Research/applications/heyclicky.md`. Coluna do HeyChomp: código desta branch; nada foi executado para esta comparação.

| Capacidade | Roamies | HeyClicky | HeyChomp hoje |
|---|---|---|---|
| Voz por atalho | Sim | Sim | Sim |
| Interromper falando | Sim | [?] | Sim, com proteção contra eco (`VoiceConversationController.swift`) |
| Guia clicável na tela | Até 12 passos por desenho | Até 15 | Até 15, confere se a tela mudou (`ScreenWalkthrough.swift`) |
| Desenho livre | Sim | [?] | Sim, até 48 elementos (`GeneratedCanvas.swift`) |
| Fala e desenho sincronizados | Sim | [?] | **Falta** |
| Cartões, gráficos, mapa, quiz, 3D | Sim | [?] | **Falta**; há diagrama e código |
| Circular algo enquanto fala | Sim | [?] | **Parcial:** há seleção de área; o gesto junto da fala não foi encontrado |
| Personagem no cursor | Sim | [?] | **Parcial:** só o brilho menta (`IslandPanels.swift:85`) |
| Voz com conexão antecipada e frases prontas | Sim | [?] | **Falta**; já busca a frase seguinte durante a atual (`SigSpeechStream.swift`) |
| Palavra de ativação | Sim | [?] | Não encontrada |
| Agentes com função fixa | Especialistas genéricos | Clickys próprios | Elinor, Gantt, Rita, Toni e Chomp |
| Troca de modelo no limite | Sim | [?] | Sim, no motor novo |
| iPhone e Watch | Não | [?] | Em construção |

**Conferir a tela depois do clique é melhor no HeyChomp:** o Roamies aceita o clique no lugar certo; o nosso só avança com o texto esperado, o sumiço do alvo ou a confirmação do usuário. Manter.

## 5. O que recriar no HeyChomp (proposta)

| Ordem | Entrega | Motivo |
|---|---|---|
| 1 | **Roteiro de fala e marcas** no motor, com relógio pelo áudio tocado | É o coração do efeito; usa o overlay que já existe |
| 2 | **Voz rápida:** preparar a voz enquanto o usuário fala e frases curtas prontas por personagem | Vale para Mac, iPhone e Watch |
| 3 | **Chomp no cursor**, no visual pixelado e com o desenho dele, usando a própria mão como caneta | Identidade; hoje é só um brilho |
| 4 | **Circular enquanto fala** | "O que é isso aqui?" fica natural |
| 5 | **Cartões essenciais:** nota, lista, tabela, barras, fluxo, linha do tempo, foto com partes | Cobrem a maior parte das explicações |
| 6 | **Avançados:** quiz, matemática, mapa, 3D | Estudo; mais trabalho |
| 7 | **Agentes visíveis:** cada um trabalhando no canto e entregando blocos clicáveis | Liga o Roamies à equipe de trabalho |

**No iPhone e no Watch:** o roteiro do item 1 deve morar no núcleo compartilhado. O Mac desenha sobre qualquer app; iPhone e Watch não permitem isso a um app comum, então lá os mesmos passos viram cartões dentro do HeyChomp. No Watch: tocar, falar, ouvir e ver um cartão por vez.

**Não trazer:** código do repositório, as gravações das vozes, personagens que imitam GLaDOS, Ultron ou JARVIS e a opção de pular permissões.

## 6. Revisão da checklist

| Pergunta | Resultado |
|---|---|
| Quais são as features? | Respondida pelo mapa do repositório, pelas ferramentas e pelo código |
| Como desenha e sincroniza? | Respondida |
| Como acerta o alvo? | Respondida; a precisão real não foi medida |
| Como a voz fica fluida? | Respondida; os tempos são do autor |
| Como trata segurança? | Parcial: regras lidas, sem teste de ataque |
| Quanto custa por mês? | Não resolvida. O vídeo cita ~US$ 2 de Fish Audio em duas semanas, sem o custo do modelo |
| Funciona bem em português? | Não resolvida: exige executar |
| O código pode ser usado? | Só cumprindo a AGPL ou com outra licença do autor. A leitura jurídica não foi feita por advogado |
