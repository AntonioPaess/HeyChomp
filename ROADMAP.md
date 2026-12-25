# HeyChomp: roadmap

Atualizado em 24/12/2026. **Leia antes de toda tarefa.** Se a tarefa não move uma linha da fase atual, ela não entra.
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
| Grupos e bots de projeto | **Respondem no motor (139, 25/12):** Diretoria e projetos, com pasta, acesso e passagem de trabalho. Falta ver na janela e ensaiar alteração de arquivos |

Três IAs de quatro respondem no motor. Falta provar no uso diário.

## Fases

### Fase 1. A equipe funciona (agora)
- [ ] Claude Code respondendo, com memória, ferramenta e permissão
- [ ] Antigravity respondendo do mesmo jeito
- [x] Apple respondendo: o Private Cloud respondeu no app em 25/12, depois que a Siri passou para português. Falta ver o modelo do aparelho responder
- [ ] Troca de IA no limite de uso, vista acontecendo uma vez
- [ ] O Chomp recebe um pedido, passa ao especialista certo e devolve o resultado pronto
- [ ] **Onboarding novo no Mac** (prioridade do Antônio, 25/12): testado pelo Antônio em 25/12 ("de resto tá tudo ótimo"). Falta a etapa em que o app aprende a voz da pessoa; a referência é a da Siri (vídeo de 25/12): ler frases curtas em voz alta. Definir o que o app faz com isso antes de construir
- [ ] Dez tarefas reais do Antônio feitas do começo ao fim, com a lista anotada

### Fase 2. Bonito a ponto de marcar (junto com a 1, no chat de design)
- [ ] Widgets aprovados em código: MacIlha, MacPosicoes, EstiloNotch, Bolha, Cursor, Lateral, Menu
- [ ] Telas novas dos boards, com motor ligado e sem dado inventado
- [ ] Personagens vivos: reagem ao que o agente está fazendo de verdade
- [ ] Animação lisa e nenhuma tela travando
- [x] Projetos (pedido de 25/12), build 143: cartões que encolhem, ficha de cada bot com histórico e gasto, uso por modelo e por bot com o limite, modelos prontos, lista que recolhe, pasta que abre no Finder. Falta o Antônio usar com pedidos reais
- [ ] iPhone e Watch em inglês quando o aparelho não está em português (hoje só existem em português)
- [ ] Captura de cada tela ao lado do board, aprovada pelo Antônio

### Fase 3. O momento "caralho"
**Um só.** Você pergunta "me explica buraco negro" e o Chomp explica desenhando na tela, com voz e traço juntos, sem precisar pedir o desenho. O desenho já existe, mas usa só o modelo local da Apple: precisa passar pelo motor. Referência de comportamento: Roamies (licença AGPL, recriar sem copiar código).
- [ ] Funciona com pelo menos duas IAs
- [ ] Fala e desenho no mesmo ritmo
- [ ] Cinco perguntas diferentes saem bonitas, seguidas, sem retoque

**Aqui sai o post no LinkedIn:** vídeo curto da equipe trabalhando e do desenho na tela.

### Fase 4. No bolso
**Lançamento conjunto** (decisão do Antônio, 25/12/2026): Mac, iPhone e Watch saem juntos, porque os dados de saúde vêm do iPhone e do Watch. O motor com Claude Code, Codex e Antigravity só roda no Mac; iPhone e Watch usam os modelos da Apple até existir a ligação entre os aparelhos.
- [ ] iPhone com a equipe, finanças e saúde no aparelho físico
- [ ] Mesmos dados nos aparelhos, por iCloud (hoje saúde, finanças, diário e foco não passam de um para o outro)
- [ ] Watch testado no aparelho físico, junto com o iPhone
- [ ] TestFlight
- [ ] Download do Mac pelo Homebrew (pedido em 25/12): exige certificado Developer ID e notarização da Apple. O Private Cloud só é liberado pela Apple em app da App Store, então essa versão sairia sem ele

### Trilha separada: Swift Student Challenge
Projeto próprio, pequeno e sem internet, feito a partir do HeyChomp. Não puxa função nova para o app. Conferir prazo e regras no site da Apple antes de planejar datas.

## Fica no app
Conversas (com ditado e grupos), Projetos, equipe, Hoje, Ajustes e seis ferramentas: Uso de IA, Agenda, Timers, Keep Awake, Sistema e Áudio.

## Congelado
Não trabalhar nisto sem o Antônio tirar da lista:
- **Busca na web para os modelos da Apple** (observação de 25/12/2026, "over demais"): eles não acessam a internet; para pesquisar, usar Claude Code ou Codex
- **Cor do corpo dos bots** (pedido em 25/12/2026, "talvez não para agora"): hoje só a cor do acessório muda
- **Hoje editável** (pedido em 25/12/2026): escolher quais cartões aparecem e em que ordem. Primeiro da fila quando o Hoje novo estiver aprovado
- **Memória da equipe, visível e apagável** (pedido em 25/12/2026): o que os agentes sabem do Antônio, por projeto, com opção de apagar. Proposta: notas Markdown do próprio app, com ligações entre si, que o Obsidian abre se a pessoa quiser; sem obrigar a baixar nada. Lista por projeto primeiro, grafo depois. Melhora a equipe, então é a primeira candidata quando a fase 1 fechar
- Loja de conexões MCP (Gmail, Obsidian e outras) e loja de agentes prontos
- **Faxina do Mac com o Chomp** (pedido em 24/12/2026, "não é agora"): achar arquivos esquecidos e apps sem uso, mostrar quanto espaço cada um ocupa e sugerir o que apagar. Só sugere; apagar sempre pergunta e vai para o Lixo
- **Controlar o iPhone pelo Mac e o Mac pelo iPhone** (pedido em 24/12/2026, "bem para o futuro"): inclusive para testar aplicativos
- Ligações e compras do Toni
- Mais vozes, Whisper, frases prontas, palavra de ativação
- Servidor na nuvem para os agentes rodarem 24 h
- Windows
- Circular enquanto fala, quiz, mapa, 3D e outros cartões do Roamies
- Janelas, Tela e energia, Biblioteca, Captura, Área de transferência e gestos de mouse
- Apple Watch além do que já existe

## Quem faz o quê
- **Chat do motor:** fases 1 e 3, integração, testes e instalação.
- **Chat de design:** fase 2.
- **Antônio:** reiniciar o Mac, usar o app todo dia, aprovar as telas e liberar commit e `main`.
