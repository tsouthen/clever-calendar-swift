import CalendarCore
import SwiftUI

/// Adds a subscribed `.ics` calendar or calendars from a CalDAV account.
struct AddCalendarSheet: View {
    enum Kind: Hashable { case subscription, caldav }

    let library: CalendarLibrary
    @State private var kind = Kind.subscription

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add Calendar")
                .font(.headline)
            Picker("Type", selection: $kind) {
                Text("Subscription").tag(Kind.subscription)
                Text("CalDAV Account").tag(Kind.caldav)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch kind {
            case .subscription: AddSubscriptionForm(library: library)
            case .caldav: AddCalDAVForm(library: library)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}

/// A read-only `.ics` feed from an address.
private struct AddSubscriptionForm: View {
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

        ErrorLabel(message: errorMessage)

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

/// Signs in to a CalDAV server (Kopano or other), then lets the user pick calendars.
private struct AddCalDAVForm: View {
    let library: CalendarLibrary

    @Environment(\.dismiss) private var dismiss
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var found: (serverURL: URL, discovery: CalDAVDiscovery)?
    @State private var selection: Set<URL> = []

    var body: some View {
        if let found {
            chooser(found.discovery)
        } else {
            signIn
        }
    }

    private var signIn: some View {
        Group {
            Form {
                TextField("Server", text: $server, prompt: Text("dav.example.com"))
                TextField("User name", text: $username)
                    .textContentType(.username)
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .onSubmit(signInAction)
                Text("For Kopano and other CalDAV servers. The password is saved in your keychain.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ErrorLabel(message: errorMessage)

            HStack {
                if isWorking {
                    ProgressView().controlSize(.small)
                    Text("Signing in…").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Sign In", action: signInAction)
                    .keyboardShortcut(.defaultAction)
                    .disabled(server.trimmingCharacters(in: .whitespaces).isEmpty || username.isEmpty || password.isEmpty || isWorking)
            }
        }
    }

    private func chooser(_ discovery: CalDAVDiscovery) -> some View {
        let eventCalendars = discovery.calendars.filter(\.supportsEvents)
        return Group {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Choose calendars to show")
                    Spacer()
                    if discovery.isKopano {
                        Label("Kopano", systemImage: "checkmark.seal")
                            .foregroundStyle(.secondary)
                            .help("Kopano server detected")
                    }
                }
                if eventCalendars.isEmpty {
                    Text("This account has no event calendars.")
                        .foregroundStyle(.secondary)
                }
                ForEach(eventCalendars) { calendar in
                    let isAdded = library.contains(calendarURL: calendar.url)
                    Toggle(isOn: Binding(
                        get: { isAdded || selection.contains(calendar.url) },
                        set: { isOn in
                            if isOn { selection.insert(calendar.url) } else { selection.remove(calendar.url) }
                        }
                    )) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill((calendar.color ?? .presets[9]).color)
                                .frame(width: 10, height: 10)
                            Text(calendar.name)
                            if isAdded {
                                Text("Added").foregroundStyle(.secondary)
                            } else if calendar.isInbox {
                                Text("Invitations").foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(isAdded)
                }
            }

            ErrorLabel(message: errorMessage)

            HStack {
                Button("Back") {
                    found = nil
                    errorMessage = nil
                }
                if isWorking {
                    ProgressView().controlSize(.small)
                    Text("Downloading events…").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add", action: addAction)
                    .keyboardShortcut(.defaultAction)
                    .disabled(selection.isEmpty || isWorking)
            }
        }
    }

    private func signInAction() {
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        Task {
            do {
                let result = try await library.discoverCalDAV(server: server, username: username, password: password)
                selection = Set(result.discovery.calendars
                    .filter { $0.supportsEvents && !$0.isInbox && !library.contains(calendarURL: $0.url) }
                    .map(\.url))
                found = result
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }

    private func addAction() {
        guard let found, !isWorking else { return }
        isWorking = true
        errorMessage = nil
        let chosen = found.discovery.calendars.filter { selection.contains($0.url) }
        Task {
            do {
                try await library.addCalDAV(serverURL: found.serverURL, username: username, password: password,
                                            isKopano: found.discovery.isKopano, calendars: chosen)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }
}

private struct ErrorLabel: View {
    let message: String?

    var body: some View {
        if let message {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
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
    @State private var newPassword = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Calendar Info")
                .font(.headline)

            Form {
                TextField("Name", text: $name)
                LabeledContent("Color") {
                    ColorSwatchPicker(selection: $color)
                }
                if let accountID = library.source(id)?.accountID, let account = library.account(accountID) {
                    LabeledContent("Server") {
                        Text(account.serverURL.host() ?? account.serverURL.absoluteString)
                            .textSelection(.enabled)
                    }
                    LabeledContent("User name") {
                        Text(account.username).textSelection(.enabled)
                    }
                    if account.isKopano {
                        LabeledContent("Server type", value: "Kopano")
                    }
                    SecureField("Password", text: $newPassword, prompt: Text("Unchanged"))
                } else {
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
                }
                if let synced = library.lastSynced[id] {
                    LabeledContent("Last updated", value: synced.formatted(date: .abbreviated, time: .shortened))
                }
                switch library.syncStates[id] {
                case .failed(let message):
                    LabeledContent("Status") {
                        Text(message).foregroundStyle(.red)
                    }
                case .offline(let message):
                    LabeledContent("Status") {
                        Text("Offline: showing saved events. \(message)").foregroundStyle(.secondary)
                    }
                default:
                    EmptyView()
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
                    if !newPassword.isEmpty, let accountID = library.source(id)?.accountID {
                        let password = newPassword
                        Task { await library.setPassword(password, forAccount: accountID) }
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
