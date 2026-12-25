# Conferência do motor com as CLIs reais

Os formatos abaixo foram escritos pela documentação e só testados com processos simulados. Rode esta lista com `codex` e `claude` instalados e logados **antes de ligar o motor para alguém**. Anote a versão de cada CLI (`codex --version`, `claude --version`) e o resultado de cada item.

Os comandos gastam a cota das suas contas. Rode numa pasta vazia.

## Claude Code

- [ ] **Flags aceitas.**
  - Comando: `echo "Responda só: ok" | claude -p --output-format stream-json --verbose --permission-mode plan`
  - Esperado: linhas JSON, uma delas com `"type":"result"`, e código de saída 0.
- [ ] **Fim da entrada.**
  - Comando: o mesmo de cima.
  - Esperado: o processo termina sozinho depois do EOF do stdin, sem Ctrl+C.
- [ ] **O modo `plan` conversa.**
  - Comando: `echo "Qual a capital de Pernambuco?" | claude -p --output-format stream-json --verbose --permission-mode plan`
  - Esperado: a resposta vem como texto, não como um plano à espera de aprovação. Se vier plano, trocar o modo em `ClaudeCodeDriver.arguments`.
- [ ] **Ferramentas do Mac por MCP.**
  - Passos: com o motor ligado, escolha Claude Code na conversa e peça "que horas é meu próximo evento?".
  - Esperado: a CLI chama `mcp__heychomp__…` e a resposta usa o resultado. No modo `plan`, confirme que a CLI não bloqueia as ferramentas do servidor.
- [ ] **O arquivo do MCP some.**
  - Comando: `ls ~/Library/Application\ Support/HeyChomp/Engine/tmp`
  - Esperado: nenhum `mcp-*.json` depois do turno, inclusive ao parar no meio.

## Codex

Conferido em 24/12/2026 com `codex-cli 0.179.0-alpha.5.1` (ChatGPT.app), pelo host real em teste.

- [x] **O servidor inicia com o MCP.**
  - Passos: com o motor ligado, escolha Codex na conversa e mande "oi". Durante o turno, rode `ps axww | grep "codex app-server"`.
  - Esperado: aparecem `-c mcp_servers.heychomp.url=…` e `bearer_token_env_var`. O token **não** aparece.
- [x] **O `-c` depois do subcomando vale.**
  - Passos: peça algo que use uma ferramenta do Mac.
  - Esperado: o Codex lista e chama as ferramentas do `heychomp`. Se não listar, mover o `-c` para antes de `app-server` em `CodexDriver.arguments`.
- [x] **Resposta de permissão.**
  - Passos: peça para criar um arquivo na pasta de trabalho. Teste "Permitir uma vez" e "Negar".
  - Esperado: o arquivo só aparece quando permitido, e o turno termina nos dois casos.
- [ ] **Limite de uso.**
  - Passos: quando o limite da conta for atingido, olhe o erro do turno.
  - Esperado: `codexErrorInfo` é lido como limite de uso e a conversa troca de modelo.
- [x] **Conversa continuada.**
  - Passos: mande "meu número é 42" e depois "qual é meu número?".
  - Esperado: responde 42 usando a mesma thread.

## Modelos locais e APIs

- [ ] **Última rodada sem ferramentas.**
  - Passos: com Ollama e depois LM Studio, faça um pedido que use várias ferramentas seguidas.
  - Esperado: a requisição final, que leva `tool_calls` no histórico e nenhum `tools`, não volta com erro 400.

## Encerramento

- [ ] **Nada fica rodando.**
  - Passos: feche o HeyChomp durante um turno do Codex e rode `pgrep -fl "codex|claude"`.
  - Esperado: nenhum processo iniciado pelo HeyChomp continua vivo.
