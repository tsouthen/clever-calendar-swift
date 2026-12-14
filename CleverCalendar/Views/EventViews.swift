import CalendarCore
import SwiftUI

/// The occurrences that overlap each day, in display order (all-day first, then by start).
enum DayBuckets {
    static func items(for days: [Date], from occurrences: [CalendarOccurrence], calendar: Calendar) -> [[CalendarOccurrence]] {
        days.map { day in
            let next = calendar.date(byAdding: .day, value: 1, to: day)!
            return occurrences
                .filter { overlaps($0.occurrence, dayStart: day, dayEnd: next) }
                .sorted { ($0.occurrence.isAllDay ? 0 : 1, $0.occurrence.start) < ($1.occurrence.isAllDay ? 0 : 1, $1.occurrence.start) }
        }
    }

    static func overlaps(_ event: EventOccurrence, dayStart: Date, dayEnd: Date) -> Bool {
        event.start < dayEnd && (event.end > dayStart || (event.end == event.start && event.start >= dayStart))
    }
}

/// A colored event: a block in the time grid or a line in the month grid. Click for details.
struct EventButton<Label: View>: View {
    let item: CalendarOccurrence
    let library: CalendarLibrary
    /// Beside the event in grids; below full-width agenda rows.
    var arrowEdge: Edge = .trailing
    @ViewBuilder let label: () -> Label

    @State private var isShowingDetails = false

    var body: some View {
        Button {
            isShowingDetails = true
        } label: {
            label()
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(item.occurrence.title ?? String(localized: "(No title)"))
        .popover(isPresented: $isShowingDetails, arrowEdge: arrowEdge) {
            EventDetailView(item: item, library: library)
        }
    }
}

/// A timed event in a day column.
struct EventBlock: View {
    let item: CalendarOccurrence
    let library: CalendarLibrary
    /// Room for a second line with the time.
    let showsTime: Bool

    var body: some View {
        let color = library.color(for: item).color
        let event = item.occurrence
        EventButton(item: item, library: library) {
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title ?? String(localized: "(No title)"))
                    .font(.caption.weight(.semibold))
                    .strikethrough(event.status == .cancelled)
                if showsTime {
                    Text(event.start.formatted(date: .omitted, time: .shortened))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .italic(event.status == .tentative)
            .padding(.leading, 6)
            .padding(.trailing, 2)
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(color.opacity(event.status == .tentative ? 0.12 : 0.25))
            .overlay(alignment: .leading) {
                Rectangle().fill(color).frame(width: 3)
            }
            .clipShape(.rect(cornerRadius: 4))
        }
    }
}

/// An all-day event as a filled chip (all-day row, month grid).
struct AllDayChip: View {
    let item: CalendarOccurrence
    let library: CalendarLibrary

    var body: some View {
        let color = library.color(for: item).color
        EventButton(item: item, library: library) {
            Text(item.occurrence.title ?? String(localized: "(No title)"))
                .font(.caption)
                .lineLimit(1)
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(color.opacity(item.occurrence.status == .tentative ? 0.6 : 1), in: .rect(cornerRadius: 4))
        }
    }
}

/// Details shown when clicking an event.
struct EventDetailView: View {
    let item: CalendarOccurrence
    let library: CalendarLibrary

    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let event = item.occurrence
        let source = library.source(item.calendarID)
        VStack(alignment: .leading, spacing: 10) {
            Text(event.title ?? String(localized: "(No title)"))
                .font(.headline)
                .strikethrough(event.status == .cancelled)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            Text(Self.whenText(event))
                .foregroundStyle(.secondary)

            if event.status != .confirmed {
                Text(event.status == .tentative ? "Tentative" : "Cancelled")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.orange)
            }

            if let location = event.location, !location.isEmpty {
                Label {
                    LinkedText(text: location, style: .body)
                } icon: {
                    Image(systemName: "mappin.and.ellipse")
                }
            }

            if let source {
                Label {
                    Text(source.name)
                } icon: {
                    Circle().fill(source.color.color).frame(width: 10, height: 10)
                }
            }

            if !event.categories.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "tag").foregroundStyle(.secondary)
                    ForEach(event.categories, id: \.self) { name in
                        CategoryTag(name: name, color: library.categoryColor(name)?.color)
                    }
                    Spacer(minLength: 0)
                    Button("Colors…") { openSettings() }
                        .controlSize(.small)
                        .help("Choose colors for categories")
                }
            }

            if let urlText = event.url, let url = URL(string: urlText), url.scheme?.hasPrefix("http") == true {
                Link(urlText, destination: url)
                    .pointerStyle(.link)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            if let notes = event.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                Divider()
                ScrollView {
                    LinkedText(text: notes, style: .callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 200)
            }
        }
        .padding(16)
        .frame(width: 320, alignment: .leading)
    }

    static func whenText(_ event: EventOccurrence, calendar: Calendar = .current) -> String {
        if event.isAllDay {
            let lastDay = calendar.date(byAdding: .day, value: -1, to: event.end) ?? event.start
            if calendar.isDate(lastDay, inSameDayAs: event.start) || lastDay < event.start {
                return event.start.formatted(.dateTime.weekday(.wide).month(.wide).day().year()) + " · " + String(localized: "All day")
            }
            return (event.start..<lastDay).formatted(.interval.weekday(.abbreviated).month(.abbreviated).day().year())
        }
        if event.end <= event.start {
            return event.start.formatted(.dateTime.weekday(.wide).month(.wide).day().hour().minute())
        }
        return (event.start..<event.end).formatted(.interval.weekday(.wide).month(.wide).day().hour().minute())
    }
}

struct CategoryTag: View {
    let name: String
    let color: Color?

    var body: some View {
        HStack(spacing: 4) {
            if let color {
                Circle().fill(color).frame(width: 8, height: 8)
            }
            Text(name)
        }
        .font(.caption)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(.quaternary, in: .capsule)
    }
}

/// Selectable text whose web addresses are clickable. SwiftUI's `Text` with `.textSelection`
/// keeps the I-beam cursor over links, so this uses a read-only `NSTextView`, which shows the
/// pointing hand and still allows selecting and copying.
struct LinkedText: NSViewRepresentable {
    let text: String
    let style: NSFont.TextStyle

    func makeNSView(context: Context) -> NSTextView {
        let view = NSTextView()
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        view.textStorage?.setAttributedString(attributedText)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 300
        let bounds = attributedText.boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        return CGSize(width: width, height: ceil(bounds.height))
    }

    private var attributedText: NSAttributedString {
        let result = NSMutableAttributedString(string: text, attributes: [
            .font: NSFont.preferredFont(forTextStyle: style),
            .foregroundColor: NSColor.labelColor,
        ])
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return result }
        for match in detector.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) {
            if let url = match.url { result.addAttribute(.link, value: url, range: match.range) }
        }
        return result
    }
}
