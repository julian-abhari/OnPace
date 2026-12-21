# ORCHESTRATOR UPDATE #2 (replacement #2 starts here) — authoritative state
Replacement #1 also reached 60% context without committing; WIP committed as-is. STILL DOES NOT COMPILE. Known errors: Coach/LLMClient.swift:14 `invalid redeclaration of 'LLMClient'` (the protocol is ALSO declared in App/DependencyContainer.swift — keep ONE protocol: delete the container's copy and its placeholder `Unimplemented*`/Mock LLM types if they conflict, or move the Mock into Coach/MockLLMClient.swift and have the container use it); Coach/LLMConfig.swift:15 `LLMConfig` not Codable (a property type is not Codable — fix the property or write CodingKeys; the API key must NOT be encoded: it lives in Keychain); Coach/OpenAICompatibleClient.swift:16 macro errors on `connectionStatus` (an @Observable-style macro attached to a property in a class — remove the macro / make the class a plain actor or final class with a lock; this layer should not be @Observable); :403-410 `ChatMessage`/`MessageRole` not member types of OpenAICompatibleClient (they are top-level types: use ChatMessage/MessageRole unqualified; only ONE ChatMessage may exist: the one in Coach/LLMClient.swift).
Design guidance: this is pure-Swift infrastructure. Transport (URLSession) must be injectable (URLProtocol stub in tests). No real network in tests.
WORK IN THIS ORDER, committing after each step and ticking it here:
- [ ] 1 compile green + all tests green (touch only what the errors require) -> COMMIT
- [ ] 2 ThinkingStripper + tests (think tags, unterminated, nested, none) -> COMMIT
- [ ] 3 LLMConfig + Keychain protocol + in-memory double + tests (key never in encoded config) -> COMMIT
- [ ] 4 OpenAICompatibleClient: non-stream, SSE stream, timeouts, cancellation, json_schema mode ladder, extra body — URLProtocol tests -> COMMIT
- [ ] 5 ContextBudgeter + tests -> COMMIT
- [ ] 6 CoachSchemas (Codable + JSON Schema per task) + decode tests -> COMMIT
- [ ] 7 PromptBuilder (aggregates only; assert in tests that no names/raw samples appear) -> COMMIT
- [ ] 8 CoachService pipeline (decode -> schema validate -> repair attempt -> fallback; PlanValidating protocol) + fixtures from LLM_CONTRACT.md section 11 (valid, invalid JSON, thinking-tagged, truncated, wrong schema) with contract-asserting tests -> COMMIT
- [ ] 9 STATUS.md Phase 2-C section + Needs-server-verification (spike S2) -> COMMIT
`PlanOperation` exists in Core/Models/PlanAdjustment.swift — never redefine it; grep Core/Models before defining any type. If you pass ~60% context: commit, tick, stop. Use grep/sed ranges instead of reading whole large files.

# ORCHESTRATOR UPDATE (replacement #1 starts here) — authoritative state
Previous agent hit ~63% context with NO commits; WIP committed as-is and DOES NOT COMPILE. Written (unreviewed): everything under OnPace/Coach/ (see `ls`) plus OnPaceTests/{CoachFixtures,CoachTests}.swift. Known compile errors: `PlanOperation` and `ChatMessage` are AMBIGUOUS type names (each is defined twice: once from the Phase 1 models/DependencyContainer and once in Coach/ — find both with grep; keep ONE definition: the DATA_MODEL.md one for PlanOperation (Core/Models), and a single ChatMessage type; rename Coach-private wire types e.g. `LLMChatMessage` if they differ). More errors may follow.
NOTE for merge: agent 2-A also defines `PlanOperation` in Planning/PlanOperation.swift on another branch — to avoid a merge conflict, in YOUR branch do NOT define PlanOperation; use whichever exists in Core/Models and, if none, define it in Core/Models/PlanOperation.swift exactly per DATA_MODEL.md and note it in the handoff.
Order of work: (1) make it compile with minimal correct fixes, run tests, COMMIT. (2) Review each file against Design/LLM_CONTRACT.md: LLMConfig+Keychain protocol, LLMClient + OpenAICompatibleClient (stream + non-stream, timeouts, cancellation, json_schema mode ladder, extra body) tested with URLProtocol (no real network), ThinkingStripper, ContextBudgeter, PromptBuilder (aggregates only, no names/raw samples), CoachSchemas, CoachService (decode -> schema validate -> repair -> fallback; PlanValidating protocol), MockLLMClient + all fixtures from section 11. Fix deviations; tests must assert contract behaviour. COMMIT per file. (3) append Phase 2-C to Design/STATUS.md incl. Needs-server-verification (spike S2). Update this file after every commit.

# Handoff — branch p2-coach-core (Phase 2-C: M7 Coach Core)

## Status
In progress — implementing M7 coach core (LLM client, schemas, prompts, pipeline, fallbacks; no UI)

## Done
- [ ] LLMConfig (endpoint/model/params, API key in Keychain with kSecAttrAccessibleAfterFirstUnlock behind a protocol + in-memory test double)
- [ ] LLMClient protocol + OpenAICompatibleClient (non-stream and SSE streaming, timeouts, cancellation, json_schema mode ladder with fallbacks, extra request body, URLProtocol-based tests - no real network)
- [ ] ThinkingStripper
- [ ] ContextBudgeter (token estimation + rolling summary)
- [ ] PromptBuilder (aggregates only - no names, no raw samples; no logging of prompts in release)
- [ ] CoachSchemas (Codable + JSON Schema per task)
- [ ] CoachService (orchestrates tasks: decode -> schema validation -> repair attempt -> fallback; use a PlanValidating protocol so the real PlanValidator from Phase 2-A plugs in later; provide a stub conforming type only for tests)
- [ ] MockLLMClient and all fixtures (valid, invalid JSON, thinking-tagged, truncated, wrong schema) with tests asserting contract behaviour

## In progress
- Setting up Coach directory structure and core protocols

## Next steps
1. Create LLMConfig with Keychain storage
2. Implement LLMClient protocol and OpenAICompatibleClient
3. Build ThinkingStripper for removing  blocks
4. Create ContextBudgeter for token estimation
5. Implement PromptBuilder for context snapshots
6. Define CoachSchemas with JSON Schema generation
7. Build CoachService orchestration pipeline
8. Create fixtures and comprehensive tests

## Gotchas/decisions
- Must use URLProtocol for network testing (no real network calls in tests)
- JSON schema mode ladder: json_schema -> json_object -> prompt-only with brace extraction
- Thinking tags must be stripped non-greedy, multi-line; truncated tags drop from opening tag onward
- PlanValidator is being built by another agent (M2); need PlanValidating protocol stub for now
- No logging of prompts/health data in release builds
- API key uses kSecAttrAccessibleAfterFirstUnlock

## How to verify
Run: `xcodebuild -project OnPace.xcodeproj -scheme OnPace -destination 'platform=iOS Simulator,id=EEBFD75E-C07F-4AFE-96D4-8478E4270885' -only-testing:OnPaceTests test`

All Coach fixtures from LLM_CONTRACT.md §11 must be handled per contract.
