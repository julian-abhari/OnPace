//
//  RealHealthDataSourceTests.swift
//  OnPaceTests
//
//  RealHealthDataSource over a fake HealthStoreReading. The HealthKit calls underneath
//  (HKHealthStoreReader) are device-only; these tests cover plan-day windows, unknown-vs-zero
//  semantics, mapping and pass-through. Interval instants are fixed ISO values, not computed.
//

import XCTest
@testable import OnPace

final class FakeHealthStoreReader: HealthStoreReading, @unchecked Sendable {
    struct SumCall: Equatable { let metric: HealthMetric; let interval: DateInterval; let source: String? }
    struct SampleCall: Equatable { let metric: HealthMetric; let interval: DateInterval }
    
    private let lock = NSLock()
    var isHealthDataAvailable = true
    var requestShouldThrow = false
    var requestStatus: HealthRequestStatus = .unknown
    var workouts: [RawWorkout] = []
    var sums: [HealthMetric: Double] = [:]          // missing => nil (no data)
    var samples: [HealthMetric: [RawQuantitySample]] = [:]
    var workoutChangesResult = HealthChanges<RawWorkout>()
    var quantityChangesResult: [HealthMetric: HealthChanges<RawQuantitySample>] = [:]
    var readsThrow = false
    
    private(set) var authorizationRequests = 0
    private(set) var workoutCalls: [(from: Date, limit: Int)] = []
    private(set) var sumCalls: [SumCall] = []
    private(set) var sampleCalls: [SampleCall] = []
    private(set) var anchorsSeen: [Data?] = []
    
    struct ReadFailure: Error {}
    
    func requestReadAuthorization() async throws {
        lock.lock(); authorizationRequests += 1; lock.unlock()
        if requestShouldThrow { throw ReadFailure() }
    }
    func authorizationRequestStatus() async -> HealthRequestStatus { requestStatus }
    func runningWorkouts(from start: Date, limit: Int) async throws -> [RawWorkout] {
        lock.lock(); workoutCalls.append((start, limit)); lock.unlock()
        if readsThrow { throw ReadFailure() }
        return workouts
    }
    func cumulativeSum(_ metric: HealthMetric, in interval: DateInterval, sourceBundleID: String?) async throws -> Double? {
        lock.lock(); sumCalls.append(SumCall(metric: metric, interval: interval, source: sourceBundleID)); lock.unlock()
        if readsThrow { throw ReadFailure() }
        return sums[metric]
    }
    func quantitySamples(_ metric: HealthMetric, in interval: DateInterval) async throws -> [RawQuantitySample] {
        lock.lock(); sampleCalls.append(SampleCall(metric: metric, interval: interval)); lock.unlock()
        if readsThrow { throw ReadFailure() }
        return samples[metric] ?? []
    }
    func runningWorkoutChanges(since anchor: Data?) async throws -> HealthChanges<RawWorkout> {
        lock.lock(); anchorsSeen.append(anchor); lock.unlock()
        if readsThrow { throw ReadFailure() }
        return workoutChangesResult
    }
    func quantityChanges(_ metric: HealthMetric, since anchor: Data?) async throws -> HealthChanges<RawQuantitySample> {
        lock.lock(); anchorsSeen.append(anchor); lock.unlock()
        if readsThrow { throw ReadFailure() }
        return quantityChangesResult[metric] ?? HealthChanges()
    }
}

func isoDate(_ s: String) -> Date {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: s)!
}

final class RealHealthDataSourceTests: XCTestCase {
    
    private let chicago = "America/Chicago"
    private func make(_ reader: FakeHealthStoreReader, tz: String = "America/Chicago") -> RealHealthDataSource {
        RealHealthDataSource(reader: reader, planTimeZoneIdentifier: tz)
    }
    
    private func raw(_ n: Int, distance: Double?, indoor: Bool? = nil, start: String = "2024-03-05T14:00:00Z") -> RawWorkout {
        RawWorkout(uuid: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(n)")!,
                   startDate: isoDate(start), endDate: isoDate(start).addingTimeInterval(1800),
                   durationSeconds: 1800, distanceMeters: distance, avgHeartRateBPM: 150,
                   activeEnergyKcal: 320, sourceBundleID: "com.apple.health.watch", isIndoor: indoor)
    }
    
    // MARK: - Authorization
    
    func testUnavailable_statusUnavailable_requestFails_noPrompt() async {
        let reader = FakeHealthStoreReader()
        reader.isHealthDataAvailable = false
        let source = make(reader)
        XCTAssertEqual(source.authorizationStatus, .unavailable)
        let ok = await source.requestAuthorization()
        XCTAssertFalse(ok)
        XCTAssertEqual(reader.authorizationRequests, 0)
        XCTAssertEqual(source.authorizationStatus, .unavailable)
    }
    
    func testRequest_success_isAuthorizedOrUnknown_neverDenied() async {
        let reader = FakeHealthStoreReader()
        let source = make(reader)
        XCTAssertEqual(source.authorizationStatus, .notDetermined)
        let ok = await source.requestAuthorization()
        XCTAssertTrue(ok)
        XCTAssertEqual(reader.authorizationRequests, 1)
        XCTAssertEqual(source.authorizationStatus, .authorizedOrUnknown)
        // Empty reads afterwards do not change the status: no data is "unknown", not "denied".
        let workouts = try? await source.queryWorkouts(after: .distantPast, limit: 10)
        XCTAssertEqual(workouts?.count, 0)
        XCTAssertEqual(source.authorizationStatus, .authorizedOrUnknown)
    }
    
    func testRequest_failure_leavesNotDetermined() async {
        let reader = FakeHealthStoreReader()
        reader.requestShouldThrow = true
        let source = make(reader)
        let ok = await source.requestAuthorization()
        XCTAssertFalse(ok)
        XCTAssertEqual(source.authorizationStatus, .notDetermined)
    }
    
    func testRefreshStatus_mapsRequestStatus() async {
        let reader = FakeHealthStoreReader()
        let source = make(reader)
        reader.requestStatus = .unnecessary
        await source.refreshAuthorizationStatus()
        XCTAssertEqual(source.authorizationStatus, .authorizedOrUnknown)
        reader.requestStatus = .unknown
        await source.refreshAuthorizationStatus()
        XCTAssertEqual(source.authorizationStatus, .authorizedOrUnknown, "unknown leaves status alone")
        reader.requestStatus = .shouldRequest
        await source.refreshAuthorizationStatus()
        XCTAssertEqual(source.authorizationStatus, .notDetermined)
    }
    
    #if canImport(HealthKit)
    func testReadTypes_areExactlyTheReadOnlySet() {
        XCTAssertEqual(Set(HKHealthStoreReader.readTypes.map(\.identifier)), [
            "HKWorkoutTypeIdentifier",
            "HKQuantityTypeIdentifierDistanceWalkingRunning",
            "HKQuantityTypeIdentifierHeartRate",
            "HKQuantityTypeIdentifierActiveEnergyBurned",
            "HKQuantityTypeIdentifierBasalEnergyBurned",
            "HKQuantityTypeIdentifierDietaryEnergyConsumed",
            "HKQuantityTypeIdentifierBodyMass",
        ])
    }
    #endif
    
    // MARK: - Workouts
    
    func testQueryWorkouts_mapsFields_dropsRunsWithoutDistance() async throws {
        let reader = FakeHealthStoreReader()
        reader.workouts = [
            raw(1, distance: 8046.7, indoor: true),
            raw(2, distance: nil),
            raw(3, distance: 0),
            raw(4, distance: 5000, indoor: nil),
        ]
        let after = isoDate("2024-03-01T00:00:00Z")
        let result = try await make(reader).queryWorkouts(after: after, limit: 25)
        
        XCTAssertEqual(reader.workoutCalls.count, 1)
        XCTAssertEqual(reader.workoutCalls[0].from, after)
        XCTAssertEqual(reader.workoutCalls[0].limit, 25)
        XCTAssertEqual(result.map(\.id.uuidString), [
            "00000000-0000-0000-0000-000000000001", "00000000-0000-0000-0000-000000000004"
        ])
        XCTAssertEqual(result[0].distanceMeters, 8046.7)
        XCTAssertEqual(result[0].durationSeconds, 1800)
        XCTAssertEqual(result[0].avgHeartRate, 150)
        XCTAssertEqual(result[0].activeEnergyKcal, 320)
        XCTAssertEqual(result[0].sourceBundleID, "com.apple.health.watch")
        XCTAssertTrue(result[0].isIndoor)
        XCTAssertFalse(result[1].isIndoor, "unknown indoor metadata is treated as outdoor, not guessed indoor")
    }
    
    func testQueryWorkouts_excludesWorkoutsAtOrBeforeAfter() async throws {
        let reader = FakeHealthStoreReader()
        reader.workouts = [raw(1, distance: 5000, start: "2024-03-05T14:00:00Z")]
        let result = try await make(reader).queryWorkouts(after: isoDate("2024-03-05T14:00:00Z"), limit: 10)
        XCTAssertTrue(result.isEmpty)
    }
    
    func testQueryWorkouts_readFailurePropagates_notEmpty() async {
        let reader = FakeHealthStoreReader()
        reader.readsThrow = true
        do {
            _ = try await make(reader).queryWorkouts(after: .distantPast, limit: 10)
            XCTFail("expected throw")
        } catch {
            XCTAssertTrue(error is FakeHealthStoreReader.ReadFailure)
        }
    }
    
    func testWorkoutChanges_mapsAddedKeepsDeletionsAndAnchor() async throws {
        let reader = FakeHealthStoreReader()
        let deleted = UUID()
        reader.workoutChangesResult = HealthChanges(
            added: [raw(1, distance: 5000), raw(2, distance: nil)],
            deletedUUIDs: [deleted],
            newAnchor: Data([1, 2, 3])
        )
        let changes = try await make(reader).workoutChanges(since: Data([9]))
        XCTAssertEqual(reader.anchorsSeen, [Data([9])])
        XCTAssertEqual(changes.added.map(\.distanceMeters), [5000])
        XCTAssertEqual(changes.deletedUUIDs, [deleted])
        XCTAssertEqual(changes.newAnchor, Data([1, 2, 3]))
    }
    
    // MARK: - Energy
    
    func testQueryEnergy_chicagoDstDay_is23HourPlanDayInterval() async throws {
        let reader = FakeHealthStoreReader()
        reader.sums = [.activeEnergy: 450.5, .basalEnergy: 1600.25]
        // 2024-03-10 15:00 CDT (spring-forward day in Chicago).
        let summary = try await make(reader).queryEnergy(for: isoDate("2024-03-10T20:00:00Z"), sourceBundleID: "com.apple.health.watch")
        
        XCTAssertEqual(summary.activeKcal, 450.5)
        XCTAssertEqual(summary.basalKcal, 1600.25)
        let expected = DateInterval(start: isoDate("2024-03-10T06:00:00Z"), end: isoDate("2024-03-11T05:00:00Z"))
        XCTAssertEqual(expected.duration, 23 * 3600)
        XCTAssertEqual(Set(reader.sumCalls.map(\.metric)), [.activeEnergy, .basalEnergy])
        XCTAssertTrue(reader.sumCalls.allSatisfy { $0.interval == expected })
        XCTAssertTrue(reader.sumCalls.allSatisfy { $0.source == "com.apple.health.watch" })
    }
    
    func testQueryEnergy_aucklandFallBackDay_is25HourPlanDayInterval() async throws {
        let reader = FakeHealthStoreReader()
        reader.sums = [.activeEnergy: 100, .basalEnergy: 1500]
        // 2024-04-07 Auckland: NZDT (+13) ends at 03:00 local, day is 25 h.
        _ = try await make(reader, tz: "Pacific/Auckland").queryEnergy(for: isoDate("2024-04-06T11:00:00Z"), sourceBundleID: nil)
        let expected = DateInterval(start: isoDate("2024-04-06T11:00:00Z"), end: isoDate("2024-04-07T12:00:00Z"))
        XCTAssertEqual(expected.duration, 25 * 3600)
        XCTAssertTrue(reader.sumCalls.allSatisfy { $0.interval == expected })
    }
    
    func testQueryEnergy_eveningRunInChicago_belongsToThatChicagoDay() async throws {
        let reader = FakeHealthStoreReader()
        reader.sums = [.activeEnergy: 1, .basalEnergy: 1]
        // 22:30 CDT on 2024-06-01 is 03:30Z on 06-02; must still be the 06-01 plan day.
        _ = try await make(reader).queryEnergy(for: isoDate("2024-06-02T03:30:00Z"), sourceBundleID: nil)
        XCTAssertEqual(reader.sumCalls.first?.interval,
                       DateInterval(start: isoDate("2024-06-01T05:00:00Z"), end: isoDate("2024-06-02T05:00:00Z")))
    }
    
    func testQueryEnergy_missingEitherSide_isNoData_neverZero() async {
        for sums in [[HealthMetric.activeEnergy: 400.0], [HealthMetric.basalEnergy: 1500.0], [:]] {
            let reader = FakeHealthStoreReader()
            reader.sums = sums
            do {
                _ = try await make(reader).queryEnergy(for: isoDate("2024-06-01T18:00:00Z"), sourceBundleID: nil)
                XCTFail("expected noData for \(sums)")
            } catch {
                XCTAssertEqual(error as? HealthReadError, .noData)
            }
        }
    }
    
    func testQueryEnergy_readFailurePropagates() async {
        let reader = FakeHealthStoreReader()
        reader.readsThrow = true
        do {
            _ = try await make(reader).queryEnergy(for: isoDate("2024-06-01T18:00:00Z"), sourceBundleID: nil)
            XCTFail("expected throw")
        } catch {
            XCTAssertTrue(error is FakeHealthStoreReader.ReadFailure)
        }
    }
    
    func testBasalSamples_returnsSingleDedupedTotal_orEmpty() async {
        let reader = FakeHealthStoreReader()
        let from = isoDate("2024-06-01T05:00:00Z"), to = isoDate("2024-06-01T17:00:00Z")
        reader.sums = [.basalEnergy: 812.5]
        let source = make(reader)
        let samples = await source.queryBasalEnergySamples(from: from, to: to)
        XCTAssertEqual(samples.count, 1)
        XCTAssertEqual(samples[0].kcal, 812.5)
        XCTAssertEqual(samples[0].date, from)
        XCTAssertEqual(reader.sumCalls.last, .init(metric: .basalEnergy, interval: DateInterval(start: from, end: to), source: nil))
        
        reader.sums = [:]
        let none = await source.queryBasalEnergySamples(from: from, to: to)
        XCTAssertTrue(none.isEmpty, "no basal data is unknown, not a 0 sample")
        
        let reversed = await source.queryBasalEnergySamples(from: to, to: from)
        XCTAssertTrue(reversed.isEmpty)
        
        reader.readsThrow = true
        let failed = await source.queryBasalEnergySamples(from: from, to: to)
        XCTAssertTrue(failed.isEmpty)
    }
    
    // MARK: - Dietary
    
    private func food(_ kcal: Double, _ source: String?, _ n: Int) -> RawQuantitySample {
        RawQuantitySample(uuid: UUID(uuidString: "10000000-0000-0000-0000-00000000000\(n)")!,
                          startDate: isoDate("2024-06-01T17:00:00Z"), endDate: isoDate("2024-06-01T17:00:00Z"),
                          value: kcal, sourceBundleID: source)
    }
    
    func testDietary_groupsBySource_withEntryCounts() async {
        let reader = FakeHealthStoreReader()
        reader.samples[.dietaryEnergy] = [
            food(500, "com.myfitnesspal", 1), food(300.5, "com.myfitnesspal", 2),
            food(250, "com.lose.it", 3), food(100, nil, 4),
        ]
        let result = await make(reader).queryDietaryEnergyBySource(for: isoDate("2024-06-01T18:00:00Z"))
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result["com.myfitnesspal"]?.kcal, 800.5)
        XCTAssertEqual(result["com.myfitnesspal"]?.count, 2)
        XCTAssertEqual(result["com.lose.it"]?.kcal, 250)
        XCTAssertEqual(result["com.lose.it"]?.count, 1)
        XCTAssertEqual(result["unknown.source"]?.kcal, 100)
        XCTAssertEqual(reader.sampleCalls.first?.interval,
                       DateInterval(start: isoDate("2024-06-01T05:00:00Z"), end: isoDate("2024-06-02T05:00:00Z")))
    }
    
    func testDietary_noEntriesOrFailure_isEmpty_notZero() async {
        let reader = FakeHealthStoreReader()
        let source = make(reader)
        let none = await source.queryDietaryEnergyBySource(for: isoDate("2024-06-01T18:00:00Z"))
        XCTAssertTrue(none.isEmpty)
        reader.readsThrow = true
        let failed = await source.queryDietaryEnergyBySource(for: isoDate("2024-06-01T18:00:00Z"))
        XCTAssertTrue(failed.isEmpty)
    }
    
    // MARK: - Weight
    
    private func mass(_ kg: Double, _ iso: String, _ n: Int, source: String? = "com.apple.Health") -> RawQuantitySample {
        RawQuantitySample(uuid: UUID(uuidString: "20000000-0000-0000-0000-00000000000\(n)")!,
                          startDate: isoDate(iso), endDate: isoDate(iso), value: kg, sourceBundleID: source)
    }
    
    func testQueryWeight_latestSampleWithin30PlanDays() async throws {
        let reader = FakeHealthStoreReader()
        reader.samples[.bodyMass] = [
            mass(70.4, "2024-05-20T13:00:00Z", 1),
            mass(69.8, "2024-05-31T13:00:00Z", 2),
            mass(70.0, "2024-05-25T13:00:00Z", 3),
        ]
        let sample = try await make(reader).queryWeight(around: isoDate("2024-06-01T18:00:00Z"))
        XCTAssertEqual(sample?.kg, 69.8)
        XCTAssertEqual(sample?.date, isoDate("2024-05-31T13:00:00Z"))
        XCTAssertEqual(sample?.hkUUID?.uuidString, "20000000-0000-0000-0000-000000000002")
        XCTAssertEqual(sample?.sourceBundleID, "com.apple.Health")
        // 30 plan days before Jun 1 (Chicago midnight, CDT) through the start of Jun 2.
        XCTAssertEqual(reader.sampleCalls.first?.interval,
                       DateInterval(start: isoDate("2024-05-02T05:00:00Z"), end: isoDate("2024-06-02T05:00:00Z")))
    }
    
    func testQueryWeight_none_isNil() async throws {
        let sample = try await make(FakeHealthStoreReader()).queryWeight(around: isoDate("2024-06-01T18:00:00Z"))
        XCTAssertNil(sample)
    }
    
    func testQueryWeightSamples_mapsAndFailsToEmpty() async {
        let reader = FakeHealthStoreReader()
        reader.samples[.bodyMass] = [mass(70.0, "2024-05-30T13:00:00Z", 1), mass(69.9, "2024-05-31T13:00:00Z", 2)]
        let source = make(reader)
        let range = isoDate("2024-05-26T05:00:00Z")...isoDate("2024-06-02T05:00:00Z")
        let samples = await source.queryWeightSamples(in: range)
        XCTAssertEqual(samples.map(\.kg), [70.0, 69.9])
        XCTAssertEqual(reader.sampleCalls.last, .init(metric: .bodyMass, interval: DateInterval(start: range.lowerBound, end: range.upperBound)))
        
        reader.readsThrow = true
        let failed = await source.queryWeightSamples(in: range)
        XCTAssertTrue(failed.isEmpty)
    }
    
    func testBodyMassChanges_mapsAddedDeletionsAnchor() async throws {
        let reader = FakeHealthStoreReader()
        let deleted = UUID()
        reader.quantityChangesResult[.bodyMass] = HealthChanges(
            added: [mass(70.1, "2024-05-30T13:00:00Z", 1)], deletedUUIDs: [deleted], newAnchor: Data([7]))
        let changes = try await make(reader).bodyMassChanges(since: nil)
        XCTAssertEqual(changes.added.map(\.kg), [70.1])
        XCTAssertEqual(changes.added.first?.hkUUID?.uuidString, "20000000-0000-0000-0000-000000000001")
        XCTAssertEqual(changes.deletedUUIDs, [deleted])
        XCTAssertEqual(changes.newAnchor, Data([7]))
        XCTAssertEqual(reader.anchorsSeen.count, 1)
        XCTAssertNil(reader.anchorsSeen[0])
    }
}
