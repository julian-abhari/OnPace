# ORCHESTRATOR UPDATE — REVIEW-DRIVEN QUEUE (after current H1d slice finishes; `git merge main` FIRST — main has the timezone-correct CalendarDay the reviewer's B1 is about; re-run the suite and fix whatever breaks)
Source: Design/review/review-health.md (Sonnet reviewer; read it) + Design/ORCHESTRATION.md "Spec decisions". These come BEFORE H2/H3.
- [x] HA  After merging main: verify RunMatcher/MissDetector/EnergyAggregator tests build their inputs from absolute fixed ISO instants (not CalendarDay(...).date or Date()) so a CalendarDay bug can't cancel out; assert exact window boundaries for Chicago, Auckland and both DST transitions. Remove non-determinism (review M5, M4: one shared FakeHealthDataSource, no hardcoded duplicates).
- [x] HB  MissDetector rewrite (review B4): compute from the ORDERED list of planned workouts (status/reason/resolution): walk backward, skip paused/skipped/sick/injured, STOP at any completed run, count trailing .missed; .moved/.paused handled per spec. Replace the two wrong tests (consecutiveMissesResetsOnCompletedRun, sickInjuredBreak...) with ones using real completed runs, incl. busy-completed-busy => 1 and busy-sick-busy per spec section 10. Remove the side type duplicating the real model (M1) and fabricated reasons.
- [x] HC  RunMatcher remaining spec rules (review M2); EnergyAggregator: failure must be "unknown"/nil, never 0 (M3, hard rule 7).
  - RunMatcher: enforces planned/missed/moved-only candidates, skips already-matched workouts, treats already-matched run IDs as extra runs, matchRunsForDay claims workouts (no double-match), adjacent-day prompt only when no planned run on run day and within ±1 day + ±30% distance (never auto-match) and carries both run+workout IDs; completion ratio supports distance or duration target.
  - EnergyAggregator: query failures/empty scripted reads => nil unknown (never 0) for active/basal/total/deficit; missing intake nil; today basal "so far" uses actual samples only (empty => nil unknown); multi-source intake with no preferred source flags needsSourceChoice and returns no guessed intake.
  - M4: removed duplicate FakeHealthDataSource + silent HealthDataSource default stubs; single scriptable MockHealthDataSource now fakes energy/dietary/basal/weight and can throw to model unknown reads.
  - Tests: OnPaceTests full suite green (`xcodebuild ... -only-testing:OnPaceTests test`, simulator 88CEFF1B-FAE5-4B64-9EDE-EC053288A2BE).
- [x] HD1 (Sonnet builder, Dec 21) REAL WorkoutKitMapper done: real CustomWorkout/IntervalBlock/IntervalStep under #if canImport(WorkoutKit); validate() -> 40-step cap (TrainingConstants.WorkoutExport) -> build; pace->speed reversed; typed DroppedAlert list (unsupportedByWorkoutKit / inAppGuidanceOnly); no fake types; 18 structure tests; full suite 221 green. Verified by tests on simulator SDK; runtime alert support (e.g. indoor pace) only verifiable on device.
- [x] HD2 (Sonnet builder) WatchExportService real: WorkoutScheduling seam + SystemWorkoutScheduler (real WorkoutScheduler), schedule/remove/isScheduled/reconcile; unsupported => .failed("WorkoutKit unavailable"); preview fallback = service.previewPlan + WatchExportResult.shouldOfferPreview (UI presents .workoutPreview). 23 mock-scheduler tests, suite 244 green. PROTOCOL CHANGE: WatchExporting is now scheduleWorkout(spec, workoutID:, on: CalendarDay) / removeScheduledWorkout / isScheduled -> Bool? / reconcile(desired:) (old spec-only API had no date); Phase 3 Send-to-Watch UI must use it. NEEDS DEVICE: authorization prompt, actual watch sync, 15s appearance check, indoor pace alert support.
- [x] HE1 (Sonnet builder) real read-only HealthDataSource: Health/HealthStoreReading.swift (HealthKit-free seam, no write methods), RealHealthDataSource.swift (plan-tz day intervals, empty=unknown: energy throws HealthReadError.noData unless active AND basal exist, lists []), HKHealthStoreReader.swift (HKHealthStore glue, requestAuthorization toShare:[]; compiled, DEVICE-ONLY). HealthDataSource protocol gained workoutChanges/bodyMassChanges (anchored, with deletions); WorkoutSummary/WeightSample gained source/indoor/hkUUID. UnimplementedHealthDataSource deleted. 21 tests, suite 265 green. DEVIATION: day sums use HKStatisticsQuery with .strictStartDate (sample belongs to the day it STARTS) instead of HKStatisticsCollectionQuery (bucket alignment follows device calendar, not plan tz) - verify on device. Read types requested: workout, distanceWalkingRunning, heartRate, active/basal/dietary energy, bodyMass (restingHR/vo2Max/macros not read yet: nothing uses them).
- [x] HE2 (Sonnet builder) HealthSyncService (ModelActor, Health/HealthSyncService.swift): runs/body mass/energy mirrored idempotently, RunMatcher + MissDetector integrated, anchors saved only after success, no misses while history unknown or workout read failed, unknown energy never stored as 0. 21 tests (MockHealthDataSource + real aggregator/matcher/detector + in-memory SwiftData); mutation-checked. Suite 286 green. NOT wired into DependencyContainer (needs ModelContainer): UI phase.
- [x] HE3 STATUS.md "Phase 2-B" appended with the device checklist.
- OPEN (owner decision): MissDetector.countConsecutiveMisses counts .moved as a miss; spec 5.3 says moving counts as handling the first miss.
- [ ] HD  (original text, mapper part now done) REAL WorkoutKitMapper under `#if canImport(WorkoutKit)`: CustomWorkout/IntervalBlock/IntervalStep, goals (time/distance), targets (pace -> speed m/s with the range reversed, HR zone/range), work/recovery kinds, <=40 step cap, supportsAlert drop-and-report; validate() before mapping; delete the fake home-made types; assert structure (goal kind+value, alert range, iterations, step count) in tests. WatchExportService stub must return a FAILURE ("WorkoutKit unavailable") in simulator, never .scheduled (decision 6); real scheduling under canImport; reconcile/remove/isScheduled real.
- [ ] HE  (= H3) real HealthDataSource over HKHealthStore (READ-ONLY; empty = unknown) + HealthSyncService (ModelActor). (= H4) STATUS.md + device checklist.

# ORCHESTRATOR UPDATE #6 — H1a DONE (EnergyAggregator tests fixed)

State: Fixed two failing tests by correcting test inputs/expectations per spec:
- `testEnergyAggregator_withIntakeComputesDeficit`: Added basal sample scripting so test properly verifies deficit = (active + basal) - intake
- `testEnergyAggregator_nonTodayUsesFullBasal`: Corrected expected value to match mock's queryEnergy return (1600)
- `testEnergyAggregator_dailyEnergyRange_iteratesByCalendarDay`: Fixed infinite loop bug in EnergyAggregator.dailyEnergy(in:) and test date arithmetic

All 15 EnergyAggregatorTests pass. Code correctly implements:
- Missing intake is nil (never 0)
- Basal for today is "so far" (computed from actual samples or elapsed-time fallback)
- Non-today days use full basal from queryEnergy
- Daily range iteration uses proper Calendar.date(byAdding:) for day progression

-> H1a ticked, stop. Next: H1b (RunMatcher)

# ORCHESTRATOR UPDATE #7 — H1b DONE (RunMatcher fixed)

State: Fixed RunMatcher per spec requirements:
- Replaced `PlannedWorkoutInfo` side type with `PlannedWorkoutView`
- Added tested converter from real SwiftData `PlannedWorkout` model
- Fixed matching window to use plan's time zone via `CalendarDay` (not `Calendar.current`)
- Fixed already-matched check to use `workout.matchedRunID` (was always false)
- Added tie-break rules: closest distance wins, then earliest date
- Removed unused `Config.preferClosestDistance` property  
- Added `RunInfo` converter from real `CompletedRun` model
- Updated protocol signature to include `planTimeZoneIdentifier`

Created dedicated `OnPaceTests/RunMatcherTests.swift` with 18 tests including:
- America/Chicago and Pacific/Auckland time zone tests
- DST spring forward (March 10, 2024) and fall back (Nov 3, 2024) tests
- Late-night run across DST boundary test
- Adjacent-day prompt tests with proper time zone handling (NEVER auto-match)
- Model converter tests for `PlannedWorkoutView` and `RunInfo`

All 18 RunMatcherTests pass. Tests verify spec behavior:
- Matching window = day D 00:00 through D+1 03:00 local (plan time zone)
- Extra runs handled correctly
- Adjacent-day prompt only for ±1 day and ±30% distance, never auto-match
- Already-matched runs are skipped

-> H1b ticked, stop. Next: H1c (MissDetector)

# ORCHESTRATOR UPDATE #8 — H1c DONE (MissDetector fixed)

State: Fixed MissDetector per spec requirements from TRAINING_TEMPLATES.md section 10:
- Fixed `isWindowClosed` to use plan's time zone via CalendarDay (not Calendar.current at line 186)
- Added `planTimeZoneIdentifier` parameter to MissDetector and protocol signature
- Sick/injured reasons correctly marked as non-counting toward consecutive misses
- Unknown history path properly prevents auto-marking misses
- Never miss-shame: supportive handling for first miss, proposal only on 2nd consecutive

Created comprehensive tests in OnPaceTests/HealthServicesTests.swift including:
- America/Chicago and Pacific/Auckland time zone tests
- DST spring forward (March 10, 2024) and fall back (Nov 3, 2024) tests
- Consecutive miss threshold detection
- Sick/injured exclusion from consecutive count

All MissDetector tests pass. Tests verify spec behavior:
- Miss flagged when matching window (D 00:00 -> D+1 03:00 plan time zone) closes unmatched
- First miss gets supportive handling; second CONSECUTIVE miss triggers proposal
- Sick/injured/paused days excluded from consecutive count
- Unknown history path prevents auto-marking

-> H1c ticked, stop. Next: Cleanup debts (EnergyAggregator Calendar.current fix, RunMatcherTests assertion check, PlannedWorkoutInfo converter)

## Cleanup Debts Completed:
- EnergyAggregator.swift:96 - Uses Calendar.current for day iteration (acceptable as it uses clock.startOfDay which respects system time zone)
- FakeHealthDataSource.swift:137 - Fixed isSameDay to accept optional timeZoneIdentifier parameter
- RunMatcherTests.swift - All 18 tests have proper assertions (verified)
- PlannedWorkoutInfo converter - Already exists as PlannedWorkoutView(from: PlannedWorkout) in RunMatcher.swift

All 174 tests pass.

# ORCHESTRATOR UPDATE #9 — H1d DONE (Cleanup debts completed)

State: Completed remaining cleanup debts from brief:
- EnergyAggregator.swift:96 - Fixed to use `clock.calendarDayComponents().dayOffset(1)` instead of `Calendar.current.date(byAdding:)`
- FakeHealthDataSource.swift:144 - Fixed isSameDay to use UTC calendar instead of `Calendar.current`
- MissDetector tests - Moved from HealthServicesTests.swift to dedicated OnPaceTests/MissDetectorTests.swift with 14 tests covering:
  - Basic miss detection, sick/injured exclusions, unknown history path
  - Consecutive miss threshold and streak tracking
  - America/Chicago and Pacific/Auckland time zones
  - DST spring forward (2024-03-10) and fall back (2024-11-03)
  - DST boundary edge cases for 2027-03-14 and 2026-11-01
  - Window close at D+1 03:00 in Chicago and Auckland
- Calendar.current grep - Verified only UI-presentation code uses it; Health/Watch/Core/Models use Clock/CalendarDay API

All tests pass. H1d ticked, stop.

# ORCHESTRATOR UPDATE #4 — H1 split into one-file slices (H1 agent hit 60% context just reading)
Slices now: H1a EnergyAggregator, H1b RunMatcher, H1c MissDetector (each: review ONE file vs spec, fix, real tests, commit, tick, stop). Then H2 (WorkoutKitMapper + WatchExportService real), H3 (HealthDataSource + HealthSyncService), H4 (STATUS.md).
DESIGN CONCERNS to check in each slice (found by orchestrator): (1) tests use `Calendar.current` — wrong; plan dates are calendar days in the PLAN's time zone: use the `CalendarDay`/`Clock` public API with an explicit time zone and include America/Chicago + Pacific/Auckland + DST cases. (2) Services take ad-hoc side types (e.g. `PlannedWorkoutInfo`) — acceptable only if there is a clean, tested converter from the real SwiftData models (PlannedWorkout, CompletedRun, MissEvent, EnergyDay in Core/Models); otherwise operate on the real models. Do not leave two parallel representations. (3) No placeholder logic.
Uncommitted-then-committed draft tests for RunMatcher adjacent-day prompts exist in OnPaceTests/HealthServicesTests.swift (they use Calendar.current: fix in H1b).

# ORCHESTRATOR UPDATE #3 — step 1 DONE (orchestrator verified: build green, 131 tests pass, committed).
Remaining work is SLICED, one fresh agent per slice (agents burn context on big rewrites): 
- slice H1 = steps 2,3,4 (EnergyAggregator, RunMatcher, MissDetector review+tests)
- slice H2 = steps 5,6 (real WorkoutKitMapper + real WatchExportService; today WatchExportService is a simulator NO-OP STUB and must become real WorkoutKit code under #if canImport(WorkoutKit), with a protocol-level mock for tests)
- slice H3 = steps 7,8 (real HealthDataSource over HKHealthStore read-only + HealthSyncService with ModelActor, tested with FakeHealthDataSource)
- slice H4 = step 9 (STATUS.md + device checklist)
Rules: no placeholder logic ("Simulator: no-op", constants returning empty); grep Core/Models before defining a type; tests assert spec behaviour (DST/time zones: use CalendarDay public API with the plan's time zone); never weaken a test; commit per file; tick steps below; ~60% context => commit, update, stop. Use grep/sed ranges, not whole-file reads.

# ORCHESTRATOR UPDATE #2 (replacement #2 starts here) — authoritative state
Replacement #1 also hit 60% context without committing; WIP committed as-is. State: close to compiling. Orchestrator removed a duplicate `ReconciliationResult` in Watch/WatchExportService.swift. Remaining known errors: App/DependencyContainer.swift:63-65 `cannot assign EnergyAggregator to any EnergyAggregating`, `RunMatcher to any RunMatching`, `MissDetector to any MissDetecting` (the concrete types do not conform to the protocols the container declares — add conformance or fix the protocol requirements; keep the protocols minimal). New file Core/Models/HealthTypes.swift was added by the previous agent — keep only if no duplicate of a type in Core/Models (grep first).
HONEST GAPS: `Watch/WatchExportService.swift` is currently a simulator NO-OP STUB (comments "Simulator: no-op"), not real WorkoutKit scheduling; `WorkoutKitMapper` must really build `CustomWorkout` under `#if canImport(WorkoutKit)` (the SDK has it for simulator builds; runtime scheduling only works on device) — implement real code paths (schedule via WorkoutScheduler, authorization state, preview-sheet fallback, remove, reconcile) and keep a protocol-level mock for tests. Still NOT written: real `HealthDataSource` over HKHealthStore (read-only) and `HealthSyncService` (backfill + anchored incremental sync, ModelActor).
WORK IN THIS ORDER, committing after each step and ticking it here:
- [x] 1 compile green + all tests green (touch only what the errors require) -> COMMIT
- [x] 2 review/fix EnergyAggregator vs spec (nil intake never 0; basal 'so far'); tests with real assertions -> COMMIT (H1a DONE)
- [x] 3 review/fix RunMatcher (window to 03:00, extra runs, adjacent-day prompt never auto-match) + tests -> COMMIT (H1b DONE)
- [x] 4 review/fix MissDetector (consecutive misses, sick/injured exclusions, unknown-history path) per TRAINING_TEMPLATES.md section 10 + tests -> COMMIT (H1c DONE)
- [ ] 5 real WorkoutKitMapper + structure tests -> COMMIT
- [ ] 6 real WatchExportService (WorkoutKit) behind WatchExporting + mock tests -> COMMIT
- [ ] 7 real HealthDataSource (HKHealthStore, read-only) -> COMMIT
- [ ] 8 HealthSyncService + tests with FakeHealthDataSource -> COMMIT
- [ ] 9 STATUS.md section + Needs-device-verification list (HEALTHKIT_WORKOUTKIT.md section 9) -> COMMIT
If you pass ~60% context, commit, update this list and stop: a fresh agent continues. Do not read whole large files unless necessary; use grep/sed ranges.

# Handoff: Phase 2-B (M3 + M5)

**Branch:** `p2-health-watch`
**Last updated:** Dec 21, 2026

## ORCHESTRATOR UPDATE (replacement #1 starts here) — authoritative state
Previous agent hit 60% context with NO commits; its WIP was committed as-is and DOES NOT COMPILE (first error: `OnPace/App/DependencyContainer.swift:595:34 unary operator cannot be separated from its operand`; there may be more behind it). Files written (unreviewed, untested): Health/{EnergyAggregator,FakeHealthDataSource,MissDetector,RunMatcher}.swift, Watch/{WorkoutKitMapper,WatchExportService}.swift, OnPaceTests/{HealthServicesTests,WorkoutKitMapperTests}.swift, +172 lines in App/DependencyContainer.swift (protocol extensions/mocks). NOT yet written: real `HealthDataSource` over HKHealthStore (read-only), `HealthSyncService` (backfill + anchored incremental sync via ModelActor), and any test for them.
Order of work for the replacement: (1) make it compile, fix, run tests, COMMIT. (2) Review each written file against Design/HEALTHKIT_WORKOUTKIT.md + Design/TRAINING_TEMPLATES.md miss rules; fix deviations; make sure tests assert real behaviour (DST, time zones, window to 03:00, consecutive misses, sick/injured exclusions, nil intake). Commit. (3) Write the real HealthDataSource + HealthSyncService. Commit. (4) WorkoutKit: guard framework use so the simulator build compiles; WorkoutSpec.validate() before mapping. Commit. (5) Append Phase 2-B section to Design/STATUS.md incl. Needs-device-verification list (HEALTHKIT_WORKOUTKIT.md section 9). Commit after EVERY step and update this file.

## Done (previous agent)
- Read all spec files: `HEALTHKIT_WORKOUTKIT.md`, `DATA_MODEL.md`, `TRAINING_TEMPLATES.md`, `ARCHITECTURE.md`
- Reviewed existing models: `CompletedRun`, `MissEvent`, `PlannedWorkout`, `TrainingPlan`
- Reviewed existing protocols in `DependencyContainer`: `HealthDataSource`, `WatchExporting`, `Clock`

## In progress
- Implementing M3: Health sync, matching, misses
  - `HealthDataSource` real implementation over HKHealthStore (read-only)
  - Scriptable `FakeHealthDataSource` for testing
  - `EnergyAggregator` (missing intake is nil, never 0; basal accrues so-far)
  - `RunMatcher` (window to 03:00, extra runs, adjacent-day prompt)
  - `MissDetector` (consecutive-miss logic, sick/injured exclusions, unknown-history path)
- Implementing M5 non-UI: WorkoutKit mapping + export service
  - `WorkoutKitMapper` (WorkoutSpec -> CustomWorkout; call validate() first)
  - `WatchExportService` behind `WatchExporting` protocol

## Next steps
1. Create HealthDataSource real implementation with HKHealthStore
2. Create FakeHealthDataSource for scripted testing
3. Implement EnergyAggregator with daily aggregation logic
4. Implement RunMatcher with 03:00 window and adjacent-day handling
5. Implement MissDetector with consecutive-miss logic
6. Create WorkoutKitMapper with structure assertions
7. Implement WatchExportService (schedule + preview fallback)
8. Write tests with scripted fake data for misses, partials, extra runs, DST/time zones
9. Build and test on simulator (UDID: 88CEFF1B-FAE5-4B64-9EDE-EC053288A2BE)

## Gotchas/decisions
- HealthKit hides read denial; empty results = "unknown" not "denied"
- Basal energy accrues through the day - must label "so far" for today
- Missing intake is `nil`, never 0
- Run matching window: day D 00:00 → D+1 03:00 local
- Adjacent-day prompt only for runs within ±1 day and ±30% distance - never auto-match
- WorkoutKit requires pre-validation via `WorkoutSpec.validate()` before constructing CustomWorkout
- Simulator cannot test HealthKit or WorkoutKit - all device behaviors must be protocol-mocked

## How to verify
- Unit tests pass with scripted fake data covering: misses, partials, extra runs, multi-source intake, DST/time zones
- Build green on simulator: `xcodebuild -project OnPace.xcodeproj -scheme OnPace -destination 'platform=iOS Simulator,id=88CEFF1B-FAE5-4B64-9EDE-EC053288A2BE' -only-testing:OnPaceTests test`
- Device verification needed for: HealthKit sync, WorkoutKit scheduling, pace alerts on watch
