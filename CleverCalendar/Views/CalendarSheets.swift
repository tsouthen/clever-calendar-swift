import CalendarCore
import SwiftUI

/// Adds a subscribed calendar from an `.ics` address.
struct AddCalendarSheet: View {
    let library: CalendarLibrary

    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var name = ""
    @State private var color: CalendarColor
    @State private var isAdding = false
    @State private var errorMessage: String?

    init(library: CalendarLibrary) {
        self.library = library
        _color = State(initialValue: CalendarColor.nextPreset(excluding: library.sources.map(\.color)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add Calendar")
                .font(.headline)

            Form {
                TextField("Address", text: $address, prompt: Text("https://… or webcal://…"))
                    .onSubmit(add)
                Text("Paste the secret iCal address from Google Calendar settings, or a published calendar link from Outlook.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("Name", text: $name, prompt: Text("Use the calendar's own name"))
                LabeledContent("Color") {
                    ColorSwatchPicker(selection: $color)
                }
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                if isAdding {
                    ProgressView().controlSize(.small)
                    Text("Checking calendar…").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty || isAdding)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func add() {
        guard !isAdding else { return }
        isAdding = true
        errorMessage = nil
        Task {
            do {
                try await library.addSubscription(address: address, name: name, color: color)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isAdding = false
        }
    }
}

/// Edits a calendar's name and color.
struct CalendarInfoSheet: View {
    let library: CalendarLibrary
    let id: UUID

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var color = CalendarColor.presets[0]
    @State private var showsAddress = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Calendar Info")
                .font(.headline)

            Form {
                TextField("Name", text: $name)
                LabeledContent("Color") {
                    ColorSwatchPicker(selection: $color)
                }
                LabeledContent("Address") {
                    if showsAddress, let address = library.address(of: id) {
                        Text(address)
                            .textSelection(.enabled)
                            .lineLimit(3)
                            .truncationMode(.middle)
                    } else {
                        Button("Show") { showsAddress = true }
                    }
                }
                if let synced = library.lastSynced[id] {
                    LabeledContent("Last updated", value: synced.formatted(date: .abbreviated, time: .shortened))
                }
                if case .failed(let message) = library.syncStates[id] {
                    LabeledContent("Status") {
                        Text(message).foregroundStyle(.red)
                    }
                }
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    library.update(id) {
                        if !trimmed.isEmpty { $0.name = trimmed }
                        $0.color = color
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            if let source = library.source(id) {
                name = source.name
                color = source.color
            }
        }
    }
}

/// The preset palette plus a custom color well.
struct ColorSwatchPicker: View {
    @Binding var selection: CalendarColor

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(CalendarColor.presets.enumerated()), id: \.element) { index, preset in
                Button {
                    selection = preset
                } label: {
                    Circle()
                        .fill(preset.color)
                        .frame(width: 16, height: 16)
                        .overlay {
                            if preset == selection {
                                Circle().strokeBorder(.primary, lineWidth: 2).padding(-3)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Color \(index + 1)")
                .accessibilityAddTraits(preset == selection ? .isSelected : [])
            }
            ColorPicker("Custom", selection: Binding(
                get: { selection.color },
                set: { selection = CalendarColor($0) }
            ), supportsOpacity: false)
            .labelsHidden()
        }
    }
}
