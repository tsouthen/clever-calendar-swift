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
    case failed(String)
}

/// The user's calendars: their settings, cached feeds and sync status.
@Observable
final class CalendarLibrary {
    private(set) var sources: [CalendarSource] = []
    private(set) var syncStates: [UUID: SyncState] = [:]
    private(set) var lastSynced: [UUID: Date] = [:]
    /// Bumped whenever events or visibility change, so derived views can recompute.
    private(set) var revision = 0

    @ObservationIgnored private var calendars: [UUID: ICSCalendar] = [:]
    @ObservationIgnored private var validators: [UUID: FeedValidators] = [:]
    @ObservationIgnored private var occurrenceCache: (key: String, value: [CalendarOccurrence])?

    private let store: CalendarStore
    private let secrets: any SecretStore
    private let fetcher: SubscriptionFetcher
    private let logger = Logger(subsystem: "com.listotechnologies.clevercalendar", category: "library")

    init(store: CalendarStore, secrets: any SecretStore, fetcher: SubscriptionFetcher = SubscriptionFetcher()) {
        self.store = store
        self.secrets = secrets
        self.fetcher = fetcher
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
        } catch {
            logger.error("Couldn't read calendar list: \(error.localizedDescription)")
        }
        for source in sources {
            if let feed = store.loadFeed(source.id) {
                calendars[source.id] = feed.calendar
                validators[source.id] = feed.validators
                lastSynced[source.id] = feed.fetchedAt
            }
            syncStates[source.id] = .idle
        }
        revision += 1
    }

    func refreshAll() async {
        await withTaskGroup(of: Void.self) { group in
            for source in sources {
                group.addTask { await self.refresh(source.id) }
            }
        }
    }

    func refresh(_ id: UUID) async {
        guard syncStates[id] != .syncing, sources.contains(where: { $0.id == id }) else { return }
        syncStates[id] = .syncing
        do {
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
            lastSynced[id] = .now
            syncStates[id] = .idle
        } catch {
            guard sources.contains(where: { $0.id == id }) else { return }
            logger.error("Refresh failed for \(id): \(error.localizedDescription)")
            syncStates[id] = .failed(error.localizedDescription)
        }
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

    func remove(_ id: UUID) {
        sources.removeAll { $0.id == id }
        calendars[id] = nil
        validators[id] = nil
        syncStates[id] = nil
        lastSynced[id] = nil
        store.deleteFeed(id)
        try? secrets.deleteSecret(for: id.uuidString)
        saveSources()
        revision += 1
    }

    /// The subscription address, for showing in the info sheet.
    func address(of id: UUID) -> String? {
        try? secrets.secret(for: id.uuidString)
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

    private func save(_ feed: CachedFeed, for id: UUID) {
        do {
            try store.saveFeed(feed, for: id)
        } catch {
            logger.error("Couldn't cache feed \(id): \(error.localizedDescription)")
        }
    }
}
