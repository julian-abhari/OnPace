# Handoff — branch p1-foundation (Phase 1 finish)

## Done (verified by orchestrator: `xcodebuild ... -only-testing:OnPaceTests test` => TEST SUCCEEDED, 125 tests, 0 failures)
- Project config: targets OnPace / OnPaceTests / OnPaceUITests, shared scheme `OnPace`, iOS 17.0, default actor isolation = nonisolated, `Config/OnPace-Info.plist` (Health usage string, ATS NSAllowsLocalNetworking), `OnPace/OnPace.entitlements` (HealthKit), display name "Next Mile". DO NOT edit project.pbxproj/scheme/Config.
- Units (Distance, Pace, Weight), WorkoutSpec + validate(), Clock protocol, all SwiftData models (Core/Models), SchemaV1 + AppMigrationPlan + ModelContainerFactory, Theme/Strings/TrainingConstants skeletons, AppRouter, OnPaceApp, DependencyContainer with protocols + mocks.
- **CalendarDay / Clock time-zone correctness FIXED.** All CalendarDay operations now use the day's timeZoneIdentifier via a configured Gregorian calendar. endOfDay, nextDay, previousDay, dayOffset, and CalendarDayRange.count all respect DST (23h spring-forward, 25h fall-back days). Clock protocol methods accept timeZoneIdentifier parameter. Added comprehensive tests for America/Chicago and Pacific/Auckland vs UTC, DST transitions (2027-03-14 Chicago spring forward, 2026-11-01 fall back), range counts across DST.
- **WorkoutSpec audit COMPLETE.** Implementation matches Design/DATA_MODEL.md section 3 exactly. Added missing tests for `invalidPaceRange`, `invalidHeartRateRange`, and `invalidHeartRateRangeOrder` violation classes. All 14 WorkoutSpec tests pass including Codable round-trip.
- **Stub types renamed.** `RealHealthDataSource` → `UnimplementedHealthDataSource`, `OpenAILikeLLMClient` → `UnimplementedLLMClient`. Added `@unchecked Sendable` to both (mutable state in stubs). Fixed two Sendable warnings.
- **Zero compiler warnings** in OnPace/ and OnPaceTests/ (AppIntents metadata warnings ignored per spec).

## Known defects / what the replacement agent must do (priority order)
1. ~~CalendarDay / Clock time-zone correctness~~ **DONE** - See above.
2. ~~Audit WorkoutSpec against DATA_MODEL.md~~ **DONE** - Implementation matches spec, all violation tests added.
3. ~~Stub types renamed and Sendable warnings fixed~~ **DONE** - See above.
4. ~~Zero compiler warnings~~ **DONE** - Verified with xcodebuild.
5. UI smoke test in `OnPaceUITests`: app launches to the tab bar (SCREENS.md navigation). Run it once: `-only-testing:OnPaceUITests`.
6. ~~Create Design/STATUS.md~~ **DONE** - See Design/STATUS.md for Phase 1 status.
7. Final report: exact passing xcodebuild tail lines.

## Gotchas
- Never share a simulator between agents: use ONLY the UDID given in your brief.
- A "Busy" preflight failure means the simulator is shutting down/booting: `xcrun simctl boot <UDID>; xcrun simctl bootstatus <UDID> -b` then retry.
- CoreData "Failed to stat path ... default.store" lines at test start are harmless host-app noise.
- Previous agents once reported success based on `swiftc -parse`; only a passing xcodebuild test counts.
- Tests were previously "fixed" by changing expected values; for time/units logic decide by the spec, not by making the test pass.

## How to verify
`xcodebuild -project OnPace.xcodeproj -scheme OnPace -destination 'platform=iOS Simulator,id=<UDID>' -only-testing:OnPaceTests test 2>&1 | grep -E "error:|warning:|Executed|TEST"`
