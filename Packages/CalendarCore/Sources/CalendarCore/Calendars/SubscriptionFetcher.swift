import CryptoKit
import Foundation

/// What lets us skip work on the next fetch: HTTP validators where the server offers them
/// (Google), and a content hash for servers that don't (Outlook sends neither).
public struct FeedValidators: Codable, Hashable, Sendable {
    public var etag: String?
    public var lastModified: String?
    public var contentHash: String?

    public init(etag: String? = nil, lastModified: String? = nil, contentHash: String? = nil) {
        self.etag = etag
        self.lastModified = lastModified
        self.contentHash = contentHash
    }
}

public enum FeedFetchResult: Sendable {
    /// The server answered 304, or the body is byte-identical to last time.
    case unchanged(FeedValidators)
    case updated(ICSCalendar, FeedValidators)
}

public enum FeedError: LocalizedError, Equatable {
    case invalidURL
    case httpStatus(Int)
    case notACalendar
    case network(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            "That doesn't look like a calendar address."
        case .httpStatus(let status) where status == 401 || status == 403 || status == 404:
            "The server didn't find a calendar at that address (HTTP \(status)). The link may have been reset."
        case .httpStatus(let status):
            "The server returned an error (HTTP \(status))."
        case .notACalendar:
            "The address returned something other than a calendar."
        case .network(let message):
            message
        }
    }
}

/// Downloads and parses `.ics` subscriptions.
public struct SubscriptionFetcher: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Accepts what people paste: trims whitespace, turns `webcal://` into `https://` and adds
    /// `https://` when the scheme is missing (Outlook's "copy link" sometimes omits it).
    public static func normalizedURL(_ text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return nil }
        if text.lowercased().hasPrefix("webcal://") {
            text = "https://" + text.dropFirst("webcal://".count)
        } else if !text.contains("://") {
            text = "https://" + text
        }
        guard let url = URL(string: text),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host(), host.contains(".")
        else { return nil }
        return url
    }

    @concurrent
    public func fetch(_ url: URL, previous: FeedValidators? = nil) async throws -> FeedFetchResult {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue("text/calendar, */*;q=0.5", forHTTPHeaderField: "Accept")
        if let etag = previous?.etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        if let lastModified = previous?.lastModified { request.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since") }

        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw FeedError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw FeedError.network("Unexpected response.") }

        if http.statusCode == 304, let previous {
            return .unchanged(previous)
        }
        guard (200..<300).contains(http.statusCode) else { throw FeedError.httpStatus(http.statusCode) }

        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let validators = FeedValidators(
            etag: http.value(forHTTPHeaderField: "ETag"),
            lastModified: http.value(forHTTPHeaderField: "Last-Modified"),
            contentHash: hash
        )
        if let previous, previous.contentHash == hash {
            return .unchanged(validators)
        }
        do {
            return .updated(try ICSParser.parse(data), validators)
        } catch {
            throw FeedError.notACalendar
        }
    }
}
