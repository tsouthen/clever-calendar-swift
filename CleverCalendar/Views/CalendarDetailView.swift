import CalendarCore
import SwiftUI

struct CalendarDetailView: View {
    @Bindable var model: AppModel
    let library: CalendarLibrary

    var body: some View {
        let interval = model.visibleInterval
        content(interval: interval)
            // Still names the window (Window menu, Mission Control); the toolbar shows DateTitleButton.
            .navigationTitle(model.viewMode.headerTitle(for: interval))
            .toolbar(removing: .title)
            .toolbar {
                ToolbarItemGroup(placement: .navigation) {
                    Button("Previous", systemImage: "chevron.left") { model.step(by: -1) }
                        .focusEffectDisabled()
                    Button("Today") { model.goToToday() }
                        .focusEffectDisabled()
                    Button("Next", systemImage: "chevron.right") { model.step(by: 1) }
                        .focusEffectDisabled()
                }
                ToolbarItem(placement: .navigation) {
                    DateTitleButton(title: model.viewMode.headerTitle(for: interval), selection: $model.selectedDate)
                }
                .hidingSharedBackground()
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

/// The toolbar title; clicking it opens a month picker, for jumping to a date when the sidebar is hidden.
private struct DateTitleButton: View {
    let title: String
    @Binding var selection: Date
    @State private var isPickerShown = false
    @State private var isHovering = false

    var body: some View {
        Button {
            isPickerShown.toggle()
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.headline)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.quaternary.opacity(isHovering || isPickerShown ? 1 : 0), in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovering = $0 }
        .help("Choose a date")
        .accessibilityHint("Opens a month picker")
        .popover(isPresented: $isPickerShown, arrowEdge: .bottom) {
            // Picking a day closes the popover; browsing months doesn't.
            MonthPicker(selection: Binding {
                selection
            } set: {
                selection = $0
                isPickerShown = false
            })
            .frame(width: 260)
            .padding(12)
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

extension ToolbarContent {
    /// Removes the shared glass capsule macOS 26 draws around toolbar items. Earlier systems
    /// have no such background.
    @ToolbarContentBuilder
    func hidingSharedBackground() -> some ToolbarContent {
        if #available(macOS 26, *) {
            self.sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}
