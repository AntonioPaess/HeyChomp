# Critérios de design do HeyChomp

Saíram da crítica do Antônio ao build 131 e das referências que ele mandou em 24/12/2026. Valem para Mac e iPhone. **O estilo está aprovado** (preto, vidro, menta pequena, personagens); isto trata da execução.

## Antes de entregar uma tela
1. **Uma ideia por tela.** Diga em uma frase o que ela mostra e qual elemento manda. Só ele tem cor e riqueza; o resto fica quieto.
2. **Teste do olho apertado.** Com a imagem borrada ainda dá para ver o principal, o secundário e os grupos?
3. **Grade única.** Mesma altura na linha, bordas alinhadas com a linha de cima, espaço em múltiplos de 4. Dentro do grupo aperta, entre grupos abre.
4. **Sem buraco e sem enchimento.** Cartão com pouco conteúdo encolhe. Não criar cartão, gráfico ou número só para ocupar espaço.
5. **Texto:** poucos tamanhos, pesos leves, três tons (principal, secundário, apagado). Frase normal, sem rótulo em caixa alta. Botão e rótulo sem ponto final.
6. **Ícones:** um conjunto (SF Symbols), um tamanho e um peso por lista, mesma coluna.
7. **Movimento:** um momento por tela, com motivo. Nada pulsando se não está ao vivo. Respeitar Reduzir Movimento.
8. **Estados:** vazio, carregando, erro, texto longo e muitos itens, todos desenhados.
9. **iPhone:** alvo de toque de 44 pt, Dynamic Type, voltar pela borda, controles do sistema.
10. **Prova:** imagem antes e depois em 1050x800 e 1440x900.

## O que aproveitar de cada referência
| Referência | Levar | Não levar |
|---|---|---|
| Hermes Agent (vídeo, app de iPhone) | Ficha do agente em lista curta: modelo, habilidades, conexões, rotinas. Cartão "Choose your plan": um cartão ilustrado, preço e uma ação (guardar para quando houver plano). Uma cor dona da marca e ilustração própria em pontos. Escolha de personagem com o rosto grande no centro. Registro do que o agente está fazendo dentro da conversa. Pílula "preparando" acima da caixa de texto | Loja de conexões e máquinas na nuvem (congelado no roadmap); azul e tipografia condensada |
| FounderOS (Mac, Apache 2.0) | "Precisa de você": lista curta do que está parado esperando o Antônio, e "Feito hoje". Conversa com lista estreita e cabeçalho que explica quem atende. Título fino com muito ar | Barra lateral com mais de 20 itens; brilho azul; nome de pasta técnica na tela; números sem uso. A Home deles também tem cartões de alturas soltas e buracos: é o nosso erro, não o modelo |
| unslop (Damir Sokolovsky, CC BY 4.0) | Ordem de revisão: espaço, cor, ícones, texto, tipo, layout, detalhes, visual, movimento. Lista de sinais de tela feita por IA | Troca de identidade: a nossa já está aprovada |
| Impeccable (Apache 2.0) | Teste do olho apertado, auditoria de app nativo em cinco notas | Ferramentas de linha de comando para web |
| Dimensional Drawing (MIT) | Medir cada vão e raio de um componente antes de repetir | |
| Anatomy (MIT) | Referência para a fase 3: máquina desenhada que explica como funciona | Usar agora |
| Bibliotecas do vídeo das 9 (beUI, Liquid Glass UI, Transitions.dev, EvilCharts, BoardUI, Bencho, Arc UI, Kobra, HorizonX) | Só como referência de ritmo e transição | Código: são para web, e o app é SwiftUI |

**A melhor referência é nossa:** o widget novo (24/12). Personagem inteiro, uma frase, uma ação. Correções do Antônio ao ver os prints: sem a aba Equipe no widget, e personagem menor, nunca cortado nem encostado no texto.

Nada disso foi instalado. Regras de terceiros entram aqui como texto nosso, com crédito.

## Painéis: vídeo de @seanaiux, enviado em 25/12/2026

Vistos nos quadros do vídeo, sem o som. Referência de estilo, não de conteúdo.

- **Um protagonista por tela.** O primeiro painel tem uma cena grande que é o próprio dado e três cartões pequenos embaixo. Nada de grade de cartões iguais.
- **Quase tudo em cinza; a cor marca uma coisa só.** Barras apagadas e uma acesa: o olho vai direto ao que importa.
- **Número grande e fino, rótulo pequeno**, com a comparação ao lado.
- **Cada cartão com a forma que o dado pede:** medidor, linha, barras, matriz de pontos. Não repetir a mesma.
- **Densidade com ordem:** muita informação alinhada na mesma grade, sem buraco.
- **Movimento quando algo acontece:** a barra de progresso que queima é um momento, não decoração fixa.
- **O que o vídeo chama de "AI slop":** gradiente roxo, "Welcome back" com emoji, quatro cartões coloridos e rosca.

Onde usar: Uso de IA (protagonista: o dia, com a hora atual acesa), Sistema (matriz de pontos), Elinor (valor livre) e Rita (foco do dia). Sem dado inventado para encher a tela. O 3D do vídeo só entra se o dado pedir.

- **Uma paleta só (Antônio, 25/12/2026):** nenhum cartão branco ou claro para se destacar no meio dos escuros. O que é mais importante se destaca por tamanho, posição e o verde de destaque. Vale para todas as telas, mesmo onde um board mostra cartão branco (Uso de IA, Rita).
