import Foundation

/// A calendar the user has added. Secrets (subscription URLs, CalDAV passwords) are not stored
/// here; they live in a `SecretStore` keyed by `id`.
public struct CalendarSource: Codable, Identifiable, Hashable, Sendable {
    public enum Kind: Codable, Hashable, Sendable {
        /// A read-only `.ics` feed fetched from a URL (Google secret address, Outlook published
        /// calendar, iCloud public calendar, …).
        case subscription(provider: SubscriptionProvider)
        /// One calendar collection of a CalDAV account (e.g. Kopano).
        case caldav(accountID: UUID, calendarURL: URL)
    }

    public var id: UUID
    public var name: String
    public var color: CalendarColor
    public var isVisible: Bool
    public var kind: Kind

    public init(id: UUID = UUID(), name: String, color: CalendarColor, isVisible: Bool = true, kind: Kind) {
        self.id = id
        self.name = name
        self.color = color
        self.isVisible = isVisible
        self.kind = kind
    }
}

/// A CalDAV server login shared by the calendars added from it. The password is in the
/// `SecretStore`, keyed by `id`.
public struct CalDAVAccount: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var serverURL: URL
    public var username: String
    /// Detected from the server; Kopano quirks are handled for every server, so this is
    /// informational.
    public var isKopano: Bool

    public init(id: UUID = UUID(), serverURL: URL, username: String, isKopano: Bool) {
        self.id = id
        self.serverURL = serverURL
        self.username = username
        self.isKopano = isKopano
    }
}

/// An sRGB color, stored as components so the model stays UI-framework independent.
public struct CalendarColor: Codable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    private init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// The palette offered when adding a calendar, in the order new calendars are assigned.
    public static let presets: [CalendarColor] = [
        CalendarColor(hex: 0x1BADF8), // blue
        CalendarColor(hex: 0x63DA38), // green
        CalendarColor(hex: 0xFF2968), // red
        CalendarColor(hex: 0xFF9500), // orange
        CalendarColor(hex: 0xCC73E1), // purple
        CalendarColor(hex: 0xFFCC00), // yellow
        CalendarColor(hex: 0x30C9B5), // teal
        CalendarColor(hex: 0xA2845E), // brown
        CalendarColor(hex: 0x5E5CE6), // indigo
        CalendarColor(hex: 0x8E8E93), // gray
    ]

    /// The first preset not already used, cycling when all are taken.
    public static func nextPreset(excluding used: [CalendarColor]) -> CalendarColor {
        presets.first { !used.contains($0) } ?? presets[used.count % presets.count]
    }
}

/// Who publishes a subscribed feed. Used for default names and icons only.
public enum SubscriptionProvider: String, Codable, Hashable, Sendable {
    case google, outlook, icloud, other

    public static func detect(url: URL, productID: String?) -> SubscriptionProvider {
        let host = url.host()?.lowercased() ?? ""
        let product = productID?.lowercased() ?? ""
        if host.hasSuffix("google.com") || product.contains("google") { return .google }
        if host.contains("outlook") || host.contains("office365") || host.hasSuffix("live.com")
            || product.contains("microsoft") { return .outlook }
        if host.hasSuffix("icloud.com") || product.contains("apple") { return .icloud }
        return .other
    }

    public var defaultCalendarName: String {
        switch self {
        case .google: "Google Calendar"
        case .outlook: "Outlook Calendar"
        case .icloud: "iCloud Calendar"
        case .other: "Calendar"
        }
    }
}
