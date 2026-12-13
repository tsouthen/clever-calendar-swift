import CalendarCore
import SwiftUI

struct CalendarDetailView: View {
    @Bindable var model: AppModel

    var body: some View {
        let interval = model.visibleInterval
        ContentUnavailableView {
            Label(model.viewMode.title, systemImage: model.viewMode.systemImage)
        } description: {
            Text("This view is coming in a later milestone.")
        }
        .navigationTitle(model.viewMode.headerTitle(for: interval))
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button("Previous", systemImage: "chevron.left") { model.step(by: -1) }
                Button("Today") { model.goToToday() }
                Button("Next", systemImage: "chevron.right") { model.step(by: 1) }
            }
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $model.viewMode) {
                    ForEach(CalendarViewMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
    }
}
