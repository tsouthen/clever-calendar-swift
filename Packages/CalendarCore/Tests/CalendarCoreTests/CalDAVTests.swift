import Foundation
import Synchronization
import Testing
@testable import CalendarCore

/// Responses shaped like a real Kopano 8.7 server's (prefixes, 404 propstats, unquoted ETags,
/// `&#13;` line endings in calendar-data, FLDPRFX_ folder names), with made-up content.
enum KopanoFixture {
    static let principal = """
    <?xml version="1.0" encoding="UTF-8"?>
    <C:multistatus xmlns:C="DAV:">
     <C:response>
      <C:href>/</C:href>
      <C:propstat>
       <C:prop>
        <C:current-user-principal><C:href>/caldav/testuser/</C:href></C:current-user-principal>
        <C:principal-URL><C:href>/caldav/testuser/</C:href></C:principal-URL>
       </C:prop>
       <C:status>HTTP/1.1 200 OK</C:status>
      </C:propstat>
     </C:response>
    </C:multistatus>
    """

    static let home = """
    <?xml version="1.0" encoding="UTF-8"?>
    <C:multistatus xmlns:D="urn:ietf:params:xml:ns:caldav" xmlns:C="DAV:">
     <C:response>
      <C:href>/caldav/testuser/</C:href>
      <C:propstat>
       <C:prop><D:calendar-home-set><C:href>/caldav/testuser/</C:href></D:calendar-home-set></C:prop>
       <C:status>HTTP/1.1 200 OK</C:status>
      </C:propstat>
     </C:response>
    </C:multistatus>
    """

    static func collection(_ href: String, name: String, color: String?, order: Int, components: [String], extra: String = "") -> String {
        let colorXML = color.map { "<D:calendar-color>\($0)</D:calendar-color>" } ?? ""
        return """
         <C:response>
          <C:href>\(href)</C:href>
          <C:propstat>
           <C:prop>
            <C:resourcetype><C:collection/><F:calendar/></C:resourcetype>
            <C:displayname>\(name)</C:displayname>
            \(colorXML)
            <D:calendar-order>\(order)</D:calendar-order>
            <F:supported-calendar-component-set>\(components.map { "<F:comp name=\"\($0)\"/>" }.joined())</F:supported-calendar-component-set>
            \(extra)
           </C:prop>
           <C:status>HTTP/1.1 200 OK</C:status>
          </C:propstat>
          <C:propstat>
           <C:prop><C:sync-token/><F:calendar-timezone/></C:prop>
           <C:status>HTTP/1.1 404 Not Found</C:status>
          </C:propstat>
         </C:response>
        """
    }

    static let calendars = """
    <?xml version="1.0" encoding="UTF-8"?>
    <C:multistatus xmlns:D="http://apple.com/ns/ical/" xmlns:E="http://calendarserver.org/ns/" xmlns:F="urn:ietf:params:xml:ns:caldav" xmlns:C="DAV:">
     <C:response>
      <C:href>/caldav/testuser/</C:href>
      <C:propstat>
       <C:prop><C:resourcetype><C:collection/></C:resourcetype><C:displayname>Test User</C:displayname></C:prop>
       <C:status>HTTP/1.1 200 OK</C:status>
      </C:propstat>
     </C:response>
    \(collection("/caldav/testuser/FLDPRFX_APPT/", name: "Appt", color: "#FFCC00", order: 2, components: ["VEVENT", "VFREEBUSY", "VTIMEZONE"]))
    \(collection("/caldav/testuser/FLDPRFX_Inbox/", name: "testuser", color: nil, order: 2, components: ["VEVENT", "VFREEBUSY", "VTIMEZONE"],
                 extra: "<F:calendar-description>Created by CalDAV Gateway</F:calendar-description>"))
    \(collection("/caldav/testuser/FLDPRFX_TASKS/", name: "Tasks", color: "#007AFF", order: 2, components: ["VTODO", "VTIMEZONE"]))
    \(collection("/caldav/testuser/FLDPRFX_CAL/", name: "Calendar", color: "#83D754", order: 1, components: ["VTIMEZONE"]))
    </C:multistatus>
    """

    static func ctag(_ href: String, _ value: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <C:multistatus xmlns:D="http://calendarserver.org/ns/" xmlns:C="DAV:">
         <C:response>
          <C:href>\(href)</C:href>
          <C:propstat><C:prop><D:getctag>\(value)</D:getctag></C:prop><C:status>HTTP/1.1 200 OK</C:status></C:propstat>
          <C:propstat><C:prop><C:sync-token/></C:prop><C:status>HTTP/1.1 404 Not Found</C:status></C:propstat>
         </C:response>
        </C:multistatus>
        """
    }

    /// Depth 1 listing: the collection itself plus one response per resource.
    static func etags(_ collection: String, _ resources: [(href: String, etag: String)]) -> String {
        let items = ([(collection, "1760552782")] + resources).map { href, etag in
            """
             <C:response>
              <C:href>\(href)</C:href>
              <C:propstat><C:prop><C:getetag>\(etag)</C:getetag><C:getcontenttype>text/calendar</C:getcontenttype></C:prop>
              <C:status>HTTP/1.1 200 OK</C:status></C:propstat>
             </C:response>
            """
        }
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<C:multistatus xmlns:C=\"DAV:\">\n\(items.joined(separator: "\n"))\n</C:multistatus>"
    }

    static func multiget(_ resources: [(href: String, etag: String, ics: String)]) -> String {
        let items = resources.map { href, etag, ics in
            let escaped = ics.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: "\r", with: "&#13;")
            return """
             <C:response>
              <C:href>\(href)</C:href>
              <C:propstat>
               <C:prop><C:getetag>\(etag)</C:getetag><D:calendar-data>\(escaped)</D:calendar-data></C:prop>
               <C:status>HTTP/1.1 200 OK</C:status>
              </C:propstat>
             </C:response>
            """
        }
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <C:multistatus xmlns:D="urn:ietf:params:xml:ns:caldav" xmlns:C="DAV:">
        \(items.joined(separator: "\n"))
        </C:multistatus>
        """
    }

    /// A VCALENDAR the way Kopano writes one.
    static func event(uid: String, summary: String, start: String, end: String, extra: String = "") -> String {
        """
        BEGIN:VCALENDAR
        VERSION:2.0
        PRODID:-//Kopano//8.7.25//EN
        CALSCALE:GREGORIAN
        METHOD:PUBLISH
        BEGIN:VTIMEZONE
        TZID:America/Los_Angeles
        BEGIN:STANDARD
        DTSTART:16010101T020000
        TZOFFSETFROM:-0700
        TZOFFSETTO:-0800
        RRULE:FREQ=YEARLY;BYDAY=1SU;BYMONTH=11;WKST=SU
        END:STANDARD
        BEGIN:DAYLIGHT
        DTSTART:16010101T020000
        TZOFFSETFROM:-0800
        TZOFFSETTO:-0700
        RRULE:FREQ=YEARLY;BYDAY=2SU;BYMONTH=3;WKST=SU
        END:DAYLIGHT
        END:VTIMEZONE
        BEGIN:VEVENT
        UID:\(uid)
        DTSTAMP:20261201T120000Z
        SUMMARY:\(summary)
        DTSTART;TZID=America/Los_Angeles:\(start)
        DTEND;TZID=America/Los_Angeles:\(end)
        CLASS:PUBLIC
        TRANSP:OPAQUE
        X-MICROSOFT-CDO-ALLDAYEVENT:FALSE
        X-MICROSOFT-CDO-INTENDEDSTATUS:BUSY
        \(extra)END:VEVENT
        END:VCALENDAR
        """
        .replacingOccurrences(of: "\n", with: "\r\n")
    }
}

/// A fake Kopano server for one test: unique host, request log, mutable calendar contents.
final class FakeKopano: Sendable {
    struct Resource: Sendable { var etag: String; var ics: String }
    struct State: Sendable {
        var ctag = "100"
        var resources: [String: Resource] = [:]
        var requests: [String] = []
        var rootStatus = 207
        var password = "secret"
    }

    let base: URL
    let state = Mutex(State())
    let calendarPath = "/caldav/testuser/FLDPRFX_APPT/"

    var calendarURL: URL { URL(string: calendarPath, relativeTo: base)!.absoluteURL }

    init() {
        base = URL(string: "https://\(UUID().uuidString.lowercased()).kopano.test/")!
        let paths = ["/", "/.well-known/caldav", "/caldav/", "/caldav/testuser/", calendarPath]
        for path in paths {
            let url = URL(string: path, relativeTo: base)!.absoluteURL
            StubURLProtocol.route(url) { [self] request in handle(request, path: path) }
        }
    }

    func setResource(_ name: String, etag: String, ics: String) {
        state.withLock { $0.resources[calendarPath + name] = Resource(etag: etag, ics: ics) }
    }

    var requests: [String] { state.withLock { $0.requests } }

    private func handle(_ request: URLRequest, path: String) -> StubURLProtocol.Response {
        let body = Self.body(of: request)
        let depth = request.value(forHTTPHeaderField: "Depth") ?? "-"
        let method = request.httpMethod ?? "GET"
        let headers = ["Server": "Kopano", "Content-Type": "application/xml; charset=\"utf-8\""]
        return state.withLock { state -> StubURLProtocol.Response in
            func reply(_ xml: String) -> StubURLProtocol.Response { .init(status: 207, headers: headers, body: Data(xml.utf8)) }
            let expected = "Basic " + Data("testuser:\(state.password)".utf8).base64EncodedString()
            guard request.value(forHTTPHeaderField: "Authorization") == expected else {
                return .init(status: 401, headers: headers)
            }
            let kind = body.contains("calendar-multiget") ? "multiget"
                : body.contains("getctag") ? "ctag"
                : body.contains("getetag") ? "etags"
                : body.contains("calendar-home-set") ? "home"
                : body.contains("current-user-principal") ? "principal"
                : "propfind"
            state.requests.append("\(method) \(path) \(depth) \(kind)")

            switch (path, kind) {
            case ("/", "principal"):
                return state.rootStatus == 207 ? reply(KopanoFixture.principal) : .init(status: state.rootStatus, headers: headers)
            case ("/caldav/", "principal"):
                return reply(KopanoFixture.principal.replacingOccurrences(of: "<C:href>/</C:href>", with: "<C:href>/caldav/</C:href>"))
            case ("/.well-known/caldav", _):
                return .init(status: 404, headers: headers)
            case ("/caldav/testuser/", "home"):
                return reply(KopanoFixture.home)
            case ("/caldav/testuser/", _):
                return reply(KopanoFixture.calendars)
            case (calendarPath, "ctag"):
                return reply(KopanoFixture.ctag(calendarPath, state.ctag))
            case (calendarPath, "etags"):
                let items = state.resources.sorted { $0.key < $1.key }.map { (href: $0.key, etag: $0.value.etag) }
                return reply(KopanoFixture.etags(calendarPath, items))
            case (calendarPath, "multiget"):
                let wanted = Self.hrefs(in: body)
                let items = wanted.compactMap { href in state.resources[href].map { (href: href, etag: $0.etag, ics: $0.ics) } }
                state.requests[state.requests.count - 1] += " " + wanted.map { ($0 as NSString).lastPathComponent }.joined(separator: ",")
                return reply(KopanoFixture.multiget(items))
            default:
                return .init(status: 404, headers: headers)
            }
        }
    }

    private static func body(of request: URLRequest) -> String {
        if let data = request.httpBody { return String(decoding: data, as: UTF8.self) }
        guard let stream = request.httpBodyStream else { return "" }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return String(decoding: data, as: UTF8.self)
    }

    private static func hrefs(in body: String) -> [String] {
        body.components(separatedBy: "<d:href>").dropFirst().compactMap { $0.components(separatedBy: "</d:href>").first }
    }
}

struct CalDAVTests {
    private func client(_ server: FakeKopano, url: URL? = nil, password: String = "secret") -> CalDAVClient {
        CalDAVClient(serverURL: url ?? server.base, username: "testuser", password: password, session: StubURLProtocol.session)
    }

    // MARK: Multistatus

    @Test func parsesMultistatusWithAnyPrefixAndSkips404Propstats() throws {
        let responses = try MultistatusParser.parse(Data(KopanoFixture.calendars.utf8))
        #expect(responses.count == 5)
        let appt = try #require(responses.first { $0.href.hasSuffix("FLDPRFX_APPT/") })
        #expect(appt.property("displayname", namespace: DAVNamespace.dav)?.text == "Appt")
        #expect(appt.property("calendar-color", namespace: DAVNamespace.appleICal)?.text == "#FFCC00")
        #expect(appt.property("resourcetype", namespace: DAVNamespace.dav)?.children == ["DAV:|collection", "urn:ietf:params:xml:ns:caldav|calendar"])
        // Listed only in the 404 propstat.
        #expect(appt.property("sync-token", namespace: DAVNamespace.dav) == nil)
    }

    @Test func keepsCarriageReturnsInCalendarData() throws {
        let ics = KopanoFixture.event(uid: "A", summary: "Standup", start: "20261214T090000", end: "20261214T093000")
        let xml = KopanoFixture.multiget([("/caldav/testuser/FLDPRFX_APPT/A.ics", "1", ics)])
        let response = try #require(try MultistatusParser.parse(Data(xml.utf8)).first)
        #expect(response.property("calendar-data", namespace: DAVNamespace.caldav)?.text == ics.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: Discovery

    @Test func discoversKopanoCalendars() async throws {
        let server = FakeKopano()
        let discovery = try await client(server).discover()
        #expect(discovery.isKopano)
        #expect(discovery.principalURL == URL(string: "/caldav/testuser/", relativeTo: server.base)!.absoluteURL)
        #expect(discovery.homeURL == discovery.principalURL)
        // calendar-order first, then name; the home collection itself isn't a calendar.
        #expect(discovery.calendars.map(\.name) == ["Calendar", "Appt", "Tasks", "testuser"])
        let byName = Dictionary(uniqueKeysWithValues: discovery.calendars.map { ($0.name, $0) })
        // Kopano's main calendar lists no VEVENT in its component set; it must still count.
        #expect(byName["Calendar"]?.supportsEvents == true)
        #expect(byName["Tasks"]?.supportsEvents == false)
        #expect(byName["testuser"]?.isInbox == true)
        #expect(byName["Appt"]?.isInbox == false)
        #expect(byName["Appt"]?.color == CalendarColor(hex: "#FFCC00"))
        #expect(byName["testuser"]?.color == nil)
    }

    @Test func findsKopanoPathWhenRootDoesNotAnswer() async throws {
        let server = FakeKopano()
        server.state.withLock { $0.rootStatus = 405 }
        let discovery = try await client(server).discover()
        #expect(discovery.calendars.count == 4)
        #expect(server.requests.contains("PROPFIND /caldav/ 0 principal"))
    }

    @Test func reportsWrongPassword() async {
        let server = FakeKopano()
        await #expect(throws: CalDAVError.unauthorized) {
            try await client(server, password: "wrong").discover()
        }
    }

    @Test(arguments: [
        ("dav.example.com", "https://dav.example.com/"),
        ("https://dav.example.com/caldav/", "https://dav.example.com/caldav/"),
        (" http://mail.example.org:8080/caldav ", "http://mail.example.org:8080/caldav"),
    ])
    func normalizesServerAddresses(input: String, expected: String) {
        #expect(CalDAVClient.normalizedServerURL(input)?.absoluteString == expected)
    }

    @Test(arguments: ["", "localhost", "ftp://dav.example.com", "dav example.com"])
    func rejectsBadServerAddresses(input: String) {
        #expect(CalDAVClient.normalizedServerURL(input) == nil)
    }

    // MARK: Sync

    @Test func syncsOnlyWhatChanged() async throws {
        let server = FakeKopano()
        let client = client(server)
        server.setResource("A.ics", etag: "1", ics: KopanoFixture.event(uid: "A", summary: "Standup", start: "20261214T090000", end: "20261214T093000"))
        server.setResource("B.ics", etag: "1", ics: KopanoFixture.event(uid: "B", summary: "Review", start: "20261215T130000", end: "20261215T140000"))
        server.setResource("C.ics", etag: "1", ics: KopanoFixture.event(uid: "C", summary: "Lunch", start: "20261216T120000", end: "20261216T130000"))

        // First sync fetches everything.
        guard case .updated(let first) = try await client.sync(server.calendarURL, previous: nil) else {
            Issue.record("expected an update"); return
        }
        #expect(first.ctag == "100")
        #expect(first.calendar.events.compactMap(\.summary).sorted() == ["Lunch", "Review", "Standup"])
        #expect(first.productID == "-//Kopano//8.7.25//EN")
        #expect(server.requests.last == "REPORT /caldav/testuser/FLDPRFX_APPT/ 1 multiget A.ics,B.ics,C.ics")

        // Same ctag: one small request, nothing else.
        let before = server.requests.count
        guard case .unchanged = try await client.sync(server.calendarURL, previous: first) else {
            Issue.record("expected no change"); return
        }
        #expect(server.requests.count == before + 1)

        // B edited, C deleted, D added: only B and D are downloaded.
        server.state.withLock { state in
            state.ctag = "101"
            state.resources[server.calendarPath + "C.ics"] = nil
        }
        server.setResource("B.ics", etag: "2", ics: KopanoFixture.event(uid: "B", summary: "Review (moved)", start: "20261215T150000", end: "20261215T160000"))
        server.setResource("D.ics", etag: "1", ics: KopanoFixture.event(uid: "D", summary: "Retro", start: "20261217T100000", end: "20261217T110000"))
        guard case .updated(let second) = try await client.sync(server.calendarURL, previous: first) else {
            Issue.record("expected an update"); return
        }
        #expect(server.requests.last == "REPORT /caldav/testuser/FLDPRFX_APPT/ 1 multiget B.ics,D.ics")
        #expect(second.ctag == "101")
        #expect(second.calendar.events.compactMap(\.summary).sorted() == ["Retro", "Review (moved)", "Standup"])
        #expect(second.resources[server.calendarPath + "A.ics"] == first.resources[server.calendarPath + "A.ics"])
    }

    @Test func expandsKopanoRecurringEventsLocally() async throws {
        let server = FakeKopano()
        // Weekly on Mon/Wed/Fri until Dec 18, with Wed Dec 16 deleted.
        server.setResource("R.ics", etag: "1", ics: KopanoFixture.event(
            uid: "R", summary: "Check-in", start: "20261207T090000", end: "20261207T091500",
            extra: "RRULE:FREQ=WEEKLY;UNTIL=20261218T170000Z;BYDAY=MO,WE,FR\nEXDATE;TZID=America/Los_Angeles:20261216T090000\nX-KOPANO-REC-PATTERN:Every Monday\\, Wednesday and Friday\n"))
        guard case .updated(let cache) = try await client(server).sync(server.calendarURL, previous: nil) else {
            Issue.record("expected an update"); return
        }
        let zone = TestZones.losAngeles
        let interval = DateInterval(start: instant("20261207T0000", zone), end: instant("20261221T0000", zone))
        let starts = EventExpander.occurrences(of: cache.calendar.events, in: interval, localTimeZone: zone).map(\.start)
        #expect(starts == [
            instant("20261207T0900", zone), instant("20261209T0900", zone), instant("20261211T0900", zone),
            instant("20261214T0900", zone), instant("20261218T0900", zone),
        ])
    }

    // MARK: Storage

    @Test func storesAccountsAndCalDAVCaches() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "Clever Calendar \(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CalendarStore(directory: directory)
        let account = CalDAVAccount(serverURL: URL(string: "https://dav.example.com/")!, username: "me", isKopano: true)
        try store.saveAccounts([account])
        #expect(try store.loadAccounts() == [account])

        let id = UUID()
        let source = CalendarSource(id: id, name: "Work", color: .presets[0],
                                    kind: .caldav(accountID: account.id, calendarURL: URL(string: "https://dav.example.com/caldav/me/FLDPRFX_X/")!))
        try store.saveSources([source])
        #expect(try store.loadSources() == [source])

        let cache = CalDAVCache(ctag: "5", resources: ["/x.ics": CalDAVResource(etag: "1", events: [])], productID: nil, fetchedAt: Date(timeIntervalSince1970: 0))
        try store.saveCalDAV(cache, for: id)
        #expect(store.loadCalDAV(id) == cache)
        store.deleteFeed(id)
        #expect(store.loadCalDAV(id) == nil)
    }

    @Test func parsesCalendarColors() {
        #expect(CalendarColor(hex: "#83D754") == CalendarColor(red: 0x83 / 255.0, green: 0xD7 / 255.0, blue: 0x54 / 255.0))
        #expect(CalendarColor(hex: "#FF2968FF") == CalendarColor(red: 1, green: 0x29 / 255.0, blue: 0x68 / 255.0))
        #expect(CalendarColor(hex: "blue") == nil)
    }
}

struct MicrosoftAllDayTests {
    @Test func midnightToMidnightWithAllDayFlagIsAllDay() throws {
        let ics = calendar("""
        UID:1
        SUMMARY:Holiday
        DTSTART;TZID=America/Los_Angeles:20261225T000000
        DTEND;TZID=America/Los_Angeles:20261226T000000
        X-MICROSOFT-CDO-ALLDAYEVENT:TRUE
        """)
        let event = try #require(try ICSParser.parse(ics).events.first)
        #expect(event.start == .date(CivilDate(year: 2026, month: 12, day: 25)))
        #expect(event.end == .date(CivilDate(year: 2026, month: 12, day: 26)))
    }

    @Test func flagIsIgnoredForTimedEvents() throws {
        let ics = calendar("""
        UID:1
        SUMMARY:Odd
        DTSTART;TZID=America/Los_Angeles:20261225T090000
        DTEND;TZID=America/Los_Angeles:20261225T100000
        X-MICROSOFT-CDO-ALLDAYEVENT:TRUE
        """)
        let event = try #require(try ICSParser.parse(ics).events.first)
        #expect(!event.start.isDateOnly)
    }
}
