import CalendarCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    let library: CalendarLibrary
    let updater: Updater

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                GeneralSettingsView(model: model, updater: updater)
            }
            Tab("Calendars", systemImage: "calendar") {
                CalendarSettingsView(library: library)
            }
            Tab("Categories", systemImage: "tag") {
                CategorySettingsView(library: library)
            }
        }
        .frame(width: 560, height: 420)
    }
}

private struct GeneralSettingsView: View {
    @Bindable var model: AppModel
    let updater: Updater
    @State private var checksAutomatically = false
    @Environment(\.calendar) private var calendar

    var body: some View {
        Form {
            Picker("Work week starts on", selection: $model.workWeekStart) {
                ForEach(0..<7, id: \.self) { index in
                    // Listed from the locale's first weekday; tags use 1 = Sunday … 7 = Saturday.
                    let weekday = (calendar.firstWeekday - 1 + index) % 7 + 1
                    Text(calendar.standaloneWeekdaySymbols[weekday - 1]).tag(weekday)
                }
            }
            Text("Work week view shows five days from this day.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Section("Updates") {
                Toggle("Check for updates automatically", isOn: $checksAutomatically)
                    .onChange(of: checksAutomatically) { updater.automaticallyChecks = checksAutomatically }
                Button("Check Now") { updater.checkForUpdates() }
            }
        }
        .formStyle(.grouped)
        .onAppear { checksAutomatically = updater.automaticallyChecks }
    }
}

/// All calendars in one place: show/hide, edit (Info sheet), remove and drag to reorder.
private struct CalendarSettingsView: View {
    let library: CalendarLibrary

    @State private var editingID: UUID?
    @State private var removingID: UUID?

    var body: some View {
        if library.sources.isEmpty {
            ContentUnavailableView(
                "No Calendars",
                systemImage: "calendar",
                description: Text("Add calendars with File > Add Calendar… (⌘N).")
            )
        } else {
            VStack(alignment: .leading, spacing: 8) {
                List {
                    ForEach(library.sources) { source in
                        CalendarSettingsRow(
                            source: source,
                            detail: detail(for: source),
                            toggleVisibility: { library.update(source.id) { $0.isVisible.toggle() } },
                            showInfo: { editingID = source.id },
                            remove: { removingID = source.id }
                        )
                    }
                    .onMove { library.move(fromOffsets: $0, toOffset: $1) }
                }
                .listStyle(.inset)
                .alternatingRowBackgrounds()
                Text("Drag calendars to change their order in the sidebar.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
            .sheet(item: $editingID) { id in
                CalendarInfoSheet(library: library, id: id)
            }
            .confirmationDialog(
                "Remove \(removingID.flatMap { library.source($0)?.name } ?? "calendar")?",
                isPresented: Binding(get: { removingID != nil }, set: { if !$0 { removingID = nil } }),
                presenting: removingID
            ) { id in
                Button("Remove", role: .destructive) { library.remove(id) }
            } message: { _ in
                Text("Its events will no longer appear. You can add it again with its address.")
            }
        }
    }

    private func detail(for source: CalendarSource) -> String {
        switch source.kind {
        case .subscription(let provider):
            switch provider {
            case .google: String(localized: "Google subscription")
            case .outlook: String(localized: "Outlook subscription")
            case .icloud: String(localized: "iCloud subscription")
            case .other: String(localized: "Subscription")
            }
        case .caldav(let accountID, _):
            if let account = library.account(accountID) {
                "\(account.username) · \(account.serverURL.host() ?? account.serverURL.absoluteString)"
            } else {
                String(localized: "CalDAV")
            }
        }
    }
}

private struct CalendarSettingsRow: View {
    let source: CalendarSource
    let detail: String
    let toggleVisibility: () -> Void
    let showInfo: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: toggleVisibility) {
                Image(systemName: source.isVisible ? "checkmark.square.fill" : "square")
                    .foregroundStyle(source.color.color)
                    .font(.title3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(source.isVisible ? "Hide \(source.name)" : "Show \(source.name)")
            .help(source.isVisible ? "Hide this calendar's events" : "Show this calendar's events")

            VStack(alignment: .leading, spacing: 1) {
                Text(source.name)
                    .lineLimit(1)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            Button("Info…", action: showInfo)
                .controlSize(.small)
            Button("Remove", systemImage: "minus.circle.fill", role: .destructive, action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Remove \(source.name)")
        }
        .padding(.vertical, 3)
    }
}

/// Colors for event categories. Servers send category names but not their colors, so the
/// user sets them here; a colored category overrides the calendar's color.
private struct CategorySettingsView: View {
    let library: CalendarLibrary

    var body: some View {
        let names = library.knownCategories
        if names.isEmpty {
            ContentUnavailableView(
                "No Categories",
                systemImage: "tag",
                description: Text("Categories set on events in Kopano, Outlook or other calendars appear here.")
            )
        } else {
            Form {
                Section {
                    ForEach(names, id: \.self) { name in
                        CategoryRow(name: name, library: library)
                    }
                } footer: {
                    Text("Events with a colored category are shown in that color instead of their calendar's color. Category colors aren't shared by the server, so set them to match your other apps.")
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
    }
}

private struct CategoryRow: View {
    let name: String
    let library: CalendarLibrary

    var body: some View {
        let color = library.categoryColor(name)
        LabeledContent(name) {
            if let color {
                HStack {
                    ColorSwatchPicker(selection: Binding(
                        get: { color },
                        set: { library.setCategoryColor($0, for: name) }
                    ))
                    Button("Clear", systemImage: "xmark.circle.fill") {
                        library.setCategoryColor(nil, for: name)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Use the calendar's color")
                }
            } else {
                Button("Set Color") {
                    library.setCategoryColor(CalendarColor.nextPreset(excluding: Array(library.categoryColors.values)), for: name)
                }
            }
        }
    }
}
