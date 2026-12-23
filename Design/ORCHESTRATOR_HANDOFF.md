# Orchestrator handoff — Next Mile (repo/scheme: OnPace)

Updated at the end of the second orchestration session (Dec 22-23, 2026). Read this first, then `CLAUDE.md`, `STATUS.md`, `ORCHESTRATION.md`, `BUILD_PLAN.md`, and `handoff/*.md`.

## 1. Where things stand (end of second session, Dec 22-23 2026)
- **Branch:** all work is on `julian-abhari/next-mile-orchestrator-handoff` (worktree `greenling`). Local `main` is still the first session's state. **Nothing has been pushed.** The repo is public and `Design/` mentions SkinCheck.
- **Done:** Sonnet 5.5 reviews (planning, health/watch, coach/settings, UI/a11y, design) and fix cycles; all coach surfaces; Apple Health sync wired into the running app; weight from Health; green palette; app icon and launch screen; real XCUITest smoke tests; two Haiku test passes (units now apply on selection; no other confirmed bugs, partial coverage); an end-to-end miss → sheet → apply → Watch test.
- **Last full run:** 1,262 unit and 10 UI tests, 0 failures (UI tests last run before the end-to-end unit test was added). The simulator sometimes refuses to launch the UI runner; erase and boot it, then rerun.
- **Screenshots:** `/Users/julian/Desktop/NextMile-Previews/refresh.sh [ref]` (recreated this session; merges `preview-shots` into a throwaway worktree).

## 2. Merging into the main checkout
The main checkout has uncommitted Xcode edits (signing team `2S9UYJEJQ8`, bundle ID, Health usage string moved to build settings) in `Config/OnPace-Info.plist` and `project.pbxproj`, which this branch also touches. Set them aside, merge, then re-pick the team in Signing:
`git stash push -m signing-edits` then `git merge julian-abhari/next-mile-orchestrator-handoff`. Drop the stash once the app builds and runs on the phone.

## 3. Not verified here
- HealthKit reads (including weight), WorkoutKit scheduling, Watch behaviour: real iPhone + Watch needed (`HEALTHKIT_WORKOUTKIT.md` §9).
- The real LLM server has never been tested (spike S2): JSON schema, streaming, `GET /models` probe, ATS to a Tailscale IP.
- Store migration on an install that already has data (two additive fields on `CompletedRun`).

## 4. Open items
Product decisions still needed:
- Runs with no distance statistics are not mirrored, so they can read as missed.
- Spec surfaces never built: Edit/Swap/Move on Workout Detail, Today fuel snapshot, plan archive/reset, "Add as new" plan.
- Race-pace long-run segments vs G9; fuel flag blocking step-back weeks; whether busy-sick-busy counts 1 or 2 misses.
Known smaller gaps:
- Design minors m1-m5, m7, m9-m14 and toast tint (`design.md` of this session); icon mark sits slightly left of centre.
- Planning minors 2 and 4-9; coach pace signal never populated; sample `PreviewData` plan breaks G2/G3; no observer queries; duration not passed to the run matcher.

## 5. Decisions from earlier sessions
See `ORCHESTRATION.md` ("Spec decisions") and the owner decisions at the end of this file.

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
