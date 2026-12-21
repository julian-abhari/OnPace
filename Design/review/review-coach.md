# Review: review-coach (p2-coach-core, C1-C2)

Verified by running: full OnPaceTests on sim 5BFFEE68: **179 tests, 0 failures**, build green. Compiler warning: `OpenAICompatibleClient.swift:79` mutable stored property in a Sendable class.
Everything else below is from reading code. C3-C5 (schemas/budgeter/prompts) are not reviewed in depth.
Green tests do not mean the contract is met. The client has several contract gaps the tests cannot see.

## BLOCKER

1. **ThinkingStripper handles only `<thinking>`; the spec and CLAUDE.md say `<think>`.** `ThinkingStripper.swift:15-16` (`hasThinkingTags` at :160), tests use `<thinking>` only.
   - Qwen3/DeepSeek-R1 emit `<think>...</think>`. Those would pass through to the JSON decoder and fail every structured call. In chat the reasoning would be shown to the user.
   - Fix: strip both tag names, case-insensitive. Add tests for `<think>`, unclosed `<think>`, and multiple blocks. Return `truncated` to the caller; it is currently discarded at `OpenAICompatibleClient.swift:352`.

2. **JSON-mode ladder is not implemented.** `OpenAICompatibleClient.swift:326-349, 481-536`.
   - `callChat` always builds the request with `schema: nil` (:490), so `.jsonSchema` mode never sends `response_format`. In effect it is plain prompt-only mode.
   - A 400 maps to `LLMError.badRequest` (:509). Nothing ever throws `jsonSchemaNotSupported` or `jsonObjectNotSupported`, so the `catch` downgrade branches (:330, :340) are dead code. Spec §1: "400 on response_format → downgrade and retry once."
   - `config.useJSONSchemaMode` is ignored.
   - `currentJSONMode` is only set by `testConnection`, and `testJSONMode` treats any 200 with `choices` as "schema supported" (it ignores the schema being ignored).
   - Fix: pass the task schema into `callChat`. On 400, retry once with the next mode. Test with a transport that returns 400 when `response_format.type == json_schema`.

3. **Chat streaming does not stream and yields the wrong text.** `OpenAICompatibleClient.swift:437-477, 618-695`.
   - `makeStream` uses `dataTask` with a completion handler, so the whole body is buffered and then replayed. Chat tokens arrive all at once at the end, there is no first-token (45 s) or idle (30 s) timeout, and `timeoutSeconds` is unused.
   - `parseSSEStream` yields the raw JSON after `data: ` (e.g. `{"choices":[{"delta":{"content":"Hi"}}]}`). `streamChatResponses` appends that string as chat text. Nothing extracts `choices[0].delta.content`, so the Coach tab would render raw JSON.
   - Spec requires cancellation to keep partial text. On cancel, `for try await` throws and the accumulated text is lost. `onTermination` only cancels the task.
   - `streamChat` config is ignored.
   - Fix: use `session.bytes(for:)` with line-by-line parsing, decode `delta.content`, add per-token idle timers, and return partial text on `CancellationError`.

4. **No retry, backoff, 404 handling, or repair, and the fallback ladder has no driver.** `callChat` :498-535.
   - Spec §8: offline → 1 retry after 1 s; 429/503 → retry once after 2 s; 5xx → retry once; 404 → "Model or URL not found"; 10 s connect timeout.
   - The client does none of this. 404 and 5xx collapse into `networkError("HTTP n")`. URLError offline becomes a generic `networkError`, which is indistinguishable from other network failures for the "Can't reach your coach. Is Tailscale on?" UI.
   - `connectionStatus` is never updated outside `testConnection` (spec: update on every task).
   - Decode failure throws `parsingError` immediately. There is no repair attempt and no `schemaVersion` check (§1 step 5, §8). C5 owns the repair/fallback path and is not built, so the ladder is currently unreachable.

5. **Keychain tests run against the production keychain item and delete the real key.** `LLMConfigTests.swift:145-210` use `KeychainAPIKeyStorage()` with the fixed service `com.onpace.llm-api-key` (`LLMConfig.swift:74`) and call `setAPIKey(nil)`.
   - Running the tests on a device or simulator where the app is installed wipes the developer's real API key.
   - Fix: make `service` an init parameter; tests use a unique service name and clean up in `tearDown`.

## MAJOR

6. **Config is never persisted or wired.** `LLMConfig` is not Codable and is never stored. `configureLiveServices()` (`DependencyContainer.swift:72`) calls `OpenAICompatibleClient()` with an empty `LLMConfig()`. The live coach is therefore always "not configured", and there is no way to save baseURL/model.
   - Fix: add a Codable `LLMConfigSnapshot` (no key field) persisted in UserDefaults, and a test that the encoded JSON never contains the key. The handoff claims "key never encoded", which is trivially true only because nothing is encoded.

7. **Crash: force unwraps on user input.** `OpenAICompatibleClient.swift:114, 549` use `URL(string: "\(baseURL)/...")!`. A pasted URL with a space or a trailing newline crashes the app. Also `LLMConfig.swift:111` (`key.data(using:)!`, safe in practice).
   - Fix: build with `URL(string:)` and a guard that throws `configurationError`. Trim whitespace and a trailing `/` from baseURL.

8. **Concurrency.** `OpenAICompatibleClient: LLMClient` (Sendable) holds mutable `connectionStatus` and `currentJSONMode` (:79-80) and a non-Sendable `@Observable LLMConfig`. These are data races when structured tasks run concurrently (Today note + weekly review). Compiler already warns. Make the client an actor or guard the state with a lock.

9. **API key edge cases.**
   - Empty-string key makes `getAPIKey()` non-nil, so `Authorization: Bearer ` is sent (:118, :602). Treat empty/whitespace as nil and trim on set. The test at `LLMConfigTests.swift:172` enshrines the empty-string behavior.
   - `setAPIKey` deletes before add (:104-121). If the add fails, the old key is lost. Use `SecItemUpdate`, or add-then-delete.
   - `testConnection` stores `error.localizedDescription` in `connectionStatus` (:159). `URLError` descriptions can include the URL. This is fine for the key, but keep it out of any logs.
   - Verified: the key is only in the Authorization header, never the URL or body. No `print`/`os_log`/`NSLog` in `OnPace/` (grep). OK.

10. **ThinkingStripper robustness.**
    - Fence removal in `removeCodeFences` (:102-130) only handles a fence ending in `\n```` and leaves unused variables (`endLineStart`, compiler warnings).
    - `extractBalancedBraces` (:137-160) ignores braces inside JSON strings, which breaks on `"rationale": "use {x}"`. It also has O(n²) `hasPrefix` scanning on large outputs.
    - In structured mode, only `.promptOnly` runs `extractJSON` (:355-364). A `json_object` reply wrapped in fences, or a leftover preamble, fails to decode.
    - `config.stripThinking` is ignored.

11. **Wrong schema name.** `OpenAICompatibleClient.swift:567` passes `modelName` to `CoachSchemas.schemaName(for: task)`, which takes a task name. Use the task.

12. **`summarizeThread` ignores the rolling summary** (`rollingSummary: nil`, :306) and runs via `callChat` with no repair or truncation fallback.

## MINOR

13. `LLMError.localizedDescription` is not a `LocalizedError` override; `Error.localizedDescription` will not use it. Conform to `LocalizedError`.
14. `buildMinimalTestPrompt` has an unused `baseURL` binding (warning). The connection-test probes ignore HTTP status. Spec §8 asks for GET /models, then a tiny chat, then a JSON-mode probe. A 200 that ignores the schema is reported as schema-capable.
15. `LLMConfig.temperature` is stored but unused; `structuredTemperature`/`chatTemperature` are hardcoded (0.3/0.7), and `LLMConfigTests` asserts those hardcoded values (mirrored constants). Spec says structured 0.2-0.4, user-configurable.
16. Context types are `String` snapshots (placeholders). Fine for now, but C4 must make sure PromptBuilder never gets raw names.
17. The handoff claims the C2 checkboxes are ticked, but the queue list still shows `[ ] C2`.

## Test honesty (OpenAICompatibleClientTests, LLMConfigTests, ThinkingStripperTests)

- `test_jsonModeDowngrade_schemaToObject` (:236-248) sets `simulateJSONSchemaFailure`, which MockTransport never reads, then asserts `client.connectionStatus == .notConfigured` (the initial value). It tests nothing and is the exact ladder that is broken (#2).
- `test_timeout_throwsOnSlowResponse` (:315-356): 0.1 s delay, accepts success or timeout. Comment admits the timeout is "verified through code review". It cannot fail. `MockTransport` ignores `timeoutSeconds`, so no timeout test exists anywhere.
- `test_thinkingStrippedFromResponse` (:538) and the 401/400/429 tests go through the mock, which only returns a status code. They assert error mapping but not the ladder, retry, 404, 5xx, or offline. `XCTAssertNotNil(result)` on a non-optional is vacuous. Its content uses `<thinking>`, which hides blocker #1.
- SSE tests (:252-311) feed hand-made `{"content": "Hello"}` chunks, not real OpenAI `choices[0].delta.content` frames, and assert that the raw JSON passes through. This enshrines bug #3. `splitChunk` asserts that a truncated line is emitted as data.
- `test_buildChatRequest_extraBodyMerged` does `var config = baseConfig` on a class, so it mutates the shared reference. Fine, but it does not test override precedence ("merged last, overrides anything"); add a case overriding `temperature`.
- No test uses URLProtocol; "transport" tests use a hand-written `MockTransport`, so the real `URLSessionTransport`, SSE `makeStream`, and `withTimeout` paths (the production code) have zero coverage. The handoff requirement "URLProtocol stub" is unmet.
- `test_keychainStorage_*` hit the real keychain and may skip silently or flake without entitlement (they passed here). See #5.
- `test_inMemoryStorage_concurrency` is single-threaded and does not test concurrency. `isSendable` tests check only compile-time conformance.
- Missing tests required by spec §1/§8/§11: 404, 5xx retry, offline mapping, 400 downgrade, `<think>` variants, SSE delta parsing, cancellation partial text, idle timeout, Authorization omitted on empty key.

## Hard-rule check
- Rule 1/2 (LLM proposes, fallback): the client returns decoded types with no PlanValidator call and no fallback. This is acceptable for C2, but nothing reaches the UI yet. Confirm C5 gates this.
- Rule 9: key in Keychain only (verified by reading); no logging found. Config not yet persisted (#6).
- Time handling: no Calendar/Date plan-day math in the Coach files reviewed; `Date()` used only for latency measurement (fine).
- No UI in scope, so premium-feel checks do not apply.
