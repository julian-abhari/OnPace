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
        let timeZoneIdentifier = TimeZone.current.identifier
        
        let startOfDay = clock.startOfDay(for: now, in: timeZoneIdentifier)
        let components = Calendar.current.dateComponents([.hour, .minute, .second], from: startOfDay)
        
        XCTAssertEqual(components.hour, 0)
        XCTAssertEqual(components.minute, 0)
        XCTAssertEqual(components.second, 0)
    }
    
    func testSystemClockEndOfDay() throws {
        let clock = SystemClock()
        let now = Date()
        let timeZoneIdentifier = TimeZone.current.identifier
        
        let endOfDay = clock.endOfDay(for: now, in: timeZoneIdentifier)
        let startOfToday = Calendar.current.startOfDay(for: endOfDay)
        let startOfNextDay = Calendar.current.date(byAdding: .day, value: 1, to: startOfToday)!
        
        // End of day should be just before midnight (within 1 second of next day start)
        let difference = endOfDay.timeIntervalSince(startOfNextDay)
        XCTAssertLessThan(difference, 0) // Should be negative (before next day start)
        XCTAssertGreaterThan(difference, -1.0) // But within 1 second of midnight
    }
    
    func testSystemClockCalendarDayComponents() throws {
        let clock = SystemClock()
        let timeZoneIdentifier = TimeZone.current.identifier
        
        let components = clock.calendarDayComponents(from: Date(), in: timeZoneIdentifier)
        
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
        let timeZoneIdentifier = TimeZone.current.identifier
        
        let startOfDay = mockClock.startOfDay(for: now, in: timeZoneIdentifier)
        let components = Calendar.current.dateComponents([.hour, .minute, .second], from: startOfDay)
        
        XCTAssertEqual(components.hour, 0)
    }
    
    func testClockEndOfDay() throws {
        let mockClock = MockClock()
        let now = Date()
        let timeZoneIdentifier = TimeZone.current.identifier
        
        let endOfDay = mockClock.endOfDay(for: now, in: timeZoneIdentifier)
        
        // Should be after the start of next day minus a second
        let startOfNextDay = Calendar.current.startOfDay(for: now)
            .addingTimeInterval(86400)
        
        XCTAssertLessThan(endOfDay, startOfNextDay)
    }
    
    func testClockCalendarDayComponents() throws {
        let mockClock = MockClock()
        let timeZoneIdentifier = TimeZone.current.identifier
        
        let components = mockClock.calendarDayComponents(from: Date(), in: timeZoneIdentifier)
        
        XCTAssertGreaterThan(components.year, 2000)
    }
    
    // MARK: - Time Zone Tests
    
    func testClockStartOfDayInDifferentTimeZones() throws {
        let clock = SystemClock()
        
        // Create a specific instant: Dec 21, 2024 12:00 UTC
        let components = DateComponents(timeZone: TimeZone(identifier: "UTC"), year: 2024, month: 12, day: 21, hour: 12, minute: 0, second: 0)
        let instant = Calendar.current.date(from: components)!
        
        // In Chicago, start of day should be Dec 21, 2024 00:00 CST
        let chicagoStart = clock.startOfDay(for: instant, in: "America/Chicago")
        let chicagoDay = CalendarDay(date: chicagoStart, timeZoneIdentifier: "America/Chicago")
        XCTAssertEqual(chicagoDay.day, 21)
        
        // In Auckland, start of day should be Dec 22, 2024 00:00 NZDT
        let aucklandStart = clock.startOfDay(for: instant, in: "Pacific/Auckland")
        let aucklandDay = CalendarDay(date: aucklandStart, timeZoneIdentifier: "Pacific/Auckland")
        XCTAssertEqual(aucklandDay.day, 22)
    }
    
    func testClockEndOfDayHandlesDST() throws {
        let clock = SystemClock()
        
        // March 14, 2027 is DST spring-forward in Chicago (23-hour day)
        let march14Components = DateComponents(timeZone: TimeZone(identifier: "America/Chicago"), year: 2027, month: 3, day: 14, hour: 12, minute: 0, second: 0)
        let march14Noon = Calendar.current.date(from: march14Components)!
        
        let endOfDay = clock.endOfDay(for: march14Noon, in: "America/Chicago")
        let march15Start = clock.startOfDay(for: march14Noon, in: "America/Chicago")
            .addingTimeInterval(86400)  // Add a day
        
        // End of day should be just before midnight
        XCTAssertLessThan(endOfDay, march15Start)
        
        // For spring forward day, the actual duration is 23 hours
        let march14Start = clock.startOfDay(for: march14Noon, in: "America/Chicago")
        let actualDayLength = endOfDay.timeIntervalSince(march14Start) + 0.000001
        XCTAssertGreaterThan(actualDayLength, 82799)  // > 23 hours - epsilon
        XCTAssertLessThan(actualDayLength, 82801)  // < 23 hours + epsilon
    }
    
    func testClockCalendarDayComponentsRespectsTimeZone() throws {
        let clock = SystemClock()
        
        // Create a specific instant: Dec 21, 2024 06:00 UTC
        let components = DateComponents(timeZone: TimeZone(identifier: "UTC"), year: 2024, month: 12, day: 21, hour: 6, minute: 0, second: 0)
        let instant = Calendar.current.date(from: components)!
        
        // In Chicago (UTC-6), this is Dec 21, 2024 00:00
        let chicagoDay = clock.calendarDayComponents(from: instant, in: "America/Chicago")
        XCTAssertEqual(chicagoDay.day, 21)
        
        // In Auckland (UTC+13), this is Dec 21, 2024 19:00
        let aucklandDay = clock.calendarDayComponents(from: instant, in: "Pacific/Auckland")
        XCTAssertEqual(aucklandDay.day, 21)
        
        // But at 08:00 UTC (not 07:00), Chicago is still Dec 21, Auckland is Dec 22
        // 08:00 UTC = 02:00 Chicago (still Dec 21)
        // 08:00 UTC = 21:00 Auckland (Dec 21)
        // Let's use 13:00 UTC:
        // 13:00 UTC = 07:00 Chicago (Dec 21)
        // 13:00 UTC = 02:00 Dec 22 Auckland
        let laterComponents = DateComponents(timeZone: TimeZone(identifier: "UTC"), year: 2024, month: 12, day: 21, hour: 13, minute: 0, second: 0)
        let laterInstant = Calendar.current.date(from: laterComponents)!
        
        let chicagoDayLater = clock.calendarDayComponents(from: laterInstant, in: "America/Chicago")
        let aucklandDayLater = clock.calendarDayComponents(from: laterInstant, in: "Pacific/Auckland")
        
        XCTAssertEqual(chicagoDayLater.day, 21)
        XCTAssertEqual(aucklandDayLater.day, 22)  // Different day!
    }
}
