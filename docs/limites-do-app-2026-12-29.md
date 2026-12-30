# Limites do HeyChomp, 29/12/2026

Pedido do Antônio: mapear todos os limites que o app impõe aos bots, dizer por que existiam e tirar. Valores da 202.

## Tirados ou subidos

| Limite | Antes | Agora | Por que existia |
|---|---|---|---|
| Ferramentas por pedido | 40 | sem limite | evitar bot em laço gastando cota |
| Rodadas nas IAs por chave | 8 | sem limite | o mesmo |
| Ferramentas do modelo da Apple (Chomp e Ada) | 3 | sem limite | janela pequena do modelo |
| Comando do Terminal | 2 min, até 15 | 10 min, até 1 h | não deixar nada preso |
| Saída de um comando | 4.500 letras | 24.000 | gastar menos tokens |
| Leitura de arquivo, por vez | 4.500 letras | 24.000 | gastar menos tokens; fazia o bot queimar as 40 chamadas só lendo |
| Arquivo escrito de uma vez | 200 mil letras | 2 milhões | segurança |
| Passagens entre bots por pedido | 4 (12 em sprint) | 40 (60) | dois bots se chamando sem fim |
| Perguntas entre bots por pedido | 4 | 20 | o mesmo |
| Mensagens no grupo durante o trabalho | 6 | 60 | não encher a conversa |
| Revisões da Ada por pedido | 2 | 6 | cota |
| Silêncio da IA antes de trocar | 90 s | 5 min | perceber IA travada |
| Comando em "Liberado" | sempre perguntava | só o arriscado pergunta | um comando pode apagar ou publicar |
| Ferramenta chamada pelo Claude (203) | cerca de 1 min | o mesmo tempo das outras IAs | sem o aviso, o Claude Code usava o limite dele |
| Voltas de correção da mesma tarefa (203) | sem conta | na terceira, pergunta à pessoa | evitar revisão sem fim |

## Continuam, e por quê

- **Gastar, enviar, apagar e publicar perguntam** mesmo em Liberado (decisão do Antônio, 22/12).
- **Arquivos só dentro da pasta do projeto** nas ferramentas de arquivo; o Terminal alcança o resto.
- **Teto de passagens e perguntas**: ficou alto, mas existe, porque dois bots podem se responder para sempre e zerar a cota.
- **Histórico levado a cada pedido** (40 mensagens, 24 mil letras): sai com a memória e a retomada de sessão, na fase 5.
- **Limite de uso do Claude, do GPT e do Antigravity** é das empresas. O app agora reconhece o do Claude, mostra a hora em que volta e não entrega trabalho de código ao modelo do aparelho.
