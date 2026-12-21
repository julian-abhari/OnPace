//
//  CalendarDay.swift
//  OnPace
//
//  Calendar-day helpers for plan dates. Handles time zones and DST correctly.
//

import Foundation

/// Represents a calendar day in a specific time zone.
/// Plan dates are calendar days, not absolute moments in time.
struct CalendarDay: Sendable, Equatable {
    let date: Date  // Start of day (00:00) in the specified time zone
    let timeZoneIdentifier: String
    let year: Int
    let month: Int
    let day: Int
    let weekday: Int  // 1=Sunday, 2=Monday, ..., 7=Saturday
    
    init(date: Date, timeZoneIdentifier: String) {
        // Use UTC calendar to extract components - this gives consistent results
        // across time zones for the same absolute moment in time
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(identifier: "UTC")!
        
        let components = utcCalendar.dateComponents([.year, .month, .day, .weekday], from: date)
        
        self.timeZoneIdentifier = timeZoneIdentifier
        self.year = components.year ?? 0
        self.month = components.month ?? 1
        self.day = components.day ?? 1
        self.weekday = components.weekday ?? 1
        
        // Store the start of day in UTC for consistency
        self.date = utcCalendar.startOfDay(for: date)
    }
    
    init(year: Int, month: Int, day: Int, timeZoneIdentifier: String) {
        let timeZone = TimeZone(identifier: timeZoneIdentifier)
        var calendar = Calendar.current
        calendar.timeZone = timeZone ?? .current
        
        let components = DateComponents(
            calendar: calendar,
            year: year,
            month: month,
            day: day
        )
        
        self.year = year
        self.month = month
        self.day = day
        self.timeZoneIdentifier = timeZoneIdentifier
        
        // Get weekday from the components
        if let date = components.date {
            self.date = calendar.startOfDay(for: date)
            self.weekday = calendar.component(.weekday, from: date)
        } else {
            // Fallback - use current calendar
            self.date = Date()
            self.weekday = 1
        }
    }
    
    /// The end of this calendar day (just before midnight).
    var endOfDay: Date {
        let startOfNextDay = Calendar.current.startOfDay(for: date)
        return startOfNextDay.addingTimeInterval(-0.001)
    }
    
    /// Check if this day is a specific weekday.
    func isWeekday(_ weekday: Int) -> Bool {
        self.weekday == weekday
    }
    
    /// Check if this day is a Sunday.
    var isSunday: Bool { weekday == 1 }
    
    /// Check if this day is a Saturday.
    var isSaturday: Bool { weekday == 7 }
    
    /// Check if this day is a weekend.
    var isWeekend: Bool { isSaturday || isSunday }
    
    /// Get the next calendar day.
    var nextDay: CalendarDay {
        let calendar = Calendar.current
        if let nextDate = calendar.date(byAdding: .day, value: 1, to: date) {
            return CalendarDay(date: nextDate, timeZoneIdentifier: timeZoneIdentifier)
        }
        return self
    }
    
    /// Get the previous calendar day.
    var previousDay: CalendarDay {
        let calendar = Calendar.current
        if let prevDate = calendar.date(byAdding: .day, value: -1, to: date) {
            return CalendarDay(date: prevDate, timeZoneIdentifier: timeZoneIdentifier)
        }
        return self
    }
    
    /// Get the day offset by specified number of days.
    func dayOffset(_ days: Int) -> CalendarDay {
        let calendar = Calendar.current
        if let offsetDate = calendar.date(byAdding: .day, value: days, to: date) {
            return CalendarDay(date: offsetDate, timeZoneIdentifier: timeZoneIdentifier)
        }
        return self
    }
    
    /// Check if this day is before another day.
    func isBefore(_ other: CalendarDay) -> Bool {
        date < other.date
    }
    
    /// Check if this day is after another day.
    func isAfter(_ other: CalendarDay) -> Bool {
        date > other.date
    }
    
    /// Check if this day is between two days (inclusive).
    func isBetween(_ start: CalendarDay, _ end: CalendarDay) -> Bool {
        date >= start.date && date <= end.date
    }
    
    /// Format as "YYYY-MM-DD".
    var iso8601: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(identifier: timeZoneIdentifier)
        return formatter.string(from: date)
    }
    
    /// Format for display (e.g., "Sun, Dec 21").
    func formatted(style: CalendarDayFormatStyle = .short) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: timeZoneIdentifier)
        
        switch style {
        case .short:
            formatter.dateFormat = "EEE, MMM d"
        case .medium:
            formatter.dateFormat = "EEEE, MMMM d, yyyy"
        case .long:
            formatter.dateFormat = "EEEE, MMMM d, yyyy h:mm a"
        case .dateOnly:
            formatter.dateFormat = "MMMM d, yyyy"
        }
        
        return formatter.string(from: date)
    }
}

/// Format style for calendar day display.
enum CalendarDayFormatStyle {
    case short       // "Sun, Dec 21"
    case medium      // "Sunday, December 21, 2024"
    case long        // "Sunday, December 21, 2024 3:30 PM"
    case dateOnly   // "December 21, 2024"
}

// MARK: - Week Helpers

/// A week of calendar days.
struct CalendarWeek {
    let startDate: CalendarDay  // Week start (user's configured first weekday)
    let days: [CalendarDay]
    
    init(startingAt startDay: CalendarDay, weekStartWeekday: Int = 1) {
        self.startDate = startDay
        
        // Find the actual week start (Sunday by default)
        var current = startDay
        while !current.isWeekday(weekStartWeekday) {
            current = current.previousDay
        }
        
        let actualStart = current
        
        // Get all 7 days of the week
        var days: [CalendarDay] = []
        for i in 0..<7 {
            days.append(actualStart.dayOffset(i))
        }
        
        self.days = days
    }
    
    /// Get the day at a specific weekday (1=Sunday...7=Saturday).
    func day(weekday: Int) -> CalendarDay? {
        days.first { $0.weekday == weekday }
    }
    
    /// Get the day at a specific index (0=week start...).
    func day(at index: Int) -> CalendarDay? {
        days.indices.contains(index) ? days[index] : nil
    }
    
    /// Check if a day is in this week.
    func contains(_ day: CalendarDay) -> Bool {
        days.contains(day)
    }
    
    /// Get the week number within a year.
    var weekNumber: Int {
        Calendar.current.component(.weekOfYear, from: startDate.date)
    }
    
    /// Get the year of this week.
    var year: Int {
        Calendar.current.component(.year, from: startDate.date)
    }
}

// MARK: - Date Range Helpers

/// A range of calendar days.
struct CalendarDayRange {
    let start: CalendarDay
    let end: CalendarDay
    
    init(start: CalendarDay, end: CalendarDay) {
        self.start = start
        self.end = end
    }
    
    /// Get all days in the range (inclusive).
    var days: [CalendarDay] {
        var result: [CalendarDay] = []
        var current = start
        
        while !current.isAfter(end) {
            result.append(current)
            current = current.nextDay
        }
        
        return result
    }
    
    /// Get the number of days in the range.
    var count: Int {
        let dayDifference = Calendar.current.dateComponents([.day], from: start.date, to: end.date).day ?? 0
        return dayDifference + 1  // Inclusive range
    }
    
    /// Check if a day is in the range.
    func contains(_ day: CalendarDay) -> Bool {
        day.isBetween(start, end)
    }
    
    /// Check if the range overlaps with another range.
    func overlaps(_ other: CalendarDayRange) -> Bool {
        !(!start.isAfter(other.end) && !end.isBefore(other.start))
    }
}

// MARK: - DST Handling

/// Helper for handling Daylight Saving Time transitions.
enum DSTHelper {
    /// Check if a date falls on a DST transition day.
    static func isDSTTransition(_ date: Date, timeZone: TimeZone = .current) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.hour], from: date)
        
        // DST transitions typically happen at 2:00 AM
        return components.hour == 2
    }
    
    /// Get the UTC offset for a date in a time zone.
    static func utcOffset(for date: Date, timeZone: TimeZone = .current) -> Int {
        timeZone.secondsFromGMT(for: date)
    }
    
    /// Check if DST is in effect for a date.
    static func isDST(_ date: Date, timeZone: TimeZone = .current) -> Bool {
        timeZone.isDaylightSavingTime(for: date)
    }
    
    /// Add days while respecting DST transitions.
    static func addDays(_ date: Date, _ days: Int, timeZone: TimeZone = .current) -> Date {
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        
        // Set the hour to noon to avoid DST transition issues
        var components = calendar.dateComponents([.year, .month, .day], from: date)
        components.hour = 12
        
        if let noonDate = calendar.date(from: components) {
            return calendar.date(byAdding: .day, value: days, to: noonDate) ?? date
        }
        
        return calendar.date(byAdding: .day, value: days, to: date) ?? date
    }
}

// MARK: - Time Zone Helpers

extension TimeZone {
    /// Get the identifier for a time zone, or "UTC" if nil.
    static func identifierOrUTC(_ identifier: String?) -> String {
        identifier ?? "UTC"
    }
    
    /// Create a time zone from identifier, falling back to current.
    static func safeTimeZone(_ identifier: String) -> TimeZone {
        TimeZone(identifier: identifier) ?? .current
    }
}

// MARK: - Date Components Helpers

extension Date {
    /// Get the calendar day components for this date.
    func calendarDayComponents(calendar: Calendar = .current) -> (year: Int, month: Int, day: Int, weekday: Int) {
        let components = calendar.dateComponents([.year, .month, .day, .weekday], from: self)
        return (
            components.year ?? 0,
            components.month ?? 1,
            components.day ?? 1,
            components.weekday ?? 1
        )
    }
    
    /// Check if this date is on a specific weekday.
    func isWeekday(_ weekday: Int, calendar: Calendar = .current) -> Bool {
        calendar.component(.weekday, from: self) == weekday
    }
    
    /// Get the start of day in a specific time zone.
    func startOfDay(in timeZone: TimeZone = .current, calendar: Calendar = .current) -> Date {
        var components = calendar.dateComponents([.year, .month, .day], from: self)
        components.timeZone = timeZone
        return calendar.date(from: components) ?? self
    }
    
    /// Get the end of day in a specific time zone.
    func endOfDay(in timeZone: TimeZone = .current, calendar: Calendar = .current) -> Date {
        let start = startOfDay(in: timeZone, calendar: calendar)
        let startOfNextDay = calendar.startOfDay(for: start)
        return startOfNextDay.addingTimeInterval(-0.001)
    }
}
