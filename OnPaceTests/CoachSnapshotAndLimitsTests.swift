//
//  CoachSnapshotAndLimitsTests.swift
//  OnPaceTests
//
//  Snapshot contract fields (LLM_CONTRACT §4), generated-workout limits (§6.6, §7) and config-driven
//  temperature / token budget (§1, §2, §9). Expected values are written out by hand.
//

import XCTest
import SwiftData
@testable import OnPace

@MainActor
final class CoachSnapshotTests: XCTestCase {
    private let tz = AdjustmentFixtures.tz
    private let today = AdjustmentFixtures.today   // Mon 2026-12-21, week index 2

    private func loader(_ container: ModelContainer) -> CoachContextLoader {
        let clock = MockClock(referenceDate: today.date.addingTimeInterval(9 * 3600))
        return CoachContextLoader(context: container.mainContext, clock: clock,
                                  missDetector: MissDetector(clock: clock, planTimeZoneIdentifier: tz))
    }

    private func decode(_ json: String) throws -> Snapshot { try JSONDecoder().decode(Snapshot.self, from: Data(json.utf8)) }

    func test_fuelFlag_weightAndEnergySignals_forbiddenOps_andPlanDayGoalDates() throws {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let ctx = container.mainContext
        _ = AdjustmentFixtures.materialize(AdjustmentFixtures.layout(), in: ctx)
        ctx.insert(UserProfile(units: .metric, heightCm: 170, weeklyRunDaysAvailable: 4))   // no easy pace known
        ctx.insert(Goal(kind: .loseWeight, isPrimary: false, startWeightKg: 70, targetWeightKg: 66,
                        targetDate: today.dayOffset(84).date))                                // Mon 2027-03-15
        for offset in 0..<7 {
            ctx.insert(EnergyDay(date: today.dayOffset(-offset).date, activeKcal: 900, basalKcal: 1_700, intakeKcal: 1_500, intakeEntryCount: 2))
            ctx.insert(BodyMassSample(hkUUID: UUID(), date: today.dayOffset(-offset).date.addingTimeInterval(7 * 3600), kg: 69))
        }
        try ctx.save()

        let snapshot = try decode(loader(container).snapshotJSON())
        XCTAssertEqual(snapshot.units, "metric")
        XCTAssertNil(snapshot.profile.easyPaceSecPerKm, "unknown pace is absent, never 0")
        XCTAssertEqual(snapshot.flags?.fuel, true)
        XCTAssertEqual(snapshot.constraints.forbiddenOps, ["addRun", "scaleUp"])
        // 7 rows, but today's intake is partial and not counted (data fix): 6 logged days, burned 2,600, ate 1,500 -> deficit 1,100/day
        let energy = try XCTUnwrap(snapshot.signals.energy)
        XCTAssertEqual(energy.avgBurned7dKcal, 2_600, accuracy: 0.01)
        XCTAssertEqual(energy.avgIntake7dKcal ?? -1, 1_500, accuracy: 0.01)
        XCTAssertEqual(energy.loggedDays7d, 6)
        XCTAssertEqual(try XCTUnwrap(snapshot.signals.weight).currentKg, 69, accuracy: 0.001)
        let goal = try XCTUnwrap(snapshot.goals.first)
        XCTAssertEqual(goal.targetDate, "2027-03-15", "a plan-time-zone day, not a UTC timestamp")
    }

    func test_noFlags_noIntake_meansNoEnergySignalAndNoFlags() throws {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        _ = AdjustmentFixtures.materialize(AdjustmentFixtures.layout(), in: container.mainContext)
        let json = loader(container).snapshotJSON()
        let snapshot = try decode(json)
        XCTAssertNil(snapshot.signals.energy)
        XCTAssertNil(snapshot.flags)
        XCTAssertFalse(json.contains("\"flags\""))
        XCTAssertEqual(snapshot.constraints.forbiddenOps, [])
    }

    func test_consecutiveMisses_useTheDetector_sickMissesDoNotCount() throws {
        // Two missed runs in a row, the later one because of illness: the detector excludes sick/injured days.
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let layout = AdjustmentFixtures.layout()
        let plan = AdjustmentFixtures.materialize(layout, in: container.mainContext)
        let friday = layout.id(week: 1, slot: 2), sunday = layout.id(week: 1, slot: 3)
        for w in plan.allWorkouts where w.id == friday || w.id == sunday { w.status = .missed }
        plan.allWorkouts.first { $0.id == sunday }?.missReason = .sick
        try container.mainContext.save()
        let detector = MissDetector(clock: MockClock(referenceDate: today.date.addingTimeInterval(9 * 3600)), planTimeZoneIdentifier: tz)
        let expected = detector.countConsecutiveMisses(plannedWorkouts: plan.allWorkouts, upToDate: today.date)
        let snapshot = try decode(loader(container).snapshotJSON())
        XCTAssertEqual(snapshot.signals.adherence.consecutiveMisses, expected)
        XCTAssertLessThan(expected, 2, "sick/injured misses are excluded by the detector")
    }

    func test_environment_mapsThisWeeksRefsToWorkoutIDs() throws {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let layout = AdjustmentFixtures.layout()
        _ = AdjustmentFixtures.materialize(layout, in: container.mainContext)
        let env = try XCTUnwrap(loader(container).environment())
        XCTAssertEqual(env.refs["W3-D1"], layout.id(week: 2, slot: 0))
        XCTAssertEqual(env.refs["W3-D4"], layout.id(week: 2, slot: 3))
        XCTAssertEqual(env.refs["W4-D2"], layout.id(week: 3, slot: 1), "next week is included")
        XCTAssertNil(env.refs["W2-D1"], "past weeks are not referencable")
        XCTAssertEqual(env.today, today)
    }
}

final class GeneratedWorkoutLimitsTests: XCTestCase {
    private func dto(warmup: Int = 600, cooldown: Int = 600, iterations: Int, workSeconds: Int, recoverySeconds: Int = 120) throws -> WorkoutSpecDTO {
        let json = """
        {"displayName":"Session","location":"outdoor",
         "warmup":{"name":"Warm-up","goal":{"type":"time","seconds":\(warmup)},"target":null},
         "blocks":[{"iterations":\(iterations),"steps":[
           {"purpose":"work","step":{"name":"Work","goal":{"type":"time","seconds":\(workSeconds)},"target":{"type":"paceRange","fastSecPerKm":326,"slowSecPerKm":336}}},
           {"purpose":"recovery","step":{"name":"Jog","goal":{"type":"time","seconds":\(recoverySeconds)},"target":null}}]}],
         "cooldown":{"name":"Cool-down","goal":{"type":"time","seconds":\(cooldown)},"target":null}}
        """
        return try JSONDecoder().decode(WorkoutSpecDTO.self, from: Data(json.utf8))
    }

    func test_tempoWithinCaps_isAccepted() throws {
        // 10 + 3 x (8 + 2) + 10 = 50 min; work 24 min <= 25 (tempo cap).
        XCTAssertTrue(WorkoutSpecMapper.map(try dto(iterations: 3, workSeconds: 480)).isValid)
    }

    func test_fourTwentyMinuteTempoBlocks_areRejected() throws {
        // 80 hard minutes against the 25-minute cap.
        let result = WorkoutSpecMapper.map(try dto(iterations: 4, workSeconds: 1200))
        XCTAssertNil(result.spec)
        XCTAssertTrue(result.problems.contains { $0.contains("hard work totals 80 minutes") && $0.contains("25") }, "\(result.problems)")
    }

    func test_shortRepIntervals_useTheTwentyMinuteCap() throws {
        // 6 x 4 min = 24 hard minutes: fine as tempo, over the 20-minute interval cap.
        let result = WorkoutSpecMapper.map(try dto(iterations: 6, workSeconds: 240, recoverySeconds: 90))
        XCTAssertNil(result.spec)
        XCTAssertTrue(result.problems.contains { $0.contains("hard work totals 24 minutes") && $0.contains("20") }, "\(result.problems)")
    }

    func test_threeHourPlusSession_andTooShortSession_areRejected() throws {
        // warm-up 100 min + 4 x 10 min work + 4 x 2 min jog + cool-down 60 min = 208 min.
        let long = WorkoutSpecMapper.map(try dto(warmup: 6000, cooldown: 3600, iterations: 4, workSeconds: 600))
        XCTAssertTrue(long.problems.contains { $0.contains("total duration is 208 minutes") }, "\(long.problems)")
        // 5 + 1 x 3 + 2 + 5 = 15 min is the floor; 5 + 1 x 2 + 1 + 5 = 13 min is under it.
        let short = WorkoutSpecMapper.map(try dto(warmup: 300, cooldown: 300, iterations: 1, workSeconds: 120, recoverySeconds: 60))
        XCTAssertTrue(short.problems.contains { $0.contains("total duration is 13 minutes") }, "\(short.problems)")
    }

    func test_serviceRepairsThenFallsBack_forAnOverlongWorkout() async throws {
        func envelope(_ workout: String) -> String {
            #"{"schemaVersion":1,"workout":"# + workout + #","rationale":"Builds threshold.","effortHint":"Comfortably hard.","estimatedDistanceM":9000,"estimatedDurationSeconds":3000}"#
        }
        let tooMuch = envelope("""
        {"displayName":"Too much","location":"outdoor","warmup":null,"cooldown":null,
         "blocks":[{"iterations":4,"steps":[{"purpose":"work","step":{"name":"Tempo","goal":{"type":"time","seconds":1200},"target":null}}]}]}
        """)
        let ok = envelope("""
        {"displayName":"Tempo","location":"outdoor","warmup":null,"cooldown":null,
         "blocks":[{"iterations":2,"steps":[{"purpose":"work","step":{"name":"Tempo","goal":{"type":"time","seconds":600}, "target":null}},{"purpose":"recovery","step":{"name":"Jog","goal":{"type":"time","seconds":120},"target":null}}]}]}
        """)
        let client = ScriptedLLMClient(raw: [tooMuch, ok])
        let result = try await CoachService(client: client).generatedWorkout(snapshot: "{}", fallback: { nil })
        guard case .coach(_, let repaired) = result else { return XCTFail("expected repaired coach result, got \(result)") }
        XCTAssertTrue(repaired)
        XCTAssertTrue(client.calls[1].repair?.problems.contains { $0.contains("hard work totals 80 minutes") } ?? false)
    }
}

final class CoachConfigDrivenTests: XCTestCase {
    func test_temperature_followsTheSetting_withinContractBands() {
        // Default 0.4 -> structured 0.4, chat 0.7 (the contract's defaults).
        XCTAssertEqual(LLMConfig().structuredTemperature, 0.4, accuracy: 1e-9)
        XCTAssertEqual(LLMConfig().chatTemperature, 0.7, accuracy: 1e-9)
        // Structured stays in 0.2-0.4; chat tracks the slider (+0.3), capped at 1.
        XCTAssertEqual(LLMConfig(temperature: 0.0).structuredTemperature, 0.2, accuracy: 1e-9)
        XCTAssertEqual(LLMConfig(temperature: 0.9).structuredTemperature, 0.4, accuracy: 1e-9)
        XCTAssertEqual(LLMConfig(temperature: 0.1).chatTemperature, 0.4, accuracy: 1e-9)
        XCTAssertEqual(LLMConfig(temperature: 0.9).chatTemperature, 1.0, accuracy: 1e-9)
    }

    func test_temperature_reachesTheRequestBody() throws {
        let client = OpenAICompatibleClient(config: LLMConfig(baseURL: "https://x.ts.net/v1", modelName: "m", temperature: 0.2),
                                            apiKeyStorage: InMemoryAPIKeyStorage())
        func temperature(stream: Bool) throws -> Double {
            let request = try XCTUnwrap(client.buildChatRequest(messages: [ChatMessage(role: .user, content: "hi")], modelName: "m",
                                                                stream: stream, jsonMode: .promptOnly, schema: nil))
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: Any])
            return try XCTUnwrap(body["temperature"] as? Double)
        }
        XCTAssertEqual(try temperature(stream: false), 0.2, accuracy: 1e-9)
        XCTAssertEqual(try temperature(stream: true), 0.5, accuracy: 1e-9)
    }

    func test_tokenBudget_usesTheUsersWindowAndOutputReserve() {
        let budget = LLMConfig(contextWindowTokens: 8_192, maxOutputTokens: 1_024).tokenBudget
        XCTAssertEqual(budget.windowSize, 8_192)
        XCTAssertEqual(budget.reserve, 1_024 + 1_500)
        XCTAssertEqual(budget.usableWindow, 8_192 - 2_524)
    }

    @MainActor
    func test_container_buildsTheServiceWithTheConfiguredBudget_andSwapsServiceOnConfigChange() async {
        let deps = DependencyContainer.mock()
        let first = deps.coachService
        XCTAssertTrue(first === deps.coachService, "stable between changes")
        deps.applyCoachConfig(LLMConfig(baseURL: "https://x.ts.net/v1", modelName: "m", contextWindowTokens: 8_192, maxOutputTokens: 1_024))
        let second = deps.coachService
        XCTAssertFalse(first === second, "a config change must not leave callers on the old service")
        let budget = await second.budget
        XCTAssertEqual(budget.windowSize, 8_192)
    }
}
