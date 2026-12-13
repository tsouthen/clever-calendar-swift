import CalendarCore
import Foundation

extension CalendarViewMode {
    var title: LocalizedStringResource {
        switch self {
        case .agenda: "Agenda"
        case .day: "Day"
        case .workWeek: "Work Week"
        case .week: "Week"
        case .month: "Month"
        }
    }

    var systemImage: String {
        switch self {
        case .agenda: "list.bullet"
        case .day: "calendar.day.timeline.left"
        case .workWeek: "calendar.badge.clock"
        case .week: "calendar"
        case .month: "calendar.circle"
        }
    }

    /// Toolbar title for the given visible interval, e.g. "December 2026" or "Dec 14 – 18, 2026".
    func headerTitle(for interval: DateInterval, calendar: Calendar = .current) -> String {
        switch self {
        case .day:
            return interval.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
        case .month:
            return interval.start.formatted(.dateTime.month(.wide).year())
        case .agenda, .week, .workWeek:
            // The interval end is exclusive; show the last day it includes.
            let lastDay = calendar.date(byAdding: .day, value: -1, to: interval.end)!
            return (interval.start..<lastDay).formatted(.interval.month(.abbreviated).day().year())
        }
    }
}
