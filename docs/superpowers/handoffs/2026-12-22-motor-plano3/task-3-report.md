# Task 3 report: ferramentas do Mac para todos os provedores

Status: DONE_WITH_CONCERNS. Commit: feat(motor): ferramentas do Mac para todos os provedores.

## Implemented
- Core/Services/AI/MacToolCatalog.swift: 13 tools per the table; executor translates ask_agent -> ask_<agent> (validated against ada/rita/gantt/elinor/toni), query capped at 300, minutes clamped 0...1440, userText as original, confirmed nil. `production()` calls `SpatialAssistantCoordinator.activeInstance?.executeModelTool(..., usesAudio: false)`, else "O HeyChomp ainda está abrindo.".
- ToolProvider: new `userInitiated` requirement with default false; MacToolCatalog applies it only to read_screen/screen_controls using `ScreenSemanticInspector.isScreenInspectionIntent`, plus a small complement (look verb + tela/screen, honoring negation) because the existing detector does not match "olha minha tela".
- ToolSession.init: `currentProvider` (Ruling A) and `screenShared` (defaulted). After a .screenRead tool runs (confirmed != false) with a non-local provider (not appleOnDevice/ollama/lmStudio), calls `screenShared`.
- TurnRunner: `screenShared` param, ProviderBox set at the top of each attempt, passes tools.userInitiated, currentProvider and screenShared to the session.
- EngineHost: ObservableObject, `@Published screenSharedWith`, `noteScreenShared` (cleared after 10 s, generation-guarded), `tools` init param (production passes MacToolCatalog), relay used to wire the runner before self exists.

## Tests
- New EngineMacToolsTests: G33.14, G33.15, G33.16, G33.17, G33.17b, G33.17c. EngineHostTests: G33.17d.
- RED: tests were written after the code by mistake; instead a mutation run (screenShared check inverted + userInitiated forced false) failed G33.17, G33.17b, G33.17c with 6 issues; mutation reverted, then GREEN: 6/6.
- Full suite: 679 tests, one failure G32.24 (known flaky); rerun of EngineUsageSourceTests+EngineHostTests+EngineToolTests: 32/32 pass. HeyChomp scheme build: BUILD SUCCEEDED.

## Concerns
- No island indicator added (no obvious spot); only the published value `EngineHost.screenSharedWith`.
- Production wiring: nothing outside EngineHost consumes screenSharedWith yet.
- G33.17b is tested at runner level (callback) plus host-level expiry (G33.17d), not through a real remote driver.
- Core/Engine imports: only Foundation (Linux-portable) preserved.

## Fix round 1
- Removed the local complement from MacToolCatalog; `asksToLookAtScreen` now calls only `ScreenSemanticInspector.isScreenInspectionIntent`.
- Added "olha minha tela", "olha a minha tela", "olhe minha tela", "olhe a minha tela" to the detector's patterns ("look at my screen" was already there). No other detector change.
- G33.17c now has negatives ("olha, não precisa ver minha tela", "check if screen recording is on", "veja se a tela de login está certa") plus detector-level positives.
- Command: full HeyChomp-Checks `test`. Output: "Test run with 679 tests in 156 suites passed" / TEST SUCCEEDED (covers ProductPolishTests and SpatialAssistantTests, which use the detector).
