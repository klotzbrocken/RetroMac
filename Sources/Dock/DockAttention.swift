import AppKit

/// An app that asks for attention, shown on the retro dock the way the theme's system showed it, and
/// only where that system did. The Mac's own Dock, hidden under a theme, no longer pushes its
/// bouncing icon out for it (`no-bouncing`, DockController).
///
/// - **Mac OS X 10.4 – 10.9:** the icon bounces, as it does while an app starts. 10.1 brought that;
///   10.0 had no such thing, so neither Mac OS X 10.0 nor the two fictional desktops that work like it.
/// - **Windows 95, NT 4.0:** the program's taskbar button flashes between pressed and raised for as
///   long as the program asks.
/// - **Windows 98, Me, 2000:** it flashes three times (2000's `ForegroundFlashCount`) in the
///   selection colour and keeps it until the program comes to the front.
/// - **Windows XP, Vista:** the same in orange; **Windows 7:** seven times.
///
/// Every other theme's system had no dock or taskbar that did this.
final class DockAttention {
    static let shared = DockAttention()

    enum Style: Equatable {
        case bounce
        /// Pressed and raised in turn.
        case press
        /// `flashes` times in the selection colour or orange, which then stays.
        case highlight(flashes: Int), orange(flashes: Int)
    }

    /// By theme id: an imported or user theme gets none.
    static func style(forThemeID id: String?) -> Style? {
        switch ThemeManager.hostID(id) {
        case "com.retromac.apple.tiger", "com.retromac.apple.snow-leopard",
             "com.retromac.apple.mountain-lion", "com.retromac.apple.mavericks": return .bounce
        case "com.retromac.microsoft.windows95", "com.retromac.microsoft.windows-nt4-workstation": return .press
        case "com.retromac.microsoft.windows98", "com.retromac.microsoft.gaming-pc-1999",
             "com.retromac.microsoft.windowsme", "com.retromac.microsoft.windows2000": return .highlight(flashes: 3)
        case "com.retromac.microsoft.windowsxp", "com.retromac.microsoft.windowsxp-aqua",
             "com.retromac.microsoft.longhorn4051", "com.retromac.microsoft.windowsvista": return .orange(flashes: 3)
        case "com.retromac.microsoft.windows7": return .orange(flashes: 7)
        default: return nil
        }
    }

    /// Half a flash, about the time Windows blinks its caret in.
    static let half = 0.5

    /// Whether a button is lit `elapsed` seconds after its program asked.
    static func lit(_ style: Style, elapsed: Double, wanted: Bool) -> Bool {
        let step = Int(max(0, elapsed) / half)
        switch style {
        case .bounce: return false
        case .press: return wanted && step % 2 == 0
        case .highlight(let n), .orange(let n): return step >= 2 * n || step % 2 == 0
        }
    }

    private struct Request { let since: Date; var wanted: Bool }
    private var requests: [String: Request] = [:]
    private var timer: Timer?
    private var started = false

    private var style: Style? { Self.style(forThemeID: ThemeManager.shared.activeTheme?.config.id) }

    /// Main thread. Idempotent.
    func start() {
        guard !started else { return }
        started = true
        LaunchServicesInfo.watchAttention { [weak self] pid, wants in self?.changed(pid, wants: wants) }
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self, let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier,
                      self.requests.removeValue(forKey: id) != nil else { return }
                self.publish()
            }
        }
        NotificationCenter.default.addObserver(forName: .dockThemeChanged, object: nil, queue: .main) { [weak self] _ in
            guard let self, !self.requests.isEmpty else { return }
            self.requests = [:]
            self.publish()
        }
    }

    private func changed(_ pid: pid_t, wants: Bool) {
        guard let app = NSRunningApplication(processIdentifier: pid), let id = app.bundleIdentifier else { return }
        if wants {
            // Who turned the Mac's Dock bouncing off wants none of this either.
            guard let style, !DockController.shared.userTurnedBouncingOff, app.activationPolicy == .regular,
                  !app.isActive, ShowcaseFilter.allows(app) else { return }
            requests[id] = Request(since: Date(), wanted: true)
            DockController.shared.revealForAttention()
            if style != .bounce { startTimer() }
        } else {
            guard requests[id] != nil else { return }
            // A passing request is withdrawn after a second. The Mac's icon comes to rest then; the
            // Windows button stays lit until the program is in front.
            switch style {
            case .highlight, .orange: requests[id]?.wanted = false
            case .bounce, .press, nil: requests[id] = nil
            }
        }
        publish()
    }

    private func startTimer() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: Self.half / 2, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        // Every button steady: nothing left to draw until someone asks again.
        let moving = requests.values.contains { r in
            switch style {
            case .press: return true
            case .highlight(let n), .orange(let n): return Date().timeIntervalSince(r.since) < Double(2 * n + 1) * Self.half
            case .bounce, nil: return false
            }
        }
        if !moving { timer?.invalidate(); timer = nil }
        publish()
    }

    private func publish() { NotificationCenter.default.post(name: .dockAttentionChanged, object: nil) }

    /// Mac OS X: the app's icon bounces.
    func bounces(_ bundleID: String) -> Bool { style == .bounce && requests[bundleID] != nil }

    /// Windows: how the program's button is lit now, nil at rest.
    func flash(_ bundleID: String) -> Style? {
        guard let style, style != .bounce, let r = requests[bundleID],
              Self.lit(style, elapsed: Date().timeIntervalSince(r.since), wanted: r.wanted) else { return nil }
        return style
    }
}

extension Notification.Name {
    static let dockAttentionChanged = Notification.Name("RetroMacDockAttentionChanged")
}
