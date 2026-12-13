import Foundation

/// The calendar presentations the app offers.
public enum CalendarViewMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case agenda
    case day
    case workWeek
    case week
    case month

    public var id: Self { self }

    /// Number of days the agenda view shows, starting from the selected date.
    public static let agendaDayCount = 14

    /// The span of time this mode shows for the given date.
    ///
    /// - Week follows the calendar's `firstWeekday` (the user's locale).
    /// - Work week is Monday–Friday within that same week, so it always lines up with week view.
    /// - Month is the calendar month (the month grid pads to whole weeks separately).
    public func visibleInterval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        let startOfDay = calendar.startOfDay(for: date)
        switch self {
        case .agenda:
            return DateInterval(start: startOfDay, end: calendar.date(byAdding: .day, value: Self.agendaDayCount, to: startOfDay)!)
        case .day:
            return DateInterval(start: startOfDay, end: calendar.date(byAdding: .day, value: 1, to: startOfDay)!)
        case .week:
            return calendar.dateInterval(of: .weekOfYear, for: date)!
        case .workWeek:
            let week = calendar.dateInterval(of: .weekOfYear, for: date)!
            let monday = Self.monday(in: week, calendar: calendar)
            return DateInterval(start: monday, end: calendar.date(byAdding: .day, value: 5, to: monday)!)
        case .month:
            return calendar.dateInterval(of: .month, for: date)!
        }
    }

    /// Moves `date` one page forward (`by: 1`) or back (`by: -1`) in this mode.
    public func step(_ date: Date, by direction: Int, calendar: Calendar = .current) -> Date {
        switch self {
        case .day:
            return calendar.date(byAdding: .day, value: direction, to: date)!
        case .week, .workWeek:
            return calendar.date(byAdding: .weekOfYear, value: direction, to: date)!
        case .month:
            return calendar.date(byAdding: .month, value: direction, to: date)!
        case .agenda:
            return calendar.date(byAdding: .day, value: direction * Self.agendaDayCount, to: date)!
        }
    }

    /// The days a month grid shows: whole weeks (per the locale's first weekday) covering the
    /// month of `date`, so 4–6 rows.
    public static func monthGridInterval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        let month = calendar.dateInterval(of: .month, for: date)!
        let firstWeek = calendar.dateInterval(of: .weekOfYear, for: month.start)!
        let lastDay = calendar.date(byAdding: .day, value: -1, to: month.end)!
        let lastWeek = calendar.dateInterval(of: .weekOfYear, for: lastDay)!
        return DateInterval(start: firstWeek.start, end: lastWeek.end)
    }

    /// The start of each day in `interval`.
    public static func days(in interval: DateInterval, calendar: Calendar = .current) -> [Date] {
        var days: [Date] = []
        var day = calendar.startOfDay(for: interval.start)
        while day < interval.end {
            days.append(day)
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return days
    }

    private static func monday(in week: DateInterval, calendar: Calendar) -> Date {
        var day = week.start
        // Weekday 2 is Monday in Foundation's numbering (1 = Sunday).
        while calendar.component(.weekday, from: day) != 2 {
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return day
    }
}
