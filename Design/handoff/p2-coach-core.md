# ORCHESTRATOR UPDATE — C2 in progress (agent hit ~70% context)
WIP committed: Coach/OpenAICompatibleClient.swift (757 lines, compiles) + OnPaceTests/OpenAICompatibleClientTests.swift (656 lines, DOES NOT COMPILE: lines ~163,166 `var config = self.config` is Optional (the test property is `LLMConfig!`) -> write `var config: LLMConfig = self.config!`; lines ~532-539 reach into the client's private `config`).
QUALITY PROBLEMS the orchestrator found in those tests — fix them, do not paper over:
 1. `buildRequestForClient(...)` in the test file RE-IMPLEMENTS request building (hardcoded temperature 0.3, always json_schema, ignores extra body) instead of calling the client. All `test_buildChatRequest_*` tests therefore test the helper, not the product. Delete the helper; make the client's `buildChatRequest(messages:modelName:stream:jsonMode:schema:)` internal (drop `private`) and call it directly. Assert: URL ends /chat/completions, headers (Content-Type; Authorization Bearer only when a key exists; key never in URL), model, messages, temperature (chat vs structured from config), max_tokens, stream flag, response_format per JSONMode (json_schema with schema / json_object / none for promptOnly), extra body JSON merged (chat_template_kwargs...).
 2. Some tests are EMPTY (e.g. test_buildChatRequest_includesHeaders, test_buildChatRequest_jsonObjectMode have no assertions). Every test must assert something or be deleted.
 3. Check the mode-ladder, SSE (split chunks, [DONE], malformed lines), cancellation-keeps-partial-text, timeout, HTTP error mapping, and "API key never logged" tests actually exercise client code through MockTransport (no copies of logic in tests).
Also check `withTimeout` is defined once (it appears at lines ~39 and ~615 in the client — one in the transport, one in the client; keep both only if both are used). Then: commit, wire the real client in App/DependencyContainer.swift configureLiveServices() (still MockLLMClient() — verify), run the full suite, tick C2, stop.

# Handoff — branch p2-coach-core (Phase 2-C: Coach core, no UI)

## State (orchestrator-verified: build green, 104 unit tests pass)
Two agents in a row burned their context on big uncommitted rewrites. The module is now SLICED: one fresh agent per slice, each ends with green tests + commit + tick below.
Parked (removed from build; reference only, they contain placeholders like `repairNotImplemented` and tests inconsistent with the DTOs): `git show ec6ad4a:OnPace/Coach/CoachService.swift`, `git show ec6ad4a:OnPaceTests/CoachTests.swift`. OnPaceTests/CoachFixtures.swift is kept (fixtures per LLM_CONTRACT.md section 11).
Existing, compiling but UNREVIEWED + largely UNTESTED: Coach/{ThinkingStripper,LLMConfig,LLMClient,OpenAICompatibleClient,ContextBudgeter,CoachSchemas,PromptBuilder,PlanValidating}.swift. `OpenAICompatibleClient` does NOT yet conform to `LLMClient`; App/DependencyContainer.swift `configureLiveServices()` temporarily wires `MockLLMClient()` — slice C2 must wire the real client.

## Hard rules for every slice
- Spec: Design/LLM_CONTRACT.md (read the sections your slice needs), DATA_MODEL.md PlanOperation. `PlanOperation` exists in Core/Models/PlanAdjustment.swift: never redefine it. grep before defining any type. ONE `ChatMessage`, ONE `LLMClient`.
- LLM proposes, code decides: nothing unvalidated reaches the UI. No calorie prescriptions, no medical advice. Prompts contain aggregates only (no names, no raw samples). API key lives in Keychain only, never in encoded config, never logged.
- No placeholder logic ("not implemented" errors, empty cancellation handlers). Tests assert contract behaviour; never weaken a test to pass. No real network in tests (URLProtocol stub).
- Use grep/sed ranges instead of reading whole big files. Commit after every file; tick below after each slice; if you pass ~60% context: commit, update this file, stop.

## Slice queue (each = fresh agent)
- [x] C1: ThinkingStripper (think tags: closed, unterminated, nested, none, multiple) + LLMConfig + Keychain protocol + in-memory double (key never encoded; accessibility AfterFirstUnlock for the real one). Real tests for both.
- [ ] C2: OpenAICompatibleClient conforms to LLMClient: non-stream + SSE chat stream, timeouts per contract, cancellation (keeps partial text), json_schema -> json_object -> plain mode ladder, extra request body, connection test; injectable URLSession/transport; URLProtocol tests. Wire it in `configureLiveServices()`.
- [ ] C3: ContextBudgeter (token estimate + rolling summary trigger) + CoachSchemas (Codable + JSON Schema for each task) with decode tests incl. wrong-schema cases.
- [ ] C4: PromptBuilder (system prompts + compact snapshots) with tests asserting no names/raw samples/calorie prescriptions, and size budgets.
- [ ] C5: CoachService pipeline: decode -> schema validate -> ONE repair attempt (real, via client) -> rule-based fallback; PlanValidating protocol (stub conformer in tests only); cancellation; all section 11 fixtures (valid, invalid JSON, thinking-tagged, truncated, wrong schema) with contract-asserting tests.
- [ ] C6: Append "Phase 2-C" to Design/STATUS.md incl. Needs-server-verification (spike S2: 10-run schema reliability, Tailscale ATS/HTTPS).

## Verify
`xcodebuild -project OnPace.xcodeproj -scheme OnPace -destination 'platform=iOS Simulator,id=EEBFD75E-C07F-4AFE-96D4-8478E4270885' -only-testing:OnPaceTests test 2>&1 | grep -E "error:|warning:|Executed|TEST"`
