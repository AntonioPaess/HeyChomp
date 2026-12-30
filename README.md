<div align="center">

<img src="HeyChomp/HeyChomp/Shared/Resources/ProviderAssets.xcassets/Companion-sig.imageset/portrait@2x.png" width="150" alt="Chomp, o companheiro do HeyChomp">

# HeyChomp

**Uma equipe de agentes que mora no notch do seu Mac.**

App nativo em Swift e SwiftUI. Usa as IAs que você já tem: Claude Code, Codex, Antigravity e Apple Intelligence.

</div>

> [!NOTE]
> **Em desenvolvimento.** Ainda não há versão para baixar. Quem quiser experimentar precisa [compilar pelo Xcode](#compilar).

![O Chomp come o cartão da resposta e a equipe aparece na borda da tela para reclamar](docs/imagens/com-fome.gif)

*Pergunte ao Chomp se ele está com fome.*

## O que é

Você fala ou escreve para o Chomp. Ele responde, usa as ferramentas do Mac ou passa o pedido para quem entende do assunto. A equipe trabalha com as contas de IA que você já usa, e o que gasta, envia, apaga ou publica pede a sua permissão.

## A equipe

![A tela Equipe do HeyChomp, com os seis personagens](docs/imagens/equipe.png)

| Quem | Cuida de |
|---|---|
| **Chomp** | Coordena a equipe e controla as ferramentas do Mac |
| **Rita** | Foco, pausas e saúde |
| **Ada** | Código: revisa, explica e escreve com você |
| **Gantt** | Agenda, diário e arquivos |
| **Elinor** | Finanças, a partir dos extratos que você importa |
| **Toni** | Assistente pessoal: acha lugares, escreve mensagens e prepara ligações |

## O que já funciona no Mac

**Conversar.** Por texto ou voz, com um agente ou com a equipe toda. Pedido digitado recebe resposta no chat, sem áudio. Pedido por voz recebe resposta na tela e falada.

**Ligar para a equipe (experimental).** Uma chamada ao vivo pelo login do ChatGPT no Codex: ele ouve e fala, e a equipe do HeyChomp responde. Vale com um diretor, com a Diretoria ou com o grupo de um projeto, no Mac e no iPhone (com o Mac ligado). As permissões continuam na tela.

**Explicar desenhando.** Uma pergunta por voz pode virar uma aula curta na tela, com cartões, esquemas e narração. O Chomp desenha enquanto explica.

![O fim da aula sobre buracos negros, quando o buraco engole a tela](docs/imagens/buraco-negro.gif)

**Projetos com bots.** Cada projeto tem pasta, acessos e memória próprios. Os bots leem, criam, editam e movem arquivos, mandam para o Lixo e rodam comandos no Terminal, pedindo permissão. Em pasta com Git, dois bots podem trabalhar ao mesmo tempo, cada um numa cópia, e o app junta as partes.

**Do pedido ao PR.** O app mostra o que cada tarefa mudou, com comentário na linha, desfazer e uma explicação feita por outra IA. Commit, envio e pull request saem por botão, sempre com a sua confirmação.

**Trocar de IA sem perder o fio.** Quando uma IA chega ao limite de uso, outra pode continuar o trabalho com o contexto da conversa.

**Seis ferramentas.** Uso de IA, Agenda, Timers, Keep Awake, Sistema e Áudio, na janela do app e no notch.

![Timers, Pomodoro e Keep Awake](docs/imagens/timers.png)

O app inteiro funciona em português e em inglês.

## iPhone e Apple Watch

Os dois apps estão neste repositório, com telas da equipe, foco, agenda, finanças e widgets. Com o iCloud ligado, as conversas com a equipe são as mesmas no Mac e no iPhone, o iPhone pede trabalho ao Mac ligado, e os pedidos de permissão do Mac podem ser respondidos no iPhone e no Watch. Os apps ainda estão em teste. Veja o [README do iPhone e do Watch](HeyChomp/iOS/README.md).

![Telas do app para iPhone](docs/imagens/iphone.png)

## Privacidade

- **Suas mensagens** vão para a IA que você escolheu. O HeyChomp não tem servidor próprio no meio do caminho.
- **A voz da equipe** é gerada por um serviço on-line da Microsoft, que recebe o texto a ser falado. O clima vem da Apple (WeatherKit); o Open-Meteo encontra a cidade e cobre quando a Apple não responde.
- **Chamada ao vivo**: sua voz e as respostas faladas passam pelo ChatGPT, na sua conta. O app explica isso antes da primeira ligação.
- **Extratos**: o arquivo não sai do aparelho. Com o iCloud ligado, os lançamentos ficam no seu iCloud para aparecer no Mac e no iPhone. Quando você pergunta à Elinor, os números necessários para responder vão para a IA escolhida. Ela só lê: não paga, não faz Pix e não pede senha de banco.
- **Dados do Apple Saúde** não passam pelo iCloud. No iPhone, só o modelo do aparelho os lê. No Mac, a Rita só os usa na conversa se você permitir na página dela; aí os números necessários vão para a IA escolhida.
- **Senhas e chaves** ficam no Keychain do macOS e são retiradas do resultado das ferramentas antes de ele chegar à IA.
- **Gastar, enviar, apagar e publicar** pedem permissão até no nível de acesso mais alto. Você pode escolher "Sempre para este bot" em uma ferramenta específica e desfazer nos Ajustes. Gasto não tem essa opção.
- **Conta** é opcional. O app funciona sem entrar com a Apple.

## Compilar

Você precisa de um Mac com macOS 14.6 ou mais recente e de um Xcode atual. O projeto é desenvolvido no Xcode 27.

```sh
git clone https://github.com/AntonioPaess/HeyChomp.git
cd HeyChomp/HeyChomp
open HeyChomp.xcodeproj
```

Escolha o esquema **HeyChomp**, selecione a sua equipe de assinatura e rode. Pelo terminal:

```sh
xcodebuild -project HeyChomp.xcodeproj -scheme HeyChomp -configuration Debug -destination 'platform=macOS' -derivedDataPath /tmp/heychomp-dd build
```

Na primeira abertura, o app ajuda a conectar as IAs e pede as permissões de que precisa. Os modelos da Apple exigem Apple Intelligence e uma versão recente do macOS. A nuvem privada da Apple também depende de uma autorização da Apple para a conta de desenvolvedor.

## Como o código se organiza

```text
HeyChomp/
├── HeyChomp/        App do Mac
│   ├── App/         Início e ciclo de vida
│   ├── Features/    Uma pasta por área: conversas, projetos, aulas, agenda, finanças…
│   ├── Core/        Motor dos agentes e serviços do sistema
│   └── Shared/      Componentes, modelos e recursos usados em mais de uma área
├── iOS/             Apps do iPhone e do Watch, com widgets
├── Cloud/           Função que revoga o acesso ao apagar uma conta Apple
├── Tests/           Testes em Swift Testing
└── Tools/           Scripts de projeto, instalação e ícones
```

Leia a [arquitetura](HeyChomp/ARCHITECTURE.md) antes de mexer na divisão entre as áreas e [como rodar os testes](HeyChomp/Tests/README.md) antes de enviar uma mudança.

## Licença

Código sob a [licença MIT](LICENSE). Partes adaptadas de outros projetos e marcas de terceiros estão nos [avisos de terceiros](HeyChomp/THIRD_PARTY_NOTICES.md).
