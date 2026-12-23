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

## Phase 2-B: Health sync, matching, misses, Send to Watch (M3 + M5, no UI)

Branch `p2-health-watch`. Suite: 286 unit tests, 0 failures (`xcodebuild ... -only-testing:OnPaceTests test`, simulator).

### What was done
- **WorkoutKitMapper** (`Watch/WorkoutKitMapper.swift`): real `CustomWorkout` / `IntervalBlock` / `IntervalStep` / `WorkoutStep` under `#if canImport(WorkoutKit)`. `WorkoutSpec.validate()` runs before anything from WorkoutKit is built (hard rule 11), then the 40-step cap (`TrainingConstants.WorkoutExport`), then mapping. Pace -> speed (`1000 / pace`, bounds swapped), HR zone/range alerts, time/distance/open goals, step names on iOS 18+. Targets that do not become alerts are returned as typed `DroppedAlert`s (`unsupportedByWorkoutKit`, `inAppGuidanceOnly` for RPE), never dropped silently. Without WorkoutKit the mapper throws `workoutKitNotAvailable`.
- **WatchExportService** (`Watch/WatchExportService.swift`): `WatchExporting` is now `scheduleWorkout(spec, workoutID:, on: CalendarDay)`, `removeScheduledWorkout`, `isScheduled -> Bool?`, `reconcile(desired:)`. The system call sits behind `WorkoutScheduling` (`SystemWorkoutScheduler` = real `WorkoutScheduler`). Unsupported/simulator => `.failed("WorkoutKit unavailable")`, never `.scheduled` (decision 6). Authorization is requested once when `.notDetermined`; reconcile never prompts. After scheduling it polls the scheduler (15 s) before reporting success. Preview fallback: `previewPlan(for:workoutID:)` + `WatchExportResult.shouldOfferPreview` (not offered for validation failures); the `.workoutPreview` sheet itself belongs to the UI phase. **The old spec-only protocol had no date; Phase 3 Send-to-Watch UI must use the new signature.**
- **HealthDataSource** (`Health/RealHealthDataSource.swift`, `HealthStoreReading.swift`, `HKHealthStoreReader.swift`): read-only. Authorization requests read types only (`toShare: []`); there is no write path. Empty/failed reads are unknown, never denied and never 0: energy throws `HealthReadError.noData` unless active AND basal exist, lists come back empty, intake missing stays nil. Days are plan-time-zone days (23 h / 25 h on DST days). Anchored workout and body-mass queries with deletions. `UnimplementedHealthDataSource` deleted.
- **HealthSyncService** (`Health/HealthSyncService.swift`, `ModelActor`): mirrors runs (by HK UUID, pace from duration/distance), body mass (by HK UUID), and `EnergyDay` (90-day backfill, then a 7-day refresh); persists anchors in `SyncState` only after a successful save; runs `RunMatcher` (matched/partial complete the workout, adjacent-day runs are only *prompted*, extra runs reported) and `MissDetector`. No miss is recorded while run history is unknown or when the workout read failed. A burned-energy read that fails stores nothing (an existing real value is not overwritten). Deleted runs release their planned workout.

### Deviations / decisions
- Day sums use `HKStatisticsQuery` with `.strictStartDate` (a sample belongs to the day it starts) instead of `HKStatisticsCollectionQuery` (spec §4), because collection buckets follow the device calendar, not the plan time zone. Verify on device.
- Auto-detected misses are stored as `MissEvent.reason = .other` with `PlannedWorkout.missReason` left nil (the detector's default "busy" is not user input).
- Runs with no distance statistics are not mirrored (spec §5.1 needs >= 800 m; no pace without distance).
- Read types requested: workouts, distance, heart rate, active/basal/dietary energy, body mass. Resting HR, VO2 max and macros (spec §2) are not read yet because nothing uses them.

### Open issues
- `MissDetector.countConsecutiveMisses` adds 1 for a `.moved` workout; spec §5.3 says moving counts as *handling* the first miss. Needs an owner decision before the missed-twice proposal ships.
- `DependencyContainer` does not construct `HealthSyncService` (it needs the app's `ModelContainer`); wire it when the UI phase adds the sync triggers (foreground, after authorization, pull-to-refresh).
- `WatchExporting` mock (`MockWatchExporter`) lives in `DependencyContainer.swift`; `EnergyAggregator` still computes `averageWeight` as a plain mean (review M3: >= 2 samples rule, < 800 kcal flag) - not touched in this slice.

### Needs real iPhone + Watch (not verifiable in the simulator)
Everything under `HKHealthStoreReader` and `SystemWorkoutScheduler` is compiled but unrun. Checklist from `HEALTHKIT_WORKOUTKIT.md` §9:
1. Authorize Health with all types; run a 10-min watch workout; confirm it syncs and appears as a `CompletedRun`.
2. Deny a type; confirm "No data yet" language and no crash; re-enable in Settings.
3. Simple distance-goal run; Send to Watch; confirm it appears in Workout on the watch within seconds.
4. Interval workout (warmup, 3x8 min tempo / 2 min jog, cooldown); confirm structure and step names on the watch.
5. Pace-range alert on the tempo steps; confirm the target shows on the watch during the run (and whether indoor pace alerts are dropped and reported).
6. HR-zone alert; confirm.
7. Move a workout and reschedule; confirm the old watch entry disappears (reconcile).
8. Skip scheduling authorization; confirm the preview fallback works.
9. Complete a run from the watch; confirm automatic match, then partial-run labeling (stop early).
10. Run on a day with no plan; confirm extra-run handling and the adjacent-day prompt.
11. Miss a scheduled run; confirm miss detection after the 03:00 cutoff, supportive prompt, and consecutive logic with a second miss.
12. Add dietary energy from a food source (or manually in Health); confirm intake; add a second source; confirm the picker.
13. Log weights over a week; confirm 7-day average and trajectory.
14. Airplane mode: Today still loads; watch export still works (local).
15. Minimum supported OS (iOS 17 / watchOS 10) and the latest OS.
Also verify: `.strictStartDate` day sums against the Health app's daily totals (incl. a DST day); that `WorkoutScheduler.scheduledWorkouts` reflects a schedule within ~15 s; that an anchored query returns deletions for runs deleted in Health.

## Phase 2-A: Planning engine (branch `p2-planning`)

### What was built
- `TemplateEngine`: weekday layout first (`WeekLayout`), rule-based volumes, deterministic IDs (`makeID` injectable), typed refusals (`PlanGenerationError`), warnings (`PlanWarning`), modifiers (`PlanModifier`), template version id (`half.4day.regular.v1`, goal plans `goal-maintain.4day.regular.v1`, suffixes `+ramp +wl +pace +floor +tt +test`).
- Race plans: half marathon (section 11 table asserted week by week within 0.5 km), 5K, 10K, marathon (`RaceTemplate`, `PhasePattern`); race-date alignment (weeks end on the race weekday), base-block extension and compression with warnings.
- Goal plans without a race (`TemplateEngine+Goals`): maintain, lose weight (maintain + weight modifier), get faster (8-week blocks, time-trial markers), go farther (+1 km long run per week, test day), build consistency (3 fixed short runs).
- Secondary-goal modifiers (weight loss, pace goal, consistency floor) and return ramps by gap length (spec section 10, TemplateEngine side only).
- `FeasibilityChecker` and `PaceZones` fixes (review MAJOR 12, 13): dated efforts, 8-week window, fastest equivalent effort, 5 s/mi rounding, no-data fallback, zone edges.
- Constants audit (review MAJOR 5): validator/snapshot magic numbers moved to `TrainingConstants`; 69 unused planning constants removed.

### Test coverage
- Full unit suite green (see final report for the count). Grids, all with zero validator violations:
  - half marathon: 9,072 combinations (6,444 generated, rest typed refusals)
  - race distances x race dates: 6,144 (5,632 generated)
  - ramps and modifiers x distances: 768
  - goal plans x experience x days x baselines x lengths x gaps x secondary goals: 12,800 (11,776 generated)
- Expected values in tests are spec literals or hand computations, never computed with the code under test.

### Deviations from spec (need a product decision)
- Section 11 quality column cannot pass G9 as written (weeks 7, 10, 11 raise volume and intensity together). The engine uses non-increasing hard-minute menus and plans NO half-marathon-pace long-run segments. Volumes, long runs, phases and week 12/13 sessions match the table.
- Return ramp for a gap over 14 days is 50% -> 70% -> 80%, not 50% -> 70/80/90%: a 90% week is not a valid G2 step-back and would forbid the three build weeks after it.
- Marathon peak long run is limited by the G3 share to ~23-25 km (spec: 30-32 km) because the weekly caps conflict with the share rule.
- Get faster: volume growth is 3%/week (spec: "flat to +5%").
- Build consistency is fixed at 3 days; the "add a 4th day after 4 completed weeks" rule is adaptive and belongs to the adjustment layer.

### Needs verification
- Recovery factors [0.80, 0.77] and taper reductions for 5K/10K/marathon are builder extensions derived from the table.
- 2-day weekly cap of 25 km is not in the spec.
- `experience` does not change any template yet.
- Base "fartlek" is implemented as strides.
- With a race date, the race weekday overrides the user's long-run weekday (warning).
- A baseline above the cap starts at the cap (warning); a baseline below days x 3 km is refused.
- Threshold pace is estimated from easy pace; timed steps are sized with easy pace.
- Go-farther target above the 22 km half cap is clamped; unreachable targets end short with a warning.
- Gap days must be supplied by the caller (`PlanParameters.gapDays`); detection from run history is MissDetector's job.
- Weight-loss modifier only records which weeks pause the deficit focus; the coach message and G7/G8 checks live elsewhere.

### Open issues
- None known in the engine. Interaction with SwiftData persistence of `templateID` and `PlanModifier` is not wired.

---

## Phase 2+
Pending. See `BUILD_PLAN.md` for milestone breakdown.

---

## Planning review fixes, batch B2 (branch julian-abhari/nm-b2-planning)
Fixed (review `planning.md`): M3 dropped goals filtered in `AdjustmentInputBuilder` (active only, primary from `plan.primaryGoalID`); M4 validator `.raceDateWouldMove` + `afterWeekIndex < 0` rejected (mutator no longer falls back to the last week); M5 step-back copies live workouts only (validator and mutator); M6 one definition, `WorkoutStatus.isLive` (planned/completed/paused), used by `WeekSnapshot.runDays`, `PlanMutator.recomputeWeekTargets` and Today week target, and the gate matches violations by `PlanViolation.identity` (rule + week/workout) and refuses a matching one whose `severity` grew (so an existing violation can be eased but never worsened); M7 (owner decision Dec 22) return ramp only for a measured gap, shown in the plan preview, TRAINING_TEMPLATES and ORCHESTRATION updated; M8 tempo/interval T from `ThresholdPace.resolve(referenceEffort:)` (stored in `parametersJSON`, `GeneratedPlan.thresholdPace`); M9 G7 inputs (rate, target BMI, confirmed-aggressive flag from `Goal.maxWeeklyLossPercent > 0.5`) in setup and `AdjustmentInputBuilder`, setup UI toggle for the 0.5-1.0% confirm; MINOR 3 validator week membership by `startDay` (same rule as the mutator), later-week `startDay` now shifts in the step-back simulation; MINOR 10 failed move/pause no longer leaves a `.proposed` record; hollow tests in MINOR 1 replaced, valid-op false-positive test added; tests for warm-up/cool-down on every generated quality session.
Behaviour changes to know: a week with a missed run no longer counts it in Today's week target (ring can reach 100%); paused weeks keep their target (mutator used to zero it); the validator's move simulation keeps the run's status (it used to mark it `.moved`); `PlanOverviewState` adherence still counts missed runs (reads all statuses). PreviewData now uses `WorkoutSpec` factories and `PlanCopy` (sample week targets changed, e.g. week 3 = 22.2 km).
Not changed (owner decisions pending): `.moved` in MissDetector, race-pace long-run segments, fuel flag vs step-back weeks. Not fixed: MINOR 2 (loose tolerances), 4-9 except the threshold/confidence part of 9.
Needs a device: nothing new; watch pace alerts for tempo steps now use the reference-effort T (check on device).
Gaps: G7/G8 run only when current weight is known (Health weight or a goal start weight); Settings > Profile & goals does not re-check the weight guardrails when a weight goal is edited.
Sample data: "No runs logged" next to 88% adherence is a UI wording issue, not data (Monday morning, 0 runs this week yet; 88% = 7 of 8 plan runs in the past two weeks). Not changed.

---

## Coach, batch B3 (branch julian-abhari/nm-b3-coach)
Fixed (review `coach-settings.md`, `ui-a11y.md`): B1 `PlanGateValidator` runs the real `AdjustmentGate`/`PlanValidator` over a fresh plan snapshot and the full validation context on every coach call (the service never runs without a validator source); all spec'd coach surfaces, each with an offline fallback: Plan Adjust "Ask coach / Ask coach again" (stores a `.coach` proposal only after the gate; rules suggestion stays otherwise; pain/illness never calls the coach), Today coach note (cached per day; template "why" offline; a validated suggestion becomes a proposed adjustment, never applied), Run Detail comment (on demand, cached on the run, hidden when unavailable), plan preview coach note (aggregates only), onboarding coach step (skippable, reuses Coach Connection). M1 units from the snapshot, M2 service/budget follow config changes, M8 generated-workout limits, M12 chat reply guard (calorie and medical patterns), M13 stream cancel/HTTP status/retry, M14 new-chat race, m1 temperature, m2 token budget, m4 snapshot fields, m6 orphan `</think>`, m9 unvalidated client task methods removed, T1-T3/T6/T7 real-path tests, M5 status probe at launch/foreground and on chip tap.
Needs the real model server / device: JSON-schema mode and streaming against the real server (spike S2), ATS with the Tailscale IP, the `GET /models` probe on a real tailnet, and how real models word run comments and today notes.
Fixed after review: `insertStepBackWeek.afterWeek` from the model is 1-based (like `W3`), converted to the 0-based `afterWeekIndex` in `PlanOperationMapper` (`< 1` rejected, unknown weeks rejected by `PlanValidator`); schema, system prompt and LLM_CONTRACT say so. Other week numbers crossing the boundary (snapshot `week`, `PlanPersonalizer` weeks, `weekNotes[].week`) are 1-based already; the weekly review carries none.
Not changed (product/spec calls): temperature mapping (structured clamp 0.2-0.4, chat = setting + 0.3); `AdjustmentInputBuilder` never sets `pace`, so `signals.pace` is absent; the plan preview coach note cannot carry operations (no saved refs), the template plan is what is saved; the sample `PreviewData` plan already violates G2/G3 (the gate only refuses worsening); the WatchWindowPlanner test point (T6) belongs to the Health/Watch builder.

---

## Review fixes B1: Health sync and Watch (branch julian-abhari/nm-b1-sync)

### Done
- **Sync wired into the app (blocker).** New `SyncCoordinator` (`App/SyncCoordinator.swift`) builds `HealthSyncService` from the live `ModelContainer` and runs it on launch, on foreground, after Health access is granted (onboarding and Settings re-check), after a new plan is activated, and on pull-to-refresh in Today, Plan and Progress. Runs never overlap: a trigger that arrives mid-run folds into one follow-up pass. The coordinator publishes `healthState`, `lastSyncedAt`, `revision` and `watchMessage` for the UI. `detectMisses` is now synchronous, so SwiftData models never cross executors.
- **Authorization and time zone.** Health state is refreshed on every pass and observable. Live Health services are built from the active plan's time zone and rebuilt when it changes; the `America/Chicago` defaults are gone (before a plan exists the services use the device zone, because no plan day exists yet).
- **One Watch window.** `WatchWindow.desired` is the only desired-set implementation: rolling 7 days when the toggle is on, plus every run marked sent, minus moved/completed/skipped/paused/past runs. `WatchScheduleSync` reconciles on launch, foreground, plan activation, plan edits (apply, undo, move, skip) and Settings, and rewrites the `watchScheduledAt` markers from the result. A moved sent run carries its marker to the copy. Dead `Features/Watch/WatchWindow.swift` and its tests are deleted. Turning the toggle on requests scheduling permission; "not authorized" and "unavailable" have their own messages.
- **Matching.** A manual unmatch sets `CompletedRun.userUnmatched` and sync no longer re-matches it; the adjacent-day "No" is stored in `CompletedRun.adjacentPromptDeclined`. Both are additive attributes with defaults (lightweight migration, tested against a store written with the old shape). One `MissEvent` per workout.
- **Intake (spec §4).** An unchosen source is never picked arbitrarily (nil + choose prompt). Deficit math uses only logged days (>= 1 entry), not today, and excludes < 800 kcal days unless there are >= 3. Weight needs >= 2 samples per 7-day window or is "limited data".
- **Easy-day pace guard.** When on, easy and long runs export with a heart-rate zone 2 alert on by-feel steps (`EasyPaceGuard`, applied for Today, Workout Detail, the window and reconcile).
- **Moved runs (owner decision Dec 22 2026).** `.moved` neither counts nor breaks the consecutive-miss streak. Recorded in `ORCHESTRATION.md`.

### Deviations / notes
- `HEALTHKIT_WORKOUTKIT.md` is unchanged except where noted in `ORCHESTRATION.md`: the guard uses HR zone 2 (the spec allows "HR zone 2 or an optional alert").
- Spec §7.1 "sent" markers: a run the user sent stays on the Watch after the toggle is turned off, as long as it is upcoming and planned.
- Settings help text for the pace guard changed to describe the zone 2 alert.
- `MissDetecting.detectMisses` lost `async` (protocol, detector, mock and tests).

### Not fixed here
- Runs without distance statistics (owner decision pending); observer queries / background delivery; duration never reaches the matcher (M6 third bullet); M8 weight rule is applied in the adjustment input builder only.
- Test named `testMissDetector_busySickBusy_returns1` asserts 2 (sick is skipped, two counting misses). It is not about moves, so it was left as is.

### Needs device verification
- The sync path against real HealthKit (authorization refresh, anchored queries, background/foreground timing).
- Scheduling permission prompt when the toggle is turned on; the Watch window rolling forward; moved/skipped runs disappearing from the Watch; the zone 2 alert showing on easy and long runs.
- Pull-to-refresh and foreground sync on a device with real data; store migration on an existing install.


## Settings, data handling, warnings and weight from Health (branch julian-abhari/nm-b4-settings)
- **Delete all** now removes every SwiftData model (swept from `SchemaV1.models`), scheduled Watch workouts (failure is reported: data is still deleted and the toast tells the user to clear the Watch app), the app's UserDefaults domain, coach connection and key, plan-adjustment undo logs and the exported file, and resets the in-memory coach (`applyCoachConfig(LLMConfig())`).
- **Export** is a readable summary (profile, goals, plan with weeks and workouts, runs), spec updated; fetch and write errors surface. The file is removed when the share sheet closes.
- **Profile & goals:** weight target edits run the G7 rate and BMI checks (rate uses the latest Health weight only within 30 days, else the goal's start weight); 0.5-1.0%/week is accepted only up to a ceiling already confirmed in the plan builder. Run days 2-5 via `TrainingConstants.Guardrail.runDaysPerWeekRange` (saved 6-7 clamp to 5). Save tolerances compare against what the field showed (1 s, 0.1 lb/kg are edits; rounding is never saved).
- **Weekly review** is rebuilt when the week's stats differ from the stored review. **Save to plan** keeps a Watch marker so the plan-edit reconcile replaces the old workout.
- **Weight from Health:** goals step and builder read the latest weight on open and after a grant; shown with its date (also in Settings); older than 30 days it is shown but not used for guardrails; sync reads body mass and workouts from scratch when no local rows exist and keeps the newest weight past the 12-month backfill; missing weight explains how to check permission without saying denied.
- Dead `TabRoots.swift`, `ShellContext` and unused Settings/Shell strings removed; one disclaimer string remains (`SettingsUI.disclaimer`, shown in Settings > About).
- Zero warnings outside `OnPace/Coach`; 11 remain inside it (OpenAICompatibleClient: unused values, redundant casts, captured `pump`).
- Open: onboarding's day picker still uses literal `2...5` (could adopt the constant); unused `Strings.Shell.coach*` kept for the coach builder; needs device check of weight read and Watch replace.


## UI and accessibility fixes, batch B5 (branch julian-abhari/nm-b5-ui)
Fixed (reviews `design.md`, `ui-a11y.md`; each checked against merged code first):
- **Majors:** a skipped/moved/missed/paused Today workout is a calm `closed` state with tomorrow, no Send to Watch (a11y M1); the permission explainer sheet has Close, a working "Continue without it", and a real "Connect Health" (system prompt, then sync, then close) while Health is undetermined (a11y M2); "Not set up" chip is gray and only a button when it has a handler, never nested inside the Settings row (design M2, a11y M3); Move/Mark done/Skip moved to an ellipsis menu in the card header (Today) and the toolbar (Detail), Details is a text link, Send to Watch is the only filled button (design M3); Progress: week block and a labelled "Last 4 weeks" ring block, zero state is "0 mi / No runs yet" (design M4); one back control in onboarding (design M5); a second miss with no validated proposal keeps Move / Let it go / I did it plus an explanation (design M6; the Today banner vs sheet mismatch is not changed); caution warnings (short plan, compressed, capped baseline, unreachable long run) get their own warning card with a triangle, neutral notes stay separate (design M7); replace-plan confirmation is attached inside the builder sheet, verified in the simulator by a UI test (a11y M7). Design M1 (blue) is gone: the `StatusInfo` asset is already teal.
- **Minors:** disabled buttons keep a readable label on a muted fill (m6); `textSecondary` is now a darker custom color (4.5:1+ on canvas, surface and muted surface, light and dark; m16, m8); `PhaseTaper` light darkened to pass 4.5:1; Coach quick-action chips no longer clip at the margin and scale at accessibility sizes (m15 partly: dimmed 0.55 when unavailable); Watch sheet no longer starts with "Tap Send to Watch" (m17); adherence ring is spoken as "No data yet" instead of a dash; Watch-send success and failure are announced to VoiceOver.
- **Phase 4:** accessibility pass as above plus a UI test at accessibility XXXL; app icon (original green mark, light/dark/tinted PNGs at 1024) and launch screen (`LaunchLogo` image with "Keep Moving Forward" on `Canvas`); 9 XCUITest smoke tests (tabs, Send to Watch, skip removes it, Plan to Detail, Missed Run buttons, second miss not a dead end, permission explainer, onboarding to preview, replace-plan dialog, AX text size); `ThemeContrastTests` over the theme pairs (4.5:1).
- **Info.plist (owner: note for the other checkout):** `Config/OnPace-Info.plist` gains one key, `UILaunchScreen` (`UIColorName` Canvas, `UIImageName` LaunchLogo), appended before the closing `</dict>`. Expect a trivial merge with the uncommitted change.
- **Launch args:** new `-ui-health undetermined` (with `-ui-scenario`).
Not fixed: design m1 (tab bar overlap, native), m2 (capture hygiene), m3 (header patterns), m4 (metric tiles), m5 (phase legend), m7 (missed banner weight), m9 (empty lower half of the missed sheet), m10, m11-m13 (sample fixtures: tempo detail, weekly review text, mismatched dates), m14 (greeting zone); a11y minors 1-3, 5 (partly), 9-15 except those listed above; a11y M4-M6 and M8 were fixed or decided in earlier batches (coach and settings). Toast icon tint (a11y minor 4) not changed.
Needs device/eyes: the icon and launch screen look (rendered only as PNGs, not inspected on springboard), VoiceOver announcements, real Health prompt from the explainer.
Tests: 1261 unit, 9 UI, all passing.
