import CalendarCore
import SwiftUI

/// One day in the agenda with the events that overlap it.
struct AgendaDay: Identifiable {
    var start: Date
    var end: Date
    var items: [CalendarOccurrence]

    var id: Date { start }

    /// Groups occurrences by the days they overlap; multi-day events appear on each day.
    static func group(_ occurrences: [CalendarOccurrence], in interval: DateInterval, calendar: Calendar = .current) -> [AgendaDay] {
        var days: [AgendaDay] = []
        var day = calendar.startOfDay(for: interval.start)
        while day < interval.end {
            let next = calendar.date(byAdding: .day, value: 1, to: day)!
            let items = occurrences.filter { item in
                let event = item.occurrence
                return event.start < next && (event.end > day || (event.end == event.start && event.start >= day))
            }
            if !items.isEmpty {
                days.append(AgendaDay(start: day, end: next, items: items))
            }
            day = next
        }
        return days
    }
}

struct AgendaView: View {
    let days: [AgendaDay]
    let library: CalendarLibrary

    var body: some View {
        if days.isEmpty {
            ContentUnavailableView("No Events", systemImage: "calendar", description: Text("Nothing scheduled in this period."))
        } else {
            List {
                ForEach(days) { day in
                    Section {
                        ForEach(day.items) { item in
                            EventButton(item: item, library: library, arrowEdge: .top) {
                                AgendaRow(
                                    title: item.occurrence.title ?? String(localized: "(No title)"),
                                    location: item.occurrence.location,
                                    timeText: Self.timeText(item.occurrence, dayStart: day.start, dayEnd: day.end),
                                    color: library.color(for: item).color,
                                    isTentative: item.occurrence.status == .tentative
                                )
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    } header: {
                        DayHeader(date: day.start)
                    }
                }
            }
            .listStyle(.inset)
        }
    }

    static func timeText(_ event: EventOccurrence, dayStart: Date, dayEnd: Date) -> String {
        let startsToday = event.start >= dayStart
        let endsToday = event.end <= dayEnd
        if event.isAllDay || (!startsToday && !endsToday) {
            return String(localized: "All day")
        }
        let start = event.start.formatted(date: .omitted, time: .shortened)
        let end = event.end.formatted(date: .omitted, time: .shortened)
        switch (startsToday, endsToday) {
        case (true, true): return event.end == event.start ? start : "\(start) – \(end)"
        case (true, false): return String(localized: "\(start) – next day")
        default: return String(localized: "Until \(end)")
        }
    }
}

private struct DayHeader: View {
    let date: Date

    var body: some View {
        HStack(spacing: 6) {
            if Calendar.current.isDateInToday(date) {
                Text("Today").foregroundStyle(Color.accentColor)
            }
            Text(date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        }
        .font(.headline)
    }
}

private struct AgendaRow: View {
    let title: String
    let location: String?
    let timeText: String
    let color: Color
    let isTentative: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Capsule()
                .fill(color)
                .frame(width: 4)
                .opacity(isTentative ? 0.5 : 1)
            Text(timeText)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 150, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .italic(isTentative)
                if let location, !location.isEmpty {
                    Text(location)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }
}
