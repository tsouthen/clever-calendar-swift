import CalendarCore
import SwiftUI

struct SidebarView: View {
    @Bindable var model: AppModel
    let library: CalendarLibrary

    @State private var removingID: UUID?

    var body: some View {
        List {
            Section("Calendars") {
                ForEach(library.sources) { source in
                    CalendarRow(
                        name: source.name,
                        color: source.color.color,
                        isVisible: source.isVisible,
                        state: library.syncStates[source.id] ?? .idle,
                        lastSynced: library.lastSynced[source.id],
                        toggleVisibility: { library.update(source.id) { $0.isVisible.toggle() } }
                    )
                    .contextMenu {
                        Button("Get Info…") { model.editingCalendarID = source.id }
                        Button("Refresh") { Task { await library.refresh(source.id) } }
                        Divider()
                        Button("Remove…", role: .destructive) { removingID = source.id }
                    }
                }
            }
        }
        .overlay {
            if library.sources.isEmpty {
                ContentUnavailableView {
                    Label("No Calendars", systemImage: "calendar.badge.plus")
                } description: {
                    Text("Add a Google or Outlook calendar address, or a Kopano or other CalDAV account.")
                } actions: {
                    Button("Add Calendar…") { model.isAddingCalendar = true }
                }
            }
        }
        .safeAreaInset(edge: .top) {
            HStack {
                Spacer(minLength: 0)
                DatePicker("Date", selection: $model.selectedDate, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
        }
        .toolbar {
            ToolbarItem {
                Button("Add Calendar", systemImage: "plus") { model.isAddingCalendar = true }
            }
        }
        .sheet(item: $model.editingCalendarID) { id in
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

extension UUID: @retroactive Identifiable {
    public var id: UUID { self }
}

private struct CalendarRow: View {
    let name: String
    let color: Color
    let isVisible: Bool
    let state: SyncState
    let lastSynced: Date?
    let toggleVisibility: () -> Void

    private var updatedText: String {
        guard let lastSynced else { return String(localized: "Not updated yet") }
        return String(localized: "Updated \(lastSynced.formatted(.relative(presentation: .named)))")
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: toggleVisibility) {
                Image(systemName: isVisible ? "checkmark.square.fill" : "square")
                    .foregroundStyle(color)
                    .font(.body)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isVisible ? "Hide \(name)" : "Show \(name)")

            Text(name)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 0)

            switch state {
            case .syncing:
                ProgressView().controlSize(.small)
            case .offline(let message):
                Image(systemName: "wifi.slash")
                    .foregroundStyle(.secondary)
                    .help(String(localized: "Offline: showing saved events. \(updatedText). (\(message))"))
            case .failed(let message):
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help("\(message) \(updatedText).")
            case .idle:
                EmptyView()
            }
        }
        .help(updatedText)
    }
}
