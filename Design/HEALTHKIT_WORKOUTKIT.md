# Next Mile — HealthKit and WorkoutKit Integration

Read-only HealthKit; WorkoutKit for sending workouts to the Apple Watch. **Real-device testing is required** for both — neither works meaningfully in the simulator.

> **Verification note:** API names below are from Apple's documentation and WWDC sessions as of Dec 2026. Confirm exact signatures against the current SDK headers when implementing, and use the spikes in `BUILD_PLAN.md` before building UI on top.

---

## 1. Permissions

### HealthKit (read only)
Call `requestAuthorization(toShare: [], read: types)` once during onboarding step B4 (or when first needed).

- Info.plist `NSHealthShareUsageDescription`: e.g., "Next Mile reads your workouts, energy, weight, and heart rate to build and adapt your training plan."
- v1 writes nothing, so omit `NSHealthUpdateUsageDescription` (add it only if write is ever introduced).
- **HealthKit hides whether read access was denied.** Empty results are indistinguishable from "no data." Design for this:
  - Never claim "permission denied." Say "No data yet — check Health → Sharing → Apps → Next Mile."
  - If zero running workouts have ever been returned after authorization, treat run history as **unknown** and ask the user to confirm manually before marking any planned run `missed` (see §5.3).
  - Provide a "Re-check permissions" help screen that explains how to change access in Settings.

### WorkoutKit
Call `WorkoutScheduler.shared.requestAuthorization()` before scheduling. The result states whether scheduling is allowed. The preview-sheet fallback does not need scheduling authorization.

### Capabilities
HealthKit capability on the target. Background delivery entitlement only if background delivery is enabled (§3.3).

---

## 2. Data types read

| Purpose | Type |
|---|---|
| Runs | `HKObjectType.workoutType()` filtered to `.running` |
| Burned (active) | `HKQuantityType(.activeEnergyBurned)` |
| Burned (resting) | `HKQuantityType(.basalEnergyBurned)` |
| Weight | `HKQuantityType(.bodyMass)` |
| Heart rate | `HKQuantityType(.heartRate)`, `.restingHeartRate` |
| Fitness | `HKQuantityType(.vo2Max)` |
| Intake (optional) | `HKQuantityType(.dietaryEnergyConsumed)` |
| Macros (optional) | `.dietaryProtein`, `.dietaryCarbohydrates`, `.dietaryFatTotal` |

Per-run values should come from the workout's statistics (e.g., `workout.statistics(for: HKQuantityType(.distanceWalkingRunning))` for distance, and active energy and average heart rate via statistics for the workout's time/predicate) rather than deprecated total-distance/total-energy properties. Indoor runs are flagged by `HKMetadataKeyIndoorWorkout`.

---

## 3. Sync strategy

### 3.1 Initial backfill (after authorization)
- Workouts: last 12 months of running workouts → `CompletedRun`.
- Body mass: last 12 months.
- Energy: last 90 days aggregated per day (§4).
- Heart rate/VO2: only what's needed for per-run averages and trend; do not mirror raw HR samples.

### 3.2 Incremental sync
- One `HKAnchoredObjectQuery` per type, with the `HKQueryAnchor` persisted in `SyncState`.
- Triggers: app foreground, after Health authorization, pull-to-refresh, and observer updates.
- Handle deletions (`deletedObjects`) — remove mirrored rows by `hkUUID`.
- Idempotent: unique `hkWorkoutUUID`/`hkUUID` constraints.

### 3.3 Background delivery (optional, v1.1-ready)
`HKObserverQuery` + `enableBackgroundDelivery(for: workoutType, frequency: .immediate)` requires the `com.apple.developer.healthkit.background-delivery` entitlement. Purpose: refresh Today state before she opens the app. Not required for v1 — foreground sync on launch is enough.

---

## 4. Energy aggregation (`EnergyAggregator`)

- Use `HKStatisticsCollectionQuery` with `.cumulativeSum`, daily interval anchored to **local midnight**.
- **Burned** = active + basal. Basal accrues through the day: for "today," label values **"so far."**
- **Intake:** query dietary energy with `.separateBySource` and aggregate per source.
  - If multiple sources contribute on a day, use the user's preferred source (`preferredIntakeSourceBundleID`); if unset and > 1 source, ask once ("Which app should count your food?") and show a warning chip until chosen.
  - `intakeKcal = nil` when no entries exist for the day (never 0). Store `intakeEntryCount`.
  - Treat a day as "logged" only if `intakeEntryCount ≥ 1`; flag suspiciously low totals (< 800 kcal) as "possibly incomplete" in the UI and exclude them from deficit math unless it's a deliberate pattern (≥ 3 days) — in which case the fuel flag logic in `LLM_CONTRACT.md` §7 applies.
- Weight: latest sample, plus 7-day average computed over samples in the window (`avg7dKg`); require ≥ 2 samples in 7 days or label "limited data."
- Delay/lag: food apps may batch-sync; "today's intake" is shown with a "may be incomplete" note until end of day.

---

## 5. Run matching and miss detection

### 5.1 Eligible workouts
`HKWorkout` with `workoutActivityType == .running`, distance ≥ 800 m (ignore trivial). Indoor/treadmill runs count.

### 5.2 Matching (`RunMatcher`)
For each `PlannedWorkout` (non-rest, status `.planned`/`.missed`/`.moved`) on local calendar day D:
1. **Window:** D 00:00 → D+1 03:00 local (so late-night runs count for the day).
2. **Candidates:** eligible runs starting in the window and not yet matched.
3. **Pick:** if several, choose the candidate whose distance is closest to the target distance; others stay unmatched ("extra run").
4. **Completion:** matched → `status = .completed`; completion ratio = actual/planned distance (or duration for time-based). Ratio < 0.5 is shown as "partial."
5. **Adjacent days:** if a run occurs on a day with no planned run and an unmatched planned run exists within ±1 day with distance within ±30%, show a one-tap prompt "Did this count for Tuesday's run?" — never auto-match across days.
6. **Manual override:** Run Detail → "Match to plan day." Re-matching updates both sides.

### 5.3 Miss detection (`MissDetector`)
Run on app open and after each sync:
- A planned non-rest workout with status `.planned` whose window has closed (now > D+1 03:00) and has no match → `.missed`, creating a `MissEvent`.
- Skip detection when Health history is **unknown** (see §1): show "Did you run Tuesday?" with **Yes (match later) / No**.
- Statuses `.skipped`, `.paused`, `.moved` are never marked missed.
- **Consecutive misses:** order scheduled non-rest runs chronologically; count the trailing `.missed` run with reasons `busy/tired/other/unspecified`. `sick/injured` reasons and plan pauses do not count. A completed (even partial) run resets the count.
- Count ≥ 2 → trigger the "missed twice" proposal (`AdjustmentTrigger.missedTwice`).
- Moves: a moved workout is evaluated in its new window; moving counts as handling the first miss.

---

## 6. WorkoutKit mapping (`WorkoutKitMapper`)

Domain model `WorkoutSpec` (see `DATA_MODEL.md` §3) → WorkoutKit:

| Spec | WorkoutKit |
|---|---|
| `WorkoutSpec` | `CustomWorkout(activity: .running, location: .outdoor/.indoor, displayName:, warmup:, blocks:, cooldown:)` |
| `StepSpec` | `WorkoutStep(goal:alert:)` (+ custom step name where available) |
| `GoalSpec.open/time/distance` | `.open`, `.time(seconds, .seconds)`, `.distance(meters, .meters)` |
| `BlockSpec` | `IntervalBlock(steps:iterations:)` |
| `IntervalStepSpec` | `IntervalStep(.work/.recovery, step:)` |
| `TargetSpec.heartRateZone(n)` | `HeartRateZoneAlert(zone: n)` |
| `TargetSpec.heartRateRange` | heart-rate range alert (`WorkoutAlert.heartRate(range, unit:)`) |
| `TargetSpec.paceRange` | **speed range alert** (`SpeedRangeAlert`), with pace converted to speed |
| `TargetSpec.rpe` | no alert (guidance text in-app only) |

### Pace → speed conversion
`speed (m/s) = 1000 / paceSecPerKm`. A pace range [fast, slow] becomes a speed range `[1000/slow … 1000/fast]`. Use `metric: .current` for short intervals and `.average` for long tempo segments (configurable per step). If the current SDK exposes a dedicated pace-range alert type (a developer forum references `PaceRangeAlert`), prefer it; otherwise use speed.

### Rules
- **Pre-validate** the spec in `WorkoutSpec.validate()` before constructing WorkoutKit objects: distances/times > 0, iterations ≥ 1, ranges ordered. Developer reports describe a fatal error on invalid workouts, so never pass unvalidated values.
- Use `CustomWorkout.supportsActivity(.running)` and `supportsAlert(_:activity:location:)`; if an alert isn't supported, **drop that alert and keep the step goal** (and tell the UI so the detail screen shows the target in-app).
- **Easy and long runs default to no alert** (`goal: .open` or a distance/time goal) so she is not chasing pace on easy days. Use HR zone 2 or an optional alert only if she enables "Easy-day pace guard" in Settings (implemented as a zone 2 alert on by-feel steps of easy and long runs).
- Custom step names: available on newer OS versions (watchOS 11 / iOS 18 era); gate with `#available` and skip names on iOS 17.
- Indoor runs: pace alerts require newer watchOS (watchOS 11 added indoor pace alerts); fall back to no alert.
- Keep workouts reasonable: ≤ 40 steps total after expansion.

---

## 7. Send to Watch (`WatchExportService`)

### 7.1 Primary path — schedule
```text
sendToWatch(workout):
  ensure WorkoutScheduler authorization
  build CustomWorkout -> WorkoutPlan(.custom(workout))
  schedule(plan, at: DateComponents(year, month, day [, hour]))
  record plannedWorkout.watchScheduledAt / watchWorkoutID
  toast: "Ready on your Apple Watch. Open Workout and tap <name>."
```
- Scheduled workouts appear in a dedicated area of the Workout app on the watch, with the app's icon and name. Syncing is local between the paired devices.
- Per WWDC23 notes, the watch shows scheduled workouts for roughly the next 7 days and the previous 7 days. An unofficial forum report suggests a cap of 50 upcoming scheduled workouts, with past ones not counting. Treat both as soft limits and design a **rolling window**: schedule at most the next 7 days.
- **Desired set (one source of truth):** upcoming planned runs inside the 7-day window when the toggle is on, plus every run marked sent (`watchScheduledAt`). Moved, skipped, completed and paused runs are never desired. A moved run's copy inherits the sent marker.
- **Reconcile** on app open and after any plan change: query `WorkoutScheduler.shared.scheduledWorkouts`; remove entries for workouts that were changed, moved, or skipped; (re)schedule changed ones. `removeAllWorkouts()` + re-schedule is an acceptable reset if sync looks stale.
- Completion state on scheduled items is only a hint; **HealthKit is the source of truth** for whether a run happened.
- Settings toggle: **"Keep the next 7 days on my Watch"** (default **off** in v1; Send to Watch is manual).

### 7.2 Fallback path — preview sheet
Present the system **workout preview** (`.workoutPreview(plan, isPresented:)`) so she can add the workout to the Workout app via Apple's UI. Use it when:
- scheduling authorization is denied or not granted;
- scheduling throws or the workout does not appear within ~15 s (see §8);
- the user chooses "Use preview" from the retry prompt.

### 7.3 Starting the run (user flow)
1. Phone: **Send to Watch** → toast.
2. Watch: open **Workout** → the scheduled item for today → tap to start.
3. She runs; the Watch records the workout and saves it to Health.
4. Phone: next sync matches the run to the plan day automatically.

Copy must tell her step 2 plainly the first time (one-time coach tip: "Open Workout on your watch; today's run is at the top").

---

## 8. Known issues and mitigations

| Issue | Mitigation |
|---|---|
| Scheduled-workout sync has been unreliable in some iOS releases (developer forum reports around iOS 18.2 and iOS 26 betas; delayed appearance on the watch) | Always offer the preview fallback; "Not on your watch?" button → retry (`removeAllWorkouts` + schedule) or preview |
| Pace targets may not display on the watch in some third-party sync setups (forum report) | Device spike (see `BUILD_PLAN.md`) before relying on pace alerts; HR zone / RPE text as fallback; show target in-app regardless |
| Invalid workout → fatal error | `WorkoutSpec.validate()` before any WorkoutKit call |
| Read-permission opacity | §1 design rules |
| Basal energy partial-day | label "so far" |
| Multiple intake sources | preferred-source picker |
| Simulator limitations | all QA on real devices |

---

## 9. Device QA checklist (iPhone + paired Apple Watch)

1. Authorize Health with all types; run a 10-min watch workout; confirm it syncs and appears as a `CompletedRun`.
2. Deny a type; confirm the app shows "No data yet" language and no crash; re-enable in Settings.
3. Create a simple distance-goal run; Send to Watch; confirm it appears in Workout on the watch within seconds.
4. Create an interval workout (warmup, 3×8 min tempo / 2 min jog, cooldown); confirm structure and step names on the watch.
5. Add a pace-range alert on the tempo steps; confirm the target shows on the watch during the run.
6. Add an HR-zone alert; confirm.
7. Move a workout and reschedule; confirm the old watch entry disappears.
8. Skip scheduling authorization; confirm preview fallback works.
9. Complete a run from the watch; confirm automatic match, then check partial-run labeling (stop early).
10. Run on a day with no plan; confirm "extra run" handling and the adjacent-day prompt.
11. Miss a scheduled run; confirm miss detection after the 03:00 cutoff, supportive prompt, and consecutive logic with a second miss.
12. Add dietary energy from a food source (or manually in Health); confirm intake appears; add a second source; confirm the picker.
13. Log weights over a week; confirm 7-day average and trajectory.
14. Toggle airplane mode: Today still loads; watch export still works (local).
15. Test on the minimum supported OS (iOS 17 / watchOS 10) and the latest OS.
