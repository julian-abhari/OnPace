# Review: Planning module (branch p2-planning @ 405eb7c)

Scope: PaceZones, FeasibilityChecker, PlanValidator, PlanSnapshot, PlanParameters, WorkoutLibrary, TemplateEngine (WIP) and their tests. Specs: TRAINING_TEMPLATES.md, DATA_MODEL.md.

## What I ran (simulator BA022A41, per suite via -only-testing)
| Suite | Result |
|---|---|
| PaceZonesTests | 22 tests, 0 failures |
| FeasibilityCheckerTests | 22 tests, 0 failures |
| PlanValidatorTests | 42 tests, 0 failures |
| WorkoutLibraryTests | 38 tests, 0 failures |
| TemplateEngineTests | 21 tests, **197 failures**. Violations: G5 x94, G2 x39, G3 x31, G9 x20, G13 x10, G3b x3 |

- A single full `-only-testing:OnPaceTests` run hung about 8 minutes after the build with no test output. I killed it. I did not find the cause, so I ran suites individually.
- Not run, read only: everything marked "(read)" below. I did not write repro tests because the brief forbids edits under OnPaceTests/.

## BLOCKER

1. **PlanValidator crashes on any week with 0 or 1 run days.** `PlanValidator.swift:345`: `for i in 0..<(sortedRuns.count - 1)` traps on an empty range when `sortedRuns` is empty, and `0..<-1` is a fatal error. (read; the Swift range semantics are certain.) Reachable through `removeRun` of the last run in a week, `pausePlan`, or a week with only a rest entry. `validate(operations:)` re-validates the simulated plan, so a user "Let it go / remove" flow can crash the app. Fix: `for (a, b) in zip(sortedRuns, sortedRuns.dropFirst())`. Add a test with an empty week and a 1-run week.

2. **TemplateEngine units bug: `baselineWeeklyKm` is metres under a "Km" name.** `PlanParameters.swift:~73` (doc says meters, default `20_000`) vs spec §2 and name `baselineWeeklyKm`. `TemplateEngine.swift` divides by `20_000` ("scale"). Any caller that follows the name and passes 20 gets scale 0.001, so weeks of about 20 m. This violates hard rule 8 in spirit, and the tests only pass `20_000.0`. Fix: rename to `baselineWeeklyMeters` (or store km and drop the /1000 juggling), and add a test where baseline 20 km yields week 1 of about 20 km.

3. **Engine generates a plan that fails its own validator and the tests are red (known WIP).** Root causes I found, not just symptoms:
   - `TemplateEngine.swift:buildWorkouts`: workouts are placed on `startOfWeek.dayOffset(index)`, so a 4-day week is 4 consecutive days (G5 x94, G4 adjacency). `longRunWeekday`, `blockedWeekdays` and weekday alignment are ignored entirely (spec §5: long run on chosen weekday, quality at least 2 days from long run). Fix: first build a weekday layout (long run on `longRunWeekday`, quality 2+ days away, no more than 3 consecutive), then assign dates. Weeks should start on a fixed weekday, not on `startDate`.
   - Long run is always `.long` with a spec of one fixed distance, but the weekly total is computed separately, so shares (G3 x31) don't reconcile. Compute week total, then the long run as share, then distribute the rest.
   - G2 x39 and G9 x20 come from the hardcoded worked-example tables not matching the plan being built (e.g. the base-phase fartlek is typed `.tempo`, so it counts as a hard session and raises intensity every week). See MAJOR 4.
   - Do not loosen the validator; the failures are generator bugs (spec §12).

## MAJOR

4. **Engine hardcodes the §11 example instead of generating it.** `calculateWeeklyVolume`/`calculateLongRunDistance` contain literal arrays `[20,22,24]`, `[26,28,30]`, `[32,35,38]`, `[6,7,8]`... scaled linearly by baseline. That is not "volume progression": G1 (≤10%), the peak formula `min(1.9 × baseline, cap)` (spec §6) and the per-days/week caps are never applied; `TrainingConstants.Template.peakVolumeCap*` is unused. A 10 km baseline gets a 38 × 0.5 = 19 km peak regardless of the 1.9× rule. Tests added later would just mirror these arrays (tautology risk for S3c). Fix: derive from baseline, step-back factor, G1 headroom and the peak formula; use the §11 table only as the expected value in the S3c test.

5. **Magic numbers in the engine and snapshot, against CLAUDE.md "no magic numbers elsewhere".** `0.75`, `5_000`, `25` min, quality/recovery shares (`0.18/0.12/0.27/0.23/0.20/0.18`), `week % 4`, `12_000` race week, all in TemplateEngine; `* 5.0` and `* 6.5` min/km estimates in `PlanSnapshot.swift` (`hardMinutes`, `totalSessionMinutes`); fuel flag `5`, `500`, `3` in `PlanValidationContext.fuelFlagActive` (`PlanValidator.swift:152-153`) although `TrainingConstants.FuelFlag` already defines them; `391` and `1.2` in `FeasibilityChecker.fallbackResult`; spec numbers for quality sessions (reps, minutes) inline. `TrainingConstants.Phase.halfMarathonPattern` is a `[String]` that duplicates the engine's `[Phase]` pattern (two sources of truth); `Phase.Quality` strings are unused.

6. **Plan time zone and "today" handling.**
   - `TemplateEngine.swift:44` uses `TimeZone.current.identifier` for the plan. Spec/CLAUDE.md: plan's time zone. A plan generated while travelling shifts all days; `PlanParameters` has no time zone field. Add `timeZoneIdentifier` to the params.
   - `PlanParameters.swift:123` `weeksAvailable` uses `Calendar.current` + `.weekOfYear` on `Date`s (DST/zone bugs, truncates partial weeks). Use `CalendarDay` and plan zone. `startDate: Date = Date()` default is raw `Date()`; use `Clock`.
   - `PlanValidator.bestWeekIndex` (`:892-903`) compares `Date.timeIntervalSince` to pick a week, which is raw Date math for plan days.
   - `PlanParameters.Weekday.displayName` builds from `Calendar.current` (locale/first-weekday dependent) for display only; use `Calendar.weekdaySymbols`.

7. **Week membership is inferred from workout dates.** `WeekSnapshot` has no start date. `PlanValidator.contains(day:in:)` (`:882`) uses min/max workout date as week bounds, so `addRun` on a day before the week's first run (or after its last) is placed in a neighbouring week by nearest-start heuristic, then G1/G3/G4/G5 are evaluated against the wrong week. Also `restDaysCount`/`nonRunDayCount` in WeekSnapshot are unused or wrong. Add `startDay: CalendarDay` to `WeekSnapshot`; derive membership from it. (read)

8. **`insertStepBackWeek` simulation moves the race.** `insertingStepBackWeek` (`:715-750`) shifts every later week, including the race, by 7 days. Spec §10: race-date plans compress base instead of moving the race and warn. It also shifts workouts without checking that they are not completed or past, `afterWeekIndex == -1` silently anchors on the *last* week (`?? sorted.last`), and the new week copies the anchor's workouts rather than scaling the next week. Validator will then judge a plan the product must never produce. Fix: shift only forward weeks that are all future/planned, keep race date fixed (drop a base week, or reject when none is available), return a typed violation otherwise. (read)

9. **Race-pace long run detection has false positives.** `PlanSnapshot.swift` `hasRacePaceSegments` returns true when any step has a pace/HR target. Spec §9 allows an optional HR zone 2 target for easy/long runs, so a plain long run with an HR zone-2 target counts as a hard session (G4/G9/G13 inflated) and its `racePaceSegmentMinutes` looks only at `.work` steps with pace targets. Detect race pace by purpose + pace zone (half/marathon multiplier of T), not "has any target". (read)

10. **G10 bypass.** `changeType` to the *same* type with a new distance is a distance edit but skips G10 (`:544-553`); `scaleDistance` and `addRun` are checked inconsistently. Check every distance change against the original workout when `toType == workout.type`. (read)

11. **Spec conflicts the validator silently picks a side on (needs a decision, not a code fix).**
    - §5: 2-day week long = 60%, 3-day = 45%; §8 G3: long share ≤ 40% for ≤ 4 run days. The validator enforces 40%, so §5's 2- and 3-day layouts can never validate. The engine currently emits 3-day long at 45% share.
    - §2 allows `daysPerWeek` up to 6; G5 requires ≥ 2 non-run days. A 6-day week has 1. Validator rejects every 6-day plan.
    - G7: "default ≤ 0.5%, hard cap 1%" and "reject goals implying more". The code rejects above 0.5% (`:491-497`), making the default the cap. Decide whether 0.5–1% is rejected or merely flagged.
    Per CLAUDE.md ("stop and ask"), someone owning the spec must resolve these; add the answer to the spec in the same change.

12. **FeasibilityChecker divergences from §4.**
    - Extrapolation: spec says `D2/D1 > 4` → **low** confidence; code returns `.medium` (`FeasibilityChecker.swift` ~`:150`). Existing tests presumably assert the code value; check them.
    - "Within last 8 weeks" is never enforced: `RecentEffort` has no date, `recentEffortWindowWeeks` is unused, only the 3 km floor is applied. A 2-year-old PR would drive the prediction.
    - "Best effort": `findBestEquivalentEffort` picks the effort closest in distance, not the fastest equivalent (by Riegel-normalised time).
    - Suggested target is "rounded to nearest 5 s/mi" in the spec; code has no rounding.
    - `checkPaceFeasibility` hardcodes `isReturningAfterGap: false` and `easyPaceSecPerKm: nil`, so the +1% returning bonus is unreachable via that entry point.
    - `estimateFromEasyPace` builds a "10 K" at pace T (T is about 1-hour pace, a 10K is faster), inconsistent with §3 `pace10K × 1.02`. No-data fallback returns `.unlikely` with a made-up `×1.2`, which will tell a user with no data their goal is "unlikely"; the spec says to use T-derived estimates with low confidence and prompt for a time trial.
    - Division by zero when `effort.distanceMeters == 0` or in `isSimilarDistance`. (all read, except that tests pass)

13. **PaceZones.**
    - `fromEquivalentEfforts(paces:)` crashes on an empty array (`paces.sorted()[paces.count / 2]`) and takes the median of *all* paces, not "median of last 3, adjusted per source" (§3). Also returns confidence `.high` unconditionally.
    - `classify` checks easy before tempo and half before marathon in an order that matters at shared edges (half max 1.06 vs easy; tempo max 1.03 = half min 1.03: a pace exactly at 1.03 T is "tempo"). Gaps between zones return `.unknown` (e.g., T×1.07 sits between half and marathon). Fine for display, but not safe for run-matching later; use nearest zone or document.
    - Easy "min/max" naming is inverted from pace semantics (min multiplier = fastest). Rename to `fast/slow` to avoid misuse by the future WorkoutKit mapper.

## MINOR / test quality

14. **TemplateEngineTests are mostly tautological or weak.** The 8 phase-pattern tests re-assert the literal array; `test_phase_forWeekIndex_returnsCorrectPhase` repeats it a third time; `test_phase_forWeekIndex_outOfRange_precondition` asserts nothing about out-of-range (it only loops valid indices). No test checks any volume, long-run distance, share, taper reduction, or §11 value. `startDate: Date()` makes every engine test non-deterministic (day of week and DST-dependent). The assertion messages are wrong in places ("indices 3 and 4"). The grid test only covers 3 x 3 inputs and prints one XCTFail per violation (197 noisy failures); aggregate per case.
15. `TemplateEngine.phase(forWeekIndex:)` uses `precondition` (traps in release). Return optional or clamp. Race week has no `.race` workout at all, and the distance is only implied; `selectQualitySession` ignores `distanceMeters`, so quality distance and spec duration disagree; base-phase `.tempo` type for fartlek mislabels the session.
16. **Randomized diff test is weak** (`PlanValidatorTests.swift:621-662`): the generator picks only from six hand-picked known-invalid ops on a single one-week plan, so it asserts the six cases 100 times. It never generates valid ops (no false-positive check) nor random plans/diffs that end in a violating state. Either rename it or build a real property test (random valid plan + random op; compare result with an independent check of the resulting plan).
17. `validate(operations:)` (`PlanValidator.swift:262-275`) has identical `if`/`else` branches with a stale "No?" comment; collapse it. `dayDistance` (`:847-876`) reimplements civil-date arithmetic with an unreachable fallback and an inverted-looking condition (`if l != 0 || r != 0`); use CalendarDay's public API (`dayOffset`/range count) or add a public `days(to:)` there. The same y/m/d sort closure is repeated 4 times; make `CalendarDay` `Comparable` if it is not (read).
18. `fuelFlagActive` treats `nil` inputs as 0 → "no flag". That is the safe direction for the user, but it conflicts with rule 7's spirit: an unknown intake should surface as "unknown", not "ok". Consider a tri-state (`active/inactive/unknown`) so the coach can say it cannot assess.
19. `PlanSnapshot.WeekSnapshot.longRun` takes the max-distance `.long`; race week has none, so G3/G3b/growth checks silently skip the race week. OK but undocumented.

## Not reviewed
- UI/copy: none in scope. API key/privacy: no logging, network or Keychain code in Planning/. No HealthKit calls in Planning/. No calorie targets generated (G7/G8 only reject).
- WorkoutLibrary: 38 tests pass; each factory validates and tests assert structure and durations against computed constants (e.g. `thresholdPace * 0.99`), which mirrors the product constants instead of the spec table, so a wrong multiplier in both places would pass. Low risk; consider asserting a hand-computed number once.

## Summary of what I'd do first
1. Fix the `0..<(count-1)` crash (BLOCKER 1) and add the empty/one-run week tests.
2. Resolve the three spec conflicts (item 11) before more engine work.
3. Rename/convert `baselineWeeklyKm` (BLOCKER 2).
4. Rebuild week layout around weekdays + week start dates (BLOCKER 3, MAJOR 7), then volumes from rules not tables.
