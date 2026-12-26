# Pendências do plano 2 (drivers reais) para o plano 3

Branch `feature/motor-integracao`, 08/12/2026. O plano 2 terminou com 646 testes passando. A revisão final e a rodada de correções foram aprovadas. O motor só roda com `useAgentEngine` ligado, e a preferência continua desligada e sem tela.

## Antes de ligar `useAgentEngine` para alguém

- **Memória e persona.** O chat do motor não manda a conversa ao modelo, só o pedido atual. As instruções da persona vão vazias, e o Codex abre uma thread nova a cada turno. É preciso decidir como reaproveitar a thread e como passar a persona de cada agente.
- **Nome do modelo.** As rotas usam `model: "default"`. O Codex e o Claude Code já omitem esse nome, mas OpenAI, Ollama e LM Studio precisam da escolha de modelo do plano 3.
- **Flags do Claude Code.** `-p --output-format stream-json --verbose --permission-mode plan` ainda não foi conferido numa CLI instalada. Também falta confirmar se o modo `plan` responde conversa direto e se o EOF do stdin funciona de verdade.
- **Codex ao vivo.** Falta testar com um Codex real o formato da resposta de permissão, as chaves de `codexErrorInfo` e a thread persistida a cada turno, que pode aparecer no histórico do Codex.
- **Prontidão e preferência.** `readiness` é sempre `.available`, e o gerador é escolhido quando o view model é criado, então ligar a preferência só vale ao reabrir o app.
- **Driver em silêncio.** Sem reserva, um driver que não responde leva cerca de 25 min até falhar, entre retry, descanso e esperas. O caminho do motor não tem prazo no view model e depende da guarda de 90 s, que agora é renovada por `.activity`, e do botão parar.
- **Netos dos processos.** Só o filho direto é encerrado. Comandos que o Codex abre podem sobreviver a ele, e a correção é usar um grupo de processos com `killpg`.
- **Main actor e hosts duplicados.** O `refresh()` faz leituras do Keychain no main actor e cerca de 0,5 s de sondas em localhost a cada turno. Cada `EngineChatGenerator.production()` cria o próprio `EngineHost`, e todos gravam os mesmos arquivos.
- **Encerramento no quit.** O `shutdownAll` só roda no caminho `.terminateLater`. Dá para movê-lo para antes do `guard let clipboard`.

## Pode esperar

- **EngineIO:**
  - o tratador de stderr gira por até 0,5 s depois do EOF;
  - pode sobrar um filho órfão quando o `weak self` some;
  - cria uma Task de vigia por evento;
  - o separador de linhas é quadrático;
  - os testes fazem polling.
- **OpenAI-compatível:**
  - o limite de 4 KiB é por linha;
  - o ramo de timeout não tem teste;
  - em G32.07 a chave é igual ao texto vazado.
- **Keychain:** item bloqueado ou negado vira `nil`, o update não troca a acessibilidade e falta um teste de gravar duas vezes.
- **Codex:**
  - aprovação repetida para o mesmo item;
  - não emite `.stepCompleted`;
  - as causas de falha vêm de texto em português;
  - o retry de `ensureConnected` não tem limite;
  - o timeout de 30 s do `turn/start` derruba todos os turnos;
  - há janelas de reentrância na regra de "único usuário";
  - G32.16f chama um método interno;
  - G32.16b faz polling.
- **Claude Code:** o `clock` não é usado, e um `result` sem campos conta como sucesso.
- **Uso:** a leitura do começo do turno é reaproveitada depois de esperas longas, e há lacunas e duplicação nos testes. A Task de leitura não é cancelada junto com o turno, e `readUsage` ficou interno só por causa dos testes.
- **Apple:**
  - um snapshot que não estende o anterior faz o `.text` concatenado divergir do `.finished` e não emite `.activity`;
  - faltam testes de erro genérico, resposta vazia, handoff nas instruções e cancelamento.
- **Host:**
  - o arquivo temporário recebe 0600 depois da escrita (a pasta é 0700);
  - load e save engolem erros, e um arquivo corrompido zera o `GateState`;
  - dois `refresh()` sobrepostos podem deixar um driver sem `shutdown`;
  - o `finishTurn` pode regravar um ledger antigo no disco;
  - o seed de `completedOrder` em estado antigo segue a ordem lexicográfica;
  - `dropIndefiniteRests` apaga o `streak`.
- **Testes:**
  - G32.29 força `userChoice`;
  - os títulos G32.33 estão repetidos;
  - G32.37 e G32.38 dependem de tempo;
  - não há teste determinístico da corrida do `refresh()` com um turno ativo.
