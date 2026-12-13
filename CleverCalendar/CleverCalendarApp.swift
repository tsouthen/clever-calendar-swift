import SwiftUI

@main
struct CleverCalendarApp: App {
    @State private var model = AppModel()
    @State private var library = CalendarLibrary.live()

    var body: some Scene {
        Window("Clever Calendar", id: "main") {
            ContentView(model: model, library: library)
                .frame(minWidth: 800, minHeight: 500)
                .task {
                    library.load()
                    await library.refreshAll()
                }
        }
        .defaultSize(width: 1200, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add Calendar…") { model.isAddingCalendar = true }
                    .keyboardShortcut("n")
            }
            CommandMenu("Calendar") {
                Button("Refresh All") { Task { await library.refreshAll() } }
                    .keyboardShortcut("r")
            }
        }

        Settings {
            SettingsView(library: library)
        }
    }
}
