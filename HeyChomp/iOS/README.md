# HeyChomp para iPhone e Apple Watch

App em SwiftUI, com dados e ações reais do aparelho. O que ainda não existe aparece como "em breve" ou como tela vazia que explica o que falta. Não há dados de exemplo.

![Telas do iPhone](Docs/telas-escuro.png)

## O que funciona

| Parte | De onde vem |
|---|---|
| Hoje, Gantt | Calendário e Lembretes do aparelho (EventKit) e o diário que a pessoa escreve |
| Rita | Apple Saúde (HealthKit), foco com Live Activity e aviso, levantar |
| Elinor | Extratos OFX ou CSV importados, contas a pagar, salário e limites. O cálculo fica em `HeyChomp/HeyChomp/Shared/Finance`, o mesmo do Mac |
| Conversas e bots | Modelo da Apple no aparelho (iOS 26 ou mais recente). Pedidos simples de foco, lembrete e evento funcionam sem modelo (`QuickRequest`) |
| Toni | Prepara busca no Mapas, mensagem no WhatsApp e ligação. Sempre pede Permitir, em qualquer nível de acesso |
| Watch | Recebe o resumo do iPhone, responde pedidos, controla o foco e conversa (WatchConnectivity) |
| Widgets | Agenda, foco, finanças e equipe, lidos do App Group |
| Conta | Entrar com a Apple, desligado até a configuração. Ver `../Cloud/revoke-apple-login/README.md` |

## O que falta

- Ligação entre iPhone e Mac. Finanças, diário e foco **não** passam de um para o outro.
- E-mail, PRs da Ada e cofre, que dependem dessa ligação.
- Conexão direta com banco.
- Tempo de tela por app: precisa de autorização especial da Apple.
- Aprovar pedidos dentro do widget (hoje ele abre o app), controles da Central de Controle e complicações do Watch.

## Abrir e rodar

Xcode 26 ou mais recente. Alvos: iOS 26 (a fala usa o SpeechAnalyzer e a equipe, o modelo da Apple), watchOS 10 e Swift 6 com concorrência estrita. Esquemas: **HeyChompMobile** (app, widgets, testes) e **HeyChompWatch**.

```bash
cd HeyChomp/iOS && xcodebuild -project HeyChompMobile.xcodeproj -scheme HeyChompMobile -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath /tmp/heychomp-ios-dd test
```

### Argumentos de revisão (só em Debug)

| Argumento | Valores |
|---|---|
| `-startScreen` | `today`, `chats`, `projects`, `settings`, `account`, `deleteAccount`, `icon`, `mac`, `spending`, `commitments`, `accounts`, `chat`, `team` ou o nome de um agente |
| `-ask "texto" -askTo rita` | Manda um pedido de verdade para a conversa |
| `-reviewHealth YES` | Números de teste na Rita, para conferir o layout no simulador |
| `-reviewAccount` | `signedOut`, `signedIn`, `revokeFails` |

`Tools/capture-screens.sh "iPhone 17 Pro"` refaz a prancha de telas.

### Ícone do app

O ícone "Espiando" tem as variantes clara, escura e tingida. O **ícone principal (Chomp) é o mesmo do Mac** e fica no catálogo compartilhado (`HeyChomp/HeyChomp/Shared/Resources/ProviderAssets.xcassets/AppIcon.appiconset`). Os alternativos (`AppIcon-Rita`, `-Ada`, `-Gantt`, `-Elinor`, `-Toni`) e as miniaturas (`IconPreview-*`) ficam em `Resources/Assets.xcassets`. Tudo é gerado por:

```bash
cd HeyChomp && python3 Tools/app-icon/generate_app_icons.py
```

Os personagens em vetor ficam em `Shared/Personagens.xcassets` (`Agente-*` de corpo inteiro, `Rosto-*` para tamanhos pequenos) e são usados pelo iPhone, Watch, widgets e Mac.

A arquitetura está em [ARCHITECTURE.md](ARCHITECTURE.md).
