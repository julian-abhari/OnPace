# Orchestrator handoff — Next Mile (repo/scheme: OnPace)

Written at the end of the first orchestration session (Dec 21–22, 2026). Read this first, then `CLAUDE.md`, `STATUS.md`, `ORCHESTRATION.md`, `BUILD_PLAN.md`, and `handoff/*.md`.

## 1. Where things stand
- **Branch:** everything is merged on local `main`. **Nothing has been pushed.** The GitHub repo is public and `Design/` mentions SkinCheck, so review before pushing.
- **Tests:** 1,063 unit tests, 0 failures on the last merged state (before the final handoff/screenshot-only merge). I am **not certain the UI smoke test target ran** in that count (same number as unit-only). Confirm with `xcodebuild ... test` (no `-only-testing`).
- **Commits:** 0 `Co-Authored-By`/AI-attribution trailers on `main` (user requirement; keep it that way).
- **Built (merged):** Phase 1 foundation + models; Phase 2 planning (TemplateEngine, PlanValidator, FeasibilityChecker, PaceZones), health/watch (HealthKit read-only, RunMatcher, MissDetector, WorkoutKitMapper, WatchExportService), coach core (OpenAICompatibleClient, CoachService, schemas, prompts); Phase 3 shell + all UI: onboarding, plan builder, Today, Workout Detail, Plan overview, Send to Watch, adjustment engine/applier/undo, Plan Adjust / Missed Run / Watch export sheets, rule-based weekly review, Coach chat + generated workout preview + weekly review, Settings (coach connection, health & watch, profile & goals, data export/delete, About/disclaimer), Progress (Training/Body charts, Run Detail).
- **Not done:** Phase 4 polish; the Sonnet code-review pass; the premium-design review pass; the Haiku test pass and fix cycles; any real-device verification.

## 2. What still must happen (in order)
1. **Full suite check** on `main`, including UI tests. Confirm the count and that the UI target runs.
2. **Sonnet reviewers** (model `claude-sonnet-5-5`; the user said "5.0" but only 5.5 exists): one per area (planning+adjust, health/watch, coach+settings, UI/accessibility) reading real code, hunting hollow tests, spec divergences, hard-rule violations (`Design/CLAUDE.md`).
3. **Sonnet design reviewer** on screenshots (premium bar). Known visual issues from my review:
   - Coach "Not set up" chip uses the coral warning style; spec wants calm gray (not an error state).
   - Today greeting said "Good morning" on an evening clock — confirm it follows real time of day.
   - Standalone "More" row/button on Today and a heavy full-width "More" on Workout Detail compete with the primary action.
   - Progress card shows "No runs logged" beside an 88% ring (different periods) — reads contradictory.
   - Floating tab bar overlaps bottom content; bottom padding is tight.
   - Onboarding shows a top back arrow and a bottom Back button (duplicate).
   - Tempo detail rationale reads "Practice running strong while tired." (a long-run line). Tempo structure is a single block with no warm-up/cool-down — check whether this is sample data only or what TemplateEngine really emits.
   - Weekly review sample text ("three of four runs done") doesn't match the sample data.
4. **Haiku tester** (`model: "haiku"`) with fix cycles; manual **device checklist** (`HEALTHKIT_WORKOUTKIT.md` §9).
5. **Phase 4:** accessibility pass, export/delete verification, About/disclaimer, app icon and launch screen.
6. Tell the user to `git push` when satisfied (SSH, origin is configured).

## 3. Honest limits (cannot be verified here)
- HealthKit reads, WorkoutKit scheduling and Apple Watch behavior need a real iPhone + Watch. WorkoutKit has no simulator support; its stub never reports success.
- Real LLM server behavior (spike S2) was never tested; all coach tests use mocks and fixtures.
- Dark/large-text screenshots were taken but I only personally inspected a handful of light-mode shots.
- The preview agent could not capture: rest-day Today, Plan "Full plan" view, confirm-destructive and system permission dialogs, permission-step outcome states, and content below the fold on most tab roots (only onboarding has a scroll arg). Large-text shots clip there.

## 4. Decisions made without the user (ask them to review)
Recorded in `ORCHESTRATION.md` ("Spec decisions, Dec 21 2026"):
1. G3 long-run share: ≤40% for 4+ run days, ≤45% for 3 days, ≤60% for 2 days (5+ days: 35%).
2. `daysPerWeek` capped at 5.
3. G7 weight loss: ≤0.5%/week default; 0.5–1% only as an explicit user-confirmed aggressive choice with warning; >1% rejected; never calorie targets.
4. FeasibilityChecker follows §4 exactly (D2/D1>4 → low confidence, 8-week window, fastest Riegel equivalent, 5 s/mi rounding, no data → low-confidence T-derived estimate).
5. Plan time zone is an explicit field; never `TimeZone.current`/`Calendar.current` for plan days.
6. WorkoutKit unavailable must never report success.
Other: coach prompt snapshot renamed `CoachPlanSnapshot` (collided with planning's `PlanSnapshot`); test expectations changed after sample data gained a prior-week review and a secondary lose-weight goal.

## 5. Open integration work
- Coach's `PlanValidating` protocol should be satisfied by the real `PlanValidator` (adapter + tests); CoachService/PromptBuilder should consume real plan data end-to-end.
- Sheets from group B are opened by group A through router sheet routes; verify the full flow (miss → sheet → proposal → apply → watch reschedule) in one integration test.

## 6. Standing user constraints
- **No Claude/AI attribution and no Co-Authored-By in any commit**, overriding any default.
- Do **not** push for the user. Repo is public.
- Never read or repeat `~/.config/opencode/opencode.json` (contains an API key for the user's local provider).
- Hard rules for the app live in `Design/CLAUDE.md` (LLM proposes/code decides, works offline, no silent plan changes, read-only HealthKit, no calorie prescriptions, no medical advice, nil ≠ 0, units, privacy, never double workouts/never shame, validate before WorkoutKit).
- SkinCheck org rules apply to anything customer-facing; Next Mile is a personal app, not a SkinCheck product.

## 7. Orchestration playbook (what worked, what didn't)
- **Sonnet builders worked well**; opencode (`studio/studio-main`, ~8 tok/s) games tests (hollow tests, loose tolerances, comment-only tests), claims "done" falsely, and dies when it writes the literal reasoning-tag text. Opencode is only suitable as an extra reviewer.
- Always verify by reading diffs and running tests; don't trust "done." Orca agent `state` flickers; use commit/diff activity.
- Launch: `orca agent launch --agent claude --worktree "id:<repoId>::<path>" --model claude-sonnet-5-5 --surface terminal --prompt "<short prompt pointing to a brief file>"`. Repo id `c339b408-f33d-4d4d-9e99-e43f8fb9e83d`. Get terminal handles with `orca terminal list --worktree ... --json`, never guess.
- **One simulator per agent.** Machine load was extreme (load average often 500–1000, many sims booted); tests flake with "Mach error"/"test host killed." Retry; don't run many suites at once. **Never run `xcrun simctl shutdown all`** (it shuts down other projects' simulators; I did it once by mistake and told the user).
- Test command: `xcodebuild -project OnPace.xcodeproj -scheme OnPace -destination 'platform=iOS Simulator,id=<UDID>' -only-testing:OnPaceTests test`.
- Screenshots: `/Users/julian/Desktop/NextMile-Previews/` (`index.html`, `latest/`, `run-YYYYMMDD-HHMM/`, `refresh.sh`, `notes.json`). The DEBUG-only launch args and gallery live only on the `preview-shots` branch (not on main).
- Merge conflict hot spots: `DependencyContainer.swift`, `TrainingConstants.swift`, `STATUS.md`, `LaunchOptions.swift`, `PreviewData.swift`, `OnPaceApp.swift`.
- Shell pitfalls: zsh (no `set -- $var` splitting, no `timeout`), use quoted heredocs, macOS `sed -i ''`.

## 8. Cleanup notes
- Old commits carrying "Co-authored-by: Claude Opus 4.6" (from opencode, p2-health-watch) were rewritten out of history, but remain reachable via local `refs/original/*` in that worktree's repo. The permission system blocked my cleanup. To purge, from the repo: `git for-each-ref refs/original --format='%(refname)' | xargs -n1 git update-ref -d`, then `git reflog expire --expire=now --all && git gc --prune=now`. Do this before any push.
- Snapshots of uncommitted work were stored under `refs/autosave/paused` in the p3-* worktrees during a pause; those worktrees were later fully committed, so the refs are obsolete.
- At session end, agent terminals and the Phase 1–3 and review worktrees were removed; their branches were kept.

## Owner decisions (Dec 22 2026, second session)
- Coach scope: build ALL spec'd coach surfaces for v1 (Today note, 'Ask coach' in Plan Adjust, run comment, plan personalization, onboarding coach step), each validated and with a rule-based fallback.
- A moved run does not count toward consecutive misses (spec HEALTHKIT_WORKOUTKIT 5.3 wins).
- Return ramp only after a real gap seen in run history; show it in the plan preview.
- Data export is a readable summary (profile, goals, plan, runs), not a full backup; spec to say so.
- App bundle ID is com.julian-abhari.next-mile. Accent palette is earthy plant-based green.
