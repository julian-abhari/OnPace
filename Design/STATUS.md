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

## Phase 2+
Pending. See `BUILD_PLAN.md` for milestone breakdown.
