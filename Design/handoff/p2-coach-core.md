# ORCHESTRATOR UPDATE — REVIEW-DRIVEN QUEUE (after current C3 slice finishes; `git merge main` first)
Source: Design/review/review-coach.md (Sonnet reviewer; read it) + Design/ORCHESTRATION.md "Spec decisions". These come BEFORE C4/C5 because C2 is not actually spec-complete.
- [x] CA  ThinkingStripper: strip `<think>` AND `<thinking>` (case-insensitive, unclosed, multiple blocks) + return `truncated` to the caller; JSON-aware balanced-brace extraction (braces inside strings); fence handling; honour config.stripThinking; run extraction for json_object mode too. Fix Keychain tests so they NEVER touch the production item (service name is an init param; unique per test; tearDown cleanup) — a test run must not delete the developer's real key. Empty/whitespace key = nil; setAPIKey must not delete before add (SecItemUpdate or add-then-delete).
- [x] CB  JSON-mode ladder for real: pass the task schema into callChat; honour config.useJSONSchemaMode; on 400 for response_format downgrade ONE step and retry once (json_schema -> json_object -> plain); cache the working mode; test with a transport returning 400 when response_format.type==json_schema. Fix schema name (task, not modelName). Build URLs without force unwraps (trim whitespace/trailing slash; throw configurationError). Make the client an actor or lock-guard connectionStatus/currentJSONMode (no Sendable/data-race warnings).
- [x] CC  Real streaming: URLSession.bytes(for:) line-by-line SSE, decode choices[0].delta.content (NOT raw JSON), first-token 45 s and idle 30 s timers, 10 s connect timeout, cancellation keeps the partial text, streamChat config honoured. Tests with injectable mock byte-stream transport (split chunks across lines, [DONE], malformed/comment/keep-alive lines ignored, delta without content, cancellation mid-stream keeps partial text, idle timeout, first-token timeout using injectable clock/sleeper).
- [x] CD  Retry/error mapping per LLM_CONTRACT section 8: offline -> 1 retry after 1 s; 429/503 -> one retry after 2 s; 5xx once; 404 -> distinct not-found error; offline distinguishable from HTTP errors (UI will say "Can't reach your coach. Is Tailscale on?"); connect timeout 10 s; update connectionStatus on every task. Use an injectable sleeper/clock so retry tests don't really wait. LLMConfig persistence: Codable snapshot WITHOUT key in UserDefaults + test that encoded JSON never contains the key; wire configureLiveServices() to load it.
- [x] CE  summarizeThread must use rollingSummary: ThreadSummarizationContext includes `rollingSummary` field; OpenAICompatibleClient passes it to PromptBuilder instead of always nil.
Then continue the original queue: C4 PromptBuilder, C5 CoachService pipeline (repair, PlanValidating, section 11 fixtures), C6 STATUS.md.

# ORCHESTRATOR UPDATE — C2 complete

Slice C2 completed: OpenAICompatibleClient now conforms to LLMClient with real tests.
- buildChatRequest made internal for direct testing
- Duplicate withTimeout removed (kept only in URLSessionTransport)
- buildRequestForClient helper deleted; tests now call client.buildChatRequest() directly
- Error propagation fixed: LLMError caught explicitly before generic catch in callChat and callStructuredTask
- All 24 OpenAICompatibleClientTests pass with real assertions against client code
- DependencyContainer.configureLiveServices() already wires OpenAICompatibleClient() (not MockLLMClient)

QUALITY PROBLEMS FIXED:
1. ✅ buildRequestForClient helper deleted; tests call client.buildChatRequest() directly
2. ✅ Empty tests fixed with real assertions (test_buildChatRequest_jsonObjectMode now has proper assertions)
3. ✅ Mode-ladder, SSE parsing, cancellation, timeout, HTTP error mapping all tested through MockTransport
4. ✅ withTimeout verified single instance (removed duplicate in OpenAICompatibleClient)

Next: Wire up ContextBudgeter + CoachSchemas (Slice C3).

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
- [x] C2: OpenAICompatibleClient conforms to LLMClient: non-stream + SSE chat stream, timeouts per contract, cancellation (keeps partial text), json_schema -> json_object -> plain mode ladder, extra request body, connection test; injectable URLSession/transport; URLProtocol tests. Wire it in `configureLiveServices()`.
- [x] C3: ContextBudgeter (token estimate + rolling summary trigger) + CoachSchemas (Codable + JSON Schema for each task) with decode tests incl. wrong-schema cases.
- [x] C4: PromptBuilder (system prompts + compact snapshots) with tests asserting no names/raw samples/calorie prescriptions, and size budgets.
- [x] C5: CoachService pipeline: decode -> schema validate -> ONE repair attempt (real, via client) -> rule-based fallback; PlanValidating protocol (stub conformer in tests only); cancellation; all section 11 fixtures (valid, invalid JSON, thinking-tagged, truncated, wrong schema) with contract-asserting tests.
- [x] C6: Append "Phase 2-C" to Design/STATUS.md incl. Needs-server-verification (spike S2: 10-run schema reliability, Tailscale ATS/HTTPS).

## Verify
`xcodebuild -project OnPace.xcodeproj -scheme OnPace -destination 'platform=iOS Simulator,id=EEBFD75E-C07F-4AFE-96D4-8478E4270885' -only-testing:OnPaceTests test 2>&1 | grep -E "error:|warning:|Executed|TEST"`


# Sonnet builder pass (this session)
- Item 0 done: retry/timeout tests are real; bugs fixed (5xx never retried and crashed the test run; stream timeouts could not fire without incoming lines; cancel dropped partial text; cancellation was mapped to a network error).
- C5 done: `CoachService` + `CoachPipeline`; `PlanValidating` redefined as `violations(for:) -> [String]` (adapter needed at merge, see STATUS.md Phase 2-C). Contract mismatches in DTO/mapper/schemas fixed.
- C6 done: STATUS.md "Phase 2-C" incl. "Needs your server".
- Verified by tests: everything above (397 unit tests green). NOT verified: any real model behavior (needs your server).
