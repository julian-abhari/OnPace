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
