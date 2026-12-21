//
//  WeightTests.swift
//  OnPaceTests
//

import XCTest
@testable import OnPace

final class WeightTests: XCTestCase {
    
    func testKilogramsToPoundsConversion() throws {
        let weight = Weight(kg: 70.0)
        XCTAssertEqual(weight.pounds, 154.32, accuracy: 0.1)
    }
    
    func testPoundsToKilogramsConversion() throws {
        let weight = Weight(pounds: 154.0)
        XCTAssertEqual(weight.kg, 69.86, accuracy: 0.1)
    }
    
    func testRoundTripPounds() throws {
        let original = 150.0
        let weight = Weight(pounds: original)
        let backToPounds = weight.pounds
        XCTAssertEqual(original, backToPounds, accuracy: 0.1)
    }
    
    func testWeightArithmetic() throws {
        let w1 = Weight(kg: 70.0)
        let w2 = Weight(kg: 5.0)
        
        XCTAssertEqual((w1 + w2).kg, 75.0)
        XCTAssertEqual((w1 - w2).kg, 65.0)
        XCTAssertEqual((w1 * 2).kg, 140.0)
        XCTAssertEqual((w1 / 2).kg, 35.0)
    }
    
    func testWeightFormattingKilograms() throws {
        let weight = Weight(kg: 70.5)
        XCTAssertEqual(weight.formatted(unit: .kilograms), "70.5 kg")
        
        let heavyWeight = Weight(kg: 120.0)
        XCTAssertEqual(heavyWeight.formatted(unit: .kilograms), "120 kg")
    }
    
    func testWeightFormattingPounds() throws {
        let weight = Weight(pounds: 165.0)
        XCTAssertEqual(weight.formatted(unit: .pounds), "165 lb")
    }
    
    func testWeightParsing() throws {
        let kgParsed = Weight.parse("70 kg")
        XCTAssertNotNil(kgParsed)
        XCTAssertEqual(kgParsed?.kg, 70.0, accuracy: 0.01)
        
        let lbParsed = Weight.parse("150 lb")
        XCTAssertNotNil(lbParsed)
        
        let lbsParsed = Weight.parse("150lbs")
        XCTAssertNotNil(lbsParsed)
    }
    
    func testBMI Calculation() throws {
        let weight = Weight(kg: 70.0)
        let bmi = weight.bmi(heightMeters: 1.75)
        
        XCTAssertEqual(bmi, 22.86, accuracy: 0.1)
    }
    
    func testBMICategory() throws {
        XCTAssertEqual(BMICategory(bmi: 17).description, "Underweight")
        XCTAssertEqual(BMICategory(bmi: 22).description, "Normal weight")
        XCTAssertEqual(BMICategory(bmi: 27).description, "Overweight")
        XCTAssertEqual(BMICategory(bmi: 32).description, "Obese")
    }
}
