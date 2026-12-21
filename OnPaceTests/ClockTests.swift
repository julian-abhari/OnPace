//
//  ClockTests.swift
//  OnPaceTests
//

import XCTest
@testable import OnPace

final class ClockTests: XCTestCase {
    
    func testSystemClockStartOfDay() throws {
        let clock = SystemClock()
        let now = Date()
        
        let startOfDay = clock.startOfDay(for: now)
        let components = Calendar.current.dateComponents([.hour, .minute, .second], from: startOfDay)
        
        XCTAssertEqual(components.hour, 0)
        XCTAssertEqual(components.minute, 0)
        XCTAssertEqual(components.second, 0)
    }
    
    func testSystemClockEndOfDay() throws {
        let clock = SystemClock()
        let now = Date()
        
        let endOfDay = clock.endOfDay(for: now)
        let startOfToday = Calendar.current.startOfDay(for: endOfDay)
        let startOfNextDay = Calendar.current.date(byAdding: .day, value: 1, to: startOfToday)!
        
        // End of day should be just before midnight (within 1 second of next day start)
        let difference = endOfDay.timeIntervalSince(startOfNextDay)
        XCTAssertLessThan(difference, 0) // Should be negative (before next day start)
        XCTAssertGreaterThan(difference, -1.0) // But within 1 second of midnight
    }
    
    func testSystemClockCalendarDayComponents() throws {
        let clock = SystemClock()
        
        let components = clock.calendarDayComponents(from: Date())
        
        XCTAssertGreaterThan(components.year, 2000)
        XCTAssertGreaterThan(components.month, 0)
        XCTAssertGreaterThan(components.day, 0)
    }
    
    func testMockClockInitialization() throws {
        let referenceDate = Date(timeIntervalSinceReferenceDate: 1000)
        let mockClock = MockClock(referenceDate: referenceDate)
        
        XCTAssertEqual(mockClock.now, referenceDate)
    }
    
    func testMockClockSetTo() throws {
        let mockClock = MockClock()
        let newDate = Date(timeIntervalSinceReferenceDate: 2000)
        
        mockClock.setTo(newDate)
        XCTAssertEqual(mockClock.now, newDate)
    }
    
    func testMockClockAdvance() throws {
        let mockClock = MockClock(referenceDate: Date(timeIntervalSinceReferenceDate: 1000))
        
        mockClock.advance(by: 3600) // Advance 1 hour
        
        XCTAssertEqual(mockClock.now.timeIntervalSinceReferenceDate, 4600, accuracy: 0.1)
    }
    
    func testMockClockStartOfDay() throws {
        let mockClock = MockClock()
        let now = Date()
        
        let startOfDay = mockClock.startOfDay(for: now)
        let components = Calendar.current.dateComponents([.hour, .minute, .second], from: startOfDay)
        
        XCTAssertEqual(components.hour, 0)
    }
    
    func testClockEndOfDay() throws {
        let mockClock = MockClock()
        let now = Date()
        
        let endOfDay = mockClock.endOfDay(for: now)
        
        // Should be after the start of next day minus a second
        let startOfNextDay = Calendar.current.startOfDay(for: now)
            .addingTimeInterval(86400)
        
        XCTAssertLessThan(endOfDay, startOfNextDay)
    }
    
    func testClockCalendarDayComponents() throws {
        let mockClock = MockClock()
        
        let components = mockClock.calendarDayComponents(from: Date())
        
        XCTAssertGreaterThan(components.year, 2000)
    }
}
