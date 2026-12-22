# Build orchestration (read this if you are an implementation agent)

Source of truth for *what* to build: `CLAUDE.md`, `BUILD_PLAN.md` and the other files in `Design/`.
This file only covers *how the work is split and how agents must behave*.

## Naming decisions (resolve spec drift — these override the spec text)
- Product name is **Next Mile**; tagline **Keep Moving Forward**. The Xcode project, target, scheme and source folder keep the repo name **OnPace** (`OnPace.xcodeproj`, `OnPace/`). The specs say `NextMile` — read that as `OnPace` for paths/targets/schemes. App *display name* is "Next Mile".
- Test targets: `OnPaceTests` (unit), `OnPaceUITests` (smoke).
- Bundle ID is `com.julian-abhari.next-mile` (neutral, not company-branded; owner decision Dec 22 2026).
- Min iOS 17.0. Swift language mode 5 with strict concurrency checking enabled (`SWIFT_STRICT_CONCURRENCY = complete`) where practical.
- Build/test command. Parallel agents MUST NOT share a simulator (concurrent runs fail with "Busy"). Each agent is assigned its own simulator UDID in its brief (devices NM-A..NM-D exist on this machine; list with `xcrun simctl list devices | grep NM-`):
  `xcodebuild -project OnPace.xcodeproj -scheme OnPace -destination 'platform=iOS Simulator,id=<YOUR-UDID>' -only-testing:OnPaceTests test`
  (UI tests: run `-only-testing:OnPaceUITests` separately, rarely.) Filter output: `| grep -E "error:|warning:|Executed|TEST|BUILD"`.
- The Xcode project uses synchronized folder groups: new files under `OnPace/` and `OnPaceTests/` are picked up automatically; do NOT hand-edit `project.pbxproj` except when explicitly told to (M0).

## Rules for every agent
1. Follow the Hard rules and Conventions in `CLAUDE.md`. If code and spec disagree, prefer the spec; if you must deviate, edit the spec file in the same commit and list it in your final report.
2. Work ONLY inside your assigned worktree/branch. Stay inside your milestone's files; do not refactor other agents' areas. Shared files (`DependencyContainer.swift`, `AppRouter.swift`, `TrainingConstants.swift`, `Strings.swift`): make minimal additive edits.
3. No new dependencies (no SPM packages, no Pods). No network calls other than the LLM client.
4. Every milestone: unit tests for new logic, written and PASSING (`xcodebuild ... test`), zero compiler warnings in your files, no force-unwraps on external data, no TODO stubs in guardrail logic.
5. Commit in small logical commits on your branch with plain messages. **Do not add any AI/assistant attribution, "Co-Authored-By", or tool-name trailers to commits or files.** Do not push to any remote.
6. Never fabricate device results. HealthKit/WorkoutKit/LLM-server behaviour that cannot be verified in the simulator must be isolated behind protocols, covered by mocks/fixtures, and listed under "Needs device verification" in your final report and in `Design/STATUS.md`.
7. Copy/tone: `SCREENS.md` A.2. No calorie prescriptions, no medical advice, no miss-shaming.
8. Finish by: build green, tests green, `git status` clean, then append a section to `Design/STATUS.md` (what was done, deviations, open issues, device checks) and print a concise final report.

9. **Handoff protocol (important).** Agents have small context windows and get replaced. Keep `Design/handoff/<your-branch>.md` current: after EVERY commit update its sections *Done*, *In progress*, *Next steps*, *Gotchas/decisions*, *How to verify*. Read the existing handoff file first if one exists — you may be a replacement for an agent that ran out of context; continue from it, do not restart. When you notice your context is more than ~60% used, finish the current small step, commit, update the handoff file, and stop with a one-line report; the orchestrator will spawn a replacement from it. Work in small steps with a commit per step. Never claim success from anything but a passing `xcodebuild test`.

## Phases
- **Phase 1** (1 agent): M0 + M1 — project setup, models, units, Clock.
- **Phase 2** (3 agents, parallel worktrees): A = M2 planning engine; B = M3 health sync/matching/misses + M5 WorkoutKit mapper/export service (no UI); C = M7 coach core (LLM client, schemas, prompts, pipeline, fallbacks; no UI).
- **Phase 3** (3 agents, parallel): A = M4 onboarding/Today/Plan/Workout detail UI; B = M6 adjustments + missed-run logic and sheets, Send-to-Watch UI hooks; C = M7 coach UI/settings + M8 progress/body.
- **Phase 4** (1 agent): M9 polish, accessibility, export/delete, About/disclaimer, icon/launch.
- Then: independent code review (Sonnet) → fixes → test pass (Haiku) → fixes.

## Spec decisions (orchestrator, Dec 21 2026) — resolve reviewer-found spec conflicts
The owner is unavailable; these keep the stricter/safer reading. Spec files are updated to match when the relevant slice lands.
1. **G3 long-run share:** ≤ 40% applies for 4+ run days. For 2 run days the long run is ≤ 60% and for 3 run days ≤ 45% (TRAINING_TEMPLATES §5 layouts are authoritative). The validator must implement this band-by-days rule; do not loosen anything else.
2. **Run days per week:** v1 caps `daysPerWeek` at 5 (G5 needs ≥ 2 non-run days). Update §2 and the onboarding UI range accordingly.
3. **G7 weight rate:** ≤ 0.5%/week is the default; 0.5–1.0% is allowed only as an explicit user-confirmed aggressive choice and shown with a warning (never auto-proposed); > 1.0% is rejected. No calorie targets ever (hard rule 5).
4. **FeasibilityChecker:** follow §4 exactly (D2/D1 > 4 → low confidence; 8-week effort window with dated efforts; best = fastest Riegel-equivalent; round to 5 s/mi; no-data → T-derived estimate with low confidence + "do a time trial" prompt, never a bare "unlikely").
5. **Plan time zone** is an explicit field on `PlanParameters`/`TrainingPlan`; never `TimeZone.current`/`Calendar.current` for plan days.
6. **WorkoutKit stub must never report success:** until the real mapper/exporter exists the stub returns a failure ("WorkoutKit unavailable"), never `.scheduled`.
7. **Return ramp (owner, Dec 22):** a ramp applies only when run history shows a real gap (spec §10 table); choosing or defaulting to `experience = returning` with unknown history adds no ramp. A ramp that applies is shown in the plan preview.

## Reviewer findings (Sonnet 5.5, Dec 21): Design/review/review-{planning,health,coach}.md
Blockers/majors are mandatory work items; each branch's handoff lists them. Reviews were taken against branch snapshots that predate the Phase 1 CalendarDay fix — re-verify against merged code (merge `main` into the branch before starting).

## Owner decisions (Dec 22 2026)
- **Moved runs and consecutive misses:** a `.moved` workout does NOT count toward consecutive misses and does not break the streak (same as paused/skipped). Tuesday missed and moved, then the Thursday copy missed, counts as 1 (HEALTHKIT_WORKOUTKIT §5.3: "moving counts as handling the first miss"). Implemented in `MissDetector.countConsecutiveMisses`; tests in `MissDetectorTests`.

