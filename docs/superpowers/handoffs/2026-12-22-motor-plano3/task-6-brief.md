### Task 6: Servidor MCP local para as CLIs

**Files:**
- Create: `HeyChomp/HeyChomp/Core/Engine/MCPToolEndpoint.swift`, `HeyChomp/HeyChomp/Core/Services/AI/LocalMCPServer.swift`
- Modify: `Core/Engine/CodexDriver.swift`, `Core/Engine/ClaudeCodeDriver.swift`, `Core/Engine/ChildEnvironment.swift`, `Core/Services/AI/EngineHost.swift`
- Test: `HeyChomp/Tests/SwiftTesting/Core/EngineMCPTests.swift`

**Interfaces:**
- Produces:
  - `actor MCPToolEndpoint`:
    - `func newToken() -> String`: 32 bytes aleatórios em hex, um por driver;
    - `func bind(_ token: String, to session: ToolSession?)`;
    - `func handle(token: String?, body: Data) async -> (status: Int, body: Data?)`.
    - JSON-RPC 2.0. `initialize` responde com `protocolVersion` (o mesmo valor que o cliente pediu), `capabilities.tools = {}` e `serverInfo.name = "heychomp"`.
    - `tools/list` lista os `specs` da sessão ligada, no formato `{name, description, inputSchema}`.
    - `tools/call` responde `{content:[{type:"text", text}], isError:false}` usando `session.call`.
    - `ping` responde `{}`, e notificações sem `id` respondem 202 sem corpo.
    - Token ausente ou desconhecido: 401. Token sem sessão ligada: `tools/list` vazio, e `tools/call` devolve "Nenhum turno ativo.".
  - `final class LocalMCPServer`, no app:
    - `NWListener` só em `127.0.0.1`, numa porta efêmera, com HTTP/1.1 mínimo (só `POST /mcp`);
    - lê o token de `Authorization: Bearer …`;
    - corpo até 1 MiB; acima disso, 413;
    - `var url: URL?`, `start()`, `stop()`;
    - o `EngineHost` o inicia junto e o encerra no `shutdown`.
  - Drivers:
    - `CodexDriver.init(…, mcp: MCPLink?)` e `ClaudeCodeDriver.init(…, mcp: MCPLink?)`, com `struct MCPLink: Sendable { var url: URL; var token: String; var endpoint: MCPToolEndpoint }`.
    - O driver liga a sessão do turno (`bind`) no começo do turno e solta (`bind(token, to: nil)`) no fim.
    - **Codex:** o `app-server` sobe com `-c mcp_servers.heychomp.url="<url>"` e `-c mcp_servers.heychomp.bearer_token_env_var="HEYCHOMP_MCP_TOKEN"`. O token vai só na variável de ambiente `HEYCHOMP_MCP_TOKEN`, que entra na lista permitida do `ChildEnvironment` só para esse driver.
    - **Claude Code:** um arquivo `mcp-<uuid>.json` com permissão 0600 numa pasta 0700 em `stateDirectory/tmp`, com `{"mcpServers":{"heychomp":{"type":"http","url":…,"headers":{"Authorization":"Bearer …"}}}}`. Os argumentos ganham `--mcp-config <caminho> --allowedTools mcp__heychomp`, e o arquivo é apagado no fim do processo.
    - As formas exatas das flags ficam para conferir com as CLIs reais na Task 10.

- [ ] **Step 1: Testes que falham** (pelo `handle`, sem rede)
  - `G33.24 initialize e tools/list com token ligado`: `tools/list` devolve os nomes dos `specs`.
  - `G33.25 sem token ou com token errado responde 401 e não executa`: o executor não é chamado.
  - `G33.26 tools/call executa pela sessão e passa pela tomada`: uma ferramenta com efeito chama `authorize`.
  - `G33.27 Codex sobe com o servidor MCP e o token só no ambiente`: os argumentos contêm `mcp_servers.heychomp.url`, nenhum argumento contém o token, e o ambiente contém `HEYCHOMP_MCP_TOKEN`.
  - `G33.28 Claude Code recebe o arquivo de configuração e ele some no fim`: o caminho está nos argumentos, o arquivo tem permissão 0600 durante o turno e não existe depois.
  - `G33.29 servidor real escuta só em localhost`: inicia o `LocalMCPServer` e confere que `url.host == "127.0.0.1"`. É o único teste que abre um socket, e só local.
- [ ] **Step 2–4.** Suítes `EngineMCPTests`, `EngineCodexDriverTests` e `EngineClaudeDriverTests`.
- [ ] **Step 5: Commit** `feat(motor): servidor MCP local para as CLIs`.

