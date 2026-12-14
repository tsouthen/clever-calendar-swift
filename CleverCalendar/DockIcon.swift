import AppKit

/// While the app runs, the Dock icon shows today's weekday and date (the static icon in
/// Finder and Launchpad can't), in the light or dark style matching the system appearance.
/// Redrawn when the day or the appearance changes, including across sleep.
@MainActor
final class DockIcon {
    private var observers: [any NSObjectProtocol] = []
    private var appearanceObservation: NSKeyValueObservation?

    func start() {
        update()
        guard observers.isEmpty else { return }
        observers.append(NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.update() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.update() }
        })
        appearanceObservation = NSApplication.shared.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.update() }
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.update() }
        })
    }

    private func update() {
        let isDark = NSApplication.shared.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        NSApplication.shared.applicationIconImage = AppIconRenderer.image(date: .now, dark: isDark)
    }
}
