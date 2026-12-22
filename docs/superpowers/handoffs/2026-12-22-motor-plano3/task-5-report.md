# Task 5 report
Implemented AppleTextGenerating.stream(..., tools:), AppleToolBridge (describe/forward), private HeyChompModelTool (FoundationModels Tool "heychomp_tools", registered only when tools non-empty) in Core/Services/AI/AppleEngineDriver.swift. Driver passes input.tools. No second call budget: relies on ToolSession's 12-call limit.
Tests: G33.21b/22b/23b added in EngineAppleDriverTests; FakeApple (and FakeAppleText in EngineHostTests) updated.
RED: first run failed to compile (protocol/AppleToolBridge missing), TEST FAILED. GREEN: EngineAppleDriverTests 6/6; full suite 687 passed (base 684 + 3); HeyChomp scheme BUILD SUCCEEDED.
