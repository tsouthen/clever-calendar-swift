import CalendarCore
import Foundation
import Observation
import os

/// An occurrence tagged with the calendar it came from.
struct CalendarOccurrence: Identifiable, Hashable {
    var calendarID: UUID
    var occurrence: EventOccurrence

    var id: String { "\(calendarID.uuidString)/\(occurrence.id)" }
}

enum SyncState: Equatable {
    case idle
    case syncing
    /// The server couldn't be reached (no network, VPN down…); saved events are still shown.
    case offline(String)
    case failed(String)
}

/// The user's calendars: their settings, cached feeds and sync status.
@Observable
final class CalendarLibrary {
    private(set) var sources: [CalendarSource] = []
    private(set) var accounts: [CalDAVAccount] = []
    /// Colors the user picked for event categories (e.g. Kopano/Outlook categories), by name.
    private(set) var categoryColors: [String: CalendarColor] = [:]
    private(set) var syncStates: [UUID: SyncState] = [:]
    private(set) var lastSynced: [UUID: Date] = [:]
    /// Bumped whenever events or visibility change, so derived views can recompute.
    private(set) var revision = 0

    @ObservationIgnored private var calendars: [UUID: ICSCalendar] = [:]
    @ObservationIgnored private var validators: [UUID: FeedValidators] = [:]
    @ObservationIgnored private var calDAVCaches: [UUID: CalDAVCache] = [:]
    @ObservationIgnored private var occurrenceCache: (key: String, value: [CalendarOccurrence])?
    @ObservationIgnored private var categoryCache: (revision: Int, names: [String])?

    private let store: CalendarStore
    private let secrets: any SecretStore
    private let fetcher: SubscriptionFetcher
    private let session: URLSession
    private let logger = Logger(subsystem: "com.listotechnologies.clevercalendar", category: "library")

    init(store: CalendarStore, secrets: any SecretStore, fetcher: SubscriptionFetcher = SubscriptionFetcher(), session: URLSession = .shared) {
        self.store = store
        self.secrets = secrets
        self.fetcher = fetcher
        self.session = session
    }

    static func live() -> CalendarLibrary {
        let store = (try? CalendarStore.applicationSupport())
            ?? CalendarStore(directory: FileManager.default.temporaryDirectory.appending(path: "Clever Calendar"))
        return CalendarLibrary(store: store, secrets: KeychainSecretStore(service: "com.listotechnologies.clevercalendar"))
    }

    // MARK: Loading and syncing

    /// Loads saved calendars and their cached events. Call once at launch, then `refreshAll()`.
    func load() {
        do {
            sources = try store.loadSources()
            accounts = try store.loadAccounts()
            categoryColors = try store.loadCategoryColors()
        } catch {
            logger.error("Couldn't read calendar list: \(error.localizedDescription)")
        }
        for source in sources {
            switch source.kind {
            case .subscription:
                if let feed = store.loadFeed(source.id) {
                    calendars[source.id] = feed.calendar
                    validators[source.id] = feed.validators
                    lastSynced[source.id] = feed.fetchedAt
                }
            case .caldav:
                if let cache = store.loadCalDAV(source.id) {
                    calDAVCaches[source.id] = cache
                    calendars[source.id] = cache.calendar
                    lastSynced[source.id] = cache.fetchedAt
                }
            }
            syncStates[source.id] = .idle
        }
        revision += 1
    }

    /// - Parameter minimumAge: skip calendars that synced successfully more recently than this
    ///   (automatic refreshes pass a value; the Refresh command refreshes everything).
    func refreshAll(minimumAge: TimeInterval = 0) async {
        let due = sources.filter { source in
            guard minimumAge > 0, syncStates[source.id] == .idle, let synced = lastSynced[source.id] else { return true }
            return Date.now.timeIntervalSince(synced) >= minimumAge
        }
        await withTaskGroup(of: Void.self) { group in
            for source in due {
                group.addTask { await self.refresh(source.id) }
            }
        }
    }

    /// Calendars whose last refresh couldn't reach the server.
    var hasOfflineCalendars: Bool {
        syncStates.values.contains { if case .offline = $0 { true } else { false } }
    }

    func refresh(_ id: UUID) async {
        guard syncStates[id] != .syncing, let source = source(id) else { return }
        syncStates[id] = .syncing
        do {
            switch source.kind {
            case .subscription:
                try await refreshSubscription(id)
            case .caldav(let accountID, let calendarURL):
                try await refreshCalDAV(id, accountID: accountID, calendarURL: calendarURL)
            }
            guard sources.contains(where: { $0.id == id }) else { return }
            lastSynced[id] = .now
            syncStates[id] = .idle
        } catch {
            guard sources.contains(where: { $0.id == id }) else { return }
            logger.error("Refresh failed for \(id): \(error.localizedDescription)")
            syncStates[id] = Self.isConnectivityError(error) ? .offline(error.localizedDescription) : .failed(error.localizedDescription)
        }
    }

    private static func isConnectivityError(_ error: Error) -> Bool {
        switch error {
        case FeedError.network, CalDAVError.network: true
        default: false
        }
    }

    private func refreshSubscription(_ id: UUID) async throws {
        guard let text = try secrets.secret(for: id.uuidString),
              let url = SubscriptionFetcher.normalizedURL(text)
        else { throw FeedError.invalidURL }
        let result = try await fetcher.fetch(url, previous: validators[id])
        // The calendar may have been removed while the request was in flight.
        guard sources.contains(where: { $0.id == id }) else { return }
        switch result {
        case .unchanged(let newValidators):
            validators[id] = newValidators
            if let calendar = calendars[id] {
                save(CachedFeed(calendar: calendar, validators: newValidators, fetchedAt: .now), for: id)
            }
        case .updated(let calendar, let newValidators):
            calendars[id] = calendar
            validators[id] = newValidators
            save(CachedFeed(calendar: calendar, validators: newValidators, fetchedAt: .now), for: id)
            revision += 1
        }
    }

    private func refreshCalDAV(_ id: UUID, accountID: UUID, calendarURL: URL) async throws {
        let client = try client(for: accountID)
        let result = try await client.sync(calendarURL, previous: calDAVCaches[id])
        guard sources.contains(where: { $0.id == id }) else { return }
        var cache: CalDAVCache
        switch result {
        case .unchanged:
            guard let previous = calDAVCaches[id] else { return }
            cache = previous
            cache.fetchedAt = .now
        case .updated(let updated):
            cache = updated
            calendars[id] = updated.calendar
            revision += 1
        }
        calDAVCaches[id] = cache
        do {
            try store.saveCalDAV(cache, for: id)
        } catch {
            logger.error("Couldn't cache calendar \(id): \(error.localizedDescription)")
        }
    }

    private func client(for accountID: UUID) throws -> CalDAVClient {
        guard let account = account(accountID) else { throw CalDAVError.noCalendarHome }
        guard let password = try secrets.secret(for: accountID.uuidString) else { throw CalDAVError.unauthorized }
        return CalDAVClient(serverURL: account.serverURL, username: account.username, password: password, session: session)
    }

    // MARK: Editing

    /// Fetches the feed first so a bad address is reported before anything is saved.
    /// - Parameter name: nil or blank to use the feed's own name.
    func addSubscription(address: String, name: String?, color: CalendarColor) async throws {
        guard let url = SubscriptionFetcher.normalizedURL(address) else { throw FeedError.invalidURL }
        guard case .updated(let calendar, let feedValidators) = try await fetcher.fetch(url) else {
            throw FeedError.notACalendar
        }
        let provider = SubscriptionProvider.detect(url: url, productID: calendar.productID)
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let source = CalendarSource(
            name: trimmed.isEmpty ? (calendar.name ?? provider.defaultCalendarName) : trimmed,
            color: color,
            kind: .subscription(provider: provider)
        )
        try secrets.setSecret(url.absoluteString, for: source.id.uuidString)
        sources.append(source)
        calendars[source.id] = calendar
        validators[source.id] = feedValidators
        lastSynced[source.id] = .now
        syncStates[source.id] = .idle
        save(CachedFeed(calendar: calendar, validators: feedValidators, fetchedAt: .now), for: source.id)
        saveSources()
        revision += 1
    }

    func update(_ id: UUID, _ change: (inout CalendarSource) -> Void) {
        guard let index = sources.firstIndex(where: { $0.id == id }) else { return }
        change(&sources[index])
        saveSources()
        revision += 1
    }

    /// Reorders calendars (sidebar and Settings); the order is saved with them.
    func move(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        sources.moveElements(fromOffsets: offsets, toOffset: destination)
        saveSources()
        revision += 1
    }

    func remove(_ id: UUID) {
        guard let source = source(id) else { return }
        sources.removeAll { $0.id == id }
        calendars[id] = nil
        validators[id] = nil
        calDAVCaches[id] = nil
        syncStates[id] = nil
        lastSynced[id] = nil
        store.deleteFeed(id)
        switch source.kind {
        case .subscription:
            try? secrets.deleteSecret(for: id.uuidString)
        case .caldav(let accountID, _):
            // The account (and its password) goes with its last calendar.
            if !sources.contains(where: { $0.accountID == accountID }) {
                accounts.removeAll { $0.id == accountID }
                try? secrets.deleteSecret(for: accountID.uuidString)
                saveAccounts()
            }
        }
        saveSources()
        revision += 1
    }

    /// The subscription address, for showing in the info sheet.
    func address(of id: UUID) -> String? {
        try? secrets.secret(for: id.uuidString)
    }

    // MARK: CalDAV accounts

    func account(_ id: UUID) -> CalDAVAccount? {
        accounts.first { $0.id == id }
    }

    /// Signs in and lists the account's calendars, without saving anything.
    func discoverCalDAV(server: String, username: String, password: String) async throws -> (serverURL: URL, discovery: CalDAVDiscovery) {
        guard let serverURL = CalDAVClient.normalizedServerURL(server) else { throw CalDAVError.invalidURL }
        let client = CalDAVClient(serverURL: serverURL, username: username, password: password, session: session)
        return (serverURL, try await client.discover())
    }

    /// Whether a calendar from this server is already in the list.
    func contains(calendarURL: URL) -> Bool {
        sources.contains { $0.calendarURL == calendarURL }
    }

    /// Saves the login (reusing an existing account for the same server and user, with the new
    /// password) and adds the chosen calendars, then syncs them.
    func addCalDAV(serverURL: URL, username: String, password: String, isKopano: Bool, calendars chosen: [CalDAVCalendarInfo]) async throws {
        var account = accounts.first { $0.serverURL == serverURL && $0.username == username }
            ?? CalDAVAccount(serverURL: serverURL, username: username, isKopano: isKopano)
        account.isKopano = isKopano
        try secrets.setSecret(password, for: account.id.uuidString)
        if let index = accounts.firstIndex(where: { $0.id == account.id }) {
            accounts[index] = account
        } else {
            accounts.append(account)
        }
        saveAccounts()

        var added: [UUID] = []
        for info in chosen where !contains(calendarURL: info.url) {
            let source = CalendarSource(
                name: info.name,
                color: info.color ?? CalendarColor.nextPreset(excluding: sources.map(\.color)),
                kind: .caldav(accountID: account.id, calendarURL: info.url)
            )
            sources.append(source)
            syncStates[source.id] = .idle
            added.append(source.id)
        }
        saveSources()
        revision += 1
        // Previously failing calendars of this account may work with the new password.
        let retry = sources.filter { $0.accountID == account.id && !added.contains($0.id) }.map(\.id)
        await withTaskGroup(of: Void.self) { group in
            for id in added + retry {
                group.addTask { await self.refresh(id) }
            }
        }
    }

    /// Replaces an account's saved password and re-syncs its calendars.
    func setPassword(_ password: String, forAccount accountID: UUID) async {
        do {
            try secrets.setSecret(password, for: accountID.uuidString)
        } catch {
            logger.error("Couldn't save password: \(error.localizedDescription)")
            return
        }
        let ids = sources.filter { $0.accountID == accountID }.map(\.id)
        await withTaskGroup(of: Void.self) { group in
            for id in ids { group.addTask { await self.refresh(id) } }
        }
    }

    // MARK: Occurrences

    /// Events from visible calendars that overlap `interval`, sorted by start.
    func occurrences(in interval: DateInterval) -> [CalendarOccurrence] {
        let key = "\(revision)|\(interval.start.timeIntervalSince1970)|\(interval.end.timeIntervalSince1970)"
        if let cached = occurrenceCache, cached.key == key { return cached.value }
        var result: [CalendarOccurrence] = []
        for source in sources where source.isVisible {
            guard let calendar = calendars[source.id] else { continue }
            result += EventExpander.occurrences(of: calendar.events, in: interval)
                .map { CalendarOccurrence(calendarID: source.id, occurrence: $0) }
        }
        result.sort { ($0.occurrence.start, $0.occurrence.isAllDay ? 0 : 1) < ($1.occurrence.start, $1.occurrence.isAllDay ? 0 : 1) }
        occurrenceCache = (key, result)
        return result
    }

    // MARK: Colors and categories

    /// An occurrence's color: its first category that has a color, else its calendar's.
    func color(for item: CalendarOccurrence) -> CalendarColor {
        for name in item.occurrence.categories {
            if let color = categoryColor(name) { return color }
        }
        return source(item.calendarID)?.color ?? .presets[0]
    }

    /// Case-insensitive, since different clients capitalize the same category differently.
    func categoryColor(_ name: String) -> CalendarColor? {
        categoryColors[name] ?? categoryColors.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    func setCategoryColor(_ color: CalendarColor?, for name: String) {
        for key in categoryColors.keys where key.caseInsensitiveCompare(name) == .orderedSame {
            categoryColors[key] = nil
        }
        categoryColors[name] = color
        do {
            try store.saveCategoryColors(categoryColors)
        } catch {
            logger.error("Couldn't save category colors: \(error.localizedDescription)")
        }
        revision += 1
    }

    /// Every category used by an event in any calendar, plus any that have a color, sorted.
    var knownCategories: [String] {
        if let cached = categoryCache, cached.revision == revision { return cached.names }
        var seen: [String: String] = [:]   // lowercased → first spelling seen
        for name in categoryColors.keys { seen[name.lowercased()] = name }
        for calendar in calendars.values {
            for event in calendar.events {
                for name in event.categories where seen[name.lowercased()] == nil {
                    seen[name.lowercased()] = name
                }
            }
        }
        let names = seen.values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        categoryCache = (revision, names)
        return names
    }

    func source(_ id: UUID) -> CalendarSource? {
        sources.first { $0.id == id }
    }

    // MARK: Persistence

    private func saveSources() {
        do {
            try store.saveSources(sources)
        } catch {
            logger.error("Couldn't save calendar list: \(error.localizedDescription)")
        }
    }

    private func saveAccounts() {
        do {
            try store.saveAccounts(accounts)
        } catch {
            logger.error("Couldn't save accounts: \(error.localizedDescription)")
        }
    }

    private func save(_ feed: CachedFeed, for id: UUID) {
        do {
            try store.saveFeed(feed, for: id)
        } catch {
            logger.error("Couldn't cache feed \(id): \(error.localizedDescription)")
        }
    }
}

extension CalendarSource {
    var accountID: UUID? {
        if case .caldav(let accountID, _) = kind { accountID } else { nil }
    }

    var calendarURL: URL? {
        if case .caldav(_, let url) = kind { url } else { nil }
    }
}
