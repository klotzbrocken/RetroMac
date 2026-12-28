import AppKit
import SkyLightBridge
import ApplicationServices

extension Notification.Name {
    static let minimizedWindowsChanged = Notification.Name("minimizedWindowsChanged")
    static let windowsChanged = Notification.Name("windowsChanged")
}

/// Tracks the top-level windows of regular apps via the Accessibility API. Two published lists:
/// `entries` (minimized windows only — back-compat: the dock surfaces a tile for non-pinned
/// apps that have minimized windows) and `allWindows` (every top-level window, with focus +
/// minimized state — used by the Win98/XP taskbar's per-window task buttons). Poll-based (1.5s);
/// the AX scan runs on a background queue, only the published lists are touched on main.
///
/// Without Accessibility it does not go dark: it publishes one entry per running app from
/// NSWorkspace instead, with "hidden" standing in for "minimized". The taskbar then shows
/// programs rather than windows, and says so (`isLimited`), instead of showing nothing and
/// putting up the system prompt at every start. The moment the permission arrives, the next
/// poll switches to windows on its own.
/// QA, for pictures of a theme: RETROMAC_ONLY_APPS="bundle.id,bundle.id" lets the docks and
/// taskbars see only those running apps, so a screenshot shows none of the user's own windows.
/// Unset (always, outside a screenshot run) it lets everything through.
enum ShowcaseFilter {
    static let only: Set<String>? = ProcessInfo.processInfo.environment["RETROMAC_ONLY_APPS"]
        .map { Set($0.split(separator: ",").map(String.init)) }
    static func allows(_ app: NSRunningApplication) -> Bool {
        guard let only else { return true }
        return app.bundleIdentifier.map(only.contains) ?? false
    }
}

final class MinimizedWindowTracker {

    static let shared = MinimizedWindowTracker()

    struct Entry {
        let pid: pid_t
        let bundleID: String
        let title: String
        let window: AXUIElement
        var isMinimized: Bool = false
        var isFocused: Bool = false
        /// True for the no-permission stand-in: the entry is the application, not one of its
        /// windows, and `window` is only the app element (never queried).
        var isAppLevel: Bool = false
        /// The window's id, read with the window on the tracker's queue: asking the app on the
        /// main thread waited while the app was busy bringing a window back (Lastenheft 58).
        var wid: CGWindowID = 0
    }

    /// Whether the tracker is running on the app-level fallback because Accessibility is not
    /// granted. The dock reads this to show the hint in the taskbar.
    var isLimited: Bool { testWindows == nil && !AXIsProcessTrusted() }
    /// Set by tests: these windows, and no look at the Mac's own.
    private var testWindows: [Entry]?
    #if DEBUG
    func useForTesting(_ windows: [Entry]?) { testWindows = windows; allWindows = windows ?? []; testLog = [] }
    /// What was asked of the made-up windows, which no program gets to hear.
    private(set) var testLog: [String] = []
    #endif
    /// The list's entry for a window, with its id as the tracker's own queue read it.
    func entry(for window: AXUIElement) -> Entry? { allWindows.first { CFEqual($0.window, window) } }

    /// Whether the entry's window is still that program's: the list is up to a second behind, and
    /// the window server knows without asking the program. Minimised windows count.
    func isAlive(_ e: Entry) -> Bool {
        guard testWindows == nil, e.wid != 0 else { return true }
        let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], e.wid) as? [[String: Any]])?.first
        return info?[kCGWindowOwnerPID as String] as? pid_t == e.pid
    }

    private(set) var entries: [Entry] = []      // minimized windows only (back-compat)
    /// When each minimized window was first seen minimized, for the dock click that brings back
    /// only the last one. shortcut: a scan sees two windows minimized between two scans as one
    /// moment (the later one in the app's window list wins); `minimize` stamps its own at once.
    private var minimizedAt: [WindowKey: Date] = [:]
    struct WindowKey: Hashable {
        let window: AXUIElement
        static func == (a: WindowKey, b: WindowKey) -> Bool { CFEqual(a.window, b.window) }
        func hash(into h: inout Hasher) { h.combine(CFHash(window)) }
    }
    private(set) var allWindows: [Entry] = []   // every top-level window (task buttons)
    private var timer: Timer?
    private var scanInProgress = false   // don't pile up scans if an app responds slowly
    private var scanGeneration = 0       // stop()/new scans invalidate stale in-flight results
    /// Serial queue for the (potentially slow) Accessibility scan so the main thread never blocks.
    private let scanQueue = DispatchQueue(label: "com.retromac.minimized-tracker")
    /// The windows' own events, per app: a scan follows them, and the timer only checks every
    /// few seconds for one that was missed. Without Accessibility there are none; the timer scans.
    private var axObservers: [pid_t: AXObserver] = [:]
    private var workspaceTokens: [NSObjectProtocol] = []
    private var lastScan = Date.distantPast
    private var scanQueued = false
    static let safetyScan: TimeInterval = 5

    func start() {
        guard timer == nil else { return }
        // No system prompt here. Accessibility is asked for in the Setup Assistant and under
        // Settings ▸ General; until then the taskbar runs in its app-level mode and shows a hint,
        // which is a better answer than a permission dialog at every launch.
        SystemBridge.shared.ensureAccessibility()   // reconcile the cached capability for Health Check
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self, !AppDelegate.screensAway else { return }
            if !AXIsProcessTrusted() || Date().timeIntervalSince(self.lastScan) >= Self.safetyScan { self.poll() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        let nc = NSWorkspace.shared.notificationCenter
        workspaceTokens = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification,
                           NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didHideApplicationNotification,
                           NSWorkspace.didUnhideApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification].map { name in
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self else { return }
                if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                    if name == NSWorkspace.didTerminateApplicationNotification { self.unobserve(app.processIdentifier) }
                    else { self.observe(app) }
                }
                self.refreshSoon()
            }
        }
        NSWorkspace.shared.runningApplications.forEach(observe)
        poll()
    }

    /// The events that change what the taskbars and docks show: a window opened, closed,
    /// minimised, restored, renamed or given the keyboard.
    private func observe(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard app.activationPolicy == .regular, pid != getpid(), axObservers[pid] == nil, AXIsProcessTrusted() else { return }
        var observer: AXObserver?
        guard AXObserverCreate(pid, { _, _, _, _ in MinimizedWindowTracker.shared.refreshSoon() }, &observer) == .success,
              let observer else { return }
        let element = AXUIElementCreateApplication(pid)
        // An app still starting refuses (.cannotComplete): not kept, so its activation tries again.
        guard AXObserverAddNotification(observer, element, kAXWindowCreatedNotification as CFString, nil) == .success else { return }
        for name in [kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
                     kAXTitleChangedNotification, kAXFocusedWindowChangedNotification] {
            AXObserverAddNotification(observer, element, name as CFString, nil)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        axObservers[pid] = observer
    }

    private func unobserve(_ pid: pid_t) {
        guard let observer = axObservers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }

    func stop() {
        timer?.invalidate(); timer = nil
        workspaceTokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver); workspaceTokens = []
        for pid in Array(axObservers.keys) { unobserve(pid) }
        scanGeneration += 1          // invalidate any in-flight scan so it can't republish entries
        scanInProgress = false
        let had = !entries.isEmpty || !allWindows.isEmpty
        entries = []; allWindows = []
        if had { notify() }
    }

    /// Restore every minimized window of the given app (dock-tile click). In app-level mode
    /// the app is hidden rather than its windows minimized, so it is unhidden.
    func restoreWindows(for bundleID: String) {
        let wins = entries.filter { $0.bundleID == bundleID }
        guard !wins.isEmpty else { return }
        for e in wins {
            if e.isAppLevel {
                NSRunningApplication(processIdentifier: e.pid)?.unhide()
            } else {
                AXUIElementSetAttributeValue(e.window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.poll() }
    }

    /// A click on the app's dock tile, as the 2009 HIG has it: with one of its windows still open
    /// nothing is unminimized (the app just comes forward), otherwise only the window minimized
    /// last comes back, and the others stay in the dock until they are picked one by one.
    func restoreForDockClick(bundleID: String) {
        guard let e = Self.windowToRestore(allWindows.filter { $0.bundleID == bundleID }, minimizedAt: minimizedAt) else { return }
        if e.isAppLevel { NSRunningApplication(processIdentifier: e.pid)?.unhide() }
        else { MinimizeZoom.shared.restore(e.window, bundleID: e.bundleID) { TitleBarOverlayController.axQueue(e.pid).async { AXUIElementSetAttributeValue(e.window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) } } }
        refreshSoon()
    }

    /// The window a dock click brings back, out of one app's windows: none while one is open,
    /// else the one minimized last (the last in the list when no time is known).
    static func windowToRestore(_ windows: [Entry], minimizedAt: [WindowKey: Date]) -> Entry? {
        if windows.contains(where: { !$0.isMinimized }) { return nil }
        let minimized = windows.filter(\.isMinimized)
        return minimized.enumerated().max { a, b in
            let ta = minimizedAt[WindowKey(window: a.element.window)] ?? .distantPast
            let tb = minimizedAt[WindowKey(window: b.element.window)] ?? .distantPast
            return ta != tb ? ta < tb : a.offset < b.offset
        }?.element
    }

    /// Bring a specific window to the front (de-minimize, make main, raise, activate the app).
    func activate(_ e: Entry) {
        #if DEBUG
        if testWindows != nil { testLog.append("activate \(e.wid)"); return }
        #endif
        if MinimizeZoom.shared.clickedInFlight(e.wid) { return }
        let app = NSRunningApplication(processIdentifier: e.pid)
        if e.isAppLevel {
            app?.unhide()
            // Opened the way the Dock does: a program whose last window was closed answers
            // with a new one (the reopen event); activating it alone shows nothing.
            if let url = app?.bundleURL { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
        } else {
            // Everything that waits on the app, up to most of a second while it plays its own way
            // back, on its Accessibility queue, so the main thread keeps the genie moving and the
            // dock answering; a later click elsewhere wins over a late answer.
            let queue = TitleBarOverlayController.axQueue(e.pid), turn = AppLauncher.newActivation()
            if e.isMinimized { MinimizeZoom.shared.restore(e.window, bundleID: e.bundleID) { queue.async { AXUIElementSetAttributeValue(e.window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) } } }
            queue.async { [weak self] in
                guard AppLauncher.isLatest(turn) else { return }
                AXUIElementSetAttributeValue(e.window, kAXMainAttribute as CFString, kCFBooleanTrue)
                AXUIElementPerformAction(e.window, kAXRaiseAction as CFString)
                // The app to the front through Accessibility as well: on macOS 27.3 the window
                // server's front-process call below reports success and changes nothing.
                AXUIElementSetAttributeValue(AXUIElementCreateApplication(e.pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
                // Since macOS 14 an app that is not active itself (a click on the taskbar does not
                // activate RetroMac) has its activate requests ignored: the window came up inside its
                // app, behind the front app's. The window server brings it to the front instead.
                var wid: CGWindowID = 0
                let got = axUIElementGetWindow?(e.window, &wid)
                let focused = got == .success && wid != 0 && skb_focus_window(e.pid, wid)
                DispatchQueue.main.async {
                    if !focused {
                        // Left on purpose: this fallback is what macOS 14+ ignores, and when it is
                        // taken the window stays behind the front app.
                        print("[Taskbar] window id not resolved (\(got.map { String($0.rawValue) } ?? "no symbol"), trusted=\(AXIsProcessTrusted())) — falling back to activate")
                        app?.activate(options: [.activateIgnoringOtherApps])
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.poll() }
                }
            }
            return
        }
        app?.activate(options: [.activateIgnoringOtherApps])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.poll() }
    }

    /// Minimize a specific window (clicking the active window's task button). Without
    /// Accessibility the whole app is hidden, which is the nearest thing the system allows.
    /// Closes the window with its own close button, so its program asks about unsaved work
    /// (Lastenheft 38, the preview card's close box).
    func close(_ e: Entry) {
        #if DEBUG
        if testWindows != nil { testLog.append("close \(e.wid)"); return }
        #endif
        guard !e.isAppLevel else { return }
        TaskButtonMenu.press(e.window, kAXCloseButtonAttribute)
        refreshSoon()
    }

    /// A window clicked again on its way: the other way, now that it has landed.
    func turnBack(_ wid: CGWindowID, minimize: Bool) {
        guard var e = allWindows.first(where: { $0.wid == wid }) else { return }
        e.isMinimized = !minimize   // as it is now, which the last scan may not know yet
        if minimize { self.minimize(e) } else { activate(e) }
    }

    func minimize(_ e: Entry) {
        #if DEBUG
        if testWindows != nil { testLog.append("minimize \(e.wid)"); return }
        #endif
        if MinimizeZoom.shared.clickedInFlight(e.wid) { return }
        if e.isAppLevel {
            NSRunningApplication(processIdentifier: e.pid)?.hide()
        } else if !TitleBarOverlayController.shared.minimizeThroughBar(e.window) {
            AXUIElementSetAttributeValue(e.window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
        }
        minimizedAt[WindowKey(window: e.window)] = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.poll() }
    }

    /// A theme switch ends on the bare desktop: every program's windows on this Space go into the
    /// new theme's dock or taskbar, and RetroMac's own with them. Nothing is closed and nothing
    /// quits; what the user has hidden stays hidden, and a full-screen window stays on its own
    /// Space. Without Accessibility the programs are hidden instead, as `minimize` does, and so
    /// is a program with a window that cannot be minimised.
    ///
    /// The switch may restart the Mac's Dock and the Finder (the system tweaks, the Dock's edge),
    /// and with its Dock macOS brings every minimised window back: it is looked after until
    /// nothing returns any more (`DesktopClearing`), and the dark waits for that.
    func clearDesktop() {
        #if DEBUG
        if let testWindows { testLog += testWindows.filter { !$0.isMinimized }.map { "minimize \($0.wid)" }; return }
        #endif
        guard NSClassFromString("XCTestCase") == nil, ThemeSpaces.shared.showsThemeHere else { return }
        // What Show Desktop had put away comes back with the switch, so its windows go with the others.
        let returning = DockView.showDesktopHidden
        DockView.restoreShowDesktop()
        clearing = DesktopClearing(started: Date())
        clearGeneration += 1
        putAway(returning: returning) { _ in }
        keepClear(clearGeneration)
    }

    private var clearing: DesktopClearing?
    private var clearGeneration = 0
    /// The desktop is still being cleared after a switch.
    var isClearing: Bool { clearing.map { !$0.done } ?? false }

    /// The Mac's Dock or the Finder was restarted (by SystemBridge, whoever asked).
    func shellRestarted(_ bundleID: String) {
        guard var c = clearing, Date().timeIntervalSince(c.started) < DesktopClearing.watch else { return }
        let resting = c.done
        c.restart(bundleID)
        clearing = c
        if resting { clearGeneration += 1; keepClear(clearGeneration) }
    }

    private func keepClear(_ generation: Int) {
        // First whatever restarts the Dock has run: both queues are serial.
        SystemTweaksAdapter.whenIdle { DockController.whenPrefsIdle { DispatchQueue.main.async { [weak self] in
            guard let self, generation == self.clearGeneration, self.clearing != nil else { return }
            // Turned off meanwhile: the Dock's restart is the way back, the windows stay.
            guard AppSettings.shared.dockEnabled else { self.clearing = nil; return }
            // The new dock stands and the TV has its new frame (0.3 s after the switch) by then.
            let own = Date().timeIntervalSince(self.clearing!.started) > 0.45 ? self.putOwnAway() : []
            self.putAway { found in
                guard generation == self.clearGeneration, self.clearing != nil else { return }
                let up = self.clearing!.restarted.allSatisfy {
                    NSRunningApplication.runningApplications(withBundleIdentifier: $0).contains { $0.isFinishedLaunching }
                }
                self.clearing!.look(found: found + own, shellUp: up, at: Date())
                if self.clearing!.done { self.refreshSoon(); return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.keepClear(generation) }
            }
        } } }
    }

    /// Minimises the other programs' open windows; `then` hears which were open, after a second at
    /// the latest, as an app that does not answer must not hold the switch.
    private func putAway(returning: [NSRunningApplication] = [], then: @escaping ([CGWindowID]) -> Void) {
        let group = DispatchGroup(), lock = NSLock()
        var found: [CGWindowID] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular
            && app.processIdentifier != getpid() && (!app.isHidden || returning.contains(app)) {
            guard AXIsProcessTrusted() else { _ = app.hide(); continue }
            let pid = app.processIdentifier
            TitleBarOverlayController.axQueue(pid).async(group: group) {
                func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
                    var v: CFTypeRef?
                    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
                }
                let windows = (value(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement] ?? [])
                    .filter { value($0, kAXRoleAttribute) as? String == kAXWindowRole }
                let full = windows.filter { value($0, "AXFullScreen") as? Bool == true }
                for w in windows where !full.contains(w) && value(w, kAXMinimizedAttribute) as? Bool == false {
                    // One that cannot be minimised (Preview's Open dialog, which looks like a Finder
                    // window) goes with its program, unless that is full screen on another Space.
                    var can: DarwinBoolean = false
                    if AXUIElementIsAttributeSettable(w, kAXMinimizedAttribute as CFString, &can) == .success, !can.boolValue {
                        if full.isEmpty { DispatchQueue.main.async { _ = app.hide() } }
                    } else {
                        AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
                    }
                    var wid: CGWindowID = 0
                    _ = axUIElementGetWindow?(w, &wid)
                    lock.lock(); found.append(wid); lock.unlock()
                }
            }
        }
        var waiting = true
        let finish = {
            guard waiting else { return }
            waiting = false
            lock.lock(); let all = found; lock.unlock()
            then(all)
        }
        group.notify(queue: .main, execute: finish)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: finish)
        refreshSoon()
    }

    /// RetroMac's own: the player and the tools into their buttons, the Finder's and the rest into
    /// a window tile where the dock has them, else as their yellow button does. Only windows that
    /// can be minimised: the Setup Assistant and dialogs stay.
    private func putOwnAway() -> [CGWindowID] {
        PanelTask.minimizeAll()
        var gone: [CGWindowID] = []
        for w in NSApp.windows where w.isVisible && !w.isMiniaturized && w.level == .normal && w.styleMask.contains(.miniaturizable)
            && !w.styleMask.contains(.fullScreen) && w.attachedSheet == nil && w !== NSApp.modalWindow && !PanelTask.holds(w) {
            let wid = CGWindowID(max(0, w.windowNumber))
            guard clearing?.asked.contains(wid) == false else { continue }
            gone.append(wid)
            if let t = ExplorerController.tasks.first(where: { $0.window === w }) { t.minimize() }
            else if !MinimizeZoom.shared.minimizeOwn(w, bundleID: w is FinderPanel ? "com.apple.finder" : Bundle.main.bundleIdentifier ?? "") { w.miniaturize(nil) }
        }
        return gone
    }

    private func poll() {
        guard AXIsProcessTrusted() else { pollAppLevel(); return }
        guard !scanInProgress else { return }   // a scan is still running — don't queue another
        scanInProgress = true
        lastScan = Date()
        scanGeneration += 1
        let gen = scanGeneration
        // Snapshot running apps + frontmost pid on main; do the AX queries off-main.
        let ownBundleID = Bundle.main.bundleIdentifier ?? ""
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1
        let apps: [(pid_t, String, String?)] = RegularApps.all
            .filter { $0.bundleID != ownBundleID }
            .map { ($0.pid, $0.bundleID, $0.name) }
        scanQueue.async { [weak self] in
            guard let self = self else { return }
            var all: [Entry] = []
            for (pid, bid, localName) in apps {
                let axApp = AXUIElementCreateApplication(pid)
                var winsRef: CFTypeRef?
                guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &winsRef) == .success,
                      let wins = winsRef as? [AXUIElement] else { continue }
                // Focused window of the frontmost app (for the "active" task button).
                var focused: AXUIElement?
                if pid == frontPID {
                    var fRef: CFTypeRef?
                    if AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &fRef) == .success,
                       let f = fRef, CFGetTypeID(f) == AXUIElementGetTypeID() {
                        focused = (f as! AXUIElement)
                    }
                }
                for w in wins {
                    // Skip non-window roles (sheets/popovers sometimes appear here).
                    var roleRef: CFTypeRef?
                    AXUIElementCopyAttributeValue(w, kAXRoleAttribute as CFString, &roleRef)
                    if let role = roleRef as? String, role != (kAXWindowRole as String) { continue }
                    var minRef: CFTypeRef?
                    AXUIElementCopyAttributeValue(w, kAXMinimizedAttribute as CFString, &minRef)
                    let isMin = (minRef as? Bool) == true
                    var titleRef: CFTypeRef?
                    AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &titleRef)
                    let title = (titleRef as? String).flatMap { $0.isEmpty ? nil : $0 } ?? localName ?? bid
                    // A minimized window is never "active" (kAXFocusedWindow can still point at
                    // it), otherwise its task button would re-minimize instead of restoring.
                    let isFocused = !isMin && (focused.map { CFEqual($0, w) } ?? false)
                    var wid: CGWindowID = 0
                    _ = axUIElementGetWindow?(w, &wid)
                    all.append(Entry(pid: pid, bundleID: bid, title: title, window: w,
                                     isMinimized: isMin, isFocused: isFocused, wid: wid))
                }
            }
            let minimized = all.filter { $0.isMinimized }
            DispatchQueue.main.async {
                // Check generation FIRST: a stale scan must not clear a newer scan's in-progress
                // flag (that would let a third scan start while the newer one is still running).
                guard gen == self.scanGeneration else { return }   // superseded by stop()/newer scan
                self.scanInProgress = false
                func sig(_ list: [Entry]) -> [String] {
                    list.map { "\($0.bundleID)|\($0.title)|\($0.isMinimized ? 1 : 0)|\($0.isFocused ? 1 : 0)" }
                }
                let changed = sig(all) != sig(self.allWindows)
                self.allWindows = all
                self.entries = minimized
                self.stampMinimized(minimized)
                if changed { self.notify() }
            }
        }
    }

    /// The programs with a document window: layer 0 and larger than a toolbar sliver.
    static func pidsWithWindows(_ info: [[String: Any]]) -> Set<pid_t> {
        Set(info.compactMap { w -> pid_t? in
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let d = w[kCGWindowBounds as String] as? NSDictionary,
                  let b = CGRect(dictionaryRepresentation: d), b.width >= 50, b.height >= 50 else { return nil }
            return w[kCGWindowOwnerPID as String] as? pid_t
        })
    }

    /// The no-permission scan: every regular app as one entry, on main, no Accessibility call.
    /// A hidden app is published as "minimized" so the dock's restore path and the taskbar's
    /// inactive button both do the right thing with it.
    private func pollAppLevel() {
        let ownBundleID = Bundle.main.bundleIdentifier ?? ""
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1
        // A Mac program keeps running after its last window closes; a taskbar button for it would
        // stand there for good. The window list tells which programs have a window (minimised and
        // on other Spaces included) without Accessibility. A hidden program keeps its button.
        let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let withWindows = Self.pidsWithWindows(info)
        let all: [Entry] = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && ShowcaseFilter.allows($0) && ($0.isHidden || withWindows.contains($0.processIdentifier)) }
            .compactMap { app in
                guard let bid = app.bundleIdentifier, bid != ownBundleID else { return nil }
                let hidden = app.isHidden
                return Entry(pid: app.processIdentifier, bundleID: bid,
                             title: app.localizedName ?? bid,
                             window: AXUIElementCreateApplication(app.processIdentifier),
                             isMinimized: hidden,
                             isFocused: !hidden && app.processIdentifier == frontPID,
                             isAppLevel: true)
            }
        func sig(_ list: [Entry]) -> [String] {
            list.map { "\($0.bundleID)|\($0.title)|\($0.isMinimized ? 1 : 0)|\($0.isFocused ? 1 : 0)|\($0.isAppLevel ? 1 : 0)" }
        }
        let changed = sig(all) != sig(allWindows)
        allWindows = all
        entries = all.filter { $0.isMinimized }
        stampMinimized(entries)
        if changed { notify() }
    }

    /// A window was just minimised or restored somewhere: look again shortly rather than at the
    /// next poll (the NeXT miniwindows show up with it).
    /// Events come in bursts (a title that keeps changing, a window opening several): one scan
    /// for all of them, and never more than one a second.
    func refreshSoon() {
        guard !scanQueued else { return }
        scanQueued = true
        let wait = max(0.3, 1 - Date().timeIntervalSince(lastScan))
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            self.scanQueued = false
            guard self.timer != nil, !AppDelegate.screensAway else { return }
            self.poll()
        }
    }

    /// Notes when a window was first seen minimized and forgets the ones that came back.
    private func stampMinimized(_ minimized: [Entry]) {
        let now = Date()
        var kept: [WindowKey: Date] = [:]
        for (i, e) in minimized.enumerated() {
            let key = WindowKey(window: e.window)
            kept[key] = minimizedAt[key] ?? now.addingTimeInterval(Double(i) * 1e-6)   // list order within one poll
        }
        minimizedAt = kept
    }

    private func notify() {
        NotificationCenter.default.post(name: .minimizedWindowsChanged, object: nil)
        NotificationCenter.default.post(name: .windowsChanged, object: nil)
    }
}

/// When a desktop cleared by a theme switch stays clear: two looks in a row that found nothing
/// new, with the Dock and the Finder up again for a moment if the switch restarted them.
struct DesktopClearing {
    /// The longest the clearing may take (the dark waits less, `SplashController.darkest`), and how long a late restart still counts.
    static let limit: TimeInterval = 6, watch: TimeInterval = 10
    let started: Date
    private(set) var restarted: Set<String> = []
    /// The windows asked to go since the last restart: one that refuses is not waited for.
    private(set) var asked: Set<CGWindowID> = []
    private(set) var done = false
    private var quiet = 0, upSince: Date?

    init(started: Date) { self.started = started }

    mutating func restart(_ bundleID: String) {
        restarted.insert(bundleID); asked = []; quiet = 0; upSince = nil; done = false
    }

    mutating func look(found: [CGWindowID], shellUp: Bool, at now: Date) {
        let new = !asked.isSuperset(of: found)
        asked.formUnion(found)
        if !shellUp { upSince = nil } else if upSince == nil { upSince = now }
        let settled = restarted.isEmpty || upSince.map { now.timeIntervalSince($0) >= 0.6 } ?? false
        quiet = new || !settled || now.timeIntervalSince(started) < 0.5 ? 0 : quiet + 1
        done = quiet >= (restarted.isEmpty ? 1 : 2) || now.timeIntervalSince(started) >= Self.limit
    }
}
