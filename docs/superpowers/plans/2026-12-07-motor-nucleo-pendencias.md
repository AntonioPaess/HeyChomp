# Pendências do núcleo do motor (para o plano de integração)

Fechamento do plano `2026-12-06-motor-nucleo.md` em 07/12/2026: 9 tarefas, revisão final aprovada após uma rodada de correções (`be0c253`), 574 testes passando.

## Requisitos obrigatórios do primeiro plano de integração

1. **Troca preventiva por uso:** ligar `UsageHeadroom` ao `TurnRunner` com uma fonte real de uso. Se todos os modelos estiverem sem folga, voltar à escolha só pelo registro de descanso; nunca mostrar "faça login de novo" nesse caso.
2. **Drivers reais com limite de travamento:** todo stream de driver precisa de prazo; é o único caminho que ainda pode travar em silêncio.
3. **Sleep injetado que respeita cancelamento** ao construir o `TurnRunner` de produção (senão o cronômetro de 30 min de cada cartão respondido fica vivo).
4. **Chaves de idempotência dos drivers:** únicas por ação e por agente; leituras com chave determinística podem ser negadas em turnos seguintes.
5. **Liberação de modelo:** chamar `TurnRunner.release(_:)` quando o usuário relogar.

## Pontos menores adiados (registro da execução)

- Task 1: minor (deferred): "connection" keyword broad; ordering network-before-refusal fragile, untested
- Task 1: minor (deferred): G31.02 restates the rule; hard-coded expected set would be sturdier
- Task 1: minor (deferred): pbxproj reorder noise from the sanctioned script
- Task 1: minor (deferred): 403→authentication debatable
- Task 1: minor (deferred): "sem rede" now unknown; "credentials" bare substring
- Task 2: minor (deferred): grok/cursor/opencode login paths unverified guesses
- Task 2: minor (deferred): hasStoredAPIKey/pccEntitled hard-coded false until vault/PCC tasks
- Task 2: minor (deferred): Ollama/LM Studio probes sequential (~1 s worst case)
- Task 2: minor (deferred): no test for SystemEngineEnvironment host guard; PCC window/other APIs not asserted
- Task 3: minor (deferred): record() overwrites `until` — later shorter failure can shorten a longer rest (e.g. auth distantFuture → 10 min)
- Task 3: minor (deferred): earliestReturn may return distantFuture when all rests are authentication — caller must treat as manual release; untested
- Task 3: minor (deferred): no test that release keeps the rate-limit streak; Codable round-trip doesn't assert streak
- Task 4: minor (deferred): backwards clock bypasses read backoff (UsageHeadroom.swift:247); document monotonic clock
- Task 4: minor (deferred): untested — all models without headroom → nil; 1440 vs 1441; empty windows; failures 3/4 waits; per-account isolation after failure
- Task 5: minor (deferred): normal (non-oversize) recent entry can be cut instead of skipped
- Task 5: minor (deferred): per-pass re-formatting/redaction (cache formatted text)
- Task 5: minor (deferred): model name not passed through SecretRedactor
- Task 5: minor (deferred): duplicate test ID "G31.16" (many-steps test) — rename in final wave (G31.18 is taken by Task 6; use "G31.16b")
- Task 5: minor (deferred): non-converging 4-pass fallback drops all history; empty "Passos concluídos" title when all no-effect steps skipped
- Task 6: minor (deferred): keyword false positives — "compar"→compartilhar, "programa", "janela"/"window"
- Task 6: minor (deferred): no test pins exact RoutingTable.default routes (only guard now that JSON was skipped)
- Task 6: minor (deferred): G31.21 lacks applePCC (needsNetwork) offline exclusion case
- Task 7: minor (deferred): concurrent check() with same key can both allow before markCompleted (caller contract); markCompleted doesn't drop pending
- Task 7: minor (deferred): ask dedup by key only; userInitiated screenRead caller-asserted; gate doesn't stamp its own ask time; Clock name shadows stdlib
- Task 7: minor (deferred): answer() on an expired request is a silent no-op — Task 9 should surface "expirou"
- Task 8: minor (deferred): stray "{" before the JSON picks wrong object → .done; 160-char step clip and needs_user/blocked lightly tested
- Task 8: minor (deferred): G31.29 SlowJudge (31 s, ignores cancel) keeps running after the test; formatting not re-indented
- Task 9: minor (deferred): expireStale() never resumes the runner's permission waiter — integration must forward expired keys to respond(allow:false)
- Task 9: minor (deferred): permissionWaiters keyed by idempotency key only (one turn per runner assumed)
- Task 9: minor (deferred): unreachable fallback says "Turno cancelado." for a non-cancel path
- Task 9: minor (deferred): no stall guard on driver streams — real driver plans must bound them
- Task 9: minor (deferred): continuation input always handoff nil — second continuation after a switch relies on driver session
- Task 9: minor (deferred): tool allowed in an attempt that finishes without stepCompleted is never markCompleted
- Final: minor (deferred): sk-or- pattern lacks \b/min length (over-matches "risk-or-reward"); bearer pattern redacts prose; short retry re-asks a denied card; timer exits early only with cancellation-aware injected sleep; replaced card clears newer gate entry; onCancel responds by key only; deterministic read keys could be denied in later turns; missing driver gets pointless 3 s retry
- Final: texto de espera genérico; deveria nomear modelo, causa e horário ("aguardando reset do Codex às 14h").
- Final: texto parcial de uma tentativa que falhou não entra no pacote de contexto.
- Final: `.claude.json` é sinal fraco de login do Claude.
- Final: preferências por bot impossíveis (overrides por papel); chavear por `AgentRef.id`.
- Final: `completedKeys` global entre agentes.
- Final: o Review Focus 3 do plano diz descanso escalonado para `resetsAt` vencido; o spec e o código usam 1 h.
