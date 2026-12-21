# Next Mile — Build Plan

Order of work, with risk spikes first. Sizes are relative (S/M/L), not calendar estimates. Each milestone ends with a demo and acceptance checks.

---

## 0. Spikes (do these first — 1–2 days each, throwaway code)

| Spike | Question | Pass condition |
|---|---|---|
| **S1 WorkoutKit** | Does a `CustomWorkout` scheduled from a test iOS app appear in the Workout app on a real paired Apple Watch? Do pace-range (speed) alerts and custom step names show up and alert? | Interval workout visible and startable; pace target visible on the watch or documented as unreliable → rely on HR/RPE |
| **S2 LLM** | Via Tailscale, can the phone reach the model's `/v1/chat/completions` (HTTPS or HTTP)? Does the model follow `json_schema` for `AdjustmentProposal` and `GeneratedWorkout` reliably? How does it handle thinking tags? | ≥ 9/10 valid on a 10-run test per schema; connection works with Tailscale on; clear failure with it off |
| **S3 HealthKit** | Can we read running workouts, energy, weight, and dietary energy on a real device, with distance/avg-HR via statistics? | All types return data after authorization; known-empty types behave as "no data" |

If S1 shows scheduling is flaky, keep the preview-sheet fallback as the **primary** Send to Watch path and demote scheduling to optional.

---

## 1. Milestones

### M0 — Project setup (S)
- Xcode project `NextMile`, iOS 17 deployment target, SwiftData container with `VersionedSchema` v1, folder layout from `ARCHITECTURE.md`.
- Neutral bundle ID, HealthKit capability, Info.plist strings, ATS config.
- DependencyContainer with protocols + mocks; theme and component skeleton; CI-less local test target runs.
- **Done when:** app launches to an empty tab bar; tests run.

### M1 — Core models and units (S)
- `DATA_MODEL.md` types, enums, unit conversions, calendar-day helpers, `Clock` protocol.
- **Done when:** model unit tests pass; the miles ↔ km and pace conversions are verified.

### M2 — Planning engine (L) — pure Swift, no UI
- `PaceZones`, `FeasibilityChecker`, `TemplateEngine` (half first, then 5K/10K/marathon, then goal-based families), `PlanValidator` (G1–G13), `WorkoutSpec` + `validate()`.
- Grid test: generated plans pass the validator for all parameter combinations.
- **Done when:** the §11 worked example in `TRAINING_TEMPLATES.md` is reproduced by a test (within rounding) and the grid test has zero violations.

### M3 — Health sync, matching, misses (M–L)
- `HealthDataSource` + real implementation; backfill + anchored incremental sync; `EnergyAggregator`; `RunMatcher`; `MissDetector` with consecutive logic and the "unknown history" path.
- **Done when:** on device, a real watch run is mirrored and matched; scripted fake data covers misses, partials, extra runs, multi-source intake.

### M4 — Onboarding, Today, Plan, Workout Detail (L)
- Screens B1–B5, C, D, E1, E2 from `SCREENS.md`; multi-goal selection; plan preview and Start; week and full-plan views; workout structure rendering.
- Coach calls stubbed (template-only) so the app is fully usable offline.
- **Done when:** a fresh install → onboarding → active plan → Today shows the first workout, all without the network.

### M5 — Send to Watch (M)
- `WorkoutKitMapper`, `WatchExportService` (schedule + preview fallback + reconcile), toasts, retry UX, Settings toggle for the 7-day rolling window.
- **Done when:** QA items 3–8 in `HEALTHKIT_WORKOUTKIT.md` §9 pass on device.

### M6 — Adjustments and missed runs (M–L)
- `AdjustmentEngine` signals and rule-based proposals; `AdjustmentApplier` with plan versioning; Plan Adjust sheet (E3) and Missed Run sheet (E4); weekly review (rule-based version); the Body & Calories shortcut.
- **Done when:** first miss → supportive prompt; second consecutive miss → validated proposal; applying a proposal updates the plan and watch schedule; declining leaves everything unchanged.

### M7 — Coach (LLM) (L)
- `LLMClient` (non-stream + SSE), settings screen + connection test (H1), `PromptBuilder`, `CoachSchemas`, `ThinkingStripper`, repair/fallback pipeline, `ContextBudgeter`, chat UI with chips, generated workout preview (F2), Today note, weekly review text, plan personalization.
- Fixtures from `LLM_CONTRACT.md` §11 drive tests.
- **Done when:** all fixtures behave per contract; with Tailscale off every coach surface degrades gracefully; with it on, each task produces validated output with the real model.

### M8 — Progress and Body (M)
- Charts (Swift Charts): weekly volume, pace trend (equivalent efforts), adherence, long-run progression; Body segment: weight trend vs. trajectory, burned vs. intake, goal progress, recommendation card, fuel-flag state; Run Detail with plan-vs-actual and match-to-plan control.
- **Done when:** charts render with real device data and with empty states; "no data" days are never plotted as zero.

### M9 — Polish and release (M)
- Accessibility pass (Dynamic Type, VoiceOver, contrast), dark mode, haptics, empty/error states, copy review against the tone guide, data export/delete, About/disclaimer.
- App icon, launch screen, tagline "Keep Moving Forward."
- TestFlight: external group with a public link (first build requires beta review) — or direct install to her registered device. Remember builds expire in 90 days (TestFlight).
- **Done when:** the success criteria in `PRD.md` §7 are all demonstrated on her device.

### Optional v1.1
Local notifications (run reminders and missed-run check-ins), background delivery, widgets, sleep as a recovery input, auto "keep next 7 days on Watch" default-on after sync proves stable.

---

## 2. Dependency graph
```
S1,S2,S3 ──┐
M0 → M1 → M2 → M4 → M5
        └→ M3 ↗     ↘ M6 → M7 → M8 → M9
```
M2 (pure Swift) and M3 (device) can proceed in parallel after M1. M4 needs M2 and M3. M6 needs M3 and M4. M7 can start after S2 and M2 and be integrated once M6 exists.

---

## 3. Definition of done (every milestone)
- Unit tests for new logic; no `TODO` guardrails; no force-unwraps on external data.
- No warnings in the module; Swift concurrency checking enabled.
- New strings follow the tone guide (`SCREENS.md` A.2).
- Manual device checklist items for the milestone executed and noted in the PR/commit message.

## 4. Risk register

| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| WorkoutKit scheduled sync flaky | M | H | S1 spike; preview fallback; retry/reset UX |
| Pace alerts not shown on watch | M | M | HR/RPE fallback; targets displayed in-app |
| Local model ignores schema | M | M | JSON modes ladder, repair attempt, rule-based fallbacks; S2 spike |
| Reasoning tokens exhaust `max_tokens` | M | M | thinking off via extra body / strip; max_tokens 4096; truncation detection |
| Tailscale not running on phone | H | L | explicit offline state; app works without coach |
| HealthKit read denial invisible | H | M | "unknown history" path and manual confirm |
| Template quality/safety | M | H | validator, conservative constants, review by a qualified coach if shared beyond two users |
| TestFlight 90-day expiry | H | L | calendar reminder; consider personal membership/direct install |
| Name trademark | L | L | check before any public release |
