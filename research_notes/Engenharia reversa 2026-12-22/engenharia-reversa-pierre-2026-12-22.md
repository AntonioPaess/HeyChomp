# Engenharia reversa: Pierre Finance → Elinor no HeyChomp

22/12/2026. Objetivo: usar o Pierre como referência de design para a parte de finanças (**Elinor**) e decidir o que vale trazer para o Mac e o iPhone. O anexo A estuda a API de cantos arredondados da Apple, pedida junto.

**Como foi feito:** leitura de fontes públicas em 22/12/2026: site, central de ajuda, documentação da API, página de segurança, App Store, Google Play, Reclame Aqui e imprensa. O desenho foi lido nas 10 imagens da App Store e nas folhas de estilo (CSS) públicas do site e da página de cadastro.

**O que não foi feito:** nenhuma conta criada, nenhum login, nenhum banco conectado. O app não foi instalado, e nenhum binário (IPA ou APK) foi obtido ou analisado. Por isso, animações, gestos, tempos e telas internas fora das imagens da loja **não foram vistos**. A política de privacidade carrega o texto de forma dinâmica e não foi capturada; usamos o resumo oficial da ajuda. A cor e os raios vêm do CSS da web; o app pode usar outros valores.

**Legenda:** **[F]** fato com fonte · **[V]** visto nas imagens da loja ou no CSS · **[H]** hipótese ou opinião nossa.

**Licença:** produto fechado. Serve como referência de estrutura e comportamento. Nada de gato, arte dos cartões, textos, nomes de agentes, marca ou código vai para o HeyChomp.

---

## 1. Resumo

1. **O melhor do Pierre é a hierarquia.** Cada tela responde a uma pergunta com um número grande, um gráfico e uma lista curta. A nossa tela da Elinor no Mac mostra patrimônio, receita, gastos, investido, fluxo de caixa, orçamento, metas, pendências e movimentações ao mesmo tempo.
2. **Vale trazer:** barra de saldo por banco, anel segmentado de categorias, mapa de gastos do mês, cartão de aviso com uma ação e barra "Pergunte à Elinor".
3. **Não vale trazer:** botões em pílula, cabeçalho em degradê colorido, mascote e textos. Conflitam com as regras do projeto ou são deles.
4. **O espaço livre é o futuro.** O Pierre explica bem o que já foi gasto; avaliações pedem planejamento. A Elinor pode responder "quanto sobra até o próximo salário".
5. **Há um atalho de dados.** O Pierre tem API e servidor MCP. Quem já usa o Pierre poderia ligar a Elinor a ele, sem termos uma integração bancária própria no primeiro dia. É decisão do usuário (seção 7).

---

## 2. O que é

- **[F]** Assistente de finanças pessoais com IA, criado pelo engenheiro Lucas Porto, lançado em julho de 2025 e comprado pela CloudWalk (InfinitePay) em agosto de 2025 [S6, S7, S8].
- **[F]** App `io.cloudwalk.pierre`, iOS 16.4 ou superior, nota 4,81 com 13.187 avaliações na App Store do Brasil; 4,8 e mais de 1 milhão de downloads no Google Play [S4, S5].
- **[F]** Usuários divulgados pela empresa: 165 mil (março de 2026), 1,5 milhão (agosto) e mais de 2 milhões no lançamento do Pierre Computer [S6, S8, S9]. São números da empresa, sem auditoria que tenhamos visto.
- **[F]** Canais: app, site e WhatsApp. Avisos por WhatsApp, e-mail e push [S2].

| Plano | Preço | Bancos | Agentes criados |
|---|---|---|---|
| Básico | grátis | 1 | 1 |
| Pro | R$ 39/mês ou R$ 299/ano | 5 | 5 |
| Premium | R$ 59/mês ou R$ 479/ano | sem limite | 10 |

**Contradição nas fontes:** a ajuda diz que o chat não tem limite de mensagens em nenhum plano; a tabela de preços do site lista "Limite de mensagens" no Básico [S1, S2].

---

## 3. Funções

**Open Finance.** **[F]** Só leitura, mais de 100 instituições, conexão feita pela **Pluggy**, autorização no app do banco, sincronização diária e botão manual com limite por dia. Só CPF: sem conta PJ, banco estrangeiro, corretora de cripto ou vale-refeição [S2, S3].

**Estados de conexão.** **[F]** A ajuda descreve cada falha com nome próprio: autorização não concedida, banco fora do ar, conexão parcial, conectado sem contas, instável, pausada [S2]. É um ponto forte: o usuário sabe se o problema é dele, do banco ou do app.

**Faturas de outros cartões.** **[F]** Limite total e disponível, período, valor aproximado, faturas fechadas e parcelas. O dia de fechamento pode ser corrigido por conversa. A ajuda avisa que a fatura aberta é aproximada e pode atrasar [S2].

**Agentes.** **[F]** Três já vêm prontos: um vigia cobranças estranhas, um resume a semana e um compara o mês com o anterior. Outros são sugeridos ou criados em linguagem comum. Cada um tem canais, frequência, histórico, "Executar agora" e pausa; cada execução vira uma conversa [S2].
- **Atenção ao nome:** um dos agentes sugeridos se chama **Rita**, igual à nossa. A função é diferente (dá uma missão inesperada). Não é motivo para trocar o nome agora, mas vale checar marca antes do lançamento.

**Categorias.** **[F]** A troca de categoria oferece aplicar às transações parecidas e às próximas. Pelo chat, o Pierre lista o que vai mudar e só salva com o botão; digitar "Confirmar" não vale. No WhatsApp o botão dura 1 minuto e a mudança não pode ser desfeita [S2].

**Compras (Pierre Computer).** **[F]** Equivale ao nosso Toni, não à Elinor. Mostra valor, endereço e pagamento; aprovação por toque e PIN; cartão virtual de uso único, com validade de minutos e teto no valor aprovado; pede de novo se preço, loja ou endereço mudar. Aprovação automática vem desligada e não vale para assinaturas. Não faz Pix nem transferência das contas conectadas [S2, S3].

---

## 4. Design

### 4.1 Fundamentos

| Item | Valor | Origem |
|---|---|---|
| Fundo | `#09090B` | CSS |
| Superfícies | `#18181B`, `#27272A` | CSS |
| Destaque | lima `#CFFF04` | CSS |
| Texto | `#FAFAFA`, secundário `#A1A1AA` | CSS |
| Fonte | Geist, Geist Mono | CSS |
| Escala de texto | 12, 14, 16, 18, 20, 24, 30, 48 | CSS |
| Espaços | 4, 8, 12, 16, 20, 24, 32, 40 | CSS |
| Raios | cartão **24**, item interno **16**, controle em pílula | CSS |

- **[V]** O lima aparece pouco: ação principal, linha do gráfico, ícone ativo e título do aviso. O resto é cinza. Isso dá o ar "premium".
- **[H]** 24 por fora e 16 por dentro combinam com margem de 8: os cantos ficam concêntricos. É a mesma ideia da API da Apple do anexo A.

### 4.2 Padrões vistos

1. **[V] Número principal.** Rótulo cinza pequeno, valor grande em negrito, variação em uma linha. Sempre no mesmo lugar.
2. **[V] Barra de saldo por banco.** Linha fina logo abaixo do total, um trecho por banco, na mesma cor do círculo da lista.
3. **[V] Anel de categorias.** Trechos finos, pontas redondas, espaço entre eles, total no centro. Abaixo, lista com ícone, percentual e valor. Alterna entre Categorias e Grupos; há versão em bolhas.
4. **[V] Mapa do mês.** Quadrados por dia, mais fortes onde se gastou mais. São 12 por linha, então a coluna não corresponde ao dia da semana.
5. **[V] Aviso.** Título, três linhas, "Saiba mais" e fechar.
6. **[V] Pergunta sempre à mão.** Barra "Pergunte ao Pierre" acima das abas, em todas as telas principais.
7. **[V] Resposta com gráfico.** No chat, a resposta traz o mesmo anel e a mesma lista das telas. A linguagem visual é uma só.
8. **[V] Bancos como círculos sobrepostos** no topo, abrindo a lista de conexões.

### 4.3 Problemas

- **[V]** Uma das imagens mostra "Saldo em 4 contas, R$ 12.000,00" e o aviso logo abaixo fala em R$ 8.940,00 e 3 contas. Em finanças, dois números diferentes na mesma tela destroem a confiança.
- **[V]** Outra imagem anuncia CDB de 111,11% enquanto a tela dentro dela mostra 106%.
- **[V]** A barra de pergunta e as abas cobrem o conteúdo da lista.
- **[V]** A versão em bolhas é bonita e ruim de comparar: áreas parecidas parecem iguais.
- **[F]** A App Store declara só inglês como idioma e nenhum recurso de acessibilidade [S4].
- **[F]** Avaliações reclamam de CPF e telefone logo no início, falta de planejamento e investimentos incompletos; no Reclame Aqui aparecem login, limite e mudança de regras do cartão [S4, S5, S10]. É uma leitura de amostra, não uma contagem.

---

## 5. Comparação com a Elinor

"Proposta" são as pranchas `MacElinor`, `MacElinor2` e `iPhoneAgentes2`. "App" é o código atual (`ElinorBoard`), que usa **dados de exemplo**, exceto os custos de IA.

| Tema | Pierre | Elinor hoje | O que fazer |
|---|---|---|---|
| Hierarquia | um número por tela | cerca de nove blocos na mesma tela | um número principal; o resto abre por clique |
| Saldo por banco | barra colorida | lista de contas (proposta) | acrescentar a barra |
| Categorias | anel fino, segmentado | app tem anel; proposta tem barras de orçamento | anel na visão geral, barras no detalhe |
| Ritmo do mês | mapa de quadrados | não tem | mapa com 7 colunas (seg a dom) |
| Aviso | cartão "insight" | "Precisa de você" com 4 linhas | um aviso principal com ação; os outros em lista |
| Orçamento e metas | limites de gasto; metas só citadas em exemplos de conversa, sem tela vista [S2] | **já temos os dois na proposta** | manter |
| Fluxo de caixa | não visto nas imagens | **já temos** | manter e projetar para a frente |
| Parcelas e assinaturas | tem | tem na proposta | juntar em "Compromissos" |
| Estado da conexão | muito detalhado | não tem | desenhar todos os estados |
| Pergunta | barra fixa | botão Conversar | barra "Pergunte à Elinor" |
| Impostos e recibos | não encontrado | **já temos na proposta** | manter, é diferencial |

---

## 6. Recomendações, em ordem

**Primeiro: tela inicial da Elinor**
1. **"Livre até o salário"** como número principal: saldo menos contas, faturas e parcelas até a próxima entrada. Toque para ver a conta que levou ao valor. É uma estimativa e precisa dizer isso.
2. Barra fina de saldo por banco e "Atualizado às 09:12" ao lado.
3. Um aviso com uma ação. O texto usa **o mesmo dado** da tela, calculado pelo app, nunca escrito livremente pela IA.
4. Barra "Pergunte à Elinor", sem cobrir a lista.

**Segundo: telas de detalhe**
5. Gastos: anel com até 6 categorias mais "Outros", total no centro, lista embaixo; toque no trecho filtra a lista.
6. Mês: mapa com colunas de segunda a domingo; toque no dia mostra as compras.
7. Compromissos: faturas, parcelas, contas e assinaturas em uma linha do tempo.
8. Conexões: ligado, atualizando, precisa autorizar, banco fora do ar, dados parciais, pausado. Cada um com texto e uma ação.

**Terceiro: comportamento**
9. Mudança em lote mostra os itens afetados, confirma no botão e permite **desfazer** (o Pierre não permite no WhatsApp).
10. Aprovação por toque, Touch ID ou Face ID. Escrever "sim" não aprova.
11. Pedir CPF só na hora de conectar um banco.

**Manter nosso:** fundo preto, SF, retângulos arredondados, laranja da Elinor só em ação e destaque, cores de categoria com ícone e nome ao lado (nunca só a cor).

---

## 7. Dados: dois caminhos

| | Usar o Pierre do usuário | Integração própria |
|---|---|---|
| Como | API REST ou MCP em `https://pierre.finance/mcp` | agregador de Open Finance (a Pluggy é o que o Pierre usa) |
| Quem atende | só quem já tem Pierre | todos |
| Custo | o plano do usuário; o MCP exige assinatura ativa | contrato, preço e requisitos legais **não levantados** |
| Dependência | total: preço, termos e disponibilidade são deles | do agregador |
| Prazo | menor [H] | maior [H] |

**[F] O que a API entrega:** contas, saldo, transações com filtro e categoria, parcelas, fatura aberta, faturas fechadas e limites de gasto. Não faz Pix, pagamento nem transferência [S2, S11].

**Contradição:** a ajuda diz que a API funciona até no Básico; a documentação diz que exige assinatura ativa. Testar antes de prometer.

**Cuidados, se for por esse caminho:**
- **[F]** A chave dá acesso completo aos dados financeiros. Não encontramos permissões parciais na documentação.
- O MCP também aceita a chave no endereço (`?apiKey=`). **Não usar:** endereços acabam em registros. Só no cabeçalho, com a chave no Porta-chaves.
- O servidor também tem ferramentas que **alteram** dados (dia de fechamento, limites). A Elinor começa com lista fechada só de leitura.
- Descrições de transações são texto de terceiros. Tratar como dado, nunca como instrução para a IA.
- Os termos de uso da API para um produto como o nosso **não foram lidos**. Conferir antes de construir.

---

## Anexo A. Cantos arredondados da Apple

### O que existe

| API | Desde | Para quê |
|---|---|---|
| `ConcentricRectangle` (SwiftUI) | iOS, macOS e watchOS 26 | canto interno acompanha o externo, calculado pelo sistema [A1] |
| `containerShape(_:)` com `RoundedRectangularShape` | 26 | diz qual é a forma de fora [A2] |
| `Edge.Corner.Style`: `.concentric`, `.concentric(minimum:)`, `.fixed` | 26 | escolhe o canto, um a um [A3] |
| `UICornerConfiguration` (UIKit) | iOS 26, sem watchOS | o mesmo para UIKit (cabeçalho do SDK 27.3) |
| `NSViewCornerConfiguration` (AppKit) | macOS **27** | o mesmo para AppKit [A4] |
| `ContainerRelativeShape` | macOS 11, iOS 14 | versão antiga, encolhe a forma de fora [A5] |
| `RoundedCornerStyle.continuous` | macOS 10.15, iOS 13 | curva suave; já usamos |

### Teste

![Raio fixo, concêntrico, concêntrico uniforme e alternativa para sistemas antigos](cantos-concentricos-teste.png)

Feito em 22/12/2026 com Xcode 27.3, em um programa isolado, fora do app (código em `cantos-concentricos-teste.swift.txt`). Os valores 28, 16 e 6 são de exemplo, não uma tela do app.
- **Raio fixo:** a borda engrossa no canto. É o detalhe que faz um cartão parecer amador.
- **Concêntrico com mínimo 8:** cantos perto da borda acompanham o cartão; os do meio ficam em 8. É o melhor para listas dentro de um cartão.
- **Sistema antigo:** raio de fora menos a margem dá praticamente o mesmo desenho.

### No HeyChomp

- 224 linhas com `cornerRadius`, em cerca de 25 valores diferentes; nenhum uso das APIs concêntricas.
- O app aceita macOS 14.6 e iOS 17, então a API precisa de alternativa. O trecho abaixo passou na checagem de tipos para macOS 14.6 e iOS 17; **não foi colocado no app**.

```swift
extension View {
    @ViewBuilder
    func heyInnerClip(outer: CGFloat = 24, padding: CGFloat, minimum: CGFloat = 8) -> some View {
        if #available(macOS 26, iOS 26, watchOS 26, *) {
            clipShape(ConcentricRectangle(corners: .concentric(minimum: .fixed(minimum)), isUniform: true))
        } else {
            clipShape(RoundedRectangle(cornerRadius: max(minimum, outer - padding), style: .continuous))
        }
    }
}
```

**Recomendação:** sim, vale usar.
1. Escala única: cartão 24, item interno 16, controle 12, pequeno 8.
2. O cartão declara a forma com `containerShape`; os itens de dentro usam o ajudante acima.
3. Começar pelos cartões da Elinor, comparar lado a lado e só depois espalhar.
4. Sempre com mínimo: longe da borda o canto calculado pode virar zero e ficar quadrado [A1].
5. A ilha do notch tem forma própria; deixar para depois e testar à parte.

---

## Fontes (lidas em 22/12/2026)

- **S1** Site e preços: https://lp.pierre.finance/
- **S2** Central de ajuda: https://ajuda.pierre.finance/pt-BR/ e https://lp.pierre.finance/ajuda-artigo/como-o-pierre-usa-e-protege-seus-dados , https://lp.pierre.finance/ajuda-artigo/como-conectar-o-pierre-ao-claude-cursor-e-outros-apps-de-ia-api-e-mcp
- **S3** Segurança e Computer: https://lp.pierre.finance/seguranca , https://lp.pierre.finance/computer
- **S4** App Store: https://apps.apple.com/br/app/id6749781755
- **S5** Google Play: https://play.google.com/store/apps/details?id=io.cloudwalk.pierre
- **S6** CloudWalk: https://www.cloudwalk.io/newsroom/pierre-turns-financial-management-into-a-simple-conversation----no-spreadsheets-no-confusing-charts
- **S7** Exame: https://exame.com/inteligencia-artificial/pierre-assistente-de-ia-para-financas-vira-aposta-da-cloudwalk-para-crescer-no-consumo/
- **S8** Bloomberg Línea: https://www.bloomberglinea.com.br/startups/dona-da-infinitepay-aposta-em-cartao-e-agente-de-ia-para-crescer-alem-das-maquininhas/
- **S9** Let's Money: https://www.letsmoney.com.br/fintech/cloudwalk-pierre-computer/
- **S10** Reclame Aqui: https://www.reclameaqui.com.br/empresa/pierre-finance/
- **S11** API e MCP: https://docs.pierre.finance/llms-full.txt
- **A1** https://developer.apple.com/documentation/swiftui/concentricrectangle
- **A2** https://developer.apple.com/documentation/swiftui/view/containershape(_:)
- **A3** https://developer.apple.com/documentation/swiftui/edge/corner/style
- **A4** https://developer.apple.com/documentation/appkit/nsviewcornerconfiguration
- **A5** https://developer.apple.com/documentation/swiftui/containerrelativeshape
