//
//  PaceTests.swift
//  OnPaceTests
//

import XCTest
@testable import OnPace

final class PaceTests: XCTestCase {
    
    func testSecPerKmToMinPerMiConversion() throws {
        let pace = Pace(secPerKm: 300) // 5:00/km
        let minPerMi = pace.minPerMi
        XCTAssertEqual(minPerMi, 8.05, accuracy: 0.1) // ~8:03/mi
    }
    
    func testMinPerMiToSecPerKmConversion() throws {
        // 8:36/mi = 516 sec/mi, convert to sec/km: 516 * 0.621371 = 320.6 sec/km
        let pace = Pace(secPerKm: 320.6)
        XCTAssertEqual(pace.minPerMi, 8.6, accuracy: 0.1) // ~8:36/mi
    }
    
    func testRoundTripMinPerMi() throws {
        let pace = Pace(secPerKm: 360) // 6:00/km
        XCTAssertTrue(pace.roundTripMinPerMi)
    }
    
    func testRoundTripKmPerHour() throws {
        let pace = Pace(secPerKm: 300) // 12 km/h
        XCTAssertTrue(pace.roundTripKmPerHour)
    }
    
    func testPaceFormattingSecPerKm() throws {
        let pace = Pace(secPerKm: 330) // 5:30/km
        XCTAssertEqual(pace.formattedMMSS(unit: .secPerKm), "5:30/km")
    }
    
    func testPaceFormattingMinPerMi() throws {
        let pace = Pace(secPerKm: 516) // ~8:36/mi
        let formatted = pace.formattedMMSS(unit: .minPerMi)
        XCTAssertNotNil(formatted)
    }
    
    func testPaceParsingKm() throws {
        let parsed = Pace.parse("5:30/km")
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed!.secPerKm, 330, accuracy: 0.1)
    }
    
    func testPaceParsingMi() throws {
        let parsed = Pace.parse("9:00/mi")
        XCTAssertNotNil(parsed)
    }
    
    func testPaceParsingSecPerKm() throws {
        let parsed = Pace.parse("186 sec/km")
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed!.secPerKm, 186, accuracy: 0.1)
    }
    
    func testPaceRange() throws {
        let fast = Pace(secPerKm: 300)
        let slow = Pace(secPerKm: 360)
        let range = PaceRange(fastSecPerKm: fast.secPerKm, slowSecPerKm: slow.secPerKm)
        
        XCTAssertTrue(range.contains(Pace(secPerKm: 330)))
        XCTAssertFalse(range.contains(Pace(secPerKm: 280)))
        XCTAssertFalse(range.contains(Pace(secPerKm: 380)))
    }
    
    func testPaceArithmetic() throws {
        let pace = Pace(secPerKm: 300)
        
        XCTAssertEqual((pace + 30).secPerKm, 330)
        XCTAssertEqual((pace - 30).secPerKm, 270)
        XCTAssertEqual((pace * 1.1).secPerKm, 330)
        XCTAssertEqual((pace / 2).secPerKm, 150)
    }
}
