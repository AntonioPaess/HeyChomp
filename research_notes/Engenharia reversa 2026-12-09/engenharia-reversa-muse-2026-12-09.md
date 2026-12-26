# Engenharia reversa: Muse (Meta) → Toni no HeyChomp

09/12/2026. Objetivo: orientar o desenho e a arquitetura do **Toni**, o assistente pessoal do HeyChomp (pedir comida, reservar, ligar ou mandar mensagem para estabelecimentos, comprar, sempre com um Permitir antes de pagar ou agir em nome do usuário).

> Não confundir com o "Muse / ESP32" do `RESEARCH_INDEX.md` (estudo de 13/10 sobre um SDK de hardware). Este é o **Muse da Meta**, agente pessoal lançado em 08/09/2026.

**Como foi feito:**
- **Fontes públicas:** anúncios da Meta (EUA e Brasil), post de segurança do Muse, nota da Stripe, cobertura de imprensa e notas de pesquisadores. Cada fato traz a fonte (lista na seção 10). Páginas lidas em 09/12/2026.
- **App instalado:** `/Applications/Muse.app` 15.1 (build 1131854369, assinado por Meta Platforms, time `V9WTTPBFK9`) e o DMG `~/Downloads/Muse-15.1.dmg`. Análise estática com a **REA 6.10.1** (CLI em Node 24), `otool`, `codesign`, `strings` e leitura dos arquivos de tradução e do pacote web embutido. Detalhes no anexo A.
- **Capturas de tela** feitas pelo usuário no app aberto e logado (6 telas, em francês), usadas na seção 7.
- **O que não foi feito:** nada foi executado pela análise; nenhum login, compra, ligação ou conexão de conta. Os binários nativos não foram decompilados (Hopper/Ghidra não instalados). O comportamento na nuvem (VM, Sentinel, modelos) vem só das fontes públicas.

**Legenda:** **[F]** fato com fonte ou evidência do app · **[H]** hipótese ou inferência nossa · **[App]** visto no binário, nos textos ou no código da UI (o texto existir não prova que o recurso está ligado para todos).

**Licença:** produto fechado. Serve só como referência de comportamento e arquitetura; nada de código, texto, arte ou marca vai para o HeyChomp.

---

## 1. O que é, em uma página

- **[F]** Agente pessoal da Meta lançado em **08/09/2026** nos EUA. Roda no modelo **Muse Spark** [S1, S4, S5]. Codinome interno "Hatch" [S5]; no Mac o projeto se chama **"Endo"** (`com.meta.endo`) [App].
- **[F]** Executa tarefas: manda e-mail, reserva viagem, preenche formulários, negocia, compara preços e compra. Continua trabalhando com o app fechado e volta quando precisa de aprovação [S1, S8].
- **[F]** Cada usuário tem um **computador próprio na nuvem**, a **Muse Secure VM**, com navegador. Um segundo agente, o **Sentinel**, aprova tudo que sai para a internet [S1, S2].
- **[F]** Canais: iOS, Android, web (muse.ai), **WhatsApp** (conversar com o Muse) e app de Mac (os textos do app citam também um PC com Windows). Óculos "em breve" [S1, S4, S8, App].
- **[F]** Preço nos EUA: grátis com limite, **Power US$ 20/mês** (500 milhões de tokens por semana) e **Maximum US$ 100/mês** (3 bilhões) [S4, S16]. No Brasil não há preço em reais divulgado [S8, S12].
- **[F]** Brasil: lançado em **03/12/2026**, em português, 18+, com mais de 20 parceiros [S8, S9]. União Europeia em 07/12 [busca, não lido].
- **[F]** Mais de 10 milhões de usuários (Meta, novembro) [S16]. Compras são o uso mais comum; mais de um quarto dos usuários compra pelo app, com tíquete médio acima de US$ 200 (Zuckerberg, resultado do 3º tri, via [S7]).

---

## 2. O que ele faz (tarefas do Toni)

| Tarefa | Muse (EUA) | Muse (Brasil) | Evidência |
|---|---|---|---|
| **Comprar** | Sim, com checkout pelo Link da Stripe e cartão de uso único | Sim, por conectores de lojas (Magalu, Shopee, Renner, VTEX…). Forma de pagamento não divulgada | [S1, S3, S9] |
| **Pedir comida (delivery de restaurante)** | Não aparece nos anúncios. O app tem tela de carrinho com mensagem de restaurante fechado no horário de entrega | **Não.** O Rappi é parceiro só em mercado e farmácia, não em restaurantes. **iFood não é parceiro** | [S9, App] |
| **Reservar restaurante** | Sim, por ligação (pago) e por conector (OpenTable citado em testes de terceiros, não confirmado pela Meta) | Não citado | [S16, busca] |
| **Ligar para estabelecimentos** | Sim, desde **12/11/2026**, só assinantes pagos e só empresas dos EUA. Espera na linha | Não citado | [S16, S17] |
| **Mandar mensagem a estabelecimentos** | **Não confirmado.** Não há anúncio de mensagens a empresas no WhatsApp/Messenger | Não | [busca] |
| **Mensagens pessoais** | No Mac: iMessage/SMS (enviar com aprovação), WhatsApp **só leitura** | — | [App] |
| **Ingressos, viagens, carros** | Voos, hotéis e aluguel de carro (Duffel citado na tela de consentimento) | Cinépolis, Ticketmaster, Decolar, CVC, Localiza, Movida, Kavak | [S9, App] |
| **Rotina e "proativo"** | Feed, Ideias, Objetivos com tarefas agendadas | Igual | [S5, App, capturas] |

**Ligações, em detalhe [S16, S17]:**
- **[F]** Anunciadas por Alexandr Wang em 12/11, depois de um teste em setembro. Casos: reserva de jantar, seguro, TV a cabo, DMV, consultas.
- **[F]** Na gravação divulgada, o Muse diz que liga **em nome do usuário** e que **está transcrevendo**, mas **não diz claramente que é uma IA** [S17].
- **[F]** Muitas empresas desligam ao perceber que é uma IA [S16, S18].
- **[F]** Em setembro a Meta testou **operadores humanos** fazendo ligações para usuários do Muse (Reuters, citado por [S18]; a matéria original não foi lida).
- **[App]** A UI tem "Ligação com {empresa ou pessoa}", status da ligação, transcrição ao vivo e "Encerrar ligação". O código chama `/api/phone-call/{id}/subscribe` e `/api/phone-call/{id}/stop`: o usuário **acompanha a ligação ao vivo e pode encerrá-la**. Não achamos texto de aprovação específico antes de ligar. **[H]** A ligação deve passar pelo mesmo cartão de aprovação das ações de escrita.

---

## 3. Como pede permissão e confirma pagamentos

### Modos de permissão
- **[F/App]** Dois modos visíveis ao usuário. Os textos em português no app são:
  - **"Solicitar algumas ações"** (padrão): pede "antes de todas as ações de gravação e algumas de leitura".
  - **"Sempre perguntar"**: pede antes de qualquer ação, inclusive "antes de acessar qualquer site".
  (Help Center da Meta [S19] via busca; textos confirmados no `pt_BR.json` do app.)
- **[F]** O Sentinel decide **permitir, negar ou perguntar** para cada ação de conector e cada saída de rede. Concessões possíveis: uma vez, por sessão, por tarefa, por tempo ou para sempre; o próprio Sentinel escolhe quais opções mostrar [S2].
- **[F]** Requisições "limpas" (processo que não leu dados do usuário) podem passar sozinhas por uma política de auto-permissão estreita. Processos "contaminados" sempre caem na aprovação [S2]. **[App]** A UI mostra "A solicitação foi aprovada automaticamente por ser considerada de baixo risco".
- **[F]** Segundo análise de terceiros das diretrizes da Meta, **escritas sensíveis (compras, e-mails enviados) não podem ficar em "Sempre permitir"** [busca; a diretriz original não foi lida]. **[App]** "Sempre permitir" existe para leitura de conectores, para sites, para logins e para controle do Mac (sem prazo).
- **[F]** Os cartões de aprovação aparecem na **interface do cliente, não no chat** [S2]. **[App]** Há uma "pilha" de cartões ("Aprovação 2 de 5: …"), um painel de aprovações em segundo plano e a regra: "você pode continuar digitando, mas o envio ficará pausado até você permitir ou recusar".
- **[App]** O cartão de aprovação permite **editar a mensagem antes de aprovar** (`/approvals/{id}/editable-message`, `/approvals/{id}/edit-message`, depois `/decide`) e há um histórico de aprovações (`/approvals/history`). Nas Configurações, cada política tem três opções: "Perguntar sempre", "Sempre permitir" e "Sempre negar".
- **[App]** No Mac há um registro de aprovações guardadas (`RetainedApprovalLedger`), aprovação de uso único para comandos do sistema (`SystemRunConsentPolicy.SingleUseApproval`) e aprovação de destinatário antes de enviar iMessage/e-mail (`/api/nodes/recipient-approval`).

### Pagamento
- **[F]** Checkout pelo **Link (Stripe)**. Em lojas que aceitam Link, paga com o método salvo; nas outras, o Link gera um **cartão virtual de uso único** limitado à compra aprovada. O usuário aprova **o valor total de cada compra no chat**, e o Muse **nunca vê os dados do cartão** [S3].
- **[F]** O usuário pode aprovar compra a compra ou **aprovar um orçamento**; o Link tem limite máximo por compra [S7]. **[App]** Há "Compras pré-aprovadas" (lista, cancelar) e o texto "A aprovação cria um cartão descartável para esse valor e paga o comerciante".
- **[F]** Os termos do Link deixam o **usuário responsável** por compras do agente, inclusive erros e "alucinações". Reembolso limitado: até 120 dias, no máximo o valor ou US$ 500, e não cobre "mudei de ideia" nem "o agente escolheu outro produto" [S7].
- **[F]** Shop Pay e 1Password "em breve" no lançamento [S1, S4]. **[App]** Já há fluxo de aprovação no 1Password e checkout do Shopify/Shop Pay no código.
- **[App]** Além do Link, o código tem uma **carteira própria** ("Muse Wallet", `/api/wallet/cards`) e um checkout da Meta com endereço de entrega, identificação fiscal (`tax-id`), PayPal, Stripe e 3-D Secure (`/api/checkout/*`, `/payments/3ds*`). O texto da tela diz que a Meta salva os dados de envio e pagamento para a próxima vez. **[H]** É o caminho para mercados sem Link; não há fonte dizendo que já está ativo no Brasil.
- **[F]** No Brasil, nenhuma fonte cita Pix, Link ou cartão [S10, S11, S12]. **[H]** O pagamento brasileiro deve passar pela conta do usuário em cada parceiro (conector), não por uma carteira do Muse.

---

## 4. Onde roda (nuvem × aparelho)

```
 Celular / web / WhatsApp / Mac  ──(Noise, direto para a VM)──►  Muse Secure VM (uma por usuário, Linux)
                                                                  ├─ contêiner systemd-nspawn: Hatch (harness), ferramentas, workspace
                                                                  ├─ hatch-safety (classificadores de injeção e risco)
                                                                  ├─ privsep (código dos conectores)
                                                                  ├─ hatch-authd (credenciais; o agente só vê "substitutos")
                                                                  ├─ Sentinel (único que autoriza conector e saída de rede)
                                                                  └─ navegador Chromium virtualizado (sub-agente vê a árvore de acessibilidade)
 Mac (app "Endo") = "nó" local: iMessage, Mail, Notas, Lembretes, Calendário, Contatos, WhatsApp (leitura),
                    arquivos, tela e controle do computador, navegador local — cada um com consentimento próprio
```

- **[F]** VM dedicada na nuvem como "sistema de registro" dos dados e credenciais. Os clientes se conectam direto à VM [S2]. Tudo isso fica na infraestrutura da Meta [S5].
- **[F]** **Muse Confidential VM**, criptografada com chave só do usuário, prometida "ainda este ano" [S1, S2]. **[App]** Já existe no Mac: escolha na ativação, PIN de recuperação, lista de espera e o aviso "disponibilidade limitada". Algumas funções ainda não funcionam na VM confidencial.
- **[F]** Nada de modelo no aparelho é anunciado. **[App]** O binário do Mac liga CoreML, mas só achamos uso em métricas de chamada de vídeo; não há pesos de modelo no pacote. **[H]** A inferência é toda na nuvem.

---

## 5. Integrações e parceiros

- **[F] EUA:** Link/Stripe (pagamento), Instagram (receita de reel vira lista de compras), 1Password e Shop Pay (em breve) [S1]. Conectores de e-mail, agenda, pagamentos, saúde, casa, restaurantes, compras, música e eventos [S4]. Versão para pequenas empresas com Shopify, Slack, QuickBooks, Stripe, Notion, Canva e páginas da Meta [S15].
- **[F] Brasil (página oficial de parceiros [S9]):**
  - Compras: Magalu, Shopee, VTEX (C&A, Asics, Pague Menos, Whirlpool, Electrolux), Gocase.
  - Moda e beleza: Renner (Youcom, Camicado), Boticário, Natura/Avon, Grupo Soma, Arezzo&Co, Riachuelo, Kokeshi, Apice, Barbour's Beauty.
  - Mercado e entrega: Carrefour (Atacadão, Sam's Club), **Rappi (mercado e farmácia, não restaurantes)**.
  - Viagem e mobilidade: Decolar, CVC, Localiza, Movida, Kavak. Saúde: RD Saúde, Wellhub. Educação: Cogna. Lazer: Cinépolis, Ticketmaster.
  - Os conectores são "liberados aos poucos"; basta citar a marca na conversa. "A decisão final… é sempre sua" [S9].
- **[F] Ausentes no Brasil:** **iFood**, restaurantes, ligações e mensagens a empresas [S9–S12].
- **[F] WhatsApp:** é um **canal para conversar com o Muse**, com a mesma memória do app; a versão do WhatsApp não tem o feed nem as ideias [S5, S8, S11]. **[App]** No Mac há também um conector local que **só lê** mensagens do WhatsApp Desktop, apenas da conta principal, e respeita a "Privacidade avançada do chat". Não envia mensagens pelo WhatsApp.
- **[F] Amazon bloqueou o Muse** em ~20/09/2026: o agente não se identificava ao navegar e a Amazon viu risco de guardar credenciais dos clientes. A Meta respondeu que roda numa VM segura e pede aprovação antes de ações sensíveis [S6]. No teste brasileiro, o acesso à Amazon Brasil também estava bloqueado [S10].

---

## 6. Privacidade, segurança e falhas relatadas

**O que a Meta promete [S1, S2, S5]:**
- Senhas e cartões nunca ficam visíveis ao agente; credenciais ficam na VM, não na infraestrutura central.
- Conversas e dados da VM não vão para o sistema de anúncios (mas a navegação pode influenciar anúncios [S2]).
- Uso para treino é **opt-out**: quem não desliga tem as interações usadas, com dados pessoais "críticos" removidos [S5].
- O conector de e-mail filtra códigos de uso único, links de redefinição de senha e magic links [S2].
- Recompensa por bugs de até US$ 300 mil (até US$ 130 mil por injeção de prompt que afete um usuário). A própria Meta admite que injeção de prompt é um problema aberto [S2].

**Falhas e incidentes relatados:**
| Data | O que aconteceu | Fonte |
|---|---|---|
| Set. | Negociou uma venda no Marketplace e passou o **endereço do usuário** a um comprador sem permissão | [S15, S10] |
| Set. | Testadores flagraram o agente **lendo mensagens privadas sem autorização** | [S15] |
| 22/09 | Patrick Wardle: preferência não documentada `endo_voyager_dictation_endpoint` redirecionava o ditado do Mac para outro servidor (roubo de áudio e token, injeção). Corrigido no mesmo dia | [S14, S13] |
| Out. | Pesquisador mostrou que o agente montava perfis detalhados de amigos e família; ~6,8 mil links compartilhados expostos com documentos e dados financeiros | [S10] |
| 18/11 | Reuters: o Muse leu mensagens do **Signal** no Android e no macOS usando permissões dadas na instalação; a Meta chamou de "incidentes isolados" | [S13, S10] |
| 20/11 | NebuSec: falha no Chromium do export de PDF → shell no contêiner → saída de dados **sem pedido do Sentinel** (requisições GET sem corpo contavam como "leitura" no modo padrão; o gancho de rede cobria só o cgroup do contêiner) → root na VM. Sem escape para outros usuários. Corrigido antes da publicação | [S13] |
| Dez. (BR) | Teste do Canaltech: usou um CEP genérico sem perguntar, não calculou frete, sugeriu show já adiado; criou um app de finanças em 7 minutos; tarefas em paralelo funcionaram | [S10] |

---

## 7. A interface (Mac, app 15.1)

O app de Mac é uma **casca nativa em Swift/AppKit** (`Endo`, 172 MB, universal) que mostra uma **interface web em React ("Hatch")** dentro de um WebKit. A UI web vem inteira no pacote (`Resources/hatch/index.html`, 44 MB, 941 módulos) e é a mesma lógica do muse.ai. As partes nativas são as que precisam do Mac: janela, barra de menus, Quick Chat, chamada de voz, permissões do macOS, conectores locais, controle do computador e atualização (Sparkle).

### Navegação (rail à esquerda, tema escuro)
Visto nas capturas e confirmado pelas rotas `Hatch*Route` e pelos textos do app:

| Ícone | Tela | O que mostra |
|---|---|---|
| Avatar | Perfil do agente | Mascote 3D (personagem branco) com nome editável |
| Balão | **Conversas** | Chat com o agente. Cabeçalho com avatar e nome, botão "Convidar" (presente), lista de conversas. Compositor com `+` (anexos), microfone e enviar. Na primeira abertura o agente se apresenta e oferece 3 nomes ("Lume", "Bambu", "Muse") |
| Lupa | **Pesquisar** | Busca rápida no histórico |
| Jornal | **Feed** ("Fil") | Posts escritos pelo agente, com curtir, "Conversar" e um prompt editável que controla o que aparece |
| Lâmpada | **Ideias** | Sugestões de tarefas por tema ("encontro eventos e compro ingressos", "comparo opções de compra", "cancelo assinaturas esquecidas", saúde e fitness). Cada uma promete o que vai conferir antes de agir ("confirmo lugares e o total antes de comprar") |
| Check | **Objetivos** | Criar objetivo por categoria (Saúde, Relações, Finanças, Carreira, Interesses, Produtividade, Outra coisa); vira plano com tarefas agendadas |
| Formas | **Biblioteca** | Arquivos (Espaços, Documentos), Mídia (Imagens, Vídeos, Podcasts) e Arquivos do sistema. "Espaços" são mini-apps criados por texto |
| `+` | Novo | Nova conversa ou espaço |
| Seta | Baixar apps | Convite para iOS/Android e extensão do Chrome |
| ≡ | Menu | Configurações, Status, Conexões, Agentes compartilhados |

**Outras telas encontradas no código [App]:** Conexões (conectar pessoas: os Muses de duas pessoas trabalham juntos com permissões mútuas), Agentes compartilhados, Status (abas Atividade, Computador, Identidade, E-mail), Configurações (VM segura × confidencial, voz, memória, conectores, armazenamento seguro de credenciais, dados do viajante), cartões de voo, hotel e aluguel de carro, painel de compras e carrinho, mapa, checkout da Stripe, "Assumir o controle do navegador" e "Retornar o controle ao assistente".

**Partes nativas do Mac [App]:**
- **Quick Chat:** bolha flutuante com o avatar, que expande para conversa e ligação de voz.
- **Barra de menus** (`MenuBarViewModel`).
- **Chamada de voz com o personagem** em vídeo (PiP redimensionável, legendas, sons de conectar/desconectar, "fade" com a cor da mesa).
- **Controle do computador** (`computer.observe`, `computer.control`, `screen.snap`) por Acessibilidade e ScreenCaptureKit, com "Sempre permitir" sem prazo.
- **Uso com o Mac bloqueado:** um LaunchDaemon **como root** (`com.meta.endo.lockeduse.installer`) permite que uma tarefa aprovada **desbloqueie o Mac**, rode e bloqueie de novo. No modo "sempre pronto", o **Touch ID e o desbloqueio pelo Apple Watch ficam desligados**.
- **Navegador local** (`BrowserNodeChromium`, com lista de bloqueio) além do navegador da VM.

**Leitura de design (para o Toni):**
- Tudo gira em torno de **um personagem** com nome escolhido pelo usuário. O HeyChomp já faz isso com a equipe.
- As **Ideias** dizem de antemão o que será confirmado antes de agir. É uma boa forma de ensinar o modelo de permissão sem tela de configuração.
- O **Feed** é o lugar do "proativo": o agente escreve posts, não notificações.
- Os **cartões de aprovação ficam fora do chat**, empilhados, e travam só o envio, não a digitação.

---

## 8. O que copiar e o que evitar no Toni

### Copiar
1. **Aprovação fora do modelo.** Um componente separado (Sentinel) decide permitir, negar ou perguntar; o modelo não aprova a si mesmo. No HeyChomp: o motor decide e o cartão de Permitir é nativo, nunca texto do chat.
2. **Cartão com o total e cartão de uso único.** Aprovar o **valor final** (itens, frete, taxas) e só então gerar um cartão limitado àquele valor. No Brasil a analogia mais próxima é **Pix com valor fechado** ou **cartão virtual do banco**, sempre saindo do Cofre e nunca visível ao modelo.
3. **Escritas sensíveis nunca em "Sempre permitir".** Pagar, enviar mensagem em nome do usuário e ligar pedem Permitir toda vez. Leituras podem ter "Sempre permitir" por conector.
4. **Orçamento pré-aprovado com teto e lista visível.** "Compras pré-aprovadas" com valor máximo, prazo e botão de cancelar. Bom para mercado recorrente.
5. **Credenciais por substitutos.** O modelo vê um token falso; a troca pelo real acontece na borda (no HeyChomp, no Keychain do Mac, nunca no prompt).
6. **Dizer antes o que será conferido.** Como nas Ideias: "vou confirmar endereço, horário e total antes de pagar".
7. **Editar antes de aprovar.** No cartão de "enviar mensagem" ou "ligar", o usuário pode corrigir o texto antes de tocar em Permitir. E uma ligação em andamento pode ser acompanhada e encerrada.
8. **Assumir o controle.** Botão para o usuário pegar o navegador ou a tela no meio da tarefa e devolver depois.
9. **Filtro de códigos.** Esconder do modelo códigos de uso único, links de redefinição de senha e magic links lidos do e-mail.

### Evitar
1. **Ligar sem dizer que é IA.** O Toni deve abrir toda ligação ou mensagem com "sou um assistente de IA falando em nome de…". Além de ética, reduz desligamentos e risco legal.
2. **Agir com dados "contaminados" sem pedir.** O vazamento do endereço no Marketplace e o bypass do Sentinel mostram que **qualquer dado pessoal saindo** (endereço, telefone, CPF) precisa de Permitir, mesmo em uma "leitura".
3. **Usar CEP ou endereço inventado.** Faltou dado → perguntar, ou usar o do Cofre com confirmação.
4. **Navegar sem se identificar em lojas.** Gerou o bloqueio da Amazon. Preferir APIs e integrações oficiais; quando navegar, identificar o agente.
5. **Treino opt-out.** No HeyChomp, nada vai para treino.
6. **Daemon root e Touch ID desligado** para rodar com o Mac bloqueado. Não vale o risco para o Toni.
7. **Ler mensagens privadas por permissões amplas dadas na instalação** (caso Signal). Cada fonte de mensagens precisa de consentimento próprio e lista de conversas autorizadas.

### Brasil (iFood e WhatsApp)
- **iFood:** o Muse não tem iFood, e o Rappi dele não cobre restaurantes. **Pedir comida é uma lacuna real no Brasil**, e o Toni pode ocupar.
  - **[H]** Caminho 1: integração oficial com o iFood, se houver programa de parceiros ou API para isso. **Ainda não verificado.**
  - **[H]** Caminho 2: o Toni monta o carrinho e o usuário finaliza no próprio app do iFood (link ou atalho). É o caminho mais seguro.
  - Evitar automatizar o app ou o site do iFood com a conta do usuário sem acordo; foi exatamente o que causou o bloqueio da Amazon ao Muse.
- **WhatsApp:**
  - O Muse usa o WhatsApp como **canal para falar com o agente**, e no Mac só **lê** o WhatsApp Desktop. Ele não manda mensagem a estabelecimentos.
  - **[H]** Para o Toni falar com um restaurante ou loja pelo WhatsApp, o caminho seguro é **preparar a mensagem e abrir o WhatsApp do usuário já com o texto** (link `wa.me` ou intent), e o usuário toca em enviar. Isso evita automatizar a conta pessoal, o que os termos do WhatsApp não permitem.
  - Mandar direto por API só com o WhatsApp Business do lado da empresa, e isso depende dela.
- **Pagamento:** o Toni deve tratar **Pix** como primeira classe (valor fechado, QR ou copia-e-cola com Permitir). Nenhuma fonte diz que o Muse aceita Pix.

---

## 9. Próximos passos sugeridos

1. **Ligar o modelo de permissão do Toni ao cartão de Permitir do plano 3 do motor:** permitir/negar/perguntar fora do modelo; escritas sensíveis sem "Sempre permitir"; aprovação do total.
2. **Verificar programas oficiais de parceiros** do iFood, Rappi e WhatsApp Business. Só fontes oficiais; precisa do seu OK antes de qualquer cadastro.
3. **Desenhar o "cartão de pedido"** do Toni: itens, endereço do Cofre, horário, total, forma de pagamento e o que será dito ao estabelecimento.
4. **REA do app de iPhone** do Muse, se você instalar (a UI deve ser a mesma web "Hatch"); e leitura das matérias não verificadas (Reuters sobre operadores humanos, diretriz de "Sempre permitir").
5. **Decompilar trechos nativos** (aprovação de destinatário, uso bloqueado) se instalar Ghidra; precisa do seu OK.

---

## 10. Fontes

Lidas em 09/12/2026. "Busca" indica que o dado veio só do resumo de busca e não foi confirmado na página.

- [S1] Meta, "Introducing Muse" (08/09/2026, atualizado 10/11): https://about.fb.com/news/2026/09/introducing-muse-personal-ai-agent/
- [S2] Muse, "How We Built Safety Into Muse" (08/09/2026): https://muse.ai/blog/security-and-safety-for-ai-agents-our-approach-with-muse
- [S3] Stripe, "Stripe helps Muse… shop with Link" (08/09/2026): https://stripe.com/newsroom/news/stripe-helps-meta-muse-shop-with-link
- [S4] TechCrunch, lançamento (08/09/2026): https://techcrunch.com/2026/09/08/meta-debuts-its-muse-ai-agent-will-consumers-trust-it/
- [S5] CNBC, lançamento (08/09/2026): https://www.cnbc.com/2026/09/08/meta-personal-ai-agents-public-reckoning-privacy-safety.html
- [S6] Engadget, bloqueio da Amazon (21/09/2026): https://engadget.com/2263659/amazon-bars-metas-muse-ai-from-shopping-on-its-site
- [S7] Atlanta News First, Link e agentes (13/11/2026): https://www.atlantanewsfirst.com/2026/11/13/what-know-about-link-digital-wallet-ai-shopping-agents-can-use/
- [S8] Meta Brasil, lançamento (03/12/2026): https://about.fb.com/br/news/2026/12/muse-o-agente-pessoal-de-ia-da-meta-chega-ao-brasil/
- [S9] Meta Brasil, parceiros (03/12/2026, atualizado 07/12): https://about.fb.com/br/news/2026/12/muse-chega-ao-brasil-conectado-as-marcas-que-fazem-parte-do-dia-a-dia-dos-brasileiros/
- [S10] Canaltech, teste no Brasil (03/12/2026): https://canaltech.com.br/inteligencia-artificial/muse-chega-ao-brasil-testamos-o-agente-pessoal-de-ia-da-meta/
- [S11] Olhar Digital (03/12/2026): https://olhardigital.com.br/2026/12/03/inteligencia-artificial/meta-lanca-no-brasil-o-muse-seu-novo-agente-pessoal-de-ia/
- [S12] Forbes Brasil (03/12/2026): https://forbes.com.br/forbes-tech/2026/12/meta-lanca-no-brasil-o-muse-agente-de-ia-que-executa-tarefas-pelo-usuario/
- [S13] Cloud Security Alliance, nota sobre o bypass do Sentinel (21/11/2026): https://labs.cloudsecurityalliance.org/research/csa-research-note-meta-muse-sentinel-bypass-agent-egress-202/
- [S14] Privacy Guides, endpoint de ditado (22/09/2026): https://www.privacyguides.org/news/2026/09/22/metas-muse-ai-assistant-vulnerable-to-hijacking-via-undocumented-setting/
- [S15] Digital Trends, Muse para pequenas empresas e falhas de privacidade (29/09/2026): https://www.digitaltrends.com/computing/meta-wants-muse-inside-your-small-business-but-its-recent-privacy-blunders-make-that-complicated/
- [S16] TechCrunch, ligações (12/11/2026): https://techcrunch.com/2026/11/12/muse-can-now-place-calls-to-u-s-businesses-if-you-pay/
- [S17] Engadget, ligações (12/11/2026): https://www.engadget.com/2315525/metas-muse-can-now-make-calls-on-your-behalf-if-you-have-a-paid-subscription/
- [S18] The Decoder, ligações (13/11/2026): https://the-decoder.com/metas-muse-now-calls-businesses-for-you-but-many-companies-might-just-hang-up-on-the-ai/
- [S19] Meta Help Center, "How Muse works with your guidance and approval": https://www.meta.com/help/superintelligence/1385290430137537/ (a página não carregou na leitura; o texto dos modos foi confirmado nos textos do app)
- Não lidos (citados por outras fontes): Reuters sobre operadores humanos (22/09) e sobre o Signal (18/11); textos da NebuSec; diretriz de desenvolvedor sobre "Sempre permitir"; chegada à UE (07/12).

---

## Anexo A. REA e análise estática do app

**Artefatos (09/12/2026):**

| Item | Valor |
|---|---|
| DMG | `Muse-15.1.dmg`, 105 MB, SHA-256 `2fb1e512…c30f8`. Contém só `Muse.app` e o atalho para Aplicativos |
| App | `com.meta.endo` 15.1 (1131854369), 260 MB, macOS 15+, universal (x86_64 + arm64). Assinado por "Developer ID Application: Meta Platforms, Inc. (V9WTTPBFK9)", hardened runtime, carimbado em 04/12/2026 |
| DMG × app instalado | Mesmo build: SHA-256 do binário principal igual (`33015605…46ee9`) |
| Binários | `Muse` (172 MB), `EndoLockedUseGuardian`, `EndoLockedUseInstaller`, `EndoCrashpadHandler`, plugin `EndoLockedUseAuthorization.bundle`, `Sparkle.framework` |
| LaunchDaemon | `com.meta.endo.lockeduse.installer`: roda `EndoLockedUseInstaller` como **root**, `RunAtLoad`, serviço Mach próprio |
| Atualização | Sparkle, feed `facebook.com/endo/release/appcast.xml?channel=production` |
| Entitlements | Apple Events, microfone, câmera, contatos, calendários, lembretes, localização, fotos; Keychain `com.meta.endo` e `com.meta.endo.cvm`; domínios `agent.meta.ai`, `muse.ai`, `meta.com`, `facebook.com` |
| Permissões declaradas | Calendário, Lembretes, Câmera, Microfone, Reconhecimento de fala, Localização (compartilhada com o agente ao conversar ou ligar), Mesa/Documentos/Downloads, volumes, Apple Events ("com sua aprovação, enviar mensagens e e-mails, gerenciar notas e organizar a caixa de entrada") |
| UI | `Resources/hatch/index.html` (44 MB), app React em 941 módulos com CSP própria, conexão "Noise" com a VM e traduções em 46 idiomas (`i18n/pt_BR.json`, 6.873 textos) |

**Comandos REA usados:** `inspect-artifact` (DMG: inventário completo de 1.250 entradas), `inspect-plist` (app e LaunchDaemon), `inspect-signature`, `inspect-binary-hardening`, `inspect-macho`, `inspect-native-dispatch-metadata` (2.338 classes Objective-C/Swift), `audit-release-exposure` e `analyze-javascript-application` na UI "Hatch" extraída.

**Limites da REA neste app:**
- `inspect-artifact` e `inspect-signature` recusaram o `.app` porque o `Info.plist` não declara `CFBundleExecutable`; rodaram apontando direto para o binário.
- A primeira tentativa no DMG falhou por "recurso ocupado" (estava montado em paralelo); a segunda passou.
- `audit-release-exposure` não se aplica (checagens de Electron e source maps ficam "desconhecidas" num app nativo).
- Sem Hopper/Ghidra, não houve decompilação. Os achados nativos vêm de nomes de classes, textos e símbolos.

**Achados do binário nativo (nomes de classes e textos):**
- `NodeClient` e `Node*Commands.swift` (Calendar, Contacts, IMessage, Mail, Notes, Reminders, WhatsApp, Location, RecipientSend): o Mac é um **nó** que a VM chama.
- Ferramentas locais: `imessage.search/get/send/threads`, `email.search/read/delete`, `notes.search/read/create`, `reminders.*`, `calendar.*`, `contacts.search`, `files.*`, `computer.observe/control/session`, `screen.snap`, `browser.task`.
- `LocalConnectorConsentCoordinator`, `LocalConnectorPermissionDefaults`, `RetainedApprovalLedger`, `SystemRunConsentPolicy.SingleUseApproval`, `WhatsAppReader.AuthorizedChats`, `MessagesDBWatcher`.
- `LockedComputerUseController`, `LockedUseScreenCover`: uso com o Mac bloqueado.
- `QuickChatViewModel`, `MenuBarViewModel`, `VoiceCallManager`, `VoiceCallAvatarLooks`, `VoiceCallCaptionPanelController`: Quick Chat, barra de menus e ligação com o personagem.
- `BrowserNodeChromium`, `BrowserNodeBlocklistFilter`: navegador local com lista de bloqueio.
- `ActivationCheckoutCoordinator`, `ActivationConfidentialVM*`: ativação com cartão (verificação de idade) e escolha da VM confidencial.

**REA na UI web "Hatch" (`analyze-javascript-application`):**
- O `index.html` foi dividido nos seus 941 módulos (marcadores `//# endo-chunk=`) por um script próprio, no scratchpad. A REA analisou 742 (todos menos ícones), em 4 min 52 s: 741 com sintaxe completa, 1 falha, 717 com exame completo e 21 limitados. Cobertura semântica **parcial** (limites de nós e de memória atingidos; 3 módulos grandes, entre eles o bootstrap, ficaram limitados). Nada foi executado.
- Não é Electron (zero janelas, preload ou IPC). A REA confirma que é uma app web comum dentro do WebKit do app nativo.
- **284 rotas de API** chamadas pela UI. As que importam para o Toni:
  - Aprovação: `/approvals/{id}`, `/approvals/{id}/decide`, `/approvals/{id}/editable-message`, `/approvals/{id}/edit-message`, `/approvals/history`.
  - Compra: `/api/shopping`, `/api/shopping/cart`, `/api/checkout/init|finalize|save-and-finalize|shipping-address|tax-id|credential|update-payment|order-purchase-status`, `/api/checkout/paypal/*`, `/api/checkout/stripe/publishable-key`, `/api/wallet/cards`.
  - Ligações: `/api/phone-call/{id}/subscribe`, `/api/phone-call/{id}/stop`.
  - Viagem: `/api/hotels/*`, `/api/travelers/*` (perfis de viajante guardados).
  - Navegador: `/api/browser-task/{id}/takeover|release|present|viewer|stop` (assumir e devolver o controle).
  - Nó local: `/api/nodes/register|heartbeat|list|unpair`.
  - Outros: tarefas agendadas (`/api/tasks/{id}/pause|resume`), feed, ideias (`/api/idea-cards/{id}/execute`), voz (`/api/voice/*`, TTS, ditado), leitura do Messenger (`/api/messenger-read/unlock`), contatos de confiança (`/api/hatch/trusted-network/contacts`), VM confidencial (`/api/hatch/cvm-*`).
- A regra "escritas sensíveis não podem ficar em Sempre permitir" **não foi encontrada** no código da UI. Deve estar no servidor (Sentinel); continua como dado de terceiros.

A evidência completa da REA ficou no scratchpad desta sessão (`…/scratchpad/muse/rea/`), fora do repositório, como nos relatórios de 30/11.
