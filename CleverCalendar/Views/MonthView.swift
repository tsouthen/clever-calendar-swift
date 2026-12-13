import CalendarCore
import SwiftUI

/// A month as whole weeks; each day lists as many events as fit, then "N more".
struct MonthView: View {
    /// Any date in the month shown.
    let month: Date
    let days: [Date]
    let occurrences: [CalendarOccurrence]
    let library: CalendarLibrary
    let onSelectDay: (Date) -> Void

    @Environment(\.calendar) private var calendar

    var body: some View {
        let buckets = DayBuckets.items(for: days, from: occurrences, calendar: calendar)
        let weeks = stride(from: 0, to: days.count, by: 7).map { Array($0..<min($0 + 7, days.count)) }
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(days.prefix(7), id: \.self) { day in
                    Text(day.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 6)
            Divider()
            ForEach(weeks, id: \.first) { week in
                HStack(spacing: 0) {
                    ForEach(week, id: \.self) { index in
                        MonthDayCell(
                            day: days[index],
                            items: buckets[index],
                            isInMonth: calendar.isDate(days[index], equalTo: month, toGranularity: .month),
                            library: library,
                            onSelectDay: onSelectDay
                        )
                        .overlay(alignment: .leading) {
                            if index % 7 != 0 { Rectangle().fill(.separator).frame(width: 1) }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                Divider()
            }
        }
    }
}

private struct MonthDayCell: View {
    let day: Date
    let items: [CalendarOccurrence]
    let isInMonth: Bool
    let library: CalendarLibrary
    let onSelectDay: (Date) -> Void

    @Environment(\.calendar) private var calendar
    static let lineHeight: CGFloat = 18
    static let headerHeight: CGFloat = 24

    var body: some View {
        let isToday = calendar.isDateInToday(day)
        GeometryReader { geometry in
            let capacity = max(0, Int((geometry.size.height - Self.headerHeight - 2) / Self.lineHeight))
            // Leave a line for "N more" when not everything fits.
            let shown = items.count <= capacity ? items.count : max(0, capacity - 1)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer()
                    Button { onSelectDay(day) } label: {
                        Text(day.formatted(.dateTime.day()))
                            .font(.callout.weight(isToday ? .bold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(isToday ? .white : (isInMonth ? .primary : .secondary))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(isToday ? Color.accentColor : .clear, in: .capsule)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help("Show this day")
                }
                .frame(height: Self.headerHeight)

                ForEach(items.prefix(shown)) { item in
                    MonthEventLine(item: item, day: day, library: library)
                        .frame(height: Self.lineHeight)
                }
                if shown < items.count {
                    Button { onSelectDay(day) } label: {
                        Text("\(items.count - shown) more")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 4)
                    }
                    .buttonStyle(.plain)
                    .frame(height: Self.lineHeight)
                }
            }
            .padding(.horizontal, 3)
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            .background(isInMonth ? Color.clear : Color.secondary.opacity(0.06))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct MonthEventLine: View {
    let item: CalendarOccurrence
    let day: Date
    let library: CalendarLibrary

    var body: some View {
        let event = item.occurrence
        if event.isAllDay || event.end.timeIntervalSince(event.start) >= 24 * 3600 {
            AllDayChip(item: item, library: library)
        } else {
            EventButton(item: item, library: library) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(library.color(for: item).color)
                        .frame(width: 7, height: 7)
                    // Continuing from the day before: no start time.
                    if event.start >= day {
                        Text(event.start.formatted(date: .omitted, time: .shortened))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Text(event.title ?? String(localized: "(No title)"))
                        .strikethrough(event.status == .cancelled)
                        .italic(event.status == .tentative)
                }
                .font(.caption)
                .lineLimit(1)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
