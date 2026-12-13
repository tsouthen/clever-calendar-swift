import CalendarCore
import SwiftUI

/// Day, work week and week views: day headers, an all-day row and a scrolling 24-hour grid.
struct TimeGridView: View {
    let days: [Date]
    let occurrences: [CalendarOccurrence]
    let library: CalendarLibrary
    let onSelectDay: (Date) -> Void

    static let hourHeight: CGFloat = 48
    static let gutterWidth: CGFloat = 56
    /// Where the grid scrolls to when it appears or the days change.
    static let firstVisibleHour = 7

    @Environment(\.calendar) private var calendar
    @State private var scrollPosition = ScrollPosition()

    /// A little above the first visible hour's line, so its label isn't cut off.
    private func scrollToMorning() {
        scrollPosition.scrollTo(y: CGFloat(Self.firstVisibleHour) * Self.hourHeight - 10)
    }

    var body: some View {
        let columns = DayColumn.make(days: days, occurrences: occurrences, calendar: calendar)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: Self.gutterWidth, height: 1)
                ForEach(columns) { column in
                    DayHeader(day: column.day, isSingleDay: days.count == 1) { onSelectDay(column.day) }
                }
            }
            .padding(.vertical, 6)

            if columns.contains(where: { !$0.allDay.isEmpty }) {
                AllDayRow(columns: columns, library: library)
            }
            Divider()

            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 0) {
                    HourGutter()
                    ForEach(columns) { column in
                        DayColumnView(column: column, library: library)
                    }
                }
                .frame(height: Self.hourHeight * 24)
                .background(alignment: .topLeading) { HourLines() }
            }
            .scrollPosition($scrollPosition)
            .onAppear(perform: scrollToMorning)
            .onChange(of: days) { scrollToMorning() }
        }
    }
}

/// One day's events split into the all-day row and the timed grid.
struct DayColumn: Identifiable {
    struct Timed: Identifiable {
        var item: CalendarOccurrence
        /// Minutes from local midnight, clipped to the day.
        var startMinute: Double
        var endMinute: Double
        var slot: TimelineLayout.Slot
        var id: String { item.id }
    }

    var day: Date
    var allDay: [CalendarOccurrence]
    var timed: [Timed]
    var id: Date { day }

    static func make(days: [Date], occurrences: [CalendarOccurrence], calendar: Calendar) -> [DayColumn] {
        let buckets = DayBuckets.items(for: days, from: occurrences, calendar: calendar)
        return zip(days, buckets).map { day, items in
            let next = calendar.date(byAdding: .day, value: 1, to: day)!
            // All-day events, and timed ones lasting a day or more, go in the all-day row.
            let isAllDayRow = { (item: CalendarOccurrence) in
                item.occurrence.isAllDay || item.occurrence.end.timeIntervalSince(item.occurrence.start) >= 24 * 3600
            }
            let timedItems = items.filter { !isAllDayRow($0) }
            let clipped = timedItems.map { item in
                (start: max(item.occurrence.start, day), end: min(item.occurrence.end, next))
            }
            let slots = TimelineLayout.slots(for: clipped)
            let timed = timedItems.indices.map { index in
                Timed(
                    item: timedItems[index],
                    startMinute: minutes(clipped[index].start, day: day, next: next, calendar: calendar),
                    endMinute: minutes(clipped[index].end, day: day, next: next, calendar: calendar),
                    slot: slots[index]
                )
            }
            return DayColumn(day: day, allDay: items.filter(isAllDayRow), timed: timed)
        }
    }

    /// Wall-clock minutes, so positions match the hour labels even on DST-change days.
    static func minutes(_ date: Date, day: Date, next: Date, calendar: Calendar) -> Double {
        if date >= next { return 24 * 60 }
        if date <= day { return 0 }
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double(parts.hour! * 60 + parts.minute!) + Double(parts.second!) / 60
    }
}

private struct DayHeader: View {
    let day: Date
    let isSingleDay: Bool
    let action: () -> Void

    @Environment(\.calendar) private var calendar

    var body: some View {
        let isToday = calendar.isDateInToday(day)
        Button(action: action) {
            HStack(spacing: 6) {
                Text(day.formatted(.dateTime.weekday(isSingleDay ? .wide : .abbreviated)))
                    .foregroundStyle(.secondary)
                Text(day.formatted(.dateTime.day()))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(isToday ? .white : .primary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(isToday ? Color.accentColor : .clear, in: .capsule)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isSingleDay)
        .help(isSingleDay ? "" : String(localized: "Show this day"))
    }
}

private struct AllDayRow: View {
    let columns: [DayColumn]
    let library: CalendarLibrary

    var body: some View {
        let maxCount = columns.map(\.allDay.count).max() ?? 0
        ScrollView(.vertical) {
            HStack(alignment: .top, spacing: 0) {
                Text("all-day")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(width: TimeGridView.gutterWidth - 8, alignment: .trailing)
                    .padding(.trailing, 8)
                ForEach(columns) { column in
                    VStack(spacing: 2) {
                        ForEach(column.allDay) { item in
                            AllDayChip(item: item, library: library)
                        }
                    }
                    .padding(.horizontal, 2)
                    .frame(maxWidth: .infinity, alignment: .top)
                }
            }
            .padding(.vertical, 3)
        }
        // Up to three chips without scrolling.
        .frame(height: CGFloat(min(maxCount, 3)) * 20 + 6)
    }
}

private struct HourGutter: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                Text(Self.label(hour))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(width: TimeGridView.gutterWidth - 8, height: TimeGridView.hourHeight, alignment: .topTrailing)
                    .padding(.trailing, 8)
                    .offset(y: -6)
                    .opacity(hour == 0 ? 0 : 1)
            }
        }
    }

    static func label(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now)!
        return date.formatted(.dateTime.hour())
    }
}

private struct HourLines: View {
    var body: some View {
        Canvas { context, size in
            for hour in 1..<24 {
                let y = CGFloat(hour) * TimeGridView.hourHeight
                var line = Path()
                line.move(to: CGPoint(x: TimeGridView.gutterWidth, y: y))
                line.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(line, with: .style(.separator), lineWidth: 1)
            }
        }
    }
}

private struct DayColumnView: View {
    let column: DayColumn
    let library: CalendarLibrary

    @Environment(\.calendar) private var calendar

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width - 4
            ZStack(alignment: .topLeading) {
                if calendar.isDateInToday(column.day) {
                    Color.accentColor.opacity(0.04)
                }
                ForEach(column.timed) { timed in
                    let columnWidth = width / CGFloat(timed.slot.columnCount)
                    let y = timed.startMinute / 60 * TimeGridView.hourHeight
                    let height = max((timed.endMinute - timed.startMinute) / 60 * TimeGridView.hourHeight, 18)
                    EventBlock(item: timed.item, library: library, showsTime: height >= 36)
                        .frame(width: columnWidth - 2, height: height - 1)
                        .offset(x: 2 + CGFloat(timed.slot.column) * columnWidth, y: y)
                }
                if calendar.isDateInToday(column.day) {
                    NowLine(day: column.day)
                }
            }
        }
        .overlay(alignment: .leading) {
            Rectangle().fill(.separator).frame(width: 1)
        }
    }
}

private struct NowLine: View {
    let day: Date

    @Environment(\.calendar) private var calendar

    var body: some View {
        TimelineView(.everyMinute) { context in
            let minutes = DayColumn.minutes(context.date, day: day, next: calendar.date(byAdding: .day, value: 1, to: day)!, calendar: calendar)
            HStack(spacing: 0) {
                Circle().fill(.red).frame(width: 7, height: 7)
                Rectangle().fill(.red).frame(height: 1.5)
            }
            .offset(x: -3, y: minutes / 60 * TimeGridView.hourHeight - 3.5)
            .allowsHitTesting(false)
        }
    }
}
