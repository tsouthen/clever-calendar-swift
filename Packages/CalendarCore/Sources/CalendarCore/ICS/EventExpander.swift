import Foundation

/// One concrete occurrence of an event, ready to display.
public struct EventOccurrence: Identifiable, Hashable, Sendable {
    /// Stable across refreshes: the UID plus the instance's original start.
    public var id: String
    public var uid: String
    public var title: String?
    public var location: String?
    public var notes: String?
    public var url: String?
    /// For all-day events, local midnight of the first day.
    public var start: Date
    /// Exclusive. For all-day events, local midnight after the last day.
    public var end: Date
    public var isAllDay: Bool
    public var status: EventStatus
    /// False for `TRANSP:TRANSPARENT` events.
    public var isBusy: Bool
    public var categories: [String] = []
}

/// Expands parsed events into the occurrences that overlap a date range.
///
/// Time handling (see docs/plan-v1.md):
/// - Recurrences are expanded on the wall clock of DTSTART's zone, so a 9:00 meeting stays at
///   9:00 across DST changes.
/// - Floating times use `localTimeZone` (TZIDs are resolved at parse time; see `TimeZoneNormalizer`).
/// - A recurring event whose DTSTART is in UTC is expanded on the local wall clock.
public enum EventExpander {
    public static func occurrences(
        of events: [ICSEvent],
        in range: DateInterval,
        localTimeZone: TimeZone = .current
    ) -> [EventOccurrence] {
        var expander = Expander(local: localTimeZone, range: range)
        var groups: [String: [ICSEvent]] = [:]
        for event in events { groups[event.uid, default: []].append(event) }

        var results: [EventOccurrence] = []
        for (_, group) in groups {
            let overrides = group.filter { $0.recurrenceID != nil }
            let master = group.filter { $0.recurrenceID == nil }.max { $0.sequence < $1.sequence }
            if let master {
                guard master.status != .cancelled else { continue }
                results += expander.expand(master: master, overrides: overrides)
            }
            for override in overrides where override.status != .cancelled {
                if let occurrence = expander.single(override) { results.append(occurrence) }
            }
        }
        return results.sorted {
            ($0.start, $0.isAllDay ? 0 : 1, $0.title ?? "", $0.id) < ($1.start, $1.isAllDay ? 0 : 1, $1.title ?? "", $1.id)
        }
    }
}

private struct Expander {
    let local: TimeZone
    let range: DateInterval
    private var zones: [String: TimeZone] = [:]
    private let utc = TimeZone(identifier: "UTC")!

    init(local: TimeZone, range: DateInterval) {
        self.local = local
        self.range = range
    }

    /// Where an event sits: its wall-clock start and the zone that wall clock belongs to.
    struct Anchor {
        var zone: TimeZone
        var wall: LocalDateTime
        var isAllDay: Bool
    }

    /// How long each occurrence lasts: nominal days (DST-safe) plus exact seconds.
    struct Length {
        var days: Int
        var seconds: Int
    }

    mutating func zone(for ref: ICSTimeZoneRef) -> TimeZone {
        switch ref {
        case .utc: return utc
        case .floating: return local
        case .identifier(let id):
            if let cached = zones[id] { return cached }
            let zone = TimeZone(identifier: id) ?? local
            zones[id] = zone
            return zone
        }
    }

    mutating func instant(of value: ICSDateValue) -> Date {
        switch value {
        case .date(let date): LocalDateTime(date: date).instant(in: local)
        case .dateTime(let time, let ref): time.instant(in: zone(for: ref))
        }
    }

    mutating func anchor(for value: ICSDateValue) -> Anchor {
        switch value {
        case .date(let date):
            return Anchor(zone: local, wall: LocalDateTime(date: date), isAllDay: true)
        case .dateTime(let time, .utc):
            return Anchor(zone: local, wall: LocalDateTime(time.instant(in: utc), in: local), isAllDay: false)
        case .dateTime(let time, let ref):
            return Anchor(zone: zone(for: ref), wall: time, isAllDay: false)
        }
    }

    mutating func length(of event: ICSEvent, anchor: Anchor) -> Length {
        if anchor.isAllDay {
            var days = 1
            if case .date(let end)? = event.end {
                days = end.dayNumber - anchor.wall.date.dayNumber
            } else if let end = event.end {
                let seconds = instant(of: end).timeIntervalSince(instant(of: event.start))
                days = Int((seconds / 86_400).rounded(.up))
            } else if let duration = event.duration {
                days = duration.days + Int((Double(duration.seconds) / 86_400).rounded(.up))
            }
            return Length(days: max(1, days), seconds: 0)
        }
        if let end = event.end {
            let seconds = Int(instant(of: end).timeIntervalSince(instant(of: event.start)))
            return Length(days: 0, seconds: max(0, seconds))
        }
        if let duration = event.duration {
            return Length(days: max(0, duration.days), seconds: max(0, duration.seconds))
        }
        return Length(days: 0, seconds: 0)
    }

    /// The concrete start/end for an occurrence starting at `wall`.
    func interval(wall: LocalDateTime, anchor: Anchor, length: Length) -> (Date, Date) {
        if anchor.isAllDay {
            let start = LocalDateTime(date: wall.date).instant(in: local)
            let end = LocalDateTime(date: wall.date.adding(days: length.days)).instant(in: local)
            return (start, end)
        }
        let start = wall.instant(in: anchor.zone)
        var end = start
        if length.days > 0 {
            var endWall = wall
            endWall.date = wall.date.adding(days: length.days)
            end = endWall.instant(in: anchor.zone)
        }
        return (start, end.addingTimeInterval(TimeInterval(length.seconds)))
    }

    func overlapsRange(_ start: Date, _ end: Date) -> Bool {
        start < range.end && (end > range.start || (end == start && start >= range.start))
    }

    func occurrenceID(uid: String, originalStart: Date) -> String {
        "\(uid)@\(Int(originalStart.timeIntervalSince1970))"
    }

    func makeOccurrence(_ event: ICSEvent, start: Date, end: Date, isAllDay: Bool, originalStart: Date) -> EventOccurrence {
        EventOccurrence(
            id: occurrenceID(uid: event.uid, originalStart: originalStart),
            uid: event.uid,
            title: event.summary,
            location: event.location,
            notes: event.notes,
            url: event.url,
            start: start,
            end: end,
            isAllDay: isAllDay,
            status: event.status,
            isBusy: !event.isTransparent,
            categories: event.categories
        )
    }

    /// A one-off event or an override instance.
    mutating func single(_ event: ICSEvent) -> EventOccurrence? {
        let anchor = anchor(for: event.start)
        let (start, end) = interval(wall: anchor.wall, anchor: anchor, length: length(of: event, anchor: anchor))
        guard overlapsRange(start, end) else { return nil }
        let original = event.recurrenceID.map { instant(of: $0) } ?? start
        return makeOccurrence(event, start: start, end: end, isAllDay: anchor.isAllDay, originalStart: original)
    }

    mutating func expand(master: ICSEvent, overrides: [ICSEvent]) -> [EventOccurrence] {
        let anchor = anchor(for: master.start)
        let length = length(of: master, anchor: anchor)

        // Start times on the anchor's wall clock.
        var walls: [LocalDateTime]
        if master.recurrenceRules.isEmpty {
            walls = [anchor.wall]
        } else {
            // Generous bounds; exact overlap is checked per occurrence below.
            let upper = LocalDateTime(range.end, in: anchor.zone).date.adding(days: 1)
            let upperBound = LocalDateTime(date: upper, hour: 23, minute: 59, second: 59)
            walls = []
            for rule in master.recurrenceRules {
                walls += RecurrenceIterator.starts(
                    of: rule,
                    from: anchor.wall,
                    until: rule.until.map { untilWall($0, anchor: anchor) },
                    upperBound: upperBound
                )
            }
        }
        for rdate in master.recurrenceDates {
            switch rdate {
            case .date(let date):
                walls.append(LocalDateTime(date: date, hour: anchor.wall.hour, minute: anchor.wall.minute, second: anchor.wall.second))
            case .dateTime:
                walls.append(LocalDateTime(instant(of: rdate), in: anchor.zone))
            }
        }

        // Instances removed by EXDATE or replaced by an override. Match on the exact instant,
        // or on the day when the series has at most one instance per day (producers don't
        // always write EXDATE/RECURRENCE-ID in the same zone as DTSTART).
        let removed = master.exceptionDates + overrides.compactMap(\.recurrenceID)
        var removedInstants = Set<Date>()
        var removedDays = Set<CivilDate>()
        for value in removed {
            removedInstants.insert(instant(of: value))
            switch value {
            case .date(let date): removedDays.insert(date)
            case .dateTime: removedDays.insert(LocalDateTime(instant(of: value), in: anchor.zone).date)
            }
        }
        let onePerDay = master.recurrenceRules.allSatisfy {
            $0.frequency >= .daily && $0.byHour.count <= 1 && $0.byMinute.count <= 1 && $0.bySecond.count <= 1
        }

        // Skip converting instances that end long before the range.
        let earliest = LocalDateTime(
            range.start.addingTimeInterval(-TimeInterval(length.days + 2) * 86_400 - TimeInterval(length.seconds)),
            in: anchor.zone
        )

        var results: [EventOccurrence] = []
        var seen = Set<LocalDateTime>()
        for wall in walls where wall >= earliest && seen.insert(wall).inserted {
            let (start, end) = interval(wall: wall, anchor: anchor, length: length)
            if removedInstants.contains(start) || (onePerDay && removedDays.contains(wall.date)) { continue }
            guard overlapsRange(start, end) else { continue }
            results.append(makeOccurrence(master, start: start, end: end, isAllDay: anchor.isAllDay, originalStart: start))
        }
        return results
    }

    /// UNTIL on the anchor's wall clock. A DATE until includes that whole day.
    mutating func untilWall(_ until: ICSDateValue, anchor: Anchor) -> LocalDateTime {
        switch until {
        case .date(let date):
            return LocalDateTime(date: date, hour: 23, minute: 59, second: 59)
        case .dateTime(let time, .floating):
            return time
        case .dateTime:
            return LocalDateTime(instant(of: until), in: anchor.zone)
        }
    }
}
