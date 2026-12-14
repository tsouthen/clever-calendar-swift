import Foundation

public enum EventStatus: String, Codable, Sendable {
    case confirmed, tentative, cancelled
}

/// A VEVENT as written in the file: either a one-off event, the master of a recurring series,
/// or an override of one instance (`recurrenceID` set).
///
/// `Codable` so parsed feeds can be cached and re-expanded without re-downloading.
public struct ICSEvent: Hashable, Codable, Sendable {
    public var uid: String
    public var summary: String?
    public var notes: String?
    public var location: String?
    public var url: String?
    public var start: ICSDateValue
    public var end: ICSDateValue?
    public var duration: ICSDuration?
    public var recurrenceRules: [RecurrenceRule] = []
    public var recurrenceDates: [ICSDateValue] = []
    public var exceptionDates: [ICSDateValue] = []
    public var recurrenceID: ICSDateValue?
    public var status: EventStatus = .confirmed
    /// `TRANSP:TRANSPARENT` — the event doesn't block time.
    public var isTransparent = false
    public var sequence = 0
    /// `CATEGORIES` names, in order, without duplicates.
    public var categories: [String] = []

    public init(uid: String, start: ICSDateValue) {
        self.uid = uid
        self.start = start
    }

    public var isRecurring: Bool {
        !recurrenceRules.isEmpty || !recurrenceDates.isEmpty
    }
}

/// The parsed contents of one or more VCALENDAR objects.
public struct ICSCalendar: Hashable, Codable, Sendable {
    /// `X-WR-CALNAME`, if present (Google sets it).
    public var name: String?
    /// `PRODID` of the first VCALENDAR, e.g. `-//Google Inc//Google Calendar 70.9054//EN`.
    public var productID: String?
    public var events: [ICSEvent]

    public init(name: String? = nil, productID: String? = nil, events: [ICSEvent]) {
        self.name = name
        self.productID = productID
        self.events = events
    }
}

public enum ICSParseError: Error, Equatable {
    /// The text contains no VCALENDAR (often an HTML error or login page).
    case notICalendar
}

public enum ICSParser {
    /// Parses iCalendar text. Lenient about malformed content: events without a usable DTSTART
    /// are skipped rather than failing the whole calendar.
    ///
    /// - Parameters:
    ///   - now: the year custom VTIMEZONE rules are matched against.
    ///   - localTimeZone: preferred when matching custom VTIMEZONE rules to an IANA zone.
    public static func parse(_ text: String, now: Date = .now, localTimeZone: TimeZone = .current) throws -> ICSCalendar {
        try parse(components: ICSReader.components(from: text), now: now, localTimeZone: localTimeZone)
    }

    /// Parses raw UTF-8 bytes as downloaded. Prefer this over decoding to `String` first:
    /// line folds can split multi-byte characters, which only rejoin correctly as bytes.
    public static func parse(_ data: Data, now: Date = .now, localTimeZone: TimeZone = .current) throws -> ICSCalendar {
        try parse(components: ICSReader.components(fromBytes: data), now: now, localTimeZone: localTimeZone)
    }

    private static func parse(components: [ICSComponent], now: Date, localTimeZone: TimeZone) throws -> ICSCalendar {
        let calendars = components.filter { $0.name == "VCALENDAR" }
        guard !calendars.isEmpty else { throw ICSParseError.notICalendar }

        var definitions: [String: ICSComponent] = [:]
        for calendar in calendars {
            for component in calendar.children where component.name == "VTIMEZONE" {
                if let tzid = component.first("TZID")?.value {
                    definitions[TimeZoneNormalizer.trim(tzid)] = component
                }
            }
        }
        var normalizer = TimeZoneNormalizer(definitions: definitions, referenceDate: now, preferredZone: localTimeZone)
        var events: [ICSEvent] = []
        for calendar in calendars {
            for component in calendar.children where component.name == "VEVENT" {
                if let event = event(from: component, normalizer: &normalizer) {
                    events.append(event)
                }
            }
        }
        return ICSCalendar(
            name: calendars.lazy.compactMap { $0.first("X-WR-CALNAME")?.textValue }.first,
            productID: calendars.first?.first("PRODID")?.value,
            events: events
        )
    }

    private static func dateValues(_ property: ICSProperty, normalizer: inout TimeZoneNormalizer) -> [ICSDateValue] {
        let zone = property.parameters["TZID"].map { normalizer.ref(for: $0) }
        let valueType = property.parameters["VALUE"]?.uppercased()
        return property.value.split(separator: ",").compactMap { item in
            // RDATE;VALUE=PERIOD:start/end — only the start matters here.
            let text = valueType == "PERIOD" ? item.split(separator: "/").first ?? item : item
            return ICSDateValue.parse(text, zone: zone, forceDate: valueType == "DATE")
        }
    }

    private static func event(from component: ICSComponent, normalizer: inout TimeZoneNormalizer) -> ICSEvent? {
        guard let startProperty = component.first("DTSTART"),
              let start = dateValues(startProperty, normalizer: &normalizer).first
        else { return nil }

        let summary = component.first("SUMMARY")?.textValue
        let uid = component.first("UID")?.value.trimmingCharacters(in: .whitespaces)
        var event = ICSEvent(uid: uid.flatMap { $0.isEmpty ? nil : $0 } ?? "generated-\(summary ?? "")-\(start)", start: start)
        event.summary = summary
        event.notes = component.first("DESCRIPTION")?.textValue
        event.location = component.first("LOCATION")?.textValue
        event.url = component.first("URL")?.value

        if let endProperty = component.first("DTEND") {
            event.end = dateValues(endProperty, normalizer: &normalizer).first
        } else if let duration = component.first("DURATION") {
            event.duration = ICSDuration(icsValue: duration.value)
        }

        event.recurrenceRules = component.all("RRULE").compactMap { RecurrenceRule(icsValue: $0.value) }
        event.recurrenceDates = component.all("RDATE").flatMap { dateValues($0, normalizer: &normalizer) }
        event.exceptionDates = component.all("EXDATE").flatMap { dateValues($0, normalizer: &normalizer) }
        if let recurrenceID = component.first("RECURRENCE-ID") {
            event.recurrenceID = dateValues(recurrenceID, normalizer: &normalizer).first
        }

        switch component.first("STATUS")?.value.trimmingCharacters(in: .whitespaces).uppercased() {
        case "CANCELLED": event.status = .cancelled
        case "TENTATIVE": event.status = .tentative
        default: event.status = .confirmed
        }
        event.isTransparent = component.first("TRANSP")?.value.trimmingCharacters(in: .whitespaces).uppercased() == "TRANSPARENT"
        event.sequence = component.first("SEQUENCE").flatMap { Int($0.value.trimmingCharacters(in: .whitespaces)) } ?? 0
        // Google's feeds tag events with "http://schemas.google.com/g/2005#event", a kind
        // marker from its old API; URLs are never meaningful categories, so they're dropped.
        for property in component.all("CATEGORIES") {
            for name in property.listValues where !name.contains("://") && !event.categories.contains(name) {
                event.categories.append(name)
            }
        }

        // Exchange/Outlook and Kopano can mark an all-day event with this flag while writing
        // midnight-to-midnight date-times in a zone instead of VALUE=DATE.
        if component.first("X-MICROSOFT-CDO-ALLDAYEVENT")?.value.trimmingCharacters(in: .whitespaces).uppercased() == "TRUE" {
            event.convertMidnightTimesToAllDay()
        }
        return event
    }
}

extension ICSEvent {
    /// Turns midnight date-times into dates, only when start (and end, if any) are both at
    /// midnight; a flagged event with real times is left alone.
    mutating func convertMidnightTimesToAllDay() {
        func midnightDate(_ value: ICSDateValue?) -> CivilDate? {
            guard case .dateTime(let local, _)? = value,
                  local.hour == 0, local.minute == 0, local.second == 0 else { return nil }
            return local.date
        }
        guard let startDate = midnightDate(start) else { return }
        if end != nil {
            guard let endDate = midnightDate(end) else { return }
            end = .date(endDate)
        }
        start = .date(startDate)
        let toDate = { (value: ICSDateValue) -> ICSDateValue in
            if case .dateTime(let local, _) = value { return .date(local.date) }
            return value
        }
        exceptionDates = exceptionDates.map(toDate)
        recurrenceDates = recurrenceDates.map(toDate)
        recurrenceID = recurrenceID.map(toDate)
    }
}
