import AppKit
import ApplicationServices
import SkyLightBridge

/// "Window borders in theme style" — draws an authentic theme-coloured edge around EVERY real
/// window (JankyBorders technique), keeping the z-order correct.
///
/// Each border is our OWN WindowServer window (`SkyLightBridge`), inserted directly above its
/// target at the target's level, so a buried window's border correctly sits behind whatever
/// covers it. Candidate windows come from the public `CGWindowListCopyWindowInfo`; the server-side
/// filter (`skb_filter_windows` → `window_suitable`) keeps only real top-level document/modal
/// windows, so menus, tooltips, sheets and minimized windows never get a border. Live move/resize
/// come from SkyLight connection events (zero-lag), with a slow safety-net poll.
final class WindowBorderController {

    static let shared = WindowBorderController()
    private init() {}

    private final class SkyBorder {
        let wid: UInt32
        let ctx: CGContext
        var size: CGSize
        var level: Int32 = 0
        var origin: CGPoint = CGPoint(x: -99999, y: -99999)
        var onSpace: Bool = false   // did SLSMoveWindowsToManagedSpace succeed? retry until it does
        var hidpi: Bool             // backing scale of the display this border was created for
        var barAbove: CGFloat = 0   // the title bar this frame goes round, 0 when the window has none
        var pid: pid_t = 0
        var isFront = false         // drawn in the front window's colours (styles that have them)
        init(wid: UInt32, ctx: CGContext, size: CGSize, hidpi: Bool) {
            self.wid = wid; self.ctx = ctx; self.size = size; self.hidpi = hidpi
        }
    }

    private var running = false
    private var borders: [CGWindowID: SkyBorder] = [:]
    private var currentStyle: WindowBorderStyle = .none
    private var currentKey = "default"
    /// The window in front, from the title-bar overlay (which tracks it). Only a style with a
    /// front colouring (`frontStyle`) cares.
    private var frontTarget: CGWindowID = 0
    private var wsTokens: [NSObjectProtocol] = []
    private var syncTimer: Timer?
    private var didRegisterEvents = false
    /// Per-app Accessibility observers for window (de)miniaturize. WindowServer has no reliable
    /// minimize event and during the genie the window still reports full on-screen bounds, so the
    /// border would linger over the animation. AX fires the instant minimize begins → drop it then.
    private var axObservers: [pid_t: AXObserver] = [:]

    /// Backing scale of the display a window sits on. `windowBounds` are Quartz global coords
    /// (top-left origin, y-down); convert each NSScreen into that space and pick the one with the
    /// largest overlap, so borders on a non-Retina display don't inherit the main display's 2x
    /// (and vice-versa). Recomputed per window and on every move so a drag across displays retiles.
    private func isHiDPI(for windowBounds: CGRect) -> Bool {
        guard let primary = NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.main else { return true }
        let primaryTop = primary.frame.maxY
        var best: NSScreen?
        var bestArea: CGFloat = 0
        for s in NSScreen.screens {
            let f = s.frame
            let quartz = CGRect(x: f.minX, y: primaryTop - f.maxY, width: f.width, height: f.height)
            let inter = quartz.intersection(windowBounds)
            let area = inter.isNull ? 0 : inter.width * inter.height
            if area > bestArea { bestArea = area; best = s }
        }
        return ((best ?? NSScreen.main)?.backingScaleFactor ?? 2) >= 2
    }

    // MARK: - Lifecycle

    func update() {
        TitleBarOverlayController.shared.update()   // same triggers: setting, theme, dock on/off
        let want = AppSettings.shared.themeWindowBorders
            && AppSettings.shared.dockEnabled
            && !AppSettings.shared.dockOnly
            && !ThemeSpaces.shared.heldBack   // a Space without the theme
            && Self.skyLightAvailable
        if want { start() } else { stop() }
    }

    /// The private WindowServer functions the borders and title bars stand on. A macOS update
    /// that removes one switches both off, said once in the log, instead of half-working.
    static let skyLightAvailable: Bool = {
        let ok = skb_available() && PrivateWindowAPI.eventsAvailable
        if !ok { NSLog("[Windows] SkyLight functions missing on this macOS: window borders and title bars stay off") }
        return ok
    }()

    private func start() {
        currentKey = RetroFrameTheme.key()
        currentStyle = Self.style(for: RetroFrameTheme.key(),
                                  colors: ThemeManager.shared.activeTheme?.config.chromeColors,
                                  radius: Self.windowCornerRadius())
        guard !running else { restyle(); return }
        running = true
        registerServerEvents()
        setupMinimizeObservers()
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification] {
            wsTokens.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                // A newly launched OR (re)activated app gets its minimize observer — activation
                // is also the retry path for an app whose registration failed while it was launching.
                if name == NSWorkspace.didLaunchApplicationNotification || name == NSWorkspace.didActivateApplicationNotification,
                   let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                    self?.addMinimizeObserver(pid: app.processIdentifier)
                }
                // A quit app's observer and its run-loop source go with it; kept, one more of
                // each stayed behind for every app launched and quit during the session.
                if name == NSWorkspace.didTerminateApplicationNotification,
                   let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                    self?.removeMinimizeObserver(pid: app.processIdentifier)
                }
                WindowInventory.invalidate()   // a Space switch or a launch changes the list wholesale
                self?.sync()
            })
        }
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.sync() }   // safety net; events do the work
        t.tolerance = 0.3   // lets macOS bundle the wake-ups with others
        RunLoop.main.add(t, forMode: .common)
        syncTimer = t
        sync()
    }

    private func stop() {
        running = false
        syncTimer?.invalidate(); syncTimer = nil
        let nc = NSWorkspace.shared.notificationCenter
        wsTokens.forEach { nc.removeObserver($0) }
        wsTokens.removeAll()
        releaseObserversIfIdle()
        for b in borders.values { skb_destroy(b.wid) }
        borders.removeAll()
        dragHidden.removeAll()
    }

    /// The per-app Accessibility observers serve the title-bar overlay too; they live while
    /// either feature runs.
    func ensureObservers() { setupMinimizeObservers() }
    func releaseObserversIfIdle() {
        if !running && !TitleBarOverlayController.shared.isRunning { removeMinimizeObservers() }
    }

    // MARK: - Minimize detection (Accessibility)

    private func setupMinimizeObservers() {
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            addMinimizeObserver(pid: app.processIdentifier)
        }
    }

    func addMinimizeObserver(pid: pid_t) {
        guard pid != getpid(), axObservers[pid] == nil else { return }
        var observer: AXObserver?
        // Requires Accessibility permission (the app already uses it); fails gracefully otherwise —
        // then the event/poll path still removes the border, just not as instantly.
        let createErr = AXObserverCreate(pid, axWindowNotify, &observer)
        guard createErr == .success, let observer = observer else { return }
        let appEl = AXUIElementCreateApplication(pid)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        // If the app can't register the notification yet (e.g. still launching → .cannotComplete),
        // do NOT store the observer, so a later app activation/launch retries instead of leaving it
        // permanently ineffective. The miniaturize notification is the one that matters.
        let addErr = AXObserverAddNotification(observer, appEl, kAXWindowMiniaturizedNotification as CFString, ctx)
        guard addErr == .success else { return }
        AXObserverAddNotification(observer, appEl, kAXWindowDeminiaturizedNotification as CFString, ctx)
        // A closed window: the WindowServer's destroy event can trail the close by as long as the
        // app keeps the NSWindow around, but the Accessibility element goes at once.
        AXObserverAddNotification(observer, appEl, kAXUIElementDestroyedNotification as CFString, ctx)
        // A renamed window (a tab or a document changed) for the title bars; an app that refuses
        // it has its front window's title asked for again once a second instead.
        if AXObserverAddNotification(observer, appEl, kAXTitleChangedNotification as CFString, ctx) == .success { titleWatched.insert(pid) }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        axObservers[pid] = observer
    }

    private var titleWatched = Set<pid_t>()
    func watchesTitles(of pid: pid_t) -> Bool { titleWatched.contains(pid) }

    func removeMinimizeObserver(pid: pid_t) {
        titleWatched.remove(pid)
        guard let observer = axObservers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }

    private func removeMinimizeObservers() {
        for (_, observer) in axObservers {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        axObservers.removeAll()
        titleWatched.removeAll()
    }

    /// Drop a window's border immediately (called the instant AX reports a minimize).
    fileprivate func dropBorder(for wid: CGWindowID) {
        TitleBarOverlayController.shared.forget(wid)
        guard let b = borders[wid] else { return }
        skb_destroy(b.wid)
        borders.removeValue(forKey: wid)
    }

    /// The title bar's close or minimise button was pressed: the frame goes now, and the
    /// window is left without one for a second — the WindowServer reports the minimise only
    /// when the genie is over, and a poll in between would frame the shrinking picture.
    func windowIsLeaving(_ wid: CGWindowID) {
        leaving[wid] = Date().addingTimeInterval(1)
        guard let b = borders[wid] else { return }
        skb_destroy(b.wid)
        borders.removeValue(forKey: wid)
    }
    private var leaving: [CGWindowID: Date] = [:]

    private var axCounts: [String: Int] = [:]
    private var axCountsSince = Date()
    fileprivate func countAXNotification(_ name: String) {
        axCounts[name, default: 0] += 1
        if Date().timeIntervalSince(axCountsSince) >= 10 {
            print("[Border] AX notifications/10s: \(axCounts)")
            axCounts.removeAll(); axCountsSince = Date()
        }
    }

    /// Re-add a border after a window is de-miniaturized (restored from the Dock). The bars
    /// come back through the same notice.
    fileprivate func resync() { sync(); TitleBarOverlayController.shared.resync() }

    /// Drop every border and bar whose window is no longer on screen. Cheaper than a full sync:
    /// one window list, no filter round trip, and it runs on every destroyed AX element.
    fileprivate func dropGone() {
        let onScreen = Set(Self.onScreenWindows().map { $0.id })
        for wid in borders.keys where !onScreen.contains(wid) { dropBorder(for: wid) }
        TitleBarOverlayController.shared.dropAll(notIn: onScreen)
    }

    private func restyle() {
        currentKey = RetroFrameTheme.key()
        currentStyle = Self.style(for: RetroFrameTheme.key(),
                                  colors: ThemeManager.shared.activeTheme?.config.chromeColors,
                                  radius: Self.windowCornerRadius())
        // Recolour every existing border in place.
        for b in borders.values { drawInto(b); skb_flush(b.wid, b.ctx) }
        sync()
    }

    // MARK: - Sync (which windows get a border)

    private func sync() {
        guard running else { return }
        if MissionControlWatch.recheck() { missionControl(open: false); return }   // its closing was missed
        guard !currentStyle.isNone else {
            for b in borders.values { skb_destroy(b.wid) }
            borders.removeAll()
            return
        }
        let windows = Self.onScreenWindows()                 // [(id, top-left-global bounds)]
        var boundsByID = [CGWindowID: CGRect](minimumCapacity: windows.count)
        var pidByID = [CGWindowID: pid_t](minimumCapacity: windows.count)
        for w in windows { boundsByID[w.id] = w.bounds; pidByID[w.id] = w.pid }

        // Server-side suitability filter (excludes menus/tooltips/sheets/minimized).
        let candidates = windows.map { $0.id }
        PrivateWindowAPI.requestNotifications(for: candidates)   // deliver move/resize for these
        var outWID = [UInt32](repeating: 0, count: candidates.count)
        var outLevel = [Int32](repeating: 0, count: candidates.count)
        let count = candidates.withUnsafeBufferPointer { cand in
            outWID.withUnsafeMutableBufferPointer { w in
                outLevel.withUnsafeMutableBufferPointer { l in
                    Int(skb_filter_windows(cand.baseAddress, Int32(cand.count),
                                            w.baseAddress, l.baseAddress, Int32(cand.count)))
                }
            }
        }
        var suitable = Set<CGWindowID>()
        for i in 0..<count {
            let wid = outWID[i]
            guard let b = boundsByID[wid] else { continue }
            suitable.insert(wid)
            apply(target: wid, windowBounds: b, level: outLevel[i], pid: pidByID[wid] ?? 0)
        }

        // Drop borders whose window is gone / no longer suitable.
        for (wid, b) in borders where !suitable.contains(wid) {
            skb_destroy(b.wid)
            borders.removeValue(forKey: wid)
        }
    }

    /// Border frame (top-left global) = the window grown by the edge width on all sides, and
    /// by the title bar the overlay puts above this window, so the frame goes round both. A
    /// window without a bar (an excluded app, one still being measured) gets no room above:
    /// the global height framed an empty strip over every exception.
    private func outerFrame(_ windowBounds: CGRect, bar: CGFloat) -> CGRect {
        var b = windowBounds
        b.origin.y -= bar; b.size.height += bar
        return b.insetBy(dx: -currentStyle.width, dy: -currentStyle.width)
    }

    /// The border window above `target`, for the title bar to order itself above it.
    func borderWindowID(for target: CGWindowID) -> CGWindowID? { borders[target]?.wid }

    /// Borders put away while their window is dragged in outline mode (TitleBarOverlayController).
    private var dragHidden: Set<CGWindowID> = []
    func setBorderHidden(_ target: CGWindowID, _ hidden: Bool) {
        if hidden {
            dragHidden.insert(target)
            if let b = borders[target] { skb_order_out(b.wid) }
        } else {
            dragHidden.remove(target)
            guard borders[target] != nil, !MissionControlWatch.isOpen else { return }
            reposition(target)   // may rebuild it at a new size
            if let b = borders[target] { skb_order(b.wid, b.level, target) }
        }
    }

    /// Create or update the border for one target window.
    private func apply(target: CGWindowID, windowBounds: CGRect, level: Int32, pid: pid_t) {
        if let until = leaving[target] {
            if Date() < until { return }
            leaving.removeValue(forKey: target)
        }
        if dragHidden.contains(target) || MissionControlWatch.isOpen { return }   // comes back when the drag settles, or Mission Control closes
        // A window rolled up to its title bar (WindowShade) has nothing to frame.
        if TitleBarOverlayController.shared.isShaded(target) {
            if let b = borders[target] { skb_destroy(b.wid); borders.removeValue(forKey: target) }
            return
        }
        // Skip full-screen / desktop-sized windows, and everything on a display that shows a
        // full-screen app's Space (the title bar macOS slides down there is a window too).
        if let scr = NSScreen.screens.first(where: { $0.frame.width >= windowBounds.width }),
           windowBounds.width >= scr.frame.width - 1, windowBounds.height >= scr.frame.height - 1 {
            if let b = borders[target] { skb_destroy(b.wid); borders.removeValue(forKey: target) }
            return
        }
        if TitleBarOverlayController.shared.isOnFullScreenSpace(windowBounds) {
            if let b = borders[target] { skb_destroy(b.wid); borders.removeValue(forKey: target) }
            return
        }
        // A Be tab stands on the frame, with nothing beside it to go round.
        let bar = BeLook.host == nil ? TitleBarOverlayController.shared.barHeight(for: target) : 0
        let f = outerFrame(windowBounds, bar: bar)
        let hd = isHiDPI(for: windowBounds)

        if let b = borders[target] {
            // Recreate on a size OR resolution change (the context is bound to both) — e.g. dragging
            // the window onto a display with a different backing scale — and when the bar above
            // came or went, which changes the drawing as well as the frame.
            if b.size != f.size || b.hidpi != hd || b.barAbove != bar {
                skb_destroy(b.wid)
                borders.removeValue(forKey: target)
            } else {
                if b.origin != f.origin { skb_move(b.wid, Float(f.minX), Float(f.minY)); b.origin = f.origin }
                if b.level != level { skb_order(b.wid, level, target); b.level = level }
                // Retry a previously-failed space assignment so the border can't stay invisible.
                if !b.onSpace { b.onSpace = (skb_send_to_space(b.wid, target) != 0) }
                return
            }
        }
        // (Re)create. Shape/position and order the window FIRST, then draw into its context —
        // reshaping after drawing discards the backing content.
        var wid: UInt32 = 0
        guard let ctx = skb_create(Float(f.width), Float(f.height), hd, &wid), wid != 0 else { return }
        let b = SkyBorder(wid: wid, ctx: ctx, size: f.size, hidpi: hd)
        b.barAbove = bar
        b.pid = pid
        b.isFront = target == frontTarget
        b.onSpace = (skb_send_to_space(b.wid, target) != 0)   // a fresh window is on no space → invisible
        // Only the ring is ours, not the window inside it: a full-size frame window, transparent or
        // not, was where drag-and-drop dropped anything let go over the framed window. Two points
        // more than the frame for antialiasing and the glow, and corners deep enough for a rounded
        // frame's inner curve.
        let edge = currentStyle.width + 2
        skb_set_ring(b.wid, Float(f.minX), Float(f.minY), Float(f.width), Float(f.height), Float(edge), Float(edge + 12))
        b.origin = f.origin
        skb_order(b.wid, level, target)
        b.level = level
        drawInto(b)
        skb_flush(b.wid, b.ctx)
        borders[target] = b
    }

    /// Live reposition from a WindowServer move/resize event (zero-lag during a drag).
    private func reposition(_ target: CGWindowID) {
        guard let b = borders[target] else { return }
        guard let g = PrivateWindowAPI.bounds(of: target) else {
            // No valid bounds anymore (window minimizing / hidden / gone) → drop its border now
            // instead of leaving it hanging over the minimize animation until the next sync.
            skb_destroy(b.wid); borders.removeValue(forKey: target)
            return
        }
        let f = outerFrame(g, bar: b.barAbove)
        // Resize OR a cross-display move to a different backing scale → recreate at the new
        // size/res: this one border, from what is already known about it. A live resize sends
        // an event per frame, and every one of them used to enumerate and filter the whole
        // window list.
        if b.size != f.size || b.hidpi != isHiDPI(for: g) { apply(target: target, windowBounds: g, level: b.level, pid: b.pid) }
        else if b.origin != f.origin { skb_move(b.wid, Float(f.minX), Float(f.minY)); b.origin = f.origin }
    }

    private func reorderAll() {
        guard !MissionControlWatch.isOpen else { return }   // ordering would show them again
        for (target, b) in borders where !dragHidden.contains(target) { skb_order(b.wid, b.level, target) }
    }


    private func drawInto(_ b: SkyBorder) {
        // Under a Windows bar the caption is the top of the frame, so the ring has no top edge
        // of its own there; a Mac window's bevel ran all the way round, bar included.
        let openTop = b.barAbove > 0 && Self.captionIsTheTop(currentKey)
        let inset = b.barAbove > 0 ? TitleBarOverlayController.shared.barCornerRadius : 0
        let style = b.isFront ? (Self.frontStyle(for: currentKey) ?? currentStyle) : currentStyle
        Self.drawBorder(style, into: b.ctx, size: b.size, openTop: openTop, topInset: inset)
    }

    /// The window in front changed (TitleBarOverlayController): a style that colours the front
    /// window's frame redraws the two borders whose state flipped.
    func setFront(_ target: CGWindowID) {
        guard target != frontTarget else { return }
        frontTarget = target
        guard running, Self.frontStyle(for: currentKey) != nil else { return }
        for (t, b) in borders where b.isFront != (t == target) {
            b.isFront = t == target
            drawInto(b); skb_flush(b.wid, b.ctx)
        }
    }

    /// The frame of the window in front, for chromes whose frame showed it. AmigaOS 4.1: blue
    /// round the active window (AmigaChrome.frameColors), grey round the others.
    static func frontStyle(for key: String) -> WindowBorderStyle? {
        if key == "macosx", MacLuna.isOn { return .solid(color: MacLuna.frame(active: true), width: 3, topRadius: 0, bottomRadius: 0) }
        guard key == "amiga" else { return nil }
        return .bevel(hiOuter: NSColor.fromHex("#1A244D"), hiInner: NSColor.fromHex("#92BFFF"),
                      loInner: NSColor.fromHex("#204D8D"), loOuter: NSColor.fromHex("#1A244D"), width: 5, radius: 0)
    }

    /// The chrome families whose title bar is the frame's top: no separate edge above it.
    /// Luna's caption is; the 9x, 3.1 and Aero frames ran round the caption too, as the Mac
    /// bevels did.
    static func captionIsTheTop(_ key: String) -> Bool {
        key == "winxp" || key == "macosx" && MacLuna.isOn
    }

    // MARK: - Window enumeration (public CGWindowList; top-left global bounds)

    private struct WindowInfo { let id: CGWindowID; let bounds: CGRect; let pid: pid_t }

    private static func onScreenWindows() -> [WindowInfo] {
        let raw = WindowInventory.onScreen()
        let myPID = getpid()
        var out: [WindowInfo] = []
        for w in raw {
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != myPID else { continue }
            guard let num = w[kCGWindowNumber as String] as? CGWindowID,
                  let bDict = w[kCGWindowBounds as String] as? [String: Any] else { continue }
            var b = CGRect.zero
            guard CGRectMakeWithDictionaryRepresentation(bDict as CFDictionary, &b),
                  b.width > 40, b.height > 40 else { continue }
            out.append(WindowInfo(id: num, bounds: b, pid: pid))
        }
        return out
    }

    // MARK: - WindowServer events

    /// The title-bar overlay rides on the same WindowServer subscription (one notify proc per
    /// event per connection, so a second registration would replace this one).
    func ensureServerEvents() { registerServerEvents() }

    private func registerServerEvents() {
        guard PrivateWindowAPI.eventsAvailable, !didRegisterEvents else { return }
        didRegisterEvents = true
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let procPtr = unsafeBitCast(borderNotifyProc as PrivateWindowAPI.NotifyProc, to: UnsafeMutableRawPointer.self)
        let events: [UInt32] = [PrivateWindowAPI.EVENT_WINDOW_MOVE, PrivateWindowAPI.EVENT_WINDOW_RESIZE,
                  PrivateWindowAPI.EVENT_WINDOW_MINIMIZE, PrivateWindowAPI.EVENT_WINDOW_SHOWN,
                  PrivateWindowAPI.EVENT_WINDOW_REORDER, PrivateWindowAPI.EVENT_FRONT_CHANGE,
                  PrivateWindowAPI.EVENT_WINDOW_CREATE, PrivateWindowAPI.EVENT_WINDOW_DESTROY]
        for e in Set(events) {
            PrivateWindowAPI.register(proc: procPtr, event: e, context: ctx)
        }
        if ProcessInfo.processInfo.environment["RETROMAC_SLS_EVENT_SCAN"] != nil {
            for e in UInt32(800)...UInt32(1600) where !events.contains(e) { PrivateWindowAPI.register(proc: procPtr, event: e, context: ctx) }
        }
    }

    fileprivate func handleServerEvent(event: UInt32, wid: CGWindowID) {
        if event == PrivateWindowAPI.EVENT_WINDOW_CREATE || event == PrivateWindowAPI.EVENT_WINDOW_DESTROY
            || event == PrivateWindowAPI.EVENT_WINDOW_MINIMIZE || event == PrivateWindowAPI.EVENT_WINDOW_SHOWN { WindowInventory.invalidate() }
        switch event {
        case PrivateWindowAPI.EVENT_WINDOW_MINIMIZE: PrivateWindowAPI.noteHidden(wid)
        case PrivateWindowAPI.EVENT_WINDOW_SHOWN: PrivateWindowAPI.noteShown(wid)
        case PrivateWindowAPI.EVENT_WINDOW_CREATE:
            if MissionControlWatch.created(wid) { missionControl(open: true) }
        case PrivateWindowAPI.EVENT_WINDOW_DESTROY:
            // Also sent when a window only leaves a Space.
            if PrivateWindowAPI.bounds(of: wid) == nil { PrivateWindowAPI.noteShown(wid) }
            if MissionControlWatch.recheck() { missionControl(open: false) }
        case PrivateWindowAPI.EVENT_FRONT_CHANGE:
            if MissionControlWatch.recheck() { missionControl(open: false) }
        default: break
        }
        TitleBarOverlayController.shared.handleServerEvent(event: event, wid: wid)
        guard running, !currentStyle.isNone else { return }
        switch event {
        case PrivateWindowAPI.EVENT_WINDOW_MOVE, PrivateWindowAPI.EVENT_WINDOW_RESIZE:
            if !dragHidden.contains(wid) { reposition(wid) }
        case PrivateWindowAPI.EVENT_WINDOW_MINIMIZE:
            // Fires at the START of the minimize (before the genie), unlike the AX notification
            // which only arrives at the end. Drop the border now so it doesn't trail. No-op for
            // our own border windows (their wid isn't a border key); a false positive self-heals
            // on the next sync.
            dropBorder(for: wid)
        case PrivateWindowAPI.EVENT_WINDOW_REORDER, PrivateWindowAPI.EVENT_FRONT_CHANGE:
            // Focus/z-order changed → cheap single-pass re-order of existing borders. (Minimize is
            // handled by the dedicated 816 event + AX, so front-change no longer needs a full sync.)
            reorderAll()
        case PrivateWindowAPI.EVENT_WINDOW_CREATE, PrivateWindowAPI.EVENT_WINDOW_DESTROY, PrivateWindowAPI.EVENT_WINDOW_SHOWN:
            sync()
        default: break
        }
    }

    /// The net under a missed closing, for the title bars' sync: they may run without borders.
    func recheckMissionControl() { if MissionControlWatch.recheck() { missionControl(open: false) } }

    /// macOS 27's Mission Control shows our borders around the shrunken windows, with a gap at the
    /// top where the title bar was (seen on 27.4): they are put away until it closes.
    private func missionControl(open: Bool) {
        if titleBarStats { print("[Border] Mission Control \(open ? "open" : "closed")") }
        TitleBarOverlayController.shared.missionControl(open: open)
        guard !open else { for b in borders.values { skb_order_out(b.wid) }; return }
        sync()          // drops what closed meanwhile and moves what moved
        reorderAll()    // and orders the rest in again
    }

    // MARK: - Authentic per-theme edge style

    static func windowCornerRadius() -> CGFloat {
        let defaultRadius: CGFloat = 10
        // With the title bars on, the windows are drawn square: the bar covers the top corners
        // and the border fills the bottom ones (see `drawBorder`).
        if let r = TitleBarOverlayController.shared.desiredCornerRadius { return r < 1 ? 0 : r }
        guard AppSettings.shared.themeApplySystemTweaks,
              let tweaks = ThemeManager.shared.activeTheme?.config.systemTweaks else { return defaultRadius }
        for t in tweaks where t.key == "NSConvolutionOverride1" || t.key == "NSSplitViewItemGlassMinimumCornerRadius" {
            if let v = Double(t.value) { return CGFloat(v) }
        }
        return defaultRadius
    }

    static func style(for key: String, colors: DockThemeConfig.ChromeColors?, radius R: CGFloat) -> WindowBorderStyle {
        func hex(_ s: String?, _ fallback: String) -> NSColor { NSColor.fromHex((s?.isEmpty == false ? s! : fallback)) }
        switch key {
        case "win98":
            return .bevel(hiOuter: hex(colors?.hilight, "#FFFFFF"), hiInner: hex(colors?.light, "#DFDFDF"),
                          loInner: hex(colors?.shadow, "#808080"), loOuter: hex(colors?.dkShadow, "#000000"),
                          width: 4, radius: R)
        case "macos9":
            return .bevel(hiOuter: NSColor.fromHex("#FFFFFF"), hiInner: NSColor.fromHex("#E4E4E8"),
                          loInner: NSColor.fromHex("#9A9AA2"), loOuter: NSColor.fromHex("#5A5A62"), width: 3, radius: R)
        case "macos6", "system7":
            return .solid(color: .black, width: 2, topRadius: R, bottomRadius: R)
        case "win31":
            // Windows 3.1 had a flat (pre-3D) window frame with a crisp dark outline.
            return .solid(color: NSColor.fromHex("#404040"), width: 2, topRadius: R, bottomRadius: R)
        case "nextstep":
            // NeXTSTEP's signature chiseled frame: a crisp 2px bevel, white top-left / black
            // bottom-right, square-cornered. Same primitive as Win98's raised ring, just thinner
            // and hard-edged (radius 0) with the NeXT four-grey ramp (#FFF / #AAA / #555 / #000).
            return .bevel(hiOuter: NSColor.fromHex("#FFFFFF"), hiInner: NSColor.fromHex("#AAAAAA"),
                          loInner: NSColor.fromHex("#555555"), loOuter: NSColor.fromHex("#000000"),
                          width: 2, radius: 0)
        case "cde":
            // dtwm's 5 pt frame, in the desktop grey: the frame does not know which window is in
            // front, so it wears the inactive colours and the bar shows the active one.
            return .bevel(hiOuter: NSColor.fromHex("#DEDEE7"), hiInner: NSColor.fromHex("#ADB5C6"),
                          loInner: NSColor.fromHex("#ADB5C6"), loOuter: NSColor.fromHex("#5A636B"), width: 5, radius: 0)
        case "irix":
            // 4Dwm's frame in the Icon Catalog template's greys: #F5F5EC lit, #C4C4BF face, #454548 edge.
            return .bevel(hiOuter: NSColor.fromHex("#F5F5EC"), hiInner: NSColor.fromHex("#C4C4BF"),
                          loInner: NSColor.fromHex("#C4C4BF"), loOuter: NSColor.fromHex("#454548"), width: 5, radius: 0)
        case "amiga":
            // AmigaOS 4.1's 5 pt sides in the inactive silver: #424242 edges, #DCDCDB lit,
            // #8C8D90 shade. The window in front wears `frontStyle`'s blue.
            return .bevel(hiOuter: NSColor.fromHex("#424242"), hiInner: NSColor.fromHex("#DCDCDB"),
                          loInner: NSColor.fromHex("#8C8D90"), loOuter: NSColor.fromHex("#424242"), width: 5, radius: 0)
        case "photon":
            // Photon's 5 pt frame: black and #3F3F3F outside, white and #D9D9D9 lit inside the
            // top and left, #9D9D9D along the bottom and right.
            return .bevel(hiOuter: NSColor.fromHex("#1F1F1F"), hiInner: NSColor.fromHex("#FFFFFF"),
                          loInner: NSColor.fromHex("#9D9D9D"), loOuter: NSColor.fromHex("#1F1F1F"), width: 5, radius: 0)
        case "kde":
            // kwm's 4 pt frame (BORDER 4), qDrawWinPanel in the Qt grey: face and black outside,
            // white and #808080 inside.
            return .bevel(hiOuter: NSColor.fromHex("#C0C0C0"), hiInner: NSColor.fromHex("#FFFFFF"),
                          loInner: NSColor.fromHex("#808080"), loOuter: NSColor.fromHex("#000000"), width: 4, radius: 0)
        case "os2":
            // PM's sizing border, measured off Warp 4: grey and white along the top and left,
            // black and grey along the bottom and right.
            return .bevel(hiOuter: NSColor.fromHex("#828282"), hiInner: NSColor.fromHex("#FFFFFF"),
                          loInner: NSColor.fromHex("#828282"), loOuter: NSColor.fromHex("#000000"), width: 4, radius: 0)
        case "snowleopard":
            // 10.6 windows have no bevel and no glow, just a hairline contour around the
            // rounded frame. Anything thicker immediately reads as Leopard-era Aqua.
            return .solid(color: AquaDark.current?.color(\.edge) ?? NSColor.fromHex("#8A8A8A"), width: 1, topRadius: R, bottomRadius: R)
        case "winxp":
            // 3, not 4: with the caption above the window the frame reads thick at 4. Longhorn's
            // Slate frame is the caption's graphite.
            return .solid(color: LunaPalette.current.map { .fromRGB($0.frame) } ?? NSColor.fromHex(RetroFrameTheme.isLonghorn ? "#4C4F4D" : "#2A63D8"), width: 3, topRadius: R, bottomRadius: R)
        case _ where BeLook.host != nil && ["xpbeos", "macosx"].contains(key):
            return .bevel(hiOuter: BeLook.line, hiInner: .white, loInner: BeLook.shade, loOuter: BeLook.line, width: 2, radius: 0)
        case "macosx" where MacLuna.isOn:
            return .solid(color: MacLuna.frame(active: false), width: 3, topRadius: R, bottomRadius: R)
        case "win7":
            if let look = AeroLook.current {   // no glass around another program's window: Basic's frame, or a glow in the glass colour
                return look.basic ? .solid(color: look.frame(active: true), width: 4, topRadius: R, bottomRadius: R)
                                  : .glow(color: look.color.withAlphaComponent(0.55), width: 6, radius: R)
            }
            return .glow(color: NSColor.fromHex("#6FB3F0").withAlphaComponent(0.55), width: 6, radius: R)
        case "futurama":
            // Futurama is a cel-shaded cartoon: everything is drawn with a bold dark ink outline,
            // so the window frame is a thick near-black teal line rather than a bevel or glow.
            return .solid(color: NSColor.fromHex("#12302A"), width: 3, topRadius: R, bottomRadius: R)
        default:
            return .none
        }
    }

    // MARK: - Drawing (into a CGContext, bottom-left origin)

    /// `topInset`: under a bar with rounded top corners (Luna, Aero) the sides stop that far
    /// below the top, or a square nub of frame would show in each rounded corner.
    static func drawBorder(_ style: WindowBorderStyle, into ctx: CGContext, size: CGSize, openTop: Bool = false, topInset: CGFloat = 0) {
        let bounds = CGRect(origin: .zero, size: size)
        ctx.clear(bounds)                       // transparent background (window has alpha)
        ctx.setShouldAntialias(true)
        defer {
            // An open top: the ring's top band is cleared after drawing, so the sides run up to
            // the frame's top edge and stop there. CG origin is bottom-left; the top is maxY.
            if openTop { ctx.clear(CGRect(x: 0, y: bounds.maxY - style.width - topInset, width: bounds.width, height: style.width + topInset)) }
        }
        switch style {
        case let .bevel(hiOuter, hiInner, loInner, loOuter, width, radius):
            let o = (width / 2).rounded()
            beveledRing(ctx, bounds, outerInset: 0, innerInset: o, outerRadius: radius + width, innerRadius: radius + width - o, light: hiOuter, dark: loOuter)
            beveledRing(ctx, bounds, outerInset: o, innerInset: width, outerRadius: radius + width - o, innerRadius: radius, light: hiInner, dark: loInner)
        case let .solid(color, width, topR, _):
            strokeRing(ctx, bounds, width: width, radius: topR, color: color, glow: false)
        case let .glow(color, width, radius):
            strokeRing(ctx, bounds, width: width, radius: radius, color: color, glow: true)
        case .none:
            break
        }
    }

    private static func roundedOrRect(_ r: CGRect, _ radius: CGFloat) -> CGPath {
        let rad = min(max(0, radius), min(r.width, r.height) / 2)
        return rad > 0 ? CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil)
                       : CGPath(rect: r, transform: nil)
    }

    /// Raised 3D ring: clip to the band between outer and inner rounded rects, then paint the
    /// light half (top-left) and dark half (bottom-right) split by the bottom-left→top-right diagonal.
    private static func beveledRing(_ ctx: CGContext, _ bounds: CGRect, outerInset: CGFloat, innerInset: CGFloat,
                                    outerRadius: CGFloat, innerRadius: CGFloat, light: NSColor, dark: NSColor) {
        ctx.saveGState()
        ctx.addPath(roundedOrRect(bounds.insetBy(dx: outerInset, dy: outerInset), outerRadius))
        ctx.addPath(roundedOrRect(bounds.insetBy(dx: innerInset, dy: innerInset), innerRadius))
        ctx.clip(using: .evenOdd)
        ctx.setFillColor(light.cgColor)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: bounds.minX, y: bounds.minY)); ctx.addLine(to: CGPoint(x: bounds.minX, y: bounds.maxY)); ctx.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY)); ctx.closePath()
        ctx.fillPath()
        ctx.setFillColor(dark.cgColor)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: bounds.minX, y: bounds.minY)); ctx.addLine(to: CGPoint(x: bounds.maxX, y: bounds.minY)); ctx.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY)); ctx.closePath()
        ctx.fillPath()
        ctx.restoreGState()
    }

    private static func strokeRing(_ ctx: CGContext, _ bounds: CGRect, width: CGFloat, radius: CGFloat, color: NSColor, glow: Bool) {
        ctx.saveGState()
        let r = bounds.insetBy(dx: width / 2, dy: width / 2)
        ctx.addPath(roundedOrRect(r, radius))
        ctx.setLineWidth(width)
        ctx.setStrokeColor(color.cgColor)
        if glow { ctx.setShadow(offset: .zero, blur: 8, color: color.cgColor) }
        ctx.strokePath()
        ctx.restoreGState()
    }
}

/// WindowServer connection notify proc (runs on the main run loop for an AppKit app).
private func borderNotifyProc(_ event: UInt32, _ data: UnsafeMutableRawPointer?,
                              _ length: Int, _ context: UnsafeMutableRawPointer?) {
    guard let context = context else { return }
    let controller = Unmanaged<WindowBorderController>.fromOpaque(context).takeUnretainedValue()
    // The payload format for these private events is undocumented and varies by event. Only read a
    // window id when the payload is actually large enough — never dereference past `length`. Use an
    // unaligned load since `data` isn't guaranteed 4-byte aligned. A zero id is a harmless no-op.
    let wid = PrivateWindowAPI.windowID(event: event, payload: UnsafeRawBufferPointer(start: data, count: data == nil ? 0 : max(0, length)))
    if slsEventScan {
        var words: [UInt32] = []
        if let data { for i in stride(from: 0, to: min(length, 32), by: 4) where i + 4 <= length { words.append(data.loadUnaligned(fromByteOffset: i, as: UInt32.self)) } }
        print(String(format: "[SLS] %.3f event %d wid %d len %d words %@", Date().timeIntervalSince1970, event, wid, length, words.description))
    }
    if Thread.isMainThread { controller.handleServerEvent(event: event, wid: wid); return }
    // Off the main thread a drag sends dozens of moves a second; queueing every one replayed
    // stale positions one by one. Moves and resizes are kept per window, newest wins, and one
    // pass on main handles them; every other event keeps its own place in line.
    guard event == PrivateWindowAPI.EVENT_WINDOW_MOVE || event == PrivateWindowAPI.EVENT_WINDOW_RESIZE else {
        DispatchQueue.main.async { controller.handleServerEvent(event: event, wid: wid) }
        return
    }
    if MoveCoalescer.note(event: event, wid: wid) {
        DispatchQueue.main.async {
            for (wid, event) in MoveCoalescer.take() { controller.handleServerEvent(event: event, wid: wid) }
        }
    }
}

/// Read once: the environment is copied afresh on every access, and this is on the event path.
private let slsEventScan = ProcessInfo.processInfo.environment["RETROMAC_SLS_EVENT_SCAN"] != nil
private let titleBarStats = ProcessInfo.processInfo.environment["RETROMAC_TITLEBAR_STATS"] != nil

/// The on-screen window list, shared by the borders and the title bars. A window appearing
/// sends both a sync, and each asked the WindowServer for the whole list; within a tenth of a
/// second they now share one answer. Any thread.
enum WindowInventory {
    private static let lock = NSLock()
    private static var cached: (at: CFTimeInterval, list: [[String: Any]])?

    static func onScreen(maxAge: CFTimeInterval = 0.1) -> [[String: Any]] {
        let now = CACurrentMediaTime()
        lock.lock()
        if let c = cached, now - c.at < maxAge { lock.unlock(); return c.list }
        lock.unlock()
        let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] ?? []
        lock.lock(); cached = (now, list); lock.unlock()
        return list
    }

    /// A window came or went: the next ask goes to the WindowServer.
    static func invalidate() { lock.lock(); cached = nil; lock.unlock() }
}

/// Move and resize events waiting for the main thread, one per window.
enum MoveCoalescer {
    private static let lock = NSLock()
    private static var pending: [CGWindowID: UInt32] = [:]
    private static var scheduled = false

    /// Notes the event; true when the caller must schedule the pass on main.
    static func note(event: UInt32, wid: CGWindowID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        // A resize also moves: once one is noted it stays the event for that window.
        if pending[wid] != PrivateWindowAPI.EVENT_WINDOW_RESIZE { pending[wid] = event }
        if scheduled { return false }
        scheduled = true
        return true
    }

    static func take() -> [(CGWindowID, UInt32)] {
        lock.lock(); defer { lock.unlock() }
        let out = pending.map { ($0.key, $0.value) }
        pending.removeAll()
        scheduled = false
        return out
    }
}

/// Private AX helper (`_AXUIElementGetWindow`, in HIServices): maps an AXUIElement window to its
/// CGWindowID. Resolved via `dlsym(RTLD_DEFAULT,…)` rather than `@_silgen_name` so that if Apple
/// ever removes the symbol the app still LAUNCHES (a hard link would make dyld abort at startup);
/// the callback then simply falls back to a full re-sync.
let axUIElementGetWindow: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError)? = {
    guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2) /* RTLD_DEFAULT */, "_AXUIElementGetWindow") else { return nil }
    return unsafeBitCast(sym, to: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError).self)
}()

/// AX observer callback (main run loop): a window was (de)miniaturized. `element` is normally that
/// window, but some apps deliver the application element instead — then `_AXUIElementGetWindow`
/// yields no id, so fall back to a full re-sync rather than silently doing nothing.
private func axWindowNotify(_ observer: AXObserver, _ element: AXUIElement,
                            _ notification: CFString, _ context: UnsafeMutableRawPointer?) {
    guard let context = context else { return }
    let controller = Unmanaged<WindowBorderController>.fromOpaque(context).takeUnretainedValue()
    var wid: CGWindowID = 0
    let gotWid = (axUIElementGetWindow?(element, &wid) == .success) && wid != 0
    let name = notification as String
    if titleBarStats { controller.countAXNotification(name) }
    if name == (kAXUIElementDestroyedNotification as String) {
        // Any element of the app, not only a window: Photos drops its video player's views when a
        // video is selected, and those resolve to the window they were in. Dropping that window's
        // frame and bar made both flash; only a window the server no longer has is gone.
        if gotWid { if PrivateWindowAPI.bounds(of: wid) == nil { controller.dropBorder(for: wid) } }
        else { controller.dropGone() }                  // a destroyed element rarely resolves; drop what is off screen
    } else if name == (kAXTitleChangedNotification as String) {
        if gotWid { TitleBarOverlayController.shared.titleChanged(wid) }   // anything else renamed: not ours
    } else if name == (kAXWindowMiniaturizedNotification as String) {
        if gotWid { controller.dropBorder(for: wid) }   // remove the specific border, before the genie
        else { controller.resync() }
    } else {
        controller.resync()                             // de-miniaturized (restored) → re-add its border
    }
}

// MARK: - Private SkyLight bridge (events + live bounds; window creation lives in SkyLightBridge.c)

enum PrivateWindowAPI {
    typealias ConnFn = @convention(c) () -> Int32
    typealias BoundsFn = @convention(c) (Int32, CGWindowID, UnsafeMutablePointer<CGRect>) -> Int32
    typealias RegisterNotifyFn = @convention(c) (UnsafeMutableRawPointer?, UInt32, UnsafeMutableRawPointer?) -> Int32
    typealias RequestNotifsFn = @convention(c) (Int32, UnsafeMutablePointer<UInt32>?, Int32) -> Int32
    typealias NotifyProc = @convention(c) (UInt32, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?) -> Void

    static let EVENT_WINDOW_MOVE:    UInt32 = 806
    static let EVENT_WINDOW_RESIZE:  UInt32 = 807
    static let EVENT_WINDOW_REORDER: UInt32 = 808
    static let EVENT_WINDOW_SHOWN:   UInt32 = 815    // ordered in again after 816; no create event comes with it
    static let EVENT_WINDOW_MINIMIZE: UInt32 = 816   // ordered out: at minimize START (before the genie), hidden, or closed but kept
    static let EVENT_WINDOW_CREATE:  UInt32 = 1325
    static let EVENT_WINDOW_DESTROY: UInt32 = 1326
    static let EVENT_FRONT_CHANGE:   UInt32 = 1508

    private static let skylight: UnsafeMutableRawPointer? =
        dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW)
    private static func sls<T>(_ name: String, _ type: T.Type) -> T? {
        guard let h = skylight, let sym = dlsym(h, name) else { return nil }
        return unsafeBitCast(sym, to: T.self)
    }
    private static let slsBounds: BoundsFn? = sls("SLSGetWindowBounds", BoundsFn.self)
    private static let registerNotify: RegisterNotifyFn? = sls("SLSRegisterNotifyProc", RegisterNotifyFn.self)
    private static let requestNotifs: RequestNotifsFn? = sls("SLSRequestNotificationsForWindows", RequestNotifsFn.self)
    private static let connectionID: Int32 = sls("SLSMainConnectionID", ConnFn.self)?() ?? 0

    static var eventsAvailable: Bool { slsBounds != nil && registerNotify != nil && connectionID != 0 }

    static func bounds(of wid: CGWindowID) -> CGRect? {
        guard let fn = slsBounds, connectionID != 0 else { return nil }
        var r = CGRect.zero
        return fn(connectionID, wid, &r) == 0 && r.width > 1 && r.height > 1 ? r : nil
    }
    static func register(proc: UnsafeMutableRawPointer, event: UInt32, context: UnsafeMutableRawPointer) {
        _ = registerNotify?(proc, event, context)
    }
    /// The window an event is about, 0 when it names none. Create and destroy carry the Space
    /// first, packed: 8 bytes of Space id, then the window. Read from the start like the others,
    /// the Space's number was taken for a window, and a closed window kept its bar until the next sync.
    static func windowID(event: UInt32, payload: UnsafeRawBufferPointer) -> CGWindowID {
        if event == EVENT_FRONT_CHANGE { return 0 }
        let offset = event == EVENT_WINDOW_CREATE || event == EVENT_WINDOW_DESTROY ? MemoryLayout<UInt64>.size : 0
        guard payload.count >= offset + MemoryLayout<UInt32>.size else { return 0 }
        return payload.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
    }

    /// Windows ordered out but not gone. Each request replaces the last one, and these are on no
    /// on-screen list: without them the WindowServer would not say when one comes back. Main thread.
    private(set) static var hidden: [CGWindowID] = []
    static func noteHidden(_ wid: CGWindowID) {
        noteShown(wid)
        guard wid != 0 else { return }
        hidden.append(wid)
        if hidden.count > 64 { hidden.removeFirst() }   // the oldest waits for the next sync instead
    }
    static func noteShown(_ wid: CGWindowID) { hidden.removeAll { $0 == wid } }

    static func requestNotifications(for wids: [CGWindowID]) {
        guard let fn = requestNotifs, connectionID != 0, !wids.isEmpty else { return }
        var arr = wids + hidden.filter { !wids.contains($0) }
        _ = fn(connectionID, &arr, Int32(arr.count))
    }
}

/// Authentic per-theme window-edge treatment.
enum WindowBorderStyle {
    case bevel(hiOuter: NSColor, hiInner: NSColor, loInner: NSColor, loOuter: NSColor, width: CGFloat, radius: CGFloat)
    case solid(color: NSColor, width: CGFloat, topRadius: CGFloat, bottomRadius: CGFloat)
    case glow(color: NSColor, width: CGFloat, radius: CGFloat)
    case none

    var width: CGFloat {
        switch self {
        case let .bevel(_, _, _, _, w, _): return w
        case let .solid(_, w, _, _): return w
        case let .glow(_, w, _): return w
        case .none: return 0
        }
    }
    var isNone: Bool { if case .none = self { return true }; return false }
}
