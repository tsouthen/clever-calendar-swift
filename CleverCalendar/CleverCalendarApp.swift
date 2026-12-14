import CalendarCore
import SwiftUI

@main
struct CleverCalendarApp: App {
    @State private var model = AppModel()
    @State private var library = CalendarLibrary.live()
    @State private var scheduler: RefreshScheduler?
    @State private var dockIcon = DockIcon()
    @State private var updater = Updater()

    var body: some Scene {
        Window("Clever Calendar", id: "main") {
            ContentView(model: model, library: library)
                .frame(minWidth: 800, minHeight: 500)
                .task {
                    dockIcon.start()
                    library.load()
                    let scheduler = RefreshScheduler(library: library)
                    scheduler.start()
                    self.scheduler = scheduler
                    await library.refreshAll()
                }
        }
        .defaultSize(width: 1200, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add Calendar…") { model.isAddingCalendar = true }
                    .keyboardShortcut("n")
            }
            // Replaces the system Show/Hide Sidebar item (⌃⌘S) to use ⌘B. Everything in the View
            // menu lives in this group: items placed relative to .sidebar vanish when it's replaced.
            CommandGroup(replacing: .sidebar) {
                ForEach(Array(CalendarViewMode.allCases.enumerated()), id: \.element) { index, mode in
                    Button(String(localized: mode.title)) { model.viewMode = mode }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                }
                Divider()
                Button("Go to Today") { model.goToToday() }
                    .keyboardShortcut("t")
                // Disabled while a sheet is open, so ⌘← / ⌘→ still move the cursor in its text fields.
                Button("Previous") { model.step(by: -1) }
                    .keyboardShortcut(.leftArrow)
                    .disabled(model.isShowingSheet)
                Button("Next") { model.step(by: 1) }
                    .keyboardShortcut(.rightArrow)
                    .disabled(model.isShowingSheet)
                Divider()
                Button(model.isSidebarVisible ? "Hide Sidebar" : "Show Sidebar") {
                    withAnimation { model.isSidebarVisible.toggle() }
                }
                .keyboardShortcut("b")
            }
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updater.checkForUpdates() }
            }
            CommandMenu("Calendar") {
                Button("Refresh All") { Task { await library.refreshAll() } }
                    .keyboardShortcut("r")
            }
        }

        Settings {
            SettingsView(model: model, library: library, updater: updater)
        }
    }
}
