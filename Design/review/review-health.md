# Review: p2-health-watch (reviewer: review-health)

Scope: OnPace/Health/*, OnPace/Watch/*, Core/Models/HealthTypes.swift, related tests.
Specs: HEALTHKIT_WORKOUTKIT.md, TRAINING_TEMPLATES.md §10, DATA_MODEL.md.
Branch head reviewed: 94f4e41 (merge of p2-health-watch was a no-op).

## Verified by running vs. only read
- **Ran:** `xcodebuild ... -only-testing:OnPaceTests test` on sim 3D3957BD → BUILD OK, **174 tests, 0 failures**.
  Green does not mean correct: the suite does not catch the BLOCKERs below.
- **Ran:** compiled `Core/Utilities/CalendarDay.swift` standalone in a scratch dir and called it (B1).
- **Read only:** everything else. No device and no WorkoutKit run is possible here.

---

## BLOCKER

### B1. `CalendarDay` ignores the plan time zone, so the matching window and miss cutoff are wrong
`OnPace/Core/Utilities/CalendarDay.swift:21-35` (used by `RunMatcher.swift:89,138-157,187-194` and `MissDetector.swift:191-212`).
- `init(date:timeZoneIdentifier:)` extracts y/m/d with a **UTC** calendar and stores UTC midnight in `.date`. `timeZoneIdentifier` is never used.
- Repro (ran it): 2024-03-10 22:30 America/Chicago (= 03:30Z Mar 11) → `CalendarDay` reports **Mar 11**, `.date` = `2024-03-11T00:00Z`. Chicago midnight Mar 10 is `2024-03-10T06:00Z`.
- Consequences:
  - Any evening run in the Americas lands on the next UTC day.
  - `isWithinMatchingWindow` uses `workoutDay.date` (UTC midnight) as the window start, so the window is shifted 5-6h for Chicago and about 12h for Auckland.
  - `MissDetector.isWindowClosed` builds the D+1 03:00 cutoff from the UTC-derived day, so misses can be flagged hours early or late.
  - `nextDay`, `previousDay`, `dayOffset` and `endOfDay` use `Calendar.current` (device zone). `endOfDay` is also wrong: it returns start-of-day minus 1ms.
  - The year/month/day init falls back to `Date()` on failure (`:56`).
- Why the tests miss it: they build inputs from the same buggy API (`CalendarDay(...).date`, `Date()`), so the error cancels out.
- Fix:
  - `date` is the start of day in the **plan** zone: `cal.timeZone = TimeZone(identifier: tz)`, then `cal.startOfDay(for:)`.
  - Extract y/m/d from that same calendar.
  - Implement `nextDay`/`dayOffset` with that calendar (`date(byAdding: .day)`).
  - `endOfDay` = next day's start.
  - Add tests with absolute `Date`s (fixed ISO instants), asserting the exact window boundaries for Chicago, Auckland, and both 2024 DST transitions.
- The file is outside my scope list but every time-handling claim in the handoff depends on it.

### B2. `WorkoutKitMapper` is a placeholder, not a mapper (handoff step 5 is unticked, and this is why)
`OnPace/Watch/WorkoutKitMapper.swift:36-65,124-131`.
- Returns home-made `WorkoutKitTypes.CustomWorkout` and `WorkoutStep(goal: "open", alerts: [])`.
- Every step becomes `"open"` with no alerts:
  - Goals (time/distance) are dropped.
  - Targets (pace→speed, HR zone, HR range) are dropped.
  - Interval work/recovery kinds, warmup/cooldown goals and step names are dropped.
  - The ≤40-step cap and the `supportsAlert` drop-and-report behavior are not implemented.
- `activity`/`location` are strings. There is no `import WorkoutKit` or `#if canImport(WorkoutKit)` anywhere in the repo.
- `isAvailable()` is hardcoded `false`.
- Violates spec §6 and hard rule 11's intent. Validate-before-map is present (`:80`), but nothing real is constructed.
- Tests (`WorkoutKitMapperTests`) only assert block counts, `displayName`, and `"running"`/`"outdoor"` strings. They cannot detect that goals and targets are lost.
- Fix:
  - Build real `CustomWorkout`/`IntervalBlock`/`IntervalStep`/`WorkoutStep` under `#if canImport(WorkoutKit)`.
  - `speed = 1000/paceSecPerKm`, with the range reversed.
  - Check `supportsAlert`, and return `droppedAlerts` to the caller.
  - Drop the fake types.
  - Tests: spec → assert goal kind and value, alert range in m/s, iteration count, and step count.

### B3. `RealHealthDataSource` and `WatchExportService` are stubs that return plausible empties/zeros
`App/DependencyContainer.swift:138-175` returns `(0,0)` energy, `[]`, and `nil`.
- No `HKHealthStore` exists (grep). Hard rule 4's read path is unimplemented, and handoff steps 7-9 are unticked.
- `Watch/WatchExportService.swift:48-54` "schedules" by validating and returning `.scheduled(UUID())`. The user would be told "Ready on your Apple Watch" when nothing was scheduled.
- `:71`, `:92-103` are no-ops that report success: `removeScheduledWorkouts`, `reconcileScheduledWorkouts` (returns 0 removed), and `isScheduled` (always `false`).
- `PreviewSheetPresenter.presentWorkoutPreview(_ plan: String)` takes a String, not a `WorkoutPlan`.
- Known and being replaced, but it must not ship as `.scheduled`. Until the real implementation lands:
  - return `.failed("WorkoutKit unavailable")` from the stub, or
  - make the stub's `.scheduled` unreachable outside tests.

### B4. `MissDetector` consecutive-miss logic diverges from spec and from its own test names
`OnPace/Health/MissDetector.swift:120-158`.
- Spec §5.3/§10: order scheduled non-rest runs chronologically and count the trailing `.missed` run. `sick/injured` and pauses **do not count** (skipped). A completed run **resets** the count.
- Code:
  - Takes only `[MissEvent]` filtered and sorted by `detectedAt`, not by planned workout date. There is no input for completed runs, so **a completed run can never reset the count**.
  - A `sick`/`injured` event `break`s the loop, which ends the streak. Spec says they don't count, not that they zero a streak.
  - The `resolution` switch is five branches that all do nothing (`.letGo`'s comment says it "breaks the streak", but the code counts it). `.moved` should count as handling the first miss; `.paused` should be excluded.
- Wrong outputs:
  - busy, completed, busy → code says 2 → "missed twice" proposal. That is wrong and would shame a runner who ran in between.
  - busy, sick, busy → code says 1; ambiguous, and the spec reading is 2.
- Tests assert the wrong behavior:
  - `testMissDetector_consecutiveMissesResetsOnCompletedRun` (HealthServicesTests.swift:507) never involves a completed run. It asserts 2 and the comment says "would break the streak in real usage".
  - `testMissDetector_sickInjuredBreakConsecutiveStreak` (:536) enshrines the divergence.
- Fix: compute from the ordered `PlannedWorkout` list (status + reason + resolution). Walk backward, skip paused/skipped/sick/injured, stop at completed (any ratio), and count `.missed`. Rewrite the two tests with real completed runs.

---

## MAJOR

### M1. `MissDetector` side type duplicates the real model; reasons are fabricated
- `Core/Models/HealthTypes.swift:11` `PlannedWorkoutInfo` is still used by `MissDetector.detectMisses`, and `RunMatcher` uses a second one, `PlannedWorkoutView`. That makes **three** representations (with the real `PlannedWorkout`).
- The handoff says the converter ("Cleanup debts") was resolved by `PlannedWorkoutView`, but `MissDetector` was left on `PlannedWorkoutInfo` (`DependencyContainer.swift:622,637` too).
- Pick one view type, or operate on the model inside a ModelActor.
- `detectMissReason` (`MissDetector.swift:215`) always returns `.busy`: "for now, default to busy". `.notCounting` is unreachable and its branch invents `.sick`. A miss is auto-labeled "busy" with no user input.
  - Better: create the `MissEvent` as `.unspecified`/nil reason and let the user choose.
- `suggestMissReason` (`:166`) maps a paused plan to `.sick` and a >14-day gap to `.injured`. Hard rule 6: the app must not infer illness or injury. Delete it.
- `MissDetectionResult.alreadyMissed` is never produced, because the `.planned` guard already filters those out.

### M2. `RunMatcher` ignores several spec rules
`OnPace/Health/RunMatcher.swift`
- **Status filter missing (`:83-91`).** Spec: only `.planned/.missed/.moved`. The comment says "skip completed, skipped, moved" but nothing checks `status`. A `.completed`/`.skipped`/`.paused` workout with `matchedRunID == nil` is a candidate and gets re-matched.
- **`matchedRunIDs` parameter is never read** (`:73`). A run already matched elsewhere is not excluded (spec §5.2.2). `.extraRun`'s doc says "or already matched run" but that never happens.
- **`matchRunsForDay` (`:111-134`)**
  - Takes a single `runStartDate` for several runs.
  - Does not accumulate matches, so two runs can both claim one workout. Spec: pick closest, others remain "extra run". Its only effect is to return duplicates.
  - Fix: take `[RunInfo]`, process in order, and remove the claimed workout after each pick.
- **Adjacent-day rule (`:94-96,179-214`)**
  - Spec: run on a day with **no planned run** and an unmatched plan within ±1 day. Code triggers whenever the window match is empty.
  - `abs(dayDiff) <= 1` includes 0, so same-day cases leak in.
  - `.adjacentDayPrompt(runID: suggested.id ...)` puts the **workout** id in a field named `runID`. A UI consumer will mix these up. Fix: carry both ids.
  - `.first` picks arbitrarily; it should pick the closest distance.
  - `dayDifference` (`:216`) uses a device-zone `Calendar` on UTC-midnight dates (see B1) and can be off by one across DST. Compare y/m/d ordinals instead.
- **Time-based workouts:** completion ratio is distance-only (`:101`). Spec: duration for time-based. A planned target of 0 m yields ratio 1.0 for anything. Closest-distance selection compares against 0.
- **Force unwraps:** `:155` `calendar.date(from:)!` and `:176` `.min{...}!` (guarded only indirectly). Use `guard`.
- **Ratio is capped at 1.0 (`:101`).** Fine, but `partialMatch` vs `matched` is the only signal; the spec wants the ratio stored. Check the caller stores it uncapped or capped consistently.
- `RunInfo` has no `isIndoor`/eligibility. The ≥800 m filter exists only in `findMatch`.

### M3. `EnergyAggregator`: failure collapses to zero; missing spec rules
`OnPace/Health/EnergyAggregator.swift`
- `:52-53` `try? queryEnergy ?? ActiveEnergySummary(0, 0)`. A HealthKit error or denied read becomes **0 kcal burned** and then a deficit. Hard rule 4/7 spirit: unknown ≠ 0. Make `DailyEnergy` active/basal optional, or throw/return an `unknown` state.
- `:133-137` the "so far" fallback invents basal at a hardcoded `1600 kcal/day`, a magic number outside `TrainingConstants` that is also a body-size guess. It silently feeds deficit math. Return `nil`/"limited data", or use the user's profile BMR.
- `:168-172` with no preferred source and >1 source, it silently picks the source with the most entries. Spec: ask once and show a warning chip until chosen. Return `needsSourceChoice` and **no** intake until chosen, or at least flag it. (Ties are non-deterministic: dictionary order.)
- Missing from spec §4:
  - `< 800 kcal` "possibly incomplete" flag, with exclusion from deficit math.
  - `intakeEntryCount ≥ 1` as "logged".
  - Weight `avg7dKg` needs ≥ 2 samples or "limited data" (`averageWeight` returns an average of 1).
  - `averageWeight` is a plain mean with no 7-day windowing in the function (the caller defines the range).
- `:96` `Calendar.current.date(byAdding:)!` plus force unwrap. The handoff calls this "acceptable". It is not: it is device-zone day stepping (rule: no `Calendar.current` for plan days), and DST days are 23/25h. Use the plan calendar. `Clock` should expose the plan-zone calendar.
- `isPartialDay` compares `todayDay.date == dateDay.date` via the Clock helper, which depends on B1 or on Clock's own zone. Verify.
- `queryAllDietarySources` and the other protocol-extension defaults (`:183-206`) return empty and `nil` silently ("concrete implementations override this"). A new conformer that forgets to implement them compiles and yields "no intake". Remove the defaults so the compiler enforces it.

### M4. Test data sources: duplicated, hardcoded, and the Fake doesn't fake what the aggregator reads
- `Health/FakeHealthDataSource.swift` and `MockHealthDataSource` (`DependencyContainer.swift:178`) are two fakes of the same protocol.
  - `Mock.queryEnergy` returns hardcoded 450/1600 regardless of input.
  - `Fake.queryEnergy` hardcodes basal 1600, ignores `sourceBundleID`, and doesn't use `energyData` (dead, never written).
  - `Fake` doesn't implement `queryDietaryEnergyBySource`, `queryBasalEnergySamples` or `queryWeightSamples`, so it falls through to the empty extension defaults. Its `addDietaryEnergy`/`addBodyMassSample` are therefore unreachable from `EnergyAggregator`, and `queryDietaryEnergy(for:)` is not a protocol method. It is dead scaffolding. `bodyMassSamples` is keyed by ISO day strings in UTC and `queryBodyMassSamples` parses them back, which loses time of day.
- Keep one scriptable fake and put it in the test target (or `#if DEBUG`), not the shipping Health folder.
- `isSameDay` in the Fake defaults to `Calendar.current` (see B1).

### M5. Tests: non-deterministic and weak on time handling
- `HealthServicesTests.swift` builds most cases from `Date()`, `Calendar.current`-adjacent logic and `CalendarDay(...).date` (e.g. :20, 54, 89, 207, 322, 390, 516). The outcome depends on when CI runs, and the same-day inputs can straddle midnight or the 03:00 cutoff.
- Chicago/Auckland/DST tests (`:598-737`, plus RunMatcherTests) build instants with the buggy `CalendarDay`, so B1 cannot fail them. Rewrite them with fixed absolute instants and `MockClock`, asserting exact boundary seconds: D+1 02:59:59 vs 03:00:00, spring-forward Mar 10 2024 and fall-back Nov 3 2024.
- `testMissDetector_skicsInjuredDontCount` (typo) and `testMissDetector_withPacificOucklandTimeZone`: rename to match.
- `WorkoutKitMapperTests` (see B2) assert only what the stub hard-codes.
- Handoff claim "All 18 RunMatcherTests have proper assertions (verified)" is not enough: they pass because of B1/M2.

---

## MINOR
- `MissDetector.swift:20` is an `actor` whose methods hold no mutable state; the `async` plumbing buys nothing and forces `await` on pure functions (`shouldTriggerAdjustment`). Make it a `struct`.
- `MissDetector.Config.missWindowHours = 48` is dead. The comment claims "~48h from day start". The real logic is D+1 03:00, and the fallback at `:209` uses 48h from the date instead.
- `MissDetector.detectMisses` takes `planTimeZoneIdentifier` per-call **and** in `init`. The init copy is what's used, and the parameter is ignored. Remove one.
- `MissDetectionEvent.triggersAdjustment` returns `isCounting`. One miss can never trigger; the real trigger is the consecutive count ≥ 2. The name is misleading.
- `MatchResult.noMatch(reason: String)`, an English string for logic. Use an enum.
- Magic numbers (800 m, 0.30, 0.5, 3, 2) live in local `Config` structs, not `TrainingConstants` (CLAUDE.md conventions).
- `WorkoutKitMapper.assertStructure` is a test helper in product code that uses `precondition`, which would crash a release build. Move it to the test target and use XCTAssert.
- `WatchExportService.swift:27` etc.: `scheduleOrPreview` falls back to the preview on `.validationFailed` too, which would present an invalid workout. Only fall back on `.notAuthorized`/`.failed`.
- Privacy: no logging found in this scope (good). Nothing touches keys or Keychain.
- No UI or copy in scope, so SCREENS.md A.2 and a11y were not assessed. `MissReason` defaulting to `.busy` (M1) would surface as copy later.

## Hard-rule check
| Rule | Status |
|---|---|
| 4 Read-only HealthKit | Vacuous: no HealthKit code exists yet. |
| 7 Intake nil not 0 | OK for the intake value. Violated for burned (M3). |
| 8 Units | OK (m/s, kcal, kg in scope). |
| 10 No double/make-up, no shaming | No copy in scope. Auto-`.busy` label and B4 over-trigger risk shaming. |
| 11 Validate before WorkoutKit | Present, but no real WorkoutKit objects yet (B2). |
| Time handling | Violated (B1, M2, M3). |

## Suggested order of fixes
1. B1 (CalendarDay), then re-run and rewrite the time tests (M5).
2. B4 and M1 (MissDetector on real models).
3. M2 (RunMatcher status, matchedRunIDs, adjacent rule).
4. M3 and M4 (aggregator failure/unknown states, single fake).
5. B2 and B3 (real mapper, exporter, HealthDataSource), already on the handoff list.
