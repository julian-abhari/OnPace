# Handoff: p3-shell (UI-0: design system + app shell)

Branch `p3-shell`. Everything below is built; screen builders extend it without touching shared files.

## How to plug a screen in (read this first)
Each screen is one function in one of three **owned** files under `OnPace/App/Registry/`. Replace the placeholder body, keep the signature. Nobody edits `ScreenRegistry.swift`, `AppRouter.swift` or `AppShell.swift` to add a screen.

| Group | File | Functions |
|---|---|---|
| A: Today / Plan / Onboarding | `ScreenRegistry+TodayPlan.swift` | `todayRoot`, `planRoot`, `workoutDetail(id:)`, `planBuilder()`, `onboarding(onFinish:)` |
| B: Adjust / Missed / Watch | `ScreenRegistry+Adjust.swift` | `planAdjust()`, `missedRun(workoutID:)`, `watchExport(workoutID:)` |
| C: Coach / Progress / Settings | `ScreenRegistry+CoachProgressSettings.swift` | `coachRoot`, `progressRoot`, `settingsRoot`, `runDetail(id:)`, `weeklyReview()`, `coachConnection()`, `healthAndWatch()`, `profileAndGoals()`, `generatedWorkoutPreview(_:)` |

(The A/B/C split follows ORCHESTRATION Phase 3; rebalance by moving a function between files, nothing else changes.)
Put your screen's own files in their own folder (e.g. `OnPace/Features/Today/`). Shell defaults (`TodayShellRoot` etc. in `App/Shell/TabRoots.swift`) are throwaway stand-ins; replace, don't extend.

## Navigation API (`AppRouter`, `@Observable`, injected via `.environment`)
- `push(_ route, in: tab?)`, `open(_ route)` (switch to home tab, reset stack), `pop`, `popToRoot`.
- `present(_ sheet)` / `dismissSheet()`. Sheets are wrapped in a `NavigationStack` by the shell.
- `showToast(.success("Saved"))` (2 s, non-blocking, success haptic + VoiceOver announcement).
- `confirmDestructive(.replacePlan { ... })` (also `.deleteAllData`, `.resetWatchWorkouts`). Deviation from the brief: ConfirmDestructive is a `confirmationDialog` driven by `router.confirm`, not a `SheetRoute`.
- Onboarding: `syncOnboarding(hasActivePlan:)` runs from the shell whenever plans change (active or paused plan = past the gate). `startOnboarding()` from empty-state CTAs; `deferOnboarding()` = "Look around first". `OnboardingHost` shows the welcome (B1) and pushes `ScreenRegistry.onboarding(onFinish:)`. Creating an active `TrainingPlan` closes the cover automatically.
- Routes: `workoutDetail(id)`, `runDetail(id)`, `weeklyReview`, `coachConnection`, `healthAndWatch`, `profileAndGoals`, `generatedWorkoutPreview(GeneratedWorkoutDraft)`. Sheets: `planAdjust`, `missedRun(workoutID)`, `watchExport(workoutID)`, `permissionExplainer(PermissionKind)`, `planBuilder`.
- Screens read `@Environment(AppRouter.self)` and `@Environment(DependencyContainer.self)`; both must be injected (the app does; previews use `.previewEnvironment()`).

## Previews and sample data
- `PreviewData.container(.activePlan | .noPlan)`: in-memory, real models, 14-week half plan starting Mon 2026-12-07; fixed "today" = Mon 2026-12-21 (week 3); completed runs, one missed run (Fri Dec 11 + MissEvent), one proposed `PlanAdjustment`, one coach thread. `PreviewData.coachStatuses` lists every coach state.
- `.previewEnvironment(_ scenario, coach:)` injects container + router + mock services with a clock fixed on the sample today.
- Run the real app on sample data: launch args (DEBUG only) `-ui-scenario sample|empty`, `-ui-coach connected|offline|unknown`, `-ui-skip-onboarding`, `-ui-tab today|plan|coach|progress|settings`.

## Design system (`OnPace/DesignSystem`)
- Tokens (`Theme.swift`): `ThemeColors` (accent, onAccent, canvas, surface, surfaceRaised, surfaceMuted, textPrimary/Secondary/Tertiary, success/warn/info/danger, `phase(_:)`; all named colours with light+dark in Assets), `Spacing` (xxs..xxl, screenMargin 20, minTap 44), `Radius`, `ShadowStyle`, `AppFont` (+ `.numeral(_:)`, `.heroNumeral()`), `Motion` (+ `.motion(_:value:)`, `withMotion`), `.card()`, `.screenBackground()`. `Haptics.success()` only.
- Formatting (`Formatting.swift`): `distance`, `distanceParts`, `duration`, `pace`, `weekdayDate(date, timeZoneIdentifier:)`.
- Components (`Components/`, each with light/dark/AX5 previews):
  `WorkoutCard(model:onDetails:primaryTitle:onPrimary:)` + `WorkoutCardModel(workout:units:timeZoneIdentifier:)`, `MetricTile(title:value:unit:symbol:caption:)`, `PhasePill(phase:)`, `RunTypeIcon(type:)` (+ `RunType.symbolName/displayName`), `DiffRow(label:before:after:)`, `ProposalCard(model:onReview:)` + `ProposalCardModel`, `EmptyState(symbol:title:message:actionTitle:action:footnote:)`, `CoachStatusChip(status:onSetUp:)`, `.buttonStyle(.primary/.secondary)`, `SectionHeader`, `.toast($msg)`, `.shimmer()`, `SkeletonBar`, `SkeletonCard`, `.confirmDestructive($request)`, `PermissionExplainer(kind:onDismiss:)`.
- All copy lives in `Strings.swift` (new: Common, Tab, Phase, CoachStatus, Shell, Components, Confirm, Permission).

## Verified vs not
- Verified: builds; unit tests in `OnPaceTests/ShellTests.swift` (route mapping, gate, chip mapping, formatting, PreviewData shape, launch args); screenshots in `Design/screenshots/p3-shell/` reviewed by eye on the simulator.
- Not verified: VoiceOver on a device, haptics (device only), Reduce Motion behaviour (coded, not exercised), Xcode canvas previews (not opened).

## Notes / decisions
- `OnPaceApp` now injects the model container (it did not before) and calls `configureLiveServices()` with its default plan time zone; the real plan time zone should be wired by the Today/Plan builder. Sample/UI-test launches use mocks and never touch the real store.
- Coach `.unknown` (configured, untested) shows a neutral "Not checked yet" chip, a fourth state beyond SCREENS A.3.
- Chip taps: Not set up opens Coach Connection (via `router.open`), Offline shows the Tailscale hint popover.
- Removed the old `Theme.swift` helpers (`AppFont.Title` structs, `AppearanceObserver`); nothing used them.

## Remaining visual issues
Reviewed on iPhone simulator (light, dark, AX5; files in `Design/screenshots/p3-shell/`, names `<tab>-<empty|sample>-<light|dark|ax5>.png`).
- Fixed after review: coach chip was clipped in the nav bar (now in content), plan-row phase pill wrapped ("Ba/se"), workout card header was cramped at AX5.
- Open: Settings rows align the icon with the first text line, not the centre, when a chip sits under the title. Tab roots are mostly empty space below content (shell stand-ins). The floating iOS 26 tab bar overlaps scrolled content (system behaviour). Shimmer, toast, PermissionExplainer and ProposalCard are only verified in previews code, not screenshotted in the running app. Phase colours on tinted pills were judged by eye, not measured for contrast.
- Test counts: full unit suite 572 tests, 0 failures (includes 14 new in `ShellTests.swift`); UI smoke test passes.
