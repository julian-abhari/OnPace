//
//  PaceZonesTests.swift
//  OnPaceTests
//
//  TRAINING_TEMPLATES.md §3. Expected numbers are hand-computed from the spec multipliers
//  (T = 300 s/km makes every zone edge a whole number) and written as literals.
//

import XCTest
@testable import OnPace

final class PaceZonesTests: XCTestCase {

    private let zone = "America/Los_Angeles"

    private func day(_ month: Int, _ day: Int) -> CalendarDay {
        CalendarDay(year: 2026, month: month, day: day, timeZoneIdentifier: zone)
    }

    /// Zones for T = 300 s/km:
    /// repetition 264-279, interval 282-291, tempo 297-309, half 309-318, marathon 324-336, easy 345-390.
    private var zones: PaceZones {
        PaceZones(thresholdPace: ThresholdPace(secPerKm: 300, confidence: .high))
    }

    // MARK: Threshold pace sources

    func test_thresholdFrom10K_is102Percent() {
        XCTAssertEqual(ThresholdPace.from10K(pace10K: 300)?.secPerKm ?? 0, 306, accuracy: 1e-9)
        XCTAssertEqual(ThresholdPace.from10K(pace10K: 300)?.confidence, .high)
    }

    func test_thresholdFrom5K_is106Percent() {
        XCTAssertEqual(ThresholdPace.from5K(pace5K: 270)?.secPerKm ?? 0, 286.2, accuracy: 1e-9)
    }

    func test_thresholdFromHalf_is96Percent() {
        XCTAssertEqual(ThresholdPace.fromHalf(paceHalf: 312.5)?.secPerKm ?? 0, 300, accuracy: 1e-9)
    }

    func test_thresholdFromEasyPace_isEasyOver118_lowConfidence() {
        let t = ThresholdPace.fromEasyPace(easyPaceSecPerKm: 354)
        XCTAssertEqual(t?.secPerKm ?? 0, 300, accuracy: 1e-9)
        XCTAssertEqual(t?.confidence, .low)
    }

    func test_nonPositiveOrNonFinitePacesGiveNoEstimate() {
        XCTAssertNil(ThresholdPace.from10K(pace10K: 0))
        XCTAssertNil(ThresholdPace.from5K(pace5K: -5))
        XCTAssertNil(ThresholdPace.fromHalf(paceHalf: .nan))
        XCTAssertNil(ThresholdPace.fromEasyPace(easyPaceSecPerKm: .infinity))
        XCTAssertNil(ThresholdPace.fromEffort(distanceMeters: 0, timeSeconds: 1500))
        XCTAssertNil(ThresholdPace.fromEffort(distanceMeters: 5_000, timeSeconds: 0))
    }

    func test_fromEffort_usesTheSourceMultiplierForStandardDistances() {
        // 5K in 25:00 = 300 s/km x 1.06 = 318. 10K in 50:00 = 300 x 1.02 = 306. Half in 1:45:00 = 298.61 x 0.96 = 286.67.
        XCTAssertEqual(ThresholdPace.fromEffort(distanceMeters: 5_000, timeSeconds: 1500)?.secPerKm ?? 0, 318, accuracy: 0.01)
        XCTAssertEqual(ThresholdPace.fromEffort(distanceMeters: 10_000, timeSeconds: 3000)?.secPerKm ?? 0, 306, accuracy: 0.01)
        XCTAssertEqual(ThresholdPace.fromEffort(distanceMeters: 21_097.5, timeSeconds: 6300)?.secPerKm ?? 0, 286.67, accuracy: 0.01)
    }

    func test_fromEffort_convertsOtherDistancesToA10KWithRiegelFirst() {
        // 8 km in 40:00 -> 10K time 3040.4 s (Riegel 1.06) -> pace 304.04 -> x 1.02 = 310.12
        XCTAssertEqual(ThresholdPace.fromEffort(distanceMeters: 8_000, timeSeconds: 2400)?.secPerKm ?? 0, 310.12, accuracy: 0.01)
    }

    // MARK: Equivalent efforts

    func test_equivalentEfforts_emptyGivesNilInsteadOfCrashing() {
        XCTAssertNil(ThresholdPace.fromEquivalentEfforts([]))
        XCTAssertNil(ThresholdPace.fromEquivalentEfforts([.init(paceSecPerKm: 0, source: .tempo, date: day(2, 1))]))
    }

    func test_equivalentEfforts_medianOfTheLastThreeAdjustedBySource() {
        // tempo 300 -> 300; 10K pace 295 x 1.02 = 300.9; 5K pace 283 x 1.06 = 299.98. Median = 300.
        // A fourth, older effort (tempo at 400) is outside "last 3" and must not matter.
        let efforts: [ThresholdPace.EquivalentEffort] = [
            .init(paceSecPerKm: 400, source: .tempo, date: day(1, 5)),
            .init(paceSecPerKm: 300, source: .tempo, date: day(2, 20)),
            .init(paceSecPerKm: 295, source: .tenK, date: day(2, 10)),
            .init(paceSecPerKm: 283, source: .fiveK, date: day(2, 1)),
        ]
        let t = ThresholdPace.fromEquivalentEfforts(efforts)
        XCTAssertEqual(t?.secPerKm ?? 0, 300, accuracy: 1e-9)
        XCTAssertEqual(t?.confidence, .high)
    }

    func test_equivalentEfforts_fewerThanThreeIsMediumConfidence_andTwoAverages() {
        let one = ThresholdPace.fromEquivalentEfforts([.init(paceSecPerKm: 310, source: .tempo, date: day(2, 1))])
        XCTAssertEqual(one?.secPerKm ?? 0, 310, accuracy: 1e-9)
        XCTAssertEqual(one?.confidence, .medium)
        let two = ThresholdPace.fromEquivalentEfforts([
            .init(paceSecPerKm: 300, source: .tempo, date: day(2, 1)),
            .init(paceSecPerKm: 310, source: .tempo, date: day(2, 2)),
        ])
        XCTAssertEqual(two?.secPerKm ?? 0, 305, accuracy: 1e-9)
    }

    // MARK: Zone edges (T = 300)

    func test_zoneEdges() {
        let z = zones
        XCTAssertEqual(z.easyFastSecPerKm, 345, accuracy: 1e-9)
        XCTAssertEqual(z.easySlowSecPerKm, 390, accuracy: 1e-9)
        XCTAssertEqual(z.marathonFastSecPerKm, 324, accuracy: 1e-9)
        XCTAssertEqual(z.marathonSlowSecPerKm, 336, accuracy: 1e-9)
        XCTAssertEqual(z.halfMarathonFastSecPerKm, 309, accuracy: 1e-9)
        XCTAssertEqual(z.halfMarathonSlowSecPerKm, 318, accuracy: 1e-9)
        XCTAssertEqual(z.tempoFastSecPerKm, 297, accuracy: 1e-9)
        XCTAssertEqual(z.tempoSlowSecPerKm, 309, accuracy: 1e-9)
        XCTAssertEqual(z.intervalFastSecPerKm, 282, accuracy: 1e-9)
        XCTAssertEqual(z.intervalSlowSecPerKm, 291, accuracy: 1e-9)
        XCTAssertEqual(z.repetitionFastSecPerKm, 264, accuracy: 1e-9)
        XCTAssertEqual(z.repetitionSlowSecPerKm, 279, accuracy: 1e-9)
    }

    func test_fastEdgeIsAlwaysFasterThanSlowEdge() {
        let z = PaceZones(thresholdPace: ThresholdPace(secPerKm: 337.5, confidence: .low))
        XCTAssertLessThan(z.easyFastSecPerKm, z.easySlowSecPerKm)
        XCTAssertLessThan(z.tempoFastSecPerKm, z.tempoSlowSecPerKm)
        XCTAssertLessThan(z.repetitionFastSecPerKm, z.repetitionSlowSecPerKm)
    }

    func test_paceRange_matchesEdges_andUnknownHasNone() {
        XCTAssertEqual(zones.paceRange(for: .tempo), 297...309)
        XCTAssertEqual(zones.paceRange(for: .easy), 345...390)
        XCTAssertNil(zones.paceRange(for: .unknown))
    }

    // MARK: Classification

    func test_classify_insideEachZone() {
        let z = zones
        XCTAssertEqual(z.classify(paceSecPerKm: 270), .repetition)
        XCTAssertEqual(z.classify(paceSecPerKm: 285), .interval)
        XCTAssertEqual(z.classify(paceSecPerKm: 300), .tempo)
        XCTAssertEqual(z.classify(paceSecPerKm: 313), .halfMarathonPace)
        XCTAssertEqual(z.classify(paceSecPerKm: 330), .marathonPace)
        XCTAssertEqual(z.classify(paceSecPerKm: 360), .easy)
    }

    func test_classify_sharedEdgeBetweenTempoAndHalfGoesToTheFasterZone() {
        XCTAssertEqual(zones.classify(paceSecPerKm: 309), .tempo)
        XCTAssertEqual(zones.classify(paceSecPerKm: 309.01), .halfMarathonPace)
    }

    func test_classify_gapsGoToTheNearestZone_tiesToTheFasterZone() {
        let z = zones
        XCTAssertEqual(z.classify(paceSecPerKm: 320), .halfMarathonPace)   // half ends 318 (2 away), marathon starts 324 (4 away)
        XCTAssertEqual(z.classify(paceSecPerKm: 322), .marathonPace)       // 4 vs 2
        XCTAssertEqual(z.classify(paceSecPerKm: 321), .halfMarathonPace)   // 3 vs 3 -> faster
        XCTAssertEqual(z.classify(paceSecPerKm: 340), .marathonPace)       // marathon ends 336 (4), easy starts 345 (5)
        XCTAssertEqual(z.classify(paceSecPerKm: 295), .tempo)              // interval ends 291 (4), tempo starts 297 (2)
        XCTAssertEqual(z.classify(paceSecPerKm: 280.5), .repetition)       // 1.5 vs 1.5 -> faster
    }

    func test_classify_slowerThanEasyIsStillEasy_fasterThanStridesIsUnknown() {
        XCTAssertEqual(zones.classify(paceSecPerKm: 600), .easy)
        XCTAssertEqual(zones.classify(paceSecPerKm: 263.9), .unknown)
    }

    func test_classify_invalidInputIsUnknownNotACrash() {
        XCTAssertEqual(zones.classify(paceSecPerKm: 0), .unknown)
        XCTAssertEqual(zones.classify(paceSecPerKm: -300), .unknown)
        XCTAssertEqual(zones.classify(paceSecPerKm: .nan), .unknown)
        XCTAssertEqual(zones.classify(paceSecPerKm: .infinity), .unknown)
        let broken = PaceZones(thresholdPace: ThresholdPace(secPerKm: 0, confidence: .low))
        XCTAssertEqual(broken.classify(paceSecPerKm: 300), .unknown)
    }

    func test_containsHelpers_useEachZonesOwnRange() {
        let z = zones
        XCTAssertTrue(z.isTempo(paceSecPerKm: 309))
        XCTAssertTrue(z.isHalfMarathonPace(paceSecPerKm: 309))
        XCTAssertFalse(z.isTempo(paceSecPerKm: 310))
        XCTAssertTrue(z.isEasy(paceSecPerKm: 390))
        XCTAssertFalse(z.isEasy(paceSecPerKm: 391))
        XCTAssertTrue(z.isInterval(paceSecPerKm: 282))
        XCTAssertTrue(z.isMarathonPace(paceSecPerKm: 330))
    }

    // MARK: Real-world check

    func test_fiveKRunnerAt25Minutes() throws {
        // 5K in 25:00 = 300 s/km -> T = 318. Tempo 314.8-327.5, easy 365.7-413.4, strides 279.8-295.7.
        let t = try XCTUnwrap(ThresholdPace.fromEffort(distanceMeters: 5_000, timeSeconds: 1500))
        let z = PaceZones(thresholdPace: t)
        XCTAssertEqual(z.tempoFastSecPerKm, 314.82, accuracy: 0.01)
        XCTAssertEqual(z.tempoSlowSecPerKm, 327.54, accuracy: 0.01)
        XCTAssertEqual(z.easyFastSecPerKm, 365.7, accuracy: 0.01)
        XCTAssertEqual(z.repetitionFastSecPerKm, 279.84, accuracy: 0.01)
    }

    func test_zoneNamesAndDescriptionsExistForEveryZone() {
        for zone in PaceZones.ZoneClass.allCases {
            XCTAssertFalse(zone.displayName.isEmpty)
            XCTAssertFalse(zones.zoneDescription(for: zone).isEmpty)
        }
    }
}
