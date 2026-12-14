import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel
    let library: CalendarLibrary

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model, library: library)
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 420)
        } detail: {
            CalendarDetailView(model: model, library: library)
        }
        .sheet(isPresented: $model.isAddingCalendar) {
            AddCalendarSheet(library: library)
        }
    }
}
