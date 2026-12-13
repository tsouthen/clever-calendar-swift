import Foundation
import Synchronization
import Testing
@testable import CalendarCore

/// Serves canned responses to URLSession, keyed by URL so tests can run in parallel.
final class StubURLProtocol: URLProtocol {
    struct Response: Sendable {
        var status: Int
        var headers: [String: String] = [:]
        var body: Data = Data()
    }

    private static let routes = Mutex<[String: @Sendable (URLRequest) -> Response]>([:])

    static func route(_ url: URL, _ handler: @escaping @Sendable (URLRequest) -> Response) {
        routes.withLock { $0[url.absoluteString] = handler }
    }

    static var session: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        guard let handler = Self.routes.withLock({ $0[url.absoluteString] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        let response = handler(request)
        let http = HTTPURLResponse(url: url, statusCode: response.status, httpVersion: "HTTP/1.1", headerFields: response.headers)!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: response.body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

struct SubscriptionTests {
    private let feed = Data(calendar("UID:1\r\nSUMMARY:Hello\r\nDTSTART:20261214T170000Z").utf8)
    private let fetcher = SubscriptionFetcher(session: StubURLProtocol.session)

    private func uniqueURL() -> URL {
        URL(string: "https://stub.example.com/\(UUID().uuidString).ics")!
    }

    @Test(arguments: [
        ("webcal://p01-calendars.icloud.com/published/2/abc", "https://p01-calendars.icloud.com/published/2/abc"),
        ("  outlook.office365.com/owa/calendar/x/reachcalendar.ics\n", "https://outlook.office365.com/owa/calendar/x/reachcalendar.ics"),
        ("https://calendar.google.com/calendar/ical/a%40b.com/private-123/basic.ics", "https://calendar.google.com/calendar/ical/a%40b.com/private-123/basic.ics"),
    ])
    func normalizesPastedURLs(input: String, expected: String) {
        #expect(SubscriptionFetcher.normalizedURL(input)?.absoluteString == expected)
    }

    @Test(arguments: ["", "not a url", "ftp://example.com/a.ics", "https://localhost"])
    func rejectsInvalidURLs(input: String) {
        #expect(SubscriptionFetcher.normalizedURL(input) == nil)
    }

    @Test func detectsProviders() {
        #expect(SubscriptionProvider.detect(url: URL(string: "https://calendar.google.com/x.ics")!, productID: nil) == .google)
        #expect(SubscriptionProvider.detect(url: URL(string: "https://outlook.office365.com/x.ics")!, productID: nil) == .outlook)
        #expect(SubscriptionProvider.detect(url: URL(string: "https://example.com/x.ics")!, productID: "Microsoft Exchange Server 2010") == .outlook)
        #expect(SubscriptionProvider.detect(url: URL(string: "https://p01-calendars.icloud.com/x")!, productID: nil) == .icloud)
        #expect(SubscriptionProvider.detect(url: URL(string: "https://example.com/x.ics")!, productID: "-//Test//EN") == .other)
    }

    @Test func fetchesAndParsesWithValidators() async throws {
        let url = uniqueURL()
        let body = feed
        StubURLProtocol.route(url) { _ in .init(status: 200, headers: ["ETag": "\"v1\""], body: body) }
        guard case .updated(let calendar, let validators) = try await fetcher.fetch(url) else {
            Issue.record("expected an update")
            return
        }
        #expect(calendar.events.map(\.summary) == ["Hello"])
        #expect(validators.etag == "\"v1\"")
        #expect(validators.contentHash?.count == 64)
    }

    @Test func sendsValidatorsAndHandlesNotModified() async throws {
        let url = uniqueURL()
        StubURLProtocol.route(url) { request in
            #expect(request.value(forHTTPHeaderField: "If-None-Match") == "\"v1\"")
            return .init(status: 304)
        }
        let previous = FeedValidators(etag: "\"v1\"", contentHash: "abc")
        guard case .unchanged(let validators) = try await fetcher.fetch(url, previous: previous) else {
            Issue.record("expected unchanged")
            return
        }
        #expect(validators == previous)
    }

    @Test func identicalBodyWithoutETagIsUnchanged() async throws {
        let url = uniqueURL()
        let body = feed
        StubURLProtocol.route(url) { _ in .init(status: 200, body: body) }
        guard case .updated(_, let first) = try await fetcher.fetch(url) else {
            Issue.record("expected an update")
            return
        }
        guard case .unchanged = try await fetcher.fetch(url, previous: first) else {
            Issue.record("expected unchanged on identical content")
            return
        }
    }

    @Test func reportsHTTPErrorsAndNonCalendars() async {
        let missing = uniqueURL()
        StubURLProtocol.route(missing) { _ in .init(status: 404) }
        await #expect(throws: FeedError.httpStatus(404)) { try await fetcher.fetch(missing) }

        let html = uniqueURL()
        StubURLProtocol.route(html) { _ in .init(status: 200, body: Data("<html>Sign in</html>".utf8)) }
        await #expect(throws: FeedError.notACalendar) { try await fetcher.fetch(html) }
    }

    @Test func storeRoundTripsSourcesAndFeeds() throws {
        // A space in the name, like the real "Clever Calendar" folder.
        let directory = FileManager.default.temporaryDirectory.appending(path: "Clever Calendar \(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CalendarStore(directory: directory)
        #expect(try store.loadSources().isEmpty)

        let source = CalendarSource(name: "Work", color: CalendarColor.presets[2], kind: .subscription(provider: .outlook))
        try store.saveSources([source])
        #expect(try store.loadSources() == [source])

        let cached = CachedFeed(calendar: try ICSParser.parse(feed), validators: FeedValidators(etag: "x"), fetchedAt: Date(timeIntervalSince1970: 0))
        try store.saveFeed(cached, for: source.id)
        #expect(store.loadFeed(source.id)?.calendar == cached.calendar)
        store.deleteFeed(source.id)
        #expect(store.loadFeed(source.id) == nil)
    }

    @Test func assignsUnusedPresetColors() {
        let presets = CalendarColor.presets
        #expect(CalendarColor.nextPreset(excluding: []) == presets[0])
        #expect(CalendarColor.nextPreset(excluding: [presets[0], presets[2]]) == presets[1])
        #expect(CalendarColor.nextPreset(excluding: presets) == presets[presets.count % presets.count])
    }

    @Test func inMemorySecretStore() throws {
        let store = InMemorySecretStore()
        try store.setSecret("https://x", for: "a")
        #expect(try store.secret(for: "a") == "https://x")
        try store.deleteSecret(for: "a")
        #expect(try store.secret(for: "a") == nil)
    }
}
