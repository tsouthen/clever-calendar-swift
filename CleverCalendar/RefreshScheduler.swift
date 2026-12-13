import AppKit
import Network

/// Keeps calendars current without the user pressing Refresh:
/// - every 15 minutes while the app runs,
/// - shortly after the Mac wakes from sleep,
/// - when the network comes back after a refresh found it offline.
@MainActor
final class RefreshScheduler {
    static let interval: Duration = .seconds(15 * 60)
    /// Automatic refreshes skip calendars synced more recently than this.
    static let minimumAge: TimeInterval = 60

    private let library: CalendarLibrary
    private var timer: Task<Void, Never>?
    private var wakeObserver: (any NSObjectProtocol)?
    private let pathMonitor = NWPathMonitor()

    init(library: CalendarLibrary) {
        self.library = library
    }

    func start() {
        guard timer == nil else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.interval)
                guard let self else { return }
                await self.library.refreshAll(minimumAge: Self.minimumAge)
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                // Wi-Fi usually needs a few seconds after wake.
                try? await Task.sleep(for: .seconds(5))
                await self?.library.refreshAll(minimumAge: Self.minimumAge)
            }
        }

        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in
                guard let self, self.library.hasOfflineCalendars else { return }
                await self.library.refreshAll(minimumAge: Self.minimumAge)
            }
        }
        pathMonitor.start(queue: .main)
    }

    func stop() {
        timer?.cancel()
        timer = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        wakeObserver = nil
        pathMonitor.cancel()
    }
}
