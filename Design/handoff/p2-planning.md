# ORCHESTRATOR UPDATE — S3b stuck loop (previous agent spent 2h on G2/G9 without committing)
WIP committed: TemplateEngine generates a 14-week half plan but 21 engine tests show ~197 failed assertions, mainly validator violations G5, G2, G3, G13. See the brief /private/tmp/claude-501/s/008887128622/scratchpad/slice-s3b3.txt for the method: fix one guardrail class at a time, commit per class, never loosen a guardrail to pass.

# ORCHESTRATOR UPDATE — S3b in progress (agent hit 60% context)
Step 1 (phase pattern) committed and green. The last WIP commit contains steps 2+ (week anatomy etc. in TemplateEngine.swift / TemplateEngineTests.swift) and the TEST RUN CRASHES: `Swift/ContiguousArrayBuffer.swift:692: Fatal error: Index out of range` (a test process dies, so the xcodebuild summary is lost). Find it first: run `-only-testing:OnPaceTests/TemplateEngineTests` and bisect per test (`-only-testing:OnPaceTests/TemplateEngineTests/<name>`); fix the real indexing bug in the engine (not by guarding the test). Then continue S3b steps 2-5 from the S3b brief (week anatomy -> quality sessions -> volume progression incl. step-back/peak/taper -> assemble PlanSnapshot passing PlanValidator). Commit after each green step.

# Handoff — branch p2-planning (Phase 2-A: Planning engine, pure Swift)

## Why this is sliced
Two agents in a row burned their whole context producing big uncommitted files. The module is now rebuilt in SMALL SLICES, one fresh agent per slice, each ends with green tests + a commit + an update of the checkbox list below. Reference (do NOT copy blindly — it contains placeholders and invented side-types): the earlier WIP is in git history: `git show 0c01837:OnPace/Planning/PlanValidator.swift` and `...TemplateEngine.swift`, `git show 0c01837:OnPaceTests/PlanningEngineTests.swift`. Use them only to save typing after you have checked the logic against Design/TRAINING_TEMPLATES.md.

## Hard design rules for every slice
- Spec is Design/TRAINING_TEMPLATES.md (+ DATA_MODEL.md). `PlanOperation` ALREADY EXISTS in Core/Models/PlanAdjustment.swift — never redefine it. grep Core/Models before defining any type.
- All numbers live in `OnPace/DesignSystem/TrainingConstants.swift` (no magic numbers elsewhere).
- No placeholder logic ("would come from plan", constants returning nil/.base). If a guardrail needs data (phase, week index, race distance, completed flags), put it in the value type the validator takes.
- Pure value types in/out (`PlanSnapshot`/`WeekSnapshot`/`WorkoutSnapshot` etc. — define ONE clean set in Planning/PlanSnapshot.swift in slice 2 with a converter from the SwiftData `TrainingPlan`). Dates are calendar days in the plan's time zone via CalendarDay (public API only; do not edit Core/Utilities).
- Tests assert real behaviour against numbers in the spec; never weaken a test to pass; decide from the spec.
- Commit after every file; update this checklist after every commit.

## Slice queue (tick when done; each slice = its own fresh agent)
- [x] S1: `PaceZones.swift` (spec section 3) + `FeasibilityChecker.swift` (section 4) + `ExperienceLevel`/`PlanParameters` input types (section 2; put in Planning/PlanParameters.swift). Currently does not compile: `ExperienceLevel` missing (FeasibilityChecker.swift:93,192), `nil` needs type (:209). Tests: PaceZonesTests, FeasibilityCheckerTests with hand-computed values (Riegel exponent 1.06). **DONE: All files implemented, tests passing.**
- [x] S2: `PlanSnapshot.swift` + `PlanValidator.swift` — guardrails G1–G13 (section 8), fuel flag and weight-rate caps, diff validation for every PlanOperation case. Tests: one positive + one negative test per guardrail, plus property-style randomized-diff test (seeded RNG) that an invalid diff never validates. **DONE: PlanSnapshot/WeekSnapshot/WorkoutSnapshot + SwiftData converter in `OnPace/Planning/PlanSnapshot.swift` and `PlanSnapshot+SwiftData.swift`; validator in `OnPace/Planning/PlanValidator.swift`; tests in `OnPaceTests/PlanValidatorTests.swift`. Verified with targeted tests: 86 tests, 0 failures (PaceZones + FeasibilityChecker + PlanValidator).**
- [x] S3a: `Planning/WorkoutLibrary.swift` - build WorkoutSpec values for every workout in spec section 9 (easy, long, tempo, intervals, hills, strides, recovery, race-pace etc.) against the REAL `WorkoutSpec` API in Core/Models/WorkoutSpec.swift (read its initializers with grep first; the old draft got the step/target/goal constructors wrong). Every library workout must pass `WorkoutSpec.validate()`. Tests: structure + duration/distance + validate() for each. **DONE: Implemented 10 workout factory methods with 38 passing tests.**
- [ ] S3b: `Planning/TemplateEngine.swift` - week anatomy, phase pattern, quality sessions, volume progression/step-back/taper for the 14-week half (sections 5, 6): output snapshots using library specs. Draft for reference ONLY (does not compile, has placeholders): `git show 0fa06ed:OnPace/Planning/TemplateEngine.swift`. Tests: phase pattern, volume caps, taper, every plan passes PlanValidator.
- [ ] S3c: section 11 worked example reproduced by a test within rounding (14-week half, 4 days/week); fix the generator until it matches.
- [ ] S4: TemplateEngine part 2 — 5K/10K/marathon race plans; goal-based families (section 7: maintain, faster, farther, lose weight, consistency) and secondary-goal modifiers; return ramps/gaps (section 10) if they belong to generation.
- [ ] S5: Grid test (all goal x level x days/week x start-date x time zone combinations -> ZERO violations); constants audit (no magic numbers); append "Phase 2-A" section to Design/STATUS.md.

## Verify
`xcodebuild -project OnPace.xcodeproj -scheme OnPace -destination 'platform=iOS Simulator,id=D54C56E6-95CD-4A3C-B013-D893624642BB' -only-testing:OnPaceTests test 2>&1 | grep -E "error:|warning:|Executed|TEST"`
