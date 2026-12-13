import Foundation
import Testing
@testable import CalendarCore

struct ICSParserTests {
    @Test func unfoldsLinesAndDecodesTextEscapes() throws {
        let ics = calendar("""
        UID:1
        DTSTART:20261214T170000Z
        SUMMARY:Planning\\, budget\\; review \\\\ notes
        DESCRIPTION:Line one\\nLine two that is fo\r
         lded here
        LOCATION;ALTREP="http://example.com/a:b;c":Room 1
        """)
        let event = try #require(try ICSParser.parse(ics).events.first)
        #expect(event.summary == "Planning, budget; review \\ notes")
        #expect(event.notes == "Line one\nLine two that is folded here")
        #expect(event.location == "Room 1")
    }

    @Test func rejoinsFoldsThatSplitMultibyteCharacters() throws {
        // "Café" with the fold between the two bytes of "é" (C3 A9).
        var bytes = Array(calendar("UID:1\r\nDTSTART:20261214T170000Z\r\nSUMMARY:Caf").utf8)
        let marker = Array("SUMMARY:Caf".utf8)
        let index = try #require(bytes.firstRange(of: marker)).upperBound
        bytes.insert(contentsOf: [0xC3, 0x0D, 0x0A, 0x20, 0xA9], at: index)
        let event = try #require(try ICSParser.parse(Data(bytes)).events.first)
        #expect(event.summary == "Café")
    }

    @Test func htmlIsNotACalendar() {
        #expect(throws: ICSParseError.notICalendar) {
            try ICSParser.parse("<!DOCTYPE html><html><body>Sign in</body></html>")
        }
    }

    @Test func readsCalendarNameAndProductID() throws {
        let ics = """
        BEGIN:VCALENDAR\r
        PRODID:-//Google Inc//Google Calendar 70.9054//EN\r
        X-WR-CALNAME:Family\r
        X-WR-TIMEZONE:America/Los_Angeles\r
        END:VCALENDAR\r
        """
        let parsed = try ICSParser.parse(ics)
        #expect(parsed.name == "Family")
        #expect(parsed.productID == "-//Google Inc//Google Calendar 70.9054//EN")
        #expect(parsed.events.isEmpty)
    }

    @Test func skipsEventsWithoutStartAndGeneratesMissingUIDs() throws {
        let parsed = try ICSParser.parse(calendar("SUMMARY:No start", "SUMMARY:No UID\r\nDTSTART:20261214"))
        #expect(parsed.events.count == 1)
        #expect(parsed.events[0].uid.hasPrefix("generated-"))
    }

    @Test func parsesDateValues() {
        #expect(ICSDateValue.parse("20261214", zone: nil) == .date(CivilDate(year: 2026, month: 12, day: 14)))
        #expect(ICSDateValue.parse("20261214T093000Z", zone: .identifier("Europe/Paris"))
            == .dateTime(LocalDateTime(date: CivilDate(year: 2026, month: 12, day: 14), hour: 9, minute: 30), .utc))
        #expect(ICSDateValue.parse("20261214T0930", zone: nil)
            == .dateTime(LocalDateTime(date: CivilDate(year: 2026, month: 12, day: 14), hour: 9, minute: 30), .floating))
        #expect(ICSDateValue.parse("20261214T093000", zone: nil, forceDate: true) == .date(CivilDate(year: 2026, month: 12, day: 14)))
        #expect(ICSDateValue.parse("20260230", zone: nil) == nil)
        #expect(ICSDateValue.parse("garbage", zone: nil) == nil)
    }

    @Test func normalizesTimeZoneIdentifiers() {
        var normalizer = TimeZoneNormalizer()
        #expect(normalizer.ref(for: "America/Los_Angeles") == .identifier("America/Los_Angeles"))
        #expect(normalizer.ref(for: "\"Europe/Paris\"") == .identifier("Europe/Paris"))
        #expect(normalizer.ref(for: "/mozilla.org/20050126_1/America/New_York") == .identifier("America/New_York"))
        #expect(normalizer.ref(for: "W. Europe Standard Time") == .identifier("Europe/Berlin"))
        #expect(normalizer.ref(for: "British Columbia Standard Time") == .identifier("America/Vancouver"))
        #expect(normalizer.ref(for: "(UTC+01:00) Amsterdam, Berlin, Bern") == .floating)
    }

    @Test func parsesDurations() {
        #expect(ICSDuration(icsValue: "PT1H30M") == ICSDuration(days: 0, seconds: 5400))
        #expect(ICSDuration(icsValue: "P1D") == ICSDuration(days: 1, seconds: 0))
        #expect(ICSDuration(icsValue: "P2W") == ICSDuration(days: 14, seconds: 0))
        #expect(ICSDuration(icsValue: "P1DT12H") == ICSDuration(days: 1, seconds: 43200))
        #expect(ICSDuration(icsValue: "-PT15M") == ICSDuration(days: 0, seconds: -900))
        #expect(ICSDuration(icsValue: "PT") == nil)
        #expect(ICSDuration(icsValue: "1H") == nil)
    }

    @Test func parsesRecurrenceRuleParts() throws {
        let rule = try #require(RecurrenceRule(icsValue: "FREQ=MONTHLY;INTERVAL=2;BYDAY=1SU,-1SU,MO;BYSETPOS=-2;WKST=SU;UNTIL=20261231"))
        #expect(rule.frequency == .monthly)
        #expect(rule.interval == 2)
        #expect(rule.byDay == [.init(.sunday, ordinal: 1), .init(.sunday, ordinal: -1), .init(.monday)])
        #expect(rule.bySetPosition == [-2])
        #expect(rule.weekStart == .sunday)
        #expect(rule.until == .date(CivilDate(year: 2026, month: 12, day: 31)))
        #expect(RecurrenceRule(icsValue: "INTERVAL=2") == nil)
    }

    @Test func civilDateRoundTripsAndWeekdays() {
        for dayNumber in stride(from: -800_000, through: 800_000, by: 997) {
            #expect(CivilDate(dayNumber: dayNumber).dayNumber == dayNumber)
        }
        #expect(CivilDate(year: 1970, month: 1, day: 1).dayNumber == 0)
        #expect(CivilDate(year: 2026, month: 12, day: 13).weekday == .sunday)
        #expect(CivilDate(year: 2000, month: 2, day: 29).isValid)
        #expect(!CivilDate(year: 1900, month: 2, day: 29).isValid)
    }

    @Test func wallClockTimesInDSTGapMoveForward() {
        // 02:30 doesn't exist in Los Angeles on 8 March 2026.
        let gap = LocalDateTime(date: CivilDate(year: 2026, month: 3, day: 8), hour: 2, minute: 30)
        #expect(stamp(gap.instant(in: TestZones.losAngeles), TestZones.losAngeles) == "20260308T0330")
    }
}
