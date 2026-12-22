# Next Mile — Project Status

## Phase 1: Foundation (M0 + M1)

### Done
- **Project configuration**: Targets OnPace / OnPaceTests / OnPaceUITests, shared scheme `OnPace`, iOS 17.0, Swift 5.9 with strict concurrency checking (`complete`), `Config/OnPace-Info.plist` (Health usage string, ATS NSAllowsLocalNetworking), `OnPace/OnPace.entitlements` (HealthKit), display name "Next Mile"
- **Unit types**: `Distance`, `Pace`, `Weight` with proper conversions and formatting
- **WorkoutSpec**: Codable domain model for structured workouts, `validate()` with full violation coverage
- **Clock protocol**: `Clock`, `SystemClock` for time-dependent operations
- **CalendarDay**: Time-zone-aware calendar day helpers with correct DST handling (23h spring-forward, 25h fall-back days)
- **SwiftData models**: All Core/Models (UserProfile, Goal, TrainingPlan, PlanWeek, PlannedWorkout, CompletedRun, BodyMassSample, EnergyDay, SyncState, CoachThread, CoachMessage, MissEvent, WeeklyReview, PlanAdjustment)
- **Schema migration**: `SchemaV1`, `AppMigrationPlan`, `ModelContainerFactory`
- **Dependency injection**: Protocols (`HealthDataSource`, `LLMClient`, `WatchExporting`, `Clock`) with mock implementations
- **App scaffolding**: `OnPaceApp`, `AppRouter`

### Test coverage
- 125 unit tests, all passing
- CalendarDay: Time zone correctness (America/Chicago vs Pacific/Auckland), DST transitions, range counts
- Clock: Time zone handling in startOfDay/endOfDay/calendarDayComponents
- WorkoutSpec: All violation classes tested, Codable round-trip, duration/distance estimation
- Distance/Pace/Weight: Arithmetic, parsing, formatting, conversions
- SwiftData models: Creation, relationships, unique constraints, Codable round-trips
- DependencyContainer: Mock implementations

### Deviations from spec
None. All implementation matches Design/DATA_MODEL.md, DESIGN/CLAUDE.md specifications.

### Open issues
None for Phase 1.

### Needs device verification
- HealthKit authorization flow (M3)
- HealthKit workout/query sync (M3)
- WorkoutKit scheduling and preview (M5)
- LLM client network connectivity (M7)

---

## Phase 2-C: Coach core (no UI) — branch `p2-coach-core`

### Done (verified by unit tests, 397 passing in the simulator)
- **Transport/client** (`OpenAICompatibleClient`): typed errors (`.unreachable` for offline/DNS/connect/timeout, `.serverBusy` for 429/503, `.serverError` for other 5xx, `.notFound` for 404, `.authenticationError`, `.badRequest`). Retries asserted with a recording sleeper: offline 1x after 1 s, 429/503/5xx once after 2 s, 404/400/401 never; `connectionStatus` asserted after each outcome. Cancellation is passed through (never retried, never mapped to a network error). JSON-mode ladder (json_schema -> json_object -> plain) caches the working mode across calls.
- **Streaming**: first-token (45 s) and idle (30 s) timers run in a watchdog driven by the injectable `Sleeper`, so they fire even when the server sends nothing. Tested with a gated sleeper (no real waiting). Cancel returns the partial text with `wasCancelled == true`.
- **Contract fixes found while building C5** (the C3 DTOs did not match `LLM_CONTRACT.md` 6.1): `PlanOperationDTO` now uses the contract keys (`type`, `distanceM`, `afterWeek`, `volumeFactor`, `from`, `until`) and run types incl. hills/strides/race. `PlanOperationMapper` resolves refs to the real workout UUIDs (it previously created random UUIDs), parses `YYYY-MM-DD` as a `CalendarDay` in the plan time zone, and rejects missing/zero distance instead of defaulting to 5 km. Task JSON schemas no longer contain dangling `$ref`s and list the exact operation fields.
- **`CoachService`** (actor): call -> strip thinking -> extract JSON -> decode -> `schemaVersion` -> operation conversion (drop unknown refs/past dates; >50% dropped or >6 ops rejects the proposal) -> `PlanValidating` -> **one** repair turn (violations fed back verbatim) -> caller-supplied rule-based fallback. Every task returns `.coach`, `.fallback` or `.unavailable`; an invalid proposal is never returned. Pain/illness flag + added intensity is rejected; calorie targets / "eat less" prose is rejected (hard rules 5, 6). Missing validator with operations present -> fallback (never a permissive default).
- **Chat sessions**: new session per service instance (app open), `startNewChat()`, fresh snapshot per request (not accumulated), rolling summary at 70% of (window - reserve) via `summarizeThread` (oldest half summarized, newest half verbatim, summary clipped to 400 words, oldest dropped if summarizing fails).
- **Fixtures** (section 11) are exercised end to end: valid, `<think>`-wrapped (with a decoy JSON draft inside the think block), unclosed think, code-fenced, prose + JSON, truncated, invalid syntax, wrong schema, schemaVersion 2, unknown ref, past date, volume violation, hard-day adjacent.

### Needs your server (cannot be verified in the simulator)
Run these against the real endpoint before building UI on the coach (BUILD_PLAN spike **S2**):
- [ ] **Schema adherence, 10 runs per schema** (`adjustment_proposal`, `generated_workout`): target >= 9/10 valid on the first attempt; note how often the repair turn is needed. Unit tests use scripted responses only; they say nothing about what your model actually emits.
- [ ] **Which JSON mode your server accepts**: does it honor `response_format: json_schema`, only `json_object`, or neither? Confirm the 400 text mentions `response_format` (the downgrade ladder keys off that) and that the working mode is cached.
- [ ] **Thinking-token behavior**: does the model emit `<think>`/`<thinking>` blocks or a separate `reasoning_content` field? Does 4096 `max_tokens` cover thinking + JSON, or do you see truncated (unclosed) thinking? Do you need `extraBodyJSON` such as `chat_template_kwargs.enable_thinking=false`?
- [ ] **Streaming idle times**: real first-token latency and the longest silent gap mid-stream (45 s / 30 s limits are from the contract, not measured). Does the server send SSE keep-alive comment lines while thinking?
- [ ] **Offline behavior on a phone**: Tailscale off -> status shows "Can't reach your coach. Is Tailscale on?" and retry timing feels right; connect timeout (10 s) is only applied to the connection test today.
- [ ] **ATS/HTTPS** to the `*.ts.net` host (HTTPS via `tailscale serve`, or plain HTTP to a Tailscale IP).
- [ ] **Chat quality**: summaries at the context limit (a 131k window is hard to reach by hand; lower the window in settings to test).

### Open issues / handoff to merge
- **`PlanValidating` adapter** (merge with `p2-planning`): the real `PlanValidator.validate(operations:currentPlan:context:)` returns `PlanValidationResult`; wire a small adapter that owns the current plan snapshot + validation context and returns each `PlanViolation.description` from `violations(for:)`. Until then the app must pass `validator: nil`, which rejects any proposal that contains operations.
- Fallback producers (`AdjustmentEngine`, template workout/why strings, stats-only weekly review) live in other branches; `CoachService` takes them as closures.
- `PromptBuilder` still hard-codes `"imperial"` in the per-task system prompts (6 call sites); units should come from the snapshot/settings.
- `URLSessionTransport.stream` maps every non-2xx to `URLError.badServerResponse`, so streaming loses 401/404 detail (shows as a generic network error). Structured calls are unaffected.
- `PlanOperation` dates are `Date` (start of plan day in the plan time zone) per `DATA_MODEL.md`; `generated_workout` is returned as `WorkoutSpecDTO` and must go through `WorkoutSpec.validate()` before any WorkoutKit use (hard rule 11) — conversion DTO -> `WorkoutSpec` is not part of this slice.
- `CoachConnectionStatus` gained `.unknown` (configured, nothing sent yet) so a configured client no longer reports `.notConfigured` before its first request.

---

## Phase 2+
Pending. See `BUILD_PLAN.md` for milestone breakdown.
