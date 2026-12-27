import AppKit
import ApplicationServices

/// The work area of the real systems: a window never settled under the taskbar or the dock.
/// When an app window comes to rest overlapping the retro bar, it is moved clear of it, or made
/// smaller when it does not fit. Watched through each app's Accessibility notifications (moved,
/// resized, created) and looked at 150 ms after its last change, never while a mouse button is
/// down. It never fights an app or the user: no window is moved more than twice in ten seconds, so
/// one that keeps going back stays where it goes. Full-screen
/// windows, sheets, panels and RetroMac's own are never touched. Every Accessibility call runs on
/// the title bars' Accessibility queue, never on the main thread (PERF-05).
///
/// After macOS 7 Ultimate SP1's WorkAreaKeeper (github.com/kaganisildak/macOS-7-Ultimate-SP1, GPL-3.0).
final class WorkAreaKeeper {
    static let shared = WorkAreaKeeper()

    private struct Key: Hashable {
        let element: AXUIElement
        static func == (a: Key, b: Key) -> Bool { CFEqual(a.element, b.element) }
        func hash(into h: inout Hasher) { h.combine(CFHash(element)) }
    }

    struct Memory {
        var looked: CGRect?
        private var moves: [Double] = []

        /// Where a window that came to rest at `frame` has to go, nil to leave it. Each rest is
        /// looked at once; the same frame later (maximised again) counts anew.
        mutating func target(for frame: CGRect, visible: CGRect, bar: CGRect, now: Double) -> CGRect? {
            guard frame != looked else { return nil }
            looked = frame
            moves = moves.filter { now - $0 < 10 }
            guard moves.count < 2, let target = WorkArea.adjusted(frame: frame, visible: visible, bar: bar) else { return nil }
            moves.append(now)
            return target
        }
    }

    private var observers: [pid_t: AXObserver] = [:]
    private var pending: [Key: DispatchWorkItem] = [:]
    private var memory: [Key: Memory] = [:]
    private var tokens: [NSObjectProtocol] = []
    private(set) var isActive = false

    func start() {
        guard !isActive else { return }
        isActive = true
        let ws = NSWorkspace.shared
        for app in ws.runningApplications where Self.eligible(app) { observe(app.processIdentifier, attempt: 0, now: true) }
        tokens.append(ws.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification,
                                                        object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  Self.eligible(app) else { return }
            self?.observe(app.processIdentifier, attempt: 0)
        })
        // Accessibility may be allowed only after the tries at the start ran out (GitHub #22): an
        // app not watched yet is taken up when it comes to the front.
        tokens.append(ws.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                        object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  Self.eligible(app), AXIsProcessTrusted() else { return }
            self?.observe(app.processIdentifier, attempt: 0, now: true)
        })
        tokens.append(ws.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                                        object: nil, queue: .main) { [weak self] note in
            guard let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier,
                  let obs = self?.observers.removeValue(forKey: pid) else { return }
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        })
        print("[WorkArea] Started")
    }

    func stop() {
        guard isActive else { return }
        isActive = false
        tokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        tokens = []
        for obs in observers.values { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode) }
        observers = [:]
        pending.values.forEach { $0.cancel() }
        pending = [:]
        Self.queue.async { self.memory = [:] }
        print("[WorkArea] Stopped")
    }

    private static func eligible(_ app: NSRunningApplication) -> Bool {
        app.activationPolicy == .regular && app.processIdentifier != getpid() && !app.isTerminated
    }

    // MARK: - Observation

    private static let retryDelays: [Double] = [0.5, 2, 5]

    /// A just-launched app often refuses an observer until it has finished launching.
    private func observe(_ pid: pid_t, attempt: Int, now: Bool = false) {
        DispatchQueue.main.asyncAfter(deadline: .now() + (now ? 0 : Self.retryDelays[attempt])) { [weak self] in
            guard let self, self.isActive, self.observers[pid] == nil else { return }
            Self.queue.async {
                let obs = self.attach(pid)
                let windows = obs == nil ? [] : Self.windows(of: pid)
                DispatchQueue.main.async {
                    guard let obs else {
                        if attempt + 1 < Self.retryDelays.count { self.observe(pid, attempt: attempt + 1) }
                        return
                    }
                    guard self.isActive, self.observers[pid] == nil else {
                        return CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
                    }
                    self.observers[pid] = obs
                    windows.forEach { self.schedule($0, pid: pid) }
                }
            }
        }
    }

    private static let queue = TitleBarOverlayController.sharedAXQueue

    /// On the queue: the observer, its source already on the main run loop.
    private func attach(_ pid: pid_t) -> AXObserver? {
        var made: AXObserver?
        let callback: AXObserverCallback = { _, element, _, refcon in
            guard let refcon else { return }
            var pid: pid_t = 0
            AXUIElementGetPid(element, &pid)
            Unmanaged<WorkAreaKeeper>.fromOpaque(refcon).takeUnretainedValue().schedule(element, pid: pid)
        }
        guard AXObserverCreate(pid, callback, &made) == .success, let obs = made else { return nil }
        let app = AXUIElementCreateApplication(pid), me = Unmanaged.passUnretained(self).toOpaque()
        var any = false
        for n in [kAXWindowCreatedNotification, kAXWindowMovedNotification, kAXWindowResizedNotification] {
            if AXObserverAddNotification(obs, app, n as CFString, me) == .success { any = true }
        }
        guard any else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        return obs
    }

    private static func windows(of pid: pid_t) -> [AXUIElement] {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value) == .success
        else { return [] }
        return value as? [AXUIElement] ?? []
    }

    /// No Accessibility call here: a change only re-arms the window's settle timer.
    private func schedule(_ window: AXUIElement, pid: pid_t) {
        guard isActive else { return }
        let key = Key(element: window)
        pending[key]?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isActive else { return }
            self.pending[key] = nil
            // A drag or a resize in progress: look again once the button is up.
            if NSEvent.pressedMouseButtons != 0 { return self.schedule(window, pid: pid) }
            guard let bar = DockController.shared.currentBarFrame(), let geometry = Self.geometry(barAppKit: bar) else { return }
            Self.queue.async { self.settle(window, key: key, geometry: geometry) }
        }
        pending[key] = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
    }

    // MARK: - Settling

    /// On the queue, which alone touches `memory`.
    private func settle(_ window: AXUIElement, key: Key, geometry: (visible: CGRect, bar: CGRect)) {
        guard Self.string(window, kAXSubroleAttribute) == (kAXStandardWindowSubrole as String),
              Self.bool(window, "AXFullScreen") != true, Self.bool(window, kAXMinimizedAttribute) != true,
              let frame = Self.frame(of: window) else { return }
        var mem = memory[key] ?? Memory()
        defer { memory[key] = mem }
        guard let target = mem.target(for: frame, visible: geometry.visible, bar: geometry.bar,
                                      now: ProcessInfo.processInfo.systemUptime) else { return }
        if target.size != frame.size { Self.set(window, size: target.size) }
        Self.set(window, origin: target.origin)
        mem.looked = Self.frame(of: window) ?? target
    }

    /// The bar's screen's visible frame and the bar, in Accessibility coordinates (top-left origin).
    private static func geometry(barAppKit: NSRect) -> (visible: CGRect, bar: CGRect)? {
        guard let primary = NSScreen.screens.first else { return nil }
        let screen = NSScreen.screens.first { $0.frame.intersects(barAppKit) } ?? primary
        let h = primary.frame.height
        func ax(_ r: NSRect) -> CGRect { CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height) }
        var visible = WorkArea.visible(of: screen)
        // The Amiga screen bar holds the top edge as a second bar.
        if let top = AmigaScreenBarController.reservedFrame(on: screen) { visible.size.height = top.minY - visible.minY }
        return (ax(visible), ax(barAppKit))
    }

    // MARK: - Accessibility

    static func frame(of window: AXUIElement) -> CGRect? {
        var p: AnyObject?, s: AnyObject?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &p) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &s) == .success else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &origin)
        AXValueGetValue(s as! AXValue, .cgSize, &size)
        return CGRect(origin: origin, size: size)
    }

    static func set(_ window: AXUIElement, origin: CGPoint) {
        var o = origin
        if let v = AXValueCreate(.cgPoint, &o) { AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, v) }
    }

    static func set(_ window: AXUIElement, size: CGSize) {
        var s = size
        if let v = AXValueCreate(.cgSize, &s) { AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, v) }
    }

    private static func string(_ e: AXUIElement, _ attr: String) -> String? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, attr as CFString, &v) == .success ? v as? String : nil
    }

    private static func bool(_ e: AXUIElement, _ attr: String) -> Bool? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, attr as CFString, &v) == .success ? (v as? Bool) : nil
    }
}

/// The geometry, in Accessibility coordinates (y down).
enum WorkArea {
    /// The screen's visible frame (AppKit coordinates), up to the usable top edge while RetroMac
    /// hides the Mac menu bar: a running app's `visibleFrame` can go on leaving the bar's strip out
    /// after it went, and a maximised window then ended below an empty one (Audit 52).
    static func visible(of screen: NSScreen) -> NSRect {
        let v = screen.visibleFrame
        guard AppSettings.shared.hideMenuBar else { return v }
        let full = upToTop(visible: v, screen: screen.frame, notch: screen.safeAreaInsets.top)
        // macOS did not hide it after all, or the user shows it: windows stay below it.
        return full == v || ThemeManager.menuBarWindowHeight(on: screen) == nil ? full : v
    }

    /// Where windows may begin, a title bar of ours above them included: under the Mac's menu bar
    /// and under the Workbench's screen bar.
    static func topEdge(of screen: NSScreen) -> CGFloat {
        min(visible(of: screen).maxY, AmigaScreenBarController.reservedFrame(on: screen)?.minY ?? .infinity)
    }

    /// What a maximised window of RetroMac's own fills: everything but the theme's bars.
    static func maximized(on screen: NSScreen) -> NSRect {
        var area = visible(of: screen)
        area.size.height = topEdge(of: screen) - area.minY
        guard let bar = DockController.shared.currentBarFrame(), bar.intersects(screen.frame) else { return area }
        return usable(visible: area, bar: bar)
    }

    /// The camera housing stays out: what could be clicked there would lie under it or the menu
    /// bar that slides in.
    static func upToTop(visible: NSRect, screen: NSRect, notch: CGFloat) -> NSRect {
        var r = visible
        r.size.height = max(visible.maxY, screen.maxY - notch) - visible.minY
        return r
    }

    /// The strip beside the camera housing over `visible`, which RetroMac's own window can fill
    /// with its title's colour; 0 without a housing or with the Mac menu bar there.
    static func notchStrip(above visible: NSRect, on screen: NSScreen) -> CGFloat {
        let notch = screen.safeAreaInsets.top
        guard AppSettings.shared.hideMenuBar, notch > 0, visible.maxY >= screen.frame.maxY - notch - 0.5,
              ThemeManager.menuBarWindowHeight(on: screen) == nil else { return 0 }
        return screen.frame.maxY - visible.maxY
    }

    /// The visible frame minus the band of the bar, on the side the bar sits on.
    static func usable(visible: CGRect, bar: CGRect) -> CGRect {
        var r = visible
        if bar.width >= bar.height {
            if bar.midY > visible.midY { r.size.height = max(0, bar.minY - r.minY) }
            else { let top = max(r.minY, bar.maxY); r.size.height -= top - r.minY; r.origin.y = top }
        } else {
            if bar.midX > visible.midX { r.size.width = max(0, bar.minX - r.minX) }
            else { let left = max(r.minX, bar.maxX); r.size.width -= left - r.minX; r.origin.x = left }
        }
        return r
    }

    /// Where a window overlapping the bar should go: moved just clear of it, or shrunk to the work
    /// area where it is too big to fit. Nil when it does not overlap the bar.
    static func adjusted(frame: CGRect, visible: CGRect, bar: CGRect) -> CGRect? {
        // Over the bar, or reaching above the top of the work area (under a bar there).
        guard frame.intersects(bar) || frame.minY < visible.minY - 0.5, visible.intersects(frame) else { return nil }
        let area = usable(visible: visible, bar: bar)
        guard area.width >= 200, area.height >= 150 else { return nil }
        var f = frame
        f.size.width = min(f.width, area.width)
        f.size.height = min(f.height, area.height)
        f.origin.x = min(max(f.minX, area.minX), area.maxX - f.width)
        f.origin.y = min(max(f.minY, area.minY), area.maxY - f.height)
        return f == frame ? nil : f
    }
}
