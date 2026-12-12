import AppKit

extension Notification.Name {
    /// The running regular apps changed (one came, went or changed its policy).
    static let regularAppsChanged = Notification.Name("regularAppsChanged")
}

/// The running apps that have a Dock icon, read aside and kept for the main thread. Asking an
/// app for its policy goes to Launch Services, which answers slowly while an app is being
/// activated: on the main thread that held up the genie's way back for up to a third of a
/// second (Lastenheft 58). The list is read again whenever an app launches, ends or activates.
enum RegularApps {
    struct App: Equatable { let pid: pid_t; let bundleID: String; let name: String? }

    private static let queue = DispatchQueue(label: "com.retromac.regular-apps", qos: .userInitiated)
    private static var current: [App]?

    /// Main thread only. The first call reads the list at once.
    static var all: [App] {
        if let current { return current }
        let apps = read()
        current = apps
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { _ in refresh() }
        }
        return apps
    }

    private static func refresh() {
        queue.async {
            let apps = read()
            DispatchQueue.main.async {
                guard apps != current else { return }
                current = apps
                NotificationCenter.default.post(name: .regularAppsChanged, object: nil)
            }
        }
    }

    /// NSWorkspace's list and NSRunningApplication's properties may be read on any thread.
    private static func read() -> [App] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, ShowcaseFilter.allows(app), let bid = app.bundleIdentifier else { return nil }
            return App(pid: app.processIdentifier, bundleID: bid, name: app.localizedName)
        }
    }
}
