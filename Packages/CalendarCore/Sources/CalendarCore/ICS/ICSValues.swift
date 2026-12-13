import Foundation

/// Which clock an iCalendar DATE-TIME is on.
public enum ICSTimeZoneRef: Hashable, Codable, Sendable {
    /// Ends in `Z`.
    case utc
    /// No `TZID`, or a `TZID` that is neither IANA, a Windows name, nor defined by a VTIMEZONE. Read as
    /// the user's local time.
    case floating
    /// A `TZID` Foundation recognises, normalised to its IANA identifier.
    case identifier(String)
}

/// A DATE or DATE-TIME value as written in the file.
public enum ICSDateValue: Hashable, Codable, Sendable {
    case date(CivilDate)
    case dateTime(LocalDateTime, ICSTimeZoneRef)

    public var isDateOnly: Bool {
        if case .date = self { true } else { false }
    }

    /// Parses `YYYYMMDD` or `YYYYMMDDTHHMM[SS][Z]`.
    ///
    /// - Parameters:
    ///   - zone: the zone from the property's `TZID`, if any. Ignored when the value ends in `Z`.
    ///   - forceDate: `VALUE=DATE` was given; any time part is dropped.
    static func parse(_ raw: some StringProtocol, zone: ICSTimeZoneRef?, forceDate: Bool = false) -> ICSDateValue? {
        let bytes = Array(raw.utf8.filter { $0 != 32 })
        func number(_ range: Range<Int>) -> Int? {
            guard range.upperBound <= bytes.count else { return nil }
            var value = 0
            for byte in bytes[range] {
                guard (48...57).contains(byte) else { return nil }
                value = value * 10 + Int(byte - 48)
            }
            return value
        }
        guard let year = number(0..<4), let month = number(4..<6), let day = number(6..<8) else { return nil }
        let date = CivilDate(year: year, month: month, day: day)
        guard date.isValid else { return nil }
        if forceDate || bytes.count == 8 {
            return .date(date)
        }
        guard bytes.count >= 13, bytes[8] == UInt8(ascii: "T") || bytes[8] == UInt8(ascii: "t"),
              let hour = number(9..<11), let minute = number(11..<13),
              hour < 24, minute < 60
        else { return nil }
        var index = 13
        var second = 0
        if let s = number(13..<15) {
            second = min(s, 59)
            index = 15
        }
        let isUTC = index < bytes.count && (bytes[index] == UInt8(ascii: "Z") || bytes[index] == UInt8(ascii: "z"))
        let time = LocalDateTime(date: date, hour: hour, minute: minute, second: second)
        return .dateTime(time, isUTC ? .utc : (zone ?? .floating))
    }
}

/// An iCalendar DURATION: nominal days (weeks folded in) plus exact seconds.
public struct ICSDuration: Hashable, Codable, Sendable {
    public var days: Int
    public var seconds: Int

    public init(days: Int = 0, seconds: Int = 0) {
        self.days = days
        self.seconds = seconds
    }

    /// Parses values like `PT1H30M`, `P1D`, `P2W`, `-PT15M`.
    init?(icsValue: some StringProtocol) {
        var chars = Substring(icsValue.uppercased().trimmingCharacters(in: .whitespaces))
        var sign = 1
        if chars.first == "-" { sign = -1; chars = chars.dropFirst() }
        else if chars.first == "+" { chars = chars.dropFirst() }
        guard chars.first == "P" else { return nil }
        chars = chars.dropFirst()
        var days = 0, seconds = 0, digits = "", inTime = false, sawUnit = false
        for c in chars {
            if c.isNumber { digits.append(c); continue }
            if c == "T" { inTime = true; continue }
            guard let n = Int(digits) else { return nil }
            digits = ""
            sawUnit = true
            switch (c, inTime) {
            case ("W", false): days += n * 7
            case ("D", false): days += n
            case ("H", true): seconds += n * 3600
            case ("M", true): seconds += n * 60
            case ("S", true): seconds += n
            default: return nil
            }
        }
        guard sawUnit, digits.isEmpty else { return nil }
        self.init(days: days * sign, seconds: seconds * sign)
    }
}

/// Maps `TZID` parameter values to IANA identifiers, caching the (slow) lookups.
///
/// Resolution order:
/// 1. An IANA name (optionally behind a path prefix such as `/mozilla.org/…/America/New_York`).
/// 2. A Windows zone name, as Outlook/Exchange and Kopano write them, via the CLDR table.
///    Preferred over the file's VTIMEZONE: Windows rules can't express changes like B.C.'s
///    move to permanent daylight time, so Outlook's VTIMEZONE for it is only right for one year.
/// 3. The file's VTIMEZONE rules, matched to an IANA zone that behaves the same way.
/// 4. Otherwise floating (read as the user's local time).
struct TimeZoneNormalizer {
    private var cache: [String: ICSTimeZoneRef] = [:]
    private let definitions: [String: ICSComponent]
    private let referenceDate: Date
    private let preferredZone: TimeZone

    /// - Parameters:
    ///   - definitions: VTIMEZONE components keyed by their TZID.
    ///   - referenceDate: which year VTIMEZONE rules are matched against.
    ///   - preferredZone: tried first when matching VTIMEZONE rules, so an ambiguous match
    ///     (many zones share US rules) lands on the user's own zone when it fits.
    init(definitions: [String: ICSComponent] = [:], referenceDate: Date = .now, preferredZone: TimeZone = .current) {
        self.definitions = definitions
        self.referenceDate = referenceDate
        self.preferredZone = preferredZone
    }

    static func trim(_ tzid: String) -> String {
        tzid.trimmingCharacters(in: CharacterSet(charactersIn: "\"").union(.whitespaces))
    }

    mutating func ref(for tzid: String) -> ICSTimeZoneRef {
        let trimmed = Self.trim(tzid)
        if let cached = cache[trimmed] { return cached }
        let result = resolve(trimmed)
        cache[trimmed] = result
        return result
    }

    private func resolve(_ tzid: String) -> ICSTimeZoneRef {
        if TimeZone(identifier: tzid) != nil {
            return .identifier(tzid)
        }
        let parts = tzid.split(separator: "/")
        if parts.count > 1 {
            for start in 1..<parts.count {
                let candidate = parts[start...].joined(separator: "/")
                if candidate.contains("/"), TimeZone(identifier: candidate) != nil {
                    return .identifier(candidate)
                }
            }
        }
        if let iana = windowsTimeZoneIdentifiers[tzid], TimeZone(identifier: iana) != nil {
            return .identifier(iana)
        }
        if let component = definitions[tzid], let definition = VTimeZoneDefinition(component) {
            var candidates = [preferredZone.identifier]
            candidates += Set(windowsTimeZoneIdentifiers.values).sorted()
            candidates += TimeZone.knownTimeZoneIdentifiers.sorted()
            let year = LocalDateTime(referenceDate, in: preferredZone).date.year
            if let identifier = definition.equivalentZoneIdentifier(year: year, reference: referenceDate, candidates: candidates) {
                return .identifier(identifier)
            }
        }
        return .floating
    }
}
