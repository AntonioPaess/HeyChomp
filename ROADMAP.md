# HeyChomp: roadmap

Atualizado em 25/12/2026. **Leia antes de toda tarefa.** Se a tarefa não move uma linha da fase atual, ela não entra.
O histórico até outubro está em [ROADMAP-arquivo-2026-10-19.md](ROADMAP-arquivo-2026-10-19.md).

## O que é o app

Uma equipe de agentes que mora no Mac e usa as IAs que você já tem: **Claude Code, Codex, Antigravity e Apple**. Cada agente cuida de uma parte da vida, fala com você e trabalha de verdade.

## Regra: escopo congelado

Decidido pelo Antônio em 24/12/2026. Até a fase 3 terminar, nenhuma função nova entra.

Pedido novo, de qualquer pessoa ou IA, passa por três perguntas:
1. Faz a equipe responder ou trabalhar melhor?
2. Deixa mais bonito ou mais rápido algo que já existe?
3. Sem isso, o Antônio deixa de usar o app no dia a dia?

Três "não": vai para "Congelado". Entrou algo, sai algo do mesmo tamanho. Quem recebe o pedido deve dizer isso na cara, sem enfeitar.

**"Pronto" quer dizer:** funciona no app instalado, foi visto na tela, tem teste, não trava e está igual ao board aprovado. Compilar não é pronto.

## Onde estamos, sem maquiagem

| Parte do centro | Estado em 24/12/2026 |
|---|---|
| Codex | Funciona de verdade: resposta, memória da conversa, ferramenta do Mac, permissão |
| Claude Code | **Funciona no motor (25/12):** resposta em cerca de 3 s, memória, ferramenta, permissão aceita e negada. Já respondeu ao Antônio na janela; falta ferramenta e permissão nela |
| Antigravity | **Funciona no motor (25/12):** o mesmo, mas em 10 a 15 s. Já respondeu ao Antônio na janela; falta ferramenta e permissão nela |
| Apple (Private Cloud e aparelho) | Liberado, mas **não responde**: falta o modelo do Apple Intelligence neste Mac |
| Agentes por área | Papéis, contexto e ferramentas prontos; pouco uso real |
| Um agente passar trabalho a outro | **Funciona no motor (25/12):** ensaio com Claude, Codex e Antigravity, Chomp passou a Gantt e Rita e juntou as respostas. O modelo de cada especialista vem de uma memória atualizada por pesquisa semanal. Falta ver na janela |
| Widget | **Visual novo na 138 (25/12):** ilha, bolha, cursor, gaveta e barra de menus, todos com conteúdo. Falta o Antônio aprovar na tela |
| Telas do Mac | **Visual novo na 138 (25/12).** Falta aprovar na tela |
| Grupos e bots de projeto | **Respondem no motor (139, 25/12):** Diretoria e projetos, com pasta, acesso e passagem de trabalho. Em 25/12 três bots de um projeto do Antônio responderam no app (Claude Opus, Claude Sonnet e GPT). Desde a 145 criam, editam e abrem arquivos da pasta do projeto, com permissão (ensaiado com Claude Sonnet e Gemini Neon). Desde a 146 também apagam (para o Lixo), movem, criam pastas e rodam comandos do Terminal na pasta do projeto, sempre perguntando (ensaiado com os mesmos dois) |

Três IAs de quatro respondem no motor. Falta provar no uso diário.

## Fases

### Fase 1. A equipe funciona (agora)
**Meta do Antônio (25/12): o núcleo pronto até domingo, 27/12.** Núcleo é tudo desta fase menos a alfa com amigos.
- [x] Claude Code: responde, lembra e usa ferramenta com permissão (25/12, 16:04: criou e abriu um arquivo do projeto)
- [x] Antigravity: o mesmo (25/12, 16:29: mandou o arquivo para o Lixo, com permissão)
- [x] Apple respondendo: o Private Cloud respondeu no app em 25/12, depois que a Siri passou para português. Falta ver o modelo do aparelho responder
- [x] Troca de IA no limite de uso, vista acontecendo uma vez. Ensaiada com IA real em 25/12 (Claude Code parou, Codex respondeu). Vista pelo Antônio na janela em 25/12: Ajustes > Modelos de IA > Simular limite
- [x] O Chomp recebe um pedido, passa ao especialista certo e devolve o resultado pronto (25/12, 16:12: agenda com o Gantt e hora de treino com a Rita, numa resposta só)
- [x] **Onboarding novo no Mac** (prioridade do Antônio, 25/12): testado pelo Antônio em 25/12 ("de resto tá tudo ótimo"). A etapa em que o app aprende a voz foi feita na 144: três frases em voz alta, e o app corrige os nomes que o reconhecedor troca, na voz e no ditado. Vem depois de conectar uma IA. Testada pelo Antônio com o microfone em 25/12. Abertura com o login da Apple e passo do nome redesenhados no chat de design e aprovados pelo Antônio em 25/12; falta instalar e testar um login de verdade
- [ ] Dez tarefas reais do Antônio feitas do começo ao fim, com a lista anotada. **5 de 10:** agenda de amanhã com sugestão de treino; criar e abrir arquivo; apagar arquivo; apagar evento; três bots explicando o projeto
- [x] Achados da revisão do Astra corrigidos (154, 25/12)
- [ ] **Alfa com amigos** (pedido em 25/12): o grupo que foi para a WWDC e desenvolve para Apple, e os amigos que têm Mac. Só abre depois das linhas acima
  - [ ] Site de uma página com o botão de baixar
  - [ ] DMG assinado com Developer ID e notarizado pela Apple; sem isso o macOS bloqueia a abertura. O Private Cloud não funciona nessa versão
  - [ ] Menu **Feedback** no app: tipo (erro, ideia, elogio), texto e imagem opcional; mostra o que vai junto (versão do app e do macOS) antes de enviar. Nunca envia conversa nem arquivo sozinho. Falta decidir para onde vai
  - [ ] Política de privacidade e termos publicados: hoje o app mostra "Ainda indisponível"
  - [ ] Como quem baixou recebe a versão seguinte
  - [ ] Primeiro uso num Mac que não é o do Antônio, sem Claude Code nem Codex instalados

### Fase 2. Bonito a ponto de marcar (junto com a 1, no chat de design)
Em 25/12 o Antônio decidiu começar esta fase e deixar para depois as cinco tarefas reais e a alfa com amigos. As cinco tarefas são anotadas no uso normal. Ordem: aprovar telas e widgets, animação lisa, personagens vivos, iPhone e Watch em inglês.
- [x] Widgets aprovados em código: MacIlha, MacPosicoes, EstiloNotch, Bolha, Cursor, Lateral, Menu (25/12, na 155)
- [x] Telas novas dos boards, com motor ligado e sem dado inventado (155, aprovada como base)
- [x] Animação lisa: na 156 o trabalho por troca de página caiu 54%, e o Antônio confirmou no uso ("ficou lisa", 25/12)
- [x] Páginas de dentro do widget com a forma de cada lugar e o visual novo (pedido em 25/12, build 157)
- [x] Projetos (pedido de 25/12), build 143: cartões que encolhem, ficha de cada bot com histórico e gasto, uso por modelo e por bot com o limite, modelos prontos, lista que recolhe, pasta que abre no Finder. Falta o Antônio usar com pedidos reais
- [x] Captura de cada tela ao lado do board, aprovada pelo Antônio em 25/12: a 155 é a base. 18 pares: https://claude.ai/artifact/FTfysZk7huvmz7hoTuXS1N

### Fase 3. O momento "caralho"
**É a próxima, decisão do Antônio em 25/12:** a fase 2 fecha na 159 e o tempo vai para função, não para mais design. Defeito visual se corrige; polimento novo espera.

**Um só.** Você pergunta "me explica buraco negro" e o Chomp explica desenhando na tela, com voz e traço juntos, sem precisar pedir o desenho. O desenho já existe, mas usa só o modelo local da Apple: precisa passar pelo motor. Referência de comportamento: Roamies (licença AGPL, recriar sem copiar código).
- [ ] Funciona com pelo menos duas IAs: feito na 163, Claude e Codex escreveram aulas válidas em 20 de 20 provas finais de texto. Falta o Antônio ver no app
- [ ] Fala e desenho no mesmo ritmo: pronto na aula do buraco negro (161) e, na 163, nas respostas da IA. Falta ouvir uma no app
- [x] Cinco perguntas diferentes saem bonitas, seguidas, sem retoque: vistas em imagem com dez perguntas em cada IA (163). Na 164 o Antônio fez cinco por voz no app, seguidas de verdade (emus, Game of Thrones, shih tzu, guerra do balde, buracos negros), e confirmou que desenharam
- [ ] Um momento disso no onboarding: a pessoa pergunta e vê o Chomp desenhar (pedido em 25/12): a aula do buraco negro, com o final que suga a tela, animação aprovada pelo Antônio na tela dele. Na 162 a pessoa pergunta por voz, em português ou inglês, e a aula vem com som. Falta o Antônio testar a pergunta pelo microfone
- [x] Personagens vivos, vindos da fase 2 (build 159, 25/12): o gesto acompanha o que o agente faz de verdade (pensar, pesquisar, mexer em arquivo, agir, pedir licença, escrever), e o colega chamado aparece trabalhando. Falta o Antônio ver no uso
- [x] Easter egg: "Chomp, tá com fome?" e ele come o cartão, com a equipe reclamando em balões (166, pedido do Antônio em 26/12). Falta ele ouvir

**Aqui sai o post no LinkedIn:** vídeo curto da equipe trabalhando e do desenho na tela.

**Antes da fase 4 (decisão do Antônio em 26/12, para fazer em 27/12):**

- [x] Bug da animação: a equipe aparecia cortada embaixo; agora usa a arte dos ícones, espiando na borda. E as aulas esperavam 14 segundos à toa antes de abrir (167)
- [x] Reescrever o README inteiro, que está muito desatualizado
- [ ] Tirar do GitHub a documentação desnecessária (lista para ele aprovar antes de apagar)

### Fase 4. No bolso
**Lançamento conjunto** (decisão do Antônio, 25/12/2026): Mac, iPhone e Watch saem juntos, porque os dados de saúde vêm do iPhone e do Watch. O motor com Claude Code, Codex e Antigravity só roda no Mac; iPhone e Watch usam os modelos da Apple até existir a ligação entre os aparelhos.
- [ ] iPhone com a equipe, finanças e saúde no aparelho físico
- [ ] Mesmos dados nos aparelhos: finanças, diário, foco e conversas por iCloud (hoje não passam de um para o outro)
- [ ] Saúde do iPhone para o Mac por ligação direta entre os aparelhos, **nunca por iCloud**: a regra 5.1.3 (ii) da App Store proíbe. Depende do pareamento por QR da fase 5. O lado do Mac está pronto: a ligação só precisa chamar `HealthViewModel.receive`. Antes de a Rita usar saúde na conversa, pedir permissão própria: no Mac a resposta pode vir de uma IA de fora
- [ ] **Entrar com a Apple no onboarding** (pedido em 25/12): ligado na 150, opcional, no passo do nome do Mac e do iPhone; capacidade registrada na Apple para os dois. Falta o Antônio entrar uma vez de verdade. **Antes de outra pessoa usar o app** (alfa, TestFlight), publicar a função que revoga o login: Vercel com o login renovado e a chave `.p8` criada por ele no portal. O login só passa a servir quando houver iCloud. A versão em DMG não pode ter esse login
- [ ] Watch testado no aparelho físico, junto com o iPhone
- [ ] **Previsão do tempo com licença para vender** (pergunta de 25/12): o Open-Meteo grátis só vale para uso não comercial. Trocar pelo WeatherKit da Apple (500 mil consultas por mês incluídas na conta de desenvolvedor, com a marca Apple Weather à vista) antes de cobrar pelo app. Conferir se funciona na versão em DMG
- [x] iPhone e Watch em inglês quando o aparelho não está em português (25/12): telas, avisos, widgets, permissões, voz e pedidos simples. Conferido no simulador; falta o aparelho físico
- [ ] TestFlight
- [ ] Download do Mac pelo Homebrew (pedido em 25/12): depois da alfa, com o mesmo DMG
- [ ] Moeda e medidas também no iPhone (no Mac entrou na 144)

### Fase 5. O que o design já desenhou e o app ainda não tem
Comparação de 25/12/2026: as telas da proposta de design (artifact de 23/12) contra o código. Pedido do Antônio: "lá tem muita feature que tem que entrar". Entra nesta ordem, depois da fase 3; o que já existe não está na lista.

**Primeiro, porque outras coisas dependem dele**
- [ ] **Cofre** (`MacCofre`, pedido desde 30/11): senhas, documentos e contas neste Mac, com Touch ID; quem pode ver o quê; lista dos últimos acessos. A IA usa sem ver. Hoje só as chaves de IA ficam no Keychain

**Conversas e projetos**
- [ ] "Não lidas" na lista e número por conversa
- [ ] "Reunir a equipe toda" em Equipe e "Reunir a diretoria" no projeto
- [ ] Escolher quem responde no grupo: quem for chamado ou o Chomp distribui
- [ ] "/" para comandos no campo de mensagem
- [ ] Cartões que agem na conversa: tarefa, pull request, rascunho de e-mail
- [ ] Bot com rotinas, avisos e memória próprios, e opção de arquivar

**Companheiro na tela**
- [ ] Barrinha ao selecionar texto: explicar, resumir, traduzir, mandar para um agente
- [ ] Faixa "passo 2 de 3 · Esc para parar" quando ele age na tela
- [ ] Painel lateral fixo que divide a tela com as outras janelas
- [ ] Soltar um arquivo no painel e escolher quem cuida
- [ ] Copiloto em reunião: escuta, mostra o que disseram e sugere. Avisar os participantes é obrigação de quem usa; o app nunca promete ficar invisível

**Agentes**
- [ ] Rita: relatório de domingo, idade do corpo, tempo de tela dos aparelhos, hábitos e efeito no sono. Depende dos dados do iPhone chegarem ao Mac (fase 4)
- [x] Gantt: criar, mudar e apagar eventos do calendário, com permissão (pedido em 25/12, feito na 145; mudar evento de dia inteiro corrigido na 146; falta o Antônio conferir a mudança no calendário dele)
- [ ] Gantt: e-mail de verdade (rascunho, enviar com permissão, arquivar newsletter com desfazer)
- [ ] Elinor: conexão com o banco por Open Finance, só leitura (hoje é importar extrato); compras do Apple Pay; recibos do imposto de renda no Cofre
- [ ] Toni: pedidos, reservas, compras com três opções, lista de compras e teto pré-aprovado. Ligações continuam congeladas

**iPhone e Watch**
- [ ] Parear com o Mac por QR: ver, aprovar e conversar com o que roda no Mac
- [ ] Voz com o app fechado, na Dynamic Island
- [ ] Botões na Central de Controle e no botão Ação
- [ ] Watch: aviso de trabalho em andamento e sugestão durante reunião

### Trilha separada: Swift Student Challenge
Projeto próprio, pequeno e sem internet, feito a partir do HeyChomp. Não puxa função nova para o app. Conferir prazo e regras no site da Apple antes de planejar datas.

## Fica no app
Conversas (com ditado e grupos), Projetos, equipe, Hoje, Ajustes e seis ferramentas: Uso de IA, Agenda, Timers, Keep Awake, Sistema e Áudio.

## Congelado
Não trabalhar nisto sem o Antônio tirar da lista:
- **Busca na web para os modelos da Apple** (observação de 25/12/2026, "over demais"): eles não acessam a internet; para pesquisar, usar Claude Code ou Codex
- **Cor do corpo dos bots** (pedido em 25/12/2026, "talvez não para agora"): hoje só a cor do acessório muda
- **Hoje editável** (pedido em 25/12/2026): escolher quais cartões aparecem e em que ordem. O Hoje novo foi aprovado em 25/12: é o primeiro da fila, falta o Antônio descongelar
- **Memória da equipe, visível e apagável** (pedido em 25/12/2026): o que os agentes sabem do Antônio, por projeto, com opção de apagar. Proposta: notas Markdown do próprio app, com ligações entre si, que o Obsidian abre se a pessoa quiser; sem obrigar a baixar nada. Lista por projeto primeiro, grafo depois. Melhora a equipe, então é a primeira candidata quando a fase 1 fechar
- Loja de conexões MCP (Gmail, Obsidian e outras) e loja de agentes prontos
- **Faxina do Mac com o Chomp** (pedido em 24/12/2026, "não é agora"): achar arquivos esquecidos e apps sem uso, mostrar quanto espaço cada um ocupa e sugerir o que apagar. Só sugere; apagar sempre pergunta e vai para o Lixo
- **Controlar o iPhone pelo Mac e o Mac pelo iPhone** (pedido em 24/12/2026, "bem para o futuro"): inclusive para testar aplicativos
- Ligações do Toni
- Mais vozes, Whisper, frases prontas, palavra de ativação, reconhecer quem está falando
- Servidor na nuvem para os agentes rodarem 24 h
- Windows
- Circular enquanto fala, quiz, mapa, 3D e outros cartões do Roamies
- Janelas, Tela e energia, Biblioteca, Captura, Área de transferência e gestos de mouse
- Apple Watch além do que já existe

## Quem faz o quê
- **Chat do motor:** fases 1 e 3, integração, testes e instalação.
- **Chat de design:** fase 2.
- **Antônio:** reiniciar o Mac, usar o app todo dia, aprovar as telas e liberar commit e `main`.
