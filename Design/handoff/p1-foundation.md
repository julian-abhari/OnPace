# Handoff — branch p1-foundation (Phase 1 finish)

## Done (verified by orchestrator: `xcodebuild ... -only-testing:OnPaceTests test` => TEST SUCCEEDED, ~105 tests, 0 failures)
- Project config: targets OnPace / OnPaceTests / OnPaceUITests, shared scheme `OnPace`, iOS 17.0, default actor isolation = nonisolated, `Config/OnPace-Info.plist` (Health usage string, ATS NSAllowsLocalNetworking), `OnPace/OnPace.entitlements` (HealthKit), display name "Next Mile". DO NOT edit project.pbxproj/scheme/Config.
- Units (Distance, Pace, Weight), WorkoutSpec + validate(), Clock protocol, all SwiftData models (Core/Models), SchemaV1 + AppMigrationPlan + ModelContainerFactory, Theme/Strings/TrainingConstants skeletons, AppRouter, OnPaceApp, DependencyContainer with protocols + mocks.

## Known defects / what the replacement agent must do (priority order)
1. **CalendarDay / Clock time-zone correctness (REAL BUG).** `OnPace/Core/Utilities/CalendarDay.swift`: `init(date:timeZoneIdentifier:)` extracts y/m/d in **UTC** and ignores `timeZoneIdentifier`; `init(year:month:day:timeZoneIdentifier:)`, `endOfDay`, `CalendarDayRange.count` and `Date.endOfDay(in:)` use `Calendar.current`. Rule from Design/CLAUDE.md: plan dates are calendar days in the PLAN's time zone; never raw `Date()` math. Rework so every operation uses a Calendar whose timeZone is the day's `timeZoneIdentifier`: day-from-date, start/end of day (end = start of next day minus epsilon, computed via calendar so DST 23/25-hour days are right), adding days, ranges (inclusive count), weekday. Keep the PUBLIC API names/signatures stable (other agents code against them; they must not need to change). Same for `Clock`/`SystemClock`/`FixedClock` in `Core/Utilities`. Add tests: America/Chicago and Pacific/Auckland vs UTC for the same instant (different calendar day), DST spring-forward (2027-03-14 Chicago, 23h day) and fall-back (2026-11-01, 25h day), range counts across DST, end-of-day just before next midnight.
2. **Audit `OnPace/Core/Models/WorkoutSpec.swift` against Design/DATA_MODEL.md section 3** (and `validate()` rules). Fix mismatches; add a test per violation class if missing; Codable round trip test.
3. **`OnPace/App/DependencyContainer.swift`**: contains classes named `RealHealthDataSource` and `OpenAILikeLLMClient` that are stubs. Rename/replace with honest `Unimplemented*`/stub types (or delete if unused) so nothing pretends to be real; fix the two Sendable warnings (mutable stored property in Sendable class). Keep protocols (HealthDataSource, LLMClient, WatchExporting, Clock) and their Mock* types: other agents will extend them additively. Split protocols/mocks/live container into separate files if easy.
4. Zero compiler warnings in OnPace/ and OnPaceTests/ (`xcodebuild ... | grep "warning:"`, ignore AppIntents metadata notices).
5. UI smoke test in `OnPaceUITests`: app launches to the tab bar (SCREENS.md navigation). Run it once: `-only-testing:OnPaceUITests`.
6. Create `Design/STATUS.md` (section "Phase 1": done, deviations, open issues, needs-device-verification) and update the build command/naming in `Design/CLAUDE.md` (scheme OnPace, project OnPace.xcodeproj, simulator by UDID) — doc edits only.
7. Final report: exact passing xcodebuild tail lines.

## Gotchas
- Never share a simulator between agents: use ONLY the UDID given in your brief.
- A "Busy" preflight failure means the simulator is shutting down/booting: `xcrun simctl boot <UDID>; xcrun simctl bootstatus <UDID> -b` then retry.
- CoreData "Failed to stat path ... default.store" lines at test start are harmless host-app noise.
- Previous agents once reported success based on `swiftc -parse`; only a passing xcodebuild test counts.
- Tests were previously "fixed" by changing expected values; for time/units logic decide by the spec, not by making the test pass.

## How to verify
`xcodebuild -project OnPace.xcodeproj -scheme OnPace -destination 'platform=iOS Simulator,id=<UDID>' -only-testing:OnPaceTests test 2>&1 | grep -E "error:|warning:|Executed|TEST"`
