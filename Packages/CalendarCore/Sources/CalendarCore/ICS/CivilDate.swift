import Foundation

/// Day of the week, numbered like Foundation's `Calendar` minus one (Sunday = 0).
public enum Weekday: Int, Codable, Sendable, CaseIterable, Comparable {
    case sunday = 0, monday, tuesday, wednesday, thursday, friday, saturday

    public static func < (lhs: Weekday, rhs: Weekday) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Parses the two-letter iCalendar code (`SU`, `MO`, …).
    init?(icsCode: some StringProtocol) {
        switch icsCode.uppercased() {
        case "SU": self = .sunday
        case "MO": self = .monday
        case "TU": self = .tuesday
        case "WE": self = .wednesday
        case "TH": self = .thursday
        case "FR": self = .friday
        case "SA": self = .saturday
        default: return nil
        }
    }
}

/// A calendar date with no time or time zone (proleptic Gregorian).
///
/// Recurrence expansion works on these and on `LocalDateTime` so it can step through days
/// with plain integer arithmetic, independent of time zones and DST.
public struct CivilDate: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Creates the date `dayNumber` days after 1970-01-01.
    public init(dayNumber: Int) {
        // Howard Hinnant's civil_from_days.
        let z = dayNumber + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        self.init(year: yoe + era * 400 + (m <= 2 ? 1 : 0), month: m, day: d)
    }

    /// Days since 1970-01-01 (negative before).
    public var dayNumber: Int {
        // Howard Hinnant's days_from_civil.
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    public var weekday: Weekday {
        // 1970-01-01 was a Thursday.
        Weekday(rawValue: floorMod(dayNumber + 4, 7))!
    }

    /// 1-based day of the year.
    public var dayOfYear: Int {
        dayNumber - CivilDate(year: year, month: 1, day: 1).dayNumber + 1
    }

    public func adding(days: Int) -> CivilDate {
        CivilDate(dayNumber: dayNumber + days)
    }

    public var isValid: Bool {
        (1...12).contains(month) && day >= 1 && day <= Self.daysInMonth(year: year, month: month)
    }

    public static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    public static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 2: isLeapYear(year) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    public static func daysInYear(_ year: Int) -> Int {
        isLeapYear(year) ? 366 : 365
    }

    public static func < (lhs: CivilDate, rhs: CivilDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }
}

/// A wall-clock date and time with no time zone attached.
public struct LocalDateTime: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public var date: CivilDate
    public var hour: Int
    public var minute: Int
    public var second: Int

    public init(date: CivilDate, hour: Int = 0, minute: Int = 0, second: Int = 0) {
        self.date = date
        self.hour = hour
        self.minute = minute
        self.second = second
    }

    /// Seconds since 1970-01-01T00:00:00 on the wall clock (not an instant).
    var wallSeconds: Int {
        date.dayNumber * 86_400 + hour * 3600 + minute * 60 + second
    }

    init(wallSeconds: Int) {
        let days = floorDiv(wallSeconds, 86_400)
        let rem = wallSeconds - days * 86_400
        self.init(date: CivilDate(dayNumber: days), hour: rem / 3600, minute: rem % 3600 / 60, second: rem % 60)
    }

    /// The wall-clock time of `instant` as seen in `zone`.
    public init(_ instant: Date, in zone: TimeZone) {
        let utc = Int(instant.timeIntervalSince1970.rounded(.down))
        self.init(wallSeconds: utc + zone.secondsFromGMT(for: instant))
    }

    /// The instant this wall-clock time denotes in `zone`.
    ///
    /// Ambiguous times (DST fall-back) resolve to one of the two instants; times skipped by
    /// a DST spring-forward resolve to the same wall time shifted forward by the gap.
    public func instant(in zone: TimeZone) -> Date {
        func offset(_ utc: Int) -> Int {
            zone.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(utc)))
        }
        let wall = wallSeconds
        let firstOffset = offset(wall)
        var utc = wall - firstOffset
        let secondOffset = offset(utc)
        if secondOffset != firstOffset {
            let alternative = wall - secondOffset
            if offset(alternative) == secondOffset {
                utc = alternative
            }
        }
        return Date(timeIntervalSince1970: TimeInterval(utc))
    }

    public static func < (lhs: LocalDateTime, rhs: LocalDateTime) -> Bool {
        lhs.wallSeconds < rhs.wallSeconds
    }

    public var description: String {
        String(format: "%@T%02d:%02d:%02d", date.description, hour, minute, second)
    }
}

func floorDiv(_ a: Int, _ b: Int) -> Int {
    a >= 0 ? a / b : (a - b + 1) / b
}

func floorMod(_ a: Int, _ b: Int) -> Int {
    let m = a % b
    return m < 0 ? m + b : m
}
