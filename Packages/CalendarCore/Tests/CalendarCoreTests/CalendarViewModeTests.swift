import Foundation
import Testing
@testable import CalendarCore

struct CalendarViewModeTests {
    private func calendar(firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12, in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test func dayCoversOneDay() {
        let cal = calendar(firstWeekday: 1)
        let interval = CalendarViewMode.day.visibleInterval(containing: date(2026, 12, 16, in: cal), calendar: cal)
        #expect(interval.start == date(2026, 12, 16, hour: 0, in: cal))
        #expect(interval.end == date(2026, 12, 17, hour: 0, in: cal))
    }

    @Test(arguments: [1, 2])
    func workWeekIsMondayToFridayInsideTheLocaleWeek(firstWeekday: Int) {
        let cal = calendar(firstWeekday: firstWeekday)
        // Wednesday 16 Dec 2026.
        let interval = CalendarViewMode.workWeek.visibleInterval(containing: date(2026, 12, 16, in: cal), calendar: cal)
        #expect(interval.start == date(2026, 12, 14, hour: 0, in: cal))
        #expect(interval.end == date(2026, 12, 19, hour: 0, in: cal))
    }

    @Test func workWeekFromSundayFollowsSundayFirstWeek() {
        let cal = calendar(firstWeekday: 1)
        // Sunday 13 Dec 2026 starts a Sunday-first week, so the work week is 14–18 Dec.
        let interval = CalendarViewMode.workWeek.visibleInterval(containing: date(2026, 12, 13, in: cal), calendar: cal)
        #expect(interval.start == date(2026, 12, 14, hour: 0, in: cal))
    }

    @Test func workWeekFromSundayFollowsMondayFirstWeek() {
        let cal = calendar(firstWeekday: 2)
        // Sunday 13 Dec 2026 ends a Monday-first week, so the work week is 7–11 Dec.
        let interval = CalendarViewMode.workWeek.visibleInterval(containing: date(2026, 12, 13, in: cal), calendar: cal)
        #expect(interval.start == date(2026, 12, 7, hour: 0, in: cal))
    }

    @Test(arguments: [1, 2])
    func workWeekCanStartOnSunday(firstWeekday: Int) {
        let cal = calendar(firstWeekday: firstWeekday)
        // Wednesday 16 Dec 2026. Sunday-first week 13–19 Dec: Sun 13–Thu 17. Monday-first week
        // 14–20 Dec ends on Sunday 20, so the work week starts the Sunday before: 13–17 Dec.
        let interval = CalendarViewMode.workWeek.visibleInterval(containing: date(2026, 12, 16, in: cal), calendar: cal, workWeekStart: 1)
        #expect(interval.start == date(2026, 12, 13, hour: 0, in: cal))
        #expect(interval.end == date(2026, 12, 18, hour: 0, in: cal))
    }

    @Test func defaultWorkWeekStartFollowsTheLocaleWeekend() {
        var cal = calendar(firstWeekday: 1)
        cal.locale = Locale(identifier: "en_CA")
        #expect(CalendarViewMode.defaultWorkWeekStart(calendar: cal) == 2)
        cal.locale = Locale(identifier: "he_IL")
        #expect(CalendarViewMode.defaultWorkWeekStart(calendar: cal) == 1)
    }

    @Test func weekCrossingDSTStartsOnLocaleFirstDay() {
        let cal = calendar(firstWeekday: 1)
        // DST ends Sunday 1 Nov 2026 in Los Angeles.
        let interval = CalendarViewMode.week.visibleInterval(containing: date(2026, 11, 4, in: cal), calendar: cal)
        #expect(interval.start == date(2026, 11, 1, hour: 0, in: cal))
        #expect(interval.end == date(2026, 11, 8, hour: 0, in: cal))
    }

    @Test func monthStepClampsToShorterMonth() {
        let cal = calendar(firstWeekday: 1)
        let next = CalendarViewMode.month.step(date(2026, 1, 31, in: cal), by: 1, calendar: cal)
        #expect(cal.dateComponents([.month, .day], from: next) == DateComponents(month: 2, day: 28))
    }
}
