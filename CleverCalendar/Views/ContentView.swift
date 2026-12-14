import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel
    let library: CalendarLibrary

    var body: some View {
        NavigationSplitView(columnVisibility: sidebarVisibility) {
            SidebarView(model: model, library: library)
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 420)
        } detail: {
            CalendarDetailView(model: model, library: library)
        }
        .sheet(isPresented: $model.isAddingCalendar) {
            AddCalendarSheet(library: library)
        }
    }

    private var sidebarVisibility: Binding<NavigationSplitViewVisibility> {
        Binding {
            model.isSidebarVisible ? .all : .detailOnly
        } set: {
            model.isSidebarVisible = $0 != .detailOnly
        }
    }
}
