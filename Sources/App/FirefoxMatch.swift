import AppKit
import Foundation

/// "Match Firefox" (Lastenheft 59, stage B): Firefox takes the colours of the theme that is on,
/// through RetroMac's own add-on and a native messaging host. The host is this very executable,
/// started by Firefox with the host manifest's path as its first argument. App and host talk by
/// distributed notifications; Firefox learns the profile, a version and whether it is active,
/// nothing else. While the option is on, Firefox gets no RetroMac title bar of its own.
final class FirefoxMatch: ObservableObject {
    static let shared = FirefoxMatch()
    static let hostName = "com.retromac.firefox"
    static let addonID = "firefox@retromac.app"
    static let bundleID = "org.mozilla.firefox"

    /// The themes Firefox has a profile for. Any other theme gets none, not a stand-in colour.
    static func profile(forTheme name: String?) -> String? {
        switch name {
        case "Snow Leopard": return "snowleopard"
        case "Windows 95": return "win95"
        case "Windows 98": return "win98"
        case "Windows Me": return "winme"
        case "Windows NT 4.0": return "nt4"
        case "Windows XP": return "xp"
        case "Windows Vista": return "vista"
        case "Windows 7": return "win7"
        default: return nil
        }
    }

    /// Per build (the dev app and the release one), so two RetroMacs never answer each other's host.
    static let prefix = Bundle.main.bundleIdentifier ?? "com.retromac.app"
    static let stateName = Notification.Name(prefix + ".firefox.state")
    /// Host → app: "send me the state".
    static let pingName = Notification.Name(prefix + ".firefox.ping")
    /// Host → app: "connected" or "disconnected".
    static let hostStatusName = Notification.Name(prefix + ".firefox.host")
    /// App → host: "are you there?", for a RetroMac that starts after Firefox.
    static let askName = Notification.Name(prefix + ".firefox.ask")

    /// Whether Firefox's add-on is talking to this RetroMac right now.
    @Published private(set) var connected = false
    private var sent: String?
    private var observers: [NSObjectProtocol] = []

    /// The profile to show, "" for none.
    var current: String {
        let s = AppSettings.shared
        guard s.matchFirefox, s.dockEnabled else { return "" }
        return Self.profile(forTheme: ThemeManager.shared.activeTheme?.config.name) ?? ""
    }

    /// Called with every title bar update: the same triggers (setting, theme, theme on or off).
    func publish(force: Bool = false) {
        startListening()
        let now = current
        guard force || now != sent else { return }
        sent = now
        DistributedNotificationCenter.default().postNotificationName(Self.stateName, object: now, userInfo: nil, deliverImmediately: true)
    }

    private func startListening() {
        guard observers.isEmpty else { return }
        if AppSettings.shared.matchFirefox { installHost() }   // the app may have moved since
        let center = DistributedNotificationCenter.default()
        observers.append(center.addObserver(forName: Self.pingName, object: nil, queue: .main) { [weak self] _ in self?.publish(force: true) })
        observers.append(center.addObserver(forName: Self.hostStatusName, object: nil, queue: .main) { [weak self] note in
            self?.connected = (note.object as? String) == "connected"
        })
        center.postNotificationName(Self.askName, object: nil, userInfo: nil, deliverImmediately: true)
    }

    /// The option was switched: the host manifest goes in or out, and the title bars follow.
    func settingChanged() {
        if AppSettings.shared.matchFirefox { installHost() } else { removeHost() }
        TitleBarOverlayController.shared.update()
        publish()
    }

    // MARK: - Files

    static var hostManifestURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Mozilla/NativeMessagingHosts/\(hostName).json")
    }

    /// Where the add-on is copied for Firefox's "Load Temporary Add-on…": a file picker cannot
    /// reach inside the app bundle.
    static var addonFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/RetroMac/FirefoxAddon")
    }

    static func hostManifest(executable: String) -> [String: Any] {
        ["name": hostName, "description": "RetroMac Match", "path": executable, "type": "stdio", "allowed_extensions": [addonID]]
    }

    func installHost() {
        guard let exe = Bundle.main.executablePath,
              let data = try? JSONSerialization.data(withJSONObject: Self.hostManifest(executable: exe), options: [.prettyPrinted, .sortedKeys])
        else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.hostManifestURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: Self.hostManifestURL, options: .atomic)
        if let source = Bundle.main.resourceURL?.appendingPathComponent("FirefoxAddon") {
            try? fm.removeItem(at: Self.addonFolder)
            try? fm.createDirectory(at: Self.addonFolder.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.copyItem(at: source, to: Self.addonFolder)
        }
    }

    /// Only a manifest that points at this RetroMac is removed: another build may have its own in place.
    func removeHost() {
        guard let data = try? Data(contentsOf: Self.hostManifestURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["path"] as? String == Bundle.main.executablePath else { return }
        try? FileManager.default.removeItem(at: Self.hostManifestURL)
    }

    func revealAddon() {
        if !FileManager.default.fileExists(atPath: Self.addonFolder.path) { installHost() }
        NSWorkspace.shared.activateFileViewerSelecting([Self.addonFolder.appendingPathComponent("manifest.json")])
    }
}

/// The host side, in a process Firefox starts. stdin and stdout carry Firefox's native messages
/// (a 32-bit length in native byte order, then UTF-8 JSON), so main.swift sends nothing to stdout
/// before this runs.
enum FirefoxHost {
    static var isLaunchedByFirefox: Bool {
        CommandLine.arguments.dropFirst().contains { $0.hasSuffix("/\(FirefoxMatch.hostName).json") }
    }

    static func message(profile: String) -> Data {
        let body: [String: Any] = ["version": 1, "profile": profile.isEmpty ? NSNull() : profile, "active": !profile.isEmpty]
        let json = (try? JSONSerialization.data(withJSONObject: body, options: .sortedKeys)) ?? Data()
        var length = UInt32(json.count)
        return Data(bytes: &length, count: 4) + json
    }

    /// Never returns: ends when Firefox closes the pipe.
    static func run() -> Never {
        let center = DistributedNotificationCenter.default()
        let ourApp = Bundle.main.bundleIdentifier ?? ""
        var last: String?
        var pending: DispatchWorkItem?
        let out = FileHandle.standardOutput

        func send(_ profile: String) {
            guard profile != last else { return }   // the same profile again: nothing to say
            last = profile
            out.write(message(profile: profile))
        }
        // Fast switches are folded into the last one.
        func soon(_ profile: String) {
            pending?.cancel()
            let work = DispatchWorkItem { send(profile) }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
        }

        func status(_ s: String) { center.postNotificationName(FirefoxMatch.hostStatusName, object: s, userInfo: nil, deliverImmediately: true) }

        center.addObserver(forName: FirefoxMatch.stateName, object: nil, queue: .main) { soon(($0.object as? String) ?? "") }
        center.addObserver(forName: FirefoxMatch.askName, object: nil, queue: .main) { _ in status("connected") }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == ourApp { soon("") }   // RetroMac quit: its theme is gone
        }
        // RetroMac not running: say so at once; when it runs, it answers the ping.
        if NSRunningApplication.runningApplications(withBundleIdentifier: ourApp).isEmpty { send("") }
        status("connected")
        center.postNotificationName(FirefoxMatch.pingName, object: nil, userInfo: nil, deliverImmediately: true)

        // Firefox sends nothing this host needs; reading only tells when it is gone.
        Thread.detachNewThread {
            while !FileHandle.standardInput.availableData.isEmpty {}
            DispatchQueue.main.async {
                status("disconnected")
                exit(0)
            }
        }
        RunLoop.main.run()
        exit(0)
    }
}
