import Foundation

/// A feed as last downloaded, kept so the app starts instantly and works offline.
public struct CachedFeed: Codable, Sendable {
    public var calendar: ICSCalendar
    public var validators: FeedValidators
    public var fetchedAt: Date

    public init(calendar: ICSCalendar, validators: FeedValidators, fetchedAt: Date) {
        self.calendar = calendar
        self.validators = validators
        self.fetchedAt = fetchedAt
    }
}

/// File storage for the calendar list and per-calendar caches:
///
///     <directory>/calendars.json
///     <directory>/Feeds/<calendar id>.json
public struct CalendarStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// `~/Library/Application Support/Clever Calendar` (inside the sandbox container).
    public static func applicationSupport() throws -> CalendarStore {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return CalendarStore(directory: base.appending(path: "Clever Calendar", directoryHint: .isDirectory))
    }

    private var sourcesURL: URL { directory.appending(path: "calendars.json") }
    private var accountsURL: URL { directory.appending(path: "accounts.json") }
    private var categoriesURL: URL { directory.appending(path: "categories.json") }

    private func calDAVURL(_ id: UUID) -> URL {
        directory.appending(path: "CalDAV", directoryHint: .isDirectory).appending(path: "\(id.uuidString).json")
    }

    private func feedURL(_ id: UUID) -> URL {
        directory.appending(path: "Feeds", directoryHint: .isDirectory).appending(path: "\(id.uuidString).json")
    }

    public func loadSources() throws -> [CalendarSource] {
        guard FileManager.default.fileExists(atPath: sourcesURL.path(percentEncoded: false)) else { return [] }
        return try JSONDecoder().decode([CalendarSource].self, from: Data(contentsOf: sourcesURL))
    }

    public func saveSources(_ sources: [CalendarSource]) throws {
        try write(JSONEncoder.pretty.encode(sources), to: sourcesURL)
    }

    public func loadAccounts() throws -> [CalDAVAccount] {
        guard FileManager.default.fileExists(atPath: accountsURL.path(percentEncoded: false)) else { return [] }
        return try JSONDecoder().decode([CalDAVAccount].self, from: Data(contentsOf: accountsURL))
    }

    public func saveAccounts(_ accounts: [CalDAVAccount]) throws {
        try write(JSONEncoder.pretty.encode(accounts), to: accountsURL)
    }

    /// Colors the user gave event categories, by category name.
    public func loadCategoryColors() throws -> [String: CalendarColor] {
        guard FileManager.default.fileExists(atPath: categoriesURL.path(percentEncoded: false)) else { return [:] }
        return try JSONDecoder().decode([String: CalendarColor].self, from: Data(contentsOf: categoriesURL))
    }

    public func saveCategoryColors(_ colors: [String: CalendarColor]) throws {
        try write(JSONEncoder.pretty.encode(colors), to: categoriesURL)
    }

    public func loadCalDAV(_ id: UUID) -> CalDAVCache? {
        guard let data = try? Data(contentsOf: calDAVURL(id)) else { return nil }
        return try? JSONDecoder().decode(CalDAVCache.self, from: data)
    }

    public func saveCalDAV(_ cache: CalDAVCache, for id: UUID) throws {
        try write(JSONEncoder().encode(cache), to: calDAVURL(id))
    }

    /// Nil when there is no cache yet or it can't be read (e.g. written by an older format).
    public func loadFeed(_ id: UUID) -> CachedFeed? {
        guard let data = try? Data(contentsOf: feedURL(id)) else { return nil }
        return try? JSONDecoder().decode(CachedFeed.self, from: data)
    }

    public func saveFeed(_ feed: CachedFeed, for id: UUID) throws {
        try write(JSONEncoder().encode(feed), to: feedURL(id))
    }

    public func deleteFeed(_ id: UUID) {
        try? FileManager.default.removeItem(at: feedURL(id))
        try? FileManager.default.removeItem(at: calDAVURL(id))
    }

    private func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

private extension JSONEncoder {
    static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}
