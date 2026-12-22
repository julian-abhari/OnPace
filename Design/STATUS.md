# Next Mile — Project Status

## Phase 1: Foundation (M0 + M1)

### Done
- **Project configuration**: Targets OnPace / OnPaceTests / OnPaceUITests, shared scheme `OnPace`, iOS 17.0, Swift 5.9 with strict concurrency checking (`complete`), `Config/OnPace-Info.plist` (Health usage string, ATS NSAllowsLocalNetworking), `OnPace/OnPace.entitlements` (HealthKit), display name "Next Mile"
- **Unit types**: `Distance`, `Pace`, `Weight` with proper conversions and formatting
- **WorkoutSpec**: Codable domain model for structured workouts, `validate()` with full violation coverage
- **Clock protocol**: `Clock`, `SystemClock` for time-dependent operations
- **CalendarDay**: Time-zone-aware calendar day helpers with correct DST handling (23h spring-forward, 25h fall-back days)
- **SwiftData models**: All Core/Models (UserProfile, Goal, TrainingPlan, PlanWeek, PlannedWorkout, CompletedRun, BodyMassSample, EnergyDay, SyncState, CoachThread, CoachMessage, MissEvent, WeeklyReview, PlanAdjustment)
- **Schema migration**: `SchemaV1`, `AppMigrationPlan`, `ModelContainerFactory`
- **Dependency injection**: Protocols (`HealthDataSource`, `LLMClient`, `WatchExporting`, `Clock`) with mock implementations
- **App scaffolding**: `OnPaceApp`, `AppRouter`

### Test coverage
- 125 unit tests, all passing
- CalendarDay: Time zone correctness (America/Chicago vs Pacific/Auckland), DST transitions, range counts
- Clock: Time zone handling in startOfDay/endOfDay/calendarDayComponents
- WorkoutSpec: All violation classes tested, Codable round-trip, duration/distance estimation
- Distance/Pace/Weight: Arithmetic, parsing, formatting, conversions
- SwiftData models: Creation, relationships, unique constraints, Codable round-trips
- DependencyContainer: Mock implementations

### Deviations from spec
None. All implementation matches Design/DATA_MODEL.md, DESIGN/CLAUDE.md specifications.

### Open issues
None for Phase 1.

### Needs device verification
- HealthKit authorization flow (M3)
- HealthKit workout/query sync (M3)
- WorkoutKit scheduling and preview (M5)
- LLM client network connectivity (M7)

---

## Phase 2-A: Planning engine (branch `p2-planning`)

### What was built
- `TemplateEngine`: weekday layout first (`WeekLayout`), rule-based volumes, deterministic IDs (`makeID` injectable), typed refusals (`PlanGenerationError`), warnings (`PlanWarning`), modifiers (`PlanModifier`), template version id (`half.4day.regular.v1`, goal plans `goal-maintain.4day.regular.v1`, suffixes `+ramp +wl +pace +floor +tt +test`).
- Race plans: half marathon (section 11 table asserted week by week within 0.5 km), 5K, 10K, marathon (`RaceTemplate`, `PhasePattern`); race-date alignment (weeks end on the race weekday), base-block extension and compression with warnings.
- Goal plans without a race (`TemplateEngine+Goals`): maintain, lose weight (maintain + weight modifier), get faster (8-week blocks, time-trial markers), go farther (+1 km long run per week, test day), build consistency (3 fixed short runs).
- Secondary-goal modifiers (weight loss, pace goal, consistency floor) and return ramps by gap length (spec section 10, TemplateEngine side only).
- `FeasibilityChecker` and `PaceZones` fixes (review MAJOR 12, 13): dated efforts, 8-week window, fastest equivalent effort, 5 s/mi rounding, no-data fallback, zone edges.
- Constants audit (review MAJOR 5): validator/snapshot magic numbers moved to `TrainingConstants`; 69 unused planning constants removed.

### Test coverage
- Full unit suite green (see final report for the count). Grids, all with zero validator violations:
  - half marathon: 9,072 combinations (6,444 generated, rest typed refusals)
  - race distances x race dates: 6,144 (5,632 generated)
  - ramps and modifiers x distances: 768
  - goal plans x experience x days x baselines x lengths x gaps x secondary goals: 12,800 (11,776 generated)
- Expected values in tests are spec literals or hand computations, never computed with the code under test.

### Deviations from spec (need a product decision)
- Section 11 quality column cannot pass G9 as written (weeks 7, 10, 11 raise volume and intensity together). The engine uses non-increasing hard-minute menus and plans NO half-marathon-pace long-run segments. Volumes, long runs, phases and week 12/13 sessions match the table.
- Return ramp for a gap over 14 days is 50% -> 70% -> 80%, not 50% -> 70/80/90%: a 90% week is not a valid G2 step-back and would forbid the three build weeks after it.
- Marathon peak long run is limited by the G3 share to ~23-25 km (spec: 30-32 km) because the weekly caps conflict with the share rule.
- Get faster: volume growth is 3%/week (spec: "flat to +5%").
- Build consistency is fixed at 3 days; the "add a 4th day after 4 completed weeks" rule is adaptive and belongs to the adjustment layer.

### Needs verification
- Recovery factors [0.80, 0.77] and taper reductions for 5K/10K/marathon are builder extensions derived from the table.
- 2-day weekly cap of 25 km is not in the spec.
- `experience` does not change any template yet.
- Base "fartlek" is implemented as strides.
- With a race date, the race weekday overrides the user's long-run weekday (warning).
- A baseline above the cap starts at the cap (warning); a baseline below days x 3 km is refused.
- Threshold pace is estimated from easy pace; timed steps are sized with easy pace.
- Go-farther target above the 22 km half cap is clamped; unreachable targets end short with a warning.
- Gap days must be supplied by the caller (`PlanParameters.gapDays`); detection from run history is MissDetector's job.
- Weight-loss modifier only records which weeks pause the deficit focus; the coach message and G7/G8 checks live elsewhere.

### Open issues
- None known in the engine. Interaction with SwiftData persistence of `templateID` and `PlanModifier` is not wired.

---

## Phase 2+
Pending. See `BUILD_PLAN.md` for milestone breakdown.
