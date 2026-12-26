# Pedido de revisão para o Astra

Base: build 153, branch `integracao/design-e-motor`.

## O que fazer
Revisar uma parte por vez, na ordem abaixo, e escrever só o relatório. **Não altere arquivos, não faça commit e não rode o app instalado.**

Antes de começar, leia `AGENTS.md`, `ROADMAP.md`, `CURRENT_WORK.md` e `KNOWN_ISSUES.md`. O que está em "Congelado" ou nas fases 2 a 5 do ROADMAP não é falta: não aponte como erro.

Os caminhos são a partir de `HeyChomp/HeyChomp/`, menos onde está dito.

| Parte | Pastas | O que mais importa |
|---|---|---|
| 1. Motor e permissões | `Core/Engine` | Ação que roda sem perguntar; troca de IA que perde contexto ou repete uma ação; saída da pasta do projeto; token ou chave em registro |
| 2. Serviços de IA | `Core/Services/AI` | Processo que fica rodando; leitura de limite errada; dado enviado a uma IA sem a pessoa saber |
| 3. Conversas e projetos | `Features/AgentRoom`, `Features/Projects`, `Features/Providers` | Mensagem perdida ou trocada; estado que não volta depois de erro ou cancelamento |
| 4. Dados pessoais | `Features/Finance`, `Features/Health`, `Features/Account`, `Shared/Services`, `Shared/Health` | Perda de dados ao gravar; conta de dinheiro errada; "apagar conta" que deixa algo; saúde indo para fora |
| 5. Voz, microfone e tela | `Core/Services/Voice`, `Speech`, `Audio`, `Capture`, `Input` | Microfone ligado sem aviso; escuta que não para; travamento |
| 6. Janela, widget e onboarding | `Features/Workspace`, `Features/DynamicIsland`, `Features/Onboarding`, `Features/AIUsage`, `App` | Tela que trava; caminho sem saída; texto só em um idioma |
| 7. iPhone, Watch e nuvem | `HeyChomp/iOS`, `HeyChomp/Cloud` (a partir da raiz) | Diferença de regra para o Mac; falha na função que cancela o login da Apple |

## Como relatar
Para cada achado:
- **Gravidade:** grave (perde dado, vaza ou age sem permissão), médio (função errada) ou leve.
- **Lugar:** arquivo e linha.
- **Como acontece:** passos ou entrada que levam ao erro.
- **Certeza:** confirmado lendo o caminho inteiro, ou suspeita.
- **Correção sugerida**, em uma frase.

Não liste gosto de estilo. Se uma parte não tiver problema, diga isso.

## Ainda não verificado por ninguém
- Login real com a Apple, no Mac e no iPhone.
- Codex e Antigravity usando o GitHub da Ada.
- iPhone e Watch em aparelho físico.
