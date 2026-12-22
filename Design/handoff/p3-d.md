# Handoff: p3-d (UI-D, Progress tab + Run Detail, BUILD_PLAN M8)

Branch `p3-d`. Registry file: `ScreenRegistry+Progress.swift` (`progressRoot`, `runDetail(id:)`). Code in `OnPace/Features/Progress/`.

## What exists
- **Training (G1):** week selector + this-week distance, 4-week adherence ring, streak (never shaming; fresh-start copy at 0), weekly volume (planned vs actual, 12 weeks, scrub = week select), pace trend (equivalent efforts = tempo-effort runs >= 3 km, rolling median of last 3, goal pace line), long-run (longest run per week vs planned long), latest weekly review card (-> `.weeklyReview`), recent runs -> Run Detail.
- **Body (G2):** weight 7-day average vs plan trajectory (4/12-week range, clipped trajectory), now/goal/delta/status, goal progress + projected date, burned vs intake 14 days (stacked resting+active, intake tick only where logged, hollow dot = no intake data, today dimmed + "so far"), intake-source menu when >1 source, rule-based recommendation card (+ Plan Adjust shortcut via `router.present(.planAdjust)`, "with coach" only when connected), fuel-flag state (card moves to the top when flagged).
- **Run Detail (G3):** distance/time/pace/HR/kcal, plan vs actual (DiffRow), match status, adjacent-day prompt (RunMatcher via `deps.runMatcher`, never auto-match), manual match sheet (+/- 3 days) and unmatch (`RunMatchEditor`, updates both sides, resolves open MissEvent), source (friendly name + indoor/outdoor), cached coach comment if present.
- Accessibility: audio-graph descriptor per chart (`ChartAudioDescriptor`, nil points = "no data"), "Show data table" fallback, chart text capped at xxxLarge (table keeps full size), legends stack at AX sizes. Scrub haptic ticks: opt-in toggle in the Progress "..." menu, default off (`AppStorage progress.chartScrubHaptics`).
- New shared components (additive): `ChartCard`/`ChartDataTable`, `AdherenceRing`, `ChartAudioDescriptor`, `ChartScrubHaptics`.

## Decisions to review
- "No data is never zero": a week with no runs has no actual bar (even inside a plan). Missing intake is nil end to end (inputs -> chart -> table "No data").
- Pace-trend "equivalent effort" = `.tempo` effort class (or untagged and in `PaceZones` tempo zone), >= 3 km (`TrainingConstants.Feasibility.minEquivalentEffortDistanceMeters`). Races/`.hard` are not used (source adjustment unknown).
- Streak = consecutive weeks with >= 1 run; current week never breaks it; weeks where every planned run is paused/skipped bridge. SCREENS says "streak of weeks completed": say if you want a stricter rule.
- Fuel flag reuses `PlanValidationContext.fuelFlagActive` over the 7 complete days before today. Loss-rate cap = min(goal.maxWeeklyLossPercent, hard cap 1 %). "On track" band = 1 % of body weight around the trajectory (presentation heuristic, not in the spec).
- Unmatch sets the workout back to `.planned`; the next sync's MissDetector re-marks it missed if its window closed.
- Strings live in `Features/Progress/ProgressStrings.swift` (extension of `Strings`) to avoid conflicts with Strings.swift.

## Shared-file changes (minimal)
- `PreviewData.populate`: one call to `populateProgressHistory` (new file `PreviewData+Progress.swift`: 8 earlier weeks of runs, tempo efforts, weight goal + weigh-ins, 28 days of energy with intake gaps, a weekly review).
- `ShellTests.testActivePlanShape`: goal count now counts primary goals, runs count compares matched runs (sample history adds a secondary goal and unmatched earlier runs).
- DEBUG-only launch args handled inside my views: `-ui-progress-segment body`, `-ui-progress-scroll s0..s5`, `-ui-open-run`.

## Verified
- Tests: `ProgressAggregationTests` (week buckets incl. late-Sunday vs UTC, fall-back and spring-forward weeks, nil weeks, adherence, pace trend median, streak, weight avg/trajectory/rate/progress/projection, fuel flag boundaries, recommendations), `ProgressViewModelTests` (match editor both sides, run detail states, nil intake, no calorie/eat-less words in copy). Full suite 837+ tests green on UDID 6E7D99A9 (includes UI smoke).
- Visually (simulator, `Design/screenshots/p3-d/`): training and body in light, dark, AX3 plus empty states; run detail light/AX.

## Not verified / open
- VoiceOver and the audio graph on a device; haptics; Reduce Motion (coded only); Xcode canvas previews not opened.
- Coach comment is shown only if cached; no on-demand generation yet. Splits are not stored on `CompletedRun`, so no splits section.
- Run Detail AX5 and body-dark screenshots exist; the last x-axis label can truncate ("1...") at AX sizes.
- Weight goal start day uses `goal.createdAt`; start weight falls back to the first weigh-in. Check against what Profile and Goals writes.
