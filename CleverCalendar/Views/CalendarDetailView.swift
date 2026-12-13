import CalendarCore
import SwiftUI

struct CalendarDetailView: View {
    @Bindable var model: AppModel
    let library: CalendarLibrary

    var body: some View {
        let interval = model.visibleInterval
        content(interval: interval)
            .navigationTitle(model.viewMode.headerTitle(for: interval))
            .toolbar {
                ToolbarItemGroup(placement: .navigation) {
                    Button("Previous", systemImage: "chevron.left") { model.step(by: -1) }
                    Button("Today") { model.goToToday() }
                    Button("Next", systemImage: "chevron.right") { model.step(by: 1) }
                }
                ToolbarItem(placement: .principal) {
                    Picker("View", selection: $model.viewMode) {
                        ForEach(CalendarViewMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                ToolbarItem {
                    RefreshButton(isSyncing: library.syncStates.values.contains(.syncing)) {
                        Task { await library.refreshAll() }
                    }
                }
            }
    }

    @ViewBuilder
    private func content(interval: DateInterval) -> some View {
        switch model.viewMode {
        case .agenda:
            AgendaView(days: AgendaDay.group(library.occurrences(in: interval), in: interval), library: library)
        case .day, .workWeek, .week:
            TimeGridView(
                days: CalendarViewMode.days(in: interval),
                occurrences: library.occurrences(in: interval),
                library: library,
                onSelectDay: model.show(day:)
            )
        case .month:
            let grid = CalendarViewMode.monthGridInterval(containing: model.selectedDate)
            MonthView(
                month: model.selectedDate,
                days: CalendarViewMode.days(in: grid),
                occurrences: library.occurrences(in: grid),
                library: library,
                onSelectDay: model.show(day:)
            )
        }
    }
}

private struct RefreshButton: View {
    let isSyncing: Bool
    let action: () -> Void

    var body: some View {
        if isSyncing {
            ProgressView().controlSize(.small)
        } else {
            Button("Refresh All", systemImage: "arrow.clockwise", action: action)
                .help("Refresh all calendars (⌘R)")
        }
    }
}
