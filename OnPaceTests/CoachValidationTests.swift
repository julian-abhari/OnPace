//
//  CoachValidationTests.swift
//  OnPaceTests
//
//  Hard rule 1 on the live path: the container's `CoachService` validates every coach operation with the real
//  `PlanValidator` (through `AdjustmentGate`) over a plan snapshot and context built fresh for each call.
//  Plan: AdjustmentFixtures (a clean 8-week plan); today Mon 2026-12-21 = week index 2, refs "W3-D1".."W3-D4":
//  Mon easy 5 km, Wed tempo 6 km, Fri easy 5 km, Sun long 9 km.
//

import XCTest
import SwiftData
@testable import OnPace

@MainActor
final class CoachValidationTests: XCTestCase {
    private var container: ModelContainer!
    private var deps: DependencyContainer!
    private let today = AdjustmentFixtures.today

    override func setUp() async throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
        _ = AdjustmentFixtures.materialize(AdjustmentFixtures.layout(), in: container.mainContext)
        try container.mainContext.save()
        deps = DependencyContainer.mock()
        let clock = MockClock(referenceDate: today.date.addingTimeInterval(9 * 3600))
        deps.clock = clock
        deps.missDetector = MissDetector(clock: clock, planTimeZoneIdentifier: AdjustmentFixtures.tz)
        deps.modelContainer = container
    }

    private func proposal(_ operations: String) -> String {
        """
        {"schemaVersion":1,"headline":"Ease Friday","rationale":"A lighter day protects the long run.",
         "operations":[\(operations)],"safetyFlags":["none"],"followUpQuestion":null}
        """
    }

    private let legal = #"{"op":"scaleDistance","ref":"W3-D3","factor":0.85}"#      // Friday 5,000 m -> 4,250 m (-15%)
    private let tooBig = #"{"op":"scaleDistance","ref":"W3-D3","factor":1.3}"#      // +30% on one run (G10 caps +-20%)

    private func ask(_ raw: [String], file: StaticString = #filePath, line: UInt = #line) async throws -> (CoachResult<CoachProposal>, ScriptedLLMClient) {
        let client = ScriptedLLMClient(raw: raw)
        deps.llmClient = client
        let env = CoachContextLoader(context: container.mainContext, clock: deps.clock, missDetector: deps.missDetector).environment()
        XCTAssertNotNil(env, file: file, line: line)
        let result = try await deps.coachService.adjustmentProposal(
            snapshot: "{}", env: env ?? ProposalEnvironment(refs: [:], today: today), fallback: { nil })
        return (result, client)
    }

    func test_liveService_hasAValidatorOverTheStoredPlan() {
        XCTAssertNotNil(deps.makeCoachValidator())
    }

    func test_noModelContainer_noValidator_soOperationsAreNeverShown() async throws {
        deps.modelContainer = nil
        XCTAssertNil(deps.makeCoachValidator())
        let (result, _) = try await ask([proposal(legal)])
        guard case .unavailable(let reason) = result else { return XCTFail("expected unavailable, got \(result)") }
        XCTAssertEqual(reason, .validatorUnavailable)
    }

    func test_legalOperation_passesTheRealValidator() async throws {
        let (result, client) = try await ask([proposal(legal)])
        guard case .coach(let p, let repaired) = result else { return XCTFail("expected coach, got \(result)") }
        XCTAssertFalse(repaired)
        XCTAssertEqual(p.operations.count, 1)
        XCTAssertEqual(client.calls.count, 1)
    }

    func test_perRunIncreaseOver20Percent_isRejected_thenRepairedOnceThenFallsBack() async throws {
        let (result, client) = try await ask([proposal(tooBig), proposal(tooBig)])
        guard case .unavailable(.invalidOutput(let problems)) = result else { return XCTFail("expected invalid output, got \(result)") }
        XCTAssertFalse(problems.isEmpty)
        XCTAssertEqual(client.calls.count, 2, "exactly one repair attempt")
        XCTAssertFalse(client.calls[1].repair?.problems.isEmpty ?? true, "the violation text is fed back to the model")
    }

    func test_violationIsFixedByTheRepairTurn() async throws {
        let (result, client) = try await ask([proposal(tooBig), proposal(legal)])
        guard case .coach(_, let repaired) = result else { return XCTFail("expected coach, got \(result)") }
        XCTAssertTrue(repaired)
        XCTAssertEqual(client.calls.count, 2)
    }

    func test_pastDatedOperation_isNeverAccepted() async throws {
        let past = #"{"op":"moveRun","ref":"W3-D3","toDate":"2026-12-19"}"#
        let (result, client) = try await ask([proposal(past), proposal(past)])
        guard case .unavailable(.invalidOutput(let problems)) = result else { return XCTFail("a past-dated move must not reach the user, got \(result)") }
        XCTAssertFalse(problems.isEmpty)
        XCTAssertEqual(client.calls.count, 2)
    }

    func test_validatorIsBuiltFreshPerCall_afterThePlanChanges() async throws {
        // First call: legal. Then Friday's run is completed; the SAME operation must now be refused.
        let (first, _) = try await ask([proposal(legal)])
        guard case .coach = first else { return XCTFail("expected coach, got \(first)") }

        let plan = try XCTUnwrap(try container.mainContext.fetch(FetchDescriptor<TrainingPlan>()).first)
        let friday = try XCTUnwrap(plan.allWorkouts.first { CalendarDay(date: $0.date, timeZoneIdentifier: plan.timeZoneIdentifier) == today.dayOffset(4) })
        friday.status = .completed
        try container.mainContext.save()

        let (second, _) = try await ask([proposal(legal), proposal(legal)])
        guard case .unavailable(.invalidOutput(let problems)) = second else { return XCTFail("a completed workout cannot be edited; a stale validator would have accepted it, got \(second)") }
        XCTAssertTrue(problems.contains { $0.lowercased().contains("completed") || $0.lowercased().contains("past") }, "\(problems)")
    }

    func test_fuelFlagFromEnergyData_reachesTheValidator() async throws {
        // 7 logged days, burned 2,600 vs eaten 1,500: deficit 1,100/day (> 500) and below basal 1,700.
        let up = proposal(#"{"op":"scaleDistance","ref":"W3-D1","factor":1.05}"#)
        let (before, _) = try await ask([up])
        guard case .coach = before else { return XCTFail("a +5% on Monday's easy run is legal without the fuel flag, got \(before)") }

        for offset in 0..<7 {
            container.mainContext.insert(EnergyDay(date: today.dayOffset(-offset).date, activeKcal: 900, basalKcal: 1_700, intakeKcal: 1_500, intakeEntryCount: 3))
        }
        try container.mainContext.save()
        let (after, _) = try await ask([up, up])
        guard case .unavailable(.invalidOutput(let problems)) = after else { return XCTFail("fuel flag active: increases must be refused, got \(after)") }
        XCTAssertTrue(problems.contains { $0.lowercased().contains("fuel") }, "\(problems)")
    }
}
