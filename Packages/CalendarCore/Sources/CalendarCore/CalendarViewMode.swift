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
    /// - Work week is five days from `workWeekStart` (Foundation numbering, 1 = Sunday … 7 =
    ///   Saturday), placed to line up with that same week: it starts on that weekday within the
    ///   week, or the one just before the week when that day falls in the week's last two days
    ///   (e.g. a Sunday start in a Monday-first week), so most of it overlaps week view.
    /// - Month is the calendar month (the month grid pads to whole weeks separately).
    public func visibleInterval(containing date: Date, calendar: Calendar = .current, workWeekStart: Int = 2) -> DateInterval {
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
            let offset = (workWeekStart - calendar.component(.weekday, from: week.start) + 7) % 7
            let start = calendar.date(byAdding: .day, value: offset >= 5 ? offset - 7 : offset, to: week.start)!
            return DateInterval(start: start, end: calendar.date(byAdding: .day, value: 5, to: start)!)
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

    /// The locale's usual first working day: the day after its weekend (Monday where the
    /// weekend is Saturday–Sunday, Sunday where it's Friday–Saturday). Monday if the calendar
    /// knows no weekend.
    public static func defaultWorkWeekStart(calendar: Calendar = .current, now: Date = .now) -> Int {
        guard let weekend = calendar.nextWeekend(startingAfter: now) else { return 2 }
        return calendar.component(.weekday, from: weekend.end)
    }
}
