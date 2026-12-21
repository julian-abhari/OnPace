//
//  DistanceTests.swift
//  OnPaceTests
//

import XCTest
@testable import OnPace

final class DistanceTests: XCTestCase {
    
    func testMilesToKilometersConversion() throws {
        let distance = Distance(miles: 1.0)
        XCTAssertEqual(distance.kilometers, 1.609344, accuracy: 0.0001)
    }
    
    func testKilometersToMilesConversion() throws {
        let distance = Distance(kilometers: 1.0)
        XCTAssertEqual(distance.miles, 0.621371, accuracy: 0.0001)
    }
    
    func testRoundTripMiles() throws {
        let original = 5.0
        let distance = Distance(miles: original)
        let backToMiles = distance.miles
        XCTAssertEqual(original, backToMiles, accuracy: 0.001)
    }
    
    func testRoundTripKilometers() throws {
        let original = 10.0
        let distance = Distance(kilometers: original)
        let backToKm = distance.kilometers
        XCTAssertEqual(original, backToKm, accuracy: 0.001)
    }
    
    func testDistanceArithmetic() throws {
        let d1 = Distance(meters: 1000)
        let d2 = Distance(meters: 500)
        
        XCTAssertEqual((d1 + d2).meters, 1500)
        XCTAssertEqual((d1 - d2).meters, 500)
        XCTAssertEqual((d1 * 2).meters, 2000)
        XCTAssertEqual((d1 / 2).meters, 500)
    }
    
    func testDistanceFormattingKilometers() throws {
        let longDistance = Distance(kilometers: 15.0)
        XCTAssertEqual(longDistance.formatted(unit: .kilometers), "15 km")
        
        let shortDistance = Distance(kilometers: 1.5)
        XCTAssertEqual(shortDistance.formatted(unit: .kilometers), "1.5 km")
        
        let veryShortDistance = Distance(meters: 500)
        XCTAssertEqual(veryShortDistance.formatted(unit: .kilometers), "500 m")
    }
    
    func testDistanceFormattingMiles() throws {
        let longDistance = Distance(miles: 10.0)
        XCTAssertEqual(longDistance.formatted(unit: .miles), "10 mi")
        
        let shortDistance = Distance(miles: 3.2)
        XCTAssertEqual(shortDistance.formatted(unit: .miles), "3.2 mi")
    }
    
    func testDistanceParsing() throws {
        let kmParsed = Distance.parse("5 km")
        XCTAssertNotNil(kmParsed)
        XCTAssertEqual(kmParsed?.meters, 5000, accuracy: 0.01)
        
        let milesParsed = Distance.parse("3.2 mi")
        XCTAssertNotNil(milesParsed)
        
        let metersParsed = Distance.parse("1000m")
        XCTAssertNotNil(metersParsed)
        XCTAssertEqual(metersParsed?.meters, 1000, accuracy: 0.01)
    }
    
    func testRoundTripProperty() throws {
        let distance = Distance(kilometers: 5.0)
        XCTAssertTrue(distance.roundTripKilometers)
        
        let milesDistance = Distance(miles: 3.0)
        XCTAssertTrue(milesDistance.roundTripMiles)
    }
}
