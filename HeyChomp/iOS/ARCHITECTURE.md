# Arquitetura do iPhone e do Watch

## Princípios

1. **Um estado, um dono.** `AppModel` (`@MainActor @Observable`) guarda perfil, conversas, projetos, diário, foco e finanças, e é o único que grava. As telas leem dele e chamam ações curtas.
2. **O sistema fica atrás de serviços.** EventKit, HealthKit, voz, avisos, Live Activity, Watch e modelo da Apple têm cada um o seu arquivo em `Services/`.
3. **Regra fora da tela.** Cálculo de dinheiro (`HeyChomp/Shared/Finance`), foco (`Shared/Focus.swift`), prontidão (`Models/Health.swift`) e leitura de pedidos (`QuickRequest`) são funções puras, com testes.
4. **Nada inventado.** Sem dado, a tela diz o que falta. Resposta vem do modelo ou é um aviso claro de que não deu.
5. **Pergunta antes.** Ligar, enviar e gastar viram um `PendingRequest`, em qualquer nível de acesso.

## Pastas

| Pasta | Papel |
|---|---|
| `HeyChompMobile/App` | Entrada, `AppModel`, `AppRouter` (abas e pilha), `RootView`, opções de revisão |
| `HeyChompMobile/Services` | Agenda, Saúde, avisos, foco ao vivo, voz, `TeamBrain` (modelo e ferramentas), `WatchLink` |
| `HeyChompMobile/Features` | Uma pasta por área |
| `HeyChompMobile/DesignSystem` | `Theme` (cores e medidas), `Components`, `Haptics` (todos os botões) |
| `Shared` | Agentes, foco, resumo da equipe e personagens, compilados também pelo Watch e pelos widgets |
| `HeyChompWatch`, `HeyChompWidgets` | Os outros dois produtos |
| `HeyChompMobileTests` | Testes das regras |

## Dados

- JSON protegido em Application Support (`financas`, `equipe`, `foco`) e o resumo `resumo.json` no App Group, lido pelos widgets.
- O Watch recebe `TeamSnapshot` pelo contexto do WatchConnectivity e manda `WatchCommand`; o iPhone responde com `WatchReply`.
- "Apagar tudo" remove esses arquivos, os avisos e o resumo do Watch. **Dado novo precisa entrar nessa limpeza** e na lista de `DeleteAccountView`.

## Visual

Só escuro. Fundo preto, cartões #141416 com raio 24, botões com raio 12 ou 16 (nunca pílula), menta só para ação e valor positivo, números grandes em SF fino. A cor do agente aparece no anel, nunca em texto. As cores de categoria têm ordem fixa e foram conferidas para daltonismo.

## Ícone do app

- O ícone principal `AppIcon` vem do catálogo compartilhado com o Mac: um único `.appiconset` com as entradas do iOS (1024 px em claro, escuro e tingido) e do macOS (16 a 512 pt, na grade de 824 px, **só a versão escura**).
- Os ícones alternativos estão listados em `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`. `Agent.alternateIconName` liga cada agente ao seu conjunto.
- `Services/AppIconService.swift` isola a API do sistema: a ViewModel (`AppIconPickerViewModel`) recebe o serviço pelo protocolo, e as prévias usam `PreviewAppIconService`.
- O app não consegue carregar um appiconset como `Image`, por isso a tela de escolha usa as miniaturas `IconPreview-<agente>` (claro e escuro).
- Para mudar a arte, edite `Tools/app-icon/generate_app_icons.py` e rode-o de novo. Ele reescreve todos os conjuntos e a prancha de conferência.
- No Mac, o ícone fica sempre o Chomp. O app é `LSUIElement` (não aparece no Dock), e trocar o ícone em execução no macOS só afetaria o Dock.

## Conta e documentos legais

- A lógica da conta fica em `HeyChomp/Shared/Services/Account`, compilada também pelo Mac. O botão da Apple só aparece com `AppleSignInSetup.revocationAddress` preenchido. Os passos estão em `HeyChomp/Cloud/revoke-apple-login/README.md`.
- `DeleteAccountView` lista só o que este app guarda. Quando ele passar a gravar conversas ou agentes, a lista e o `erase` de `HeyChompMobileApp` mudam juntos.
- `-reviewAccount` (só em Debug) usa uma conta de mentira para revisar as telas.
- Os endereços da política e dos termos ficam em `HeyChomp/Shared/Models/LegalDocument.swift`, compilado também pelo Mac. Com o endereço vazio, a linha é só texto. Com ele preenchido (https), vira botão nos dois apps.

## Conta e documentos legais

- A lógica fica em `HeyChomp/Shared/Services/Account`, compilada também pelo Mac. O botão da Apple só aparece com `AppleSignInSetup.revocationAddress` preenchido. Os passos estão em `HeyChomp/Cloud/revoke-apple-login/README.md`.
- `-reviewAccount` (só em Debug) usa uma conta de mentira para revisar as telas.
- Os endereços da política e dos termos ficam em `HeyChomp/Shared/Models/LegalDocument.swift`. Vazio, a linha é só texto; preenchido (https), vira botão nos dois apps.

## Projeto Xcode

- Separado do `HeyChomp.xcodeproj` do Mac. As pastas são sincronizadas: arquivo novo entra no alvo sozinho. `HeyChomp/Shared/Finance` entra por referência.
- O simulador só dá acesso ao App Group e ao Saúde com assinatura (basta `CODE_SIGN_IDENTITY=-`).
- **Identificadores da família HeyChomp** (padronizados em 17/11/2026), todos com o mesmo prefixo para facilitar App Groups e Keychain compartilhado:

  | Produto | Identificador |
  |---|---|
  | App do Mac | `com.heychomp.mac` (antes `com.sieghart.app`) |
  | App do iPhone | `com.heychomp.ios` |
  | Widgets do iPhone | `com.heychomp.ios.widgets` |
  | App do Watch | `com.heychomp.ios.watchkitapp` |
  | Testes do Mac | `com.heychomp.mac.tests` |
  | App Group | `group.com.heychomp` |
- Todo texto na tela usa `tr("português", "English")` (`Shared/AppLanguage.swift`): português só com o aparelho em português, inglês em qualquer outro. Os textos das permissões ficam em `Shared/InfoPlist.xcstrings`.
