//
//  PaceZonesTests.swift
//  OnPaceTests
//
//  Test pace zone calculations per TRAINING_TEMPLATES.md §3.
//

import XCTest
@testable import OnPace

final class PaceZonesTests: XCTestCase {

    func testThresholdPaceFrom10K() {
        // Given: Recent 10K time of 50:00 (3000 seconds)
        let pace10K = 300.0 // sec/km

        // When: Estimate threshold pace
        let threshold = ThresholdPace.from10K(pace10K: pace10K)

        // Then: T = pace10K × 1.02
        XCTAssertEqual(threshold.secPerKm, 306.0, accuracy: 0.01)
        XCTAssertEqual(threshold.confidence, .high)
    }

    func testThresholdPaceFrom5K() {
        // Given: Recent 5K time of 23:00 (1380 seconds)
        let pace5K = 276.0 // sec/km

        // When: Estimate threshold pace
        let threshold = ThresholdPace.from5K(pace5K: pace5K)

        // Then: T = pace5K × 1.06
        XCTAssertEqual(threshold.secPerKm, 292.56, accuracy: 0.01)
        XCTAssertEqual(threshold.confidence, .high)
    }

    func testThresholdPaceFromHalf() {
        // Given: Recent half-marathon time of 1:55:00 (6900 seconds)
        let paceHalf = 327.0 // sec/km

        // When: Estimate threshold pace
        let threshold = ThresholdPace.fromHalf(paceHalf: paceHalf)

        // Then: T = paceHalf × 0.96
        XCTAssertEqual(threshold.secPerKm, 313.92, accuracy: 0.01)
        XCTAssertEqual(threshold.confidence, .high)
    }

    func testThresholdPaceFromEasyPaceFallback() {
        // Given: Only easy pace available (391 sec/km = 10:30/mi)
        let easyPace = 391.0

        // When: Estimate threshold pace
        let threshold = ThresholdPace.fromEasyPace(easyPaceSecPerKm: easyPace)

        // Then: T = easyPace / 1.18
        XCTAssertEqual(threshold.secPerKm, 331.36, accuracy: 0.01)
        XCTAssertEqual(threshold.confidence, .low)
    }

    func testPaceZonesEasyZone() {
        // Given: Threshold pace of 306 sec/km (from 10K example)
        let threshold = ThresholdPace.from10K(pace10K: 300.0)
        let zones = PaceZones(thresholdPace: threshold)

        // Then: Easy zone = T × 1.15 – 1.30
        XCTAssertEqual(zones.easyMinSecPerKm, 351.9, accuracy: 0.01)
        XCTAssertEqual(zones.easyMaxSecPerKm, 397.8, accuracy: 0.01)
    }

    func testPaceZonesTempoZone() {
        // Given: Threshold pace of 306 sec/km
        let threshold = ThresholdPace.from10K(pace10K: 300.0)
        let zones = PaceZones(thresholdPace: threshold)

        // Then: Tempo zone = T × 0.99 – 1.03
        XCTAssertEqual(zones.tempoMinSecPerKm, 302.94, accuracy: 0.01)
        XCTAssertEqual(zones.tempoMaxSecPerKm, 315.18, accuracy: 0.01)
    }

    func testPaceZonesIntervalZone() {
        // Given: Threshold pace of 306 sec/km
        let threshold = ThresholdPace.from10K(pace10K: 300.0)
        let zones = PaceZones(thresholdPace: threshold)

        // Then: Interval zone = T × 0.94 – 0.97
        XCTAssertEqual(zones.intervalMinSecPerKm, 287.64, accuracy: 0.01)
        XCTAssertEqual(zones.intervalMaxSecPerKm, 296.82, accuracy: 0.01)
    }

    func testPaceZonesHalfMarathonZone() {
        // Given: Threshold pace of 306 sec/km
        let threshold = ThresholdPace.from10K(pace10K: 300.0)
        let zones = PaceZones(thresholdPace: threshold)

        // Then: Half-marathon zone = T × 1.03 – 1.06
        XCTAssertEqual(zones.halfMarathonMinSecPerKm, 315.18, accuracy: 0.01)
        XCTAssertEqual(zones.halfMarathonMaxSecPerKm, 324.36, accuracy: 0.01)
    }

    func testPaceZonesMarathonZone() {
        // Given: Threshold pace of 306 sec/km
        let threshold = ThresholdPace.from10K(pace10K: 300.0)
        let zones = PaceZones(thresholdPace: threshold)

        // Then: Marathon zone = T × 1.08 – 1.12
        XCTAssertEqual(zones.marathonMinSecPerKm, 330.48, accuracy: 0.01)
        XCTAssertEqual(zones.marathonMaxSecPerKm, 342.72, accuracy: 0.01)
    }

    func testPaceZonesRepetitionZone() {
        // Given: Threshold pace of 306 sec/km
        let threshold = ThresholdPace.from10K(pace10K: 300.0)
        let zones = PaceZones(thresholdPace: threshold)

        // Then: Repetition zone = T × 0.88 – 0.93
        XCTAssertEqual(zones.repetitionMinSecPerKm, 269.28, accuracy: 0.01)
        XCTAssertEqual(zones.repetitionMaxSecPerKm, 284.58, accuracy: 0.01)
    }

    func testClassifyPaceEasy() {
        // Given: Threshold pace of 306 sec/km
        let threshold = ThresholdPace.from10K(pace10K: 300.0)
        let zones = PaceZones(thresholdPace: threshold)

        // When: Classify an easy pace (370 sec/km)
        let classification = zones.classify(paceSecPerKm: 370.0)

        // Then: Should be .easy
        XCTAssertEqual(classification, .easy)
    }

    func testClassifyPaceTempo() {
        // Given: Threshold pace of 306 sec/km
        let threshold = ThresholdPace.from10K(pace10K: 300.0)
        let zones = PaceZones(thresholdPace: threshold)

        // When: Classify a tempo pace (310 sec/km)
        let classification = zones.classify(paceSecPerKm: 310.0)

        // Then: Should be .tempo
        XCTAssertEqual(classification, .tempo)
    }

    func testClassifyPaceInterval() {
        // Given: Threshold pace of 306 sec/km
        let threshold = ThresholdPace.from10K(pace10K: 300.0)
        let zones = PaceZones(thresholdPace: threshold)

        // When: Classify an interval pace (290 sec/km)
        let classification = zones.classify(paceSecPerKm: 290.0)

        // Then: Should be .interval
        XCTAssertEqual(classification, .interval)
    }

    func testClassifyPaceHalfMarathon() {
        // Given: Threshold pace of 306 sec/km
        let threshold = ThresholdPace.from10K(pace10K: 300.0)
        let zones = PaceZones(thresholdPace: threshold)

        // When: Classify a half-marathon pace (320 sec/km)
        let classification = zones.classify(paceSecPerKm: 320.0)

        // Then: Should be .halfMarathonPace
        XCTAssertEqual(classification, .halfMarathonPace)
    }

    func testIsEasy() {
        // Given: Threshold pace of 306 sec/km
        let threshold = ThresholdPace.from10K(pace10K: 300.0)
        let zones = PaceZones(thresholdPace: threshold)

        // When/Then: Easy paces
        XCTAssertTrue(zones.isEasy(paceSecPerKm: 360.0))
        XCTAssertFalse(zones.isEasy(paceSecPerKm: 310.0))
        XCTAssertFalse(zones.isEasy(paceSecPerKm: 410.0))
    }

    func testIsTempo() {
        // Given: Threshold pace of 306 sec/km
        let threshold = ThresholdPace.from10K(pace10K: 300.0)
        let zones = PaceZones(thresholdPace: threshold)

        // When/Then: Tempo paces
        XCTAssertTrue(zones.isTempo(paceSecPerKm: 310.0))
        XCTAssertFalse(zones.isTempo(paceSecPerKm: 370.0))
    }

    func testIsInterval() {
        // Given: Threshold pace of 306 sec/km
        let threshold = ThresholdPace.from10K(pace10K: 300.0)
        let zones = PaceZones(thresholdPace: threshold)

        // When/Then: Interval paces
        XCTAssertTrue(zones.isInterval(paceSecPerKm: 290.0))
        XCTAssertFalse(zones.isInterval(paceSecPerKm: 310.0))
    }

    func testZoneDescription() {
        // Given: Threshold pace of 306 sec/km
        let threshold = ThresholdPace.from10K(pace10K: 300.0)
        let zones = PaceZones(thresholdPace: threshold)

        // When/Then: Zone descriptions
        XCTAssertTrue(zones.zoneDescription(for: .easy).contains("conversational"))
        XCTAssertTrue(zones.zoneDescription(for: .tempo).contains("comfortably hard"))
        XCTAssertTrue(zones.zoneDescription(for: .interval).contains("5K effort"))
    }

    func testPaceRange() {
        // Given: Threshold pace of 306 sec/km
        let threshold = ThresholdPace.from10K(pace10K: 300.0)
        let zones = PaceZones(thresholdPace: threshold)

        // When/Then: Pace ranges
        let easyRange = zones.paceRange(for: .easy)
        XCTAssertEqual(easyRange.lowerBound, 351.9, accuracy: 0.01)
        XCTAssertEqual(easyRange.upperBound, 397.8, accuracy: 0.01)
    }

    func testConfidenceLevelFallback() {
        // Given: Only easy pace available (no race data)
        let easyPace = 391.0

        // When: Estimate threshold from easy pace
        let threshold = ThresholdPace.fromEasyPace(easyPaceSecPerKm: easyPace)

        // Then: Confidence should be low
        XCTAssertEqual(threshold.confidence, .low)
    }

    func testRealWorldExample_5KRunner() {
        // Given: Runner with 5K PR of 22:30 (1350 seconds)
        let pace5K = 270.0 // sec/km

        // When: Calculate zones
        let threshold = ThresholdPace.from5K(pace5K: pace5K)
        let zones = PaceZones(thresholdPace: threshold)

        // Then: Threshold ≈ 286 sec/km (4:50/km)
        XCTAssertEqual(threshold.secPerKm, 286.2, accuracy: 0.1)

        // Interval zone ≈ 269–278 sec/km (4:35–4:44/km)
        XCTAssertEqual(zones.intervalMinSecPerKm, 269.03, accuracy: 0.1)
        XCTAssertEqual(zones.intervalMaxSecPerKm, 277.61, accuracy: 0.1)

        // Easy zone ≈ 329–468 sec/km (5:30–7:50/km)
        XCTAssertEqual(zones.easyMinSecPerKm, 329.13, accuracy: 0.1)
        XCTAssertEqual(zones.easyMaxSecPerKm, 372.06, accuracy: 0.1)
    }

    func testRealWorldExample_MarathonRunner() {
        // Given: Runner with marathon PR of 3:45:00 (13500 seconds)
        let paceMarathon = 318.6 // sec/km (9:05/mi)

        // When: Estimate threshold from marathon pace
        // Note: We use the inverse of the marathon multiplier to estimate T
        let thresholdPace = paceMarathon / 1.10 // Approximate midpoint of marathon zone

        let threshold = ThresholdPace(secPerKm: thresholdPace, confidence: .high)
        let zones = PaceZones(thresholdPace: threshold)

        // Then: Threshold ≈ 290 sec/km (4:56/km)
        XCTAssertEqual(threshold.secPerKm, 290.0, accuracy: 1.0)

        // Tempo zone ≈ 287–299 sec/km
        XCTAssertEqual(zones.tempoMinSecPerKm, 287.1, accuracy: 0.5)
        XCTAssertEqual(zones.tempoMaxSecPerKm, 298.7, accuracy: 0.5)
    }
}
