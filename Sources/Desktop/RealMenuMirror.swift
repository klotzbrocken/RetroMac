import AppKit
import ApplicationServices
import SkyLightBridge

/// A theme's own menu bar over the Mac's, kept up while another app is in front: that app's real
/// menu titles are read through Accessibility (on a queue of their own, never blocking the main
/// thread), the theme draws them in its style where the real ones sit, and a click presses the
/// real title so the app's own menu drops beneath. While that menu is open its title is reported
/// open; when it closes the bar follows the front app again. Without Accessibility, for an app
/// without menus or on a full-screen Space the bar steps aside for the Mac's. Used by Rhapsody's
/// menu bar and GEM's.
final class RealMenuMirror {
    /// What the bar shows for the app in front.
    enum Shown { case desktop, menus([RealMenu]), macBar }
    /// Who has the focus, before any menus are read.
    enum Front: Equatable { case desktop, macBar, app(pid_t) }

    /// The real title whose menu is open, by its slot (nil once it has closed).
    var openChanged: (Int?) -> Void = { _ in }

    /// Reads of the front app's menu bar and the poll of an open menu.
    private let axQueue: DispatchQueue
    /// AXPress on a menu title answers only once its menu has closed, so it waits apart from the reads.
    private let pressQueue: DispatchQueue
    private var pollTimer: Timer?
    private var polling = false
    private var refresh: () -> Void = {}
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var ownerObserver: NSKeyValueObservation?
    private var clickMonitor: Any?
    private var retry = Retry()

    init(_ name: String) {
        axQueue = DispatchQueue(label: "com.retromac.\(name).ax", qos: .userInitiated)
        pressQueue = DispatchQueue(label: "com.retromac.\(name).axpress", qos: .userInitiated)
    }

    /// Calls `refresh` whenever the front app may have changed: activation, the Mac's menu bar given
    /// to another app (a moment after the activation), launch, quit, a Space change, one of RetroMac's windows becoming key, a click into another app, a real menu closing.
    func start(_ refresh: @escaping () -> Void) {
        self.refresh = refresh
        guard observers.isEmpty else { return }
        let nc = NotificationCenter.default, ws = NSWorkspace.shared.notificationCenter
        observers = [nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in self?.refresh() }]
        workspaceObservers = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didLaunchApplicationNotification,
                              NSWorkspace.didTerminateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification].map {
            ws.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        }
        ownerObserver = NSWorkspace.shared.observe(\.menuBarOwningApplication) { [weak self] _, _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        // A click into another app's window gives the bar that app's menus.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver); observers = []
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver); workspaceObservers = []
        ownerObserver = nil
        retry = Retry()
        if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
        pollTimer?.invalidate(); pollTimer = nil
        refresh = {}
    }

    // MARK: - Who is in front

    /// The app whose menus the bar shows.
    static var menuApp: NSRunningApplication? {
        let ws = NSWorkspace.shared
        func alive(_ app: NSRunningApplication?) -> NSRunningApplication? { app.flatMap { $0.isTerminated ? nil : $0 } }
        // Right after a quit macOS can still name the program that has gone as the one in front.
        let front = alive(ws.frontmostApplication), owner = alive(ws.menuBarOwningApplication)
        return menuPID(front: front?.processIdentifier, owner: owner?.processIdentifier, own: getpid()) == owner?.processIdentifier ? owner : front
    }

    /// The app the Mac's menu bar belongs to: a background agent in front leaves it to the app before.
    /// Not while RetroMac is in front, an agent too: its desktop's bar is not the last app's.
    static func menuPID(front: pid_t?, owner: pid_t?, own: pid_t) -> pid_t? {
        front == nil || front == own ? front : owner ?? front
    }

    /// An app still launching, or busy, may list no menus yet, and nothing tells when it does: asked
    /// again a few times, then only when something happens, as an app may have none at all.
    struct Retry {
        private static let delays = [0.25, 0.5, 1, 2]
        private var pid: pid_t?, tries = 0
        mutating func delay(afterNoMenusOf pid: pid_t) -> TimeInterval? {
            if self.pid != pid { self.pid = pid; tries = 0 }
            defer { tries += 1 }
            return tries < Self.delays.count ? Self.delays[tries] : nil
        }
        mutating func foundMenus() { pid = nil }
    }

    /// The desktop has the focus with no app in front, with RetroMac in front and one of the theme's
    /// desktop windows key (`ownDesktopKey`), or with the Finder in front and none of its windows;
    /// RetroMac's other windows and a full-screen Space get the Mac's bar; any other app its menus.
    static func classify(front: pid_t?, own: pid_t, ownDesktopKey: Bool, isFinder: Bool,
                         finderWindowInFront: @autoclosure () -> Bool, fullScreen: @autoclosure () -> Bool) -> Front {
        guard let front else { return .desktop }
        if front == own { return ownDesktopKey ? .desktop : .macBar }
        if isFinder, !finderWindowInFront() { return .desktop }
        if fullScreen() { return .macBar }
        return .app(front)
    }

    /// What the bar should show now; `apply` runs at once for the desktop and the Mac's bar, and
    /// once the menus are read for an app (dropped if another app came to the front meanwhile).
    /// `everyDisplay`: the theme has a bar on each display, so the menus are read on whichever is
    /// active, and a full-screen Space is the caller's to leave out, display by display.
    func follow(ownDesktopKey: Bool, everyDisplay: Bool = false, apply: @escaping (Shown) -> Void) {
        let front = Self.menuApp
        let kind = Self.classify(front: front?.processIdentifier, own: getpid(), ownDesktopKey: ownDesktopKey,
                                 isFinder: front?.bundleIdentifier == "com.apple.finder",
                                 finderWindowInFront: Self.windowInFront(of: front?.processIdentifier ?? 0),
                                 fullScreen: !everyDisplay && NSScreen.screens.first?.displayUUID.map { skb_display_shows_fullscreen_space($0 as CFString) } ?? false)
        switch kind {
        case .desktop: apply(.desktop)
        case .macBar: apply(.macBar)
        case .app(let pid):
            let displays = Self.displays(every: everyDisplay)
            axQueue.async { [weak self] in
                let menus = Self.readMenus(pid: pid, displays: displays)
                DispatchQueue.main.async {
                    guard let self, Self.menuApp?.processIdentifier == pid else { return }
                    if !menus.isEmpty { self.retry.foundMenus() } else if AXIsProcessTrusted(), let delay = self.retry.delay(afterNoMenusOf: pid) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                            if Self.menuApp?.processIdentifier == pid { self?.refresh() }
                        }
                    }
                    apply(menus.isEmpty ? .macBar : .menus(menus))   // no menus, or no Accessibility: the Mac's own bar
                }
            }
        }
    }

    /// `pid`'s menus, read on the queue, handed over on main: Copland's desktop shows the Finder's.
    func read(pid: pid_t, everyDisplay: Bool = false, apply: @escaping ([RealMenu]) -> Void) {
        let displays = Self.displays(every: everyDisplay)
        axQueue.async {
            let menus = Self.readMenus(pid: pid, displays: displays)
            DispatchQueue.main.async { apply(menus) }
        }
    }

    /// The main display, or all of them, in Accessibility's coordinates (top-left of the main one).
    private static func displays(every: Bool) -> [CGRect] {
        let screens = NSScreen.screens, top = screens.first?.frame.maxY ?? 0
        return (every ? screens : Array(screens.prefix(1))).map {
            CGRect(x: $0.frame.minX, y: top - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height)
        }
    }

    /// Whether the frontmost ordinary window on screen belongs to `pid`.
    static func windowInFront(of pid: pid_t) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let top = list.first {
            ($0[kCGWindowLayer as String] as? Int) == 0 && (($0[kCGWindowAlpha as String] as? Double) ?? 1) > 0
                && (($0[kCGWindowBounds as String] as? [String: Double])?["Height"] ?? 0) > 40
        }
        return (top?[kCGWindowOwnerPID as String] as? Int).map { pid_t($0) == pid } ?? false
    }

    // MARK: - The real menus

    /// The front app's menu titles (`AXMenuBar`'s children) with where they sit on the bar.
    private static func readMenus(pid: pid_t, displays: [CGRect]) -> [RealMenu] {
        guard AXIsProcessTrusted(), let items = menuBarItems(pid: pid) else { return [] }
        let raw = items.enumerated().map { slot, item -> RealMenu in
            var t: CFTypeRef?, p: CFTypeRef?, s: CFTypeRef?
            var pos = CGPoint(x: -1, y: -1), size = CGSize.zero
            AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &t)
            if AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &p) == .success, let p { AXValueGetValue(p as! AXValue, .cgPoint, &pos) }
            if AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &s) == .success, let s { AXValueGetValue(s as! AXValue, .cgSize, &size) }
            return RealMenu(slot: slot, title: t as? String ?? "", frame: CGRect(origin: pos, size: size), element: item)
        }
        // The bar of one display holds them all: the first that has any.
        return displays.lazy.map { RealMenu.onBar(raw, display: $0) }.first { !$0.isEmpty } ?? []
    }

    private static func menuBarItems(pid: pid_t) -> [AXUIElement]? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)   // a busy app must not hold the queue for AX's six seconds
        var mb: CFTypeRef?, ch: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXMenuBarAttribute as CFString, &mb) == .success, let mb,
              CFGetTypeID(mb) == AXUIElementGetTypeID(),
              AXUIElementCopyAttributeValue(mb as! AXUIElement, kAXChildrenAttribute as CFString, &ch) == .success,
              let items = ch as? [AXUIElement], !items.isEmpty else { return nil }
        return items
    }

    /// Presses the real title at `slot` of `pid`'s menu bar (`element` when already read): its menu opens under the bar.
    func press(pid: pid_t, slot: Int, element: AXUIElement?) {
        openChanged(slot)
        pressQueue.async { [weak self] in
            guard let items = Self.menuBarItems(pid: pid), slot < items.count else {
                DispatchQueue.main.async { self?.openChanged(nil) }; return
            }
            let item = element ?? items[slot]
            DispatchQueue.main.async { self?.pollOpenMenu(pid: pid, items: items, since: Date()) }
            AXUIElementSetMessagingTimeout(item, 0.25)   // the press is delivered; its answer only comes when the menu closes
            AXUIElementPerformAction(item, kAXPressAction as CFString)
        }
    }

    /// While the real menu is open its title is reported open; the user may slide along to the
    /// next title, so the open one is read each tenth of a second (AXSelected), and when the menu
    /// has closed the bar follows the front app again, as an app may change its titles from its menus.
    private func pollOpenMenu(pid: pid_t, items: [AXUIElement], since: Date) {
        pollTimer?.invalidate()
        polling = false
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] timer in
            guard let self, !self.polling else { return }
            self.polling = true
            self.axQueue.async {
                let slot = items.firstIndex { item in
                    var v: CFTypeRef?
                    return AXUIElementCopyAttributeValue(item, kAXSelectedAttribute as CFString, &v) == .success && (v as? Bool) == true
                }
                let menuUp = Self.menuWindowUp(pid: pid)
                DispatchQueue.main.async {
                    self.polling = false
                    guard self.pollTimer === timer else { return }
                    if let slot { self.openChanged(slot); return }
                    // A menu takes a moment to come up; and should AX not say which title is open, its window does.
                    if menuUp || Date().timeIntervalSince(since) < 0.6 { return }
                    timer.invalidate(); self.pollTimer = nil
                    self.openChanged(nil)
                    self.refresh()
                }
            }
        }
    }

    /// Whether the app has a menu open: one of its windows at the pop-up menu level is on screen.
    private static func menuWindowUp(pid: pid_t) -> Bool {
        let level = Int(CGWindowLevelForKey(.popUpMenuWindow))
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { $0[kCGWindowLayer as String] as? Int == level && ($0[kCGWindowOwnerPID as String] as? Int).map(pid_t.init) == pid }
    }
}

/// One title of the front app's real menu bar: its place among `AXMenuBar`'s children (0 is the
/// Apple menu), its title and its frame in Accessibility's coordinates (top-left of the main display,
/// which is where the bar lies, so x on the screen is x on the bar).
struct RealMenu {
    let slot: Int
    let title: String
    let frame: CGRect
    var element: AXUIElement? = nil

    /// The titles a bar draws: not the Apple menu (the theme keeps that place), none without a
    /// title, and only those in the main display's menu bar.
    /// The same for a bar at the top of `display`, with the titles' places counted from its corner.
    static func onBar(_ items: [RealMenu], display: CGRect) -> [RealMenu] {
        onBar(items.map { RealMenu(slot: $0.slot, title: $0.title, frame: $0.frame.offsetBy(dx: -display.minX, dy: -display.minY), element: $0.element) },
              barWidth: display.width)
    }

    static func onBar(_ items: [RealMenu], barWidth: CGFloat) -> [RealMenu] {
        items.filter { $0.slot > 0 && !$0.title.isEmpty && $0.frame.width > 0 && abs($0.frame.minY) < 1
            && $0.frame.minX >= 0 && $0.frame.maxX <= barWidth }
    }
}
