import Foundation
import Testing
@testable import CalendarCore

struct EventExpanderTests {
    private let zone = TestZones.losAngeles

    private func starts(_ found: [EventOccurrence]) -> [String] {
        found.map { stamp($0.start, zone) }
    }

    @Test func multiDayAllDayEvent() throws {
        let found = try occurrences(
            calendar("UID:a\r\nSUMMARY:Trip\r\nDTSTART;VALUE=DATE:20261214\r\nDTEND;VALUE=DATE:20261217"),
            from: "20261201", to: "20270101", zone: zone)
        let trip = try #require(found.first)
        #expect(found.count == 1)
        #expect(trip.isAllDay)
        #expect(stamp(trip.start, zone) == "20261214T0000")
        #expect(stamp(trip.end, zone) == "20261217T0000")
    }

    @Test func allDayEventWithoutEndLastsOneDay() throws {
        let found = try occurrences(calendar("UID:a\r\nDTSTART;VALUE=DATE:20261214"), from: "20261201", to: "20270101", zone: zone)
        #expect(found.map { stamp($0.end, zone) } == ["20261215T0000"])
    }

    @Test func yearlyAllDayBirthday() throws {
        let found = try occurrences(
            calendar("UID:b\r\nSUMMARY:Birthday\r\nDTSTART;VALUE=DATE:19800310\r\nDTEND;VALUE=DATE:19800311\r\nRRULE:FREQ=YEARLY"),
            from: "20260101", to: "20290101", zone: zone)
        #expect(starts(found) == ["20260310T0000", "20270310T0000", "20280310T0000"])
        #expect(found.allSatisfy { $0.isAllDay })
    }

    @Test func overridesExceptionsAndCancellations() throws {
        let ics = calendar(
            """
            UID:weekly
            SUMMARY:Standup
            DTSTART;TZID=America/Los_Angeles:20261207T100000
            DTEND;TZID=America/Los_Angeles:20261207T103000
            RRULE:FREQ=WEEKLY;COUNT=4
            EXDATE;TZID=America/Los_Angeles:20261228T100000
            """,
            """
            UID:weekly
            RECURRENCE-ID;TZID=America/Los_Angeles:20261214T100000
            SUMMARY:Standup (moved)
            DTSTART;TZID=America/Los_Angeles:20261215T140000
            DTEND;TZID=America/Los_Angeles:20261215T150000
            """,
            """
            UID:weekly
            RECURRENCE-ID;TZID=America/Los_Angeles:20261221T100000
            STATUS:CANCELLED
            DTSTART;TZID=America/Los_Angeles:20261221T100000
            """)
        let found = try occurrences(ics, from: "20261201", to: "20270201", zone: zone)
        #expect(starts(found) == ["20261207T1000", "20261215T1400"])
        #expect(found.map(\.title) == ["Standup", "Standup (moved)"])
        #expect(stamp(found[1].end, zone) == "20261215T1500")
        // The moved instance keeps the identity of the slot it replaced.
        #expect(found[1].id == "weekly@\(Int(instant("20261214T1000", zone).timeIntervalSince1970))")
    }

    @Test func overrideMovedIntoRangeFromOutside() throws {
        let ics = calendar(
            "UID:s\r\nDTSTART;TZID=America/Los_Angeles:20261207T100000\r\nRRULE:FREQ=WEEKLY",
            "UID:s\r\nRECURRENCE-ID;TZID=America/Los_Angeles:20261130T100000\r\nDTSTART;TZID=America/Los_Angeles:20261208T080000")
        let found = try occurrences(ics, from: "20261207", to: "20261210", zone: zone)
        #expect(starts(found) == ["20261207T1000", "20261208T0800"])
    }

    @Test func recurringTimesStayOnTheWallClockAcrossDST() throws {
        // Los Angeles leaves DST on 1 Nov 2026.
        let found = try occurrences(
            calendar("UID:d\r\nDTSTART;TZID=America/Los_Angeles:20261026T090000\r\nDURATION:PT1H\r\nRRULE:FREQ=WEEKLY;COUNT=3"),
            from: "20261001", to: "20261201", zone: zone)
        #expect(starts(found) == ["20261026T0900", "20261102T0900", "20261109T0900"])
    }

    @Test func eventInAnotherZoneConvertsToLocal() throws {
        let found = try occurrences(
            calendar("UID:e\r\nDTSTART;TZID=America/New_York:20261214T120000\r\nDURATION:PT1H"),
            from: "20261201", to: "20270101", zone: zone)
        #expect(starts(found) == ["20261214T0900"])
    }

    @Test func utcRecurringEventIsExpandedOnLocalWallClock() throws {
        // 16:00Z is 09:00 PDT; after DST ends the series should stay at 09:00 local.
        let found = try occurrences(
            calendar("UID:u\r\nDTSTART:20261026T160000Z\r\nDTEND:20261026T170000Z\r\nRRULE:FREQ=WEEKLY;COUNT=2"),
            from: "20261001", to: "20261201", zone: zone)
        #expect(starts(found) == ["20261026T0900", "20261102T0900"])
    }

    @Test func kopanoWindowsZoneNameMapsToIANA() throws {
        let ics = """
        BEGIN:VCALENDAR\r
        PRODID:-//Kopano//kopano-ical//EN\r
        BEGIN:VTIMEZONE\r
        TZID:Eastern Standard Time\r
        BEGIN:STANDARD\r
        DTSTART:16011104T020000\r
        TZOFFSETFROM:-0400\r
        TZOFFSETTO:-0500\r
        END:STANDARD\r
        END:VTIMEZONE\r
        BEGIN:VEVENT\r
        UID:k\r
        DTSTART;TZID=Eastern Standard Time:20261214T093000\r
        DTEND;TZID=Eastern Standard Time:20261214T100000\r
        END:VEVENT\r
        END:VCALENDAR\r
        """
        let found = try occurrences(ics, from: "20261201", to: "20270101", zone: zone)
        #expect(starts(found) == ["20261214T0630"])
        #expect(found.map { stamp($0.end, zone) } == ["20261214T0700"])
    }

    @Test func unknownZoneWithoutDefinitionIsTreatedAsLocal() throws {
        let found = try occurrences(
            calendar("UID:u\r\nDTSTART;TZID=Somewhere Odd:20261214T093000"),
            from: "20261201", to: "20270101", zone: zone)
        #expect(starts(found) == ["20261214T0930"])
    }

    @Test func includesEventsOverlappingTheRangeStart() throws {
        let ics = calendar(
            "UID:late\r\nDTSTART;TZID=America/Los_Angeles:20261212T220000\r\nDTEND;TZID=America/Los_Angeles:20261213T020000",
            "UID:before\r\nDTSTART;TZID=America/Los_Angeles:20261212T200000\r\nDTEND;TZID=America/Los_Angeles:20261213T000000")
        let found = try occurrences(ics, from: "20261213", to: "20261214", zone: zone)
        #expect(found.map(\.uid) == ["late"])
    }

    @Test func recurringInstanceThatStartedBeforeRangeIsIncluded() throws {
        let found = try occurrences(
            calendar("UID:n\r\nDTSTART;TZID=America/Los_Angeles:20261201T220000\r\nDURATION:PT4H\r\nRRULE:FREQ=DAILY"),
            from: "20261213", to: "20261214", zone: zone)
        #expect(starts(found) == ["20261212T2200", "20261213T2200"])
    }

    @Test func exceptionDatesStillCountTowardCount() throws {
        let found = try occurrences(
            calendar("UID:c\r\nDTSTART;TZID=America/Los_Angeles:20261214T090000\r\nRRULE:FREQ=DAILY;COUNT=3\r\nEXDATE;TZID=America/Los_Angeles:20261215T090000"),
            from: "20261201", to: "20270101", zone: zone)
        #expect(starts(found) == ["20261214T0900", "20261216T0900"])
    }

    @Test func exceptionDateInAnotherZoneMatchesByDay() throws {
        // EXDATE written at midnight UTC rather than at the instance's time.
        let found = try occurrences(
            calendar("UID:x\r\nDTSTART;TZID=America/Los_Angeles:20261214T090000\r\nRRULE:FREQ=DAILY;COUNT=3\r\nEXDATE:20261215T200000Z"),
            from: "20261201", to: "20270101", zone: zone)
        #expect(starts(found) == ["20261214T0900", "20261216T0900"])
    }

    @Test func recurrenceDatesAddInstances() throws {
        let found = try occurrences(
            calendar("UID:r\r\nDTSTART;TZID=America/Los_Angeles:20261214T090000\r\nRRULE:FREQ=WEEKLY;COUNT=2\r\nRDATE;TZID=America/Los_Angeles:20261216T130000,20261218T130000"),
            from: "20261201", to: "20270101", zone: zone)
        #expect(starts(found) == ["20261214T0900", "20261216T1300", "20261218T1300", "20261221T0900"])
    }

    @Test func untilAsDateIncludesThatDay() throws {
        let found = try occurrences(
            calendar("UID:t\r\nDTSTART;TZID=America/Los_Angeles:20261214T180000\r\nRRULE:FREQ=DAILY;UNTIL=20261216"),
            from: "20261201", to: "20270101", zone: zone)
        #expect(starts(found) == ["20261214T1800", "20261215T1800", "20261216T1800"])
    }

    @Test func statusAndTransparency() throws {
        let found = try occurrences(
            calendar("UID:f\r\nDTSTART;VALUE=DATE:20261214\r\nTRANSP:TRANSPARENT\r\nSTATUS:TENTATIVE"),
            from: "20261201", to: "20270101", zone: zone)
        let event = try #require(found.first)
        #expect(!event.isBusy)
        #expect(event.status == .tentative)
    }

    @Test func cancelledSeriesProducesNothing() throws {
        let found = try occurrences(
            calendar("UID:z\r\nSTATUS:CANCELLED\r\nDTSTART;TZID=America/Los_Angeles:20261214T090000\r\nRRULE:FREQ=DAILY"),
            from: "20261201", to: "20270101", zone: zone)
        #expect(found.isEmpty)
    }

    @Test func zeroLengthEventAtRangeStartIsIncluded() throws {
        let found = try occurrences(
            calendar("UID:p\r\nDTSTART;TZID=America/Los_Angeles:20261213T000000"),
            from: "20261213", to: "20261214", zone: zone)
        #expect(found.count == 1)
    }

    @Test func sortsAllDayBeforeTimedOnTheSameStart() throws {
        let found = try occurrences(
            calendar("UID:t1\r\nSUMMARY:Timed\r\nDTSTART;TZID=America/Los_Angeles:20261214T000000\r\nDURATION:PT1H",
                     "UID:a1\r\nSUMMARY:All day\r\nDTSTART;VALUE=DATE:20261214"),
            from: "20261201", to: "20270101", zone: zone)
        #expect(found.map(\.title) == ["All day", "Timed"])
    }

    @Test func longDailySeriesExpandsQuickly() throws {
        let ics = calendar("UID:l\r\nDTSTART;TZID=America/Los_Angeles:20000101T090000\r\nRRULE:FREQ=DAILY")
        let clock = ContinuousClock()
        var found: [EventOccurrence] = []
        let elapsed = try clock.measure {
            found = try occurrences(ics, from: "20261201", to: "20270101", zone: zone)
        }
        #expect(found.count == 31)
        #expect(elapsed < .seconds(1))
    }
}
