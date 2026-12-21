//
//  CalendarDayTests.swift
//  OnPaceTests
//

import XCTest
@testable import OnPace

final class CalendarDayTests: XCTestCase {
    
    func testCalendarDayCreation() throws {
        let date = Date(timeIntervalSinceReferenceDate: 0) // Jan 1, 2001
        let calendarDay = CalendarDay(date: date, timeZoneIdentifier: "America/New_York")
        
        XCTAssertEqual(calendarDay.year, 2001)
        XCTAssertEqual(calendarDay.month, 1)
        XCTAssertEqual(calendarDay.day, 1)
    }
    
    func testWeekdayCalculation() throws {
        // Dec 21, 2024 is a Saturday (weekday = 7)
        let components = DateComponents(year: 2024, month: 12, day: 21)
        let date = Calendar.current.date(from: components)!
        let calendarDay = CalendarDay(date: date, timeZoneIdentifier: "America/New_York")
        
        XCTAssertTrue(calendarDay.isSaturday)
        XCTAssertFalse(calendarDay.isSunday)
    }
    
    func testNextDay() throws {
        let components = DateComponents(year: 2024, month: 12, day: 20)
        let date = Calendar.current.date(from: components)!
        let calendarDay = CalendarDay(date: date, timeZoneIdentifier: "America/New_York")
        
        let nextDay = calendarDay.nextDay
        XCTAssertEqual(nextDay.day, 21)
    }
    
    func testPreviousDay() throws {
        let components = DateComponents(year: 2024, month: 12, day: 20)
        let date = Calendar.current.date(from: components)!
        let calendarDay = CalendarDay(date: date, timeZoneIdentifier: "America/New_York")
        
        let prevDay = calendarDay.previousDay
        XCTAssertEqual(prevDay.day, 19)
    }
    
    func testDayOffset() throws {
        let components = DateComponents(year: 2024, month: 12, day: 20)
        let date = Calendar.current.date(from: components)!
        let calendarDay = CalendarDay(date: date, timeZoneIdentifier: "America/New_York")
        
        let offsetDay = calendarDay.dayOffset(5)
        XCTAssertEqual(offsetDay.day, 25)
    }
    
    func testDateComparison() throws {
        let date1 = Date(timeIntervalSinceReferenceDate: 0)
        let date2 = Date(timeIntervalSinceReferenceDate: 86400) // +1 day
        
        let day1 = CalendarDay(date: date1, timeZoneIdentifier: "America/New_York")
        let day2 = CalendarDay(date: date2, timeZoneIdentifier: "America/New_York")
        
        XCTAssertTrue(day1.isBefore(day2))
        XCTAssertTrue(day2.isAfter(day1))
    }
    
    func testDateRange() throws {
        let startComponents = DateComponents(year: 2024, month: 12, day: 20)
        let endComponents = DateComponents(year: 2024, month: 12, day: 26)
        
        let start = CalendarDay(date: Calendar.current.date(from: startComponents)!, timeZoneIdentifier: "America/New_York")
        let end = CalendarDay(date: Calendar.current.date(from: endComponents)!, timeZoneIdentifier: "America/New_York")
        
        let range = CalendarDayRange(start: start, end: end)
        
        XCTAssertEqual(range.count, 7)
        XCTAssertTrue(range.contains(start))
        XCTAssertTrue(range.contains(end))
    }
    
    func testWeekHelpers() throws {
        let components = DateComponents(year: 2024, month: 12, day: 23) // Monday
        let date = Calendar.current.date(from: components)!
        let startDay = CalendarDay(date: date, timeZoneIdentifier: "America/New_York")
        
        let week = CalendarWeek(startingAt: startDay, weekStartWeekday: 1) // Sunday start
        
        XCTAssertEqual(week.days.count, 7)
        
        // Check that week contains Sunday through Saturday
        XCTAssertNotNil(week.day(weekday: 1)) // Sunday
        XCTAssertNotNil(week.day(weekday: 2)) // Monday
    }
    
    func testDSTHandling() throws {
        let timeZone = TimeZone(identifier: "America/New_York")!
        
        // March 10, 2024 is DST start (clocks spring forward)
        let march10 = DateComponents(year: 2024, month: 3, day: 10)
        let date = Calendar.current.date(from: march10)!
        
        let addedDate = DSTHelper.addDays(date, 7, timeZone: timeZone)
        XCTAssertNotNil(addedDate)
    }
    
    func testTimezoneOffset() throws {
        let timeZone = TimeZone(identifier: "America/New_York")!
        let date = Date()
        
        let offset = DSTHelper.utcOffset(for: date, timeZone: timeZone)
        // Should be negative for EST (UTC-5) or EDT (UTC-4)
        XCTAssertLessThan(offset, 0)
    }
}
