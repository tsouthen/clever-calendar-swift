import SwiftUI

struct SidebarView: View {
    @Bindable var model: AppModel

    var body: some View {
        List {
            Section("Calendars") {
                // Populated from configured calendars in M2.
            }
        }
        .overlay {
            ContentUnavailableView {
                Label("No Calendars", systemImage: "calendar.badge.plus")
            } description: {
                Text("Add a Google or CalDAV calendar to get started.")
            }
        }
        .safeAreaInset(edge: .top) {
            DatePicker("Date", selection: $model.selectedDate, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.top, 8)
        }
        .toolbar {
            ToolbarItem {
                Button("Add Calendar", systemImage: "plus") {
                    // Add-calendar sheet arrives in M2.
                }
                .disabled(true)
            }
        }
    }
}
