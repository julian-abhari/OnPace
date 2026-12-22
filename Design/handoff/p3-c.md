# Handoff: p3-c (Coach tab F1-F3 + Settings H)

Branch `p3-c`. Registry file: `ScreenRegistry+CoachProgressSettings.swift`.

## What exists
- **F1 Coach chat** (`Features/Coach/CoachChat*`): streaming, new session per app open, rolling summary flag, token meter, 6 chips with rule-based fallbacks when the coach is off, offline/not-set-up banners with "Check again", Stop keeps partial text, Retry, Copy, markdown-lite, thinking tags and raw JSON never shown. Messages persist in `CoachThread`/`CoachMessage`.
- **F2 Generated workout preview** (`GeneratedWorkout*`, `WorkoutStructureView`): spec is mapped from the DTO and `validate()`d before it is shown (invalid coach output becomes a template workout). Send to Watch, Save to plan (day picker, runs through `PlanValidator` add/remove ops, replaces the planned run on that day, bumps plan version), Regenerate (needs coach), Discard.
- **F3 Weekly review** (`WeeklyReview*`): stats always computed locally. Coach writes the words when reachable; otherwise a rule-based review. Stored in `WeeklyReview`, one per plan week.
- **Settings H**: Coach Connection (URL/model/key in Keychain/JSON+thinking options/connection test/ATS+Tailscale help, config persisted WITHOUT the key), Health & Watch (unknown-safe permission status, 7-day rolling window toggle, easy-pace guard, reset watch workouts), Profile & goals (same models as onboarding, units), Data (export JSON, delete all), About + medical disclaimer.

## Tests (spec-derived values)
CoachConnectionViewModel 27, SettingsViewModel 25, CoachChatViewModel 20, ChatText 3, WorkoutSpecMapper 4, CoachSnapshotBuilder 4, GeneratedWorkoutViewModel 10, WorkoutSpecFormatter 4, WeeklyReviewViewModel 6. Full-suite result: see bottom.

## Shared-file changes (additive)
- `DependencyContainer`: `apiKeyStorage`, `llmConfigStore`, `watchSettingsStore`, `llmConfig`, `usesLiveCoachClient`, cached `coachService`, `applyCoachConfig`, `coachStatusDidChange()`. `llmClient` is only observed by reassignment, so `coachStatusDidChange()` reassigns it.
- `AppRouter.GeneratedWorkoutDraft`: `source`, `rationale`, `effortHint`.
- `LaunchOptions`/`OnPaceApp`: `-ui-route coachConnection|healthAndWatch|profileAndGoals|weeklyReview|generatedWorkout`, `-ui-chat "<text|chip>"` (DEBUG).
- `PreviewData.dependencies(coach:)` uses `DemoCoachClient` (scripted) instead of `MockLLMClient`.
- `WatchSettings`/`WatchWindow.desired(plan:today:)` (planned, non-rest, valid-spec workouts today..today+6) may be reused by other groups.

## Gaps and honest caveats
- **Group B's rule-based weekly review did not exist on this branch.** I wrote a minimal one (`WeeklyReviewBuilder.ruleBased`). Swap it for group B's when merged.
- `coachService` is built with `validator: nil`, so coach plan-adjustment proposals are not used by this UI. "Review plan changes" just opens `.planAdjust`.
- Nothing was verified against a real LLM server. Streaming, errors and the connection test are covered by mocks plus the demo client only.
- VoiceOver order, Dynamic Type behavior on device, haptics, and the real WorkoutKit send need a physical device.
- Estimated distance/time in F2 uses the profile easy pace and is labeled as an estimate.
- Gotcha: after changing `DependencyContainer` layout, do `xcodebuild clean build`. A stale incremental build crashed on launch (EXC_BAD_ACCESS in `ObservationRegistrar.access`).
- Known visual nits: Health access value wraps awkwardly; chat chip row clips at the right edge (it scrolls).

## Verification status (final)
- **Unit suite (OnPaceTests), run after merging main:** 1010 tests, 0 unexpected failures (the "3 failures" XCTest prints are expected-failure cases, "0 unexpected").
- **UI smoke test (OnPaceUITests): NOT run on this branch.** The machine was at load ~950 from other sessions, so a UI run was not reliable. Run it before merging.
- **Screenshots** (`Design/screenshots/p3-c/`, 14 files): chat (not set up, offline, connected light/dark), F2 preview (light/dark), F3 review (light, offline+dark, rule-based), settings (light/dark), profile, health & watch, coach connection (light/dark). All viewed.
- **AX XXXL: workout preview re-verified after the fix (`preview-ax.png`: tiles stack, "Distance" intact). Chat chip-row cap and weekly review at AX are still NOT re-verified.** First AX pass showed (1) F2 metric tiles breaking "Distance" into "Dis/tan/ce" and (2) the F1 chip row filling the screen. Fixed in code (tiles stack vertically at accessibility sizes; chip row capped at accessibility1) and the build succeeds, but I could not capture a clean AX screenshot afterwards (simulator hung under load). Please eyeball F1/F2/F3 at AX XXXL.
- Not captured: F2/F3 in the invalid-spec and no-plan states (covered by unit tests only), Coach Connection test success/failure banners.
- Launch-arg gotcha for screenshot scripts: in zsh, pass args as an array or `${=VAR}`; a quoted string becomes one argument and the app opens onboarding.
