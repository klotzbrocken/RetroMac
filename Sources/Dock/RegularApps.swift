import AppKit

/// Whether a running app is a regular one (it has a Dock icon), remembered per process. After an
/// app activates, AppKit asks Launch Services afresh for every app's policy, some milliseconds
/// each on the main thread, which held up the genie's way back for up to a quarter second
/// (Lastenheft 58). An app is asked again once it activates, launches or ends.
enum RegularApps {
    private static var known: [pid_t: Bool] = [:]
    private static let watching: Void = {
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { n in
                if let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { known[app.processIdentifier] = nil }
            }
        }
    }()

    /// Main thread only.
    static func contains(_ app: NSRunningApplication) -> Bool {
        _ = watching
        if let regular = known[app.processIdentifier] { return regular }
        let regular = app.activationPolicy == .regular
        known[app.processIdentifier] = regular
        return regular
    }
}
