import Foundation
import Testing
@testable import CalendarCore

/// Outlook / Exchange published feeds use Windows zone names with VTIMEZONE blocks, sometimes
/// under a made-up name ("Customized Time Zone"). These shapes mirror a real M365 feed.
struct OutlookTimeZoneTests {
    private let la = TestZones.losAngeles
    private let reference = instant("20260601", TestZones.utc)

    private func vtimezone(_ tzid: String, standard: (String, String, String, String), daylight: (String, String, String, String)?) -> String {
        func block(_ kind: String, _ rule: (String, String, String, String)) -> String {
            "BEGIN:\(kind)\r\nDTSTART:\(rule.0)\r\nTZOFFSETFROM:\(rule.1)\r\nTZOFFSETTO:\(rule.2)\r\n"
                + (rule.3.isEmpty ? "" : "RRULE:\(rule.3)\r\n") + "END:\(kind)\r\n"
        }
        return "BEGIN:VTIMEZONE\r\nTZID:\(tzid)\r\n" + block("STANDARD", standard)
            + (daylight.map { block("DAYLIGHT", $0) } ?? "") + "END:VTIMEZONE\r\n"
    }

    private func easternRules(_ tzid: String) -> String {
        vtimezone(tzid,
                  standard: ("16010101T020000", "-0400", "-0500", "FREQ=YEARLY;INTERVAL=1;BYDAY=1SU;BYMONTH=11"),
                  daylight: ("16010101T020000", "-0500", "-0400", "FREQ=YEARLY;INTERVAL=1;BYDAY=2SU;BYMONTH=3"))
    }

    /// Outlook's rendering of B.C.: it can't say "stay on daylight time", so it encodes this
    /// year only (standard until early March, daylight after).
    private func britishColumbiaRules(_ tzid: String) -> String {
        vtimezone(tzid,
                  standard: ("16010101T000000", "-0700", "-0800", "FREQ=YEARLY;INTERVAL=1;BYDAY=1TH;BYMONTH=1"),
                  daylight: ("16010101T020000", "-0800", "-0700", "FREQ=YEARLY;INTERVAL=1;BYDAY=2SU;BYMONTH=3"))
    }

    private func definitions(_ ics: String) -> [String: ICSComponent] {
        var result: [String: ICSComponent] = [:]
        for component in ICSReader.components(from: "BEGIN:VCALENDAR\r\n\(ics)END:VCALENDAR\r\n")[0].children {
            result[component.first("TZID")!.value] = component
        }
        return result
    }

    private func parseAndExpand(_ ics: String, from: String, to: String) throws -> [EventOccurrence] {
        let parsed = try ICSParser.parse(ics, now: reference, localTimeZone: la)
        return EventExpander.occurrences(
            of: parsed.events,
            in: DateInterval(start: instant(from, la), end: instant(to, la)),
            localTimeZone: la)
    }

    @Test func parsesUTCOffsets() {
        #expect(VTimeZoneDefinition.parseOffset("-0500") == -18_000)
        #expect(VTimeZoneDefinition.parseOffset("+0530") == 19_800)
        #expect(VTimeZoneDefinition.parseOffset("+053015") == 19_815)
        #expect(VTimeZoneDefinition.parseOffset("0500") == nil)
        #expect(VTimeZoneDefinition.parseOffset("-05") == nil)
    }

    @Test func customZoneMatchesPreferredZoneWhenRulesAgree() {
        var normalizer = TimeZoneNormalizer(
            definitions: definitions(easternRules("Customized Time Zone")),
            referenceDate: reference, preferredZone: TestZones.newYork)
        #expect(normalizer.ref(for: "Customized Time Zone") == .identifier("America/New_York"))
    }

    @Test func customZoneMatchesSomeZoneWithTheSameRules() throws {
        var normalizer = TimeZoneNormalizer(
            definitions: definitions(easternRules("Customized Time Zone")),
            referenceDate: reference, preferredZone: la)
        guard case .identifier(let id) = normalizer.ref(for: "Customized Time Zone") else {
            Issue.record("expected an IANA zone")
            return
        }
        let zone = try #require(TimeZone(identifier: id))
        #expect(zone.secondsFromGMT(for: instant("20260115", TestZones.utc)) == -18_000)
        #expect(zone.secondsFromGMT(for: instant("20260715", TestZones.utc)) == -14_400)
    }

    @Test func outlookBritishColumbiaRulesMatchVancouverThisYear() {
        var normalizer = TimeZoneNormalizer(
            definitions: definitions(britishColumbiaRules("Customized Time Zone")),
            referenceDate: reference, preferredZone: TimeZone(identifier: "America/Vancouver")!)
        #expect(normalizer.ref(for: "Customized Time Zone") == .identifier("America/Vancouver"))
    }

    @Test func windowsNameWinsOverItsVTimeZone() throws {
        // Read literally, the VTIMEZONE would put January 2027 back on UTC-8. The CLDR mapping
        // defers to the system's America/Vancouver data instead (UTC-7 from tzdata 2026f on;
        // older system data still says UTC-8, so compare against whatever this system has).
        let ics = "BEGIN:VCALENDAR\r\nPRODID:Microsoft Exchange Server 2010\r\n"
            + britishColumbiaRules("British Columbia Standard Time")
            + "BEGIN:VEVENT\r\nUID:bc\r\nDTSTART;TZID=British Columbia Standard Time:20270114T090000\r\n"
            + "DTEND;TZID=British Columbia Standard Time:20270114T100000\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
        let parsed = try ICSParser.parse(ics, now: reference, localTimeZone: la)
        #expect(parsed.events.map(\.start) == [.dateTime(
            LocalDateTime(date: CivilDate(year: 2027, month: 1, day: 14), hour: 9), .identifier("America/Vancouver"))])
        let vancouver = try #require(TimeZone(identifier: "America/Vancouver"))
        let expected = instant("20270114T0900", vancouver)
        let found = try parseAndExpand(ics, from: "20270101", to: "20270201")
        #expect(found.map(\.start) == [expected])
    }

    @Test func customZoneEventConvertsToLocal() throws {
        let ics = "BEGIN:VCALENDAR\r\n" + easternRules("Customized Time Zone")
            + "BEGIN:VEVENT\r\nUID:c\r\nDTSTART;TZID=Customized Time Zone:20261214T093000\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
        let found = try parseAndExpand(ics, from: "20261201", to: "20270101")
        #expect(found.map { stamp($0.start, la) } == ["20261214T0630"])
    }

    @Test func unmatchedRulesFallBackToFixedOffset() throws {
        let ics = "BEGIN:VCALENDAR\r\n"
            + vtimezone("Odd", standard: ("16010101T000000", "+0517", "+0517", ""), daylight: nil)
            + "BEGIN:VEVENT\r\nUID:o\r\nDTSTART;TZID=Odd:20261214T120000\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
        let found = try parseAndExpand(ics, from: "20261201", to: "20270101")
        #expect(found.map { stamp($0.start, TestZones.utc) } == ["20261214T0643"])
    }

    @Test func exchangeFeedEndToEnd() throws {
        let ics = """
        BEGIN:VCALENDAR\r
        METHOD:PUBLISH\r
        PRODID:Microsoft Exchange Server 2010\r
        VERSION:2.0\r
        \(easternRules("Eastern Standard Time"))\
        \(vtimezone("W. Europe Standard Time",
                    standard: ("16010101T030000", "+0200", "+0100", "FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=10"),
                    daylight: ("16010101T020000", "+0100", "+0200", "FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=3")))\
        BEGIN:VEVENT\r
        UID:series\r
        SUMMARY:Sync\r
        DTSTART;TZID=Eastern Standard Time:20261203T110000\r
        DTEND;TZID=Eastern Standard Time:20261203T113000\r
        RRULE:FREQ=WEEKLY;UNTIL=20270225T160000Z;INTERVAL=4;BYDAY=TH;WKST=SU\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:series\r
        RECURRENCE-ID;TZID=Eastern Standard Time:20261231T110000\r
        SUMMARY:Sync (moved)\r
        DTSTART;TZID=Eastern Standard Time:20270101T100000\r
        DTEND;TZID=Eastern Standard Time:20270101T103000\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:berlin\r
        SUMMARY:Review\r
        DTSTART;TZID=W. Europe Standard Time:20261215T170000\r
        DTEND;TZID=W. Europe Standard Time:20261215T180000\r
        END:VEVENT\r
        END:VCALENDAR\r
        """
        let parsed = try ICSParser.parse(ics, now: reference, localTimeZone: la)
        #expect(parsed.productID == "Microsoft Exchange Server 2010")
        let found = EventExpander.occurrences(
            of: parsed.events,
            in: DateInterval(start: instant("20261201", la), end: instant("20270401", la)),
            localTimeZone: la)
        #expect(found.map { "\(stamp($0.start, la)) \($0.title ?? "")" } == [
            "20261203T0800 Sync",
            "20261215T0800 Review",
            "20270101T0700 Sync (moved)",
            "20270128T0800 Sync",
            "20270225T0800 Sync",
        ])
    }
}
