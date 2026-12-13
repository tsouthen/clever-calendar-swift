import Foundation

/// A parsed RRULE (RFC 5545 §3.3.10).
public struct RecurrenceRule: Hashable, Codable, Sendable {
    public enum Frequency: String, Codable, Sendable, Comparable {
        case secondly, minutely, hourly, daily, weekly, monthly, yearly

        private var rank: Int {
            switch self {
            case .secondly: 0
            case .minutely: 1
            case .hourly: 2
            case .daily: 3
            case .weekly: 4
            case .monthly: 5
            case .yearly: 6
            }
        }

        public static func < (lhs: Frequency, rhs: Frequency) -> Bool { lhs.rank < rhs.rank }
    }

    /// A BYDAY entry such as `MO`, `1FR` or `-1SU`.
    public struct WeekdayNumber: Hashable, Codable, Sendable {
        public var ordinal: Int?
        public var weekday: Weekday

        public init(_ weekday: Weekday, ordinal: Int? = nil) {
            self.weekday = weekday
            self.ordinal = ordinal
        }
    }

    public var frequency: Frequency
    public var interval: Int = 1
    public var count: Int?
    public var until: ICSDateValue?
    public var bySecond: [Int] = []
    public var byMinute: [Int] = []
    public var byHour: [Int] = []
    public var byDay: [WeekdayNumber] = []
    public var byMonthDay: [Int] = []
    public var byYearDay: [Int] = []
    public var byWeekNumber: [Int] = []
    public var byMonth: [Int] = []
    public var bySetPosition: [Int] = []
    public var weekStart: Weekday = .monday

    public init(frequency: Frequency) {
        self.frequency = frequency
    }

    /// Parses an RRULE value such as `FREQ=WEEKLY;BYDAY=MO,WE;UNTIL=20261231T000000Z`.
    /// Returns nil when FREQ is missing or invalid; unknown parts are ignored.
    public init?(icsValue: String) {
        var frequency: Frequency?
        var rule = RecurrenceRule(frequency: .daily)
        func integers(_ value: Substring) -> [Int] {
            value.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }.filter { $0 != 0 }
        }
        for part in icsValue.split(separator: ";") {
            let pieces = part.split(separator: "=", maxSplits: 1)
            guard pieces.count == 2 else { continue }
            let key = pieces[0].trimmingCharacters(in: .whitespaces).uppercased()
            let value = pieces[1]
            switch key {
            case "FREQ": frequency = Frequency(rawValue: value.trimmingCharacters(in: .whitespaces).lowercased())
            case "INTERVAL": rule.interval = max(1, Int(value) ?? 1)
            case "COUNT": rule.count = Int(value)
            case "UNTIL": rule.until = ICSDateValue.parse(value, zone: nil)
            case "BYSECOND": rule.bySecond = value.split(separator: ",").compactMap { Int($0) }
            case "BYMINUTE": rule.byMinute = value.split(separator: ",").compactMap { Int($0) }
            case "BYHOUR": rule.byHour = value.split(separator: ",").compactMap { Int($0) }
            case "BYMONTHDAY": rule.byMonthDay = integers(value)
            case "BYYEARDAY": rule.byYearDay = integers(value)
            case "BYWEEKNO": rule.byWeekNumber = integers(value)
            case "BYMONTH": rule.byMonth = integers(value)
            case "BYSETPOS": rule.bySetPosition = integers(value)
            case "WKST": rule.weekStart = Weekday(icsCode: value.trimmingCharacters(in: .whitespaces)) ?? .monday
            case "BYDAY":
                rule.byDay = value.split(separator: ",").compactMap { item in
                    let item = item.trimmingCharacters(in: .whitespaces)
                    guard item.count >= 2, let weekday = Weekday(icsCode: item.suffix(2)) else { return nil }
                    let prefix = item.dropLast(2)
                    if prefix.isEmpty { return WeekdayNumber(weekday) }
                    guard let ordinal = Int(prefix), ordinal != 0 else { return nil }
                    return WeekdayNumber(weekday, ordinal: ordinal)
                }
            default: break
            }
        }
        guard let frequency else { return nil }
        rule.frequency = frequency
        self = rule
    }
}

/// Generates the wall-clock start times of a recurrence rule.
///
/// Follows RFC 5545: BYxxx parts expand or limit according to the frequency, BYSETPOS picks
/// from each period's sorted candidates, invalid dates (Feb 30) are skipped, and DTSTART is
/// always the first occurrence and counts toward COUNT. SECONDLY and MINUTELY rules aren't
/// expanded (only DTSTART is produced); they don't occur in practice for calendar events.
enum RecurrenceIterator {
    /// - Parameters:
    ///   - start: DTSTART as wall-clock time in the expansion zone.
    ///   - until: UNTIL converted to the same wall clock (inclusive), if any.
    ///   - upperBound: stop once occurrences pass this wall time.
    static func starts(
        of rule: RecurrenceRule,
        from start: LocalDateTime,
        until: LocalDateTime?,
        upperBound: LocalDateTime
    ) -> [LocalDateTime] {
        var results: [LocalDateTime] = []

        /// Records an occurrence; returns false when iteration should stop.
        func emit(_ time: LocalDateTime) -> Bool {
            if let until, time > until { return false }
            if time > upperBound { return false }
            results.append(time)
            if let count = rule.count, results.count >= count { return false }
            return true
        }

        guard emit(start), rule.frequency >= .hourly else { return results }

        let frequency = rule.frequency
        let interval = max(1, rule.interval)
        let byWeekNumber = rule.byWeekNumber
        let byYearDay = rule.byYearDay
        let byDay = rule.byDay
        var byMonth = rule.byMonth
        var byMonthDay = rule.byMonthDay
        var effectiveByDay = byDay

        // When no day-level rule is given, the day comes from DTSTART.
        if byWeekNumber.isEmpty && byYearDay.isEmpty && byMonthDay.isEmpty && byDay.isEmpty {
            switch frequency {
            case .yearly:
                if byMonth.isEmpty { byMonth = [start.date.month] }
                byMonthDay = [start.date.day]
            case .monthly:
                byMonthDay = [start.date.day]
            case .weekly:
                effectiveByDay = [.init(start.date.weekday)]
            default:
                break
            }
        }

        let hours = rule.byHour.isEmpty ? [start.hour] : rule.byHour.filter { (0..<24).contains($0) }.sorted()
        let minutes = rule.byMinute.isEmpty ? [start.minute] : rule.byMinute.filter { (0..<60).contains($0) }.sorted()
        let seconds = rule.bySecond.isEmpty ? [start.second] : rule.bySecond.filter { (0..<61).contains($0) }.map { min($0, 59) }.sorted()
        let ordinalsUseMonth = frequency == .monthly || (frequency == .yearly && !byMonth.isEmpty)
        let ordinalsApply = frequency == .monthly || frequency == .yearly
        let weekStart = rule.weekStart.rawValue

        func week1Start(_ year: Int) -> Int {
            let jan1 = CivilDate(year: year, month: 1, day: 1)
            let offset = floorMod(jan1.weekday.rawValue - weekStart, 7)
            // Week 1 is the first week with at least four days in the year.
            return jan1.dayNumber - offset + (offset <= 3 ? 0 : 7)
        }

        func matchesWeekNumber(_ date: CivilDate) -> Bool {
            let dayNumber = date.dayNumber
            var year = date.year
            if dayNumber >= week1Start(year + 1) { year += 1 } else if dayNumber < week1Start(year) { year -= 1 }
            let first = week1Start(year)
            let weeksInYear = (week1Start(year + 1) - first) / 7
            let week = (dayNumber - first) / 7 + 1
            return byWeekNumber.contains { $0 > 0 ? $0 == week : weeksInYear + $0 + 1 == week }
        }

        func includes(_ date: CivilDate) -> Bool {
            if !byMonth.isEmpty && !byMonth.contains(date.month) { return false }
            if !byWeekNumber.isEmpty && !matchesWeekNumber(date) { return false }
            if !byYearDay.isEmpty {
                let total = CivilDate.daysInYear(date.year), day = date.dayOfYear
                if !byYearDay.contains(where: { $0 > 0 ? $0 == day : total + $0 + 1 == day }) { return false }
            }
            if !byMonthDay.isEmpty {
                let total = CivilDate.daysInMonth(year: date.year, month: date.month)
                if !byMonthDay.contains(where: { $0 > 0 ? $0 == date.day : total + $0 + 1 == date.day }) { return false }
            }
            if !effectiveByDay.isEmpty {
                let weekday = date.weekday
                let matched = effectiveByDay.contains { entry in
                    guard entry.weekday == weekday else { return false }
                    guard let ordinal = entry.ordinal, ordinalsApply else { return true }
                    let position: Int, total: Int
                    if ordinalsUseMonth {
                        position = date.day
                        total = CivilDate.daysInMonth(year: date.year, month: date.month)
                    } else {
                        position = date.dayOfYear
                        total = CivilDate.daysInYear(date.year)
                    }
                    return ordinal > 0 ? (position - 1) / 7 + 1 == ordinal : (total - position) / 7 + 1 == -ordinal
                }
                if !matched { return false }
            }
            return true
        }

        let startWeekBegin = start.date.dayNumber - floorMod(start.date.weekday.rawValue - weekStart, 7)
        let startMonthIndex = start.date.year * 12 + (start.date.month - 1)
        let startHourIndex = start.date.dayNumber * 24 + start.hour
        let lastDay = upperBound.date.dayNumber
        if let until, until < start { return results }

        var period = 0
        periods: while true {
            // The candidate days (as day numbers) and hours for this period.
            let days: Range<Int>
            var periodHours = hours
            switch frequency {
            case .yearly:
                let year = start.date.year + period * interval
                guard year <= 9999 else { break periods }
                days = byWeekNumber.isEmpty
                    ? CivilDate(year: year, month: 1, day: 1).dayNumber..<CivilDate(year: year + 1, month: 1, day: 1).dayNumber
                    : week1Start(year)..<week1Start(year + 1)
            case .monthly:
                let index = startMonthIndex + period * interval
                let year = index / 12, month = index % 12 + 1
                guard year <= 9999 else { break periods }
                let first = CivilDate(year: year, month: month, day: 1).dayNumber
                days = first..<(first + CivilDate.daysInMonth(year: year, month: month))
            case .weekly:
                let first = startWeekBegin + period * 7 * interval
                days = first..<(first + 7)
            case .daily:
                let day = start.date.dayNumber + period * interval
                days = day..<(day + 1)
            default: // hourly
                let hourIndex = startHourIndex + period * interval
                let day = floorDiv(hourIndex, 24)
                let hour = hourIndex - day * 24
                days = day..<(day + 1)
                periodHours = rule.byHour.isEmpty || rule.byHour.contains(hour) ? [hour] : []
            }
            if days.lowerBound > lastDay { break }

            var candidates: [LocalDateTime] = []
            for dayNumber in days {
                let date = CivilDate(dayNumber: dayNumber)
                guard includes(date) else { continue }
                for hour in periodHours {
                    for minute in minutes {
                        for second in seconds {
                            candidates.append(LocalDateTime(date: date, hour: hour, minute: minute, second: second))
                        }
                    }
                }
            }

            if !rule.bySetPosition.isEmpty, !candidates.isEmpty {
                let total = candidates.count
                let picked = Set(rule.bySetPosition.compactMap { position -> Int? in
                    let index = position > 0 ? position - 1 : total + position
                    return (0..<total).contains(index) ? index : nil
                })
                candidates = picked.sorted().map { candidates[$0] }
            }

            for candidate in candidates where candidate > start {
                if !emit(candidate) { break periods }
            }
            period += 1
        }
        return results
    }
}
