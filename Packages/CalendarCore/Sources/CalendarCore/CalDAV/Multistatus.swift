import Foundation

/// One property from a WebDAV `<prop>` element.
struct DAVProperty: Sendable {
    var namespace: String
    var name: String
    /// Trimmed text content of the element itself (e.g. a displayname, an etag, calendar-data).
    var text: String
    /// Hrefs nested anywhere inside (current-user-principal, calendar-home-set, …).
    var hrefs: [String]
    /// Direct children as `namespace|name`, with a `name` attribute appended when present,
    /// e.g. `DAV:|collection`, `urn:ietf:params:xml:ns:caldav|comp=VEVENT`.
    var children: [String]
}

/// One `<response>` of a 207 Multi-Status body.
struct DAVResponse: Sendable {
    var href: String
    /// Properties from propstats with a 2xx status only (404 propstats list what's missing).
    var properties: [DAVProperty]
    /// Status of the response itself when given (e.g. 404 for a vanished href in a multiget).
    var status: Int?

    func property(_ name: String, namespace: String) -> DAVProperty? {
        properties.first { $0.name == name && $0.namespace == namespace }
    }
}

enum DAVNamespace {
    static let dav = "DAV:"
    static let caldav = "urn:ietf:params:xml:ns:caldav"
    static let calendarServer = "http://calendarserver.org/ns/"
    static let appleICal = "http://apple.com/ns/ical/"
}

/// Parses a 207 Multi-Status body. Namespace-aware, so any prefix the server picks works
/// (Kopano uses `C:` for DAV: and swaps prefixes between responses).
final class MultistatusParser: NSObject, XMLParserDelegate {
    private var responses: [DAVResponse] = []

    // Parsing state.
    private var path: [(namespace: String, name: String)] = []
    private var text = ""
    private var href: String?
    private var responseStatus: Int?
    private var propstatProperties: [DAVProperty] = []
    private var propstatStatus: Int?
    private var responseProperties: [DAVProperty] = []
    private var currentProperty: DAVProperty?
    private var propertyDepth = 0

    static func parse(_ data: Data) throws -> [DAVResponse] {
        let delegate = MultistatusParser()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = delegate
        guard parser.parse() else {
            throw CalDAVError.invalidResponse(parser.parserError?.localizedDescription ?? "Unreadable XML.")
        }
        return delegate.responses
    }

    private static func statusCode(_ line: String) -> Int? {
        // "HTTP/1.1 200 OK"
        line.split(separator: " ").dropFirst().first.flatMap { Int($0) }
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        let namespace = namespaceURI ?? ""
        let parent = path.last
        path.append((namespace, elementName))
        text = ""

        if namespace == DAVNamespace.dav {
            switch elementName {
            case "response":
                href = nil
                responseStatus = nil
                responseProperties = []
            case "propstat":
                propstatProperties = []
                propstatStatus = nil
            default:
                break
            }
        }

        if currentProperty != nil {
            propertyDepth += 1
            if propertyDepth == 1 {
                let suffix = attributes["name"].map { "=\($0)" } ?? ""
                currentProperty?.children.append("\(namespace)|\(elementName)\(suffix)")
            }
        } else if let parent, parent.namespace == DAVNamespace.dav, parent.name == "prop" {
            currentProperty = DAVProperty(namespace: namespace, name: elementName, text: "", hrefs: [], children: [])
            propertyDepth = 0
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        let namespace = namespaceURI ?? ""
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        path.removeLast()

        if currentProperty != nil {
            if propertyDepth == 0 {
                currentProperty?.text = trimmed
                propstatProperties.append(currentProperty!)
                currentProperty = nil
            } else {
                if namespace == DAVNamespace.dav, elementName == "href", !trimmed.isEmpty {
                    currentProperty?.hrefs.append(trimmed)
                }
                propertyDepth -= 1
            }
            text = ""
            return
        }

        guard namespace == DAVNamespace.dav else { return }
        switch elementName {
        case "href" where path.last?.name == "response":
            href = trimmed
        case "status" where path.last?.name == "propstat":
            propstatStatus = Self.statusCode(trimmed)
        case "status" where path.last?.name == "response":
            responseStatus = Self.statusCode(trimmed)
        case "propstat":
            if let status = propstatStatus, (200..<300).contains(status) {
                responseProperties += propstatProperties
            }
        case "response":
            if let href {
                responses.append(DAVResponse(href: href, properties: responseProperties, status: responseStatus))
            }
        default:
            break
        }
        text = ""
    }
}
