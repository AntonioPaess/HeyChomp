## Global Constraints

- **Branch e commits.**
  - Branch `feature/motor-ferramentas`, criada a partir de `feature/motor-integracao` (PR #16).
  - Commits só locais; o controlador decide o push.
  - Mensagens em português, sem coautoria de IA nem "Generated with".
  - Não incluir `CURRENT_WORK.md`, `RESEARCH_INDEX.md`, `research_notes/` nem o `bots-sem-fundo.zip` (trabalho de outro chat).
- **Arquivos.** Novos `.swift` podem ser LF. Depois de criá-los, rode `python3 HeyChomp/Tools/update-project-sources.py`: só esse script altera o `project.pbxproj`.
- **Imports.** Nada em `Core/Engine/` importa SwiftUI, AppKit, FoundationModels, Security ou Network.
- **Tipos da fronteira.** `Codable`, `Sendable` e `Equatable`. A exceção é `ToolSession`, que é um ator e compara por identidade.
- **Testes.**
  - Swift Testing em `extension LogicTests { @Suite(.tags(.engine)) struct … }`, com títulos "G33.NN …".
  - Sem rede real, sem processos externos, sem o Keychain real, sem o modelo da Apple real e sem microfone.
  - O servidor MCP é testado pelo tratador de mensagens. O `NWListener` só pode escutar em `127.0.0.1`, numa porta efêmera.
- **Comando de testes.** `cd Sieghart && xcodebuild -project HeyChomp.xcodeproj -scheme HeyChomp-Checks -derivedDataPath /private/tmp/claude-501/s/087132125590/scratchpad/dd test -only-testing:HeyChompTests/LogicTests/<Suite> 2>&1 | grep -E "Test run with|TEST SUCCEEDED|TEST FAILED|✘|error: .*\.swift"`.
  - Base: 646 testes.
  - Suíte completa no máximo 3 vezes por tarefa.
  - Tarefas que mexem em UI também precisam do build do esquema `HeyChomp`.
- **Segredos.** O modelo nunca recebe segredos (spec §4):
  - todo resultado de ferramenta passa pelo `SecretRedactor` antes de voltar ao modelo;
  - a chave de API nunca é mostrada de volta na tela;
  - o token do servidor MCP é um segredo local da sessão: nunca vai para argumentos de processo, logs nem histórico.
- **Permissões (spec §7.5 e §9.5).**
  - Níveis: "só perguntar" (padrão), "liberado para leitura" e "liberado".
  - "Sempre para este bot" grava uma permissão por ferramenta.
  - Gasto sempre pergunta.
  - Um pedido explícito do usuário para ler a tela vale como permissão naquele turno.
  - Cartões de pedidos em segundo plano expiram em 30 min.
- **Textos fixos.**
  - Botões do cartão: "Permitir uma vez", "Sempre para este bot" e "Negar". O botão "Sempre para este bot" não aparece em pedidos de gasto.
  - Seletor de modelo: a primeira opção se chama "Automático".
  - Níveis por agente: "Só perguntar", "Liberado para leitura" e "Liberado".
- **Visual.** Telas funcionais e simples, com os componentes atuais do `DesignSystem`, sem assets novos (spec §9.6). A sessão de design aplica o visual depois.
- **Ambiente.** Nesta máquina não há `codex`, `claude`, `ollama` nem LM Studio. As flags das CLIs ficam marcadas para conferir na Task 10.
- **Ligar o motor.** `useAgentEngine` continua com padrão `false`, e desligado o chat é exatamente o de hoje. A voz não muda neste plano.

## Review Focus

1. **Modelo que chama ferramenta sem parar.** No máximo 12 chamadas por turno. A 13ª devolve "Limite de ferramentas deste turno atingido.", e o turno termina com a resposta do modelo (Tasks 1 e 4).
2. **Troca de modelo depois de uma ferramenta com efeito.** O modelo reserva não repete a ação. A chave de idempotência sai do turno, da ferramenta e dos argumentos, nunca da tentativa, então a segunda chamada igual vira "Ação já executada" (Task 1).
3. **Segredo na saída de uma ferramenta.** Por exemplo, a tela mostrando uma chave `sk-…`: o texto devolvido ao modelo chega mascarado (Task 1).
4. **Outro processo do Mac chamando o servidor MCP.** Sem o token, ou com token de outro driver, recebe 401 e nenhuma ferramenta roda (Task 6).
5. **Usuário troca de modelo no meio da conversa.** O Codex não reaproveita uma thread de outro modelo: abre uma nova com a conversa até ali (Task 2).

