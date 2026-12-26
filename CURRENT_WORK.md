# Trabalho atual — checkpoint vivo

Atualizado em 01/12/2026: o redesign do Mac (PR #12) entrou na `main` e o trabalho do iPhone (PR #13) foi mesclado com ela. O estado do redesign está no topo de `HANDOFF.md`; os lotes do iPhone e dos identificadores estão logo abaixo. Leia também `KNOWN_ISSUES.md`.

## Lote: equipe espiando e aula sem espera, builds 167 e 168, 26/12/2026

- **Branch:** `correcao/easter-egg-e-espera`, a partir da `main` (`67de7be`). Sem PR ainda.
- **Equipe cortada (gravação do Antônio):** o desenho escondia metade do corpo abaixo da borda. Por pedido dele, agora é a arte `Peek-` dos ícones, com as mãos na borda de baixo (na 168, com o corpo encostado nela, como ele pediu); quem fala balança e tem o balão em cima.
- **17 segundos em "Pensando":** `LessonVoices.online` com lista vazia (aula sem gritos) só saía no prazo de 14 s. Atrasava toda aula da IA também. Medido com o serviço real: 16,6 s antes, 2,5 s depois. Teste novo em `LessonTests`.
- **Teste intermitente, sem causa achada:** "G32.16c handshake travado e cancelado" (`EngineCodexDriverTests`) falhou uma vez, após 30 s, com a Release compilando ao mesmo tempo. Depois passou na bateria inteira (561 + 404) e três vezes isolado. Pode ser uma corrida real no `CodexDriver` ao cancelar o início; investigar.
- **Não verificado:** a animação no app instalado, por microfone.

## Lote: README novo, 26/12/2026

- **Feito:** `README.md` reescrito do zero a partir do código, com imagens novas em `docs/imagens/` (catálogo do projeto com dados de exemplo e quadros reais das animações, sem dado pessoal). Comando de compilação do README executado com sucesso; links conferidos.
- **Limpeza da documentação:** lista montada e enviada ao Antônio. **Nada foi removido**; só remover depois do ok dele.
- **Exposto hoje no repositório público:** `HeyChomp/Design/References/Widget/2026-10-05-212203.png` mostra e-mail e agenda dele. Remover o arquivo não o tira do histórico do Git.
- **Não quebrar na limpeza:** `Tools/app-icon/generate_app_icons.py` lê `Design/Concepts/peeking-team-2026-11-16/bots-sem-fundo`; prévias antigas em `Tests/*Preview.swift` gravam em `Design/Concepts` e `Design/Validation`.
- **Achado no app, não corrigido:** o cartão de permissão oferece "Sempre para este bot" também para apagar, enviar, publicar e Terminal (`EnginePermissionCard.swift`, `SimpleActionPolicy`). Depois desse toque, o bot não pergunta mais naquela ferramenta, o que contraria a decisão de sempre perguntar.

## Próximo passo

PR 20 já está na `main` (`67de7be`). Antes da fase 4: ok do Antônio para a lista de documentos, remover, e PR para a `main` com autorização dele.

## Lote: easter egg da fome, builds 165 e 166, 26/12/2026

- **Pedido do Antônio, urgente:** pergunte por voz "Chomp, tá com fome?" (ou "are you hungry?"). Ele nega, come o cartão em nove mordidas, a equipe espia de baixo e ele volta para a ilha. Na 166 a equipe fala, cada um num balão em cima dele e com a própria voz: Gantt, "Eu ainda estava usando!"; Chomp, "Não conta pra Rita."; Rita, "Eu estou vendo, Chomp."
- **Como é feito:** falas fixas, em `LessonSnack.swift`; não chama a IA, por escolha dele. Mesma aula, voz e janela das outras. O som das mordidas é calculado no app. Esc fecha.
- **Não dispara com:** "estou com fome", "a Rita está com fome", "por que a gente sente fome". Mensagem digitada também não abre. Com Reduzir Movimento ele só nega, sem comer.
- **Verificado:** quadros vistos em imagem, falas gravadas em arquivo nos dois idiomas com a voz online, testes do Mac, Release 166 instalada.
- **Não verificado:** a pergunta por microfone e o som das mordidas, que só o Antônio pode julgar.
- **Git:** PR da fase 3 para a `main`, com autorização dele em 26/12.
- **Falta na fase 3:** a pergunta do buraco negro por microfone na apresentação.

## Lote: a aula abre em qualquer jeito de perguntar, build 164, 26/12/2026

- **Uso real do Antônio na 163:** "Onde fica Machu Picchu" e "Quem é Virgínia Fonseca" viraram aula no app, pelo motor. "Como foi a queda do muro", "O que foi o 8 de janeiro aqui no Brasil" e "Me fale sobre..." vieram só faladas: `LessonWriter.wants` aceitava poucas formas e barrava "aqui".
- **Agora:** toda pergunta de assunto tenta a aula. Ficam de fora vida pessoal, hora, conta rápida, preço, clima e conversa fiada. A IA recusa (`{"fora":true}`) o que não conhece ou muda toda semana, e aí vem a resposta falada normal, que pode pesquisar.
- **Continuação:** a aula recebe a conversa por voz anterior, então "e por que ela caiu?" faz sentido.
- **Verificado:** cinco perguntas novas no Claude e no Codex: três viraram aula e duas foram recusadas, igual nos dois. Testes do Mac e Release 164 instalada.
- **Limites:** pergunta recusada demora alguns segundos a mais. Pergunta feita a um especialista pelo nome continua só falada. Mensagem digitada continua sem aula.
- **Próximo:** o Antônio testa por voz.

## Lote: um idioma só e a IA montando os cartões, build 163, 26/12/2026

- **Um idioma (pedido do Antônio):** um seletor só, em Ajustes, Geral. Muda telas, fala, apresentação, aula, datas e números (`Shared/Models/AppLanguage.swift`, `CompanionPreferences.language`). Saiu o seletor da página Voz. Textos que ainda ficavam numa língua só foram traduzidos em cerca de 30 arquivos. As instruções internas para a IA continuam em português.
- **Aula para qualquer assunto:** pergunta falada de entender algo ("como funciona", "por que", "quem foi", "onde fica") vira três frases com voz e três cartões. `LessonWriter` decide se a pergunta cabe, escreve as regras e valida a resposta; `LessonBoard` e `LessonBoards` são os 14 cartões genéricos e 6 desenhos prontos. A IA só preenche o conteúdo; lugar, tamanho e cor são do app.
- **O que não vira aula:** agenda, saúde, gastos, tela, clima, pedidos, e pergunta feita direto a um especialista pelo nome. Mensagem digitada continua sem áudio.
- **Se a IA errar o formato:** cartão ruim cai sozinho; sem cartão bom, vem a resposta falada de sempre.
- **Honestidade:** data, número e lugar vêm da memória da IA, sem fonte, e o cartão diz "de memória"; a curva diz "ilustração".
- **Prova:** Claude Sonnet e Codex, com as mesmas regras do app, chamados pela linha de comando. Primeira rodada 20 de 20 em formato válido, com defeitos de desenho; depois das correções, dez perguntas em cada um, 20 de 20, vistas em imagem. Tempo de escrita: Claude 7 a 14 s, Codex 12 a 23 s, mais a gravação da voz. O Codex varia menos os cartões. Os fatos foram lidos, não conferidos em fonte.
- **Verificado:** 962 testes no Mac; Release 163 assinada e instalada.
- **Não verificado:** a pergunta por microfone e a aula escrita pela IA dentro do app instalado, com voz; a prova não passou pelo motor do app. As telas em inglês não foram todas vistas uma a uma. Aula em inglês escrita pela IA não foi provada.
- **Próximo:** o Antônio faz cinco perguntas por voz. Com isso a fase 3 fecha e começa a fase 4.

## Lote: fase 3, ajustes da aula vistos pelo Antônio, build 162, 25/12/2026

- **Ilha no final (vídeo do Antônio):** o Chomp era sugado, mas a parte preta com o "Ih." ficava parada no topo até a volta. Agora ela é arrancada e entra no buraco junto com ele; depois só existe o balão.
- **Aula em inglês:** o botão "Aula" usava o idioma do app e ignorava o seletor ao lado dele. Agora segue o seletor da linha Apresentação.
- **Microfone no onboarding:** com a apresentação em inglês, o passo da pergunta ouvia em português. Agora ouve e responde no idioma da apresentação (`ActivationController.introductionLanguage`), só enquanto o passo está na tela.
- **Verificado:** 950 testes; sucção da ilha e aula em inglês vistas em imagem; Release 162 instalada.
- **Não verificado:** a pergunta falada em inglês pelo microfone.
- **Ainda confuso:** o app tem dois seletores de idioma, o da apresentação (Geral) e o da fala (Voz), e é o da fala que muda as telas.
- **Fase 3 não terminou:** falta a IA montar os cartões para qualquer pergunta, com pelo menos duas IAs e cinco perguntas.

## Lote: fase 3, aula com voz e pergunta falada no onboarding, build 161, 25/12/2026

- **Pedido do Antônio:** depois das três frases de voz, "Agora pergunte: como funcionam os buracos negros?", e a resposta é a aula na tela. Com voz do Chomp, da Rita e do Gantt, gritos e som de sucção. A animação da 160 está aprovada na tela dele.
- **Onboarding:** "Fale comigo" e "Eu explico desenhando" viraram um passo só (13 passos). A pergunta falada ou escrita sobre buraco negro abre a aula, mesmo sem IA conectada. Qualquer outra pergunta vai para a IA de verdade. O gancho é `ActivationController.answersFirst`, ligado só enquanto o passo está na tela.
- **Voz (`LessonVoices`):** grava as nove falas antes de abrir, com as mesmas vozes do app. A duração real de cada fala manda no ritmo do desenho e da legenda. Sem internet, ou com uma fala faltando, a aula inteira usa a voz do Mac. Com a voz desligada em Ajustes, fica só a legenda.
- **Efeitos (`LessonSoundtrack`):** ronco, vento, pedaços passando, gritos que caem de tom, baque de cada um ao pousar. Tudo calculado no app, sem som de terceiros. A trilha é uma gravação só, montada com os tempos do desenho.
- **Fala final:** o Chomp fala por balão, em cima dele, depois de pousar; a ilha do notch se recolhe (crítica do Antônio).
- **Defeito encontrado e corrigido:** o serviço de voz derruba a conexão com as vozes "Andrew". Em português era a do Toni, que falhava sempre e caía na voz do Mac; em inglês, a do Chomp, que falhava às vezes. Trocadas por William (Toni) e Brian (Chomp em inglês).
- **Verificado:** 950 testes no Mac; trilhas gravadas em arquivo nas duas línguas com as vozes certas e os seis gritos (47 s em português, 42 s em inglês); final e passo novo vistos em imagem; internet travada cai na voz do Mac em 16 s; Release 161 assinada e instalada.
- **Não verificado:** ninguém ouviu ainda. Volume, gritos e efeitos são julgamento do Antônio. A pergunta por microfone foi testada só com texto entrando no lugar da fala. Voz nova do Toni também não foi ouvida.
- **Limite:** a aula continua fixa, escrita à mão. A IA ainda não monta cartões no app.

## Lote: fase 3, aula do buraco negro dentro do app, build 160, 25/12/2026

- **Decisão do Antônio:** a aula nos cartões com o final surpresa é a animação do onboarding. Substitui a versão antiga de tela inteira.
- **Balões:** Rita e Gantt falam por balões em cima deles, embaixo na tela. O notch mostra só a fala do Chomp. Vale no protótipo e no app.
- **No app (`Features/Explain`):** `Lesson` guarda frases, cartões e ritmo; `LessonCards` desenha três cartões (espaço curvo, é como se fosse, disco de luz); `LessonStage` é a cena inteira em função do tempo; `LessonPlayer` abre a janela por cima. Português e inglês.
- **Onde ver:** passo novo no onboarding, "Eu explico desenhando", depois de "Fale comigo" (agora são 14 passos). Para rever sem refazer tudo: Ajustes, linha Apresentação, botão "Aula".
- **O final:** as janelas reais nunca se mexem. O que é sugado é uma foto da tela, só na memória, tirada com a permissão que já existir. Sem permissão, entra um fundo escuro com a janela do HeyChomp. Esc fecha sempre; o xis da gaveta também; no final, qualquer clique. Com Reduzir Movimento a aula termina antes do final.
- **Sem som:** a aula tem só legenda. Voz no mesmo ritmo é item próprio da fase 3.
- **Verificado:** 946 testes no Mac; 14 quadros da aula, o passo novo e a linha de Ajustes vistos em imagem; cada quadro custa de 5 a 10 ms em resolução cheia; Release 160 assinada e instalada.
- **Não verificado:** a aula rodando no app instalado, com a foto real da tela, Esc e cliques. O controle de tela não alcança o HeyChomp. É o teste do Antônio. Só o português foi visto em imagem.
- **Limite:** esta aula é fixa, escrita à mão. A IA ainda não monta cartões no app.

## Lote: fase 3, componentes de desenho para aprovação, 25/12/2026

- **Git:** PR 19 na `main` (builds 153 a 159). `main`, `develop` e a branch nova `fase-3/explicar-desenhando` partem do mesmo ponto, 96fad0e.
- **Feito:** protótipo em página, com 18 peças de desenho numeradas e três explicações montadas só com elas (buraco negro, céu azul, juros compostos). A faísca do Chomp é a ponta do lápis. Está em `HeyChomp/Design/Concepts/fase-3-explicar-desenhando/index.html`; cópia privada: https://claude.ai/artifact/3J175Gm8ZqeEmMJvsnigrJ
- **Proposta para o app:** a IA não escreve ponto a ponto. Ela escreve um roteiro de frases e, em cada frase, quais peças entram, com posição e tamanho. O app desenha e segue o áudio que está tocando.
- **Verificado:** a página no navegador, em 1200 e 400 pontos de largura, sem erro no console.
- **Não verificado:** nada disso está no app. As três explicações foram escritas à mão; nenhuma IA gerou roteiro ainda. Não tem som. O risco da fase está aí.
- **Decisão do Antônio (25/12):** o buraco negro está aprovado e fica no onboarding. Para o resto, nada feito para um assunto só: padrões que servem para qualquer tema. Easter egg sobre o criador: ideia, sem decisão.
- **Referência vista (vídeo de 25/12, é o Roamies):** não cobre a tela. Abre painéis pequenos no canto, um por frase, desenhados pelo personagem; legenda embaixo; circula coisas na própria tela. Copiamos só a função, nunca código nem visual.
- **Segunda versão do protótipo:** onze padrões (quem é, linha do tempo, pontos principais, como funciona, lado a lado, em números, tamanhos, ao longo do tempo, por dentro, onde fica, marcar na tela) e seis perguntas de exemplo, mais o buraco negro. As 18 peças da primeira versão saíram da proposta. A IA escreve a frase e preenche o padrão; posição e desenho são do app. Data, número e foto precisam de fonte.
- **Terceira versão (pedido do Antônio: menos cara de Jarvis, mais cara do app):** cartões na gaveta lateral de 360 pontos, fala na ilha do notch, quem explica é o personagem do assunto. Paleta, raio, régua do Timer, números finos e visor da Captura vêm do app. São 16 padrões (novos: conta, código, movimento, ideias ligadas, é como se fosse) e 6 desenhos prontos (rede neural, aprender com o erro, atenção, motor, sistema solar, DNA). O globo usa contornos e fronteiras da Natural Earth, domínio público, e para na coordenada.
- **Easter egg proposto:** "Chomp, tá com fome?" e ele come o cartão enquanto a equipe espia. O do criador continua sem decisão.
- **Verificado na terceira versão:** cenas e galeria em 1300 e 400 pontos, sem erro novo no console e sem rolagem lateral. Não testado em iPhone físico nem em outro navegador.
- **Buraco negro comparado:** a página mostra o antigo (tela inteira) e o novo (malha num cartão, mais dois padrões). Recomendação: antigo no onboarding, novo no dia a dia. Falta o Antônio decidir.
- **Assunto fora da lista, primeira prova:** o texto de `prompt-teste.txt` com três perguntas novas (café, leilão, bocejo), no Claude Sonnet e no Codex: seis de seis respostas em JSON válido, na primeira tentativa. O Codex usou só padrões de texto; o Claude variou mais. Amostra pequena, e os fatos das respostas não foram conferidos em fonte.
- **Aula do buraco negro com final surpresa (pedido do Antônio):** os cartões ganharam a luz caindo, o horizonte de eventos e o disco de luz. No fim, o buraco escapa do cartão, suga a mesa e a equipe, e todos caem de volta com tudo no lugar. Referência de ideia: a magia "Doom" do jogo Small Magic; nada de código, arte ou cor dele.
- **No app, para esse final:** sugar uma foto da tela numa janela por cima, nunca mexer nas janelas reais. Precisa da permissão de Gravação de Tela (sem ela, suga só a gaveta e os personagens), Esc e clique interrompem, e respeita Reduzir Movimento. A decidir: com que frequência acontece.
- **Desempenho no protótipo:** a sucção roda no mesmo ritmo da parte leve (cerca de 34 quadros por segundo no painel de teste). O último segundo, com o buraco crescendo, não foi medido.
- **Próximo:** aprovação dos padrões pelo número. Depois, provar que duas IAs escolhem e preenchem bem os padrões em perguntas novas, antes de fazer os painéis em SwiftUI; em seguida voz no mesmo ritmo e o momento no onboarding.

## Lote: fim da fase 2, personagens e inglês, build 159, 25/12/2026

- **Personagens reagem ao trabalho real:** o motor avisa quando uma ferramenta começa e termina (`EngineEvent.tool`), e `WorkGesture` transforma isso em gesto e legenda na conversa e na ilha. Cada gesto dura no mínimo 0,9 s para dar tempo de ver. Quando o Chomp passa o pedido a um colega, é o colega que aparece trabalhando. Só comemora resposta entregue: antes comemorava até quando falhava.
- **Removido por falta de uso:** `AgentChatCompanion.swift` (a animação só da Ada) e os testes dela. A Ada usa agora o mesmo caminho dos outros.
- **iPhone, Watch e widgets em inglês:** `Shared/AppLanguage.swift` decide (português só se o aparelho estiver em português) e `tr("pt", "en")` guarda os dois textos lado a lado. Inclui permissões do sistema (`Shared/InfoPlist.xcstrings`), voz, instruções dos modelos, datas, valores digitados e os pedidos sem modelo ("Remind me to drink water every 2 hours"). A moeda continua sendo o real.
- **Verificado:** 941 testes no Mac (os novos cobrem ordem dos gestos e quem aparece trabalhando); 33 no iPhone; iPhone, Watch e widgets compilam; 14 telas do iPhone em inglês, 3 em português e a inicial do Watch vistas no simulador; Release 159 assinada e instalada.
- **Não verificado:** gestos numa conversa real no app instalado (parados, os quadros são parecidos; a diferença está no movimento e na legenda); respostas dos modelos da Apple em inglês; voz em inglês; aparelhos físicos. As descrições dos campos das ferramentas do modelo do iPhone continuam em português.
- **Git:** PRs 15, 16, 17 e 18 na `main`; o 14 fechou sozinho por já estar contido no 18. `develop` criada.
- **Próximo:** fase 3 numa branch própria. Primeiro os componentes de desenho e a simulação da animação, para o Antônio aprovar; só o aprovado entra no app.

## Lote: Keep Awake, menu recolhido e páginas do widget, build 157, 25/12/2026

Defeitos apontados pelo Antônio no uso da 156. Com este lote a fase 2 fecha; a próxima é a fase 3.

- **Keep Awake desligava sozinho:** cada instalação reabria o app sem retomar a sessão, e o roteiro local de instalação não passava `--resume-keep-awake-session`. Agora versão nova ou queda retomam a sessão com o prazo original (`awake.build`, `awake.closed`); fechar o app de propósito continua encerrando.
- **Keep Awake "ligado" e a tela apagava:** a condição "Só ligado na tomada" estava ativa e o Mac estava na bateria. O app parecia ligado sem segurar nada. Agora diz em laranja o que falta (cartão, ilha e menu) e tem o botão "Segurar assim mesmo". O ajuste do Antônio não foi mudado.
- **Menu recolhido:** o espaço do texto escondido empurrava a seleção para fora da coluna. Logo, ícones e rostos ficam no mesmo centro.
- **Páginas do widget:** a gaveta lateral só valia para a tela inicial. `PageFit` diz a largura a cada página: na lateral tudo é gaveta de 360; na bolha, no cursor e na barra de menus, uma coluna de 480; no notch, larga. O widget e o menu passaram a usar os cartões da janela (Uso de IA, Timer, Keep Awake, Sistema, Áudio), e as versões antigas foram removidas (`TimerToolsView`, `KeepAwakeView`, `SystemMonitorView`, `AIUsageSummary`). `UtilityTabs` agora desenha `PageChoices`.
- **Verificado:** 940 testes no Mac (4 novos); Release assinada; 157 instalada e sem relatório de falha; Keep Awake conferido com `pmset -g assertions` usando o mesmo código do app num programa de prova, na bateria: não segura e avisa, segura depois do botão, retoma na versão nova e solta ao parar. Páginas capturadas no notch, na lateral, na bolha e no menu.
- **Não verificado:** o vídeo enviado pelo Antônio (o macOS negou a leitura da pasta temporária); as páginas foram conferidas por captura com dados de exemplo. iPhone e Watch não usam os arquivos alterados.
- **Próximo:** fase 3, o Chomp explicar desenhando: passar o desenho pelo motor, com duas IAs, e um momento disso no onboarding.

## Lote: fase 2, animação, build 156, 25/12/2026

O Antônio aprovou a 155 como base. Esta etapa mexe só no movimento: leiaute, cores, personagens e menu ficam iguais.

- **Medida:** cópia otimizada do app com dados de exemplo, 17 páginas, duas voltas, linha principal ocupada nos 850 ms depois de cada troca. Média de 416 ms na 155 para 191 ms na 156. O maior trecho sem responder, em média, foi de 67 para 56 ms; os picos caíram (Chomp de 242 para 88, Conversas de 238 para 133, Uso de IA de 133 para 83). A medida varia uns 20 ms sozinha.
- **Corrigido:** a troca de página animava a janela inteira e refazia o leiaute das duas páginas a cada quadro, agora só a página que chega se move; a página do Chomp consultava as permissões do macOS ao desenhar, agora lê fora da linha principal (`GrantedAccess`); o gráfico de Uso de IA era recalculado a cada quadro, agora cresce como imagem; a cena 3D do personagem é montada depois que a página entrou.
- **Ritmo único:** `InterfaceMotion.arrival`, `.panel` e `.stagger` valem para página, cartões, paleta de comandos e barra lateral. Reduzir Movimento continua respeitado.
- **Verificado:** 936 testes no Mac (2 novos), Release assinada, 156 instalada, sem relatório de falha, cerca de 3% de CPU parada. iPhone e Watch não usam os arquivos alterados e não foram testados de novo.
- **Não verificado:** a sensação no uso real; a janela do widget no notch de verdade. Só o conteúdo do widget foi medido na 155 (abrir de 4 a 20 ms, Timers de 23 a 41 ms) e ele não foi alterado.
- **Armadilha:** `Locale` com `pt-BR` no ambiente do SwiftUI relê o arquivo de traduções a cada texto (1,7 ms cada). O app usa `pt_BR`, que é rápido. Não trocar.
- **Próximo:** o Antônio usar e dizer onde ainda sente tranco; depois, personagens vivos.

## Lote: fase 2, telas e widgets ao lado dos boards, build 155, 25/12/2026

O Antônio pulou as cinco tarefas e a alfa por agora e mandou começar a fase 2 pelas capturas. 24 telas (1050x800 e 1440x900) e os cinco lugares do widget foram capturados e comparados com os boards.

- **Corrigido:** páginas da equipe com rosto e botão "Conversar" no cabeçalho; cartões de número sem vazio embaixo; pedido com a ação exata ("quer apagar um evento"); pedido longo com linhas inteiras e quantas faltam; descrição e pasta do projeto sem corte; cartões do Toni com a mesma altura; compromisso seguinte em Hoje some quando não cabe; bolha sem a bolinha em cima do anel; "Barra de menus" e idioma da apresentação sem corte; "Conversa encerrada" só com conversa aberta; a Elinor não pergunta se a pessoa ainda usa aluguel, luz ou internet.
- **Verificado:** 934 testes no Mac (2 novos), 30 no iPhone; 155 instalada, sem relatório de falha. As capturas usam dados de exemplo e personagem parado: a cena 3D não entra na imagem. Movimento não foi avaliado.
- **Diferente dos boards de propósito:** o que não tem dado de verdade ou é de outra fase (copiloto de reunião, caixa de entrada, idade do corpo, compras do Toni, "Não lidas", "Reunir a equipe toda").
- **Aprovado:** o Antônio aprovou a 155 como base em 25/12. Pares em https://claude.ai/artifact/FTfysZk7huvmz7hoTuXS1N
- **Próximo:** corrigir o que ele apontar; depois, animação lisa.

## Lote: revisão externa do Astra, build 154, 25/12/2026

Relatório de 29 achados sobre a 153. Todos conferidos no código antes de mexer: 27 confirmados e 2 suspeitas plausíveis (2.4 e 7.6), corrigidas por serem baratas.

- **Permissões:** comando pedido pela própria CLI do Codex também pergunta no "Liberado"; campo obrigatório esquecido não executa; quem assume no meio do turno recebe a resposta do especialista em vez de pedir de novo; revogar acesso avisa se não gravou.
- **Discordância (1.2):** o Terminal não ganhou confinamento à pasta do projeto, porque quebraria git, npm e compilação, e o Antônio decidiu paridade total dos bots. O texto que prometia o confinamento foi corrigido; o comando sempre pergunta.
- **Destino dos dados:** anexo mandado com IA privada não segue sozinho para outra; o especialista herda a IA privada; o rascunho de lá não se perde; registros da equipe sem chaves, e apagados junto com a conversa.
- **Arquivos:** `GuardedFile` (Mac) e `AppModel.reopen` (iPhone) nunca gravam por cima do que não foi lido. "Apagar tudo" que falhou insiste antes de abrir.
- **Projetos:** o editor não desfaz mudanças feitas enquanto estava aberto; projeto apagado para o trabalho.
- **Finanças:** saldo zerado não é trocado por extrato antigo; conta com cabeçalho `date` não vira fatura.
- **iPhone e Watch:** dados do app Saúde não vão para a nuvem da Apple; apagar tudo limpa o Watch; aprovação dupla executa uma vez; foco só começa com pedido claro; microfone não liga depois de a tela fechar.
- **Outros:** aviso de limite do Antigravity pela cota do modelo em uso; ditado e conversa não disputam o microfone; apresentação segue a conversa do especialista; textos de acesso em inglês.
- **Verificado:** 932 testes no Mac (15 novos, `ExternalReviewTests`), 30 no iPhone, 6 na função de revogação; Watch compila; 154 instalada, sem relatório de falha. **Só por leitura e compilação, sem teste:** Watch (7.1, 7.3), microfone (5.2, 7.6), conversa da apresentação (6.1), encerramento do Codex (2.4) e as telas de aviso novas.
- **Falta:** o resto da página de IAs ainda tem textos só em português. A função de revogação continua sem publicar.
- **Próximo:** cinco tarefas reais do Antônio.
- **Reversão:** `HeyChomp-153.zip` e `dados-antes-154.zip`.

## Lote: aviso de limite, limites ao vivo, Biblioteca, build 153, 25/12/2026

- **Aviso de limite na conversa** (pedido do Antônio): em 80% da janela curta ou 90% da semanal, mostra a IA, a porcentagem e quando renova. O botão escolhe qual IA assume quando acabar (`EngineSettings.afterLimit`); ela entra na frente das outras reservas e a original volta quando renova. Fechar vale para aquela janela, com mais um aviso em 95%. Aparece na conversa da janela, não no widget nem no grupo.
- **Limite do Claude e do Antigravity ao vivo** (`LiveLimits`): os dois respondem `/usage` sem abrir turno nem gastar tokens. Antes, o do Claude dependia de abrir o menu de uso do app Claude, e o do Antigravity, do app aberto. As fontes antigas ficaram de reserva. O texto do Claude pode mudar de formato: sem reconhecer, mostra sem leitura.
- **Biblioteca:** abas no padrão do app, alinhadas ao título, e o Gantt no lugar do Toni.
- **Verificado:** 917 testes no Mac; iPhone compila; as duas leituras feitas de verdade nesta máquina; aviso e Biblioteca vistos em imagem; instalada, sem relatório de falha. **Não conferido:** o aviso aparecendo na janela com um limite real, e a troca com o limite real no fim.
- **Tempo:** o Open-Meteo grátis proíbe uso comercial. Ver a fase 4 do ROADMAP.
- **Próximo:** cinco tarefas reais do Antônio e a revisão do Astra (`docs/revisao-astra-2026-12-25.md`).
- **Reversão:** `HeyChomp-152.zip` e `dados-antes-153.zip`.

## Lote: onboarding com o login da Apple, chat de design, 25/12/2026

Pedido do Antônio de 25/12, pelo chat do motor. Base `d3d6f72` (151).

- **Login na abertura**, como no iPhone: "Continuar com a Apple" e "Usar sem conta". Entrar leva direto ao nome. Quem já entrou, ou usa a versão sem login (DMG), vê só "Começar". Cancelar não é erro: a linha embaixo do botão muda (`signInNote`).
- **Nome:** uma pergunta só, "Como você quer ser chamado?", com o nome grande no lugar da caixa e do balão. O nome sugerido vem da Apple ou do usuário do Mac, diz de onde veio e nunca troca o que a pessoa escreveu (`suggestName`).
- **Botão:** `AppleSignInButton` usa o botão oficial do AppKit, porque o `SignInWithAppleButton` do SwiftUI não passa de 30 pontos de altura no Mac.
- **iPhone:** mesmos textos e mesma tela do nome. Mostra cancelamento e erro, que antes não apareciam, e usa só o primeiro nome, sem trocar o que já estava escrito.
- **Verificado:** 906 testes no Mac e 28 no iPhone; app do Mac compila; cada estado desenhado em pt e en com contas falsas; iPhone visto no simulador. **Não conferido:** login real com a Apple pelo botão novo, no Mac e no iPhone.
- **Aprovado pelo Antônio em 25/12**, pelas imagens de cada estado.
- **Instalado na 152**, com os mesmos 906 e 28 testes rodados depois da junção. **Próximo:** um login de verdade no Mac e no iPhone. **Reversão:** `HeyChomp-151.zip` e `dados-antes-152.zip`.

## Lote: Hoje novo junto, perfil com iniciais, build 151, 25/12/2026

- **Hoje novo e saúde preparada** do chat de design (`23337d0`) entraram aqui, com autorização do Antônio.
- **Perfil volta às iniciais:** ele não quis a foto da conta do Mac (um Memoji). A Apple não dá aos apps a foto do iCloud.
- **Passo do nome do onboarding:** o Antônio achou feio. O redesenho, com o login da Apple, foi para o chat de design.
- **Fase 1:** o Antônio viu a troca de IA no limite e testou a etapa de voz com o microfone; as duas passaram.
- **Verificado:** 904 testes no Mac e 28 no iPhone; Hoje visto em imagem depois da junção; instalada, sem relatório de falha. **Não conferido:** a janela instalada, na tela.
- **Próximo:** cinco tarefas reais; revisão do Astra.
- **Reversão:** `HeyChomp-150.zip` e `dados-antes-151.zip`.

## Lote: entrar com a Apple ligado, build 150, 25/12/2026

- **Fim do onboarding não abre mais o widget** (pedido do Antônio).
- **Entrar com a Apple ligado**, com autorização dele: botão opcional no passo do nome e em Ajustes > Conta. `AppleSignInSetup.isReady` agora depende só da capacidade. A assinatura registrou a capacidade nos App IDs `com.heychomp.mac` e `com.heychomp.ios`.
- **Função que revoga ainda não publicada:** o login da Vercel neste Mac venceu e a chave `.p8` só o Antônio cria. Até lá, apagar a conta apaga os dados e ensina a remover o login nos Ajustes. **Obrigatória antes de outra pessoa usar o app.**
- **Verificado:** 896 testes, 5 da função, Mac e iPhone assinados com a capacidade, passo do nome visto em imagem; instalada, sem relatório de falha. **Não conferido:** login real com a Apple.
- **Próximo:** juntar o Hoje novo (`23337d0`, branch `claude/distracted-payne-03e60e`), se o Antônio autorizar. Conflitos previstos: `CURRENT_WORK.md`, `ROADMAP.md` e `project.pbxproj`.
- **Reversão:** `HeyChomp-149.zip` e `dados-antes-150.zip`.

## Lote: GitHub da Ada, Biblioteca, fim da apresentação, build 149, 25/12/2026

Pedidos do Antônio de 25/12.

- **GitHub da Ada em todos os modelos** (`GitHubTools`): resumo da conta e leitura de commits, issues, PR com as mudanças, arquivos e pastas. Só leitura; vale também para os bots de projeto. O transporte recusa qualquer outro endereço.
- **Conectar:** página da Ada > Conectar GitHub. Usa a conta em que ele já entrou neste Mac pelo `gh` e guarda no Keychain; token colado continua como saída. O modelo nunca vê o token. **Falta o Antônio clicar.**
- **Projeto HeyChomp** dentro do app agora aponta para esta pasta (era `~/Documents/ChatGPT/MyDude`). Só esse campo mudou.
- **Apresentação do time no widget removida**, do app e do código: tocava ao fim do onboarding e a cada abertura. O ajuste "Saudação ao abrir" só servia a ela e saiu. O fim do onboarding abre o widget direto. A gravação do Antônio já tinha sumido do disco: o defeito que ele viu depois da animação não foi reproduzido.
- **Foto e nome da conta do Mac** (`PersonPhoto`) no passo do nome, na barra de cima e em Ajustes > Conta. Entrar com a Apple segue desligado: ver a fase 4 do ROADMAP.
- **Página do Gantt:** Lembretes com a altura de Hoje; "Mais N na agenda" quando há mais de seis.
- **Biblioteca:** apagar um, os filtrados ou tudo, com confirmação. Vai para o Lixo com nome legível. Tarefa apagada não volta: antes, o histórico regravava tudo ao abrir (`deleted.json`).
- **Verificado:** 896 testes; iPhone compila; Ada leu o GitHub real com o Claude Code (21 s) e o Chomp repassou a ela (27 s), sem token no registro; instalada, aberta, sem relatório de falha, 13 resultados da Biblioteca intactos. **Não conferido:** Codex e Antigravity com o GitHub; a janela instalada, na tela.
- **Reversão:** `HeyChomp-148.zip` e `dados-antes-149.zip`.

## Lote: Hoje padrão e saúde preparada no Mac, chat de design, 25/12/2026

Pedido do Antônio de 25/12: arrumar o Hoje padrão e deixar a saúde organizada para quando os dados chegarem. Hoje editável continua no Congelado. Base `f9e4bc8` (148); ainda não instalado.

- **Hoje:** a cena grande só aparece com pedido esperando resposta; trabalho, foco e repouso viram uma faixa. O próximo compromisso vem primeiro, com o resto do dia ao lado quando há espaço. Foco e Entregas sem nada em 7 dias viram uma linha clicável. Em cartão estreito some o gráfico (`DayFigure`), que vazava pela borda.
- **Saúde comum aos dois apps** (`HeyChomp/Shared/Health`): modelo e contas da Rita saíram da pasta do iPhone. O treino guarda o tipo, não o nome em português. A média de 7 dias segue o calendário, então leitura velha não conta como desta semana.
- **Saúde no Mac** (`HealthViewModel`): um arquivo em `Health/health.json`, só para o usuário, coberto por "Baixar meus dados" e "Apagar conta"; quadro atrasado é ignorado e quadro vazio limpa. O bloco do Hoje e os três cartões da Rita só aparecem com dado recebido, com hora da leitura e "Apagar deste Mac".
- **Não existe ainda:** a ligação entre iPhone e Mac (nada chama `receive`), nem saúde na conversa da Rita. iCloud é proibido para saúde (App Store 5.1.3 ii) e o Mac não lê o app Saúde (`isHealthDataAvailable` deu falso no macOS 27.0.1). ROADMAP corrigido.
- **Verificado:** 905 testes no Mac e 28 no iPhone; os dois apps compilam; telas desenhadas fora do app com dados de teste, em 1050x800 e 1440x900, pt e en. **Não conferido:** app instalado, dado real de saúde, iPhone físico.
- **Aprovado pelo Antônio em 25/12**, vendo a prévia aberta no Mac com dados de exemplo.
- **Próximo:** chat do motor junta e instala. O Hoje editável é o primeiro da fila e só começa quando o Antônio tirar do Congelado.

## Lote: pasta HeyChomp, ensaio do limite, próximo compromisso, build 148, 25/12/2026

- **A pasta do projeto agora é `HeyChomp/`** (código em `HeyChomp/HeyChomp/`, pesquisa em `HeyChomp/Research/`, entitlements `HeyChomp*.entitlements`). O nome antigo fica em `LegacyName.swift`, nos scripts de instalação que reconhecem versões velhas, nas sementes de identificador de `update-project-sources.py` e nos registros históricos. As outras branches ainda têm a pasta antiga: o Git reconhece a mudança ao juntar, mas conferir.
- **Ensaio do limite** (`LimitDrill`): Ajustes > Modelos de IA > Simular limite. A próxima tentativa falha como limite de uso; troca, descanso (1 min) e resposta são os de verdade. Com IA real, Claude Code "chegou ao limite" e o Codex respondeu em 5 s, com o aviso na resposta. **Falta o Antônio ver na janela.**
- **Próximo compromisso** ignora evento de dia inteiro: Natal aparecia como "00:00" no Hoje, na Equipe e no widget. Achado pelo chat de design.
- **Sobras de teste:** 44.414 arquivos de preferências foram para o Lixo, com OK do Antônio. As preferências antigas `com.sieghart.app` ficaram.
- **Achados, sem correção:** (1) o GitHub da Ada não está conectado e, mesmo conectado, só o modelo da Apple tem a ferramenta; no motor (Claude Code, Codex, Antigravity) ela não existe. (2) O projeto HeyChomp dentro do app aponta para `~/Documents/ChatGPT/MyDude`, cópia de outubro e parcialmente só no iCloud.
- **Verificado:** 897 testes; iPhone compila; instalada, aberta, sem relatório de falha.
- **Reversão:** `HeyChomp-147.zip` e `dados-antes-148.zip`.

## Lote: nome antigo fora, Hoje sem invadir, boneco apoiado, build 147, 25/12/2026

Pedidos do Antônio de 25/12, testando a 146.

- **"Hoje" invadia "Lembretes" no mês:** a 146 só rolava com mais de 5 itens; com 5 vazava. Agora mostra tudo se cabe e rola se não cabe, e quem tem mais itens fica com o espaço. Visto com 5 e 8 compromissos e com 7 lembretes, no mês e na semana.
- **Sieghart virou HeyChomp** no código, nos textos, nas preferências e na pasta de dados (`~/Library/Application Support/HeyChomp`). Só `LegacyName.swift` ainda cita o nome antigo, para trazer os dados. "sig" é o identificador interno do Chomp nas conversas salvas e fica.
- A pasta do projeto trocou de nome na 148.
- **Boneco apoiado** (`ChompMark`) ao lado do nome, com a arte do ícone.
- **Rita passava pergunta dela para a Ada:** uma regra trocava de pessoa ao ler "algoritmo", "classe" ou "função". Agora só o Chomp distribui por assunto; em outra conversa, só chamando pelo nome.
- **Testes não sujam mais o Mac:** cada rodada deixava arquivos vazios em `~/Library/Preferences`; agora usam a pasta temporária.
- **Verificado:** 895 testes; iPhone compila; os 25 arquivos de dados chegaram idênticos à pasta nova. **Não conferido:** a janela instalada, na tela.
- **Reversão:** `HeyChomp-146.zip` e `dados-antes-147.zip`. A 146 lê a pasta com o nome antigo: ao voltar, renomear `HeyChomp` para `Sieghart`.
- **Próximo:** provar a troca de IA no limite; mais cinco tarefas reais; revisão do Astra.

## Lote: agenda, filtro, uso do Antigravity e Terminal dos bots, build 146, 25/12/2026

Pedidos do Antônio de 25/12, testando a 145.

- **Gantt muda evento de dia inteiro** (`all_day`, `CalendarViewModel.edit`): não havia como tirar o dia inteiro, e a confirmação só olhava o dia, então dizia "mudado" sem ter mudado. Agora confere dia inteiro, início e fim.
- **Consulta repetida depois de mudar algo lê de novo** (`ToolSession.changes`): a mesma leitura no mesmo pedido devolvia a resposta de antes de apagar.
- **Filtro da Agenda** (`AgendaSettings`): calendários por conta, com mostrar/esconder todos, e avisos em outra aba.
- **Visão do mês:** a lista de Hoje encolhe e rola dentro do cartão, sem invadir Lembretes.
- **Uso do mês:** respostas de antes da medição aparecem como "Não medido", nunca R$ 0. O consumo antigo do Codex voltou do registro dele (`recoverTeam`); o do Claude Code não existe em lugar nenhum.
- **Antigravity com valor:** o motor ignorava o consumo do fim do turno e a tabela não tinha os modelos atuais. Preços oficiais de Carbon, Neon, Helium e Hydrogen (25/12/2026) entraram no app; não se atualizam sozinhos. O nível de raciocínio no nome não muda o preço. As respostas antigas foram preenchidas pelo histórico local (`recover`).
- **Bots apagam (Lixo), movem, criam pasta e rodam comandos** (`FolderTools`, `ProjectCommand`): comando roda na pasta do projeto, com o ambiente sem chaves, até 2 min (máximo 15), e nada fica rodando depois. Pergunta sempre, até em "Liberado", porque um comando pode apagar, enviar ou sair da pasta.
- **Verificado:** 892 testes; iPhone compila; com IA real, Sonnet (14 s) e Neon (56 s) criaram, renomearam, rodaram comando e apagaram; Gantt mudou e apagou num calendário de teste; consumo do Neon igual ao registro do Antigravity. **Não conferido:** calendário real do Antônio, evento recorrente ou com convidados, comando longo pelo app.
- **Reversão:** `HeyChomp-145.zip` e `dados-antes-146.zip`.
- **Próximo:** Antônio retestar; revisão do Astra; dez tarefas reais.

## Lote: arquivos, agenda, voz que faz, página do Chomp, build 145, 25/12/2026

Pedidos do Antônio de 25/12, testando a 144.

- **Bots criam, editam e abrem arquivos** (`FolderTools`): não havia ferramenta de escrita. Só dentro da pasta do projeto (nem `..`, nem atalho, nem `.git`), com cartão de permissão; trocar um arquivo manda o antigo para o Lixo; não abre o que executa. Limite de ações por pedido subiu de 12 para 40. Comandos do Terminal pelo Claude continuam fora.
- **Gantt cria, muda e apaga eventos** (`CalendarTools`): o cartão mostra nome e horário, e o app confere com o evento real antes de mexer. Apagar pergunta mesmo em "Liberado"; mudar evento com convidados vale como envio. Só mexe nos calendários marcados na Agenda.
- **Agenda lida até o fim:** o Gantt recebia só 12 eventos contados do domingo, e dependia da semana aberta na Agenda. Agora são 14 dias a partir de hoje, e o texto diz até onde a lista vai.
- **Voz faz em vez de explicar:** com o modelo da Apple pronto, a voz ia para ele, que não repassa de verdade. Agora a IA conectada responde primeiro; o modelo do Mac fica para quando não há IA ou internet.
- **"Sieg"** saiu das instruções dos modelos e do histórico de voz salvo. O exemplo da apresentação virou uma pergunta rápida.
- **Página do Chomp:** uso do mês, quem cuidou do quê com custo, atividade, repasses reais (`BotRun.from`, `ProjectBook.team`). O cartão antigo de Repasses listava conversas abertas direto com o especialista. Conversas de antes da 145 entram uma vez, sem valor, ao abrir a página. "Em andamento" mostra só o que roda ou parou há menos de um dia.
- **Shift+Enter** quebra a linha em todos os campos de conversa; o campo do widget cresce.
- **Verificado:** 882 testes; app do iPhone compila; com IA real: arquivo criado e editado (Sonnet 11 s, Neon 30 s), pedido da voz com Gantt e Rita (30 s, sem áudio), três mudanças na agenda (20 s, calendário de teste). **Não conferido:** microfone, calendário real do Antônio, evento que se repete ou com convidados no EventKit de verdade. Reversão: `HeyChomp-144.zip` e `dados-antes-145.zip`.
- **Próximo:** Antônio retestar; revisão do código pelo Astra (só leitura); dez tarefas reais.

## Lote: aviso no canto, atualizar, etapa de voz, moeda e medidas, build 144, 25/12/2026

Pedidos do Antônio de 25/12.

- **Aviso preso no canto superior direito** (erro da 143): com a bolha, o cartão ficava invisível mas o lugar dele ainda valia para o mouse, e encostar no canto o abria. Agora só conta o que está na tela (`cardOnScreen`); espiar abre ao lado da bolha; no canto só aparecem pedido e falha, com botão de fechar. O pedido fechado continua em Aprovações.
- **Atualizar em "Uso do mês"**, no projeto e em cada bot: busca preços e câmbio e dá valor ao que ficou sem preço. O que já tinha valor não muda.
- **"O que pesa"** separa volume de preço: "custou 4,8× a média dos outros bots: processou 2,6× mais tokens e o modelo custa 1,9× mais por token".
- **Etapa de voz** (`VoiceLesson`, `VoiceVocabulary`, `OnboardingVoice`), depois de IA e permissões: três frases, microfone só após "Começar" e só durante cada frase, áudio nunca guardado. Aprende o que o reconhecedor troca nos nomes; palavra comum só vira nome quando a pessoa chama alguém. Vale na voz e no ditado; dá para esquecer. Usa o reconhecimento de fala da Apple, não um modelo de IA. O Antônio recusou o anel colorido: a Siri era referência de função, não de visual.
- **Moeda e medidas** (`DisplayUnits`, Ajustes › Geral): real, dólar, euro ou libra em Projetos e Uso de IA; °C ou °F no clima; a equipe recebe a escolha para responder em kg ou libra. Sem cotação, o valor fica na moeda de origem. Elinor continua em real, que é a moeda das contas.
- **Roadmap:** alfa com amigos na fase 1; fase 5 com o que os boards têm e o app não (Cofre primeiro).
- **Verificado:** 867 testes, app do iPhone compila, telas conferidas fora do app. **Não conferido:** microfone de verdade, aviso com o app em uso, troca de moeda no app instalado. Reversão: `HeyChomp-143.zip` e `dados-antes-144.zip`.
- **Próximo:** dez tarefas reais; decidir o destino do Feedback.

## Lote: Projetos por dentro, fundo branco e avisos, build 143, 25/12/2026

Pedidos do Antônio de 25/12 (voz e dois vídeos).

- **Consumo medido:** `TurnSpend`. O Claude Code informa modelo, tokens e valor de tabela em dólar; o Codex informa os tokens, e o preço vem do catálogo do app. Conferido com as duas IAs reais. Outros modelos aparecem como "sem preço", fora da soma. Real = dólar × câmbio que o app já baixava. É valor de referência, não cobrança.
- **Limite do projeto:** agora é um freio. Ao chegar nele os bots param e dizem por quê. Com limite, seguem sem usar modelos por chave de API.
- **Ficha do bot** (clique no cartão): o que faz agora, uso do mês, modelos, "o que pesa" (só do que foi medido), histórico por data ou por custo, Editar e Apagar. Guarda os últimos 1.000 pedidos por projeto; começa vazio, porque antes nada era medido.
- **Página:** cartões encolhem com a equipe (`BotGrid`), lista recolhe para uma faixa, pasta abre no Finder. O acesso dos bots novos saiu da página e fica em Editar projeto.
- **Modelos prontos** (`ProjectTemplate`): App ou site, Conteúdo, Validar uma ideia, Clientes e vendas, Estudos. Baseados em guias do OpenBot, lançamento do Grok Bot, coletânea OpenClaw e relatos no Hacker News, NVIDIA e dev.to. Reddit, X e YouTube não abriram direto na busca. "Estudos" é escolha nossa: quase não aparece nas fontes.
- **Fundo branco:** a cena 3D aparecia antes do primeiro quadro pronto. O retrato fica por baixo até ela desenhar. Medido em janela real, 1.964 leituras: antes, 462 células vazias; agora, 0. O branco em si não se repetiu no teste, nem no jeito antigo.
- **Avisos:** com a bolha, quem terminou aparece nela, pula com gesto próprio e espera até 60 s; o clique abre a conversa. Pedido de aprovação e falha viram cartão no alto à direita. No notch nada mudou.
- **Verificado:** 855 testes, app do iPhone compila, 28 testes do iPhone. **Não conferido:** o aviso com o app instalado em uso, um grupo real de bots na 143. Reversão: `HeyChomp-142.zip` e `dados-antes-143.zip`.
- A hora na Atividade saía "12:2"; agora "12:02" (instalado na 144).
- **Próximo:** o Antônio testar Projetos com um pedido real; decidir a etapa de voz do onboarding.

## Lote: widget, voz, idioma e bots, build 142, 25/12/2026

Pedido: vídeo do Antônio testando a 141, e "tem que pegar o idioma padrão do aparelho".

- **Widget abrindo no meio da tela:** a tela "Onde você quer o Chomp?" abria o painel no mesmo clique, ancorado no lugar antigo. Agora só muda de lugar; e `reveal()` aplica o lugar novo antes de posicionar o painel. "Cursor" passa a aparecer já no primeiro onboarding. Conferido com janelas reais nos cinco lugares.
- **Voz sem resposta:** a voz só usava o modelo local da Apple, que responde `modelNotReady` neste Mac. `VoiceAnswerEngine`: Apple quando pronta; senão a IA conectada, com resposta curta. Só o texto final é falado. Sem IA, diz o que falta. O texto lido da tela continua só no modelo da Apple. Respondeu de verdade em 10 s, sem áudio no teste.
- **Tela "fale comigo":** só diz "Boa" quando a resposta chega; se falha, avisa.
- **Idioma:** aparelho em português (BR ou PT) abre em pt-BR; qualquer outro, em inglês. A escolha feita no app vale mais.
- **Bots:** nunca houve limite. A apresentação oferece as seis funções, e o cartão "Novo bot" fica sempre na grade.
- **Hoje:** "Chat with Gantt" aparece como "Conversa com Gantt".
- **Verificado:** 845 testes. **Não conferido:** áudio falado e microfone. Reversão: `HeyChomp-141.zip` e `dados-antes-142.zip`.
- **Próximo:** build 143, Projetos (histórico por bot, gasto por modelo, cartões que encolhem, modelos prontos).

## Lote: onboarding novo no Mac, build 141, 25/12/2026

Pedido: "o onboarding novo (as telas novas e o fluxo novo) feito na aba de design". Não estava implementado no Mac; o app usava o de quatro missões.

- **Fonte:** boards `MacOnboarding`, `2`, `3` e `MacPermissoes` da proposta de design (artifact de 23/12).
- **Passos (`OnboardingStep`):** boas-vindas, nome, equipe, lugar, gostos, IA e agenda, permissões, fale comigo, exemplo de permissão, autonomia, projeto, pronto. Volta ao mesmo passo se o macOS reabrir o app.
- **Diferenças do board, de propósito:** IA e permissões vêm antes de falar, porque sem IA não há resposta. No lugar de "31 arquivos em 4 pastas", a resposta é real. Saíram o QR de pareamento e o resumo das 8h (não existem). As teclas são o atalho real (⌃⌥V). O nível do meio chama "Ler sozinha, perguntar para mudar", que é o que ele faz.
- **Gostos (`AboutPerson`):** nome e escolhas entram nas instruções da IA; a tela avisa. Mudam em Ajustes › Conta; "Baixar meus dados" e "Apagar conta" cobrem.
- **Níveis:** rever a apresentação não troca níveis escolhidos um a um.
- **Conferido:** 12 telas em janela real de teste; pergunta digitada respondida pelo Claude Code em 3 a 4 s. 840 testes; G16.08 (OCR da Apple) falhou uma vez com a máquina cheia, erro `e5rt` do sistema, e passou nas duas repetições.
- **Não conferido:** falar pelo microfone, ligar permissões de verdade, arrastar o ícone para os Ajustes, app instalado.
- Reversão: `HeyChomp-140.zip` e `dados-antes-141.zip`.

## Lote: menção, anexos, ditado e menu do chat, build 140, 25/12/2026

Pedido: @ sem autocomplete nem clique; menu de três pontos fora do padrão; grupo sem imagem, áudio e transcrição; fundo claro atrás dos personagens.

- **@ no grupo:** lista flutuante com clique, setas, Tab/Return e Esc. E-mail não é menção.
- **Anexos (grupo e individual):** imagem, áudio, PDF e texto pelo "+", arrastando ou com ⌘V; até 6. Áudio é transcrito no Mac (macOS 26) e a IA recebe só o texto. Imagem vai a Claude Code, Codex, Antigravity e APIs; Apple e modelos locais recusam com aviso. Conteúdo de arquivo vai como dado, sem segredos. Guardados em `HeyChomp/Attachments` (0600), apagados com a conversa.
- **Documento no individual** agora passa pelo motor (antes dependia do modelo da Apple, que não está pronto neste Mac).
- **Ditado no grupo:** o mesmo botão do individual. Microfone não foi testado.
- **Três pontos:** `ConversationMenu`, com a equipe, as conversas e apagar com confirmação.
- **Personagens:** saiu o disco de luz de trás em todos os movimentos. O vídeo enviado não pôde ser aberto (arquivo temporário já apagado): a correção vem da reprodução.
- **Onboarding antigo:** a última missão conecta uma IA e liga o motor. Será trocado pelo novo.
- **IA real:** as três leram o texto de uma imagem (9 a 14 s); m4a e opus transcritos; no grupo, Elinor cruzou documento e imagem em 7 s.
- 836 testes. **Não conferido:** janela real. Reversão: `HeyChomp-139.zip` e `dados-antes-140.zip`.

## Lote: grupos, Projetos e bots funcionando, build 139, 25/12/2026

Pedido: a aba Conversas do design era melhor (cada agente separado e em grupo) e Projetos tem que existir; a animação dos olhos dos bots era exagerada.

- **Grupos com motor (`GroupWorker`):** Diretoria: sem @ responde o Chomp, que passa trabalho aos especialistas à vista de todos e resume; com @ respondem só os chamados, em ordem, e um lê o outro. Turnos com drivers próprios: não travam a conversa individual. Dá para parar.
- **Bots de projeto:** usam a pasta, a função, o modelo e o acesso escolhidos. Passam trabalho com uma linha `@Nome: pedido`, no máximo quatro vezes por pedido. Em "Só perguntar", pedem até para ler a pasta. Sem "Sempre para este bot": o acesso se muda no projeto.
- **Limite de gasto:** o app não mede chave de API; projeto com limite não usa modelo cobrado assim.
- **Limitação:** pelo Claude Code, os bots leem a pasta, mas não alteram arquivos. Alterar, só pelo Codex, com permissão; não ensaiado.
- **Olhos:** não seguem mais o mouse nem andam de um lado para o outro. O corpo inclina um pouco, como o do Chomp, e a piscada é mais rara.
- **Conversas:** continuam selecionar, arquivar e apagar várias.
- **Ensaio com IA real (Claude Code):** agenda passada ao Gantt, 18 s; Rita e Elinor chamadas com @, 12 s; dois bots lendo uma pasta e passando trabalho, 16 s.
- **Não conferido:** janela real e movimento dos olhos.
- Reversão: `HeyChomp-138.zip` e `dados-antes-139.zip`.

## Lote: design junto com o motor e correções, build 138, 25/12/2026

Pedido: "Junta e corrige". Branch `integracao/design-e-motor`, merge de `ac15d4a` (chat de design). `main` intocada.

- **Junção:** ficaram a Agenda, o Uso de IA e o clima do motor; Hoje, Sistema, Áudio, Timers, Conta e o widget novo do design.
- **Widget:** todo formato abre em "Agora". Na bolha, no cursor e na barra de menus, a conversa fica na aba ao lado; na gaveta, embaixo. O relógio não corta mais na gaveta. O rosto do cursor ganhou disco mais claro e contorno.
- **Projetos e grupos:** escondidos na 138; voltaram na 139, com motor.
- **Janela:** saiu o vão extra no topo. **Idioma:** instalação nova segue o idioma do Mac; o estado do foco segue o do app.
- **Keep Awake:** agora dentro de "Timers e Keep Awake"; G38.03 atualizado.
- **Conferido:** 822 testes; Hoje, Conversas, Uso de IA, Timers, Sistema, Áudio, Agenda e os cinco formatos vistos em imagem de teste, com dados de exemplo. O pacote de testes não leva a arte nem as traduções: personagem verde e textos em inglês ali não são defeito do app.
- **Não conferido:** janela e widget reais, animações, bolha e cursor em uso.
- Reversão: `HeyChomp-137.zip` e `dados-antes-138.zip`.
- **Próximo passo:** o Antônio olha a 138 e aprova ou aponta; depois, passagem de trabalho e permissões na janela real.

## Lote: crítica do build 131 e referências, 24/12/2026 (noite)

Mesma branch, **sem commit, sem push, sem `main`.**

- **Barra lateral:** saiu o buraco antes de Ajustes.
- **Uso de IA:** refeita em grade única, com filtro por IA e período, barras por hora em "Hoje", limites em barras. Rótulos do gráfico desenhados à mão no meio da barra.
- **Agenda:** página nova (`AgendaPage.swift`), Semana e Mês, sete dias, dia escolhido e lembretes; junta eventos repetidos de duas contas.
- **Sistema:** rede que o macOS não informa aparece como "Indisponível"; memória, watts e bateria corrigidos.
- **Testes instáveis:** G32.24 e o motor do host usavam relógio que não espera, e o limite de 90 s disputava corrida com a resposta; agora a espera é real. G06.03 dá até 2 s para o sistema recolher o processo encerrado.
- **Referências do usuário** (quatro vídeos e FounderOS): critérios em `docs/criterios-de-design-2026-12-24.md`, enviados ao chat de design. Nenhuma skill de terceiros instalada.
- **Personagens em símbolos (ASCII):** estudo em `HeyChomp/Design/Concepts/ascii-2026-12-24/estudo.html`. O usuário rejeitou e logo depois gostou; quer talvez como padrão, com troca para a arte atual. **Não decidido, não implementado.** Grande funciona; a 64 pt ou menos perde o rosto.
- **Controle do iPhone pelo Mac:** só no Congelado do roadmap.
- **Hoje:** o cartão do resumo leva direto à página; saiu a ampliação com o X em cima do ícone.
- **Clima na barra de cima:** tocar ou parar o mouse abre a cena animada do Chomp. A cena usava o modelo 3D antigo; agora usa a pintura aprovada (cachecol no frio). O modelo 3D do clima ficou sem uso na tela, só nos testes: remover depois.
- **Críticas do usuário repassadas ao design:** widget sem a aba Equipe e personagens menores, sem corte; telas vazias (Timers, Keep Awake, Conta, Áudio, Conversas) são prioridade.
- **Pedido ainda não feito:** resumo do dia escrito pela IA.
- **Build 132 instalada:** 780 de 781 testes na rodada final; G16.08 (OCR da Apple) falhou com erro do sistema e passou repetido. Ainda tem o Chomp 3D no clima. Reversão: `HeyChomp-131.zip` e `dados-antes-132.zip`.
- **Build 133 (Chomp pintado no clima):** **instalada e aberta**, 781 testes passando. Não conferido na janela real: abrir o clima, tocar nos cartões de Hoje, Agenda e Uso de IA com dados reais.

- **Claude Code e Antigravity no motor (25/12):** ensaio com o motor real: resposta, memória ("meu número é 42"), ferramenta do app, permissão aceita e negada. Claude em 2 a 3 s; Antigravity em 10 a 15 s, já no modelo rápido.
- **Claude Code:** achado dentro do app Claude; login conferido por `claude auth status`; texto em pedaços; sem ajustes, plugins nem MCP pessoais; só busca na web e ferramentas do app.
- **Antigravity (`AntigravityDriver`, `agy acp` 1.5.22):** os ajustes pessoais dele liberam ler a pasta do usuário sem perguntar, e `--settings` não segura. Por isso roda em `sandbox-exec`, sem acesso a arquivos pessoais; comandos próprios são negados. Um processo por turno: manter vivo entre turnos economizaria uns 4 s.
- **Entrar na conta pelo app:** botão "Entrar" em Ajustes, Modelos de IA (Codex, Claude Code, Antigravity). A ferramenta abre o navegador; o app não vê senha nem token. Provado que as três abrem a página sem terminal; **o ciclo completo pelo botão não foi feito**, porque as contas já estão abertas.
- **Vídeo de painéis (25/12):** critérios em `docs/criterios-de-design-2026-12-24.md`. As skills oferecidas no vídeo não foram instaladas.
- **Build 134 instalada e aberta:** 789 testes. Reversão: `HeyChomp-133.zip` e `dados-antes-134.zip`.

- **Widget do design (25/12):** direção aprovada pelo usuário ("Está, pode seguir"). Commit ainda não autorizado.
- **Ensaio da junção com o design (só cópia, nada aplicado):** mesma base `da1114e`; 82 arquivos aqui, 61 lá, 12 em comum. Conflitos de código em três: `AgentRoomView` (manter a seleção em lote daqui e os grupos de lá), `WorkspaceViewModel` (vale a lista de lá, sem Keep Awake separado), `WorkspaceView` (vale `TodayPage` e o layout de Ajustes de lá; conferir que clima e cartões diretos seguem). `project.pbxproj`: gerar de novo pelo script. O design ainda está editando: repetir o ensaio quando ele parar.

- **Escolha de modelo (25/12, build 135 instalada, 795 testes):** o seletor da conversa lista os modelos da conta: Codex (`model/list`), Antigravity (`agy models`, nível médio de cada um) e Claude Code (Opus, Sonnet, Haiku; o Fable pede crédito pago e ficou fora). Responderam pelo motor: Astra 6.3, Sol 6.2, Terra 6.1, Opus, Sonnet, Haiku, Neon e Carbon.
- **Apple, Private Cloud, Ollama e LM Studio** aparecem sempre; fora do ar, apagados com o motivo. O modelo da Apple ainda responde `modelNotReady` neste Mac. Ollama e LM Studio não estão instalados: o menu leva ao site oficial. A escolha fica guardada por conversa. **Não visto na janela real:** o controle de tela não encontra o app.
- **Commit e push autorizados pelo usuário em 25/12** ("pode commitar o que foi feito e dar push"). `main` intocada.

- **Seletor de modelo redesenhado (25/12, build 136):** painel próprio, IA à esquerda e modelos à direita, versões antigas recolhidas. Visto em imagem gerada pelo código. O print do Antônio (11:47) mostra Claude Code e Antigravity respondendo na janela.
- **Próximo no motor:** provar um agente passando trabalho a outro e a troca de IA no limite.

- **Autorização permanente do usuário (25/12, "Pode, sempre"):** commit e push a cada versão testada, sem tocar na `main`.

- **Um agente passa trabalho a outro (25/12, build 137):** `ask_agent` roda o especialista pelo motor (`EngineHost.consult`), em turno próprio, com a pergunta formulada pelo Chomp, os dados e a permissão do especialista. Antes caía no modelo local da Apple e falhava sempre. Especialista não chama especialista. Escolha privada (Mac ou Apple) vale também para ele. Lembrete e pausa usam dados estruturados, não mais o texto original.
- **Ensaio real, com agenda de mentira:** "vê minha agenda, monta dois blocos de foco e me lembra às 8h30" funcionou com Claude (35 s) e Codex (52 s): Gantt leu e criou o lembrete, Rita montou os blocos. Repetido com a memória de modelos: no automático (53 s), Chomp no Gemini Helium, Gantt no GPT-6 Luna, Rita no Gemini Helium; Antigravity escolhido à mão, 76 s, também até o fim.
- **Memória de modelos (`ModelGuide`, `Engine/engine-models.json`):** pedido do usuário, "não deve ser fixo". Ordem por tipo de trabalho, vinda de pesquisa na web pelo Claude Code (Sonnet), semanal ou com modelo novo, mais as falhas e o tempo medidos neste Mac. Só nomes de modelos e medidas saem do app. API paga fica fora. Aparece em Ajustes, Modelos de IA. Duas pesquisas reais: a primeira não valeu (resposta recusada, causa não registrada na época), a segunda valeu em 48 s. Várias fontes são blogs e algumas avaliam a versão 5.5, não a 5.6.
- **Pedido novo, no Congelado:** memória da equipe por projeto, visível e apagável, com Obsidian opcional.

- **Build 137 instalada e aberta:** 806 testes. Reversão: `HeyChomp-136.zip` e `dados-antes-137.zip`.

**Próximo passo:** ver a delegação na janela real; juntar o trabalho do chat de design; troca de IA no limite.

## Lote: ditado, conversas em lote, Uso de IA leve e menos ferramentas, 24/12/2026 (tarde)

Pedidos do usuário por texto e por voz. Mesma branch, **sem commit, sem push, sem `main`.**

- **Private Cloud:** a resposta que o usuário viu foi do Codex. O PCC já aparece disponível, mas toda pergunta falha: o filtro de segurança da Apple roda no Mac e depende do modelo local, que ainda não está pronto. Não contornar o filtro. O usuário vai reiniciar o Mac depois.
- **Escolha privada é exclusiva:** Private Cloud, modelo da Apple no aparelho, Ollama e LM Studio, escolhidos à mão, respondem sozinhos ou dizem o motivo. Nada segue para outro modelo. A resposta mostra "Respondido por".
- **Ditado:** microfone na caixa de texto, com `SpeechTranscriber` da Apple, no aparelho. Escreve no rascunho e nunca envia. O caminho antigo derrubaria o app (áudio no formato errado) e perdia frases: corrigido. Whisper não foi testado.
- **Conversas:** sem o limite de 20 (teto de segurança de 500), selecionar várias, selecionar tudo, apagar e arquivar em lote, ver arquivadas.
- **Uso de IA:** a tela refazia as contas de todos os registros dezenas de vezes por quadro, no fio principal. Agora calcula uma vez e guarda. Totais e limites a cada 10 minutos ou no botão; checagem leve a cada 15 s para a ilha saber quem trabalha.
- **App instalado passa a ser Release (otimizado);** até o 130 era Debug.
- **Ferramentas:** ficaram Uso de IA, Agenda, Timers, Keep Awake, Sistema e Áudio. Janelas, Tela e energia, Biblioteca, Captura e Área de transferência saíram do menu e da busca (`AppSection.parked`); o código fica.
- **Hoje:** o cartão de tarefa só aparece com tarefa rodando agora. A tarefa pausada do CarPlay continua no quadro do Chomp.
- **Testes novos:** G33.74 a G33.77, G37.01 a G37.06, G38.01 a G38.05. 777 testes no Mac e 28 no iPhone, todos passando (na primeira rodada, com a máquina muito carregada, G06.03 e G33.28 falharam; passaram na repetição completa). **Instalado:** build **131**. Reversão: `HeyChomp-130.zip` e `dados-antes-131.zip`. **Não verificado:** microfone real, telas novas na janela real, ganho de fluidez sentido no uso.
- **Design:** cobrado pela segunda vez (widgets e telas novas dos boards), com tabela board por board.

**Próximo passo:** seguir a fase 1 do `ROADMAP.md` (escopo congelado pelo usuário). O roadmap antigo virou `ROADMAP-arquivo-2026-10-19.md`.

## Lote: motor com IA real, Private Cloud Compute e recursos guardados, 24/12/2026

Autorizado pelo usuário ("Pode começar" e, sobre o PCC, "eu posso logar no apple developer e você coloca o Private Cloud no app também, iphone, mac e watch"). Branch local `integracao/design-e-motor`, sobre `da1114e`. **Sem commit, sem push, sem `main`.**

- **Motor com IA real:** o app acha o Codex que vem no ChatGPT.app. Ensaio com o host de verdade (codex-cli 0.179): resposta, memória ("meu número é 42"), ferramenta do app por MCP, e arquivo criado só quando permitido. **Corrigido:** o Codex pergunta antes de chamar ferramenta MCP (`mcpServer/elicitation/request`) e o motor recusava; agora autoriza só o servidor `heychomp`, e a permissão real segue na `ToolSession`.
- **Private Cloud Compute no portal (equipe JZ8TU3BZ38):** registrados `com.heychomp.mac`, `com.heychomp.ios` e `com.heychomp.ios.watchkitapp` com a capacidade. O Xcode criou os perfis e, ao assinar o iPhone, o identificador dos widgets (`com.heychomp.ios.widgets`).
- **PCC no código:** Mac, provedor `applePCC` com driver próprio, limite de uso e grupo "Na nuvem privada da Apple"; iPhone, PCC primeiro e aparelho como reserva (a Rita fica no aparelho quando ele responde); Watch, `WatchBrain` responde sozinho sem o iPhone por perto, só conversa. Exige sistema 27.
- **Assinar o Mac com PCC:** `CODE_SIGN_STYLE=Automatic -allowProvisioningUpdates CODE_SIGN_ENTITLEMENTS=HeyChomp/HeyChomp.PrivateCloud.entitlements`. Sem o perfil, o macOS mata o app ao abrir; por isso a chave não está no arquivo padrão.
- **PCC ainda não respondeu:** um programa provisório com o mesmo perfil abriu e leu a janela de 32.768 tokens, mas este Mac devolve `systemNotReady` (e `modelNotReady` no modelo local). Suspeitos, não confirmados: Siri em `fr-FR` com o sistema em pt-BR, e 11 GB livres no disco.
- **Corrigido:** modelo da Apple não pronto aparecia como "Pronto" e atrasava a primeira resposta.
- **Papéis novos** nas instruções e no contexto: Elinor lê as finanças salvas com os totais calculados; Gantt tem diário e arquivos; Rita, foco da semana; Toni, assistente pessoal; Chomp, as ferramentas do Mac.
- **Recursos guardados** (`ParkedFeatures.visible = false`): gestos de impacto, ajuste fino de mouse e rolagem, clique de três dedos, Dock/maximizar/encerrar/Spaces, Bluetooth e Música, rotinas e trabalho em etapas. O código fica; o que estiver ligado continua visível. Nenhum estava ligado neste Mac e não havia valor do macOS para devolver.
- **Verificado:** 762 testes no Mac (novos G33.68 a G33.73) e 28 no iPhone; iPhone e Watch assinam para aparelho real com PCC.
- **Instalado:** build **130**, motor ligado (`engine.useAgentEngine`). Reversão: `HeyChomp-129.zip` e `dados-antes-130.zip`. A sessão antiga de Keep Awake estava salva como ativa, mas sem proteger nada (não religa ao abrir); o app a encerrou ao fechar. **O Keep Awake está desligado.**
- **Não verificado:** conversa na janela real, PCC respondendo, iPhone e Watch físicos, voz.
- **Falta:** cartão de permissão na ilha com "Ler tudo"; "Modelos de IA" em inglês; trocar a voz online antes de publicar; estúdio de animação e barra lateral antiga continuam no código.
- **Próximo passo:** deixar o Apple Intelligence pronto, testar o PCC, pitacos do usuário, commit e `main`.

## 25/12/2026: oito correções e painéis (chat de design, commit `ac15d4a`, junto na 138)

O usuário respondeu "Está, pode seguir" ao rumo do widget. Isso não autoriza commit nem aprova as outras telas.

- **Widget:** no máximo quatro atalhos, sem recurso congelado, com o nome ao passar o mouse; Aprovações mostra um pedido inteiro e "mais N"; "na agenda" e "no Terminal" no lugar dos nomes internos; uma linha por pessoa; Silêncio diz até que hora e tem "Voltar a avisar".
- **Timer:** tempos prontos entre os modos e a régua. **Ajustes:** Geral, Avisos e Teclado usam a altura da janela; ficou só "Reduzir movimento", que também para os personagens.
- **Hoje:** uma cena manda; embaixo, foco, entregas e próximo compromisso. **Sistema:** processador em pontos, memória em medidor, disco em blocos. **Rita:** foco do dia, semana e cinco semanas. **Elinor:** valor livre com o caminho até o salário; sem extrato, a página inteira recebe o arquivo.
- **Projetos e Conversas:** cartões ocupam a altura disponível.
- **Verificado:** 771 testes em 165 suítes passaram às 11:59 e o app compilou em seguida; nenhum arquivo Swift mudou depois disso. Telas desenhadas em 1050x800 e 1440x900, com dados, vazias e em inglês, e olhadas uma a uma.
- **Não verificado:** nada foi usado no app aberto; tudo desenhado fora da tela com dados de exemplo. Soltar arquivo na Elinor, passar o mouse e "Voltar a avisar" não foram testados à mão.
- **Achado no motor (não mexi):** `ToolCatalog.call` monta o pedido com `summary` = "nome_da_ferramenta {json}"; pedidos reais de ferramentas do Mac ainda mostram esse texto ao usuário.
- **Falta:** Cofre; relatório semanal da Rita; "Não lidas"; "Reunir a equipe toda"; grade de ferramentas do widget ainda oferece itens congelados na edição.
- **Próximo passo:** o outro chat junta a partir daqui; depois do ok do usuário, instalar e usar no app aberto.

## 25/12/2026: espaço vazio e widget (chat de design, commit `ac15d4a`, junto na 138)

**Pedido do usuário:** telas com espaço vazio demais (Timers e Conta citadas); no widget, tirar a equipe e diminuir os personagens, que quase eram cortados.

**Feito:**
- **Widget:** sem a aba Equipe. "Aprovações" só existe quando há pedido; sem ela, some a linha de abas. `IslandActor` agora é um quadro que contém o personagem inteiro com o acessório (medido em oito poses de cada um). Quem usar `IslandActor` não precisa mais de `width/height` próprios.
- **Timers e Keep Awake** na mesma página (`FocusPage`, `KeepAwakeCard`); `.keepAwake` abre a mesma tela que `.focus`. Condições do Keep Awake ficam em um popover. Embaixo, foco de hoje e da semana e o ritmo do Pomodoro.
- **Ajustes:** Conta entrou em Geral, com privacidade, "No seu Mac" e aparência em quatro cartões. A aba `account` deixou de existir. Avisos ganhou o horário de silêncio (o mesmo da Agenda). Teclado em duas colunas.
- **Hoje:** "Precisa de você" manda, com Permitir, Ver e Negar na mesma linha; com pouca coisa feita, os cartões encolhem.
- **Conversas vazia:** os seis e a caixa de texto, que manda para o Chomp. **Áudio** em duas colunas e em português. **Equipe** sem o anel que encolhia o personagem.

**Não verificado:** nada disso foi usado no app aberto (só desenhado fora da tela). Popover de Condições, envio pela caixa de Conversas vazia e o botão Ver em Hoje não foram clicados.

**Falta:** Teclado, Avisos e Geral ainda deixam mais preto que um terço a 1440x900 em alguns casos (conferir com o usuário); Cofre; relatório semanal da Rita; "Não lidas"; "Reunir a equipe toda"; filtrar ferramentas guardadas nos atalhos do widget.

**Próximo passo:** resposta do usuário às imagens; com o ok, juntar, instalar e usar no app aberto.

## 24/12/2026, 18:55: telas novas do Mac (chat de design, commit `ac15d4a`, junto na 138)

**Feito:** widget com o personagem no centro; grade única em Hoje, Equipe, Conversas, Timers, Keep Awake, Sistema, Áudio e Ajustes; telas novas Projetos, Novo projeto, Novo bot (`Features/Projects`) e conversa em grupo (`GroupConversation.swift`), com Diretoria e um grupo por projeto na lista de Conversas. Projetos e bots ficam em `Projects/projects.json`. Sem motor, o envio no grupo fica desligado e a tela diz isso.

**Ligação do motor:** implementar `ProjectEngine.send` e atribuir a `ProjectsViewModel.shared.engine` (referência fraca: alguém precisa segurar o objeto). Devolver por `receive`, `setWriting`, `setState`, `setSpent` e `note`.

**Verificado:** app compilou às 18:36 com as telas novas. **Não verificado:** a última correção (cartões de bot sobrepostos em 1050 pt, em `ProjectsPage.swift`) não foi compilada nem vista; `ProjectBookTests.swift` nunca rodou; a suíte completa não roda desde antes do widget novo (última: 764 passaram).

**Falta:** Cofre; relatório semanal da Rita; "Não lidas" em Conversas; "Reunir a equipe toda" em Equipe; "Só perguntar" cortado em Limites a 1050; ajustes pequenos (Ada flutuando em Hoje, "Preferred outputs" em Áudio, Conta com metade vazia, trio passando da borda em Geral); esconder ferramentas guardadas nos atalhos do widget; folhas board ao lado da tela; crítica de design e acessibilidade.

**Próximo passo:** `bm.sh tests`, `bm.sh app`, desenhar Projetos em 1050 e seguir a lista acima.

## Lote: widget do Mac refeito, Hoje e Equipe, 24/12/2026

O usuário abriu o build 130 e recusou o widget: continuava o verde antigo. Ele tinha razão, o lote de 23/12 quase não mexeu na ilha. Feito em `claude/distracted-payne-03e60e`, sobre `da1114e`. **Sem commit, sem push, não instalado: falta a autorização do usuário.**

- **Ilha:** preta, sem lavado verde e sem trilhos de botões. Formas: repouso, trabalhando, espiar com o mouse, pedido de aprovação, alguém terminou, ouvindo, resposta e aberta (Agora, Equipe, Aprovações). Páginas de ferramenta no mesmo visual.
- **Lugares (Ajustes > Widget):** notch, bolha, junto do cursor, painel lateral, só na barra de menus. Código em `IslandForms.swift` e `CompanionAccessory.swift`.
- **Menu e ícone da barra**, telas **Hoje** e **Equipe** refeitos com dados do app.
- **Aprovar com segurança:** o aviso mostra o que será feito e o destino; texto longo ou cortado só se permite no cartão completo.
- **Digitando no painel**, tirar o mouse não o fecha.
- **Mudou de propósito:** clicar na ilha com IA trabalhando abre "Agora", não mais a página de Uso de IA (teste G04.10 atualizado).
- **Verificado:** 764 testes no Mac, todos passando (8 novos em `IslandFormsTests`); o app compila. Todas as formas desenhadas fora da tela.
- **Não verificado:** nada disso rodou no app aberto. Arrastar a bolha, gruda nas bordas, mouse, tela cheia e gaveta lateral precisam ser usados de verdade. Microfone e voz não testados.
- **Não existe ainda:** copiloto ao vivo, barra ao selecionar texto, "passo 2 de 3" no cursor, gaveta que encolhe outras janelas, widgets do macOS, "Reunir a equipe toda". Projetos, Novo bot, Grupo/Empresa e Cofre dependem de tipos que o motor não tem. Uso de IA e as abas de Ajustes ainda diferem da proposta.
- **Ao juntar com o checkout principal, conferir:** `WorkspaceView` (só `.overview` e `.team`), `CompanionWorkspaceHome` (a struct de mesmo nome ficou sem uso), `AgentRoomView`, `LocalChatPrompt`, `DisplayPowerView`, `NotchWidgetViewModel`, `Localizable.strings`, `project.pbxproj`.
- **Próximo passo:** usuário olhar as imagens; com o ok dele, juntar, instalar e usar no app aberto.

## Lote: design e motor juntos, 23/12/2026

Autorizado pelo usuário ("Pode juntar"): branch local `integracao/design-e-motor`, com `feature/motor-ferramentas` e `claude/distracted-payne-03e60e` (`f9d668d`). **Sem push e sem tocar na `main`.** O merge na `main` só depois da crítica do usuário.

- **Telas do motor no visual novo:** Provedores virou a aba "Modelos de IA" em Ajustes (também no ⌘K); a barra lateral nova não tinha caminho até ela. O seletor de modelo foi para a caixa de texto e mostra quem paga. O cartão de permissão tem rosto, frase simples e só libera um pedido longo depois de rolar até o fim.
- **Corrigido:** "Apagar conta" agora remove também as chaves de API do motor.
- **Verificado:** 756 testes no Mac (novos G33.65 a G33.67) e 28 no iPhone; os três apps compilam. Modelos de IA e cartão de permissão desenhados fora da tela.
- **Instalado, a pedido do usuário:** build **129** em `/Applications/HeyChomp.app`, mesma identidade, Keep Awake transferido e confirmado. Reversão: `HeyChomp-128.zip` e `dados-antes-129.zip` em `~/Library/Application Support/HeyChomp-reversao/`.
- **Não verificado:** motor com modelo ou chave real (`useAgentEngine` desligado por padrão), voz, seletor de modelo na janela real.
- **Falta:** cartão de permissão na ilha com "Ler tudo"; aba "Modelos de IA" em inglês; a conversa da Elinor ler as finanças; papéis novos de Toni e Gantt nas instruções de IA.
- **Fora do commit:** `HeyChomp/Design/Concepts/peeking-team-2026-11-16/bots-sem-fundo.zip` (7,5 MB, arte do usuário).
- **Próximo passo:** pitacos do usuário no app aberto, ajustes, e então a `main`.

## Lote: design novo no app de verdade (iPhone, Mac e Watch), 23/12/2026

Pedido do usuário (22/12): implementar todo o design novo no app, sem dados de mentira. Feito nesta cópia (`claude/distracted-payne-03e60e`). **No PR #18 (sobre o #14), junto com o lote da conta abaixo. Ainda sem merge. O app instalado em `/Applications` não foi trocado.**

- **iPhone:** app refeito com dados reais. O protótipo (`MockDataSource`, ViewModels por tela, galeria de widgets) saiu. O que funciona e o que falta está em `HeyChomp/iOS/README.md`.
- **Watch e widgets:** alvos novos no projeto do iPhone.
- **Finanças:** `Shared/Finance` (contas, extrato OFX/CSV, valor livre, parcelas, cobranças repetidas, metas) é usado pelos dois apps. No Mac, `Features/Finance` grava em `Finance/finance.json`, dentro da pasta já coberta por "Baixar meus dados" e "Apagar conta".
- **Mac:** Elinor com cinco abas; Rita com foco por dia (`FocusLog`, conta a partir de agora); Gantt com diário e arquivos; Toni assistente pessoal (Mapas, WhatsApp, ligação); captura e áudio com o Chomp. Personagens em vetor. Saíram os números de exemplo, as pílulas dos botões e o cargo "Fundador" que aparecia sem ninguém informar.
- **Verificado:** 545 testes no Mac (novos G36.01 a G36.06) e 28 no iPhone, todos passando; os três apps compilam. Telas do Mac desenhadas fora da tela, com dados, vazias e em inglês. No simulador do iPhone: abertura inteira, importar extrato, apagar tudo (nenhum arquivo sobrou), foco com Live Activity. Watch: tela da equipe e da Rita abertas.
- **Não verificado:** respostas do modelo da Apple (o modelo não está pronto neste Mac nem nos simuladores), microfone e voz (sem autorização), widgets na tela de início, tocar em pedidos pelo Watch, aparelho físico, uso do Mac com o app aberto.
- **Falta no motor (sessão do motor):** a conversa da Elinor no Mac ainda não lê as finanças; os papéis novos de Toni e Gantt precisam entrar nas instruções de IA (`CompanionSpecialist*`). O motor também mexe em `WorkspaceViewModel.swift` (`.providers`): conferir ao juntar.
- **Depende do usuário:** autorizar a junção das três linhas (motor, design premium, conta + este lote); fonte de dados bancários; portal da Apple.

## Lote: entrar com a Apple e apagar conta, 22/12/2026

Decisão do usuário (22/12): **iCloud e função mínima**. Mesma branch do lote abaixo. **Sem commit.** Nada foi criado no portal da Apple nem publicado.

- **Desligado até a configuração:** o botão da Apple só aparece com `AppleSignInSetup.revocationAddress` preenchido (e, no Mac, com o entitlement). O passo a passo está em `HeyChomp/Cloud/revoke-apple-login/README.md`.
- **Compartilhado pelos dois apps:** `Shared/Services/Account/` (conta no Keychain, login, revogação, `AccountViewModel`).
- **Apagar conta:** digitar APAGAR, confirmar com a Apple, apagar os dados, revogar, esquecer a conta. Se a revogação falha, os dados somem do mesmo jeito e o app ensina a remover o login nos Ajustes.
- **Mac:** `PersonalData.swift` é a lista única do que é pessoal, usada em "Baixar meus dados" e em apagar. **Recurso novo que grave conteúdo pessoal em preferências precisa entrar nela.** O app apaga ao fechar e confere ao abrir, porque as telas abertas regravariam as cópias em memória.
- **Corrigido:** "Baixar meus dados" deixava de fora a conversa por voz, tarefas, rotinas e lembretes, que ficam nas preferências.
- **iPhone em Debug:** `-reviewAccount signedOut|signedIn|revokeFails` mostra as telas com uma conta de mentira.
- **Verificado:** 539 testes no Mac (novos G35.04 a G35.11), 5 da função, e no simulador o botão real da Apple, a recusa sem conta no aparelho e o fluxo de apagar com a conta de mentira.
- **Release do iPhone:** não compilava, porque `previewEnvironment` só existia em Debug. Corrigido em `PreviewSupport.swift`.
- **Não existe ainda:** sincronização pelo iCloud (CloudKit). Hoje a conta só guarda nome e e-mail no aparelho, e as telas dizem isso. Quando a sincronização entrar, apagar conta precisa apagar também a zona do iCloud.
- **Não verificado:** login, confirmação e revogação reais com a Apple; apagar no app real do Mac (só a lógica foi testada, em pasta e preferências temporárias).
- **Próximo passo:** os passos do portal, que são do usuário, e depois a sincronização pelo iCloud.

## Lote: conta, haptics do iPhone e links legais, 22/12/2026

Itens de conta exigidos pelo usuário para o lançamento (10/12). Branch `claude/distracted-payne-03e60e`, avançada até `design/visual-gelo` (PR #14) para usar as abas novas dos Ajustes. **Sem commit.**

- **Haptics no iPhone:** `iOS/HeyChompMobile/DesignSystem/Haptics.swift`. Todo botão dá um toque leve quando a ação roda; rolar a lista não vibra. Seletores segmentados usam o retorno de seleção. A raiz, as folhas e a tela de voz aplicam o estilo, porque folhas não herdam o da raiz.
- **iPhone, Ajustes › Conta:** `Features/Settings/AccountView.swift` (`-startScreen account`).
- **Mac, Ajustes › Conta:** `Features/Account/Views/AccountSettingsView.swift`, com "Baixar meus dados" de verdade (`PersonalDataExport.swift`): .zip com permissão 0600, sem ajustes do app nem Keychain.
- **Links legais:** `Shared/Models/LegalDocument.swift`, compilado pelos dois projetos. Sem endereço https, a linha é texto e não botão. **O usuário precisa preencher os dois endereços.**
- **Fora da tela de propósito:** Cofre, que ainda não existe. Entrar, sair e apagar conta estão no lote acima.
- **Testes:** 531 passaram no Mac, com os novos G35.01 a G35.03. O G35.03 pegou um erro real, já corrigido: ao substituir um .zip antigo, o novo herdava as permissões dele. No simulador (iPhone 17 Pro, iOS 26.5), um registro temporário confirmou um toque por botão nas telas conferidas, e um endereço temporário abriu o documento. Os dois foram removidos.
- **Não verificado:** a vibração em aparelho físico e o painel de salvar do Mac clicado na janela real.
- **Watch:** não há alvo no projeto, então não há haptics a pôr. **Mac:** os haptics (`IslandHaptics`) estão sem commit no checkout principal, de outra sessão, e não foram duplicados.

## Lote — motor de agentes, plano 3 pronto, 22/12/2026

- **Estado:** as 10 tarefas, a revisão final e as correções estão na branch `feature/motor-ferramentas`, com commits locais e sem push. 735 testes passando e o esquema `HeyChomp` compila.
- **Não verificado:** nada rodou com modelo, CLI ou chave real, e as telas novas não foram vistas no app aberto. A preferência `useAgentEngine` segue desligada.
- **Próximo passo:** o novo design ainda é proposta, em edição no chat "Fechar redesign", e não está em código; o PR #14 (`design/visual-gelo`) é a versão anterior, de 02 e 03/12. Quando o novo for aprovado, implementá-lo sobre o motor e então seguir `docs/superpowers/checklists/motor-clis-reais.md`.
- **Decisões e pendências:** `docs/superpowers/handoffs/2026-12-22-motor-handoff.md`.
- **Regra nova, sem commit:** em "Liberado", o motor também pergunta antes de enviar, apagar e publicar. 736 testes passando.
- **Requisitos novos (ligações do Toni, voz do usuário e o que falta para o TestFlight):** `docs/superpowers/specs/2026-12-22-equipe-ligacoes-e-voz-requisitos.md`. Só anotados.
- **Referência nova do usuário (22/12): Roamies** (`KenKaiii/Roamies`, AGPL-3.0). Ele quer explicações desenhadas na tela, visual pixelado com o próprio Chomp e voz fluida no Mac, iPhone e Watch. Recriar em Swift; não copiar código sem decisão sobre a licença. REA pronta em `research_notes/Engenharia reversa 2026-12-23/`; nada implementado. **Ordem do usuário (23/12):** terminar o design, mergear tudo na `main`, e só então Watch e recursos no estilo Roamies. Voz pt-BR preferida: Chatterbox, com mais vozes; Piper rejeitado.

## Lote — engenharia reversa do Muse (Meta) para o Toni, 09/12/2026

Pedido (sessão filha): REA do Muse para orientar o Toni; depois o usuário pediu a REA no `/Applications/Muse.app` e no `~/Downloads/Muse-15.1.dmg` e a UI inteira (6 capturas). **Sem commit e sem mexer em código do app.**

- **Resultado:** `research_notes/Engenharia reversa 2026-12-09/engenharia-reversa-muse-2026-12-09.md` e uma linha nova no `RESEARCH_INDEX.md`.
- **Como:** 19 fontes públicas lidas (Meta EUA e Brasil, post de segurança do Muse, Stripe, TechCrunch, CNBC, Engadget, Canaltech, CSA e outras). REA 6.10.1 em análise estática: o DMG é o mesmo build 15.1 do app instalado; casca nativa em Swift com UI web React ("Hatch", 941 módulos) embutida. Nada foi executado nem logado pela análise; sem decompilação (sem Hopper/Ghidra).
- **Principais achados:** VM na nuvem por usuário com o Sentinel aprovando conectores e saída de rede; compras pelo Link da Stripe com cartão de uso único e aprovação do total; ligações só nos EUA e pagas, sem dizer claramente que é IA; no Brasil não há iFood nem restaurantes (Rappi só mercado e farmácia); WhatsApp é canal de conversa e, no Mac, só leitura. O Mac é um "nó" local (iMessage, Mail, Notas, WhatsApp, controle do computador) e tem um daemon root para rodar tarefas com o Mac bloqueado.
- **Falhas:** o `inspect-artifact` da REA recusa o `.app` (sem `CFBundleExecutable` no Info.plist) e a primeira passada no DMG falhou por estar montado em paralelo; ambos foram contornados. Algumas fontes (Reuters, Help Center da Meta) não carregaram e estão marcadas no relatório.
- **Próximo passo sugerido:** levar o modelo de permissão (permitir/negar/perguntar fora do modelo, escritas sensíveis sem "Sempre permitir", aprovação do total) para o cartão de Permitir do plano 3 do motor; verificar programas oficiais do iFood e do WhatsApp Business antes de desenhar o pedido de comida.

## Lote — motor de agentes, plano 2 (drivers reais), 08/12/2026

Pedido do usuário: deixar todo o núcleo do motor pronto antes do PCC ("mete bala"). Branch `feature/motor-integracao`, criada a partir de `feature/motor-de-agentes` (PR #15). Commits locais de `c98e2b2` a `9c868f6`, **sem push**.

- **Feito:**
  - EngineIO (processos e HTTP), com a guarda de 90 s renovada por `.activity`.
  - Drivers OpenAI-compatível, Codex (`app-server`), Claude Code (`-p stream-json`) e Apple no dispositivo.
  - Chaves no Keychain.
  - Leitura de uso do Codex com troca preventiva.
  - `EngineHost` com estado em disco (0600) e drivers reaproveitados entre turnos.
  - `EngineChatGenerator` ligado pela preferência `useAgentEngine`, que vem desligada; desligada, o chat é o de antes.
  - Voz e PCC não foram tocados.
- **Verificação:** 646 testes passando; o build do esquema HeyChomp passou. Houve revisão por tarefa, revisão final da branch e uma rodada de correções: vazamento do app-server, `model: "default"` no Codex, guarda de 90 s, login que deixava o provedor parado para sempre, corrida no EngineIO e redação antes do corte.
- **Pendências:** `docs/superpowers/plans/2026-12-08-motor-drivers-pendencias.md`. Antes de ligar a preferência é preciso resolver memória e persona no chat do motor, a escolha de modelo e a conferência das CLIs reais.
- **Próximo passo:** plano 3 (ferramentas e MCP, cartão de permissão, tela Provedores, escolha de modelo, ACP e drivers Anthropic e Google), depois o plano 4 (voz). O PCC fica para quando o App ID tiver o perfil.

## Lote — haptics no notch (Mac), 22/12/2026

Pedido do usuário, a partir da REA do Perssua. **Sem commit. Instalado como build 128 a pedido do usuário (ver abaixo).**

- **Novo:** `Shared/Services/Input/IslandHaptics.swift`, que usa o `NSHapticFeedbackManager` com dois padrões: alinhamento e passo. Há um intervalo mínimo de 35 ms entre passos, mas o alinhamento sempre toca. O macOS só vibra num trackpad Force Touch com o dedo apoiado e segue o ajuste do sistema "Clique Forte e retorno tátil", por isso não há preferência própria.
- **Ligado em:**
  - `DurationRuler`, em `TimerToolsView.swift`: o mostrador de minutos do timer e do pomodoro, que também aparece no notch. Cada passo dá um toque leve; as marcas com número e as pontas dão alinhamento. O ajuste pelo teclado ou VoiceOver não vibra.
  - `IslandLayoutEditor`: alinhamento quando o botão arrastado entra numa posição (trilho e ferramentas).
- **Testes:** `Tests/SwiftTesting/Core/IslandHapticsTests.swift` (G34.01 e G34.02). G34.01, G34.02, G01.01 a G01.07 e G12.05 passaram: 10 testes.
- **Atenção, trabalho de outra sessão neste checkout (branch `feature/motor-ferramentas`, arquivos de 08/12, sem commit):** `ClaudeCodeDriver`, `CodexDriver` e `ChildEnvironment` usam `MCPLink`, que fica em `MCPToolEndpoint.swift`, e esse arquivo não está no pbxproj. O `EngineMCPTests` usa `LocalMCPServer`, que ainda não existe. Assim, nem o app nem os testes compilam no estado em que ela deixou. Para testar, o `MCPToolEndpoint` entrou e o `EngineMCPTests` saiu do pbxproj só durante a execução. Depois o pbxproj voltou ao estado dela, mais os 2 arquivos novos de haptics. Não mexi nos arquivos dela.
- **Instalação, 22/12 às ~17:50:** build **128** (Debug, universal, time JZ8TU3BZ38) em `/Applications/HeyChomp.app`. Ele compilou com o checkout das 17:47, inclusive o motor em andamento da outra IA, que continua atrás da preferência `useAgentEngine` desligada. Fluxo do Keep Awake: abrir o 127 com `--resume-keep-awake-session`, `prepare`, fechar normalmente, `install-current-app.sh` e abrir o 128 com `--resume-keep-awake-session` ("handoff verified"). O Keep Awake está ativo, sem prazo e com a tela acordada. O 127 ficou em `/private/tmp/heychomp-previous-app.MurRb6/HeyChomp.app`, uma pasta temporária.
- **Incidente com o pbxproj:** outra IA estava trabalhando neste checkout ao mesmo tempo (commit `1846bb4`, 17:47, servidor MCP local). Ao restaurar o pbxproj depois do build, sobrescrevi os registros dela de `MCPToolEndpoint` e `LocalMCPServer`. Corrigi: o pbxproj foi reconstruído a partir do `HEAD` com `update-project-sources.py`, que também registrou os arquivos novos dela ainda sem commit (`EngineSettings`, `ModelCatalog`, `EngineModelCatalogTests`) e os dois de haptics. **A outra IA deve conferir o pbxproj.**
- **Não verificado:** a vibração real no trackpad, que precisa da mão do usuário no trackpad.

## Lote — engenharia reversa do Perssua 0.28.3, 08/12/2026

Pedido do usuário: fazer a REA do `/Applications/Perssua.app` e incluir na análise do OpenBot, do Grok Bot e dos outros. **Sem commit.**

- **Resultado:** seção 6 de `research_notes/Engenharia reversa 2026-11-30/engenharia-reversa-5-apps-2026-11-30.md`, mais a coluna do Perssua no quadro comparativo, os itens nas seções 8 e 9 e o anexo da REA. Também há uma linha nova no `RESEARCH_INDEX.md`.
- **Como:** análise estática, sem abrir o app. O `app.asar` foi extraído no scratchpad. A REA 6.10.1 (`analyze-javascript-application`) rodou nos 358 arquivos do próprio app (sem `node_modules`). Os nativos foram lidos com `otool`, `nm` e `strings`. O DMG de `~/Downloads` é o mesmo build do app instalado (SHA-256 do `app.asar` igual).
- **Principais achados:** é um copiloto de conversa ao vivo, não um app de agentes. O modo invisível é `setContentProtection` + Dock escondido. O login do ChatGPT finge ser a Codex CLI. As chaves de API ficam em texto puro. O driver de áudio é fork do BlackHole (GPL-3.0). O áudio do sistema vem do Core Audio Process Tap, e a transcrição local usa o `SpeechTranscriber` e o whisper.cpp. Há ainda a ponte MCP com Codex, Claude, Cursor e Grok e a bolha no notch com "eagerness".
- **Nesta máquina:** o app já tinha sido aberto (`~/.perssua/bridge.json` e `~/Library/Application Support/Perssua`). Nenhuma config de Codex ou Claude tem o MCP `perssua`, e o driver de áudio não está instalado.
- **Próximo passo sugerido:** haptics no notch, "eagerness" da ilha e modelo rápido na primeira resposta da voz, em lotes separados e só com pedido do usuário.

## Lote — identificadores padronizados (com.heychomp.*), 18/11/2026

Pedido do usuário: padronizar com o mesmo prefixo e aceitar conceder as permissões de novo. **Sem commit.**

- **Mac:** `com.sieghart.app` → `com.heychomp.mac`; testes → `com.heychomp.mac.tests` (pbxproj e `Tools/update-project-sources.py`). Os apps auxiliares de render também mudaram para `com.heychomp.*`.
- **iOS:** `com.heychomp.ios` (antes `com.heychomp.mobile.prototype`). Reservados: `com.heychomp.ios.widgets` e `group.com.heychomp` (tabela em `HeyChomp/iOS/ARCHITECTURE.md`).
- **Migração no app:** `LegacyIdentifierMigration` (em `CompanionPreferences.swift`, chamada no início de `HeyChompApp.init`) copia uma única vez as chaves do domínio `com.sieghart.app` que ainda não existem no novo. O token do GitHub passa de `com.sieghart.app.github` para `com.heychomp.mac.github` na primeira leitura (o macOS pode pedir para liberar o acesso ao item antigo). Os arquivos em Application Support/Sieghart não mudam.
- **Scripts:** a instalação e o lançamento exigem `com.heychomp.mac`. `check-update-identity.sh` aceita uma única migração a partir de `com.sieghart.app` com o mesmo time, comparando a exigência de assinatura com o identificador trocado. `hold-awake-during-update.py` lê o arquivo de preferências mais recente entre o novo e o antigo (o Keep Awake continua protegido na primeira atualização). `DockSpacesController.protectedBundles` usa o identificador novo.
- **Verificação:** build do Mac assinado com o time JZ8TU3BZ38 e `com.heychomp.mac` (BUILD SUCCEEDED, sem registrar App ID: build sem `-allowProvisioningUpdates`). `check-update-identity.sh /Applications/HeyChomp.app <build novo>` passou com o aviso de migração. Testes: G08.08 (migração de preferências), DockSpaces e área de transferência passaram; os 8 testes Python do guard do Keep Awake passaram. Build do iOS com `com.heychomp.ios`, aberto no simulador. **O app instalado (124, `com.sieghart.app`) não foi atualizado.**
- **Depois da primeira instalação com o identificador novo:** conceder de novo microfone, reconhecimento de fala, Acessibilidade, gravação de tela e Calendário; o item de login (se houver) e as preferências do Sistema aparecem como "HeyChomp" novo. O App ID `com.heychomp.mac` ainda não está registrado no portal (K18).
- Durante o lote, o disco chegou a 100%; foram apagadas só as pastas de build descartáveis criadas nesta sessão em /tmp.

## Lote — revisão e correções de performance do app macOS, 17/11/2026

Revisão pedida pelo usuário (compressão de JSON, escrita em lote, gargalo de dependência, UI otimista, esqueletos, telas vazias e cache, animações e haptics, offline). Conclusões: não há envio relevante de JSON e o `URLSession` já descomprime gzip/br; não há dependências de terceiros; o app é local-first (UI otimista por natureza, IA e voz do sistema funcionam offline); não há haptics nem esqueletos. Três correções feitas nesta branch, **sem commit**:

1. **Área de transferência** (`Core/Services/Clipboard/ClipboardHistory.swift`): o histórico (até 200 itens e 40 MB, com imagens em base64 dentro do JSON) era regravado inteiro a cada cópia, fixação ou remoção. Agora o `history.json` é um índice leve (versão 2) e cada imagem fica em `media/<sha256>.png`, gravada uma única vez; imagens sem referência são apagadas depois que o índice é gravado. O formato antigo continua sendo lido e migra na gravação seguinte. Permissões 0700/0600 mantidas.
2. **Monitor de uso de IA** (`Features/AIUsage/ViewModels/AIUsageViewModel.swift`, `Core/Services/AI/AIActivity.swift`): não pode ser desligado (a ilha mostra quando o Claude ou o Codex estão trabalhando). O ciclo de 5 s agora só publica `analytics` quando a leitura muda (`AIAnalytics` e `AIUsagePoint` ficaram `Equatable`), só atualiza `activityUpdatedAt` quando muda o minuto e não reatribui valores nulos. Antes, cada ciclo redesenhava a ilha e as telas que observam esse objeto.
3. **Tela vazia falsa** (`Features/Clipboard/Views/ClipboardHistoryView.swift`): com o histórico ativo e ainda não carregado, mostra "Carregando suas cópias…" em vez de "Ainda sem cópias". Tradução em `pt-BR.lproj`.

Testes novos em `Tests/SwiftTesting/Core/ClipboardStorageTests.swift`: imagem fora do índice, gravada uma vez, fixar não regrava a imagem, remoção apaga o arquivo, e leitura e migração do formato antigo. Build do Mac: BUILD SUCCEEDED. Testes: 26 testes (área de transferência, leitura de uso de IA, tokens e preços), todos passaram, incluindo os novos G12.08 e G12.09 (`xcodebuild -scheme HeyChomp-Checks -testPlan HeyChomp-Complete -only-testing:...`, log em `/tmp/heychomp-perf-xctest.log`). O `Tools/run-swift-tests.py` não rodou: o indexador recusa um teste já existente sem código de contrato, `Tests/SwiftTesting/Presentation/CompanionNativeTests.swift:37` ("Ada faces the notebook…"), que veio do commit `bd218da` do redesign. A correção é colocar um código Gxx.yy no nome desse teste.

Pendências sugeridas: haptics (iPhone em tudo; Mac no editor da ilha e nos timers), esqueletos nas esperas de rede (pesquisa, GitHub, preços), cache do clima, carregamento da tela de arquivos e conexão reaproveitada no GitHub.

## Lote — ícone final "Espiando" e escolha de avatar, 17/11/2026

- **Commit autorizado pelo usuário (17/11/2026):** todo o trabalho mobile (conceitos, protótipo iOS, ícones e AppIcon compartilhado) foi commitado na branch `claude/heychomp-mobile-design-b7c10c` (`b40dbd9`). Push autorizado e feito no mesmo dia, em dois PRs empilhados: #12 (`design/heychomp-redesign-2026-11-11` → `main`, redesign do Mac) e #13 (esta branch → `design/heychomp-redesign-2026-11-11`, iPhone e ícone). O PR #13 deve ser mesclado depois do #12.
- Ideia 2 escolhida. A arte final, em claro, escuro e tingido, sai de `HeyChomp/Tools/app-icon/generate_app_icons.py`. O fundo claro foi trocado para a estrela menta do Chomp aparecer; no escuro há brilho na cor do agente atrás da cabeça.
- **Mac:** o `AppIcon` não existia (o pbxproj já apontava para `AppIcon`). Agora há um `AppIcon.appiconset` em `HeyChomp/Shared/Resources/ProviderAssets.xcassets`, com os tamanhos do macOS e o 1024 do iOS. É o mesmo ícone (Chomp) nas duas plataformas. Sem mudança no pbxproj do Mac.
- **iOS:** ícones alternativos por agente (`AppIcon-<Agente>`) e miniaturas (`IconPreview-*`) em `iOS/HeyChompMobile/Resources/Assets.xcassets`; a lista está em `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`. Nova tela Ajustes → Ícone do app (`AppIconPicker*`, `Services/AppIconService.swift`) que troca o ícone de verdade.
- Ajuste pedido pelo usuário: faltava contraste do personagem com a mesa e com o fundo. A mesa ficou menta nos dois temas, com sombra de contato sob as mãos; no escuro, o personagem ganhou um contorno de luz na cor dele. **No macOS, o ícone é só a versão escura.** Os builds do iOS e do Mac passaram (BUILD SUCCEEDED), e o `AppIcon.icns` do Mac foi conferido com a arte escura.
- Segundo ajuste: mesa verde mais escura (o `</>` da Ada voltou a aparecer e o escuro deixou de ficar claro demais) e nova variante "borda", sem mesa, com o personagem apoiado na borda do ícone. O gerador aceita `mesa|borda`; os catálogos estão com "mesa". Pranchas: `final/icones-mesa.png` e `final/icones-borda.png`. Builds do iOS e do Mac passaram de novo.
- Terceiro ajuste (o usuário escolheu "mesa"): a linha das mãos agora é medida em cada PNG (a Ada tinha as mãos mais altas e parecia flutuar). Claro invertido: fundo verde-claro com a luz e o contorno do personagem iguais aos do escuro, e mesa cinza média. Escuro mantido (aprovado pelo usuário). Builds do iOS e do Mac passaram.
- O Chomp continua sendo o companheiro principal; trocar o ícone é só aparência, para respeitar a regra do README de que a equipe não é um seletor de avatares para substituir o Chomp.
- Verificação: build do iOS com BUILD SUCCEEDED; as alternativas aparecem no Info.plist (`CFBundleAlternateIcons`). No simulador iPhone 17 (iOS 27), escolher a Rita e depois a Elinor mostrou o aviso do sistema, e a tela de início exibiu o ícone novo. Os builds do iOS e do Mac passaram com o novo AppIcon.
- Pendências: versão Icon Composer (`.icon`) para as variantes escura e de vidro do macOS 26; testar 16 e 32 px no Mac.

## Lote — 5 ideias de ícone do app, 17/11/2026

`HeyChomp/Design/Concepts/app-icon-2026-11-17/`: Rosto, Espiando (recomendada), Olhos, Ilha e Balão. A mesma arte vale para iOS e macOS (`icon-*` sem margem; `mac-*` na grade de 824 px). A prancha `prancha-icones.png` mostra cada uma no iOS, no macOS e em tamanhos pequenos, sobre fundo claro e escuro. Tudo sai de `generate.py` e `render.sh`. Nenhum ícone foi aplicado aos apps. Próximo passo: o usuário escolhe uma ideia; depois, gerar as variantes escura e tingida do iOS e trocar os `AppIcon` do Mac e do iOS.

## Lote — protótipo navegável do app iPhone, 17/11/2026

Pedido: todas as telas do app iOS, sem lógica nem conexão, em MVVM, organizado e documentado. Branch `claude/heychomp-mobile-design-b7c10c`, sem commit.

- Projeto **separado** em `HeyChomp/iOS/HeyChompMobile.xcodeproj`, com pasta sincronizada (`objectVersion 77`). O `HeyChomp.xcodeproj` do Mac não foi tocado. Os personagens vêm por referência ao `ProviderAssets.xcassets` do Mac, sem cópia.
- Camadas: `App/` (AppModel, AppRouter, ScreenFactory, LaunchOptions), `DesignSystem/` (tokens e componentes do `CompanionStyle`), `Models/`, `Services/` (protocolo `DataSource` e `MockDataSource`, que concentra todos os dados fictícios) e `Features/` (View + ViewModel `@Observable` por tela).
- Telas: primeiro uso (3 passos), início, conversa, histórico, voz, equipe, Chomp, Rita, Gantt (agenda e diário), Elinor, Ada, Toni (com folha de anexos), ajustes, parear com o Mac e galeria de widgets (início, bloqueio e ao vivo).
- Regras respeitadas: o microfone não é aberto e nenhum áudio é tocado; enviar mensagem não gera resposta pronta, só mostra um aviso; Saúde, Apple Pay e e-mail aparecem como "em breve".
- Verificação: `xcodebuild` para o simulador com **BUILD SUCCEEDED**, Swift 6 com concorrência estrita e sem avisos. As 15 telas rodaram no simulador iPhone 17 (iOS 27.0) nos dois temas, via `-startScreen` e `-appearance`. Pranchas em `HeyChomp/iOS/Docs/telas-claro.png` e `telas-escuro.png`. A navegação por toque não foi testada de forma automatizada; as rotas foram exercitadas pelos argumentos de lançamento.
- Documentação: `HeyChomp/iOS/README.md` (como rodar, telas e organização) e `HeyChomp/iOS/ARCHITECTURE.md` (MVVM, design system, como adicionar uma tela e o caminho para o app real). `Tools/capture-screens.sh` regera as pranchas.
- Limitações: os widgets são views comuns na galeria, sem extensão WidgetKit nem ActivityKit. Datas e valores são texto fixo. No escuro, os personagens escuros têm pouco contraste sobre os cartões.
- Próximo passo: o usuário revisa o protótipo e autoriza o commit; depois, extensão de widgets e pacote compartilhado de modelos e cores com o Mac.

## Lote — design inicial do HeyChomp para iPhone, 17/11/2026

Branch `claude/heychomp-mobile-design-b7c10c`, só design, sem funcionalidade nem integração. Pasta: `HeyChomp/Design/Concepts/mobile-2026-11-17/`, com `concept.html`, `render.sh`, `README.md` e seis PNGs (app, widgets e tela bloqueada, em tema claro e escuro).

- App: boas-vindas (o Chomp em balão pede o nome e há a opção "Já uso no Mac"), equipe com os seis personagens `Peek-*` espiando nos cartões ("em breve" em Saúde da Rita e Apple Pay da Elinor), tela inicial (sugestão do Chomp em pílulas, status da equipe, agenda do Gantt, foco da Rita, mês da Elinor e barra "Pergunte ao Chomp" com microfone) e conversa com repasses aos agentes.
- Widgets: médio "Pergunte ao Chomp", pequeno "Falar", pequeno de foco da Rita, médio da agenda do Gantt, grande da equipe, e pequenos do Gantt e do Toni. Também a Live Activity do foco na Dynamic Island.
- Tela bloqueada: em linha, circulares (Falar, Foco, Gantt e Equipe), retangulares, notificações e a Live Activity do foco.
- O usuário mandou as referências: Grok Bot, OpenBot.run e Hermes Agent. A v2 (`chars-*.png`) põe o personagem como o próprio widget: rosto com brilho na cor do agente, linha de etapas, selo de "digitando", grade da equipe em círculos, sessão de voz na Dynamic Island (marca do Chomp, microfone e encerrar) e Live Activities. A v1 (`widgets-*`, `lock-*`) fica como alternativa. O usuário escolheu misturar as duas: `mix-*.png` é a direção atual. Quem fala ou trabalha aparece de rosto (Chomp pequeno, equipe, Live Activity de resposta, ícone); em agenda, foco, clipe e campo de pergunta, o dono espia (v1); o brilho na cor do agente é o fundo de todos.
- Sem commit. Nenhum arquivo foi adicionado ao `.xcodeproj`.
- Próximo passo: refinar a direção mista (`mix-*`) e decidir se o app iOS será um novo target neste repositório (recomendado) ou outro repositório.

## Regra de continuidade

Atualizar este arquivo ao encerrar uma mudança, antes de interromper o trabalho, antes de trocar de contexto e antes de commit/push autorizado. Não esperar o limite de contexto. Uma execução de teste simulada não comprova uso físico de voz, visão ou qualidade do modelo.

## Pedido ativo

Continuar a produção do produto na branch local `feature/sieghart-product-continuation-2026-10-23`, preservando a revisão local dos READMEs e o snapshot publicado para Claude. Um agente; sem testes de áudio ou nova autorização de commit/push.

Revisão concluída localmente: `README.md` e `HeyChomp/README.md` apresentam Sieg e os cinco especialistas atuais, imagens/prévias do runtime integrado, navegação e limites do produto. GIFs em `HeyChomp/Design/Readme/` são conversões silenciosas de clipes já existentes, com origem registrada. Conferidos os links e as mídias, sem apresentar avatares removidos como atuais nem alegar conclusão do produto. Não houve build, áudio ou testes físicos. Não há nova autorização de commit/push; esta revisão ainda não está publicada.

### Lote concluído — 27/10/2026

K12 confirmado e corrigido no código: o chat desenhava a forma e retornava antes de explicar. `SpatialAssistantCoordinator.swift` agora gera a explicação a partir do pedido completo e do resultado real do desenho, sem ferramentas repetindo o efeito nem reprodução de áudio. Contexto compartilhado com voz; confirmação localizada. `ProductPolishTests.swift` cobre pedidos compostos após clima, idioma, indisponibilidade e respostas atrasadas/canceladas. Em `/tmp/sieg-drawing-2026-10-27/verification.json`, passaram 112 funções / 161 invocações dos grupos voice-integration e local-chat, fontes estáveis e 195/195 fontes instrumentadas. O primeiro filtro pelos IDs G30 foi recusado antes de executar testes; o comando correto usa os nomes de grupos registrados. Nenhum teste físico de voz ocorreu.

Segundo lote concluído no código: a rota digitada `Ada, ...` agora lê a tela quando solicitado, e a chamada explícita ao especialista preserva o pedido de canvas. Falha de captura ou texto vazio não inicia uma explicação fictícia. Leituras/consultas obsoletas não atualizam o contexto. Também corrigida a interrupção pelo evento antigo do atalho, sem perder um novo gesto aceito. O build 107 compilou, foi verificado, instalado e aberto após autorização do usuário; a transferência e o estado preservado estão registrados no fechamento deste lote abaixo.

Resultados intermediários: a execução de 116 funções encontrou três falhas; o teste novo usava uma frase não reconhecida pelo detector de tela e foi corrigido para exercitar o cache. Na repetição (`/tmp/sieg-screen-context-2026-10-27-r3`), clima e novos caminhos passaram; restou uma falha de atalho. A tentativa r2 não chegou a executar: a revisão automática de permissão expirou, e uma repetição autorizada funcionou. O ensaio isolado de atalho reproduziu `busy=false`, zero pedidos ao modelo e `Voice is off`: `pressVoiceShortcut` cancela o turno antes de validar um evento antigo. A nova proteção contra respostas obsoletas revelou um problema que o teste anterior mascarava ao contar apenas chamadas ao modelo. Corrigir a ordem em `ActivationController.swift` e fortalecer `VoiceExperienceTests.swift` para exigir a resposta completa e a interrupção por um novo evento válido.

## Estado técnico confirmado

- Fonte ativa: esta pasta, `sieghart-spatial-assistant`. A pasta irmã `../Sieghart` é a original e deve ser preservada.
- Branch de origem: `feature/sieghart-spatial-assistant`; último commit antes do snapshot: `e229194`.
- Cópia canônica instalada e processo conferidos em 03/11: `/Applications/Sieghart.app`, build **114**, bundle `com.sieghart.app`, universal arm64/x86_64, SHA-256 `248c278a60ec0ec438467b386933f8515f48987e3698d51b33b263cf62ac2323`. Mesma assinatura pessoal Apple Development JZ8TU3BZ38, lançamento pelo LaunchServices. Estado observado em 03/11: Keep Awake desativado, fingerprint preservado, nenhuma sessão nova e nenhum guard residual. Relatório atual: `HeyChomp/Design/Workflow/sieg-screen-recovery-2026-11-03.md`.
- Último plano rápido completo (27/10): **380 funções / 1156 invocações aprovadas**, fontes estáveis, 195/195 arquivos de produção instrumentados. Evidências em `HeyChomp/Design/Workflow/evidence/sieg-screen-and-drawing-2026-10-27/`. Os oito testes Python do guard são a evidência histórica de 23/10; o guard não foi alterado neste lote.
- Sem microfone real, reprodução de áudio, AirPods ou atalho físico nesta etapa.
- Keep Awake estava realmente ativo após a atualização, com proteção nativa de tela e mesmo prazo de término: **23/10/2026, 17:23:45 em Recife**. Isso é evidência histórica, não afirmação de que permanece ativo ao ler este documento. Nenhuma sessão foi iniciada/reiniciada para teste.
- Home do build 106 observada; Tab moveu foco para Conversas e o contorno de foco foi conferido visualmente. A revisão adicional de rolagem foi interrompida por limite de uso da revisão automática da ferramenta de interface. Não contornar esse bloqueio.

## Alterações funcionais desta continuação

1. Duração de Keep Awake aceita “com 2hrs” e opções explícitas de manter a tela ligada. Persistência fica no controlador. Uma chamada de ferramenta impressa pelo modelo não conta como execução.
2. Atualizações preservam uma proteção temporária até a nova proteção nativa ser confirmada, respeitando o prazo original da sessão.
3. O contexto meteorológico não pode tratar qualquer frase curta como cidade. “E Lisboa?” continua sendo uma continuação; um pedido novo mantém a própria intenção.
4. Desenhar + explicar preserva o pedido completo e o resultado real do canvas; a explicação não é reinterpretada como clima. O motor Apple não recebe ferramentas para repetir esse desenho.
5. OCR de interface prioriza o modo rápido local; o modo preciso permanece como alternativa quando não há leitura. Imagem de teste reconhecida em 0,185 s. O modo preciso demorou cerca de 49 s neste Mac.
6. Removida a resposta pronta de pi e relatos fabricados do fallback. Sem modelo, geração retorna indisponibilidade; ferramentas nativas continuam podendo produzir resultados reais.

Detalhes: `HeyChomp/Design/Workflow/sieg-intent-and-awake-recovery-2026-10-23.md`. Evidências portáteis: `HeyChomp/Design/Workflow/evidence/sieg-intent-recovery-2026-10-23/`.

## Entrega de preservação concluída

- Inventário concluído: documentação existente indexada; 59 arquivos de dossiês/evidências preservados da pasta original, com manifesto de origem/hash.
- Criados `HANDOFF.md`, `KNOWN_ISSUES.md`, `RESEARCH_INDEX.md` e `CLAUDE.md`; README e AGENTS indicam a ordem de leitura e o checkpoint obrigatório.
- Branch publicada: `feature/sieghart-claude-handoff-2026-10-23`. Em 24/10 o Git voltou a responder, com 6,9 GiB disponíveis no início da retomada. Os 1275 arquivos do snapshot foram lidos; 675 arquivos textuais/gzip passaram pela busca de padrões de credenciais sem ocorrências. Links dos documentos de entrada conferidos; os 59 hashes de pesquisa foram conferidos também no conteúdo preparado pelo Git, após normalização de quebras de linha.
- Commit de código/pesquisa: `cf9a118e97fe63d52340f9c9c76266da69e725dc`, com 363 arquivos alterados/adicionados. Push realizado e SHA confirmado por `git ls-remote` em 24/10. Este checkpoint documental complementa esse commit.
- [Abrir a branch no GitHub](https://github.com/AntonioPaess/Sieghart/tree/feature/sieghart-claude-handoff-2026-10-23). Para retomar no Claude, começar por `CLAUDE.md` e `HANDOFF.md`.
- A continuação local deve partir deste snapshot em `feature/sieghart-product-continuation-2026-10-23`. Não iniciar duas IAs no mesmo checkout. Nenhuma nova funcionalidade foi iniciada no lote de publicação.

## Próximo trabalho do produto

1. Validar com o usuário: clima → pedido composto de desenho/explicação; cidades e seguimento; tela real com permissão; Keep Awake com tela ligada.
2. Ensaiar diagramas gerados pelo modelo com código real de uma classe visível, sem confundir fixtures aprovadas com aceitação de qualidade.
3. Conferir rolagem e estados extensos/erros nas 16 abas, concluir traduções dinâmicas e revisão visual/acessível.
4. Medir voz física, interrupção, AirPods, segurar/soltar e troca de monitor somente quando o usuário autorizar.

## Cuidados indispensáveis

- Um agente por vez. Astra proibido; máximo autorizado para agentes: GPT-6.1 Sol. Não criar worktrees, não perder alterações de outros chats.
- Sempre abrir o app pelo LaunchServices (`Tools/launch-current-app.sh`), nunca executar `Contents/MacOS/Sieghart` diretamente: há histórico de crash por atribuição TCC ao app pai.
- Antes de encerrar o app para atualizar: `python3 Tools/hold-awake-during-update.py prepare`; depois instalar e abrir com `--resume-keep-awake-session`. Conferir resultado, não apenas o contador.
- Alguns arquivos locais estavam como placeholders do iCloud. Ler por tamanho e comparar antes de editar; não sobrescrever um arquivo que parece vazio por falha de hidratação. `/tmp/sieghart-spatial-dd/SourceWorkspace` foi usado como cópia materializada para build, não como fonte permanente do projeto.
- Não declarar “produto completo”, paridade 1:1 ou design final enquanto os critérios reais estiverem pendentes.

## Histórico do bloqueio da publicação — 23/10/2026

Na tentativa de 23/10, a branch local `feature/sieghart-claude-handoff-2026-10-23` havia sido criada, mas ainda não havia commit novo nem push confirmado. O disco atingiu 100% e houve `ENOSPC`. Foram removidos somente caches de compilação deste chat; a disponibilidade continuou baixa enquanto outros projetos trabalhavam. O iCloud passou a retornar timeout para o arquivo `.git` e a metainformação do worktree; Git deixou temporariamente de reconhecer o repositório. Os metadados não foram reconstruídos nem sobrescritos, e trabalho de outros projetos não foi apagado.

A pendência daquela tentativa era recuperar espaço/acesso ao Git e então publicar; isso foi concluído na retomada abaixo. As fontes/relatórios não foram descartados. Na ocasião, a cópia materializada de build estava em `/tmp/sieghart-spatial-dd/SourceWorkspace`, e o app instalado era o build 106. Um backup essencial dos seis documentos de entrada foi salvo e verificado em `/tmp/Sieghart-Handoff-ESSENCIAL-2026-10-23.zip`; é uma salvaguarda de contexto, não uma distribuição completa do app ou substituto do push. A tentativa de arquivo maior encontrou as mesmas limitações do iCloud e não conta como backup completo.

Essa falha motivou priorizar a preservação, sem iniciar novas funcionalidades ou agentes. Não depender dos arquivos temporários para continuar: o snapshot do GitHub é a entrega portátil.

## Retomada de 24/10/2026

O bloqueio de acesso ao Git não se repetiu na conferência atual. O lote concluiu o snapshot autorizado: commit, push e verificação do SHA remoto. Nenhum teste de áudio, nova funcionalidade, agente ou worktree foi iniciado. A varredura de padrões de credenciais é uma precaução de publicação, não uma auditoria de segurança completa. O produto permanece com os limites de `KNOWN_ISSUES.md`. Antes da próxima mudança de produto, registrar aqui o objetivo, os arquivos e o aceite correspondente.

## Revisão dos READMEs — 24/10/2026

- Relato confirmado: README principal e README do projeto ainda exibiam os avatares removidos, vídeos/GIFs antigos e estado de sprints de 8/10 como apresentação atual. Agora usam a equipe integrada: Sieg, Rita, Ada, Gantt, Elinor e Toni. Sieg é fixo; os demais são especialistas.
- Atualizados `README.md` e `HeyChomp/README.md`: apresentação do produto, Home recente, clima, limites, disponibilidade do AFM, comandos de desenvolvimento e links para os documentos de continuidade. Os relatórios históricos e as mídias originais foram preservados; a versão anterior dos READMEs continua no histórico Git.
- Criados `HeyChomp/Design/Readme/sieg-greeting.gif` (6 s/108 quadros) e `sieg-weather.gif` (7 s/70 quadros), derivados de clipes do runtime já existentes. Não são novas gravações do app. Origem, SHA-256 e parâmetros ficam no `README.md` e `media-manifest.json` dessa pasta. Valores climáticos das prévias são ilustrativos.
- Validação: 57 referências locais dos três READMEs sem destino ausente; hashes das fontes/derivados conferidos; GIFs decodificados e quadros inicial/intermediário/final inspecionados. Referências inline antigas removidas do README principal. Nenhuma fonte Swift alterada, teste de app, reprodução de áudio ou agente adicional.
- Estado: revisão local na branch de continuação, sem commit/push. O snapshot remoto do Claude segue no commit `27bc010d5107d47b6584dfeb47ebf1ebc48a128f`. Próxima ação documental: publicar somente com pedido correspondente; próximas ações do produto seguem a lista acima e `KNOWN_ISSUES.md`.

## Fechamento do código e build — 27/10/2026

- Corrigidos K12, contexto de tela da Ada digitada, prioridade de diagrama/canvas quando a especialista é chamada pelo nome e cancelamento indevido por evento antigo do atalho. Relatório: `HeyChomp/Design/Workflow/sieg-screen-and-drawing-2026-10-27.md`.
- Plano rápido completo passou 380/1156 funções/invocações. A primeira tentativa integral parou na compilação do teste novo por acessar estado privado; o contrato foi ajustado para observar comportamento público. A execução final passou sem reduzir o aceite dos testes.
- Build universal 107 aprovado pelo Xcode e por `Tests/verify-built-app.sh` (assinatura e descrições de privacidade). Bundle pronto em `/tmp/sieg-product-2026-10-27-dd/Build/Products/Debug/Sieghart.app`; log em `/tmp/sieg-build-product-107.log`. Fontes e hashes/evidências portáteis estão no repositório; o bundle em `/tmp` não é uma distribuição permanente.
- **Bloqueio inicial da instalação (resolvido):** o guard encontrou uma sessão Keep Awake salva até **27/10, 12:20:45 em Recife**, mas a cópia aberta vinha de Xcode DerivedData para `sieghart-validation-worktree`, não de `/Applications`. Ela era build 1 e tinha binário diferente do 106/107. A primeira preparação foi recusada; a cópia foi preservada até o usuário autorizar a troca.
- O usuário autorizou a troca e pediu deixar o app atualizado aberto. Validaram-se identidade, assinatura, bundle e proteção real de tela da cópia de origem; o guard existente recebeu temporariamente o executável verificado apenas para preparar esse handoff, mantendo todas as verificações de identidade/proteção/prazo. Nenhuma fonte do guard foi modificada. O bridge foi confirmado antes de qualquer encerramento. A preferência `awake.active` mudou para false antes de o quit ser enviado; a primeira tentativa parou sem encerrar. Na reconferência, mantiveram-se o estado desativado e o pedido/prazo originais; o bridge foi liberado sem criar outra sessão. A cópia do Xcode foi encerrada normalmente, o 107 foi instalado e aberto por LaunchServices, e assinatura/hash/processo/estado foram conferidos. Evidência final: `evidence/sieg-screen-and-drawing-2026-10-27/deployment-state.json` no diretório Workflow.
- Nenhum microfone, atalho físico, AirPods ou reprodução de áudio foi testado; nenhuma fonte de outra worktree foi modificada. Sem commit/push. Próximo passo: validar no app/modelo real os três pedidos listados no relatório; leitura real, diagramas e hardware continuam pendentes. Keep Awake está desativado no estado final observado; não presumir proteção só porque o app está aberto.

## Lote concluído — 28/10/2026

Objetivo: preservar pedidos compostos que começam por explicação e terminam com um comando explícito de desenho; reconhecer referências naturais à classe/código/texto visível; não usar o próprio chat sob o cursor como evidência da tela externa. O app 107 foi aberto a pedido do usuário para ele ativar o Keep Awake. Não encerrar/reiniciar a sessão sem a proteção do guard e conferir o estado real antes de qualquer troca.

Arquivos previstos: `GeneratedCanvas.swift`, `ScreenSemanticInspector.swift`, testes de interpretação/contratos em `GeneratedCanvasTests.swift` e `ProductPolishTests.swift`, além destes documentos. Aceite: PT/EN, ordem explicação → desenho e desenho → explicação, chamada nominal da Ada, fonte observada preservada até o gerador, perguntas sobre como desenhar e negações sem criar canvas; texto do próprio app não substitui a fonte externa. Fixtures identificadas como contratos, sem alegar aceite do modelo/tela real. Sem testes físicos de áudio, agentes, worktrees, commit ou push.

Estado inicial: fonte contém um bloqueio geral para frases iniciadas com “explique como”/“how”; a consulta AX sob o cursor não filtra o PID do próprio app, embora a consulta ao elemento focado já o faça. Nenhuma mudança Swift aplicada ainda neste lote. Próximo passo: regressões dos pedidos compostos, ajuste das duas decisões de roteamento e verificação dirigida.

Resultado intermediário (28/10): seleção dirigida de 224 funções/679 invocações terminou com 223/678 aprovadas e uma falha por timeout em `cancelledCanvasGeneration`. A nova referência inglesa “code on my screen” confundia destino de saída com fonte a ler. Ajustado o padrão para exigir referência à fonte (“of/from the code…”), sem tratar “write the code … on my screen” como leitura; adicionados negativos de criação PT/EN e limitado o laço de espera desse teste a 3 s. Evidência da falha preservada em `/tmp/sieg-natural-screen-2026-10-28`; repetir o conjunto antes de declarar correção. Fontes ficaram estáveis durante a execução.

Verificação dirigida concluída: `/tmp/sieg-natural-screen-2026-10-28-r2/verification.json` passou **224 funções / 684 invocações**, nenhuma fonte alterada durante a execução, nenhum seletor ausente/inesperado e 195/195 arquivos instrumentados. Os testes verificam referência natural PT/EN, imperativos secundários, negação/pesquisa, filtro AX do próprio processo e encaminhamento do contexto real injetado até o gerador. São contratos com fixtures, sem teste físico ou aceite do modelo real. Build 108 universal em compilação; 107 permanece aberto. A interface do Keep Awake exibiu Mac e tela acordados, com prazo restante de aproximadamente 1h50, sem tocar no controle. Antes de eventual troca: conferir asserções nativas, armar guard e preservar o mesmo prazo.

Fechamento de 28/10: build 108 instalado e aberto; assinatura/hash/arquiteturas conferidos, 285 fontes do manifesto iguais às testadas. O guard preservou a sessão de Keep Awake ativada pelo usuário: asserção real de tela antes/depois e mesmo fingerprint/prazo, **28/10 às 11:43:43 em Recife**, sem novo timer. Estado ativo é uma observação datada. Evidência portátil e relatório em `HeyChomp/Design/Workflow/sieg-natural-screen-2026-10-28.md` e pasta de evidências correspondente. O estado “em compilação” acima é intermediário, superado por este fechamento.

A conferência de modelo real sobre classe externa não ocorreu: a ferramenta de interface falhou ao abrir TextEdit (ScreenCaptureKit -3811, duas tentativas). Não confundir com erro do inspector do app, não inventar um diagrama validado e não contornar com permissões automáticas. A Home foi observada; Keep Awake em português ainda apresentou descrição acessível em inglês no alternador. Próximo passo: classe real visível → leitura e explicação/diagrama no chat; depois revisão visual/acessível dos estados extensos e traduções. Não houve áudio físico, novo agente/worktree, commit ou push.

## Retomada — 28/10/2026, leitura real e acabamento

Objetivo: ensaiar a classe real `NativePointerDwellScheduler` do código do app como texto visível em navegador local, pois TextEdit falhou na ferramenta de interface. Não substituir o inspector ou o modelo por fixtures neste ensaio. Preparar somente uma página de validação local com trecho e hash de origem; usar o chat digitado, sem áudio. Conferir permissão/captura e conteúdo de explicação/diagrama, registrando bloqueios concretos. Depois tratar traduções/acessibilidade e estados de apresentação observados nas abas; registrar arquivos e aceite antes das mudanças de produção. Preservar Keep Awake e demais alterações, um agente, sem commit/push.

Resultado do ensaio real no build 108: a fonte foi exibida no navegador local; o pedido digitado “Leia minha tela e transcreva o texto da classe visível.” alcançou a leitura e retornou a falha real de permissão. O app mostrou “Abrir permissão de tela”, “Localizar este app”, “Tentar novamente” e `/Applications/Sieghart.app`. Nenhuma temperatura/texto foi inventada. O roteamento abriu Ada por tratar de classe/código; conversa anterior do Sieg foi preservada. Permissão solicitada ao usuário por pergunta assíncrona; não tocar automaticamente nas permissões do macOS. Leitura/modelo/diagrama ainda não aceitos.

Lote de acabamento autorizado em andamento: corrigir acessibilidade dos `UtilityToggle` (rótulo usa String dinâmica não localizada), campo AppKit do chat (texto branco fixo e rótulo inglês fixo), ajuda dinâmica do modelo e rótulos/estado selecionado dos cartões de aparência. Arquivos: `UtilityControls.swift`, `AgentChatComposer.swift`, `AgentRoomView.swift`, `WorkspaceView.swift`, `pt-BR.lproj/Localizable.strings`, teste nativo existente `AgentRoomTests.swift` apenas para contraste/atualização real do campo, se necessário. Aceite: cor legível nos dois temas; rótulo do campo acompanha o placeholder/personagem/idioma; rótulos dos controles correspondem ao texto visível; estados de seleção têm semântica nativa. Verificar compilação e um ensaio nativo dirigido, sem áudio. Personagens/animações aprovados não serão redesenhados neste lote.

Acabamento: correções aplicadas nos cinco arquivos de produção previstos (incluindo duas traduções de ajuda já usadas pelo modo do modelo). Teste nativo `AgentComposerTests.presentationRefresh` verifica troca de placeholder/rótulo sem perder rascunho nem enviar mensagem, e resolve a cor AppKit em Aqua/Dark Aqua para medir contraste. Seleção `agent-room` do plano Complete passou **42 funções / 44 invocações**, sem fontes alteradas, seletores ausentes/inesperados, 195/195 fontes instrumentadas. É uma seleção dirigida, não execução integral do Complete. Fonte/resultado portáteis em `evidence/sieg-native-polish-2026-10-28` no Workflow. Build 109 universal em compilação. Nenhuma alteração de preferência do usuário ou permissão do sistema foi feita neste lote.

Fechamento deste lote de acabamento (28/10): build 109 compilado, universal e verificado; SHA `f2424f55774c5b0cd7662496ab76602f656e79673648b7395ef6a41c078b6c00`, **não instalado**. O 108 permanece aberto. A ferramenta de interface informou Mac bloqueado; foi solicitado desbloqueio manual. Observação às 16:42: Keep Awake salvo ativo até 18:02:44, tela ligada, sem condições, porém sem asserção nativa pertencente ao Sieghart. Causa não estabelecida. O controlador libera em willSleep/retoma em didWake; o estado interno do processo não foi lido. Não presumir motivo ou contornar o guard. Não encerrei o app, armei bridge, reiniciei timer nem alterei permissões. Relatório e evidências: `HeyChomp/Design/Workflow/sieg-native-polish-2026-10-28.md`.

Próximo passo imediato: usuário desbloquear → conferir retomada/status/proteção de Keep Awake → preparar a troca preservando o pedido → instalar 109 → conferir rótulos e contraste no app. Leitura/diagrama real aguardam também a permissão de tela. Acabamento restante inclui nome legado “Sig” na Aparência, ajuda/mensagens dinâmicas e revisão de foco/estados extensos. Não alterar IDs persistidos para mudar nome visível. Sem áudio, agentes, commit ou push.

## Prioridade autorizada — Keep Awake → visão → design (28/10, noite)

Pedido do usuário: resolver Keep Awake e leitura da tela primeiro, depois finalizar design; continuar sem áudio. Estado conferido às 21:51: sessão anterior encerrada, `awake.active=false`, mesmo prazo antigo; interface mostra “Keep Awake concluído”. Não reiniciar aquele timer. O Mac voltou a estar acessível.

Lote de robustez previsto: validar no macOS a propriedade e o nível da asserção antes de anunciar proteção; recuperar asserção perdida sem alterar prazo; retomar uma suspensão também após tela despertar/sessão tornar-se ativa; apresentar no recibo do chat o estado real/erro em vez de atribuir todo caso sem proteção a condições configuradas. Arquivos: `MacAwakeBackend.swift`, `KeepAwakeViewModel.swift`, `KeepAwakeInlineCard.swift`, contratos em `KeepAwakeTests.swift` e conformidades de backends de teste/preview. Aceite: perda e falha de verificação não exibem sucesso, recuperação mantém deadline e preferências, pausa/término não readquirem, notificações adicionais retomam apenas sessão ainda válida e shutdown remove observadores; prova nativa curta usa asserção própria do teste e não modifica a sessão do usuário. Não alegar causa do bloqueio anterior sem logs correspondentes.

Evidência histórica obtida: `pmset` registra a asserção do PID canônico às 16:02:44, liberação às 16:17:10 seguida de “Clamshell Sleep” às 16:17:15, retomadas às 16:42:17 e 17:08:28, e novo fechamento de tampa. Isso explica a observação sem proteção enquanto o Mac estava em repouso por tampa, sem provar uma falha de repouso ocioso. A sessão já terminou naturalmente; não há sessão ativa a transferir agora.

Primeira seleção dirigida do novo lote: 175 funções, 174 aprovadas; falhou apenas a função nativa em dois casos (sistema/tela), 237 invocações aprovadas e 2 falhas. O SDK importa `IOPMAssertionCopyProperties` como `Unmanaged`, e o cast inicial não consumia o objeto retido; o probe nativo curto confirmou chaves/nível/tipo e a necessidade de `takeRetainedValue()`. Corrigido antes de qualquer instalação. A prova nativa não alterou preferências nem a sessão do app. Repetição do conjunto em andamento, com evidência da falha preservada.

Lote Keep Awake aprovado na repetição: seleção dirigida Complete de 175 funções / 239 invocações, incluindo criação/leitura/desativação/liberação de asserção nativa própria do teste para sistema e tela, sem alterar sessão do usuário. Fontes estáveis, 195/195 instrumentadas. O ajuste permanece sem instalar.

Lote visão em andamento: corrigir respostas de leitura digitada obsoletas. A rota genérica checava cancelamento da Task, mas não o ID do turno antes/depois da explicação, ao contrário da rota nominal de especialista; uma resposta atrasada podia sobrescrever status de um pedido novo. Arquivos: `SpatialAssistantCoordinator.swift` e `ProductPolishTests.swift`. Aceite: troca de pedido durante captura ou geração não devolve texto velho, não altera status/canvas novo e não inicia geração a partir de leitura já substituída. Sem áudio.

Investigação de identidade da permissão: a cópia instalada usa assinatura ad hoc com designated requirement baseado em cdhash; esses hashes mudam a cada build. A consulta local inicial não encontrou identidade de assinatura válida (a confirmar fora das restrições do processo antes de concluir). Não criar certificado, mudar confiança ou relaxar requisitos de assinatura para contornar TCC. A ferramenta de interface voltou a falhar no app Ajustes com ScreenCaptureKit -3811; não concedeu permissão.

Assinatura: a consulta sem restrição confirmou identidades válidas já existentes; a consulta inicial sem acesso completo ao chaveiro tinha retornado lista vazia e não era evidência de ausência. O certificado de desenvolvimento identificado pertence ao titular do projeto (organização do certificado Antônio Paes de Andrade), OU/time `9QV8HG6WSY`, SHA-1 público `65132E881D44D747E109EADC6F24B40CE1C6EE38`, válido até maio/2027. Não será criado certificado nem alterada confiança. O próximo build usará essa identidade existente, sem editar a configuração de conta da pasta original. Verificar designated requirement e proteger o instalador contra retorno silencioso à assinatura ad hoc/time diferente. A migração da identidade ainda exige o consentimento normal de gravação de tela do macOS; não migrar/resetar TCC por banco de dados.

Acabamento final deste build: unificar nome visível do coordenador como “Sieg” mantendo rawValue/id `sig` e todos os recursos/coreografias. Arquivo `CompanionAvatars.swift`, com contrato existente de identidades/persistência. Corrigir apenas apresentação, sem mudar IDs ou avatares aprovados.

Atualização de escopo do usuário: “Continue no design por enquanto” e “Continue no código por enquanto” nas perguntas pendentes. Adiar captura/diagrama real e novas solicitações de permissão/desbloqueio; seguir trabalho independente sem áudio. Não repetir a solicitação de consentimento agora.

Conjunto final dirigido passou **193 funções / 594 invocações** nos grupos utilities, voice-integration, local-chat, agent-room e companions do Complete, com fonte estável e 195/195 instrumentadas. Inclui asserção nativa própria do teste, retomadas/cancelamento, editor nativo e coreografias/identidades. Build 110 universal em compilação com a identidade de desenvolvimento existente do titular (time 9QV8HG6WSY), sem criar chave/certificado. O instalador ganhou checagem de time/designated requirement para impedir retorno acidental a assinatura ad hoc depois da migração. Guard de Keep Awake inalterado.

Primeira compilação assinada 110 foi recusada pelo Xcode: o certificado do time 9QV8HG6WSY foi considerado inválido, apesar de aparecer na listagem do chaveiro. Não contornar a recusa com confiança/validação relaxada. A identidade pessoal existente do titular (organização do certificado Antônio Jose Paes de Andrade Júnior), time JZ8TU3BZ38, foi conferida; segunda tentativa usa essa identidade. O certificado novo da organização CESAR não foi escolhido. Nenhuma credencial criada/renovada.

Revisão de design independente: preparar catálogo silencioso reproduzível das 16 abas em dois temas, com os componentes de produção, defaults isolados e serviços de exemplo que rejeitam acesso a hardware. Arquivos novos `Tests/WorkspaceCatalog.swift` e `Tools/render-workspace-catalog.sh`. Não chamar controles de voz, modelos, captura, notificações, calendário real, contas ou atalhos. Imagens serão evidência de composição, não teste de integração ou aceite real de todos os estados. Revisar contato geral e painéis longos, documentando qualquer recorte/limite de renderização.

## Fechamento e pedido visual — 29/10/2026

Build 110 foi instalado e aberto em `/Applications/Sieghart.app` na noite de 28/10, com assinatura de desenvolvimento pessoal do time JZ8TU3BZ38. Instalação verificou assinatura e guard confirmou retomada nativa antes de liberar a proteção temporária. Pedido da sessão preservado até 28/10 às 23:55:47; não afirmar que está ativo no dia 29. Cópia 108 anterior preservada em `/private/tmp/sieghart-previous-app.hDJT8A/Sieghart.app`. O 109 intermediário foi superado pelo 110.

O catálogo silencioso exportou 32 imagens, 16 abas em claro/escuro, em `/tmp/sieg-workspace-catalog-2026-10-28`; exportação terminou com sucesso. São views de produção com dados isolados, não capturas de uso real. Nenhum áudio/captura/modelo/conta real foi iniciado. Antes de terminar este lote, preservar imagens/resultados e atualizar documentação de entrada com o 110, evitando depender dos temporários.

Pedido ativo adicional: usuário quer imagens do design antigo e novo lado a lado com marcações. Preparar uma prancha fiel com as prévias antigas preservadas e o catálogo atual, mantendo os originais e registrando origem/hash. Diferenciar evolução geral do produto das pequenas correções do último build; não redesenhar a interface para exagerar mudanças. Nenhum commit/push autorizado.

## Lote visual — comparação solicitada, 29/10/2026

Escopo: compor pranchas Home e Aparência lado a lado, sem redesenhar as telas, com prévias históricas preservadas em `Design/Concepts` (registradas no commit 524c669, 07/10) e renders atuais das views de produção do build 110 (28/10, dados isolados). Salvar catálogo completo, manifesto/hashes e resultados dirigidos no repositório; fechar os documentos de entrada para o build instalado. Arquivos: `Design/Workflow/evidence/sieg-design-comparison-2026-10-29/`, relatório datado e documentos de continuidade. Aceite: imagens inteiras e legíveis, marcadores conferidos, datas/origens explícitas, distinguir evolução geral dos ajustes do 110. Não alterar código do produto, usar áudio, conceder permissão, criar sessão Keep Awake, agente/worktree ou publicar.

Fechamento do lote visual: entregáveis `comparacao-home.png` (2560×1700) e `comparacao-aparencia.png` (2560×2260) inspecionados, telas inteiras, origens/hashes preservados. Catálogo completo (32 renders) copiado para evidência permanente. Manifesto atual confere 285/285 arquivos da última seleção, sem diferenças; resultado 193/594 e metadados do build 110 preservados. README principal/projeto, HANDOFF e KNOWN_ISSUES atualizados, histórico do 109 explicitamente superado. Comparação é evolução 07→28/10; estrutura principal já existia em 22/10. Sem testes adicionais do produto ou áudio. Próximo passo: estados preenchidos/erros e painéis longos; leitura real somente quando o usuário retomar a permissão.

Novo pedido do usuário em 29/10: criar chat separado para iniciar o satélite Sieg em ESP32, inspirado no Muse, com ML e MQTT. Preparar o contexto a partir da pesquisa de 13/10 e manter firmware/planejamento separado das fontes do app. A criação desse chat é explicitamente autorizada; não iniciar subagentes paralelos. Este lote de imagens/documentação fica concluído antes de disparar o novo chat.

Criação do chat ESP32: duas chamadas a `create_thread` expiraram na revisão automática de permissões antes de obter threadId. A primeira falha autorizava uma repetição; a repetição curta também expirou. Listagem após a primeira não mostrou tarefa ESP32/MQTT; não afirmar criação sem ID confirmado, não disparar terceira chamada. Contexto portátil salvo em `HeyChomp/Design/Workflow/sieg-esp32-project-brief-2026-10-29.md`, com pesquisa, escopo MQTT/ML, workspace separado e restrições. Nenhum firmware, toolchain, dispositivo, broker ou código do app foi alterado por esse pedido. Próximo passo desse pedido: retomar criação quando a ferramenta de permissão responder, ou usuário abrir um chat que leia o briefing.

## Handoff do dispositivo — atualização de 29/10/2026

Usuário enviou IMG_6657.HEIC/IMG_6658.HEIC e confirmou “ESP-32S V1.1 101010” e LCD “2004A”. Conversão nativa inicial gerou JPEG inválido; conversão pelo heif-convert disponível teve sucesso e as duas fotos foram inspecionadas. Fotos PNG e manifesto preservados no novo diretório SiegESP32/docs/hardware, sem editar conteúdo. Briefing atualizado com LCD 20×4, componentes observados, limites de identificação e escopo acadêmico ML+Embarcados; START_HERE aponta para o contexto completo. Nenhum firmware, teste físico, áudio, sessão de energia, fonte do app ou Git publicado. Último pedido: delegar integralmente o dispositivo a outro chat e informar aqui os gaps restantes do HeyClicky. Objetivo deste lote: criar a conversa com esse contexto, conferir confirmação e encerrar com status fiel; não iniciar implementação paralela.

Fechamento do novo pedido de handoff: a criação de outro chat foi tentada e repetida uma vez nesta retomada; as duas revisões automáticas de permissão expiraram e não retornaram threadId. Não houve rejeição por risco, e não presumir criação. Verificar listagem antes de qualquer tentativa futura para evitar duplicata. O workspace SiegESP32 contém somente START_HERE, fotos convertidas e manifesto, sem firmware iniciado. Hardware informado e escopo acadêmico constam no briefing do app. Inventário atualizado do que falta no Mac salvo em `HeyChomp/Design/Workflow/sieg-finalization-plan-2026-10-29.md`, baseado em KNOWN_ISSUES e evidências até o 110. Nenhum teste físico/áudio/modelo ou alteração Swift neste lote. Não afirmar paridade HeyClicky nem design concluídos. Responsabilidade ESP32 está preparada para transferência, ainda não assumida por um chat confirmado.

## Chat ESP32 criado — 29/10/2026

Após novo pedido explícito do usuário, a ferramenta confirmou criação do chat Sieg ESP32 — ML e Embarcados: threadId 01a187f4-9692-7332-b2f1-1d0a87e44a66, host local, projeto MyDude. O prompt encaminha START_HERE, briefing, fotos e hardware confirmado, com escopo restrito a SiegESP32, ML/MQTT/LCD 20×4 e as restrições de agentes, áudio, worktrees e publicação. Este resultado supera os timeouts anteriores: agora há ID confirmado. Nenhum trabalho de firmware será executado pelo chat original neste lote.

## Lote ativo — edição natural e classes observadas, 29/10/2026

Retomada autorizada do app macOS após criação do chat ESP32, que fica restrito a SiegESP32. Sem testes físicos de áudio, nova permissão ou trabalho no firmware. Confirmadas duas limitações no código: CanvasRevision exige nomes entre aspas e a geração de classe observada exige no mínimo dois membros, impedindo um diagrama legítimo com classe + único membro. Objetivo: comandos de edição naturais PT/EN, usando os títulos do canvas para resolver o alvo sem alterar blocos não pedidos; preservar original em caso de ambiguidade/erro. Aceitar um membro efetivamente observado sem fabricar outro. Arquivos previstos: CanvasRevision.swift, SpatialAssistantCoordinator.swift (duas entradas), GeneratedCanvas.swift, AppleSpatialContentService.swift e testes de canvas/integração. Aceite: nomes arbitrários e com delimitadores, PT/EN, negativos/pedidos novos não viram edição, alvo duplicado/ausente não altera original; geometria/conexões preservadas ao renomear/destacar; classe com único membro gera dois nós. Validar contrato e compilar, sem alegar aceite da tela/modelo real.

Verificação intermediária do lote de edição: primeira chamada ao runner parou antes de enumerar/executar os testes porque o processo de macros do Swift foi bloqueado no ambiente restrito (`GenerableMacro`, resposta malformada). Não é teste comportamental reprovado. Logs preservados em `/tmp/sieg-canvas-revision-2026-10-29`. Execução r2 autorizada fora dessa restrição, mesmos grupos interactions/voice-integration e fontes estáveis; aguardando resultados em `/tmp/sieg-canvas-revision-2026-10-29-r2`.

Resultado dirigido do lote: `/tmp/sieg-canvas-revision-2026-10-29-r2/verification.json` passou 212 funções / 673 invocações, sem alteração de fontes, seletores ausentes/inesperados ou falha; 195/195 fontes de produção instrumentadas. Inclui regressões de edição natural PT/EN, nomes com separadores, ambiguidade/alvos inválidos, preservação de ID/grafo e erro em inglês nas duas entradas (transcrição injetada, áudio físico desativado), além de classe com único membro. Esses contratos não validam qualidade factual de modelo real ou leitura física. Próximo passo deste lote: compilar universal 111 com a mesma identidade pessoal já instalada, verificar bundle e atualizar somente pelo guard, preservando qualquer sessão de energia existente.

Revisão posterior à instalação do 111 encontrou um conflito de escopo na nova gramática: “Mova Safari para a esquerda”/“Rename the variable…” sem alvo no desenho poderia ser interceptado. Correção local em CanvasRevision: edição natural requer título realmente presente ou referência explícita a bloco/etapa/legenda. Regressões incluem comandos de janela, variável, idioma e tema com/sem canvas. A versão 111 foi instalada antes dessa revisão; não apresentar seu lote como fechamento final. Revalidar e substituir pelo 112 antes de encerrar. Sem executar esses comandos em apps reais ou testar áudio.

Fechamento do lote de edição — 29/10: R3 passou 213/687; revisão final acrescentou desenho aberto obrigatório para comandos naturais e evitou que “nome/texto” genéricos roubem pedidos de arquivo/seleção. R4 passou **214 funções / 694 invocações**, fontes estáveis e 195/195 instrumentadas. Evidências finais e intermediárias preservadas em `HeyChomp/Design/Workflow/evidence/sieg-canvas-revision-2026-10-29`. Build **112** universal instalado e aberto, assinatura/identidade conferidas; 285/285 arquivos continuam iguais ao manifesto testado. Estado Keep Awake desativado antes/depois, sem nova sessão; guard sem proteção temporária residual. 111 intermediário foi superado; 110 e 111 foram preservados nos backups da instalação. Sem áudio físico, nova permissão, modelo real, commit/push, agente/worktree adicional ou alteração no ESP32. Relatório `sieg-canvas-revision-2026-10-29.md` documenta mudanças/limites. Próximo passo: fluxos independentes da permissão de captura enquanto a leitura real está adiada; depois classe real → diagrama → edição, sem inventar aceite do modelo.

Conferência documental final do lote: 68 referências locais sem destino ausente; 285 hashes do manifesto final continuam iguais; diff sem erros de whitespace (avisos de conversão CRLF do Git são esperados). Todos os registros de estado atual apontam para o 112; comparações visuais do 110 e outros relatórios datados continuam históricos.

## Lote ativo — contexto e efeitos atrasados das ferramentas, 29/10/2026

Retomada autorizada do Mac após build 112. Inspeção encontrou que executeModelTool(draw) chama o gerador sem prepareCanvas e perde o texto/seleção observados, embora a entrada direta já os preserve. Também há efeitos posteriores a await sem conferir o turno: orientação pode iniciar depois de um pedido novo; retorno de ferramenta pode publicar um canvas antigo. Escopo: SpatialAssistantCoordinator.swift e regressões em GeneratedCanvasTests.swift, com captura/provedores injetados. Aceite: rota de ferramenta lê a fonte real fornecida pelo inspector e bloqueia falta de permissão/texto vazio; conserva idioma/seleção do turno; substituição durante captura/geração não apresenta canvas/orientação nem atualiza cartões/contexto com resultado antigo. Sem áudio físico, nova permissão, modelo real, mudanças no ESP32, commit/push ou agente extra. Primeiro reproduzir contratos, depois corrigir e verificar o lote.

Reprodução concluída antes de corrigir: seleção voice-integration com 104 funções / 147 invocações; 98/138 aprovadas e as 6 funções novas (9 invocações) falharam, fontes estáveis e 195/195 instrumentadas. Falhas confirmam contexto ausente na ferramenta draw, geração apesar de permissão/texto faltantes, canvas/orientação tardios e idioma mutável. A sobreposição de anotação também nasce em SpatialOverlayViewModel.inspectScreen, que só confere cancelamento de Task e não uma apresentação nova; esse arquivo entra no escopo com token de inspeção invalidado por novo conteúdo/fechamento. Evidência: /tmp/sieg-screen-tool-2026-10-29-before.

Resultado intermediário após correção: seleção interactions|voice-integration|local-chat passou 247 funções / 752 invocações, fonte estável e 195/195 instrumentadas, em /tmp/sieg-screen-tool-2026-10-29-after. Acrescentados contratos de recorte já consumido pelo turno de voz, substituição durante captura e clima atrasado. Revisão do mesmo fluxo identificou que guidance recebia o OCR bruto mesmo com texto selecionado disponível; trocado para readableText e reforçado o teste de orientação com ruído de menu/seleção distinta. Verificação final em andamento em /tmp/sieg-screen-tool-2026-10-29-final. Não houve nova reprodução física de tela ou modelo.

## Conferência de status — 03/11/2026

Usuário perguntou o que falta após a interrupção deliberada do lote anterior. Conferência somente de estado/documentação: /Applications/Sieghart.app continua no build 112. O build 113 foi compilado/verificado no turno anterior, mas não chegou à instalação confirmada. O candidato e os logs em /tmp não estão mais disponíveis; não afirmar que o 113 foi instalado nem reutilizar um guard de energia antigo. Evidência portátil do lote permanece: seleção final 247 funções/752 invocações aprovada, 195/195 fontes instrumentadas. Reconferidos 285 hashes, diferenças: []. Para concluir o lote, recompilar candidato das fontes atuais, verificar assinatura, preparar guard novo conforme estado real, instalar/reabrir e fechar relatório/HANDOFF/KNOWN_ISSUES. Nenhuma compilação, instalação, sessão Keep Awake, áudio, captura ou alteração de fonte neste pedido de status. O restante do produto segue o inventário de finalização: leitura/modelo real, diagramas, voz física, confiabilidade e acabamento/artefatos/especialistas.

## Lote ativo — retomada e recuperação de leitura, 03/11/2026

Usuário autorizou executar o restante após o status. Integrar o lote de contexto/cancelamento 113 já aprovado, sem depender do candidato apagado em /tmp, e acrescentar recuperação de leitura segura. Inspeção confirmou: retryScreenReading usa uma Task sem o prazo do chat e consulta researchChatID depois do await, podendo entregar no chat que ficou ativo; LocalChatPrompt sobrescreve drafts ao repetir a pergunta e send pode carregar anexos do rascunho. Plano: repetição tipada usa o pipeline/prazo/cancelamento de LocalChatViewModel, conversa original e seleção transitória capturada; preservar rascunho/anexos, não mudar chat selecionado, bloquear duplicatas e descartar retorno cancelado. Voz conserva o watchdog existente e o recorte original. Arquivos: SpatialAssistantCoordinator, LocalChatViewModel, LocalChatPrompt, ScreenAccessRecovery, CompanionResponseCard, NotchWidgetView e regressões de apresentação/integração. Aceite: origem/rascunho/anexos preservados, timeout finito, exclusão/cancelamento seguros, nenhuma ampliação de recorte conhecido e nenhum áudio em retry digitado. Fechar tudo num único build novo (114), sem instalar intermediário. Sem áudio físico, captura/modelo reais, novo agente/worktree, commit/push ou trabalho no ESP32.

Verificações de recuperação: antes da correção, 108 funções/151 invocações selecionadas, uma função/invocação reprovada confirmando entrega no chat errado. Após origem/pipeline do chat, 293 funções/801 invocações passaram. Acrescentada verificação de pausa imediata do diário em timeout/cancelamento, inclusive preservação de desenho novo: seleção 294/803 encontrou uma função/caso reprovado por associar o desenho novo ao mesmo chat ainda gerando. Corrigir a associação com identidade de execução transmitida no contexto da Task (LocalChatItems entra no escopo), em vez de inferir propriedade pela conversa ativa. Nenhum build novo instalado antes de resolver. Evidências before/after/final preservadas em /tmp/sieg-screen-retry-2026-11-03*.

Correção de propriedade validada: contexto de execução vincula chat+geração ao efeito espacial; o prazo de uma leitura antiga não pode fechar desenho novo. Execução r2 e reconferência final (com chave de recuperação localizada) passaram **294 funções / 803 invocações**, grupos voice-integration/local-chat/agent-room/interactions do Complete, sem fontes alteradas ou seletores ausentes/inesperados, 195/195 instrumentadas. Evidências finais/intermediárias copiadas para `HeyChomp/Design/Workflow/evidence/sieg-screen-retry-2026-11-03`. Fontes atuais conferem 285 hashes. Build 114 universal em compilação, incluindo o lote 113; instalar somente após assinatura/guard novos, sem reutilizar estado temporário de outubro. Sem áudio físico ou captura/modelo reais.

## Fechamento do lote — 03/11/2026

Build **114** universal instalado e aberto em /Applications/Sieghart.app, assinatura e processo canônico conferidos. Inclui o 113 interrompido e a recuperação de leitura vinculada à conversa, geração e seleção. Verificação final: **294 funções / 803 invocações** nos quatro grupos dirigidos do Complete, fonte estável, 195/195 instrumentadas; 285/285 hashes conferem após o build. Estado de energia desativado antes/depois com fingerprint preservado, sem sessão criada/reiniciada. 112 preservado em /private/tmp/sieghart-previous-app.07mQf9/Sieghart.app. Falhas intermediárias, resultados e implantação em `HeyChomp/Design/Workflow/evidence/sieg-screen-retry-2026-11-03`; relatório `sieg-screen-recovery-2026-11-03.md`. A fonte ainda é local, sem commit/push. Nenhuma captura/modelo real, áudio físico, nova permissão ou alteração no ESP32. Próximo aceite real depende da permissão já adiada pelo usuário: classe conhecida → recuperação/troca de chat → explicação/diagrama/edição. Enquanto isso, seguir em arquivos/resultados e acabamento de estados preenchidos/erro, sem alegar produto ou auditoria HIG completos.

## Lote ativo — estados de erro e idioma da interface, 03/11/2026

Catálogo histórico inspecionado: Keep Awake, Captura e Áudio claro. Confirmada mistura de inglês/português em valores dinâmicos de Áudio/atalhos; o chat também exibe mensagens dinâmicas sem localização, limita avisos a três linhas e mantém altura fixa mesmo com permissão, indisponibilidade e anexos. Objetivo: avisos legíveis com detalhes técnicos expansíveis, transcript com espaço mínimo e anexos em faixa rolável; localizar os textos conhecidos no idioma da interface, preservando nomes de arquivos/dispositivos. Escopo: LocalChatPrompt, LocalChatViewModel (separação entre aviso e detalhe), AudioControlsView, ShortcutRecorder, pontos de status em WorkspaceView e pt-BR/Localizable.strings. Ampliar o exportador isolado para conferir chat com estados combinados PT/EN, claro/escuro, sem modelo/hardware. Não mudar controles de áudio/atalhos nem exercitá-los. Aceite: avisos/ações visíveis sem corte nas larguras de chat, nomes longos não alargam painel, detalhes descartados ao substituir aviso, estado de permissão acessível. Compilar e verificar somente os contratos afetados; nova instalação apenas com identidade/guard conferidos. Sem áudio físico, captura real, permissão, commit/push ou outro agente.

Conferência intermediária do lote visual: candidato 115 compilou universal e seleção local-chat|interactions passou **140 funções / 602 invocações**, fonte estável. O exportador isolado está compilando. Revisão adicional encontrou que o chat do widget tem altura total fixa de 404 pontos (antes dos cabeçalhos), portanto a combinação de avisos precisa entrar na área rolável do transcript no modo compacto, preservando o compositor/anexos. Ajustar somente depois de terminar a exportação corrente, guardar a primeira evidência e conferir também um viewport limitado; não tratar o 115 intermediário como instalado.

Atualização do lote: fonte final congelada; teste dirigido reconfirmou **140/602** e 195/195 instrumentadas, sem diferenças no manifesto de 285 arquivos. Build **115** universal instalado/aberto, identidade/versão/hash/processo conferidos às 12:10. Keep Awake desativado preservado, sem sessão criada nem guard residual; backup 114 em /private/tmp/sieghart-previous-app.kDfMWx/Sieghart.app. Catálogo limitado confirmou compositor/anexos e recuperação visíveis; o exportador está regenerando a moldura com fundo/tint do host para remover diferença da prévia isolada, sem alterar o produto. Evidências e relatório em sieg-interface-polish-2026-11-03. Fechar preservação/inspeção das imagens e links antes do encerramento.

## Fechamento e Apple Cloud — 03/11/2026

Build 115 instalado/aberto; versão, assinatura, hash, arquiteturas e processo canônico conferidos às 12:10. Keep Awake desligado antes/depois, sem sessão criada. Contratos finais 140 funções/602 invocações aprovados; 285 fontes conferiram na auditoria pós-instalação. Catálogo final concluído e copiado para evidence/sieg-interface-polish-2026-11-03/catalog (16 chats + 2 Áudio). Exemplos PT/EN, claro/escuro, compositor/anexos e recuperação visíveis no viewport limitado foram inspecionados. Borda amarela apareceu fora da superfície arredondada no exportador isolado; origem não confirmada em janela real. Reexportação com host demorou sem concluir, foi interrompida e a alteração experimental revertida; log preservado. Não declarar auditoria HIG ou todos os estados aceitos.

Pedido adicional do usuário: atualizar README e conferir entitlement do Foundation Models cloud. Os dois READMEs foram atualizados para distinguir modelo local e PCC. O projeto e as duas arquiteturas assinadas do build 115 não incluem com.apple.developer.private-cloud-compute; o código tem integração e bloqueio de elegibilidade. Conta/App ID/perfis não consultados: não afirmar concessão nem solicitação enviada. Requisitos oficiais Apple conferidos; documentação apple-private-cloud-setup-2026-11-03.md e evidência private-cloud-entitlements.json preservadas. K18 registra capacidade pendente. Próximo passo PCC: conferir conta/capability/perfil autorizado antes de ativar a chave e validar o serviço.

Uma reconferência documental/global de hashes posterior ficou sem resultado; nova tentativa pelo leitor de arquivos também expirou e reiniciou o kernel durante o lote. Não substituir a auditoria concluída às 12:10 por uma contagem presumida. Fontes do produto permaneceram congeladas; alterações posteriores foram documentação/exportador revertido. Encerrar sem repetir leituras globais nesta sessão. Sem áudio físico, captura/modelo real, nova permissão, commit/push, agente/worktree ou trabalho no ESP32. Próximo lote do produto: biblioteca/resultados e demais estados preenchidos; aceite de visão/diagramas e áudio continua adiado conforme usuário.

## Lote ativo — habilitação de Apple Cloud e áudio autorizado, 03/11/2026

Novo pedido explícito: conferir liberação da conta Apple Developer, configurar entitlement PCC, informar ações necessárias e manter README. Usuário autorizou testes físicos de áudio; essa autorização substitui o adiamento anterior somente para áudio. Um agente, mesma branch/checkout, preservar demais alterações, sem commit/push. Conta já autenticada no Safari. Primeiro acesso mostrou bloqueio de contrato atualizado; usuário confirmou revisão/aceitação e o portal agora mostra recursos de certificados/IDs/perfis sem aquele aviso. Equipe observada JZ8TU3BZ38, correspondente ao build 115. Não registrar dados pessoais, cookies, tokens ou credenciais.

Plano: conferir App ID com.sieghart.app e capability/managed entitlement no portal; usar perfil compatível existente ou prepará-lo se permitido. Incluir PCC em configuração de assinatura própria, sem desabilitar a checagem de elegibilidade. Confirmar chave na assinatura e disponibilidade/resposta real antes de declarar cloud ativo. Se a liberação não existir, documentar estado e preparar o trabalho local sem fingir autorização. Depois testar prévia/fluxo real de áudio conforme ferramentas disponíveis, distinguindo reprodução, captura e teste acústico humano. Atualizar READMEs, relatório e KNOWN_ISSUES com provas e limites. Antes de atualizar app, usar guard fresco preservando estado/prazo de energia.

Atualização da conta: recursos de certificados/IDs/perfis acessíveis na equipe JZ8TU3BZ38. Lista não contém App ID com.sieghart.app. Foi preparado formulário HeyChomp/com.sieghart.app sem capacidades adicionais; o clique Register foi rejeitado pela revisão automática por falta de autorização explícita para um identificador permanente. Pergunta específica enviada; usuário respondeu NÃO, pois pretende mudar o nome. Não repetir registro, criar outro App ID ou mudar bundle/nome sem sua definição. Nenhum App ID/perfil/certificado foi criado. A concessão PCC ainda não foi confirmada; ausência em uma busca de capacidades padrão não prova recusa da conta.

Preparação local autorizada: HeyChomp.PrivateCloud.entitlements preserva as três permissões existentes e acrescenta PCC; Configuration/PrivateCloud.xcconfig é opt-in, assinatura manual, perfil e identidade fornecidos explicitamente. Não foi aplicado ao build instalado nem usado para contornar o registro. Removido bundle fixo desse xcconfig para herdar o produto enquanto o nome está pendente. Plist validou; assinatura do 115 e checagem de elegibilidade permanecem. App aberto pelo launcher canônico para teste de áudio. Próximo: prévia real no app e diagnóstico de captura, sem afirmar teste acústico humano se não houver fala conhecida.

Lote de áudio real: prévia no build 115 passou de Ouvir prévia para Parar prévia e voltou, sem erro visível/crash. Isso comprova ciclo de reprodução sinalizado pelo app, não escuta humana/naturalidade. Ao clicar Falar, permaneceu Checking microphone and speech access sem avançar; Cancelar voltou a Falar e Voice is off. Não houve transcrição conhecida, pedido executado ou validação acústica. Código confirma espera sem prazo em SpeechAuthorizationBridge e AVCaptureDevice.requestAccess, compartilhada por NativeVoiceCapture e SpeechAnalyzerPipeline.

Escopo da correção: bridge de permissões com prazo e cancelamento, resolução única mesmo com callback tardio/duplicado, estados claros e ação para Ajustes na tela de ativação. Arquivos previstos: VoiceCapture.swift, SpeechAnalyzerPipeline.swift, ActivationController.swift, WorkspaceView.swift, catálogo pt-BR e SpeechAuthorizationTests.swift. Aceite: callback off-main seguro; falta de callback encerra com erro; cancelamento não espera permissão; callback tardio não reativa captura; nenhum teste de contrato usa microfone real. Compilar/instalar somente após checks e guard fresco; repetir ensaio real depois. Nome proposto pelo usuário: Hey Chomp / My Friend Chomp / Meu Amigo Chomp; recomendação Hey Chomp (app) e Chomp (companheiro), ainda sem decisão final. Não fazer rebrand nem novo registro enquanto a escolha está pendente.

## Retomada e estado — 04/11/2026

Pedido de status: conferir antes de afirmar conclusão. /Applications permanece 115. A seleção callbacks|voice-integration do Complete terminou com **125 funções / 176 invocações aprovadas**, 195/195 fontes instrumentadas, sem fonte alterada ou seletores ausentes/inesperados. Evidência em /tmp/sieg-voice-access-2026-11-03; preservar no repositório antes do encerramento. Correção de espera por permissões está local e ainda não instalada. Build 116 padrão em compilação com a identidade pessoal existente, sem aplicar PrivateCloud.xcconfig; cloud continua pendente do nome/registro que o usuário recusou. Audio físico autorizado desde 03/11; primeira prévia concluiu, a escuta reproduziu espera indefinida no 115 e foi cancelada. Depois do build, verificar, usar guard fresco, instalar/reabrir e repetir apenas o fluxo de áudio. Não repetir pedidos de permissão de tela nem registrar ID enquanto nome/consentimento estiverem pendentes.

## Fechamento do lote de voz — 04/11/2026

Build 116 universal instalado/aberto na cópia canônica. Primeira compilação interrompida após progresso não observável, terminou com erro interno; pasta nova compilou com sucesso. Auxiliar temporário de quit havia sumido: primeiro comando parou antes de encerrar o app; auxiliar recriado e atualização concluída normalmente, guard confirmou retomada do Keep Awake ativo e liberou a proteção. Backup 115: /private/tmp/sieghart-previous-app.hcScPh/Sieghart.app. Sete arquivos Swift do lote conferidos com o manifesto 125/176 antes da instalação; não alegar reconferência global posterior dos 285 arquivos.

Reteste real 116 via interface, janela trazida à frente: Falar alcançou Escutando; depois o botão voltou a Falar, sem crash visível. Não houve transcrição conhecida/resposta falada aceita; não atribuir causa exclusiva da espera anterior ao código ou permissões, pois foreground/TCC podem influenciar o resultado. Prazo/callbacks testados com requesters injetados. Evidências permanentes e relatório sieg-voice-access-2026-11-04. READMEs/HANDOFF/KNOWN_ISSUES atualizados.

Falta neste fluxo: frase conhecida e resposta visual+áudio, atalho físico, interrupção/eco/latência/AirPods. Cloud/nome dependem da decisão do usuário e da autorização para o identificador; não registrar nem aplicar PCC na assinatura atual. Restante do produto: aceite real de visão/diagramas, documentos longos/ancoragem, biblioteca/exportações/especialistas e revisão de todas as telas/estados/acessibilidade; validação longa de Keep Awake. Sem commit/push, agente/worktree extra, nova permissão de tela ou alterações no ESP32.

## Lote ativo — chat, biblioteca e exportação, 04/11/2026

Usuário retomou o trabalho e proibiu testes de som porque está na faculdade. Não reproduzir áudio, abrir microfone ou usar atalho/conversa física. Essa restrição supera a autorização de 03/11. Registro Apple/nome seguem pendentes; não criar App ID ou rebrand sem definição. Um agente, mesma pasta/branch, sem commit/push.

Objetivo: resposta/código do chat vira objeto persistente na biblioteca, com origem, prévia e representação exportável/arrastável; busca tem filtros/estado sem resultados e ações claras. Código existente já salva canvas/tarefas e PDFs originais. Confirmada falha: export(item) cai no texto extraído quando o original some, mas mantém extensão .pdf. Criar API verificável de bytes/arquivo que preserve original, falhe com recuperação para documento ausente e permita texto extraído somente por escolha explícita com .txt; regenerar representação de resultados gerados a partir do registro.

Escopo previsto: CompanionArtifactLibrary, CompanionArtifactShelf, LocalChatViewModel/LocalChatPrompt, ligação da biblioteca no NotchWidgetViewModel e WorkspaceView, catálogo pt-BR, testes de produto/integração e exportador visual isolado. Preservar formato antigo do índice por novos campos opcionais; não exportar raciocínio oculto, resposta em streaming ou mensagem apagada. Cliques repetidos não duplicam resultado; salvar código preserva o bloco/linguagem e não executa nada. Origem deve abrir a conversa sem depender do chat selecionado. Validar bytes/extensões, reinício, falta do original, erros de gravação e composição em PT/EN/claro/escuro. Depois compilar/instalar com guard de energia novo, sem nenhum teste sonoro.

Atualização intermediária: API de exportação agora resolve o registro persistido, preserva bytes originais e recusa original ausente/symlink; texto extraído é uma escolha separada .txt. Arraste usa representação regenerável com nome legível. Respostas e blocos de código têm origem opcional compatível com índice antigo; salvamento remove blocos think inclusive incompletos, é idempotente e rejeita resposta em streaming. Biblioteca recebeu filtros, estado sem resultados, prévia e retorno à mensagem. Testes dirigidos local-chat/interactions/voice-integration em execução com fixtures sem áudio/microfone. Fonte Swift congelada durante execução. Resultado, revisão visual e instalação ainda pendentes; não declarar build 117 entregue.

Contratos do lote concluídos: **257 funções / 764 invocações** aprovadas na seleção local-chat/interactions/voice-integration do Complete, 195/195 fontes instrumentadas e nenhuma alteração durante execução. Primeira tentativa compilou, mas índice recusou os cinco novos testes sem identificador de contrato; corrigidos para G30.04, nova descoberta e execução aprovadas. Evidência preservada em sieg-artifact-flow-2026-11-04. Build 117 universal em compilação na configuração normal (sem PCC); catálogo isolado de biblioteca/chat preparado para inspeção silenciosa. Instalação/aceite visual ainda pendentes.

Conferência visual intermediária: catálogo artifacts gerou 12 PNGs; menu AppKit não é renderizado por ImageRenderer (marcador amarelo/proibido), ScrollView horizontal ficou sem conteúdo na prévia e locale do importador herdou PT em cenário EN. Ajustados somente ramos estáticos de islandPreview para menu/filtros, largura da busca e locale do catálogo; controles reais preservados. Borda amarela externa já observada no exportador anterior continua sem confirmação no app real. Esse ajuste altera fontes depois do teste/build: repetir seleção dirigida e build 117 antes de instalar; preservar primeira exportação como intermediária, não como versão final.

## Instalação do lote de biblioteca — 05/11/2026

Build 117 final compilado para arm64/x86_64 e instalado em /Applications/Sieghart.app às 09:37. Assinatura, processo canônico e hash conferidos. Nove fontes Swift do lote coincidem com o manifesto dos 257/764 testes finais. Keep Awake já estava desligado e preservou o mesmo estado e configuração, sem guard residual. Backup 116 em /private/tmp/sieghart-previous-app.MpftrH/Sieghart.app. Avisos do LaunchServices vieram de produtos antigos em DerivedData. Registro/abertura da cópia canônica confirmados. Catálogo final recompilando em modo isolado, sem teste de áudio/microfone. READMEs, HANDOFF e KNOWN_ISSUES atualizados para 117.

Fechamento: catálogo final gerou 12 prévias PT/EN em claro/escuro. Busca/filtros, botão Import em inglês e ação Salvar visíveis nas imagens inspecionadas. Borda amarela externa ainda visível na prévia isolada do chat e sem confirmação na janela real. Evidências e documentação em sieg-artifact-flow-2026-11-04. Entitlements das duas arquiteturas assinadas conferidos: PCC ausente no 117. Sem reprodução de áudio, microfone, teste de visão real, commit ou push. Próxima verificação do lote: arraste para Finder/editor, abertura da resposta original na janela real e gestão recuperável do limite de 100 registros. Retomar leitura de documentos longos e diagramas no próximo lote de produto, com aceite de tela real quando disponível.

## Aceite na janela real e fechamento HeyClicky — 05/11/2026

Usuário pediu teste real de arraste, retorno à mensagem e borda amarela. Continua sem teste de som/microfone. Marca futura decidida como Chomp. Separar critérios de merge HeyClicky, redesign e integrações Hidden Bar, Raycast, Token Meter e openbot.run. Sem autorização de merge/publicação ou de registro definitivo na Apple.

No 117 instalado, salvamos pela interface uma resposta existente da Ada, selecionamos outro chat (Sieg) e usamos Biblioteca → Abrir resposta original. O chat da Ada reabriu com a mensagem correta destacada. Chat em tema escuro antes/depois e biblioteca observados sem borda amarela. A prévia isolada ainda tem a borda. Arraste real acionou criação de .md com 339 bytes idênticos ao registro. Finder em pasta temporária permaneceu vazio após soltura; TextEdit também não recebeu conteúdo. Primeiro houve falhas de foco/coordenadas, contornadas ao usar as janelas lado a lado. Investigar o tipo anunciado pelo NSItemProvider, corrigir se necessário e repetir no app, sem inferir sucesso a partir da mera geração do arquivo.

O probe local mostrou que o provider anterior anunciava Markdown antes de public.file-url. O 118 usa a URL nativa como primeira representação, no padrão da prateleira do app, e corrige espaço antes da extensão e singular da contagem. Contrato G30.04 cobre formato anunciado e nome. Seleção local-chat/interactions passou 145 funções/607 invocações e 195/195 fontes instrumentadas. Build 118 universal aprovado. Próximo: instalação protegida e repetição do arraste real.

Fechamento em 05/11: 118 universal instalado e rodando, assinatura/hash e 3 fontes do lote conferidos. Keep Awake desligado antes/depois com configuração preservada. Backup 117 em /private/tmp/sieghart-previous-app.JFs4yu/Sieghart.app. Automação perdeu entrada de mouse nas duas janelas. Após voltar de Recentes para a pasta de teste real, o usuário arrastou o cartão manualmente. Finder recebeu o .md e a verificação comparou 339 bytes idênticos ao registro. 145/607 testes aprovados. Origem e borda avaliadas no 117 real. Outros formatos e destinos ficam para aceite próprio. READMEs, HANDOFF e KNOWN_ISSUES atualizados.

Decisão de produto: nome Chomp, App ID proposto com.chompindev.chomp e PCC via concessão gerenciada seguida de TestFlight interno. O build padrão mantém a identidade de desenvolvimento até a migração. Autorização para registro, elegibilidade, concessão e perfil pendentes. Matriz de fechamento em chomp-heyclicky-closeout-2026-11-05.md. Próximo lote: validar por texto recorte/OCR e exemplos reais de CPMapTemplate e MVVM. Voz física continua suspensa. Base estável na main antes de redesign completo e dos quatro módulos novos. Sem commit, push, merge, alterações de conta ou áudio.

## Renomear para Chomp antes do aceite — 05/11/2026

Usuário pediu executar primeiro a troca da marca, projeto Xcode, produtos, schemes e scripts. App ID com.chompindev.chomp rejeitado. Manter com.sieghart.app, storage, Keychain e assinatura no build de desenvolvimento para preservar dados. Identificador de distribuição em aberto, sem alterações Apple/GitHub. Próximo: criar os dois chats solicitados, com escopos isolados, e validar HeyClicky sem som ou microfone, incluindo Fast/Complete. Preservar as fontes e histórico de outros chats.

## Diagnóstico visual do Chomp — 05/11/2026

Lote de revisão para aprovação, sem alterações de código. Base de evidência: janela do Chomp instalado (Info.plist build 119), 16 destinos da lateral e as três etapas da apresentação percorridos pela árvore de acessibilidade, captura escura da conversa, rotas e estados secundários rastreados no Swift, catálogo isolado anterior e referência de 3,17 s conferida em quadros. Conferidos o handoff, o plano HeyClicky e as decisões do chat de avatares. O projeto tem destino macOS. Não houve execução de testes automatizados, concessão de permissões ou teste físico de som/microfone. Casos com tela/Calendário/Acessibilidade, GitHub, PCC e testes de interação com painéis ficam discriminados no diagnóstico. Próximo passo do design: obter aceite da base visual e respeitar o aceite operacional do HeyClicky antes de editar Swift. Sem commit ou push.

Evidência complementar no 119: prévia de resposta salva com Exportar arquivo, Abrir resposta original e Copiar texto, além dos menus Chomp/Janela e Sobre 0.1.0 (119). Estados bloqueados observados: gravação de tela, Calendário e Acessibilidade. A proposta trata a restauração de arquivo de referência separadamente de uma resposta salva sem origem.

Complemento solicitado no mesmo dia: as capturas fornecidas diferenciam o painel da barra de menus e o widget flutuante. O catálogo visual externo ao checkout reúne 98 quadros em sete grupos, com os seis retratos originais, variantes propostas de companheiro, estados de Pomodoro/Timers, rotas compactas, janela e diálogos. As pranchas geradas são conceitos. Nenhum Swift editado e nenhum teste físico executado. Próximo passo: aprovação das superfícies e do fluxo de foco.

## Pesquisa de integração OpenBot — 05/11/2026

Comparação de leitura com o Chomp concluída no [dossiê OpenBot](HeyChomp/Research/applications/openbot.md), registrado no índice. A tag oficial v0.61.0 foi fixada por commit, a licença atual foi confrontada com a v0.1.11 e o DMG macOS arm64 conferido por checksum, assinatura e notarização. REA estático concluído no host de banco extraído. O inventário inicial do DMG ficou parcial e a análise integral do ASAR encontrou divergência no hash de um componente nativo. O relatório preserva os limites e IDs de evidência. Sem execução do OpenBot ou dos provedores, sem teste de áudio e sem mudanças no código de produção. Próximo passo para esta pesquisa, se a integração for autorizada, é validar em simulação o piloto de um workspace, uma tarefa ativa e o adaptador Codex existente. A etapa Grok depende de validar o contrato ACP e as permissões.

Revisão visual fiel solicitada em 05/11: reabertos os 16 destinos no build 119 e o seletor de equipe, com passagem por Sieg, Rita, Ada, Gantt, Elinor e Toni na janela de movimentos. Captura da galeria expirou; árvore de acessibilidade conferida. O widget e painel de menu usam as capturas do usuário e as rotas fonte. Nova proposta de grafite, papel e sálvia com contraste calculado, comparações e 112 quadros no catálogo externo ao checkout. PNGs principais usam os seis retratos originais do app. Estudos gerados são auxiliares. Sem alteração de código, testes físicos de áudio ou concessão de permissão. Próximo passo: aceite visual e da base operacional antes de implementar.

Renomeação instalada: Chomp 119 universal em /Applications/Chomp.app, com assinatura e com.sieghart.app preservados. Backup 118 em /private/tmp/chomp-previous-app.P7Aaji/Sieghart.app. Índices de histórico/biblioteca e estado de energia conferidos. Projeto Chomp.xcodeproj, targets, schemes, planos, scripts, recursos e READMEs atualizados. Complete 491/1383 e Fast 422/1282 aprovados. Chats criados: Design e movimento 01a1ac06-68f4-7472-b960-c27b463d5960, REA OpenBot 01a1ac07-2400-7833-82c8-2c225048b517. Aguardam início, com referência ao vídeo e ao chat de animações.

Aceite real: Keep Awake 3 min e asserção de tela passaram, sessão encerrada. Recife → Lisboa passou. TCC inicialmente rejeitou requisito antigo. Usuário adicionou a cópia na lista de tela e o OCR passou a devolver texto. Seleção de janela/monitor ainda falhou (pedido para TextEdit devolveu outra janela). Testes CPMapTemplate e MVVM receberam indisponibilidade do modelo; diagnóstico do Foundation Models confirmou modelNotReady. Seletor de recorte foi aberto, gestos de mouse da automação bloquearam e o usuário recebeu instruções para o recorte manual. Sem som ou microfone. Ver chomp-rename-acceptance-2026-11-05.md.

Fechamento do aceite silencioso: seletor nativo abriu e cancelou. OCR real da imagem sintética importada retornou exatamente RECORTE ALFA: OCEANO 1963. Captura global com permissão produziu OCR, mas os pedidos ao TextEdit leram outro contexto mesmo após tentativa de mover a janela. AFM 3 Core continuou modelNotReady no segundo diagnóstico. A próxima rodada deve escolher a janela de forma verificável, repetir seleção física e diagramas quando o modelo estiver pronto. Keep Awake de teste encerrado com asserção removida. READMEs/HANDOFF/KNOWN_ISSUES e evidências atualizados. Sem commit, push, merge, App ID definitivo, som ou microfone.

## OpenBot instalado e autenticado — 05/11/2026

Segunda rodada documentada no [dossiê](HeyChomp/Research/applications/openbot.md#verificação-na-instalação-e-na-interface-autenticada). DMG fornecido idêntico ao oficial. REA do host de banco, 13 módulos de interface e fuses. O bundle principal excedeu memória e depois o prazo da análise. Na interface autenticada, fila observada com respostas sintéticas e tarefa separada passou de Em espera a Respondida. As 5 entregas concluídas persistiram após reinício sem a porta de depuração. Também foram observados permissões do agente, canvas de fluxos e preferências da Dynamic Island. Gatilho de teste removido. Agente e histórico de teste mantidos no perfil. Pesquisa e documentação somente, sem áudio, commit ou push. Próximo passo de eventual implementação é validar o piloto de fila no Chomp em simulação.

Continuação da pesquisa: REA completou o inventário do DMG (39.668 ocorrências) e analisou 13 intervalos exatos de backend no bundle instalado. O dossiê ganhou o manifesto de offsets e o contraste entre retomar item aguardando e reconciliar tentativa já despachada. A interface voltou a pedir login. Reinício durante execução segue sem aceite ao vivo, separado da persistência das 5 entregas concluídas já comprovada.

Exportação tela por tela: seis menus nativos e três submenus conferidos pela árvore de acessibilidade no build 119. Entrega externa ao checkout com 158 quadros em oito grupos, 316 PNGs individuais claro/escuro e 29 pranchas, mais diagnóstico, comparações e as três referências escolhidas pelo usuário (recorte do Sieg, reação na borda de resultado e família de personagens). As referências são opções de direção visual. Sem alterações no app.

Ensaio autenticado de reinício concluído com o agente Teste Chomp na v0.61.0. Confirmei no SQLite A em execução e B na fila, inclusive com o processo já fechado. Após reabrir o mesmo perfil, A foi registrada como interrompida com resposta parcial e B saiu da fila e concluiu sozinha no mesmo tópico. A tentativa anterior no chat principal esbarrou em `active writer` e ficou fora da medição. Resultado registrado no [dossiê](HeyChomp/Research/applications/openbot.md#reinício-durante-execução-com-uma-segunda-entrega-na-fila). Sem edição de produção.

Complemento de revisão: captura com OCR concluído e folha de Configurações das conversas abertas no build 119, GitHub desconectado. Matriz de análise com 158 entradas, cada uma ligada ao PNG em ambos os temas, e estudos de acabamento com comparações para Início, Conversas, Biblioteca e Captura. Painéis e preferências gerados são estudos ilustrativos; o índice identifica as rotas verificadas e reconstruídas. Pacote ZIP e links locais verificados. Sem alterações de código ou permissões.

## Novo diagnóstico do modelo local — 05/11/2026

O diagnóstico AFM ainda retornou modelNotReady. Em Ajustes → Siri, o Mac estava em francês e a Siri em português (Brasil). O usuário autorizou mudar apenas o idioma da Siri para francês (França). Conferido o valor aplicado. O macOS removeu o aviso de idiomas diferentes e informou que Apple Intelligence e Siri serão baixados quando o Mac estiver no Wi-Fi. Probe após a troca ainda retorna modelNotReady. Próximo passo: aguardar o download e repetir CarPlay/MVVM por texto quando isAvailable for true. Sem troca da língua do sistema, som ou microfone.

Complemento de clima e temperatura: catálogo e ZIP externos atualizados com página de clima, duas pranchas geradas, nove estados com evidência de render nativo, dois clipes silenciosos existentes, e protótipo com alternância de tema, dia/noite, estado e movimento. Recorte com temperatura e recibo no painel do ícone são propostas; o widget animado vem da cena existente. A página distingue dados ilustrativos de previsão real. Links, sintaxe e ZIP verificados. Sem editar o app.

Mapa de produto OpenBot → Chomp concluído como proposta, com referência fixa na v0.61.0 e no Chomp 119. Inclui os seis especialistas, provedores, tarefas e recuperação, workspace, biblioteca, automação recorrente, editor visual e decisões de interação no Mac. O documento também delimita integrações externas, evidências e critérios de aceite por lote. Registrado no [mapa de produto](HeyChomp/Research/comparisons/openbot-para-chomp.md) e no índice. Próximo passo é revisar a ordem proposta. Sem código de produção alterado e sem novos testes em runtime nesta rodada.

## Renomeação HeyChomp — 05/11/2026

Pedido atual: HeyChomp é o nome do aplicativo e do projeto. Chomp substitui Sieg como nome público do companheiro. Preservar identidade técnica, dados, chaveiro e histórico. Conferir PCC na assinatura e distinguir aceite do HeyClicky de aprovação da nuvem. Sem som, microfone, registro de App ID, commit ou push.

## Plano de implementação OpenBot → HeyChomp — 05/11/2026

O [plano por etapas](HeyChomp/Design/Workflow/openbot-implementation-plan-2026-11-05.md) transforma o mapa de produto em reaproveitamento, trabalho novo, testes e critérios de aceite. A implantação da fila, equipe, automações e integrações começa somente após o fechamento do HeyClicky registrado no candidato correto e segundo os gates de Workflow. A leitura confirmou Chomp 119 instalado e os esquemas HeyChomp presentes no checkout em transição. Última evidência registrada de tela, recorte, diagramas e voz continua discriminada na etapa 0. Alterações apenas no plano, índice e checkpoint. Sem execução de testes ou alterações de código.

Complemento visual: exportados nove vídeos individuais de quatro segundos do layout proposto para temperatura, com 18 PNGs claro/escuro e uma montagem de 36 segundos. A galeria separa essas simulações das amostras nativas já existentes. Onboarding recebeu três mockups de acabamento, referências anteriores e clipe histórico da coreografia. Prancha de seis companheiros é opção de arte. Índice e ZIP atualizados; links e ZIP verificados. Sem alterar código ou substituir as animações atuais.

Concluído: projeto, targets, esquemas, planos, metadados, nomes de interface em português e inglês, scripts e READMEs agora usam HeyChomp. Chomp aparece no app como coordenador. Foram preservados o valor interno `sig`, as chaves persistentes, os avatares, as vozes e os nomes antigos aceitos pelo interpretador. Os testes de texto exercitaram abrir o app e endereçar perguntas usando as duas grafias de HeyChomp.

Build **120** universal verificado, instalado em `/Applications/HeyChomp.app` e confirmado na janela e no menu. Mesmo requisito de assinatura e bundle `com.sieghart.app`. Os hashes de histórico e índice de artefatos e o estado salvo de Keep Awake (desativado) coincidiram antes e depois. O 119 foi guardado em `/private/tmp/heychomp-previous-app.GvvqyM/Chomp.app`. Os avisos do Spotlight ao remover registros de builds temporários não impediram o registro nem o lançamento da cópia canônica.

Complete **491 funções / 1383 invocações**, Fast **422 / 1282**, três testes do gerador, quatro do índice e oito do guard aprovados. Os dois planos instrumentaram 195/195 fontes, sem mudanças nas fontes durante os ensaios. Evidência local em `/tmp/heychomp-120-{complete,fast}/verification.json` e `/tmp/heychomp-120-install.log`. Nenhum áudio, microfone ou atalho físico foi acionado.

PCC ausente na assinatura de arm64 e x86_64 do 120. A preparação opt-in permanece. O ID de distribuição continua em aberto. O AFM 3 Core local ainda retornou `modelNotReady`. Próximos passos para o aceite operacional: corrigir e verificar o alvo de captura, testar recorte físico e retomar CarPlay/MVVM com o modelo pronto. A rodada física de voz segue suspensa. Sem commit, push, merge, alteração no Apple Developer ou mudança de rede.

## Redesign visual após HeyClicky — plano de 05/11/2026

Equipe arredondada aprovada. Chomp é o companheiro principal do HeyChomp. A arte nova será aplicada ao clima com preservação das animações atuais. Ada ganha proposta de computador e gesto de borda inspirado no ritmo do clipe fornecido. Onboarding continua pendente de revisão completa. [Plano por lotes](HeyChomp/Design/Workflow/heychomp-redesign-after-heyclicky-2026-11-05.md). Implementação começa depois da incorporação do HeyClicky na main. Somente documentação neste lote.

## Reteste AFM em Wi-Fi — 05/11/2026

Usuário informou Wi-Fi e pediu download e teste. Manter o ID de desenvolvimento nesta rodada. Registrar `com.HeyChomp.app` como nome proposto para futura distribuição, sem registro ou solicitação Apple nesta rodada. Conferir estado do download e rodar diagramas de CarPlay/MVVM por texto quando disponível.

Wi-Fi conectado e Mac na tomada. MobileAsset confirmou o pacote de 5.838.471.168 bytes, além de outros arquivos. Ajustes de Siri passou do aviso de espera por Wi-Fi para download de recursos ainda incompleto. O diagnóstico permaneceu `modelNotReady` durante a transferência. Conversa de teste separada preparada no HeyChomp 120.

Reteste após o retorno do usuário. O sistema baixou vários arquivos complementares e completou o lote de transferências do catálogo por volta de 21:24. O MobileAsset retornou `SecureUnableToPersonalize(6535)` ao disponibilizar o catálogo, apesar dos downloads individuais aprovados. Causa interna não comprovada. Após o Mac sair do repouso, os Ajustes ainda indicavam download de recursos incompleto. O probe independente retornou `modelNotReady` novamente. Em conversa de teste separada do HeyChomp 120, os dois pedidos digitados (CPMapTemplate e MVVM) receberam aviso de indisponibilidade do modelo local. Nenhum diagrama gerado, nenhum som ou microfone. Sem mudança de ID, idioma, rede ou configurações permanentes de energia. Próxima rodada após reinício do Mac e confirmação de `available=true`.

## AFM após reinício — 05/11/2026

Usuário reiniciou o Mac e pediu reteste. Conferir disponibilidade do modelo, etapa de preparação no macOS e testar diagramas por texto se liberado.

Reinício confirmado às 22:09 (Recife), macOS 27.0.1, HeyChomp 120. O diagnóstico independente retornou `modelNotReady` antes e depois da rodada. Em conversa nova por texto, CarPlay (CPMapTemplate) e MVVM receberam o aviso de indisponibilidade. Nenhum diagrama gerado. O 6535 é evidência da rodada anterior; não foi confirmado um novo erro de preparação nesta rodada. Sem alteração de código, configuração ou áudio. Retomar o aceite real quando o sistema informar disponibilidade.

## Recuperação do AFM — 05/11/2026

Usuário pediu identificar e resolver a indisponibilidade do modelo local após o reinício e repetir CPMapTemplate e MVVM por texto. Verificar estado do sistema, causa da preparação e rotas suportadas antes de mudar ajustes.

O macOS disponibilizou um novo catálogo por volta de 22:15, após o reinício do usuário. O AFM respondeu `READY` pelo Foundation Models e se identificou como AFM 3 Core Advanced. Não foram alterados idioma, rede ou permissões nesta rodada. O código 6535 indicava a etapa de preparação anterior; a causa interna específica não foi comprovada.

Reteste do build 120 por texto. O pedido inicial de CarPlay foi marcado como pausado e apareceu como resposta genérica no chat da Ada enquanto houve uso simultâneo do app. Em conversa isolada, MVVM gerou o canvas e a edição de Interface para Tela de Rotas foi confirmada no SVG salvo. A relação de publicação dos estados precisava de ajuste. Houve crash AppKit de recálculo de constraints ao iniciar outro pedido com o desenho aberto; relatório HeyChomp-2026-11-05-222834.ips. Após reabrir, CarPlay chegou ao gerador e foi rejeitado. Diagnóstico com o AFM real isolou nó órfão, ligação repetida e hierarquia inválida reproduzidos nas duas tentativas do mesmo contexto.

Mudanças em andamento: hospedar os dois painéis espaciais com dimensionamento exclusivamente pelo AppKit, reforçar as relações dirigidas pedidas e validar o grafo com uma tentativa nova em sessão limpa. A revisão inicial gerou grafos estruturalmente válidos no modelo real fora da janela; ainda apresentava erros semânticos de autoria. Novo ensaio executando. A primeira compilação travou ao abrir o checkout; a cópia temporária do projeto usa os mesmos arquivos de origem. Seis imagens originais do catálogo foram hidratadas do iCloud. A compilação universal 121 está em andamento. O revisor automático rejeitou a seleção que incluía voice-integration porque poderia acionar áudio/microfone. Prosseguir com validação exclusivamente textual.

Build 121 universal instalado com assinatura estável e histórico/índice preservados. Gerou e salvou CarPlay e MVVM em sequência por texto. MVVM com três blocos e quatro ligações esperadas. Renomear Tela de Rotas para Tela de Busca retornou sucesso. CarPlay resumiu a escolha de rota em uma ligação e condensou entidades. O crash voltou ao colar o terceiro pedido, depois da edição (HeyChomp-2026-11-05-223936.ips), com o mesmo excesso de recálculos de constraints. O 122 desassociou a largura intrínseca do campo de texto e evita reaplicar o placeholder a cada atualização. Build universal instalado com a mesma identidade. O 122 voltou a desenhar CarPlay em uma formulação e rejeitou a variante de seis blocos. Não há aceite de consistência semântica para todas as formulações.

No 122, CarPlay simples e MVVM com as quatro relações voltaram a gerar por texto. A edição de Tela de Rotas para Tela de Busca de Rotas foi aceita, mas o crash voltou antes de confirmar a colagem seguinte (HeyChomp-2026-11-05-224606.ips). O log exato do AppKit nomeou `SpatialCanvasPanel` no excesso de passagens de constraints. O ajuste experimental do campo de texto foi retirado. O 123 hospeda desenho, controles, ponteiro e recorte em um NSView com redimensionamento pelo frame, de modo que NSHostingView deixe de ser o contentView direto do painel. Compilação em andamento.

Resultado do 123, universal e instalado. Em uma conversa por texto, gerou MVVM com três blocos e quatro relações, renomeou Tela de Rotas para Tela de Busca e salvou o SVG com todas as relações preservadas. Em seguida, a mesma colagem longa que reproduzia o crash gerou CarPlay com os seis blocos e cinco ligações na ordem pedida. O app permaneceu aberto e não surgiu novo relatório de crash. Biblioteca confirmou ambos os SVGs. A legenda de CPManeuver atribuiu a ele a atualização de upcomingManeuvers, que cabe ao app na CPNavigationSession. Geração e estabilidade validadas para essa sequência; precisão semântica e consistência ampla permanecem em aberto. Também faltam alvo da janela, recorte ao vivo e validação física de voz para fechar o HeyClicky. Sem tocar áudio, alterar Apple Developer, commit, push ou merge. A suíte combinada com voice-integration foi rejeitada pela revisão automática pelo risco de acionar áudio ou microfone.

## Publicação para integração — 06/11/2026

Usuário autorizou commit e push da base HeyClicky do HeyChomp para depois integrar na develop. Checklist salvo no Obsidian, em Projects/Sieghart/HeyChomp - Testes pendentes para a develop.md, com seis pendências. Os pacotes do histórico Git que estavam só no iCloud foram baixados. Separar a base testada e a documentação de continuidade dos estudos e artefatos de outras frentes. Publicar a branch atual.

Índice revisado com 144 arquivos na contagem com renomes. Inclui código, projeto Xcode, testes, scripts, README e documentação da base HeyClicky. Estudos de OpenBot, redesign e ESP32 ficaram fora da seleção. `git diff --cached --no-renames --check` passou. Esta publicação usa os testes já registrados do build 123 e deixa o checklist de aceite para a integração.

## Resolução de conflitos do PR #11 — 06/11/2026

O PR do HeyChomp no repositório renomeado `AntonioPaess/HeyChomp` aponta para `main`. A resolução combina a retomada do Keep Awake e o ciclo de vida do assistente espacial com a limpeza de monitores, tarefas e janelas do widget trazida pela `main`. A mesclagem preserva o plano `HeyChomp-Fast` com os 254 seletores da união dos dois lados.

A compilação arm64 do app e do bundle de testes passou com `xcodebuild build-for-testing`. Passaram também os sete testes de manutenção do projeto e do índice de testes. Fast e Complete continuam no checklist do Obsidian, junto com o aceite manual. Atualizar apenas a branch de origem do PR. O usuário fará o merge final.

## Design do HeyChomp — primeira fatia autorizada em 06/11/2026

Objetivo do checkout dedicado baseado em `fd97538`. Aplicar o Chomp arredondado ao Início, galeria da equipe e recorte padrão. O retrato usa o catálogo e a rasterização existentes. O recorte usa olhos e losango simplificados. Os pontos de alteração ficam em `CompanionAvatars`, `CompanionTeamGallery`, `CompanionMotionStudio` e seu modelo, `WorkspaceView`, `CompanionWorkspaceHome`, `NotchWidgetView` e no novo imageset. Manter o identificador `sig`, as preferências e as ações existentes do painel.

A base arm64 compilou em Debug. O aceite desta etapa pede comparações em claro e escuro, escala Retina, conferência do recorte com e sem destaque e verificação de preferências e do fluxo de abrir/fechar. Fast e Complete integrais continuam pendentes. Sem operações de áudio ou microfone. Próximo passo é validar o candidato antes do aceite visual.

**Fechamento da primeira fatia.** Base e candidato compilaram em Debug arm64 no macOS 27.0.1. Os três contratos selecionados de identidade, preferências legadas e ícone passaram nas duas árvores. Os renders isolados confirmaram a arte nas três entradas, a leitura de `sig`, a sequência de revelar, abrir e fechar e a rasterização nativa em Retina. A galeria abre Chomp em repouso e permite repetir a animação de repouso e selecionar os movimentos existentes. O checkout dedicado conserva a base `fd97538` e o diff está disponível sem commit. [Comparação clara](/Users/antoniopaesdeandrade/.codex/visualizations/2026/11/06/01a1b182-8424-7522-a5d1-18b2a31980dc/primeira-fatia-chomp/comparacao-claro.png) · [Comparação escura](/Users/antoniopaesdeandrade/.codex/visualizations/2026/11/06/01a1b182-8424-7522-a5d1-18b2a31980dc/primeira-fatia-chomp/comparacao-escuro.png) · [Registro de validação](/Users/antoniopaesdeandrade/.codex/visualizations/2026/11/06/01a1b182-8424-7522-a5d1-18b2a31980dc/primeira-fatia-chomp/validacao.md).

Aguardam aceite visual e conferência no app aberto, incluindo teclado, VoiceOver, recorte físico, troca de monitor e movimento em tempo real. Fast e Complete integrais continuam pendentes. Nenhum áudio ou microfone foi usado nesta rodada. Próximo passo é a revisão das pranchas pela coordenação.

## Prévia interativa para aceite — 06/11/2026

Abrir uma janela de avaliação com as views da primeira fatia, dados isolados e sem áudio ou microfone. A prévia fica fora das fontes do app e mantém a instalação canônica e as preferências de produção. Critério desta rodada é confirmar o lançamento e disponibilizar Início, Galeria e Recorte em claro e escuro.

Prévia compilada e aberta em uma janela nativa em primeiro plano. As abas usam o Início, a galeria de movimentos e o recorte do candidato, com alternância Claro/Escuro e Reduzir Movimento. O recorte está embutido na janela para revisar o destaque e a ação Abrir. A posição no recorte físico e o ciclo do painel fora da janela continuam pendentes. A prévia roda com dados de teste, voz desativada e sem trocar a instalação canônica. O próximo passo é o aceite visual do usuário.

## Família arredondada e movimentos — 06/11/2026

Usuário autorizou continuar os seis companheiros até poder revisar a família e seus movimentos juntos. Trabalhar no checkout dedicado com os rigs compartilhados, variantes estáticas Retina, galeria, apresentação, widget, clima e chat da Ada. Preservar IDs, sequência e tempos aprovados, ausência de áudio ou microfone e pausa por visibilidade. Critério é exercitar o catálogo de poses e os caminhos reais com a mesma família em repouso e em movimento. A entrega visual será única após a validação.

**Validação da família arredondada.** O rig compartilhado integra os seis modelos em todos os 49 movimentos e gera os 12 retratos estáticos Retina. A apresentação, o widget, o ícone e as nove condições de clima usam a nova família. O render isolado conferiu 294 combinações, 27 quadros climáticos e o recorte intencional das cenas de abertura e saída. A compilação final arm64 passou, assim como os 23 testes dirigidos.

O usuário identificou o notebook da Ada voltado para quem via a animação. A geometria agora tem teclado e tela voltados para a personagem, tampa externa e teclas no mesmo espaço de movimento das mãos. O teste da Ada confirmou o lado da tela, a posição das mãos, a volta ao repouso e Reduzir Movimento. A reação ocorre quando a resposta do chat fica pronta. [Prancha](/Users/antoniopaesdeandrade/.codex/visualizations/2026/11/06/01a1b182-8424-7522-a5d1-18b2a31980dc/familia-e-movimentos/familia-claro-escuro.png) · [Registro](/Users/antoniopaesdeandrade/.codex/visualizations/2026/11/06/01a1b182-8424-7522-a5d1-18b2a31980dc/familia-e-movimentos/registro.md).

As verificações foram feitas em render e testes isolados, sem áudio, microfone ou publicação. O recorte físico, o desempenho medido no app de produção e Fast/Complete integrais seguem pendentes.

A cópia de avaliação final HeyChomp Equipe foi compilada e aberta com a janela nativa confirmada. O macOS estava na tela bloqueada, então a janela ficou disponível no Dock. A avaliação reúne Início, Movimentos, Widget, Clima, Abertura e o chat de teste da Ada. Próximo passo é o aceite do usuário na janela, com recorte físico ainda a conferir no app instalado.

## Arte 2D da referência — 06/11/2026

O usuário apontou que o relevo do rig anterior deixou os novos personagens apagados em relação às imagens aprovadas. Substituir os corpos e acessórios visíveis por camadas de ilustração, extraídas da prancha aqui.png. Usar as outras três imagens para leitura de proporções e apresentação. Manter os relógios dos movimentos, a pausa do renderer e o notebook voltado para Ada durante o gesto. Aceite desta rodada é preservar a arte da referência em repouso e no movimento, sem áudio, microfone ou publicação.


O usuário indicou duas capturas da primeira prévia como referência exata para a textura. O retrato original de Chomp, em 1× e 2×, foi recuperado do lote aprovado e inserido no catálogo. Seus pixels também são a fonte das camadas do rig. Para os outros cinco, as camadas vêm da prancha aqui.png e os recortes foram limpos para aparecerem com o mesmo acabamento fosco e sem fundo nos dois temas. As poses mantêm a arte 2D, com desenho de expressão para estados que a referência estática não contém. A compilação arm64 passou. A captura dos 294 movimentos, a revisão da Ada e os testes dirigidos da versão com o retrato recuperado estão em execução.


O último render da tentativa de recorte conferiu 294 pares personagem/movimento e 9 climas com o catálogo do app. A sequência da Ada mostrou os dois olhos em 72/72 quadros. Os 23 testes dirigidos passaram. Essa etapa corrigiu a sobreposição, mas o usuário rejeitou o acabamento dos cinco especialistas na prévia e confirmou o Chomp como padrão.

## Ilustrações individuais dos especialistas — 06/11/2026

Objetivo: desenhar Rita, Ada, Gantt, Elinor e Toni separadamente com o mesmo acabamento do retrato aprovado do Chomp. O retrato original do Chomp é a referência de iluminação, contorno e textura. A prancha define apenas os acessórios e a identidade de cada especialista. Montar cada pose a partir de suas camadas próprias, com a mesma arte em repouso e em movimento. Conferir em escuro e claro, com foco na borda e nas superfícies que mudam durante os gestos. Notebook de Ada orientado para ela, sem áudio, microfone, commit, push ou alterações no checkout compartilhado. Geração individual iniciada, integração e aceite pendentes.


As cinco pranchas independentes do ImageGen foram integradas em ProviderAssets.xcassets, com retratos Retina e camadas por personagem. Cada pose compõe os mesmos corpos e acessórios. Os olhos da Rita foram achatados e deslocados para o lado esquerdo das lentes e o deslocamento do olhar foi limitado à armação. Elinor mantém curvas fechadas e Gantt, Toni e Ada têm suas próprias proporções e posições de olhos. Ada usa uma ilustração do notebook vista por trás da tampa e mãos do mesmo conjunto. O Chomp conserva o PNG aprovado. O catálogo, os efeitos de movimento e o notebook usam luz pintada em vez do relevo gerado pelo motor.

A compilação arm64 e os 23 testes dirigidos passaram. O render com recursos reais verificou 294 pares personagem/movimento, 9 climas e os dois olhos de Ada nos 72 quadros do notebook. As comparações em claro e escuro, os prompts e o vídeo ficam em equipe-ilustrada. A janela HeyChomp Equipe Ilustrada contém as views do app com dados de teste, e o recorte nela é uma prévia embutida. O próximo passo é o aceite visual e a conferência no recorte físico. Mudanças no checkout dedicado, sem commit ou push.


## Integração visual dos personagens — 07/11/2026

Usuário rejeitou a montagem dos olhos de Rita e Elinor, capacete de Gantt e fone de Toni. Os conjuntos anteriores misturavam proporções e perspectivas de peças desenhadas separadamente. A autorização explícita de 07/11 permite usar Astra nesta tarefa, e o usuário pediu que ele assuma o design. A revisão usa personagens completos, com acessórios ajustados ao corpo e sombras de contato desenhadas no mesmo conjunto. O movimento deformará o desenho completo e as regiões dos olhos, preservando a relação física entre os elementos. Chomp e a sequência da Ada continuam como referências desta revisão. Aceite visual pendente. Manter trabalho no checkout dedicado e ausência de áudio, microfone, commit ou push.


Lote de integração: quatro retratos completos gerados e integrados ao catálogo com regiões de olhos e gesto; CompanionRigGeometry deforma a mesma ilustração e CompanionRigActor mantém os tempos existentes. Build arm64 passou; 23 testes dirigidos passaram; o exportador com recursos reais percorreu 294 pares e 9 climas. A inspeção visual detectou resíduos claros no alpha e a piscada de Gantt atingindo a aba do capacete. Correção de transparência está em geração; alcance da deformação reduzido e interpolação suavizada. Não considerar esses renders aprovados. Próximo passo: renderizar as correções, comparar expressões em claro/escuro, alinhar os retratos estáticos ao enquadramento animado e abrir a prévia.


08/11 — A inspeção do lote com deformação facial integral revelou sombra esticada na piscada. O desenho completo agora mantém corpo e acessórios fixos entre si; os olhos vêm do próprio retrato e se movem em malhas locais, sobre bases sem olhos geradas a partir da mesma arte. Máscaras de silhueta geradas removem resíduos do alpha sem alterar a pintura. O comparador dos renders nativos confirmou zero pixels alterados fora das regiões dos olhos nas piscadas de Rita, Gantt, Elinor e Toni. Retratos estáticos dos quatro agora vêm do mesmo render usado em movimento. Build arm64 passou; catálogo e 23 testes anteriores passaram, revalidação final dos últimos gestos em andamento. Próximo passo: finalizar as pranchas claro/escuro, o vídeo e abrir HeyChomp Revisão.


08/11 — HeyChomp Revisão foi aberto e confirmado visualmente em primeiro plano; o usuário testava o card Congelado. O usuário rejeitou também as animações de clima. A captura mostra gelo azul opaco e cachecol construído no estilo antigo sobre o Chomp, destoando dos novos retratos. A tarefa continua com revisão de todas as nove cenas climáticas; a entrega geral ainda não está aceita. Pranchas e vídeo dos personagens estão em equipe-integrada; 23 testes e 294 pares passaram na revisão final dos personagens. Próximo passo: corrigir a integração do clima e revisar as nove condições em movimento.


## Nova direção de movimento — 08/11/2026

O usuário pediu refazer todas as animações para os novos bots, incluindo os cards de clima, antes de qualquer redesign do restante do app. Este lote substitui a coreografia ilustrada em CompanionRigPose/Actor/GreetingRig e WeatherCharacter/WeatherScene: gestos por identidade, antecipação e acomodação suaves, acessórios vinculados ao corpo, textura preservada e olhos estáveis. Manter os 49 identificadores, duração pública, pausa por visibilidade e Reduzir Movimento. Validação prevista: testes de continuidade das poses, render com recursos reais, comparação clara/escura e vídeo dos nove climas. O aceite anterior não cobre este lote. Um único agente ativo, sem delegação, commit, push, áudio ou microfone; checkout compartilhado preservado.


08/11 — A nova coreografia cobre os 49 estados e as seis identidades. Animações ilustradas agora usam envelopes contínuos, movimentos pequenos com intenção e recepção de arquivo ao lado do personagem. O clima usa corpo/cachecol pintados juntos e detalhes 2D, sem camada azul opaca nem objetos 3D antigos; o renderer climático passou para 60 fps, mantendo pausa invisível. Cards claros ganharam texto legível e precipitação restrita à área visual. Primeiro build arm64 passou. Testes de continuidade, exportação nativa e revisão quadro a quadro iniciados; ainda não considerar a estética validada.


09/11 — Retomada autorizada para concluir e abrir a prévia. O lote final de 08/11 não executou: a revisão automática de aprovação ficou indisponível por limite de uso; não houve rejeição técnica ou de segurança do código. Build anterior passou, mas o teste de piscada corrigida e a troca dos indicadores antigos ainda precisavam executar. Retomada aplica três pontos discretos de progresso às ilustrações, evitando os emblemas das identidades antigas, e refaz a validação final.


09/11 — Build e 25 testes dirigidos passaram; render com recursos reais percorreu 294 pares e nove climas, com vídeos e pranchas em movimentos-redesenhados. HeyChomp Movimentos foi aberto e confirmado visualmente na aba Clima/Congelado. O usuário apontou que a revisão perdeu a animação do card por temperatura e os gestos específicos do Chomp. Não considerar o clima concluído/aceito. Próximo lote restaura a dramaturgia do clima (abraçar-se, abanar-se, proteger a cabeça, reagir a precipitação), com mãos pintadas no material novo, variação por temperatura real e atmosfera expressiva. Preservar a prévia em execução; abrir uma revisão separada quando validada.


09/11 — Gestos climáticos recuperados com mãos pintadas a partir do Chomp aprovado, cachecol integrado e seis fases por cena. Frio e calor usam a temperatura e a sensação térmica reais da observação para intensidade; card e personagem compartilham o relógio, inclusive para a reação às trovoadas. Neve acumula na cabeça, frio exala vapor, calor se abana, chuva/granizo protegem a cabeça. Prévia acrescenta apenas um controle de temperatura de teste. Build passou; 28 testes dirigidos passaram, incluindo intensidade, gestos e pausa. Exportação do card inteiro em 180 quadros por condição em execução; ajuste de interpolação ao mudar temperatura aguardando build final.


09/11 — Revisão por temperatura concluída para teste visual: build arm64 final passou e 28 testes em 14 suítes passaram em 7,517 s, incluindo intensidade térmica, gestos e continuidade/pausa. A mudança de temperatura interpola a pose em 0,35 s. Exportação nativa contém 180 quadros do card inteiro para cada uma das nove condições, comparações clara/escura e oito temperaturas de -16°C a 42°C. Artefatos: clima-por-temperatura na pasta de visualizações deste chat; vídeo silencioso de 7,5 s e manifesto. HeyChomp Clima foi compilado/assinado e aberto; UI confirmou -16°C no controle e a troca para Calor/33°C com suor e abano. Janela deixada aberta nessa condição. Os botões Movimentos/Widget/Ada mantêm a revisão anterior dos seis bots. Próximo passo: aceite visual do usuário nessa janela. Dados climáticos são fixtures; serviço real, FPS medido e recorte físico não foram validados. Sem áudio/microfone, instalação sobre o app de produção, commit/push ou alterações no checkout compartilhado. Logs: /private/tmp/heychomp-integrated/build-climate-final.log, test-climate-final.log e team-climate-final.xcresult; prévia em /private/tmp/heychomp-integrated/review/HeyChomp Clima.app.


09/11 — Usuário pediu elevar a qualidade das nove condições e do card ao acabamento do bot; o lote anterior continua sem aceite estético. Nova revisão focada em CompanionWeatherScene/Character: atmosfera pintada em planos com profundidade, chuva com rajadas/impactos, neve com acúmulo, gelo crescendo nas bordas, calor com brilho e convecção e trovoada sincronizada. Corrigir gestos com apoio dos braços no corpo, sem mãos soltas sobre a testa; olhos e textura do Chomp preservados. Usar um agente, manter a prévia anterior aberta, comparar os dois temas e abrir nova revisão após build/testes e vídeo. Sem áudio/microfone/commit/push.


09/11 — Primeiro lote de atmosfera: seis pinturas de nuvem/gelo/neve/sol incorporadas ao catálogo; Canvas redesenhado com profundidade, áreas legíveis suaves, rajadas, respingos, granizo com queda acelerada/quique, gelo nas bordas e neve acumulada. WeatherChoreography coordena ciclo de 12 s, clarões e sustos. Braços usam malhas persistentes texturizadas ligando ombro e mão; corpo mantém pintura aprovada. Build arm64 passou. Próximo: render nativo para verificar shaders, encaixe dos braços, alpha da pintura e legibilidade em claro/escuro; depois testes e prévia. Arte ainda não aceita.


10/11 — Render de nove condições completo em 12 s/cena; inspeção confirmou nuvens pintadas, precipitação e gelo nos dois temas. Encontrado braço comprido demais/iluminado demais na proteção de chuva e abano; raiz aproximada à lateral do corpo conforme a mão sobe, preservando continuidade, e brilho ajustado ao corpo. 29 testes em 14 suítes passaram antes desse ajuste visual. Nova renderização e build final pendentes.


10/11 — Nova revisão pronta para aceite visual. Build arm64 final passou; 29 testes em 14 suítes passaram em 7,274 s (antes do ajuste visual final de comprimento/brilho dos braços). Exportador final com recursos reais percorreu 9 × 288 quadros de card completo, seis fases por gesto, oito temperaturas e claro/escuro, sem erro de shader. Inspeção da versão final verificou braços curtos apoiados no corpo, nuvens/sol pintados, gelo nas bordas, chuva e neve em profundidade e clarão sincronizado. HeyChomp Atmosfera foi compilado, assinado e aberto; janela nativa confirmada, chuva conferida e usuário passou a testar Granizo. Não interferir nos controles durante o teste. Artefatos em clima-atmosfera na pasta de visualizações do chat: comparações clara/escura, vídeo silencioso de 12 s, manifesto e arte-e-prompts.md. Sem commit/push, sem áudio/microfone, sem alteração no checkout compartilhado nem substituição de /Applications/HeyChomp.app. Aceite estético, serviço meteorológico real, FPS medido e recorte físico permanecem pendentes. Próximo passo: receber o retorno do usuário na revisão aberta.


10/11 — Usuário reproduziu quatro defeitos na prévia Atmosfera: braço texturizado lido como segunda mão, gotas antigas em forma de símbolo, três montinhos antigos de neve e ausência do Chomp congelando. Corrigir em CompanionWeatherCharacter: remover a malha duplicada e usar sombra de contato difusa; gotas translúcidas com nascimento, peso, escorrimento e queda; neve aderente ao contorno com chegada dos flocos; congelamento progressivo na pintura, preservando olhos. Manter os cards novos e validar close-ups claros/escuros e sequências completas antes da próxima prévia. Sem áudio/microfone/commit/push ou mudança no checkout compartilhado.


10/11 — Primeira implementação de efeitos de superfície compilou. Render reproduziu erro de alpha nos shaders novos (retângulos nas gotas e branco excedente na neve/gelo); causa: saída de cor sem multiplicação pelo alpha. Corrigida nos quatro efeitos e granulação do gelo reduzida para manter volume da pintura. Teste novo de continuidade encontrou falha de expansão do macro allSatisfy, corrigida separando o valor booleano. Ainda sem nova prévia; render e testes da correção pendentes.


10/11 — Continuação após limite temporário de aprovação: build arm64 passou. Stills corrigidos mostram gotas sem retângulos, neve contínua e corpo congelado com dois olhos. Testes: 30 passaram, um novo teste de pixels falhou porque o alvo hostless não contém Assets.car e renderizava o fallback antigo. Verificação de pixels transferida para o exportador nativo isolado com catálogo real (Tools/WeatherSurfaceQA.swift), com precondição obrigatória de arte carregada; isso evita declarar o fallback como validação dos novos personagens. Reexecutar os 30 contratos e render completo. Prévia nova ainda não aberta.


10/11 — Lote validado: 30 testes em 14 suítes passaram em 7,194 s; build de produção arm64 já passou com o código final dos efeitos. A checagem de pixels com o catálogo real passou: regiões azuladas 250→4648 e pixels creme dos olhos 197→191 em -16°C, de 0 a 10 s. Inspeção da progressão confirmou gelo crescendo de baixo para cima, ambos os olhos presentes e sem duplicação das mãos. Exportação 9×288 quadros e compilação da prévia separada estão em andamento. Aceite artístico e desempenho medido permanecem pendentes.


10/11 — Fechamento da correção de superfície para aceite: build arm64 passou; 30 testes/14 suítes passaram (7,194 s). Exportador persistido em Tools/WeatherSurfaceQA.swift e render-weather-surface.sh executou com Assets.car real, validou gelo 250→4648 pixels/olhos creme 197→191 e percorreu 9×288 quadros, 18 cards claro/escuro, seis fases de cada gesto e oito temperaturas. Inspeção em fundo real conferiu gotas sem retângulos, apenas uma mão por lado com sombra difusa, neve contínua e gelo progressivo. Vídeo de 12 s/24 fps sem faixa de áudio, pranchas e hashes em clima-superficie-corrigida na pasta de visualizações deste chat. HeyChomp Superficie.app compilada/assinada; janela HeyChomp · Água, neve e gelo aberta em Congelado/-16°C, com Repetir animação. AX e captura confirmaram estado e ambos os olhos. A ferramenta levou ~10 min para abrir o app e depois o clique por coordenadas retornou noWindowsAvailable; app consta executando, mas não afirmar foco/primeiro plano nem replay interativo verificado. Nenhuma substituição de /Applications/HeyChomp.app. Próximo passo: aceite visual do usuário na prévia, incluindo replay e mudanças de condição. Fixtures, sem serviço meteorológico real/FPS medido/notch físico. Sem áudio/microfone/commit/push; checkout compartilhado preservado.


10/11 — Aceite explícito do usuário: “tudo validado ta massa pode continuar com tudo que tem que ser feito”. Registrar os seis bots e clima como aceitos visualmente pelo usuário; isso não inventa medição de FPS/hardware. Autorizada a continuação: preparar atualização do app principal preservando assinatura/histórico/Keep Awake e iniciar redesign das telas. Primeira implementação: navegação nativa, Início com equipe aprovada, conversas e hierarquia mais clara; componentes compartilhados em WorkspaceView, CompanionWorkspaceHome e DesignSystem. Preservar arte/coreografia aprovadas. Validar build, catálogo claro/escuro das 16 abas, tamanhos e navegação. Um agente, sem commit/push/áudio/microfone, checkout compartilhado preservado.


10/11 — Build 124 universal da etapa aprovada instalado em /Applications/HeyChomp.app, mesma assinatura/time/requisito; cópia anterior preservada em /private/tmp/heychomp-previous-app.sESL5C/HeyChomp.app. Sessão Keep Awake existente protegida na troca e guard finish concluiu após reabertura. Janela real confirmou seis novos retratos e histórico presente. Catálogo anterior ao redesign gerado em /private/tmp/heychomp-workspace-before-20261110, 32 imagens. Primeiro lote do redesign implementado em WorkspaceView, CompanionWorkspaceHome e DesignSystem: split view/lista nativa, toolbar, equipe sem cartões decorativos/popover por hover, ação de texto principal, histórico em linhas e seções planas. Build/revisão visual pendentes; o redesign ainda não substitui o 124 instalado.


10/11 — Conferência adicional corrigiu a conclusão sobre Keep Awake: abrir via CUA sem o argumento de retomada fez o ciclo normal desativar a sessão (restoreOnLaunch desligado). A sessão original era Sem limite, mantendo tela acordada; restaurada pelo botão Iniciar sem alterar modo/opções, e AX confirmou “Mac e tela permanecem acordados”. Não houve novo prazo/timer. Redesign: primeiro build encontrou tipo UUID incorreto para o ID de conversa (String), corrigido; nova compilação pendente.


10/11 — Novo lembrete do usuário: a animação antiga de onboarding foi retirada. Diagnóstico reproduzido no código: CompanionGreetingRig retornava antecipadamente para ilustrações, usando a saudação curta e ocultando queda/anel/luz. Recuperar a linha do tempo original sobre os novos modelos, com mãos pintadas aprovadas, replay e idioma correto. Redesign 125 compilou; catálogo de 32 abas/temas concluído. A prévia ainda não foi aberta. Próximo: correção, render com recursos reais, testes e prévia nativa.


10/11 — Onboarding: removido desvio que pulava a coreografia original; queda, aceno, halo e anel usam a linha do tempo original e mãos pintadas do Chomp aprovado. Acrescentados replay, idioma da preferência e reinício ao voltar à primeira etapa/reabilitar movimento. Build 125 passou. A tentativa inicial restrita falhou ao iniciar auxiliares SwiftUI; reexecução autorizada passou. QA com catálogo real adicionado em Tools/OnboardingSurfaceQA.swift para verificar abertura, mãos, replay, Reduzir Movimento e 31 s completos. Prévia isolada em recompilação; catálogo das telas usa fallback de navegação e não renderiza alguns botões AppKit (barras amarelas de ImageRenderer), que serão conferidos na janela real.


11/11 — Handoff organizado no início de HANDOFF.md, com checkout, estado do 124, redesign 125, onboarding, validações e quatro skills registradas. Build 125 passou; QA com Assets.car passou (373 quadros, replay e movimento reduzido), 19 testes em 9 suítes passaram. Prévia compilada, não aberta; comparações e pranchas copiadas à pasta de visualizações handoff-design-2026-11-11, fontes temporárias de prévia preservadas em HeyChomp/Design/Workflow/handoff-design-2026-11-11. Falha nova: .git aponta para metadados incompletos em /private/tmp, git status/rev-parse não funcionam. Próximo: preservar arquivos locais e diagnosticar Git sem reset nem sobrescrever outros checkouts; depois testar prévia, abrir para usuário e continuar redesign. Sem áudio/microfone/commit/push.


12/11 — Git resolvido a pedido do usuário (Claude). Causa: `.git` apontava para metadados de worktree incompletos em /private/tmp (sem HEAD/gitdir/commondir; banco de objetos parcial, faltava a árvore 194e092 do commit-base); o repositório principal em ~/Documents/ChatGPT/MyDude está no iCloud com HEAD/config `dataless` e o Git trava. Backup tar da pasta inteira feito antes. Novo repositório próprio nesta pasta, histórico obtido por fetch de AntonioPaess/HeyChomp (sem push), branch `design/heychomp-redesign-2026-11-11` sobre fd97538 e commit `bd218da` com 71 arquivos (bots, clima, onboarding, redesign, recursos, QA e documentos). Arquivos de trabalho conferidos idênticos ao backup. Cópia de trabalho em CRLF, índice em LF: manter core.autocrlf=true global. Nenhum build/teste rodado nesta etapa. Próximo: abrir a prévia isolada (onboarding e Início) em claro/escuro, conferir as 16 abas na janela real e continuar o redesign. Push só com pedido do usuário.


12/11 — Prévia aberta para o usuário (app separado com.sieghart.workspace-review, dados fictícios; o app real segue no 124). Crash ao pedir acesso ao Calendário: stub IsolatedCalendarReader em Tests/PlatformFixtures.swift chamava preconditionFailure; agora lança CocoaError(.userCancelled) (K22). Prévia não recompilada. Usuário apontou para o redesign: rótulo “Tema” quebrado na vertical (ReviewWorkspace.swift, Picker com frame de 140) e “Edge snapping is off.” em inglês (DesktopController.snapStatus) — K23. Sem build/testes nesta etapa. Próximo: recompilar a prévia, colher a opinião do usuário sobre Início/navegação/onboarding e seguir o redesign.


12/11 (tarde) — Passos 1 e 2 do fechamento da branch de design (Claude). K23 corrigido: seletor Tema sem rótulo visível (acessibilidade preservada); DesktopToolsView localiza status, disposições e clique do Dock; 121 traduções pt-BR novas (janelas, onboarding, Calendário, Arquivos, limites de IA). build-review.sh agora usa caminhos relativos ao repositório, cache próprio e copia as traduções da fonte (o bundle de origem tinha lproj vazios). Prévia recompilada e aberta via LaunchServices. Conferência sem interface (sem controle de tela nesta sessão): pedido de Calendário termina sem crash (K22), barra do Tema e ferramenta de janelas renderizadas em pt-BR/en, --render-onboarding passou (373 quadros, replay, Reduzir Movimento). Não conferidos: clique real na prévia, voltar/idioma do onboarding na janela, suíte de testes completa. Pendências em K22/K23. Sem commit/push nesta etapa.


12/11 (noite) — Continuação do redesign (Claude). Removida a Home antiga sem uso (`overview` e `quickCard` em WorkspaceView; a revisão de ação de tela continua na ilha). Fontes fixas do Início passaram para `WorkspaceTypography.hero` e `.footnote` (mesmos tamanhos). Status do Calendário traduzidos via `calendarStatusText` (27 entradas pt-BR, incluindo a recusa de acesso). Build Debug arm64 do app passou; `HeyChomp-Checks` passou 522 testes em 136 suítes. Prévia recompilada e reaberta; verificador sem interface confirmou Calendário sem crash e status em português. Nada instalado em /Applications. Pendentes: interpolados da ferramenta de janelas/limites de IA, textos fixos em português, opinião do usuário sobre Início/navegação/onboarding e redesign das outras 15 abas. Sem commit nesta etapa.


12/11 (noite) — Redesign de identidade (Claude). Usuário acha app, widget e Início genéricos (“cara de IA/GPT”); quer referência Apple/Things 3, animações suaves, comportamento estilo HeyClicky e companheiro no notch. Auditoria com apple-design e macos-golden-gate-design. Conselho de 5 conselheiros + juiz (scratchpad council-heychomp-design/session.md): primitivo único “aviso” (quem notou, evidência, uma ação, dispensar) em todas as superfícies; companheiro perto do cursor em qualquer tela e notch como variante; janela Hoje/Conversas/Equipe/Biblioteca/Ferramentas; widget mostra estado com Parar/Estender; cromo com cores do sistema, menta do Chomp como único acento, Rita/Ada/Toni com matizes distintos; primeiro ciclo real: aviso “levantar” da Rita. Arena --quick (16) sobre sistema visual/paleta iniciada no scratchpad (.arena, seed 435685); 6 propostas prontas e parada pelo limite de 5 h da API (volta às 3h50). Retomar com bracket.py next. Lote anterior (Home antiga removida, tipografia, Calendário traduzido; 522 testes ok) segue sem commit, aguardando ok do usuário.


13/11 — Arena de sistema visual concluída (16 propostas, 4 rodadas; campeã a012, final 82 a 79,5 sobre a009). Especificação salva sem commit em HeyChomp/Design/Workflow/handoff-design-2026-11-11/visual-system-v5-arena-2026-11-13.md (tokens de cor claro/escuro com contraste, 6 cores de personagens, acento menta, tipografia, espaçamento, movimento, wireframes de Hoje, aviso em 4 tamanhos, popover, companheiro e ilha). Nada implementado; aguardando aprovação do usuário. Pontos de decisão: tirar o lilás e o fundo #12141A; configurações dentro da janela (Ferramentas > Ajustes); janela em 4 páginas + Ferramentas; atalho padrão ⌃⌥Espaço. Lote anterior (Home antiga removida, fontes, Calendário traduzido) segue sem commit.


13/11 (noite) — Implementação do sistema visual v5, etapas 1 a 4 (Claude, com aprovação do usuário). Tokens: DesignSystem.swift troca lilás/#12141A por menta (#00945F claro, #3EDC9A escuro), fundo/superfície/separador/metadados neutros, cores dos 6 agentes em CompanionStyle.agent(_), tipografia do sistema sem arredondada, raios 8, botão e interruptor próprios (spring 0.18, contorno nos desligados). Novo AvatarView (disco neutro + borda 1 pt + anel do agente por fora quando fala). Lateral: Hoje, Conversas, Equipe (página nova), Biblioteca + grupo recolhido Ferramentas (⌘1–4; seleção neutra desenhada por nós). Hoje reescrito: cabeçalho com data, lista de conversas com barrinha do especialista, sem pergunta gigante nem grade de equipe. Build ok e 522 testes em 136 suítes passaram; prévia recompilada e reaberta. Pendências do spec: Ajustes unificado (Ativação/Aparência/Widget ainda são páginas em Ferramentas), popover da barra de menus como estado com Estender/Parar, companheiro perto do cursor, ilha com avisos, digitar-para-conversar por NSEvent, Aumentar Contraste, avisos reais da Rita. Sem commit.


13/11 (noite, 2) — Sistema visual v5, segundo lote (Claude). Widget da barra de menus refeito: “Em andamento” com Keep Awake (tempo, barra menta, Estender 30 min, Parar) e timer da Rita; ferramentas num menu; formulário fica na janela. Hoje ganhou a mesma seção “Em andamento”, coluna de 720 pt e avatares de 28 pt. Ajustes unificado (Ativação + Aparência + Widget) em Ferramentas, ⌘, abre a página. Onboarding com cabeçalho centralizado, sem cartão, um só botão menta; cor de agente deixou de ser usada em texto na apresentação. Interruptor com contorno corrigido. +23 traduções. Prévia ganhou --render-surfaces (onboarding, popover, Ajustes, Equipe em claro/escuro via NSHostingView). Build e 522 testes passaram. Pendentes: companheiro perto do cursor, ilha com avisos, digitar-para-conversar, Aumentar Contraste, avisos reais da Rita, cena 3D do onboarding não aparece em captura estática (conferir na janela). Sem commit.


13/11 (noite, 3) — Pedido do usuário: equipe mais exposta, Chomp no topo da lateral, companheiro e ilha (Claude). Hoje ganhou faixa “Sua equipe” com 6 cartões grandes (personagem 64 pt, anima no hover/foco, ponto na cor do agente quando trabalha) que abrem a conversa. Equipe virou grade de cartões grandes (96 pt) com descrição e “Conversar com …”. Lateral real ganhou cabeçalho com o Chomp. Ilha: sem fontes arredondadas, sobrelinha sem caixa alta, “Encerrar conversa” sem verde; agentes trabalhando aparecem como mini-personagens com anel na ilha compacta e como linha “Ada, Toni trabalhando” no companheiro. --render-surfaces agora inclui Hoje e ilha. Build e 522 testes ok. Não feito: companheiro seguindo o cursor (hoje fica no topo da tela, com ou sem notch), avisos reais, digitar-para-conversar, Aumentar Contraste. Sem commit.


13/11 (noite, 4) — Feedback do usuário: ilha sem identidade, Equipe como seletor de game, onboarding no layout da imagem enviada, e fazer os pendentes (Claude). Ilha: luz menta subindo da borda inferior (respira quando o Chomp escuta ou um agente trabalha), equipe de pé sobre a borda sem a barra cinza, Chomp pendurado embaixo da ilha nas outras páginas, botões laterais com contorno menta, ilha fechada mostra o brilho do Chomp no lugar de “Abrir”. Equipe: palco com personagem de 210 pt e luz na cor do agente, nome grande, apresentação em primeira pessoa digitada, habilidades e o que nota; seletor com 6 cartões (passar o mouse ou setas trocam, Return conversa). Onboarding passo 3: equipe reunida à esquerda, título e cartões de opção com ícone à direita, “3 de 3”, “Começar a usar o Chomp”. Rita: RitaStandNudges (NotchWidgetViewModel.swift) lê o tempo ocioso do sistema; após 50 min sem pausa de 5 min mostra “Você está sentado há N min” com Levantar/Depois no Hoje, widget, ilha (fechada e aberta); abre a ilha uma vez por período; ajustes de ligar/minutos em Ajustes. Digitar para conversar: monitor local de teclado abre conversa com o Chomp com o texto digitado (composer agora mantém o cursor no fim). Aumentar Contraste: menta, texto secundário e contorno de controles com variantes. Companheiro abre na tela onde está o cursor (opção em Ajustes). Build e 522 testes ok. Limites: não é um painel flutuando ao lado do cursor, e sim o topo da tela ativa; captura estática não mostra a ilha fechada nem animações. Sem commit.


13/11 (noite, 5) — Feedback: onboarding com personagens altos, Biblioteca feia, ilha sem diferença visível (Claude). Commit 7220a98 com o sistema visual v5. Onboarding passo 3: equipe maior e mais baixa, alinhada ao texto. Biblioteca refeita: abas nativas (Resultados, Prateleira, Downloads, Utilitários), estado vazio centrado com o Toni, linhas estilo Finder com ícone real do arquivo e ações no hover/menu de contexto, área de soltar neutra, sem cabeçalho em caixa alta; notificações de arquivos foram para Ajustes. Ilha: botões laterais em formato de pedrinha (silhueta do Chomp) com textura de massinha, brilho de massinha no fundo, Chomp da ilha fechada pisca e olha para o lado do cursor. Prévia ganhou menu “Ilha” na barra inferior (aberta, com aviso da Rita, fechada) que abre um painel real no topo da tela. Build e 522 testes ok.


13/11 (noite, 6) — Feedback: faixa dura entre preto e verde na ilha, tela de Conversas antiga, animação própria por personagem (Claude). Ilha: brilho refeito com gradiente elíptico contínuo no painel inteiro (sem camadas recortadas), forte só na página do companheiro e discreto nas páginas de ferramentas. Conversas: tema do chat trocou o índigo/violeta por menta, sem fontes arredondadas; balão do usuário menta com texto escuro; botão enviar menta; avatar grande do personagem no cabeçalho com animação própria (PersonaChatMotion: cumprimento ao abrir, pensando enquanto responde, reação ao terminar — ex. Toni dança, Rita pisca, Elinor boceja); conversa vazia mostra o personagem grande, a apresentação dele e 3 sugestões que preenchem o campo; “Acompanhar” virou ícone discreto; seletor de conversa com ponto na cor do agente. Prévia: menu Ilha ganhou “Widget da barra de menus” (o print do usuário era do app instalado 124, que tem o widget antigo). Captura estática não mostra personagens animados (SceneKit). Build e 522 testes ok. Sem commit.


13/11 (noite, 7) — Commit 4db0d98. Foco no que faltava (Claude): prévia ganhou --render-tools (todas as páginas de Ferramentas). Removidas 24 fontes arredondadas, cabeçalhos em caixa alta (Toni/Gantt/Prévia/Seu companheiro) e lavagens menta de seleção no app inteiro. Páginas de ferramenta ganharam cabeçalho com o personagem responsável (Timers–Rita; Área de transferência e Áudio–Toni; Sistema, Keep Awake, Janelas, Tela e energia–Elinor; Uso de IA–Ada; Ajustes–Chomp) com “Com a Rita” e marcador na cor. Onboarding: passo 1 com título grande, chegada da equipe em largura total e três promessas com ícone; passo 2 com título grande alinhado à esquerda; rótulos “Especialista” sem cor de agente; frase do Chomp traduzida. Pendentes conhecidos: textos interpolados em inglês no Sistema (Measuring…, Thermal state, Updated…) e nos limites de IA; animação da Ada com notebook (aguardando decisão). Build e 522 testes ok. Sem commit.


13/11 (noite, 8) — Onboarding no estilo HeyClicky (aprender fazendo) e grupo Ferramentas (Claude). Onboarding virou 4 missões com faixa de progresso marcada: 1 Diga oi (chegada da equipe + campo para escrever oi; Chomp responde com aceno), 2 Conheça a equipe (seletor de personagem, sem botão de conversa), 3 Me chame de qualquer lugar (botão que abre a ilha real via notch.show(); Chomp pisca/fica orgulhoso), 4 Suas ferramentas. Botão vira “Pular” enquanto a missão não foi feita. OnboardingViewModel aceita passo 0–3. Grupo Ferramentas e aba da Biblioteca usavam @SceneStorage, que não funciona fora de uma Scene (prévia): trocado por @AppStorage, agora abre. Build e 522 testes ok. Sem commit.


16/11 — Inspirado no mock do usuário (Claude). /private/tmp foi limpo: app e prévia recompilados (SOURCE_BUNDLE no DerivedData do scratchpad); build-review.sh agora falha com “error:” visível se faltar o bundle. Ilha fechada: o notch é o corpo do Chomp — só olhos claros (piscam, olham para o cursor, apertam no hover) e o brilho menta. Ilha aberta: botões laterais flutuantes removidos; ações rápidas viraram ícones no cabeçalho do painel. Widget da barra de menus em formato de menu (Chomp, Timers, Todas as ferramentas expansível, Conversar, Abrir, Sair; aviso e Em andamento no topo quando existem). Personagem sentado na borda dos cartões (.perched): Rita no aviso, Elinor no Keep Awake, Rita no timer, e o especialista sobe no campo da conversa enquanto responde. Testes: 522 ok; G16.10 (FileReception, processo filho com prazo) falhou uma vez por tempo e passou em duas novas execuções — instável, sem relação com o design. Sem commit.

## 2026-11-16 — Ilha: pedrinhas de volta e queixo do Chomp
- Botões laterais em formato de pedrinha voltaram (até 6), cada um com o brilho da cor do personagem dono da ferramenta; railStrip no cabeçalho removido.
- Olhos do Chomp espiam numa aba preta sob o lábio inferior do painel (substitui o Chomp pendurado; toque volta à página do Chomp).
- Fundo escuro do painel virou "tinta Chomp" (preto com leve menta).
- Prévia: modo "Ilha fechada" inicia timer de foco de 25 min, pois a ilha compacta só existe com atividade.
- Build Debug ok; 522 testes passando. Sem commit (aguardando aprovação).
- Conteúdo do widget reorganizado: cabeçalho mostra a data (sem "Chomp" repetido); Chomp fala num balão; Falar e Foco viram pílulas (Foco abre Timers); aviso da Rita virou balão da Rita (RitaNudgeRow bubble:). Testes 522 ok. Sem commit.
- Ilha fechada: só aparece com atividade (timer/IA/voz); em repouso nada aparece no notch, por desenho.
- Personagem espiando (PeekingCharacter): cabeça acima da borda, mãozinhas na borda, risquinhos na cor do agente; `.perched` agora usa esse estilo em app, menu e ilha (padrão 48 pt). Rita sai da fileira da equipe quando está avisando e espia o cartão dela; avatar duplicado removido do cartão do app.
- Prévia: menu Ilha > "Galeria: ilha fechada e clima" (repouso, Rita, foco, IA trabalhando + 3 climas, com contorno da câmera). Hook `presentCompactForPreview()` no NotchWidgetViewModel só para prévia/QA. Galeria compilada, ainda não conferida visualmente por mim. Voz não incluída. Testes 522 ok. Sem commit.


16/11 — Pedido novo: desenhar os seis bots espiando sobre a borda de um card, com duas mãos apoiadas, conforme duas capturas enviadas; desenho prioritário, hover opcional. Usuário autorizou explicitamente Astra para este pedido, sobrepondo a restrição anterior apenas neste escopo; sem delegação. Gerar prancha visual com imagegen, preservando identidades e sem modificar a implementação PeekingCharacter nem alterações de outros trabalhos. Próximo: conferir a arte, guardar o resultado e apresentar; integração/hover não devem ser declarados prontos.


16/11 — Prancha dos seis bots na borda concluída e apresentada, em HeyChomp/Design/Concepts/peeking-team-2026-11-16/equipe-na-borda.png. Revisão visual corrigiu os olhos de Elinor para U. Skill imagegen, duas gerações (criação + correção localizada). Desenho aguardando avaliação; não integrado ao app, sem animação nova nem assets individuais. Nenhuma alteração no código/arte já existente. Próximo, se solicitado: preparar recursos individuais e integrar a pose nos cards; hover opcional.


16/11 — Pedido de exportação individual concluído: seis PNGs RGBA 1536×1024 gerados separadamente com imagegen, em Design/Concepts/peeking-team-2026-11-16/individuais, nomes Chomp/Rita/Ada/Gantt/Elinor/Toni. Canal alpha verificado nos seis; originais preservados. ZIP bots-sem-fundo.zip contém imagens, instruções e validação. Arte em camada única com efeitos suaves semitransparentes; sem rig/animação ou integração no app.
- PNGs do usuário (Design/Concepts/peeking-team-2026-11-16/bots-sem-fundo) normalizados em Peek-<persona>.imageset (480×340 @2x, borda na linha 250, corpo 330 px) em ProviderAssets.xcassets; PeekingCharacter agora desenha esses assets em vez de recortar o personagem 3D. Testes 522 ok. Sem commit.

## 2026-11-16 (noite) — onboarding centralizado e equipe com status
- Onboarding: passos centralizados, ScrollView na largura toda (brilhos não cortam), missão 1 pergunta o nome após a chegada da equipe (AppStorage companion.userName) e responde "Prazer, <nome>!".
- Widget: fileira da equipe com status ao vivo (Ada IA/Livre, Gantt próxima reunião, Elinor estado térmico, Toni estante, Rita foco) em uma linha.
- Espiando: card de clima (Chomp), Keep Awake (Elinor) e Timers (Rita); cabeçalho dessas páginas sem retrato duplicado.
- Traduções: Medindo…, Estado térmico, Atualizado, Modelos/Projetos, dicas do gráfico de IA, conflito de arquivos.
- Galeria: estado "Ouvindo" via ActivationController.previewListening (só prévia, sem microfone).
- Pendente: design interno das páginas de ferramentas (Janelas, Uso de IA, Áudio, Sistema, Timers); decisões (animação Ada laptop, oi falado, Chomp no cursor); instalar/push/PR só com pedido. Testes 522 ok. Sem commit.
- Ajustes (noite 2): cartão da Rita no widget sem espaço extra (equipe não desce para a borda verde); chegada do onboarding com bordas esmaecidas (sem retângulo) e centralizada em 600 pt; páginas de ferramentas com cartão de cabeçalho e dono espiando (ToolPageHeading); estados vazios com OwnerSays (balão do dono) em Janelas e Uso de IA. Snapshot de Keep Awake sai deslocado no --render-tools (não conferido ao vivo). Sem commit.
- Papéis corrigidos (pedido do usuário 16/11): Chomp orquestrador e dono das ferramentas do Mac; Rita foco e saúde (Apple Saúde em breve); Ada código; Gantt agenda + diário (bullet journal), e-mail em breve; Elinor só finanças (Apple Pay em breve; hoje custos de IA); Toni como está. Ajustados textos da equipe, apresentação, sugestões do chat, donos das páginas, pedrinhas e legenda da equipe no widget. Roteamento da IA (CompanionSpecialists: comunicação→Toni) não alterado. Testes 522 ok. Sem commit.
- Ferramentas por dentro: Janelas reorganizada (busca + Atualizar em pílula, permissões em menu, lista de janelas com seleção, disposições com desenho da tela, grupos Comportamento e Dock); componentes ToolGroup e ToolToggleRow no DesignSystem; Uso de IA com período em cápsula e estado vazio da Ada no lugar de gráficos vazios; Áudio > Dispositivos em grupos; Sistema com estado térmico e discos vazios no balão do Chomp. --render-tools agora renderiza 2400 pt de altura (o Keep Awake em branco era do snapshot, a página está ok). Testes rodados. Sem commit.
- 17/11 — Chomp segue o mouse (Claude): `PointerGazeTracker` + `FollowingPointer` (CompanionArrival.swift) leem `NSEvent.mouseLocation` a 30 Hz só com o personagem visível (sem permissão de Acessibilidade), suavizam o olhar e voltam ao repouso após 4 s parado. Aplicado ao Chomp do widget (hover continua mais fino), à chegada e às missões 1 e 3 do onboarding. CompanionRenderer não pausa animação concluída enquanto o olhar segue o cursor. Testes G12.08/G12.09; 524 testes ok; prévia reaberta. Sem commit. Sessão separada iniciada para o design mobile (iPhone + widgets).
- 17/11 — Chomp ao lado do cursor (Claude): `CursorCompanion` em IslandPanels.swift — painel de 44 pt, não ativa, ignora cliques, nível statusBar, todos os Spaces (não entra em apps em tela cheia). Segue o cursor com atraso suave, vai para a esquerda na borda direita, some sob a ilha (faixa de 70 pt no topo) e cochila após 8 s parado. Chave "Chomp ao lado do cursor" em Ajustes > Companheiro (`appearance.cursorCompanion`, ligada por padrão; só depois do onboarding). Prévia mostra o painel na janela ao vivo. Teste G12.10; 525 testes ok; painel confirmado na tela pela lista de janelas (captura de tela não permitida). Sem commit.
- 17/11 — Feedback: Chomp inteiro no cursor ficou grande e destoa; usuário escolheu a faísca menta (Claude). `CursorCompanion` agora desenha só a faísca da ilha (14 pt num painel de 30 pt): segue o cursor, fica translúcida após 8 s parado, pulsa e gira enquanto o Chomp ouve/pensa/trabalha (`activation.companionVoicePhase`). Ajuste renomeado "Faísca ao lado do cursor". Ideia do usuário: a faísca é a ponta da caneta para desenhar e circular uma área da tela para análise — ainda não implementado. 525 testes ok; painel confirmado na tela. Sem commit.
- 17/11 — Padrão do app iOS (branch claude/heychomp-mobile-design-b7c10c, `HeyChomp/iOS/`) trazido ao Mac, primeiro lote (Claude). DesignSystem: HeyCardSurface/heyCard (raio 18, sombra só no claro), AgentDisc (rosto em disco com brilho da cor do agente), AgentRingAvatar (anel + ponto de status), StatusPill, AskChompBar, TypingDot. Hoje: "Boa tarde, <nome>" (companion.userName), fileira da equipe com status, barra "Pergunte ao Chomp" com microfone, sugestão do Chomp com dados reais (foco ativo ou próximo evento → Iniciar foco), cartão Hoje do Gantt (eventos do dia, "em 1h20"), conversas em cartão com "Ver todas". Equipe: grade 3×2 de cartões com gradiente da cor do agente + tela do agente ao lado (disco, nome, apresentação, status, Conversar, "O que X faz"). PeekingCharacter sem animação já aparece (antes podia ficar invisível). Prévia: capturas "today" e "team-still" sem animação. 525 testes ok. Próximos: Conversas (lista com avatares empilhados), páginas por agente (Rita foco com anel, Gantt agenda/diário, Elinor finanças, Ada projetos, Toni área de transferência), cartões de repasse no chat. Sem commit.
- 17/11 — Pedido: estilo do iOS em TODAS as abas e menos espaço em branco (Claude). companionCard no workspace virou cartão arredondado (HeyCardSurface, raio 18) em vez de linhas soltas — vale para todas as ferramentas e Ajustes. ToolPageHeading virou o cabeçalho de agente do iOS (disco do dono + gradiente da cor + "Com o X"); Agenda, Captura e Biblioteca também ganharam (cabeçalhos internos repetidos só aparecem no compacto/ilha). Hoje em duas colunas (principal: aviso da Rita, sugestão do Chomp, conversas; lateral: agenda do Gantt, "Equipe trabalhando" com blocos Foco/Próximo, rotinas), equipe ao lado da saudação; todas as páginas na largura de 1080. sectionGap 16, título 24. 525 testes ok. Pendentes: Conversas (lista/chat no estilo iOS), onboarding com botões cápsula, página Uso de IA esticada na captura de 2400 pt. Sem commit.
- 17/11 — Conversas e onboarding no estilo iOS (Claude). Conversas no workspace virou dois painéis (`WorkspaceConversations` em AgentRoomView.swift): lista em cartão com busca, nova conversa, ajustes (modelo/GitHub), linhas com rostos empilhados (Chomp + especialista), título, prévia, hora, fixar/arquivar; à direita a conversa aberta em cartão. A ilha continua usando AgentRoomView. Onboarding: botões em cápsula (`CapsuleActionStyle`), menta no passo principal e neutro em Voltar/Pular. 525 testes ok. Sem commit.
- 17/11 — Organização inspirada no Vorssaint (README do vorssaint/vorssaint-utils: painéis System/Controls/Utilities e janela de Ajustes) com a nossa paleta (Claude). Barra lateral (a nativa, NavigationSplitView, e a da prévia): busca no topo, grupos nomeados "Seu espaço / Dia e foco / Arquivos / Este Mac / Geral" sem gaveta "Ferramentas" recolhida, ícones na cor do dono, item selecionado preenchido em menta; ⌘1–4 só nos lugares. Cabeçalho de ferramenta compacto numa linha (disco 44, título 19, "Com o X" à direita). Ferramentas numa coluna focada de 760 pt (toolWidth); lugares seguem 1080. ToolGroup: rótulo em versalete acima de um cartão. Hoje mantém duas colunas a partir de ~700 pt (principal 400+, lateral 280). Prévia renderiza em 1000 pt (tamanho padrão da janela). Testes: 525 ok com a prévia fechada; com a prévia aberta, G16.08 (OCR da Captura) estourou 60 s duas vezes — prévia parada usa ~7% de CPU; investigar se a faísca/olhar a 60 Hz pesa. Sem commit.
- 17/11 — Barra lateral por agente + painel de cada agente (Claude). Pedido do usuário: agrupar as abas por responsável. AppSection ganhou chompBoard/ritaBoard/adaBoard/ganttBoard/elinorBoard/toniBoard e `teamGroups`; a barra (nativa e da prévia) mostra "Seu espaço" (Hoje, Conversas, Equipe) e um grupo por agente com cabeçalho clicável (avatar pequeno, nome, área) que abre o painel, seguido das abas dele: Chomp (Janelas, Tela e energia, Keep Awake, Sistema, Ajustes), Rita (Timers), Gantt (Agenda), Ada (Uso de IA), Elinor (só painel), Toni (Biblioteca, Captura, Área de transferência, Áudio). Painéis (`AgentBoard` em CompanionWorkspaceHome.swift), só dados reais, o resto "Em breve": Chomp (equipe agora, em andamento, ferramentas do Mac — refs Vorssaint/herdr), Rita (anel de foco + arco do dia + aviso para levantar; Apple Saúde em breve — refs Endel/Lumy), Gantt (faixa da semana, linha do tempo de hoje, lembretes estilo Things; diário em breve — refs Fantastical/Structured/Things), Ada (terminal de trabalho de IA + conversas de código — refs Warp/Zed), Elinor (custos de IA do mês + barras por provedor; Apple Pay e orçamento em breve — ref Copilot Money), Toni (contagens, copiados, prateleira, páginas). Referências usadas pelo padrão conhecido desses apps; os sites não foram abertos nesta sessão (só o README do Vorssaint).
- 17/11 — Investigação do OCR lento (G16.08): em processo novo, a 1ª leitura do Vision às vezes leva ~46 s (2 vezes em 29 rodadas, ambas com a prévia aberta e a faísca ligada); 0 em 10 com a prévia fechada, 0 em 5 com a prévia sem faísca (`--no-cursor-companion`), 0 em 6 com uma janela movendo a 60 Hz (programa à parte). Não comprovado que a faísca cause; o tempo fixo de ~46 s sugere espera de serviço do sistema. Próximo passo se repetir: rodar com a faísca desligada no app e coletar `log` do sistema durante uma travada.
- 17/11 — Visual em vidro + painéis completos (Claude). WorkspaceBackdrop agora tem brilhos radiais suaves (menta, Toni, Elinor) atrás das páginas (opaco com "Reduzir transparência"); HeyCardSurface virou vidro (glassEffect no macOS 26, material antes) com borda clara no topo e sombra. Elinor: banner "Dados de exemplo" + patrimônio com gráfico de 30 dias, receita/gastos/economia/investido, gastos por categoria (rosca + orçamento), fluxo de caixa 6 meses, cartões (Nubank/Itaú de exemplo com fatura e limite), investimentos (alocação + rendimento), transações recentes e custos de IA reais. Rita: foco real (anel + iniciar/pausar), anéis de atividade (exemplo), arco do dia + aviso para levantar (reais), passos/sono/batimento/mindfulness, gráficos de passos 7 dias, sono 7 noites, batimentos hoje e humor 7 dias (exemplo, banner). Chomp virou central de comando (não repete Hoje): pedidos na semana, repassados, rodando, rotinas; gráfico "quem cuidou do quê"; repasses Chomp→agente; em andamento; rotinas; permissões (Acessibilidade, Gravação de tela, Agenda, Microfone, só leitura de status) com quem usa; Este Mac. Swift Charts importado em CompanionWorkspaceHome.swift. 525 testes ok. Sem commit. Dados de exemplo precisam sair quando banco/Apple Pay/Apple Saúde forem conectados.
- 17/11 — Revisão geral (Claude), após commit b03fb6a. Ajustes travando: cartões usavam glassEffect/material em dezenas de cartões; HeyCardSurface agora é um preenchimento fosco sem blur ao vivo (Liquid Glass ao vivo só no cabeçalho das páginas, `liveGlass: true`), sombra menor. Ajustes dividido em seções (Geral, Chomp e voz, Aparência, Widget, Mouse e teclado, Avisos; `settings.tab`), só a aberta é desenhada; saíram a galeria da equipe, o cartão de prévia do Chomp e o cartão "Dynamic Island / Editar layout" (botão apontava para a própria página). "Rever apresentação" saiu da barra lateral (sobrepunha o grupo do Toni) e foi para Ajustes > Geral. Sistema e Tela e energia mostram todas as partes de uma vez na janela (histórico + discos; telas + repouso), abas só na ilha/menu (compact). Keep Awake ganhou durações rápidas (15 min–4 h); abrir "Condições e retomada" automaticamente deixava a página vazia na captura — removido, investigar se expandir à mão também quebra. Ilha: legenda da Elinor encurtada ("Sem gastos"); widget e menu superior conferidos nas capturas (coerentes). 525 testes ok.
- 17/11 — Bug da ilha (relato do usuário): ao passar o mouse, o Chomp trocava o retrato PNG pela cena 3D (animação .cursor) e a troca era visível; com o olhar seguindo o mouse isso acontecia o tempo todo. CompanionCharacter não troca mais para .cursor por causa do olhar: em repouso o próprio retrato se inclina e desliza levemente para o cursor (mola 0,35 s). Animações explícitas (oi, piscada, voz) seguem na cena 3D. 525 testes ok. Conferir na prévia ao vivo. Sem commit.
- 17/11 — Páginas da ilha no design novo (relato do usuário: Áudio, Área de transferência, Timers e "Suas ferramentas" ainda no estilo antigo). Cabeçalho das páginas da ilha com o avatar do dono + título + "Com o X" (`pageOwner`); conteúdo das ferramentas em cartão (`islandCard()`); grade de ferramentas com bloco de ícone na cor do dono, degradê da cor e avatar do dono no canto (`IslandToolAction.owner`); subtítulos da grade traduzidos (13 chaves). Barra lateral: a busca usava `.searchable(placement: .sidebar)` e ficava por cima de "Hoje"; virou um campo próprio na primeira linha da lista. Prévia: capturas island-tools/audio/clipboard/timer em --render-surfaces. 525 testes ok. Sem commit.
- 17/11 — Commit `a3c059d` (páginas da ilha e busca da barra lateral) a pedido do usuário, e handoff atualizado no topo de `HANDOFF.md` (onde está, como compilar, o que foi feito, o que falta). Branch com 5 commits à frente do GitHub, sem push. PR #12 (Mac) e #13 (iPhone) abertos. Próximo: aceite do usuário na prévia, e push e atualização do PR só com pedido.
- 17/11 (noite) — Páginas da ilha sem espaço vazio + revisão de performance (Claude). Uso de IA: cartões direto na ilha (sem cartão em volta), "Abrir conversas" no cabeçalho de "Agora", "Agora" sem altura fixa, Codex desconectado em linha, gráficos vazios trocados pela fala da Ada, grade de 13 semanas só com histórico, períodos traduzidos; cartões de resumo 150 pt na janela. Áudio: sem apps tocando vira linha de volume principal horizontal (HorizontalAudioSlider) + aviso, e a ilha cai de 460 para 380 pt. Área de transferência: histórico desligado e vazio vira uma linha com "Ativar histórico" (sem busca/filtros inúteis) e a ilha cai de 480 para 228 pt; filtro "Image" → "Imagens". Performance: setVolume agora é otimista e o snapshot completo do CoreAudio é agrupado (250 ms) em vez de rodar a cada tique do arrasto na thread principal; última leitura dos limites do Codex guardada em UserDefaults e mostrada na abertura; SkeletonLines (DesignSystem) no lugar de "Lendo…" (Codex, Claude, lista de conversas); haptic levelChange nos sliders em 0%/100%. Tentativa de adiar a gravação dos ganhos por app desfeita (G10.04 exige gravação imediata). Revisão sem mudança: sem JSON grande enviado (corpos pequenos ao GitHub/localhost; respostas já vêm com gzip pelo URLSession); nada grava linha a linha (SQLite só leitura; históricos gravados por turno em arquivo atômico); zero pacotes externos; app local, rede só para clima, voz Edge (com fallback), pesquisa, GitHub e preços. Pendentes: setGain ainda relê o CoreAudio a cada tique (exigido por teste de troca de processo); página Uso de IA da ilha sem captura no --render-surfaces. 525 testes ok. Sem commit.
- 30/11 — Fechamento do redesign (Claude, sessão lançada pela principal). Prévia recompilada e aprovada pelo usuário em claro e escuro (hover do Chomp na ilha, busca da barra lateral, Áudio da ilha, grade da ilha, Keep Awake > Condições e retomada à mão = K25 ok). Corrigido antes do aceite: ícones da grade da ilha pálidos no claro (bloco sólido na cor do dono com glifo branco no claro; escuro igual — `IslandToolGlyph` em NotchWidgetView.swift); nome "HeyChomp" preto na barra lateral escura (labelColor); K23 (traduções, ver KNOWN_ISSUES). Testes: 525 ok com a prévia fechada (K24 não repetiu). Commits 925a39a (lote 17/11 noite), 557975b (traduções), 966dfe2 (ilha/barra), e4c0eba (pesquisa 18/11) e o de docs; push para origin/design/heychomp-redesign-2026-11-11; PR #12 atualizado. PR #13 agora CONFLITA com a branch de design em CURRENT_WORK.md e ClipboardHistoryView.swift (commit e4deafd do #13 x 925a39a) — resolver na branch do #13, não aqui. Instalado o build 125 (Debug, time JZ8TU3BZ38, mesma identidade do 124): Keep Awake estava salvo como ativo sem limite com o app fechado; por escolha do usuário o 124 foi reaberto com --resume (asserção confirmada), prepare → install-current-app.sh → launch-current-app.sh --resume-keep-awake-session; o 125 segura PreventUserIdleDisplaySleep e o guarda temporário foi liberado. Reversão: ~/Library/Application Support/HeyChomp-reversao/HeyChomp-124.zip (e /private/tmp/heychomp-previous-app.0yQOFc/HeyChomp.app). Próximo: nova direção do produto (sessão principal).

01/12 — Ícone do Mac e direção minimalista. (1) AppIcon "Espiando" (Chomp, versão escura do Mac, a mesma aprovada no PR #13, commit b40dbd9) copiado para `HeyChomp/Shared/Resources/ProviderAssets.xcassets/AppIcon.appiconset`; o pbxproj já apontava para `AppIcon`. Build 126 (Debug, time JZ8TU3BZ38) instalado com autorização do usuário: o 125 tinha fechado sozinho de novo (sem relatório de crash), então foi reaberto com --resume, prepare → quit → install → launch --resume; o 126 segura PreventUserIdleDisplaySleep. Finder mostra o ícone novo; o app é LSUIElement, então não aparece no Dock. Reversão: ~/Library/Application Support/HeyChomp-reversao/HeyChomp-125.zip. Testes: 517/525; os 8 do ClaudeBridgeTests falham com .disconnected porque o node do Homebrew está quebrado (falta libsimdjson.33.dylib), não pelo ícone. (2) Referência do usuário (vídeos do conceito Pinea) em `HeyChomp/Design/Concepts/referencia-minimalista-2026-12-01/`. Três direções em maquete HTML (Gelo, Grafite, Menta; claro e escuro) em `HeyChomp/Design/Concepts/redesign-minimalista-2026-12-01/`. **Usuário escolheu A · Gelo.** Próximo: aplicar Gelo no DesignSystem e em todas as abas, ilha (menor) e widget; personagens são a única cor (cor do agente só no anel do avatar).
- 06/12/2026: motor Task 1 — tipos da fronteira (EngineTypes) e FailureClassifier com testes G31.01-03.
- 06/12/2026: motor Task 1 (correção) — classificador sem falso positivo "rede" em "credentials"; testes fixam mapeamentos extras.
- 06/12/2026: motor Task 2 — ProviderCatalog (detecção de provedores instalados) e SystemEngineEnvironment, testes G31.04-06.
- 06/12/2026: motor Task 2 (correção) — FoundationModels no macOS 27 e PATH ampliado do ambiente real.
- 06/12/2026: motor Task 3 — RestLedger e FallbackPlan (descanso por causa, escalonamento de rate limit, escolha do reserva), testes G31.07-10.
- 06/12/2026: motor Task 4 — UsageHeadroom, troca preventiva por folga de uso e UsageReadGate (ritmo de leitura), testes G31.11-13.
- Motor de agentes, Task 5: HandoffPack (pacote de contexto da troca com teto, corte por Character e SecretRedactor), testes G31.14-17.
- Motor de agentes, Task 5 (correção): passos com efeito e frase de não repetição reservados e nunca cortados.
- Motor de agentes, Task 6: ModelRouter (KeywordTriage, RoutingTable, plano por tipo/escolha/overrides/offline), testes G31.18-22; tabela embutida como literal Swift (RoutingTable.default) pois o script só registra ModelTokenPrices.json como recurso.
- Motor de agentes, Task 7: ActionGate e SimpleActionPolicy (padrão perguntar, concessão por ferramenta, idempotência, expiração de 30 min em segundo plano), testes G31.23-28.
- Motor de agentes, Task 8: FinishCheck (veredito JSON tolerante, prompt cortado, prazo de 30 s com task group), testes G31.28-30.
- Motor de agentes, Task 9: ProviderDriver e TurnRunner (troca de modelo com HandoffPack, espera quando todos descansam, tomada com cartão e idempotência, até 2 continuações pela verificação), testes G31.31-36; 567 testes passando.
- Motor de agentes, Task 9 (correção 1): ferramenta liberada sem confirmação vira passo em dúvida e chave concluída na troca de modelo; troca durante continuação leva o pedido original no pacote; testes G31.34b e G31.36b; 569 testes passando.
- 07/12/2026: motor (revisão final) — redator cobre sk-or-, AIza, xai- e bearer minúsculo; ferramenta sem confirmação não se repete na continuação; cartão em segundo plano expira em 30 min como negado (.denied "expirou"); nova tentativa curta (3 s) no mesmo modelo para rede/timeout/falha ao iniciar; TurnRunner.release encerra descanso de autenticação; testes G31.16b/16c, 31b, 33b, 34c, 36c; 574 testes passando.
- 22/12/2026: design (Claude). Personagens e ícone redesenhados em vetor e publicados só na proposta (artefato); o app real ainda usa os PNGs antigos. REA do Pierre Finance em `research_notes/Engenharia reversa 2026-12-22/`, com recomendações para a Elinor e anexo da API de cantos concêntricos da Apple. Nenhum código do app alterado, sem commit. Próximo passo: usuário decidir se as telas da Elinor são redesenhadas na proposta.
- 22/12/2026: design (Claude). Elinor redesenhada na proposta publicada: 5 telas no Mac e 4 no iPhone, com "Livre até o salário" como número principal. Dados de exemplo. App real não alterado, sem commit. Próximo passo: avaliação do usuário; depois, levar ao SwiftUI (`ElinorBoard` e `ElinorFinanceView`).
- 22/12/2026: design (Claude). Proposta publicada com as telas do motor: Modelos de IA, cartão de permissão (chat e ilha), estados do chat e uso sem dado. App e motor não alterados, sem commit. Decidido pelo usuário: no nível "Liberado", o motor também deve perguntar antes de enviar, apagar e publicar (falta implementar em `SimpleActionPolicy`). Em aberto: comandos de Terminal nesse nível.

01/12 (noite) — Visual Gelo, lote 1 (branch `design/visual-gelo`, worktree `.claude/worktrees/heychomp-visual-gelo`, a partir da main 840565f). DesignSystem v6: grafite azulado, destaque azul-gelo único (#A9D4F5 escuro / #3472A8 claro), `ink` próprio, `negative` rosa discreto só para texto, cartões com borda fria e mais sombra, títulos em fonte fina (28 light) e números grandes finos. `CompanionStyle.wash(_)` substitui a cor do agente em todas as views (vira gelo); a cor do agente sobra só nos anéis (AgentDisc, AgentRingAvatar, AvatarView). Fundo: textura `Weather-frost` quase invisível com brilhos de gelo. Barra lateral: ícones monocromáticos, seleção em pílula discreta, sem fundo nas linhas dos agentes. Gráficos da Elinor e da Rita monocromáticos. Widget da ilha ~15% mais estreito. Testes: 528/528. PCC: o Xcode registrou o Mac e o App ID, mas recusou `com.apple.developer.private-cloud-compute` (capacidade gerenciada não liberada para com.heychomp.mac); falta o usuário ativar no portal. Próximo: aceite do usuário na prévia, depois instalar (pede as permissões de novo por causa do com.heychomp.mac) e abrir o PR.

01/12 (madrugada) — Estrutura premium (correção do usuário: seguir a disposição e o movimento do app de referência, fundo preto liso, vidro, um só modo de cor, destaque menta). Janela sem barra de título; casca própria em `ContentView.workspace` (sem NavigationSplitView): `DashSidebar` (vidro flutuante, Hoje/Conversas/Ferramentas/Ajustes, submenu de Ferramentas em vidro, pílula que desliza com matchedGeometry, rostos da equipe, recolher), `DashTopBar` (busca que abre página ou manda ao Chomp, chip de tempo/cidade/hora, sino, chip do usuário) e `DashAskBar` flutuante em Hoje. Hoje novo: título fino, painel "Resumo do dia" 2×2 (Mensagens hoje, Agentes trabalhando com pirulitos, Próximo evento, Cota de IA em arco), Em andamento (barra segmentada) e Mensagens recentes; cartão abre no lugar (matchedGeometry) e fecha de volta. Uso de IA novo (`AIUsageOverview`): 3 números, anel por provedor, barras por dia com balão de hoje, limites em arco; o detalhe antigo abre no ↗. Kit novo no DesignSystem: glassPanel, cascade, CountingNumber (numericText), ArcGauge, KPITile, AreaSpark, Lollipops, DayDots, SegmentedProgress, PressScale. Prévia: modo `--render-dash` e dados de exemplo só na prévia. Imagens lado a lado em `Design/Concepts/redesign-minimalista-2026-12-01/premium/`. Testes 528/528. Aguardando aprovação antes de aplicar nas outras telas.

02/12 — Listas do usuário aplicadas em Hoje e Uso de IA: esqueleto nos cartões enquanto carrega, ⌘K (menu de comandos com páginas, painéis e ações; texto livre vai para o Chomp), ⌘1–⌘4 com dicas nos tooltips, clima com último valor salvo (atualiza por trás), troca de tela animada, sino com a atividade recente (tarefas), chip do usuário abre Ajustes, áreas de clique maiores, cantos contínuos, aviso discreto de envio para IA sob a barra do Chomp. App Store: textos de permissão em pt-BR e en (`InfoPlist.strings`, registrado no pbxproj); sem beta/Android/©/chaves. Pendências de lançamento em KNOWN_ISSUES (K27). Testes 528/528. Observação: a prévia (`build-review.sh`) passou a levar ~11 min para compilar.

02/12 (noite) — Aprovado pelo usuário ("ficou bem melhor"). 4 correções: estados vazios úteis (Próximo evento mostra "Sem eventos hoje" e o próximo dia com evento; Em andamento sem tarefa mostra a equipe livre e "Pedir algo ao Chomp"; cota sem leitura diz como conectar), menta só no destaque (curvas brancas com o ponto atual em menta; segmentos secundários em branco), Uso de IA cabe na janela padrão (limites compactos ao lado), pirulitos com rostos. Motion: achatamento ao pressionar com retorno elástico (PressScale), recuo antes do cartão abrir, mola com overshoot leve. Resto do app: cabeçalho fino com chip do dono em todas as páginas, BoardTile no estilo indicador, peeks só fora da janela principal, Equipe sem lavagem colorida, gráficos da Rita e da Elinor em branco com só o principal em menta, ícones da ilha em vidro monocromático, abas dos Ajustes em pílulas de vidro, páginas mais largas. Capturas em `Design/Concepts/redesign-minimalista-2026-12-01/premium/`.

03/12 — Build 127 (com.heychomp.mac, visual premium, Debug, time JZ8TU3BZ38) instalado com autorização do usuário. O 126 estava fechado de novo (terceira vez, sem relatório de crash); reaberto com --resume (script antigo de 6e10301, porque o atual só aceita com.heychomp.mac), prepare → quit → install (migração com.sieghart.app → com.heychomp.mac) → launch --resume. O 127 segura PreventUserIdleDisplaySleep. O macOS vai pedir as permissões de novo. Reversão: ~/Library/Application Support/HeyChomp-reversao/HeyChomp-126.zip.

03/12 — Correções pedidas pelo usuário depois de ver o 127: cartões da mesma linha com o mesmo tamanho e números que se ajustam (CountingNumber sem fixedSize, minimumScaleFactor, notação compacta "808 mil"; BoardTile com altura fixa); Ferramentas virou submenu dentro da barra lateral (antes sobrepunha a página e não abria nada); janela mínima 1100×720 (formato de iPad, sem a janela estreita e alta); cartão aberto em Hoje esconde a barra do Chomp; legenda dos arcos fora do traço; topo da Rita refeito em três cartões iguais; abas dos Ajustes sem barra de rolagem; Conversas no padrão de OpenBot/Codync/Orca (lista de agentes em vidro + conversa ocupando a janela, sua mensagem em pílula discreta, resposta em texto limpo, cabeçalho numa linha, campo de mensagem em vidro com + e modelo). Grok Bot exige plano pago; OpenBot e Codync conferidos abertos no Mac. Testes 528/528.
