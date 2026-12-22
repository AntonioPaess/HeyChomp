# Task 2 report — conversa e persona chegam ao modelo

Status: DONE_WITH_CONCERNS. Commit: "feat(motor): conversa e persona chegam ao modelo".

## Implemented
- Core/Engine/ConversationWindow.swift: recent(_:limitChars:), block(_:), limit(contextTokens:) = min(24_000, HandoffPack.budget).
- DriverTurnInput: history, conversationID (== still compares tools by identity).
- TurnRunner.run(... conversationID:) fills input.history from the transcript, windowed for the current model; recomputed on model switch.
- OpenAI driver: system, history messages, request. Claude Code and Apple: block before the request. Codex: conversationID -> (threadID, model), max 32 (oldest dropped), cleared on process reset; reuse sends only handoff + request; new thread sends instructions + handoff + block + request; mapping forgotten if turn/start fails.
- EngineChatHosting.turn / EngineHost.send take instructions + conversationID; EngineChatGenerator.init(host:instructions:), production instructions reuse AdaAgentInstructions / CompanionSpecialistInstructions / specialistContextProvider (same calls as AppleLocalChatEngine). conversationID = first history message id; .system messages are not sent as history.

## TDD
RED: compile errors (ConversationWindow missing, history missing, knownConversations missing, host protocol mismatch). GREEN: EngineConversationTests 9/9; full suite "Test run with 669 tests in 155 suites passed" (base 660 + 9).
Tests: G33.09c/d/e, G33.10c, G33.11, G33.11b, G33.12, G33.12b, G33.13. Existing EngineHostTests adapted to new signatures.

## Concerns
- After a model switch the handoff pack still carries recent entries and the history block is also sent (some duplication, bounded by budgets).
- Production githubConnected is false (engine has no GitHub context); only specialistContextProvider (not specialistDataProvider) is used, per brief.
- Codex reuse sends no instructions on later turns (persona fixed per conversation); not verified against a real Codex.
- No TurnRunner-level test of history windowing on model switch.

## Fix round 1
Finding: the Codex thread was reused by conversationID + model only, so turns answered by another provider (or a chat history that diverged) never reached the thread.
Change (CodexDriver.swift): each stored conversation now records what the thread has seen (id of the last history entry, the request and the answer of the last finished turn). Reuse requires the same model and a history that ends with that entry followed by exactly this thread's request and answer (assistant text prefix match, so appended notes are fine); otherwise `thread/start` with the "Conversa até agora:" block. A turn that does not finish makes the thread be forgotten. 32 cap and generation guards untouched.
Tests added: G33.12c (turn answered by another provider gets new thread with block), G33.12d (Codex to Codex sequence of 3 turns reuses one thread), G33.12e (removed or replaced entry gets new thread). G33.11/12/12b adjusted to realistic histories (the fake Codex now emits an answer).
Commands: `xcodebuild ... test -only-testing:HeyChompTests/LogicTests/EngineConversationTests` -> 12 tests passed; `.../EngineCodexDriverTests` -> 16 passed; full suite -> "Test run with 672 tests in 155 suites passed", TEST SUCCEEDED.
Note: new tests were not run RED first in this round.
