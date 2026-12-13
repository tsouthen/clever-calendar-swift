import CalendarCore
import SwiftUI

struct SettingsView: View {
    let library: CalendarLibrary

    var body: some View {
        TabView {
            Tab("Categories", systemImage: "tag") {
                CategorySettingsView(library: library)
            }
        }
        .frame(width: 560, height: 420)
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
