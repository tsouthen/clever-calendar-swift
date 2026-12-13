import Foundation

public enum CalDAVError: LocalizedError, Equatable {
    case invalidURL
    case unauthorized
    case httpStatus(Int)
    case noCalendarHome
    case invalidResponse(String)
    case network(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL: "That doesn't look like a server address."
        case .unauthorized: "The server rejected the user name or password."
        case .httpStatus(let status): "The server returned an error (HTTP \(status))."
        case .noCalendarHome: "No calendars were found for this account on the server."
        case .invalidResponse(let detail): "The server sent a response that couldn't be read. \(detail)"
        case .network(let message): message
        }
    }
}

/// A calendar collection found on the server.
public struct CalDAVCalendarInfo: Hashable, Sendable, Identifiable {
    public var url: URL
    public var name: String
    public var color: CalendarColor?
    public var order: Int?
    /// False for task lists (VTODO only).
    public var supportsEvents: Bool
    /// Kopano lists the scheduling inbox as an ordinary calendar; it holds invitations, not
    /// the user's events, so it's offered unchecked.
    public var isInbox: Bool

    public var id: URL { url }
}

public struct CalDAVDiscovery: Sendable {
    public var principalURL: URL
    public var homeURL: URL
    public var isKopano: Bool
    public var calendars: [CalDAVCalendarInfo]
}

/// Read-only CalDAV client written for Kopano's quirks, which are harmless elsewhere:
/// no reliance on the `DAV:` OPTIONS header, `supported-calendar-component-set`, time-range
/// filters (ignored by Kopano), `<C:expand>`, or sync-collection (HTTP 500 on Kopano).
/// ETags are treated as opaque strings (Kopano's aren't quoted).
public struct CalDAVClient: Sendable {
    public let serverURL: URL
    private let authorization: String
    private let session: URLSession

    public init(serverURL: URL, username: String, password: String, session: URLSession = .shared) {
        self.serverURL = serverURL
        self.authorization = "Basic " + Data("\(username):\(password)".utf8).base64EncodedString()
        self.session = session
    }

    /// Accepts `dav.example.com`, `https://dav.example.com/caldav/`, etc.
    public static func normalizedServerURL(_ text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return nil }
        if !text.contains("://") { text = "https://" + text }
        guard var components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = components.host, host.contains(".")
        else { return nil }
        if components.path.isEmpty { components.path = "/" }
        return components.url
    }

    // MARK: Requests

    struct Reply {
        var status: Int
        var data: Data
        var headers: [AnyHashable: Any]

        func header(_ name: String) -> String? {
            headers.first { ($0.key as? String)?.caseInsensitiveCompare(name) == .orderedSame }?.value as? String
        }
    }

    private func send(_ method: String, _ url: URL, depth: String?, body: String?) async throws -> Reply {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.httpMethod = method
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        if let depth { request.setValue(depth, forHTTPHeaderField: "Depth") }
        if let body {
            request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(body.utf8)
        }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw CalDAVError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw CalDAVError.network("Unexpected response.") }
        if http.statusCode == 401 || http.statusCode == 403 { throw CalDAVError.unauthorized }
        return Reply(status: http.statusCode, data: data, headers: http.allHeaderFields)
    }

    /// Sends a PROPFIND/REPORT and parses its 207 response.
    private func multistatus(_ method: String, _ url: URL, depth: String?, body: String) async throws -> (responses: [DAVResponse], reply: Reply) {
        let reply = try await send(method, url, depth: depth, body: body)
        guard reply.status == 207 else { throw CalDAVError.httpStatus(reply.status) }
        return (try MultistatusParser.parse(reply.data), reply)
    }

    private func resolve(_ href: String, against base: URL) -> URL? {
        URL(string: href, relativeTo: base)?.absoluteURL
    }

    // MARK: Discovery

    public func discover() async throws -> CalDAVDiscovery {
        let principalBody = """
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:"><d:prop><d:current-user-principal/><d:principal-URL/></d:prop></d:propfind>
        """
        // The address as given, then the well-known address (which redirects on most servers),
        // then Kopano's /caldav/ path, for people who enter just the host name.
        var candidates = [serverURL]
        if serverURL.path() == "/" || serverURL.path().isEmpty {
            for path in ["/.well-known/caldav", "/caldav/"] {
                if let url = URL(string: path, relativeTo: serverURL)?.absoluteURL { candidates.append(url) }
            }
        }
        var isKopano = false
        var found: (principal: String, base: URL)?
        var firstError: Error?
        for candidate in candidates {
            do {
                let (responses, reply) = try await multistatus("PROPFIND", candidate, depth: "0", body: principalBody)
                isKopano = isKopano || reply.header("Server")?.localizedCaseInsensitiveContains("kopano") == true
                let response = responses.first
                if let href = response?.property("current-user-principal", namespace: DAVNamespace.dav)?.hrefs.first
                    ?? response?.property("principal-URL", namespace: DAVNamespace.dav)?.hrefs.first {
                    found = (href, candidate)
                    break
                }
            } catch CalDAVError.unauthorized {
                throw CalDAVError.unauthorized
            } catch {
                firstError = firstError ?? error
            }
        }
        guard let found, let principalURL = resolve(found.principal, against: found.base) else {
            if let error = firstError as? CalDAVError, case .network = error { throw error }
            throw CalDAVError.noCalendarHome
        }

        let homeBody = """
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav"><d:prop><c:calendar-home-set/></d:prop></d:propfind>
        """
        let principal = try await multistatus("PROPFIND", principalURL, depth: "0", body: homeBody).responses
        let homeHref = principal.first?.property("calendar-home-set", namespace: DAVNamespace.caldav)?.hrefs.first
        let homeURL = homeHref.flatMap { resolve($0, against: principalURL) } ?? principalURL

        let calendars = try await listCalendars(in: homeURL)
        // Behind a proxy that rewrites the Server header, Kopano still gives itself away by
        // its folder hrefs.
        isKopano = isKopano || calendars.contains { $0.url.path().contains("/FLDPRFX_") }
        return CalDAVDiscovery(principalURL: principalURL, homeURL: homeURL, isKopano: isKopano, calendars: calendars)
    }

    public func listCalendars(in homeURL: URL) async throws -> [CalDAVCalendarInfo] {
        let body = """
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav" xmlns:ical="http://apple.com/ns/ical/">
        <d:prop><d:resourcetype/><d:displayname/><ical:calendar-color/><ical:calendar-order/><c:supported-calendar-component-set/></d:prop>
        </d:propfind>
        """
        let responses = try await multistatus("PROPFIND", homeURL, depth: "1", body: body).responses
        let calendars = responses.compactMap { response -> CalDAVCalendarInfo? in
            guard let types = response.property("resourcetype", namespace: DAVNamespace.dav)?.children,
                  types.contains("\(DAVNamespace.caldav)|calendar"),
                  let url = resolve(response.href, against: homeURL)
            else { return nil }
            let components = response.property("supported-calendar-component-set", namespace: DAVNamespace.caldav)?.children ?? []
            // Only trust the component set to rule out task lists; Kopano has been known to
            // omit VEVENT from it for real calendars.
            let tasksOnly = components.contains { $0.hasSuffix("comp=VTODO") } && !components.contains { $0.hasSuffix("comp=VEVENT") }
            let lastComponent = url.lastPathComponent
            return CalDAVCalendarInfo(
                url: url,
                name: response.property("displayname", namespace: DAVNamespace.dav)?.text.nonEmpty ?? lastComponent,
                color: response.property("calendar-color", namespace: DAVNamespace.appleICal).flatMap { CalendarColor(hex: $0.text) },
                order: response.property("calendar-order", namespace: DAVNamespace.appleICal).flatMap { Int($0.text) },
                supportsEvents: !tasksOnly,
                isInbox: types.contains("\(DAVNamespace.caldav)|schedule-inbox") || lastComponent.lowercased().hasSuffix("inbox")
            )
        }
        return calendars.sorted { ($0.order ?? Int.max, $0.name) < ($1.order ?? Int.max, $1.name) }
    }

    // MARK: Sync

    /// The collection's change tag, or nil if the server doesn't provide one.
    public func ctag(of calendarURL: URL) async throws -> String? {
        let body = """
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:" xmlns:cs="http://calendarserver.org/ns/"><d:prop><cs:getctag/></d:prop></d:propfind>
        """
        let responses = try await multistatus("PROPFIND", calendarURL, depth: "0", body: body).responses
        return responses.first?.property("getctag", namespace: DAVNamespace.calendarServer)?.text.nonEmpty
    }

    /// Every event resource in the collection with its ETag (href → etag). Uses a plain
    /// PROPFIND rather than a time-range calendar-query, which Kopano ignores anyway.
    public func eventETags(in calendarURL: URL) async throws -> [String: String] {
        let body = """
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:"><d:prop><d:getetag/><d:resourcetype/></d:prop></d:propfind>
        """
        let responses = try await multistatus("PROPFIND", calendarURL, depth: "1", body: body).responses
        let collectionPath = calendarURL.path(percentEncoded: true)
        var result: [String: String] = [:]
        for response in responses {
            let isCollection = response.property("resourcetype", namespace: DAVNamespace.dav)?.children
                .contains("\(DAVNamespace.dav)|collection") ?? false
            guard !isCollection, response.href != collectionPath,
                  let etag = response.property("getetag", namespace: DAVNamespace.dav)?.text.nonEmpty
            else { continue }
            result[response.href] = etag
        }
        return result
    }

    /// Fetches event data for `hrefs` with calendar-multiget, in batches.
    /// Returns href → (etag, iCalendar text). Hrefs the server no longer has are omitted.
    public func fetchEvents(_ hrefs: [String], in calendarURL: URL, batchSize: Int = 50) async throws -> [String: (etag: String?, data: String)] {
        var result: [String: (etag: String?, data: String)] = [:]
        for start in stride(from: 0, to: hrefs.count, by: batchSize) {
            let batch = hrefs[start..<min(start + batchSize, hrefs.count)]
            let hrefXML = batch.map { "<d:href>\(Self.escapeXML($0))</d:href>" }.joined()
            let body = """
            <?xml version="1.0" encoding="utf-8"?>
            <c:calendar-multiget xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">
            <d:prop><d:getetag/><c:calendar-data/></d:prop>\(hrefXML)</c:calendar-multiget>
            """
            let responses = try await multistatus("REPORT", calendarURL, depth: "1", body: body).responses
            for response in responses {
                guard let data = response.property("calendar-data", namespace: DAVNamespace.caldav)?.text, !data.isEmpty else { continue }
                result[response.href] = (response.property("getetag", namespace: DAVNamespace.dav)?.text.nonEmpty, data)
            }
        }
        return result
    }

    static func escapeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}

extension CalendarColor {
    /// Parses `#RRGGBB` or `#RRGGBBAA` (Apple's calendar-color); alpha is ignored.
    public init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6 || text.count == 8, let value = UInt32(text.prefix(6), radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
