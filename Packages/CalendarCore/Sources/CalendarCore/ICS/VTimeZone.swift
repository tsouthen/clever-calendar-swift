import Foundation

/// The rules in a VTIMEZONE block: a set of STANDARD/DAYLIGHT observances, each with the
/// offset it switches to and when (DTSTART + RRULE/RDATE, on the wall clock before the switch).
///
/// Used only when a TZID is neither an IANA name nor a known Windows name (Outlook's
/// "Customized Time Zone", for example). Rather than evaluate these rules everywhere, we find
/// the IANA zone that behaves the same way, so the rest of the code deals only in `TimeZone`.
struct VTimeZoneDefinition {
    struct Observance {
        var start: LocalDateTime
        var offsetFrom: Int
        var offsetTo: Int
        var rules: [RecurrenceRule]
        var dates: [LocalDateTime]
    }

    struct Transition {
        var instant: Date
        var offsetFrom: Int
        var offsetTo: Int
    }

    var observances: [Observance]

    init?(_ component: ICSComponent) {
        observances = component.children.compactMap { child -> Observance? in
            guard child.name == "STANDARD" || child.name == "DAYLIGHT",
                  let startValue = child.first("DTSTART").flatMap({ ICSDateValue.parse($0.value, zone: nil) }),
                  let offsetFrom = child.first("TZOFFSETFROM").flatMap({ Self.parseOffset($0.value) }),
                  let offsetTo = child.first("TZOFFSETTO").flatMap({ Self.parseOffset($0.value) })
            else { return nil }
            let start: LocalDateTime = switch startValue {
            case .date(let date): LocalDateTime(date: date)
            case .dateTime(let time, _): time
            }
            let dates = child.all("RDATE").flatMap { $0.value.split(separator: ",") }.compactMap { item -> LocalDateTime? in
                switch ICSDateValue.parse(item, zone: nil) {
                case .date(let date)?: LocalDateTime(date: date, hour: start.hour, minute: start.minute, second: start.second)
                case .dateTime(let time, _)?: time
                case nil: nil
                }
            }
            return Observance(
                start: start,
                offsetFrom: offsetFrom,
                offsetTo: offsetTo,
                rules: child.all("RRULE").compactMap { RecurrenceRule(icsValue: $0.value) },
                dates: dates
            )
        }
        if observances.isEmpty { return nil }
    }

    /// Parses `-0500`, `+0530` or `+053045` into seconds east of UTC.
    static func parseOffset(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let sign = trimmed.first, sign == "+" || sign == "-" else { return nil }
        let digits = trimmed.dropFirst()
        guard digits.count == 4 || digits.count == 6, digits.allSatisfy(\.isNumber) else { return nil }
        let value = Array(digits).map { Int(String($0))! }
        let seconds = (value[0] * 10 + value[1]) * 3600 + (value[2] * 10 + value[3]) * 60
            + (digits.count == 6 ? value[4] * 10 + value[5] : 0)
        return sign == "-" ? -seconds : seconds
    }

    /// All offset changes from the start of `fromYear` to the end of `toYear`, in order.
    func transitions(fromYear: Int, toYear: Int) -> [Transition] {
        let upperBound = LocalDateTime(date: CivilDate(year: toYear, month: 12, day: 31), hour: 23, minute: 59, second: 59)
        var result: [Transition] = []
        for observance in observances where observance.start.date.year <= toYear {
            var walls: [LocalDateTime] = observance.rules.isEmpty ? [observance.start] : []
            for rule in observance.rules {
                var start = observance.start
                // Windows/Outlook rules start in 1601; skip ahead rather than iterate 400 years.
                // A shifted start becomes a spurious onset, so keep it well before `fromYear`.
                if rule.frequency == .yearly, rule.interval == 1, rule.count == nil, start.date.year < fromYear - 2 {
                    start.date = CivilDate(year: fromYear - 2, month: start.date.month, day: min(start.date.day, 28))
                }
                let until: LocalDateTime? = rule.until.map { value in
                    switch value {
                    case .date(let date): LocalDateTime(date: date, hour: 23, minute: 59, second: 59)
                    case .dateTime(let time, .utc): LocalDateTime(wallSeconds: time.wallSeconds + observance.offsetFrom)
                    case .dateTime(let time, _): time
                    }
                }
                walls += RecurrenceIterator.starts(of: rule, from: start, until: until, upperBound: upperBound)
            }
            walls += observance.dates.filter { $0 <= upperBound }
            for wall in walls {
                let instant = Date(timeIntervalSince1970: TimeInterval(wall.wallSeconds - observance.offsetFrom))
                result.append(Transition(instant: instant, offsetFrom: observance.offsetFrom, offsetTo: observance.offsetTo))
            }
        }
        return result.sorted { $0.instant < $1.instant }
    }

    /// The IANA zone that matches these rules throughout `year`, trying `candidates` in order.
    ///
    /// If none matches exactly, takes the closest one, provided it agrees for most of the
    /// year: VTIMEZONE rules and the system's time zone data can disagree about recent
    /// changes (B.C.'s permanent daylight time, for one), and the real zone is still the best
    /// answer then. Otherwise falls back to a fixed-offset zone for the offset at `reference`.
    func equivalentZoneIdentifier(year: Int, reference: Date, candidates: [String]) -> String? {
        let transitions = transitions(fromYear: year - 1, toYear: year + 1)
        func offset(at instant: Date) -> Int {
            if let last = transitions.last(where: { $0.instant <= instant }) { return last.offsetTo }
            return transitions.first?.offsetFrom ?? observances[0].offsetTo
        }
        // Twice a month at noon UTC catches any DST schedule.
        let samples = (1...12).flatMap { month in
            [1, 15].map { day in
                LocalDateTime(date: CivilDate(year: year, month: month, day: day), hour: 12).instant(in: TimeZone(identifier: "UTC")!)
            }
        }
        let expected = samples.map(offset(at:))
        var best: (identifier: String, score: Int)?
        for identifier in candidates {
            guard let zone = TimeZone(identifier: identifier) else { continue }
            let score = zip(samples, expected).count { zone.secondsFromGMT(for: $0) == $1 }
            if score == samples.count { return identifier }
            if score > (best?.score ?? 0) { best = (identifier, score) }
        }
        if let best, best.score * 4 >= samples.count * 3 {
            return best.identifier
        }
        return TimeZone(secondsFromGMT: offset(at: reference))?.identifier
    }
}
