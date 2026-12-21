# ORCHESTRATOR UPDATE (replacement #1 starts here) — authoritative state
Previous agent hit 60% context with NO commits; its WIP was committed as-is and DOES NOT COMPILE. Written (unreviewed, untested): Planning/{PaceZones 193, FeasibilityChecker 269, PlanOperation 26, PlanValidator 494, TemplateEngine 911}.swift and OnPaceTests/PlanningEngineTests.swift (607 lines); it also added ~195 lines to Core/Models/TrainingPlan.swift (a pure-value `TrainingPlanData` and friends) and Core/Models/WorkoutSpec.swift — review those additions: keep them only if they match Design/DATA_MODEL.md section 6 (derived structures), otherwise remove/relocate into Planning/. Known compile errors: PaceZones.swift:190 (Range vs ClosedRange), PlanValidator.swift:141/151/167 (`TrainingPlanData` has no member `workout`), :172 (Distance vs Int32) — more may follow.
Order of work: (1) make it compile with the smallest correct fixes, run tests, COMMIT. (2) Go file by file against Design/TRAINING_TEMPLATES.md: PaceZones (section 3), FeasibilityChecker (4), PlanValidator guardrails G1-G13 + fuel flag/weight-rate caps (8), TemplateEngine (templates; the section 11 worked example MUST be reproduced by a test, within rounding), PlanOperation vs DATA_MODEL. Fix deviations, make tests assert real behaviour. COMMIT after each file. (3) Grid test over all goal x level x days/week x start-date combos with ZERO validator violations; property-style test that random invalid diffs never pass. (4) all constants in TrainingConstants (no magic numbers). (5) append Phase 2-A to Design/STATUS.md. Do NOT implement MissDetector (agent 2-B owns it). Update this file after every commit.

# Handoff — branch p2-planning (Phase 2-A: Planning Engine)

## Assigned milestone
**M2 — Planning engine (pure Swift, no UI)** per BUILD_PLAN.md and TRAINING_TEMPLATES.md

## Done
- [ ] `PaceZones.swift` — derive zones from threshold pace T (multipliers from TRAINING_TEMPLATES.md §3)
- [ ] `FeasibilityChecker.swift` — Riegel projection, goal labeling (realistic/ambitious/unlikely) per §4
- [ ] `TemplateEngine.swift` — half marathon first (14-week, 4-day returning template from §11), then 5K/10K/marathon, then goal families (maintain/faster/farther/lose-weight/consistency)
- [ ] `PlanValidator.swift` — guardrails G1-G13 exactly as specified in §8, single authority for plan and diff legality
- [ ] `PlanOperation` — Codable operations from DATA_MODEL.md §6 (addRun, removeRun, moveRun, changeType, scaleDistance, insertStepBackWeek, pausePlan)
- [ ] Unit tests: reproduce §11 worked example within rounding; grid test over all goal x level x days-per-week x start-date combinations yielding ZERO validator violations; property-style tests that random diffs never pass when invalid; unit tests for every guardrail and zones/feasibility

## In progress
- [ ] Project structure: create `OnPace/Planning/` folder with new Swift files

## Next steps
1. Create Planning folder structure and core types (PlanOperation, Phase enum, RunType)
2. Implement `PaceZones` — pure Swift, derive from threshold pace
3. Implement `FeasibilityChecker` — Riegel formula with confidence levels
4. Implement `PlanValidator` — all 13 guardrails as typed violations
5. Implement `TemplateEngine` — half marathon 4-day returning first, validate against §11 worked example
6. Add comprehensive tests (worked example, grid test, property tests)
7. Build/test with specified simulator UDID

## Gotchas/decisions
- **No MissDetector implementation** — only implement if TRAINING_TEMPLATES.md defines them there AND Phase 2-B has not done it (coordinate: leave MissDetector to 2-B)
- **Core/Utilities (CalendarDay/Clock)** is being reworked by another agent: use only its public API, do not edit
- All constants must live in `TrainingConstants.swift` — no magic numbers elsewhere
- Plan dates are calendar days in the plan's time zone — use Clock/calendar helpers, never raw Date() math
- Must reproduce §11 worked example exactly (14-week half, 4 days/week, baseline 20 km)
- Grid test must yield ZERO validator violations for all valid parameter combinations

## How to verify
```bash
xcodebuild -project OnPace.xcodeproj -scheme OnPace -destination 'platform=iOS Simulator,id=D54C56E6-95CD-4A3C-B013-D893624642BB' -only-testing:OnPaceTests test 2>&1 | grep -E "error:|warning:|Executed|TEST"
```

Final success criteria: green build + tests, clean git status, append section to Design/STATUS.md


## ORCHESTRATOR NOTE (added later)
`PlanOperation` ALREADY EXISTS in OnPace/Core/Models/PlanAdjustment.swift (Phase 1, per DATA_MODEL.md). Planning/PlanOperation.swift defines a second one — delete yours and use the Core/Models type (extend with an extension in Planning/ only if you need helpers). Same rule for any other type that already exists in Core/Models: grep before defining.
