import Foundation
import Testing
@testable import CalendarCore

struct CategoryTests {
    @Test func parsesCategoriesFromAllPropertiesWithEscapes() throws {
        let ics = calendar("""
        UID:1
        SUMMARY:LC Mtg
        DTSTART:20261215T180000Z
        CATEGORIES:LC Mtgs,Blue
        CATEGORIES:Team\\, Leads, Blue ,
        """)
        let event = try #require(try ICSParser.parse(ics).events.first)
        #expect(event.categories == ["LC Mtgs", "Blue", "Team, Leads"])
    }

    @Test func dropsURLCategoriesFromGoogleFeeds() throws {
        let ics = calendar("""
        UID:1
        SUMMARY:Lunch
        DTSTART:20261215T180000Z
        CATEGORIES:http://schemas.google.com/g/2005#event
        CATEGORIES:Personal
        """)
        let event = try #require(try ICSParser.parse(ics).events.first)
        #expect(event.categories == ["Personal"])
    }

    @Test func occurrencesCarryCategories() throws {
        let ics = calendar("""
        UID:1
        DTSTART:20261215T180000Z
        DTEND:20261215T184000Z
        RRULE:FREQ=WEEKLY;COUNT=2
        CATEGORIES:LC Mtgs
        """)
        let events = try ICSParser.parse(ics).events
        let found = EventExpander.occurrences(of: events, in: DateInterval(start: instant("20261201", TestZones.utc), end: instant("20270101", TestZones.utc)))
        #expect(found.count == 2)
        #expect(found.allSatisfy { $0.categories == ["LC Mtgs"] })
    }

    @Test func storesCategoryColors() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "Clever Calendar \(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CalendarStore(directory: directory)
        #expect(try store.loadCategoryColors().isEmpty)
        try store.saveCategoryColors(["LC Mtgs": .presets[3]])
        #expect(try store.loadCategoryColors() == ["LC Mtgs": .presets[3]])
    }
}

struct MonthGridTests {
    private func gregorian(firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TestZones.losAngeles
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    @Test func coversWholeWeeksSundayStart() {
        let calendar = gregorian(firstWeekday: 1)
        let grid = CalendarViewMode.monthGridInterval(containing: instant("20261215", TestZones.losAngeles), calendar: calendar)
        // Dec 2026 starts on Tuesday and ends on Thursday.
        #expect(grid.start == instant("20261129", TestZones.losAngeles))
        #expect(grid.end == instant("20270103", TestZones.losAngeles))
        #expect(CalendarViewMode.days(in: grid, calendar: calendar).count == 35)
    }

    @Test func coversWholeWeeksMondayStart() {
        let calendar = gregorian(firstWeekday: 2)
        let grid = CalendarViewMode.monthGridInterval(containing: instant("20260315", TestZones.losAngeles), calendar: calendar)
        // Mar 2026: Sunday the 1st to Tuesday the 31st → six Monday-start rows. Includes the DST change.
        #expect(grid.start == instant("20260223", TestZones.losAngeles))
        #expect(grid.end == instant("20260406", TestZones.losAngeles))
        #expect(CalendarViewMode.days(in: grid, calendar: calendar).count == 42)
    }
}

struct TimelineLayoutTests {
    private func t(_ hhmm: String) -> Date { instant("20261215T" + hhmm, TestZones.utc) }

    @Test func separateEventsGetFullWidth() {
        let slots = TimelineLayout.slots(for: [(t("0900"), t("1000")), (t("1000"), t("1100"))])
        #expect(slots == [.init(column: 0, columnCount: 1), .init(column: 0, columnCount: 1)])
    }

    @Test func overlappingEventsShareWidthPerCluster() {
        let slots = TimelineLayout.slots(for: [
            (t("0900"), t("1100")),   // A
            (t("0930"), t("1000")),   // B overlaps A
            (t("1000"), t("1030")),   // C reuses B's column
            (t("1400"), t("1500")),   // D alone
        ])
        #expect(slots[0] == .init(column: 0, columnCount: 2))
        #expect(slots[1] == .init(column: 1, columnCount: 2))
        #expect(slots[2] == .init(column: 1, columnCount: 2))
        #expect(slots[3] == .init(column: 0, columnCount: 1))
    }

    @Test func zeroLengthEventsDoNotStack() {
        let slots = TimelineLayout.slots(for: [(t("0900"), t("0900")), (t("0905"), t("0905"))])
        #expect(slots.map(\.column) == [0, 1])
    }
}
