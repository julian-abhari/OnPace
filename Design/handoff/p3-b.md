# Handoff: p3-b (UI-B, Adjust)

## What exists
- Engine/gate/applier/undo/missed-run/weekly review under `OnPace/Features/Adjust/` (all unit tested, 144 unit tests green).
- Views: `PlanAdjustView` (E3), `MissedRunView` (E4), `WatchExportView`; wired in `ScreenRegistry+Adjust.swift`.
- Components: `SelectableDiffRow`, `ChipFlow` (FlowLayout, SignalChip, ToggleChip).
- API for others: `RuleBasedWeeklyReview` / `WeeklyReviewProviding` (group C); `AdjustmentApplier.record` (Today banner).
- Entry: `router.present(.planAdjust)`, `.missedRun(workoutID:)`, `.watchExport(workoutID:)`.
- DEBUG launch arg `-ui-sheet planAdjust|missedRun|missedTwice|watchExport` (sample scenario).

## Shared code touched (additive)
- `PlanSnapshot+SwiftData.swift`: week startDay from `PlanWeek.startDate`.
- `PlanAdjustment.swift`: `AdjustmentStatus.undone`.
- `LaunchOptions.swift`, `OnPaceApp.swift`: `-ui-sheet`. `PreviewData.swift`: real MissDetector in sample deps.
- `Strings.Common.selected/notSelected/step` added via extension in `AdjustStrings.swift`.

## Verified how
- Tests: engine, gate, applier (apply/decline/undo), missed run, weekly review, watch export VM.
- Visually (light): Plan Adjust "on track", Missed Run first miss, second-miss "no safe change", Watch sheet.
- NOT visually verified: proposal card with diff rows (sample plan is not guardrail-clean so no valid proposal appears), dark, AX XXXL, offline variants, UI smoke test not re-run.
- Needs device: WorkoutKit scheduling (simulator reports unavailable, never "sent").

## Open issues / spec tensions
- G2 only accepts recovery weeks at 70–80%, so TRAINING_TEMPLATES §10 ramp factors 60%/50% are invalid; engine offers 70%.
- Race-date plans get no step-back week (no compression implemented).
- Return ramp covers first week back only.
- `moveRun` is blocked for past dates (G12): Move = `addRun` + original `.moved`; MissDetector counts `.moved` as a miss.
- Undo log is file-based (outside SwiftData); lost if the file is.
- Pace signal not computed. "See another option" cycles rule variants, not the coach.
