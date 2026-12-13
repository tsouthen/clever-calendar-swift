import CalendarCore
import Foundation
import Observation

/// Top-level UI state shared by the sidebar and the calendar views.
@Observable
final class AppModel {
    /// The date the views are centred on; driven by the sidebar date picker and navigation buttons.
    var selectedDate: Date = .now
    var viewMode: CalendarViewMode = .week

    var visibleInterval: DateInterval {
        viewMode.visibleInterval(containing: selectedDate)
    }

    func goToToday() {
        selectedDate = .now
    }

    func step(by direction: Int) {
        selectedDate = viewMode.step(selectedDate, by: direction)
    }
}
