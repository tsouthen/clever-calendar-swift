import CalendarCore
import Foundation
import Observation

/// Top-level UI state shared by the sidebar and the calendar views.
@Observable
final class AppModel {
    /// The date the views are centred on; driven by the sidebar date picker and navigation buttons.
    var selectedDate: Date = .now
    /// Remembered across launches.
    var viewMode: CalendarViewMode = CalendarViewMode(rawValue: UserDefaults.standard.string(forKey: "viewMode") ?? "") ?? .week {
        didSet { UserDefaults.standard.set(viewMode.rawValue, forKey: "viewMode") }
    }
    /// First day of the work week (1 = Sunday … 7 = Saturday). Defaults to the locale's first
    /// working day until the user picks one in Settings.
    var workWeekStart: Int = UserDefaults.standard.object(forKey: "workWeekStart") as? Int
        ?? CalendarViewMode.defaultWorkWeekStart() {
        didSet { UserDefaults.standard.set(workWeekStart, forKey: "workWeekStart") }
    }
    var isAddingCalendar = false
    /// Toggled by View > Show/Hide Sidebar (⌘B) and the toolbar's sidebar button.
    var isSidebarVisible = true
    /// The calendar whose Get Info sheet is open.
    var editingCalendarID: UUID?

    var isShowingSheet: Bool {
        isAddingCalendar || editingCalendarID != nil
    }

    var visibleInterval: DateInterval {
        viewMode.visibleInterval(containing: selectedDate, workWeekStart: workWeekStart)
    }

    func goToToday() {
        selectedDate = .now
    }

    /// Shows one day in day view, e.g. after clicking a date in week or month view.
    func show(day: Date) {
        selectedDate = day
        viewMode = .day
    }

    func step(by direction: Int) {
        selectedDate = viewMode.step(selectedDate, by: direction)
    }
}
