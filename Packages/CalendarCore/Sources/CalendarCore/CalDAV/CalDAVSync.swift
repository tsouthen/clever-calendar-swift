import Foundation

/// One event resource (`.ics` file) in a CalDAV collection, as last fetched.
public struct CalDAVResource: Codable, Hashable, Sendable {
    public var etag: String
    /// The resource's VEVENTs: the series plus any overridden instances.
    public var events: [ICSEvent]
}

/// Local copy of a CalDAV calendar, keyed by resource href.
public struct CalDAVCache: Codable, Hashable, Sendable {
    /// The collection's ctag when this was synced; nil if the server has none.
    public var ctag: String?
    public var resources: [String: CalDAVResource]
    public var productID: String?
    public var fetchedAt: Date

    public init(ctag: String?, resources: [String: CalDAVResource], productID: String?, fetchedAt: Date) {
        self.ctag = ctag
        self.resources = resources
        self.productID = productID
        self.fetchedAt = fetchedAt
    }

    /// All events as one calendar, for expansion.
    public var calendar: ICSCalendar {
        ICSCalendar(productID: productID, events: resources.keys.sorted().flatMap { resources[$0]!.events })
    }
}

public enum CalDAVSyncResult: Sendable {
    case unchanged
    case updated(CalDAVCache)
}

extension CalDAVClient {
    /// Brings `previous` up to date:
    /// 1. ctag unchanged → nothing to do (one small request).
    /// 2. otherwise list every resource's ETag and multiget only new or changed ones;
    ///    resources no longer listed are dropped.
    ///
    /// Lists the whole collection rather than a time range: Kopano ignores time-range
    /// filters anyway, and a full list is what lets recurring series and deletions stay correct.
    @concurrent
    public func sync(_ calendarURL: URL, previous: CalDAVCache?, now: Date = .now, localTimeZone: TimeZone = .current) async throws -> CalDAVSyncResult {
        let ctag = try await ctag(of: calendarURL)
        if let ctag, let previous, previous.ctag == ctag {
            return .unchanged
        }

        let etags = try await eventETags(in: calendarURL)
        let old = previous?.resources ?? [:]
        let changed = etags.filter { old[$0.key]?.etag != $0.value }.keys.sorted()
        let fetched = changed.isEmpty ? [:] : try await fetchEvents(changed, in: calendarURL)

        var resources: [String: CalDAVResource] = [:]
        var productID = previous?.productID
        for (href, etag) in etags {
            if let item = fetched[href] {
                guard let parsed = try? ICSParser.parse(item.data, now: now, localTimeZone: localTimeZone) else { continue }
                productID = productID ?? parsed.productID
                resources[href] = CalDAVResource(etag: item.etag ?? etag, events: parsed.events)
            } else if let kept = old[href] {
                // Unchanged, or the multiget didn't return it this time: keep what we had.
                resources[href] = kept
            }
        }

        let cache = CalDAVCache(ctag: ctag, resources: resources, productID: productID, fetchedAt: now)
        if let previous, previous.resources == cache.resources, previous.ctag == cache.ctag {
            return .unchanged
        }
        return .updated(cache)
    }
}
