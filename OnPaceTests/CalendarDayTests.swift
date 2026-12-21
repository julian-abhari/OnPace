//
//  CalendarDayTests.swift
//  OnPaceTests
//

import XCTest
@testable import OnPace

final class CalendarDayTests: XCTestCase {
    
    func testCalendarDayCreation() throws {
        // Date(timeIntervalSinceReferenceDate: 0) is Jan 1, 2001 00:00 UTC
        // In America/New_York (EST = UTC-5), this is Dec 31, 2000 19:00
        let date = Date(timeIntervalSinceReferenceDate: 0)
        let calendarDay = CalendarDay(date: date, timeZoneIdentifier: "America/New_York")
        
        XCTAssertEqual(calendarDay.year, 2000)
        XCTAssertEqual(calendarDay.month, 12)
        XCTAssertEqual(calendarDay.day, 31)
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
    
    // MARK: - Time Zone Correctness Tests
    
    func testSameInstantDifferentTimezones() throws {
        // Create a specific instant in time: Dec 21, 2024 12:00 UTC
        let components = DateComponents(timeZone: TimeZone(identifier: "UTC"), year: 2024, month: 12, day: 21, hour: 12, minute: 0, second: 0)
        let instant = Calendar.current.date(from: components)!
        
        // In America/Chicago (UTC-6), this is Dec 21, 2024 06:00
        let chicagoDay = CalendarDay(date: instant, timeZoneIdentifier: "America/Chicago")
        XCTAssertEqual(chicagoDay.year, 2024)
        XCTAssertEqual(chicagoDay.month, 12)
        XCTAssertEqual(chicagoDay.day, 21)
        
        // In Pacific/Auckland (UTC+13), this is Dec 22, 2024 01:00
        let aucklandDay = CalendarDay(date: instant, timeZoneIdentifier: "Pacific/Auckland")
        XCTAssertEqual(aucklandDay.year, 2024)
        XCTAssertEqual(aucklandDay.month, 12)
        XCTAssertEqual(aucklandDay.day, 22)  // Different calendar day!
    }
    
    func testChicagoVsAucklandSameDate() throws {
        // Same calendar date in different time zones represents different UTC moments
        let chicagoDay = CalendarDay(year: 2024, month: 12, day: 21, timeZoneIdentifier: "America/Chicago")
        let aucklandDay = CalendarDay(year: 2024, month: 12, day: 21, timeZoneIdentifier: "Pacific/Auckland")
        
        // Auckland is ahead, so their "Dec 21" starts earlier in UTC
        XCTAssertLessThan(aucklandDay.date, chicagoDay.date)
    }
    
    // MARK: - DST Spring Forward Tests (2027-03-14 Chicago: 2:00 AM -> 3:00 AM, 23-hour day)
    
    func testDSTSpringForwardDayLength() throws {
        // March 14, 2027 is DST spring-forward in America/Chicago
        let march14 = CalendarDay(year: 2027, month: 3, day: 14, timeZoneIdentifier: "America/Chicago")
        let march15 = CalendarDay(year: 2027, month: 3, day: 15, timeZoneIdentifier: "America/Chicago")
        
        // Spring forward day should be 23 hours (82800 seconds instead of 86400)
        let dayLength = march15.date.timeIntervalSince(march14.date)
        XCTAssertEqual(dayLength, 82800, accuracy: 1)  // 23 hours
    }
    
    func testDSTSpringForwardEndOfDay() throws {
        // March 14, 2027: spring forward in Chicago (23-hour day)
        let march14 = CalendarDay(year: 2027, month: 3, day: 14, timeZoneIdentifier: "America/Chicago")
        let endOfDay = march14.endOfDay
        
        // End of day should be just before midnight (march 15 00:00)
        let march15 = CalendarDay(year: 2027, month: 3, day: 15, timeZoneIdentifier: "America/Chicago")
        XCTAssertLessThan(endOfDay, march15.date)  // Before next day start
        XCTAssertGreaterThan(endOfDay, march14.date.addingTimeInterval(82799))  // After 23 hours - epsilon
    }
    
    func testDSTSpringForwardRangeCount() throws {
        // Range across DST spring forward should still count calendar days correctly
        let start = CalendarDay(year: 2027, month: 3, day: 14, timeZoneIdentifier: "America/Chicago")
        let end = CalendarDay(year: 2027, month: 3, day: 16, timeZoneIdentifier: "America/Chicago")
        
        let range = CalendarDayRange(start: start, end: end)
        XCTAssertEqual(range.count, 3)  // Mar 14, 15, 16
    }
    
    // MARK: - DST Fall Back Tests (2026-11-01 Chicago: 2:00 AM -> 1:00 AM, 25-hour day)
    
    func testDSTFallBackDayLength() throws {
        // November 1, 2026 is DST fall-back in America/Chicago
        let nov1 = CalendarDay(year: 2026, month: 11, day: 1, timeZoneIdentifier: "America/Chicago")
        let nov2 = CalendarDay(year: 2026, month: 11, day: 2, timeZoneIdentifier: "America/Chicago")
        
        // Fall back day should be 25 hours (90000 seconds instead of 86400)
        let dayLength = nov2.date.timeIntervalSince(nov1.date)
        XCTAssertEqual(dayLength, 90000, accuracy: 1)  // 25 hours
    }
    
    func testDSTFallBackEndOfDay() throws {
        // November 1, 2026: fall back in Chicago (25-hour day)
        let nov1 = CalendarDay(year: 2026, month: 11, day: 1, timeZoneIdentifier: "America/Chicago")
        let endOfDay = nov1.endOfDay
        
        // End of day should be just before midnight (nov 2 00:00)
        let nov2 = CalendarDay(year: 2026, month: 11, day: 2, timeZoneIdentifier: "America/Chicago")
        XCTAssertLessThan(endOfDay, nov2.date)  // Before next day start
        XCTAssertGreaterThan(endOfDay, nov1.date.addingTimeInterval(89999))  // After 25 hours - epsilon
    }
    
    func testDSTFallBackRangeCount() throws {
        // Range across DST fall back should still count calendar days correctly
        let start = CalendarDay(year: 2026, month: 11, day: 1, timeZoneIdentifier: "America/Chicago")
        let end = CalendarDay(year: 2026, month: 11, day: 3, timeZoneIdentifier: "America/Chicago")
        
        let range = CalendarDayRange(start: start, end: end)
        XCTAssertEqual(range.count, 3)  // Nov 1, 2, 3
    }
    
    // MARK: - DST Range Tests
    
    func testRangeAcrossDSTSpringForward() throws {
        // Week spanning DST spring forward in Chicago
        let start = CalendarDay(year: 2027, month: 3, day: 14, timeZoneIdentifier: "America/Chicago")
        let end = CalendarDay(year: 2027, month: 3, day: 20, timeZoneIdentifier: "America/Chicago")
        
        let range = CalendarDayRange(start: start, end: end)
        XCTAssertEqual(range.count, 7)
        XCTAssertEqual(range.days.count, 7)
    }
    
    func testRangeAcrossDSTFallBack() throws {
        // Week spanning DST fall back in Chicago
        let start = CalendarDay(year: 2026, month: 11, day: 1, timeZoneIdentifier: "America/Chicago")
        let end = CalendarDay(year: 2026, month: 11, day: 7, timeZoneIdentifier: "America/Chicago")
        
        let range = CalendarDayRange(start: start, end: end)
        XCTAssertEqual(range.count, 7)
        XCTAssertEqual(range.days.count, 7)
    }
    
    // MARK: - Weekday Tests with DST
    
    func testDSTSpringForwardWeekday() throws {
        // March 14, 2027 is a Sunday (weekday = 1)
        let march14 = CalendarDay(year: 2027, month: 3, day: 14, timeZoneIdentifier: "America/Chicago")
        XCTAssertEqual(march14.weekday, 1)  // Sunday
        XCTAssertTrue(march14.isSunday)
    }
    
    func testDSTFallBackWeekday() throws {
        // November 1, 2026 is a Sunday (weekday = 1) in America/Chicago
        let nov1 = CalendarDay(year: 2026, month: 11, day: 1, timeZoneIdentifier: "America/Chicago")
        XCTAssertEqual(nov1.weekday, 1)  // Sunday
    }
    
    // MARK: - Next/Previous Day Across DST
    
    func testNextDayAcrossDSTSpringForward() throws {
        let march13 = CalendarDay(year: 2027, month: 3, day: 13, timeZoneIdentifier: "America/Chicago")
        let march14 = march13.nextDay
        
        XCTAssertEqual(march14.day, 14)
        XCTAssertEqual(march14.weekday, 1)  // Sunday (spring forward day)
    }
    
    func testPreviousDayAcrossDSTFallBack() throws {
        // Nov 2, 2026 is Monday (weekday=2), Nov 1, 2026 is Sunday (weekday=1)
        let nov2 = CalendarDay(year: 2026, month: 11, day: 2, timeZoneIdentifier: "America/Chicago")
        let nov1 = nov2.previousDay
        
        XCTAssertEqual(nov1.day, 1)
        XCTAssertEqual(nov1.weekday, 1)  // Sunday (fall back day)
    }
    
    func testDayOffsetAcrossDST() throws {
        let march13 = CalendarDay(year: 2027, month: 3, day: 13, timeZoneIdentifier: "America/Chicago")
        let march20 = march13.dayOffset(7)
        
        XCTAssertEqual(march20.day, 20)
        // Should still be a Saturday (weekday = 7)
        XCTAssertEqual(march20.weekday, 7)
    }
}
