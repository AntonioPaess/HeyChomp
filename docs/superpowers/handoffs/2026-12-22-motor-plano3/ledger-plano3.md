# SDD ledger — plan: docs/superpowers/plans/2026-12-08-motor-ferramentas-e-telas.md
Branch feature/motor-ferramentas from 4299508 (feature/motor-integracao + plan 3). Spec: docs/superpowers/specs/2026-12-01-motor-de-agentes-design.md. Base tests 646.

## Preflight scan
| Pair / task | Produces vs consumes | Finding |
|---|---|---|
| T1↔T2 ProviderDriver.swift | T1 adds DriverTurnInput.tools; T2 adds history, conversationID | compatible, sequential |
| T1↔T3 ToolSession init | T3 adds currentProvider to T1's init | ruling A |
| T1↔T3 userInitiated | T1 says call() always userInitiated:false; T3 G33.17 needs read_screen userInitiated true on explicit request | conflict → ruling B |
| T1↔T4/T5/T6 | ToolSession.call/specs consumed by drivers and MCP endpoint | consistent |
| T2↔T4 OpenAICompatibleDriver | T2 messages history; T4 tools loop on same body | sequential, consistent |
| T2↔T6 Codex/Claude drivers | T2 thread reuse/history block; T6 MCP args/bind | sequential, consistent |
| T2↔T8↔T10 EngineChatGenerator | T2 init(host:instructions:); T8 permission center; T10 production() shared host | consistent if each keeps prior init params |
| T7↔T9 EngineHost | T7 models()/settings/update; T9 consumes via EngineHostControlling | consistent |
| T8↔T10 LocalChatViewModel | T8 engineChoice per conversation; T10 live preference swap | consistent |
| T3 self | 13 tools table vs G33.14 "treze" | agrees |
| T6 self | G33.29 opens a localhost socket vs "sem rede real" | plan exempts explicitly — ruling C |
| T10 self | G33.46 real /bin/sh process vs "sem processos externos" | plan exempts explicitly — ruling C |
| T9 self | touches WorkspaceView/WorkspaceViewModel (design session area) | spec §9.6 accepts small conflicts |
| T5 self | changes AppleTextGenerating signature; existing G32.26-28 fakes must update | expected |
Ruling A: T3 adds `currentProvider: @Sendable () async -> ProviderID? = { nil }` as a defaulted ToolSession.init param — keeps T1 tests valid — cost: none.
Ruling B: T1's ToolSession.init gets `userInitiated: @Sendable (EngineToolSpec, String) -> Bool = { _, _ in false }`; call() sets ActionRequest.userInitiated from it; T3 supplies the screen-request detector — spec §9.5 wins over T1's literal "userInitiated: false" — cost: one extra init param.
Ruling C: G33.29 (127.0.0.1 socket) and G33.46 (/bin/sh child) are the only allowed real-IO tests, as the plan states — cost: slight flake risk on CI-less local runs.
Task 1: dispatched implementer (sonnet), base 4299508, with ruling B
Ruling D: user wants bots runnable 24h on a cloud VPS (spec stage 3) — carry to Task 6 and Task 10: keep Core/Engine Linux-portable (`#if canImport(Darwin) import Darwin #else import Glibc`, posix_spawn is POSIX), Network-only code stays app-side — cost: a few #if lines.
Task 1: implementer hit usage limit mid full-suite (uncommitted work kept); resumed same agent after reset
Task 1: implementer DONE_WITH_CONCERNS (2211471), 657 tests; G32.24 flaky (pre-existing, seen with changes stashed) — note for final review
Task 1: review 1 — spec ✅, quality needs fixes (head 2211471): Important — (1) session tool waiting on card/slow executor trips 90 s idle watchdog → timeout+retry+new card; (2) session effect not counted as produced → no-handoff retry can repeat effect.
Ruling: no RED run accepted for Task 1 (tests exist and cover behaviour; fix round adds a late-answer test) — cost: weaker evidence tests can fail.
Task 1: minor (deferred): reentrant identical effect calls both execute under .allow (reserve key before authorize); fallback step key reads calls after awaits; every authorize false says "Negado pelo usuário." even for gate deny/expiry; internal history steps force handoff/FinishCheck noise; G32.24 flake → KNOWN_ISSUES.
Ruling E: fix round used G33.09/09b/10 which collide with the plan's Task 2 ids — later tasks keep the plan's names but append a letter suffix when an id is taken (e.g. G33.09c), checked by grep before writing — cost: cosmetic.
Task 1: fix round 1/5 (2 addressed, 0 open — watchdog paused during session calls; session effect counts as produced; commits 2211471..1855100)
Task 1: minor (deferred): ToolActivity counter spans attempts → a hung in-flight call from a failed attempt disables the watchdog for the next one (liveness; consider per-attempt counter or executor timeout); effect still running when driver fails isn't counted as produced (treat activity.busy as produced); G33.09/09b real-sleep 50 ms margins may flake.
Task 1: complete (commits 4299508..1855100, review clean)
Task 2: dispatched implementer (sonnet), base 1855100, rulings D+E
Task 2: implementer DONE_WITH_CONCERNS (1e56d32), 669 tests; zip was briefly staged then removed via amend — verified not in commit
Task 2: review 1 — spec ✅, quality needs fixes (head 1e56d32): Important (plan-literal) — reused Codex thread misses turns answered by another provider (fallback) or diverged history.
Ruling: fix the plan-literal Codex reuse rule — spec §2.2 "qualquer modelo pode assumir uma conversa" is binding over the plan's "mesma conversa e mesmo modelo" — reuse only when the thread has seen input.history up to its own last answer; otherwise new thread with the block — cost: more thread/starts after fallbacks.
Task 2: minor (deferred): reused thread keeps stale app context; githubConnected hard-coded false (Ada told to connect GitHub); handoff + history block duplicate transcript after switch; Codex eviction FIFO not LRU; remember() lacks generation check after await; concurrent turns same conversation share sinks; newest entry > limit empties window; app context to cloud providers unredacted (cheap SecretRedactor — triage in final review); tests missing TurnRunner history e2e, Claude/Apple block, forget-on-failure.
Task 2: fix round 1/5 (1 addressed, 0 open — Codex reuses only threads that saw the full conversation; commits 1e56d32..26a6f65)
Task 2: minor (deferred, fix before merge): cancel and stream-ended exits don't forget the thread (ghost turn) — CodexDriver.swift:194-198; prefix match accepts empty answer / short shared prefix; seen stores full text per conversation; tests missing forget paths, note-suffix, redaction in canReuse.
Task 2: complete (commits 1855100..26a6f65, review clean)
Task 3: dispatched implementer (sonnet), base 26a6f65. Ruling F: production run uses executeModelTool(…, usesAudio: false) — project rule: typed chat gets no audio — cost: none. Ruling G: screen userInitiated uses ScreenSemanticInspector.isScreenInspectionIntent via a ToolProvider-supplied closure — reuse existing detector — cost: protocol grows by one defaulted member.
Task 3: implementer DONE_WITH_CONCERNS (f4057ad), 679 tests; RED via mutation; detector complemented locally; no island UI (value published only)
Task 3: review 1 — spec ✅, quality needs fixes (head f4057ad): Important — local screen-intent complement diverges from coordinator (card skipped but read refused for "olha minha tela") and widens bypass (mid-sentence negation, passing mentions).
Ruling H: one shared detector — drop MacToolCatalog complement; add exact phrases "olha/olhe (a) minha tela" to ScreenSemanticInspector.isScreenInspectionIntent (also improves voice path) — cost: voice path recognizes one more phrase.
Task 3: minor (deferred): refusal texts count as effects/screen-shared (map known refusals → confirmed:false); lmStudio not in G33.17b; start_break minutes clamped like keep_awake.
Task 3: fix round 1/5 (1 addressed, 0 open — one shared screen detector; commits f4057ad..226d067)
Task 3: minor (deferred): new detector phrases unanchored (mid-sentence negation still matches); existing broad detector substrings ("na minha tela", "nessa tela", "on my screen") open the card bypass on passing mentions — pre-existing, shared with coordinator; hasNegatedIntent only at sentence start.
Task 3: complete (commits 26a6f65..226d067, review clean)
Task 4: dispatched implementer (sonnet), base 226d067
Task 4: implementer DONE_WITH_CONCERNS (2118514), 683 tests, RED captured; used G33.21 (Task 5 must suffix)
Task 4: review 1 — spec ✅, quality needs fixes (head 2118514): Important — text across tool rounds concatenated without separator ("Vou verificar.Faz sol").
Task 4: ⚠️ parse("") → Task 1 report says empty argumentsJSON treated as {} — resolved.
Task 4: minor (deferred): no cancel check at loop top / no cancel test; .activity not asserted; 9th-round empty → "Resposta vazia" misleading; name += may double on servers repeating full name; missing index merges calls; 9th request keeps tool_calls history without tools (verify Ollama/LM Studio in Task 10); ScriptedEngineHTTP file-scope internal.
Task 4: fix round 1/5 (1 addressed, 0 open — "\n\n" between tool rounds; commits 2118514..5a2ff07)
Task 4: complete (commits 226d067..5a2ff07, review clean)
Task 5: dispatched implementer (sonnet), base 5a2ff07
Task 5: implementer DONE_WITH_CONCERNS (6e3f55b), 687 tests; FM tool compile-checked only
Task 5: review 1 — spec ✅, quality approved (head 6e3f55b)
Task 5: minor (deferred): describe() lacks call-format hint/types; tool args not clipped on entry; FM tool registration/cancel untested (needs real model).
Task 5: complete (commits 5a2ff07..6e3f55b, review clean)
Task 6: dispatched implementer (opus — network/security), base 6e3f55b; rulings: endpoint Linux-portable, constant-time token compare, token never in args/logs, config deleted on all exits
