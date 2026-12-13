import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel
    let library: CalendarLibrary

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model, library: library)
                .navigationSplitViewColumnWidth(min: 240, ideal: 260, max: 320)
        } detail: {
            CalendarDetailView(model: model, library: library)
        }
        .sheet(isPresented: $model.isAddingCalendar) {
            AddCalendarSheet(library: library)
        }
    }
}
