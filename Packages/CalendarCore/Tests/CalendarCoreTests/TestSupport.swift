import Foundation
@testable import CalendarCore

enum TestZones {
    static let newYork = TimeZone(identifier: "America/New_York")!
    // Not Vancouver: B.C. stays on UTC-7 from Nov 2026 (tzdata 2026f), so it no longer exercises DST.
    static let losAngeles = TimeZone(identifier: "America/Los_Angeles")!
    static let utc = TimeZone(identifier: "UTC")!
}

/// "20261213" or "20261213T0930" → instant in `zone`.
func instant(_ text: String, _ zone: TimeZone) -> Date {
    switch ICSDateValue.parse(text, zone: nil)! {
    case .date(let date): LocalDateTime(date: date).instant(in: zone)
    case .dateTime(let time, _): time.instant(in: zone)
    }
}

/// Formats an instant as "yyyyMMddTHHmm" on `zone`'s wall clock.
func stamp(_ date: Date, _ zone: TimeZone) -> String {
    let t = LocalDateTime(date, in: zone)
    return String(format: "%04d%02d%02dT%02d%02d", t.date.year, t.date.month, t.date.day, t.hour, t.minute)
}

/// Wraps VEVENT bodies in a VCALENDAR.
func calendar(_ events: String...) -> String {
    "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Test//EN\r\n"
        + events.map { "BEGIN:VEVENT\r\n\($0.trimmingCharacters(in: .newlines))\r\nEND:VEVENT\r\n" }.joined()
        + "END:VCALENDAR\r\n"
}

func occurrences(
    _ ics: String,
    from: String,
    to: String,
    zone: TimeZone = TestZones.newYork
) throws -> [EventOccurrence] {
    let parsed = try ICSParser.parse(ics)
    return EventExpander.occurrences(
        of: parsed.events,
        in: DateInterval(start: instant(from, zone), end: instant(to, zone)),
        localTimeZone: zone
    )
}
