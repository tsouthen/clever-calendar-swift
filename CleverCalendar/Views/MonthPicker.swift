import CalendarCore
import SwiftUI

/// A month grid for the sidebar that grows with the sidebar's width (the system graphical
/// date picker has a fixed size on macOS). Browsing months doesn't change the selection;
/// clicking a day does.
struct MonthPicker: View {
    @Binding var selection: Date

    @Environment(\.calendar) private var calendar
    /// Any date in the month being shown.
    @State private var displayedMonth = Date.now
    /// Width of one day column; rows are made this tall so the days stay square.
    @State private var cellSize: CGFloat = 30

    var body: some View {
        let grid = CalendarViewMode.monthGridInterval(containing: displayedMonth, calendar: calendar)
        let days = CalendarViewMode.days(in: grid, calendar: calendar)
        VStack(spacing: 4) {
            HStack {
                Text(displayedMonth.formatted(.dateTime.month(.wide).year()))
                    .font(.headline)
                Spacer()
                Button("Previous Month", systemImage: "chevron.left") { move(by: -1) }
                Button("This Month", systemImage: "circle.fill") { displayedMonth = .now }
                    .imageScale(.small)
                    .help("Show this month")
                Button("Next Month", systemImage: "chevron.right") { move(by: 1) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            // Otherwise the popover focuses ‹ on opening and draws a ring around it.
            .focusable(false)
            .padding(.bottom, 2)

            Grid(horizontalSpacing: 0, verticalSpacing: 2) {
                GridRow {
                    ForEach(days.prefix(7), id: \.self) { day in
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(Array(stride(from: 0, to: days.count, by: 7)), id: \.self) { start in
                    GridRow {
                        ForEach(days[start..<min(start + 7, days.count)], id: \.self) { day in
                            DayCell(
                                day: day,
                                isSelected: calendar.isDate(day, inSameDayAs: selection),
                                isToday: calendar.isDateInToday(day),
                                isInMonth: calendar.isDate(day, equalTo: displayedMonth, toGranularity: .month),
                                height: cellSize
                            ) {
                                selection = day
                            }
                        }
                    }
                }
            }
        }
        // Keyboard focus rings on the arrows and days were distracting, e.g. on opening the popover.
        .focusEffectDisabled()
        .onGeometryChange(for: CGFloat.self) { $0.size.width / 7 } action: { cellSize = $0 }
        .onAppear { displayedMonth = selection }
        // Follow the selection when it moves to another month (toolbar, Today, other views).
        .onChange(of: selection) { _, newValue in
            if !calendar.isDate(newValue, equalTo: displayedMonth, toGranularity: .month) {
                displayedMonth = newValue
            }
        }
    }

    private func move(by months: Int) {
        displayedMonth = calendar.date(byAdding: .month, value: months, to: displayedMonth) ?? displayedMonth
    }
}

private struct DayCell: View {
    let day: Date
    let isSelected: Bool
    let isToday: Bool
    let isInMonth: Bool
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(day.formatted(.dateTime.day()))
                .font(.callout.weight(isToday ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(foreground)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background {
                    // Square cells at any width; the circle stops growing at 34 points.
                    Group {
                        if isSelected {
                            Circle().fill(isToday ? Color.accentColor : Color.secondary.opacity(0.3))
                        } else if isToday {
                            Circle().strokeBorder(Color.accentColor, lineWidth: 1.5)
                        }
                    }
                    .frame(maxWidth: 34, maxHeight: 34)
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var foreground: Color {
        if isSelected && isToday { return .white }
        if isToday { return .accentColor }
        return isInMonth ? .primary : .secondary.opacity(0.6)
    }
}
