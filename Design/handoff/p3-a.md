# Handoff: p3-a (UI-A: onboarding, Plan Builder, Today, Workout Detail, Plan overview, Send to Watch UI)

Branch `p3-a`. Registry file: `OnPace/App/Registry/ScreenRegistry+TodayPlan.swift` (all five functions now real).

## What exists
| Area | Files (`OnPace/Features/...`) |
|---|---|
| Plan persistence | `Plan/PlanModelBuilder.swift` (`PlanModelBuilder`, `PlanStore.activate`: archives old plan, drops old goals, upserts profile, saves goals + plan + weeks + workouts with spec JSON, effort, rationale, duration), `Plan/PlanCopy.swift`, `Plan/PlanSummaries.swift` |
| Onboarding B2-B5 and Plan Builder E2 | `Onboarding/PlanSetupModel.swift` (one `@Observable` model for both), `SetupFlowView.swift` (container, hosts `OnboardingScreen` / `PlanBuilderScreen`), `GoalsStepView`, `FitnessStepView` (incl. `FeasibilityCard`), `PermissionsStepView`, `PlanPreviewStepView`, `FitnessHistory.swift` (Health read, unknown-history flow), `SetupSupport.swift` (time parsing, error to plain-language fix) |
| Today C and C1 | `Today/TodayState.swift` (pure state), `TodayViewModel.swift` (`WorkoutActions`: send, skip, mark done), `TodayScreen.swift` |
| Send to Watch | `Watch/WatchSendModel.swift` (state machine), `WatchSendBanner.swift` (sent / error + Try again / preview fallback), `WatchWindow.swift` (7-day rolling window) |
| Workout Detail D | `WorkoutDetail/WorkoutDetailState.swift` (spec to timeline, paces in user units), `WorkoutDetailScreen.swift` |
| Plan overview E1 | `Plan/PlanOverviewState.swift`, `PlanOverviewScreen.swift` (Week / Full plan, phase pills, volume bars, tap to detail) |
| Components (DesignSystem) | `PlanComponents.swift` (`StepProgressBar`, `SelectableCard`, `WeekVolumeRow`, `ValueStepper`, `WeekdayChips`, `StatRow`), `WeekStrip.swift`; all with light/dark/AX5 previews |
| Copy | `DesignSystem/Strings+Plan.swift` (`Strings.Setup/Today/WatchSend/WorkoutDetail/PlanOverview/Plan`) in its own file to avoid merge conflicts; same single-source rule |

## For group C (Settings): 7-day Watch window
`WatchWindowSettings` (`@Observable`, UserDefaults key `watch.keepNext7Days`, default off) is the toggle model (`Strings.Settings.keepNext7DaysOnWatch`). `WatchWindowSync(exporter:clock:).sync(plan:settings:context:)` reconciles the window (today..today+6, planned/moved, non-rest, valid specs) and keeps `watchScheduledAt` in step; returns nil (touches nothing) when off. Nobody calls it yet: Settings should call it when the toggle turns on, and the app on open / after plan changes.

## Done when (BUILD_PLAN M4)
Fresh install, onboarding, active plan, Today shows the workout, no network: covered by `PlanPersistenceTests.testGateOpensWithPlanAndTodayFindsAWorkoutWithinFirstWeek` (plan saved through real SwiftData, gate predicate true) plus the screenshots. TemplateEngine output is what is saved (same plan the user previewed), re-validated by `PlanValidator` after a round trip through the models.

## Verified
- Unit tests (spec-derived expectations): `PlanSetupTests.swift` (goal rules per SCREENS B2, duration parsing, Health history summary, generation, error fixes, feasibility wiring, persistence/replace/round trip), `PlanScreensTests.swift` (Today states, Send to Watch state machine incl. preview rules, actions, detail rendering, overview, watch window).
- Visual (simulator): screenshots in `Design/screenshots/p3-a/` (light, dark, AX5 for Today, detail, builder steps; plan overview light). Launch args added (DEBUG only): `-ui-generated-plan`, `-ui-open-workout today|quality`, `-ui-sheet planBuilder|planAdjust`, `-ui-builder-step goals|fitness|permissions|preview`.

## Needs a device / not verified
- Real WorkoutKit scheduling and the preview fallback (simulator always hits the "unavailable" path); VoiceOver pass; haptics; Reduce Motion exercised only in code; HealthKit prompt and real history prefill; time zone changes while travelling.

## Deviations and decisions (please review)
- **Shared-code edits (small):** `PlanSnapshot+SwiftData.swift`: `WeekSnapshot.startDay` now uses `PlanWeek.startDate` (it used the first workout of an unordered relationship, which gave a wrong week start). `LaunchOptions.swift` and `OnPaceApp.swift`: additive launch args and one `LaunchScenarios.apply` call.
- **Single plan:** "Replace current plan vs Add as new" (SCREENS E2): only Replace exists (archives the old plan, confirmation via `confirmDestructive(.replacePlan)`); there is one active plan in the data model.
- **Permissions step:** WatchExporting has no authorization call, so the Watch card explains that the system asks on first send. Coach card only shows status and "works without a coach"; coach configuration stays in group C.
- **Feasibility** uses only a user-entered recent race or time trial (else the easy-pace estimate, low confidence, "add a time trial" hint). Easy Health runs are not treated as efforts.
- **Health prefill** happens from an inline "Connect Apple Health" row in step B3 (and again in B4); empty result shows the "unknown" copy, never "denied".
- **Coach note** on Today is not shown (coach calls are stubbed per M4); the card's "Why" is the template text. Fuel snapshot not built (group D territory).
- **Skip, Mark as done, Move or swap** live in a More menu on Today and Detail. Move or swap opens the Plan Adjust sheet (group B). Edit (distance/type), drag-to-move in the week view, and "Plan details" are not built.
- Today has no skeleton: data is local SwiftData and renders synchronously; the send action shows "Sending…" and a banner.

## Remaining visual issues
- Today with all banners (missed + suggestion + Health) pushes the week strip below the fold on small phones.
- At AX5 the Back/Next bar uses a lot of height in the builder; consider stacking.
- Plan overview dark and AX5 screenshots not captured (previews exist).
- Fitness step lower sections (schedule, recent race) were only checked in the live preview, not in a saved screenshot.
