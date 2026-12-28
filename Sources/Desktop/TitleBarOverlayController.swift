import AppKit
import ApplicationServices
import SkyLightBridge

/// EXPERIMENT: a Platinum (Mac OS 9) or Luna (Windows XP) title bar laid over the real title bar
/// of every window on screen. Nothing in the other app changes; the overlay is our own panel,
/// ordered directly above its target the way the window borders are, and the three controls
/// drive the real window through the Accessibility API (close, minimise, zoom; dragging the bar
/// moves it). Where there is no control the panel lets clicks through to the real bar, so the
/// native drag and double-click keep working.
///
/// Square corners come two ways. The global default NSConvolutionOverride1 is the window corner
/// radius an AppKit app reads when it launches: 0.5 makes every window it opens square (0 means
/// "not set"; measured on macOS 27 on the window's own alpha, 15 Sep 2026 — the sibling key
/// NSSplitViewItemGlassMinimumCornerRadius only concerns sidebars and does nothing here). It is
/// written through SystemTweaksAdapter while a bar style runs, and Finder is relaunched to pick
/// it up. Apps that were already running keep their rounded windows until they are reopened.
///
/// The lights styles (Mac OS X, Snow Leopard) are the small version: only the three traffic
/// lights are covered, at the exact spots the Accessibility API reports for the real ones,
/// and the rest of the title bar is left as it is.
///
/// The bar sits ABOVE the window, outside it, not over its title bar: the real title bar and
/// its toolbar stay whole and clickable, and the bar is the window's own (drag it, double-click
/// it, its buttons are the only controls there). What remains of the real bar is its three
/// lights, and those are hidden under a patch that wears the bar's own colour, photographed
/// off the screen next to them (`NativeBarSampler`). A window with no room above it is moved
/// down by the bar's height, so every window can carry its bar. Apps running before the bars
/// went on keep their rounded corners until they are reopened; nothing is painted over them.
///
/// Diagnostics: RETROMAC_TITLEBAR_STATS=1 logs event and sync rates every 10 s. Measured
/// 15 Sep 2026 with 10 windows, bars and borders on: 2.1 syncs/s (the timer), no reorder
/// events at idle, RetroMac 3–7 % CPU in every mode — no feedback loop, no case for a shared
/// window service yet.
final class TitleBarOverlayController {

    static let shared = TitleBarOverlayController()
    private init() {}

    enum Style: CaseIterable {
        case system6, system7, platinum, aqua  // the Mac bars (aqua: Mac OS X 10.0's pinstripes)
        case win31, win98, luna, aero          // the Windows bars (95, 98 and Me share win98)
        case cde                               // Solaris 8's CDE (dtwm): menu box left, minimise and maximise right
        case photon                            // QNX 6.2.1's Photon: menu box left, minimise, maximise, then close right
        case kde                               // KDE 1.0's kwm: icon and pin left, iconify, maximise and close right
        case os2                               // OS/2 Warp 4's Presentation Manager: system menu left, hide, restore and maximise right
        case gem                               // Atari TOS 4.04's GEM: close box left, MultiTOS's iconify and the full box right
        case beTab                             // the two *What if* themes in BeOS' look: a tab at the left, the host's other buttons in a grey field at the right
        case beos                              // BeOS R5: the yellow tab, only as wide as its title, close box left, zoom box right
        case nextstep                          // NeXTSTEP: miniaturize left, close right, the bar black on the key window
        case amiga                             // AmigaOS 4.1: closer left, title left, iconify, zoom and depth right
        case snowLights                        // the three lights only (Snow Leopard, Mountain Lion)
        case fireLights                        // three glowing fireballs in place of the lights (Halloween)
        var isBar: Bool { self != .snowLights && self != .fireLights }
        /// Windows caption buttons cluster on the right; the Mac's close box sits on the left.
        var isWindows: Bool { self == .win31 || self == .win98 || self == .luna || self == .aero || self == .cde || self == .photon || self == .kde || self == .os2 || self == .beTab && XPBeOS.isOn }
        /// What a double-click on the bar did in each era: Mac OS 8/9 rolled the window up, and
        /// so did System 7.5 with its WindowShade control panel (the System 7.1 theme wears 7.5's
        /// Control Strip too); System 6 did nothing, Windows maximised, Mac OS X minimised.
        var doubleClickAction: ChromeButtonKind? {
            switch self {
            case .platinum, .system7: return .collapse
            case .system6, .nextstep, .gem: return nil
            case .amiga: return .zoom
            case .win31, .win98, .luna, .aero, .cde, .photon, .kde, .os2: return .zoom
            case .aqua where XPAqua.isOn, .beTab where XPAqua.isOn: return .zoom   // Windows XP · Aqua and · BeOS: XP's double-click
            case .beTab, .aqua, .snowLights, .fireLights, .beos: return .minimize   // BeOS: a double-click on the tab hid the window
            }
        }
    }

    final class Overlay {
        let panel: NSPanel
        let view: TitleBarOverlayView
        var bounds: CGRect          // target bounds, top-left global
        var level: Int32
        let pid: pid_t
        /// The panel over the real lights (bar styles only): a photograph of the bar beside them.
        var patch: NSPanel?
        var patchView: LightsPatchView?
        var patchSampledFront: Bool?   // the front state the sample was taken in
        var patchAskedAt = Date.distantPast       // when it was last asked for
        var sampleGeneration = 0       // the request whose picture is still wanted
        var sampleRetryAfter = Date.distantPast   // a failed capture is not repeated every sync
        var patchBorrowed = false      // the picture came with a tab switch (`Handoff`), not photographed here
        /// Behind the window, its top band in the window's own colour: a window opened before the
        /// bars went on keeps its rounded corners, and under the square bar the desktop showed
        /// through them. Hidden by the window everywhere else.
        var corner: NSPanel?
        var cornerSampledFront: Bool?
        var cornerAskedAt = Date.distantPast
        var cornerGeneration = 0
        var cornerRetryAfter = Date.distantPast
        init(panel: NSPanel, view: TitleBarOverlayView, bounds: CGRect, level: Int32, pid: pid_t) {
            self.panel = panel; self.view = view; self.bounds = bounds; self.level = level; self.pid = pid
        }
    }

    private var running = false
    var isRunning: Bool { running && style != nil }
    /// Whether the real windows are being squared right now (bar styles only).
    var squaresCorners: Bool { running && style?.isBar == true }
    /// The window corner radius the running style asks macOS for: square under a bar (0.5 is
    /// the smallest value the key takes; 0 means unset). Nil under the lights and when nothing
    /// runs. The lights used to ask for 5 pt, the top corner of a Mac OS X window from Aqua
    /// through Snow Leopard, but the key is a global default every app reads at launch and it
    /// puts a mask on the window: Webex started under it showed every participant grey while
    /// its own camera preview ran (the received tiles are hosted layers from its media process,
    /// and those do not survive a window mask). Under the lights the windows keep the system's
    /// rounding; a bar needs the square corner, so bar styles keep the key, and the Settings
    /// row says what that can do to video apps.
    var desiredCornerRadius: CGFloat? {
        guard running, let style else { return nil }
        return Self.cornerRadius(for: style)
    }
    static func cornerRadius(for style: Style) -> CGFloat? { style.isBar ? 0.5 : nil }
    /// The rounding of the bar's own top corners (Luna, Aero); the frame's sides stop under it.
    var barCornerRadius: CGFloat { style.map { Self.barCornerRadius(for: $0) } ?? 0 }
    static func barCornerRadius(for style: Style) -> CGFloat {
        switch style { case .luna: return 8; case .aero: return 6; case .amiga: return AmigaChrome.cornerRadius; case .aqua: return AquaChrome.cornerRadius; default: return 0 }
    }
    /// How much the bar adds above each window while a bar style runs (0 otherwise), for the
    /// border to frame and the zoom to allow for.
    var barAboveHeight: CGFloat { squaresCorners ? Self.stripHeight(style!) : 0 }
    /// The same for one window: 0 when this window has no bar (excluded app, screen-sized,
    /// lights style, or not yet measured).
    func barHeight(for wid: CGWindowID) -> CGFloat {
        guard let o = overlays[wid], o.view.isBarPanel else { return 0 }
        return barAboveHeight
    }
    /// The panels that stand on one window, for a picture of it with its title bar (Aero Peek).
    func windowNumbers(over wid: CGWindowID) -> Set<CGWindowID> {
        guard let o = overlays[wid] else { return [] }
        return Set([o.panel, o.patch, o.corner].compactMap { $0?.windowNumber }.filter { $0 > 0 }.map { CGWindowID($0) })
    }
    private var style: Style?
    /// Displays (by UUID) showing a full-screen app's Space, as of the last sync.
    private var fullScreenDisplays: Set<String> = []
    /// Whether a window with these bounds (Quartz) sits on a display showing a full-screen
    /// app's Space — asked afresh, so it holds while the title bars are off too.
    func isOnFullScreenSpace(_ bounds: CGRect) -> Bool {
        guard let uuid = Self.screen(for: bounds)?.displayUUID else { return false }
        return skb_display_shows_fullscreen_space(uuid as CFString)
    }
    private var excluded: Set<String> = []
    private var overlays: [CGWindowID: Overlay] = [:]
    private var axWindows: [CGWindowID: AXUIElement] = [:]
    private var wsTokens: [NSObjectProtocol] = []
    private var ownTokens: [NSObjectProtocol] = []   // our own windows moving and coming up
    private var syncTimer: Timer?

    // MARK: - Lifecycle

    /// The user's own exceptions, and Firefox while it matches the theme itself: its tab strip is
    /// its title bar then, and a second one with its own buttons would sit above it.
    static func excluded(_ apps: [String], matchFirefox: Bool) -> Set<String> {
        Set(apps).union(matchFirefox ? [FirefoxMatch.bundleID] : [])
    }

    static func style(for key: String) -> Style? {
        switch key {
        case "macos6":      return .system6
        case "system7":     return .system7   // the striped bar at 256 colours
        case "macos9":      return .platinum
        case "win31":       return .win31
        case "cde":         return .cde        // Solaris 8
        case "irix":        return .cde        // IRIX 6.5's 4Dwm: dtwm's Motif layout in Indigo Magic grey
        case "photon":      return .photon     // QNX 6.2.1
        case "kde":         return .kde        // KDE 1.0
        case "os2":         return .os2        // OS/2 Warp 4
        case "gem":         return .gem        // Atari TOS 4.04
        case "beos":        return .beos
        case "nextstep":    return .nextstep
        case "amiga":       return .amiga      // AmigaOS 4.1 on the AmigaOne
        case "win98":       return .win98      // Windows 95, 98 and Me
        case "winxp":       return .luna
        case "win7":        return .aero
        case "xpbeos":      return .beTab
        case "macosx" where MacBeOS.isOn: return .beTab
        case "macosx", "xpaqua": return .aqua       // the white pinstriped bar, the gems and the pill
        case "snowleopard": return .snowLights // and Mountain Lion, which declares the same chrome
        case "halloween":   return .fireLights
        default:            return nil
        }
    }

    /// Every control on the bar is driven through Accessibility; without the permission the
    /// bar would hide the real buttons behind ones that do nothing. Settings ▸ Complete the look says so.
    static var accessibilityGranted: Bool { AXIsProcessTrusted() }

    func update() {
        FirefoxMatch.shared.publish()   // the same triggers: theme, theme on or off
        let want = AppSettings.shared.themeTitleBars
            && AppSettings.shared.dockEnabled
            && !AppSettings.shared.dockOnly
            && Self.accessibilityGranted
            && Self.style(for: RetroFrameTheme.key()) != nil   // an unsupported theme runs nothing at all
            && WindowBorderController.skyLightAvailable
        if want { start() } else { stop(); restoreGeometryIfLeftOver() }
    }

    /// Everything built again: a bar's height changed under the same style (TOS's desktop resolution).
    func rebuild() { guard running else { return }; stop(); update() }

    private func start() {
        let newStyle = Self.style(for: RetroFrameTheme.key())
        excluded = Self.excluded(AppSettings.shared.themeTitleBarsExcludedApps, matchFirefox: AppSettings.shared.matchFirefox)
        if running {
            if newStyle != style {
                if newStyle?.isBar != true { undoAutoGeometry() }   // no bar, no room needed above
                // Every rolled-up window down again first: the next style may have no box to
                // unroll it with, and the element cache that unrolling needs goes next.
                unshadeAll()
                style = newStyle; stopOverlays(); squareTheRealCorners()
            }
            // Same style, other theme (95 → 98 → Me, a Plus! scheme): the colours come from the
            // theme at draw time, so every bar draws again.
            Self.classicIcons.removeAll()   // another theme, other pictures
            for o in overlays.values { o.view.needsDisplay = true }
            takeCommandM()
            sync()
            return
        }
        style = newStyle
        running = true
        takeCommandM()
        // A hung app must not hang RetroMac: every Accessibility request this process makes
        // gives up after half a second instead of the six-second default. Process-wide, which
        // also covers the observers and the minimised-window tracker — and set before the crash
        // recovery below, whose requests would otherwise wait six seconds on a hung app.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)
        restoreShadedAfterCrash()
        adoptGeometryRecords()
        squareTheRealCorners()
        WindowBorderController.shared.ensureServerEvents()   // move/resize/minimise arrive through it
        WindowBorderController.shared.ensureObservers()      // and closed windows, through Accessibility
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification] {
            wsTokens.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self else { return }
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if name == NSWorkspace.didTerminateApplicationNotification, let pid = app?.processIdentifier {
                    Self.bundleIDs.removeValue(forKey: pid)
                    Self.icons.removeValue(forKey: pid)
                    Self.classicIcons.removeValue(forKey: pid)
                    Self.dropAXQueue(pid)
                    WindowBorderController.shared.removeMinimizeObserver(pid: pid)
                } else if let pid = app?.processIdentifier {
                    // A new or re-activated app needs its AX observer (closed/minimised windows)
                    // whether or not the borders are running.
                    WindowBorderController.shared.addMinimizeObserver(pid: pid)
                }
                WindowInventory.invalidate()
                self.sync()
            })
        }
        for name in [NSWindow.didMoveNotification, NSWindow.didChangeOcclusionStateNotification] {
            ownTokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] in
                self?.ownWindowChanged($0.object as? NSWindow)
            })
        }
        // A safety net behind the WindowServer and Accessibility events, not the main path.
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            guard !AppDelegate.screensAway, let self else { return }
            // An app that refused the title notification: its front window's title is asked
            // for again here, once a second, and no other window's.
            if let o = self.overlays[self.frontWindowID], !WindowBorderController.shared.watchesTitles(of: o.pid),
               Self.refreshesTitle(self.titles[self.frontWindowID]?.title) { self.staleTitles.insert(self.frontWindowID) }
            self.sync()
        }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        syncTimer = t
        sync()
    }

    private func stop() {
        guard running else { return }
        running = false
        MinimizeZoom.shared.setHotKey(false)
        MinimizeZoom.shared.stop()
        syncGeneration += 1
        syncTimer?.invalidate(); syncTimer = nil
        let nc = NSWorkspace.shared.notificationCenter
        wsTokens.forEach { nc.removeObserver($0) }
        wsTokens.removeAll()
        ownTokens.forEach { NotificationCenter.default.removeObserver($0) }
        ownTokens.removeAll()
        endOutlines()
        undoAutoGeometry()   // before the element cache goes
        unshadeAll()          // likewise: every rolled-up window back where it was
        stopOverlays()
        WindowBorderController.shared.releaseObserversIfIdle()
        squareTheRealCorners()   // reconciles without the corner key now
    }

    /// Under the theme without a dock, ⌘M minimises the front window the way the bar's box
    /// does — the picture zooms away, no shrinking into a corner (`MinimizeZoom`).
    private func takeCommandM() {
        MinimizeZoom.shared.onCommandM = { [weak self] in self?.minimizeFront() }
        MinimizeZoom.shared.setHotKey(MinimizeZoom.wanted && (style?.isBar == true || MinimizeZoom.intoDockIcon))
    }

    /// ⌘M: the front window with a bar goes through the bar's own minimise; one without (an
    /// app left alone, a panel) is minimised plainly, so the key is never dead.
    /// A taskbar button minimising its window: through the bar's own minimise when the window
    /// wears one, so it flies into the button. False when it has none.
    func minimizeThroughBar(_ window: AXUIElement) -> Bool {
        var wid: CGWindowID = 0
        guard axUIElementGetWindow?(window, &wid) == .success, let o = overlays[wid] else { return false }
        perform(.minimize, on: wid, pid: o.pid)
        return true
    }

    /// The same for Maximize: the bar's own, which fills the work area; the real green button
    /// would put the window into native full screen.
    func zoomThroughBar(_ window: AXUIElement) -> Bool {
        var wid: CGWindowID = 0
        guard axUIElementGetWindow?(window, &wid) == .success, let o = overlays[wid] else { return false }
        perform(.zoom, on: wid, pid: o.pid)
        return true
    }

    func minimizeFront() {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        let front = frontWindowID, session = syncGeneration
        // Ours only when the window with the keyboard is the one with our bar and its minimise
        // button works; asked on the app's queue, as a slow app must not hold the main thread.
        // A dialog, a disabled minimise, an excluded app or a front not yet synced: the app's own
        // ⌘M, posted to it alone, which the hot key does not catch again.
        Self.axQueue(pid).async(qos: .userInteractive) {
            var ref: CFTypeRef?, wid: CGWindowID = 0, enabled: CFTypeRef?, button: CFTypeRef?
            let ours = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute as CFString, &ref) == .success
                && ref.map { axUIElementGetWindow?($0 as! AXUIElement, &wid) == .success } == true && wid == front
                && AXUIElementCopyAttributeValue(ref as! AXUIElement, kAXMinimizeButtonAttribute as CFString, &button) == .success
                && button.map { AXUIElementCopyAttributeValue($0 as! AXUIElement, kAXEnabledAttribute as CFString, &enabled) == .success } == true
                && (enabled as? Bool) == true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                // The front moved on while the app was asked: the key was for the window that
                // was in front, and nothing goes to the one that is now.
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, self.frontWindowID == front else { return }
                if ours, self.belongs(front, pid: pid, session: session), self.overlays[front]?.pid == pid {
                    self.perform(.minimize, on: front, pid: pid)
                } else {
                    Self.postCommandM(to: pid)
                }
            }
        }
    }

    /// ⌘M to one app, past the hot key RetroMac holds for it.
    private static func postCommandM(to pid: pid_t) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: 0x2E, keyDown: down)   // kVK_ANSI_M
            e?.flags = .maskCommand
            e?.postToPid(pid)
        }
    }

    /// Write (or withdraw) the corner key through the adapter that handles the theme's own
    /// "Classic Finder" tweaks, so it is snapshotted and put back with them. Only while a theme
    /// is on: when the theme is going off, ThemeManager's restore has the last word.
    private static let squareSinceKey = "squareCornersSince"

    private func squareTheRealCorners() {
        let wanted = squaresCorners
        guard AppSettings.shared.dockEnabled, let theme = ThemeManager.shared.activeTheme else { return }
        // When the apps were first told this radius: an app started before then still has the
        // corners it started with. From one square theme to the next the time stays.
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        let before = (CFPreferencesCopyAppValue("NSConvolutionOverride1" as CFString, kCFPreferencesAnyApplication) as? NSNumber)?.doubleValue
        let d = UserDefaults.standard
        if wanted, before != desiredCornerRadius.map(Double.init) || d.object(forKey: Self.squareSinceKey) == nil {
            d.set(Date(), forKey: Self.squareSinceKey)
        }
        SystemTweaksAdapter.apply(for: theme.config, isBuiltIn: theme.isBuiltIn)
        // Only right after the user picked a theme, not at every launch: the apps started before
        // the corners were square are offered a restart.
        if wanted, ThemeManager.shared.consumeUserPick() {
            SystemTweaksAdapter.offerAppRestartIfNeeded(for: theme.config, squareCorners: true,
                                                        launchedBefore: d.object(forKey: Self.squareSinceKey) as? Date) { [weak self] in
                self?.squaresCorners == true
            }
        }
    }

    private func stopOverlays() {
        endDrag(); dragTarget = nil   // a drag cut off by a theme switch moves nothing later
        for o in overlays.values { o.panel.alphaValue = 0; o.patch?.alphaValue = 0; o.panel.orderOut(nil); o.patch?.orderOut(nil); o.corner?.orderOut(nil) }
        overlays.removeAll()
        lifted = 0
        axWindows.removeAll()
        lightOffsets.removeAll()
        staleLights.removeAll()
        disabledLights.removeAll()
        lightOffsetsRetry.removeAll()
        titles.removeAll(); staleTitles.removeAll()
        zoomedFrom.removeAll()
        zoomedTo.removeAll()
    }

    // MARK: - Sync

    private var resampleTimer: Timer?
    private var remeasureTimer: Timer?
    private var remeasurePending: Set<CGWindowID> = []
    private var lastOrderSignature: [CGWindowID] = []
    private var frontWindowID: CGWindowID = 0
    private var reorderDue = false
    private var syncInFlight = false
    private var syncPending = false
    /// The window list is the expensive half of a sync (3 ms with a dozen windows, mostly the
    /// titles) and does not need the main thread; the dock's magnification does.
    private static let listQueue = DispatchQueue(label: "com.retromac.titlebar.windowlist", qos: .userInitiated)

    private func sync() {
        guard running, style != nil else { return }
        // A Space without the theme (ThemeSpaces): no bars on its windows, but the title bars keep
        // running. Stopping them would take back the square-corner default, and writing that
        // restarts the Finder on every Space switch.
        if ThemeSpaces.shared.heldBack {
            for wid in Array(overlays.keys) { drop(for: wid) }
            return
        }
        if syncInFlight { syncPending = true; return }
        syncInFlight = true
        let generation = syncGeneration
        Self.listQueue.async {
            let (windows, order) = Self.onScreenWindows()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.syncInFlight = false
                if generation == self.syncGeneration { self.finishSync(windows, order: order) }
                if self.syncPending { self.syncPending = false; self.sync() }
            }
        }
    }

    /// Bumped by stop(), so a list fetched for a run that has ended is thrown away.
    private var syncGeneration = 0

    private func finishSync(_ list: [WindowInfo], order: [CGWindowID]) {
        guard running, let style else { return }
        // The permission can go away while we run; without it the bars would keep drawing
        // buttons that do nothing and patches that swallow clicks on the real lights.
        guard AXIsProcessTrusted() else { stop(); return }
        WindowBorderController.shared.recheckMissionControl()
        let t0 = Date()
        defer { count("sync", seconds: Date().timeIntervalSince(t0)) }
        var windows = list
        for i in windows.indices { windows[i].bundleID = Self.bundleID(for: windows[i].pid) }
        // Re-order only when the z-order actually changed since the last pass. A periodic
        // re-order of every overlay made AppKit revisit our whole window list every three
        // seconds, dock included. Two things count as a change: the other apps' windows in a
        // new order, and one of our panels no longer above its window — Chrome opening a tab
        // raises its window over the lights without a reorder event the WindowServer would
        // tell us about. (Comparing the whole list including our panels re-ordered every
        // second: our own re-order changes that list.)
        let others = windows.map { $0.id }
        var index = [CGWindowID: Int](minimumCapacity: order.count)
        for (i, wid) in order.enumerated() { index[wid] = i }
        let buried = overlays.contains { target, o in
            guard let t = index[target] else { return false }
            // A lifted cover is not on this list of one level: not buried.
            let p = target == self.lifted && !o.view.isBarPanel ? 0 : index[CGWindowID(o.panel.windowNumber)] ?? Int.max
            // A rolled-up window's patch is out on purpose: not buried.
            let q = self.shaded[target] != nil || target == self.lifted ? 0 : o.patch.map { index[CGWindowID($0.windowNumber)] ?? Int.max } ?? 0
            return p > t || q > t
        }
        reorderDue = others != lastOrderSignature || buried
        if reorderDue { lastOrderSignature = others; count(buried ? "reorder.buried" : "reorder") }
        var infoByID = [CGWindowID: WindowInfo](minimumCapacity: windows.count)
        for w in windows { infoByID[w.id] = w }

        let candidates = windows.map { $0.id }
        let tFilter = Date()
        PrivateWindowAPI.requestNotifications(for: candidates)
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
        self.count("sync.filter", seconds: Date().timeIntervalSince(tFilter))
        // The front window: the first suitable one, in z-order, that belongs to the active app.
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1
        let screens = NSScreen.screens
        // Displays showing a full-screen app's Space: no retro chrome there. The title bar
        // macOS slides down over a full-screen window is a small window of its own, not
        // screen-sized, and a bar or patch laid over it took the clicks meant for its lights —
        // the green one could not take the window out of full screen.
        fullScreenDisplays = Set(screens.compactMap { s in
            s.displayUUID.flatMap { skb_display_shows_fullscreen_space($0 as CFString) ? $0 : nil }
        })
        // A bar made while the Space was still changing can land on the Space being left: its
        // window is here and the bar is not. It is built again, on this one.
        for (wid, o) in Array(overlays) where index[wid] != nil && o.panel.isVisible && !o.panel.isOnActiveSpace {
            drop(for: wid)
        }
        var frontWID: CGWindowID = 0
        var suitable = Set<CGWindowID>()
        for i in 0..<count {
            let wid = outWID[i]
            guard let info = infoByID[wid] else { continue }
            if frontWID == 0, info.pid == frontPID {
                frontWID = wid
                if wid != frontWindowID {
                    // A title that came through Accessibility (no name on the window list) is
                    // asked for again when its window comes forward: a document or tab may
                    // have changed. (The WindowServer's front-change event names no window.)
                    if Self.refreshesTitle(titles[wid]?.title) { staleTitles.insert(wid) }
                    frontWindowID = wid
                }
            }
            if excluded.contains(info.bundleID) { continue }
            suitable.insert(wid)
            // A shaded window is parked in a corner; its bar stays where the window was.
            let placed = shaded[wid].map { WindowInfo(id: info.id, pid: info.pid, bounds: $0.frame, title: info.title,
                                                       ownerName: info.ownerName, bundleID: info.bundleID) } ?? info
            apply(placed, level: outLevel[i], style: style, isFront: wid == frontWID, screens: screens)
        }
        let lift = cover(of: frontWID).map { Self.mayLift(frontWID, cover: Self.quartz($0.frame), windows: windows, own: ownWindows().map { Self.quartz($0.frame) }) } ?? false
        setLifted(lift ? frontWID : 0)
        WindowBorderController.shared.setFront(frontWID)
        if let o = overlays[frontWID] { askPill(frontWID, pid: o.pid) }
        // A rolled-up window parked off screen may drop off the list; while it exists, its bar
        // stays — forgetting it would leave the window stranded in the corner.
        for wid in overlays.keys where !suitable.contains(wid) {
            if shaded[wid] != nil, PrivateWindowAPI.bounds(of: wid) != nil { continue }
            forget(wid)
        }
        if Date() >= nextPrune {
            nextPrune = Date().addingTimeInterval(30)
            pruneCaches(present: Set(infoByID.keys))
        }
    }

    /// The screen a window mostly sits on, in Quartz (top-left) coordinates.
    static func screen(for bounds: CGRect, screens: [NSScreen] = NSScreen.screens) -> NSScreen? {
        let top = primaryTop(screens)
        return screens.max(by: { quartz($0.frame, top).intersection(bounds).area < quartz($1.frame, top).intersection(bounds).area })
    }

    static func primaryTop(_ screens: [NSScreen] = NSScreen.screens) -> CGFloat {
        (screens.first(where: { $0.frame.origin == .zero }) ?? screens.first)?.frame.maxY ?? 0
    }

    static func quartz(_ r: NSRect, _ top: CGFloat = primaryTop()) -> CGRect {
        CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height)
    }

    /// A window the size of its own screen is native full screen (or as good as): leave it.
    static func isScreenSized(_ bounds: CGRect, screens: [NSScreen] = NSScreen.screens) -> Bool {
        guard let scr = screen(for: bounds, screens: screens) else { return false }
        return bounds.width >= scr.frame.width - 1 && bounds.height >= scr.frame.height - 1
    }

    private func apply(_ info: WindowInfo, level: Int32, style: Style, isFront: Bool, screens: [NSScreen]) {
        if let until = leaving[info.id] {
            if Date() < until { return }
            leaving.removeValue(forKey: info.id)
        }
        if Self.isScreenSized(info.bounds, screens: screens) { drop(for: info.id); return }
        if !fullScreenDisplays.isEmpty,
           let uuid = Self.screen(for: info.bounds, screens: screens)?.displayUUID, fullScreenDisplays.contains(uuid) {
            drop(for: info.id); return
        }
        var frame: NSRect
        var lights: [ChromeButtonKind: NSRect] = [:]
        var deadZoneWidth: CGFloat = 0
        let drawStyle = style
        if style.isBar {
            frame = Self.barFrame(for: info.bounds, style: style)
            deadZoneWidth = 0   // nothing native lies under a bar that sits above the window
            let offsets = lightOffsets(for: info)   // measured for the patch, not needed for the bar itself
            // AmigaOS gives a window only the gadgets it can use: the real buttons it has decide.
            if style == .amiga, let offsets { lights = offsets }
        } else {
            // The panel is just big enough for the three lights, wherever this window keeps
            // them; without the measurement there is nothing to draw.
            guard let offsets = lightOffsets(for: info) else {
                if Self.statsEnabled { print("[TitleBar] no light offsets for \(info.ownerName) wid=\(info.id) retry=\(String(describing: lightOffsetsRetry[info.id])) axRetry=\(String(describing: axWindowRetry[info.id]))") }
                drop(for: info.id); return
            }
            (frame, lights) = Self.lightsFrame(for: info.bounds, offsets: offsets)
        }
        let title = drawStyle.isBar ? title(for: info) : ""
        if drawStyle == .beos { frame.size.width = Self.beosTabWidth(title, max: frame.width) }
        let icon: NSImage?
        if drawStyle == .platinum {
            icon = Self.classicIcon(for: info.pid)   // the theme's icon, or its generic one
        } else if drawStyle == .os2 {
            // as the WarpCenter's tray: the theme's small drawing, else the Mac's own icon
            let pid = info.pid
            icon = KDEMenus.miniIcon(bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier, pid: pid)
        } else if drawStyle.isWindows && drawStyle != .win31 && drawStyle != .cde || drawStyle == .aqua && (XPAqua.isOn || MacLuna.isOn) {
            icon = Self.icon(for: info.pid)
        } else {
            icon = nil
        }
        let zoomed = zoomedTo[info.id] != nil
        let disabled = disabledLights[info.id] ?? []

        if let o = overlays[info.id] {
            // Coming to the front or leaving it is when a button's use tends to change.
            if MavericksLook.isActive || MacLuna.isOn, o.view.isFront != isFront { staleLights.insert(info.id) }
            o.bounds = info.bounds
            if o.panel.frame != frame { o.panel.setFrame(frame, display: false) }
            o.view.shaded = shaded[info.id] != nil
            if shaded[info.id] != nil {
                o.patch?.orderOut(nil)   // the real lights are in the corner with the window
                o.corner?.orderOut(nil)
            } else if style.isBar {
                makeRoom(for: o, info: info, screens: screens); updatePatch(o, info: info, isFront: isFront)
                updateCorner(o, info: info, isFront: isFront)
            }
            // The z-order is re-asserted on the WindowServer's reorder and front-change events
            // (`handleServerEvent`); here only when the level changed, and once every few
            // seconds as a safety net. Ordering every overlay every pass was most of the 7 ms a
            // sync cost, and 7 ms twice a second is a dropped frame in the dock's magnification.
            if o.level != level || reorderDue {
                o.level = level
                order(o, above: info.id)
            }
            o.view.configure(style: drawStyle, title: title, icon: icon, isFront: isFront, lights: lights,
                             deadZoneWidth: deadZoneWidth, zoomed: zoomed, disabled: disabled)
            return
        }
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // The panels take the mouse, always. A bar sits above the window, where nothing native
        // needs the click; the lights panel covers the real lights and a few points around them.
        // They used to ignore the mouse until something noticed the pointer arriving: first a
        // global mouse monitor (which cost the dock its smoothness), then a 25 Hz poll — and
        // a click in the 40 ms before the poll went to the real light underneath, so the
        // window minimised natively with our lights still sitting on it. The tracking area
        // gives the view its own hover now.
        // Not said for a Be tab: left unset, macOS takes the click where something is drawn and
        // hands it on to what lies behind where the panel is clear, between the tab and the buttons.
        if style != .beTab { panel.ignoresMouseEvents = false }
        panel.setAccessibilityElement(false)   // over another app's window: no "new window" for VoiceOver
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // Transient: Mission Control and Exposé leave it out. At the window's own (normal) level it
        // would otherwise count as a window of its own and stand there as a little strip beside
        // the real one. Spaces are no concern: the bars only exist for windows on screen.
        panel.collectionBehavior = [.ignoresCycle, .fullScreenAuxiliary, .transient]
        panel.animationBehavior = .none
        let view = TitleBarOverlayView(frame: NSRect(origin: .zero, size: frame.size))
        view.autoresizingMask = [.width, .height]
        var content: NSView = view
        if style == .aero {
            // Real Aero: the desktop behind the bar, blurred, with the tints painted over it.
            // The glass is a sibling under the drawing view, not a subview of it: a subview
            // would sit on top of what the view draws.
            let container = NSView(frame: view.bounds)
            let glass = AeroGlassView(frame: view.bounds)
            // The glass follows the bar's rounded top corners: the drawing view clips itself,
            // the glass needs a mask of the same outline (stretchable, so any width fits).
            glass.maskImage = TitleBarOverlayView.topCornersMask(radius: Self.barCornerRadius(for: .aero), height: frame.height)
            container.addSubview(glass)
            container.addSubview(view)
            content = container
        }
        view.configure(style: drawStyle, title: title, icon: icon, isFront: isFront, lights: lights,
                       deadZoneWidth: deadZoneWidth, zoomed: zoomed, disabled: disabled)
        view.onAction = { [weak self] kind in
            if style == .cde, kind == .close { self?.showCDEWindowMenu(info.id, pid: info.pid); return }
            if style == .os2, kind == .close { self?.showPMWindowMenu(info.id, pid: info.pid); return }
            self?.perform(kind, on: info.id, pid: info.pid)
        }
        view.onActivate = { [weak self] in self?.activate(info.id, pid: info.pid) }
        view.onWindowMenu = { [weak self] in self?.showBeWindowMenu(info.id, pid: info.pid) }
        view.onDrag = { [weak self] delta in self?.drag(info.id, pid: info.pid, by: delta) }
        view.onDragEnd = { [weak self] in self?.finishDrag() }
        view.onPress = { [weak self] in self?.press(info.id, pid: info.pid) }
        panel.contentView = content
        let o = Overlay(panel: panel, view: view, bounds: info.bounds, level: level, pid: info.pid)
        overlays[info.id] = o
        panel.orderFrontRegardless()
        order(o, above: info.id)
        if style.isBar {
            makeRoom(for: o, info: info, screens: screens); updatePatch(o, info: info, isFront: isFront)
            updateCorner(o, info: info, isFront: isFront)
        }
    }

    // MARK: - Room above, and the patch over the lights

    /// A window whose top edge leaves no room for the bar is moved down until there is: the
    /// bar is part of the window now, and no title bar ever went above the screen. Not while
    /// the user is dragging it with the bar, to avoid a tug of war.
    private func makeRoom(for o: Overlay, info: WindowInfo, screens: [NSScreen]) {
        // Not while a drag is on, ours or the app's own: moving a window the user is holding
        // is a tug of war.
        guard dragOrigin == nil, NSEvent.pressedMouseButtons == 0,
              let scr = Self.screen(for: info.bounds, screens: screens) else { return }
        let top = Self.primaryTop(screens)
        let usableTop = top - WorkArea.topEdge(of: scr)   // Quartz y of the first usable row (below the menu bar and the Workbench's screen bar)
        let need = usableTop + Self.stripHeight(style ?? .luna) - info.bounds.minY
        guard need > 0, !makingRoom.contains(info.id) else { return }
        if let next = axWindowRetry[info.id], Date() < next { return }
        var target = CGRect(x: info.bounds.minX, y: info.bounds.minY + need, width: info.bounds.width, height: info.bounds.height)
        // A window as tall as the screen would now end under the taskbar or the Dock: take the
        // overhang off its height, as far as the app allows.
        var usableBottom = top - scr.visibleFrame.minY
        if let bar = DockController.shared.currentBarFrame(), bar.intersects(scr.frame) {
            usableBottom = top - WorkArea.usable(visible: scr.visibleFrame, bar: bar).minY
        }
        let overhang = target.maxY - usableBottom
        if overhang > 0 { target.size.height = max(100, target.height - overhang) }
        // The move runs on the app's Accessibility queue: a slow app holds up its own window,
        // not the main thread.
        let wid = info.id, pid = info.pid, before = info.bounds, known = axWindows[wid], session = syncGeneration
        let bundleID = Self.bundleID(for: pid)
        makingRoom.insert(wid)
        // On disk BEFORE the window is touched: a crash during the move still finds the way back.
        let hadRecord = autoGeometry[wid] != nil
        if !hadRecord {
            autoGeometry[wid] = GeometryRecord(before: before, after: target, pid: pid, bundleID: bundleID)
            saveAutoGeometry()
        }
        Self.axQueue(pid).async {
            let w = known ?? Self.findAXWindow(wid, pid: pid)
            let reached = w.flatMap { Self.setFrame(target, of: $0) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.makingRoom.remove(wid)
                if let w, self.session(session) { self.axWindows[wid] = w }
                if w == nil { self.axWindowRetry[wid] = Date().addingTimeInterval(2) }
                // Where it really is now. Unreadable through Accessibility, the WindowServer says.
                // Untouched and no earlier move on record: nothing to put back. Otherwise the
                // record follows the window — unless the user moves or sizes it later, the way
                // back stays (then it is theirs to keep).
                switch Self.recordAfterMove(hadRecord: hadRecord, before: before, now: reached ?? PrivateWindowAPI.bounds(of: wid)) {
                case .drop: self.autoGeometry.removeValue(forKey: wid)
                case .update(let now): self.autoGeometry[wid]?.after = now
                case .keep: break
                }
                self.saveAutoGeometry()
                if !self.running { self.undoAutoGeometry() }   // stopped while it moved: straight back
            }
        }
    }
    private var makingRoom: Set<CGWindowID> = []
    private func session(_ s: Int) -> Bool { running && s == syncGeneration }

    enum RecordAction: Equatable { case drop, update(CGRect), keep }
    /// What the way-back record becomes once the move has run: a window that did not move (or
    /// is gone) needs none — unless an earlier move is on record; one that moved records where.
    static func recordAfterMove(hadRecord: Bool, before: CGRect, now: CGRect?) -> RecordAction {
        if !hadRecord, now.map({ roughlySame($0, before) }) ?? true { return .drop }
        return now.map { .update($0) } ?? .keep
    }

    /// Whether a put-back reached the old frame; anything less keeps the record.
    static func restored(_ reached: CGRect?, to before: CGRect) -> Bool { reached.map { roughlySame($0, before) } ?? false }

    /// A window `makeRoom` moved: where it was, where it went, and whose it is.
    struct GeometryRecord: Codable, Equatable {
        var before: CGRect
        var after: CGRect
        var pid: pid_t
        var bundleID: String
    }
    private var autoGeometry: [CGWindowID: GeometryRecord] = [:]
    static let geometryRecoveryKey = "titleBarAutoGeometry"

    private func saveAutoGeometry() {
        let d = UserDefaults.standard
        if autoGeometry.isEmpty {
            guard d.object(forKey: Self.geometryRecoveryKey) != nil else { return }
            d.removeObject(forKey: Self.geometryRecoveryKey)
        } else if let data = try? JSONEncoder().encode(Dictionary(uniqueKeysWithValues: autoGeometry.map { (String($0.key), $0.value) })) {
            d.set(data, forKey: Self.geometryRecoveryKey)
        }
        d.synchronize()   // a kill -9 right after the move must not lose the way back
    }

    static func decodeGeometry(_ data: Data) -> [CGWindowID: GeometryRecord] {
        guard let byID = try? JSONDecoder().decode([String: GeometryRecord].self, from: data) else { return [:] }
        return Dictionary(uniqueKeysWithValues: byID.compactMap { k, v in UInt32(k).map { (CGWindowID($0), v) } })
    }

    /// What a previous run moved and did not put back (it crashed, or was killed): taken over at
    /// start, so the windows go back where they really were when the bars go off. A window id
    /// now held by another app's window is not ours to touch.
    private func adoptGeometryRecords() {
        guard let data = UserDefaults.standard.data(forKey: Self.geometryRecoveryKey) else { return }
        for (wid, r) in Self.decodeGeometry(data) where autoGeometry[wid] == nil {
            guard PrivateWindowAPI.bounds(of: wid) != nil,
                  let app = NSRunningApplication(processIdentifier: r.pid),
                  r.bundleID.isEmpty || app.bundleIdentifier == r.bundleID else { continue }
            autoGeometry[wid] = r
        }
        saveAutoGeometry()
    }

    /// The bars are off at launch, but a crashed run left windows moved down: put them back.
    func restoreGeometryIfLeftOver() {
        guard !running, UserDefaults.standard.data(forKey: Self.geometryRecoveryKey) != nil else { return }
        adoptGeometryRecords()
        undoAutoGeometry()
    }

    /// Put back every window `makeRoom` moved, if it still sits where we left it. A window that
    /// is there but would not move (minimised, its app busy) keeps its record for the next try.
    private func undoAutoGeometry() {
        var keep: [CGWindowID: GeometryRecord] = [:]
        for (wid, g) in autoGeometry {
            guard let now = PrivateWindowAPI.bounds(of: wid), Self.roughlySame(now, g.after) else { continue }
            // Done only when it is back where it was: an app may take the size and refuse the
            // position, and that half is no way back.
            guard let w = axWindows[wid] ?? Self.findAXWindow(wid, pid: g.pid),
                  Self.restored(Self.axQueue(g.pid).sync(execute: { Self.setFrame(g.before, of: w) }), to: g.before)
            else { keep[wid] = g; continue }
        }
        autoGeometry = keep
        saveAutoGeometry()
    }

    /// Create or refresh the patch that hides the real lights. The sample is retaken when the
    /// window's front state changes, because the real bar changes colour with it.
    func updatePatch(_ o: Overlay, info: WindowInfo, isFront: Bool) {
        // No measurement (it failed, or the lights are gone): the real lights must take the very
        // next click, so a patch shown before lets the mouse through and hides at once.
        guard let offsets = lightOffsets[info.id], let close = offsets[.close] else { disarm(o, window: info.id); return }
        let last = offsets.values.map { $0.maxX }.max() ?? close.maxX
        let top = offsets.values.map { $0.minY }.min() ?? close.minY
        let bottom = offsets.values.map { $0.maxY }.max() ?? close.maxY
        // The patch: from just left of the close light to just right of the last one.
        let rel = CGRect(x: close.minX - 3, y: top - 2, width: last - close.minX + 6, height: bottom - top + 4)
        let quartz = CGRect(x: info.bounds.minX + rel.minX, y: info.bounds.minY + rel.minY, width: rel.width, height: rel.height)
        let frame = Self.appKitFrame(topLeft: quartz, height: quartz.height)
        var created = false
        if o.patch == nil {
            created = true
            let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            // The patch takes the mouse: a hover would otherwise reach the hidden green light,
            // whose "Move & Resize" popover would pop up out of nowhere. A click there behaves
            // like a click on the bar: it brings the window forward, and a drag moves it.
            // Until the first photograph arrives it stays invisible and lets the mouse through
            // to the real lights; then it takes the mouse.
            panel.ignoresMouseEvents = true
            panel.alphaValue = 0
            panel.setAccessibilityElement(false)   // no "new window" for VoiceOver
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.ignoresCycle, .fullScreenAuxiliary, .transient]   // not in Mission Control
            panel.animationBehavior = .none
            let v = LightsPatchView(frame: NSRect(origin: .zero, size: frame.size))
            v.autoresizingMask = [.width, .height]
            v.onActivate = o.view.onActivate
            v.onDrag = o.view.onDrag
            v.onDragEnd = o.view.onDragEnd
            v.onPress = o.view.onPress
            panel.contentView = v
            o.patch = panel
            o.patchView = v
            panel.orderFrontRegardless()
            if let h = handoff, h.fits(info), let image = h.image {
                v.image = image; o.patchBorrowed = true
                setAlpha(1, of: panel, window: info.id)
                panel.ignoresMouseEvents = false
            }
        } else if o.patch!.frame != frame {
            o.patch!.setFrame(frame, display: false)
        }
        // No photograph while a window is dragged or resized (Lastenheft 81, F02): it would be of
        // a bar on the move, and the capture costs most then. The sync after the button is let go takes it.
        if o.patchSampledFront != isFront, Date() >= o.sampleRetryAfter, Self.capturesAllowed(dragging: dragWindow != nil) {
            o.patchSampledFront = isFront; o.patchAskedAt = Date()
            // A strip of the real bar from the gap between the first two lights: plain on every
            // title bar, and away from the corner, which on a window opened before the bars went
            // on still curves and lets the desktop through.
            let gapStart = close.maxX + 2
            let gapEnd = (offsets[.minimize]?.minX ?? (close.maxX + 7)) - 2
            let sample = CGRect(x: gapStart, y: quartz.minY - info.bounds.minY, width: max(2, gapEnd - gapStart), height: quartz.height)   // in the window
            let wid = info.id
            // The photograph is of the window alone, so the patch can stay up while it is taken:
            // it no longer flickers off at every resample. Only the newest request may deliver:
            // two in flight (front, and back again) used to let whichever finished last win.
            o.sampleGeneration += 1
            let generation = o.sampleGeneration
            count("sample")
            NativeBarSampler.sample(sample, window: wid) { [weak self, weak requester = o] image in
                // The overlay that asked must still be the one on duty: a theme switch makes a
                // new overlay for the same window, whose own count starts at one again.
                guard let self, let o = self.overlays[wid], o === requester, o.sampleGeneration == generation else { return }
                guard let image else {
                    // No picture: the real lights stay visible and usable, and a later sync
                    // asks again, not before five seconds have passed.
                    o.patchSampledFront = nil
                    o.sampleRetryAfter = Date().addingTimeInterval(5)
                    self.count("sample.failed")
                    // A picture taken over from the tab before is still right: it stays.
                    guard !o.patchBorrowed else { return }
                    if let p = o.patch { self.setAlpha(0, of: p, window: wid) }
                    o.patch?.ignoresMouseEvents = true
                    return
                }
                o.patchView?.image = image; o.patchBorrowed = false
                if let p = o.patch { self.setAlpha(1, of: p, window: wid) }
                o.patch?.ignoresMouseEvents = false
            }
        }
        if created || reorderDue, let patch = o.patch { orderPatch(patch, above: info.id) }
    }

    /// Screen photographs wait while the mouse button is down (a drag or resize of ours or of the
    /// window's own) or one of our drags runs, and while Mission Control has the windows shrunken:
    /// the strip is given in the window's full size and would show another part of it.
    static func capturesAllowed(dragging: Bool, buttons: Int = NSEvent.pressedMouseButtons,
                                shrunken: Bool = MissionControlWatch.windowsAreShrunken) -> Bool { !dragging && buttons == 0 && !shrunken }

    /// Mission Control is noticed up to 0.4 s after it opens: a photograph asked for in the second
    /// before may already show a shrunken window and is taken again. Once it has closed and the
    /// windows are back in place, a sync takes what waited.
    func missionControl(open: Bool) {
        missionControlSettle?.invalidate(); missionControlSettle = nil
        guard running else { return }
        if open {
            let since = Date().addingTimeInterval(-1)
            for o in overlays.values {
                if o.patchAskedAt > since { o.sampleGeneration += 1; o.patchSampledFront = nil }
                if o.cornerAskedAt > since { o.cornerGeneration += 1; o.cornerSampledFront = nil }
            }
        } else {
            missionControlSettle = Timer.scheduledTimer(withTimeInterval: MissionControlWatch.settleTime + 0.05, repeats: false) { [weak self] _ in self?.sync() }
        }
    }
    private var missionControlSettle: Timer?

    /// The patch out of the way: clear, mouse through, its picture dropped, and any photograph
    /// still on its way thrown away when it comes (its generation is past).
    private func disarm(_ o: Overlay, window wid: CGWindowID) {
        guard let p = o.patch else { return }
        o.sampleGeneration += 1
        o.patchSampledFront = nil
        p.ignoresMouseEvents = true
        setAlpha(0, of: p, window: wid)
        o.patchView?.image = nil; o.patchBorrowed = false
    }

    private func orderPatch(_ patch: NSPanel, above target: CGWindowID) {
        count("order")
        patch.level = coverLevel(overlays[target]?.level ?? 0, of: target)
        if target == lifted { patch.orderFrontRegardless() } else { patch.order(.above, relativeTo: Int(target)) }
    }

    // MARK: The front window's cover, one level up

    /// Safari and Chrome raise their window at every tab switch, over the panel on its lights, and
    /// putting that back took 12 to 35 ms: the real lights flashed (measured 23.12.2026; 5 ms at
    /// best). So the front window's cover stands one level higher, where a raise does not reach
    /// it, for as long as nothing else lies over the lights: there it would show through.
    private var lifted: CGWindowID = 0

    private func coverLevel(_ level: Int32, of target: CGWindowID) -> NSWindow.Level {
        NSWindow.Level(rawValue: Int(level) + (target == lifted ? 1 : 0))
    }

    /// The panel over a window's lights: the patch under a bar, else the drawn lights themselves.
    private func cover(of wid: CGWindowID) -> NSPanel? {
        guard shaded[wid] == nil, let o = overlays[wid] else { return nil }
        return o.view.isBarPanel ? o.patch : o.panel
    }

    /// `windows` front to back: whether `wid`'s cover may stand above them all. RetroMac's own
    /// (`own`) count wherever they stand, as nobody reports when one of them is raised.
    static func mayLift(_ wid: CGWindowID, cover: CGRect, windows: [WindowInfo], own: [CGRect]) -> Bool {
        guard let i = windows.firstIndex(where: { $0.id == wid }) else { return false }
        return !windows[..<i].contains { $0.bounds.intersects(cover) } && !own.contains { $0.intersects(cover) }
    }

    private func setLifted(_ wid: CGWindowID) {
        guard wid != lifted else { return }
        let before = lifted
        lifted = wid
        for w in [before, wid] { if let o = overlays[w] { order(o, above: w) } }
    }

    /// RetroMac's own ordinary windows (Finder, folders, players), not the pieces put on other apps' windows.
    private func ownWindows() -> [NSWindow] {
        let pieces = Set(overlays.values.flatMap { [$0.panel, $0.patch, $0.corner].compactMap { $0 } }.map(ObjectIdentifier.init))
        return NSApp.windows.filter { $0.isVisible && $0.level == .normal && !pieces.contains(ObjectIdentifier($0)) }
    }

    /// One of our own windows moved or came up: over the lights, the cover steps down at once.
    private func ownWindowChanged(_ w: NSWindow?) {
        guard lifted != 0, let w, w.isVisible, w.level == .normal, let c = cover(of: lifted), w.frame.intersects(c.frame),
              ownWindows().contains(w) else { return }
        setLifted(0)
    }

    /// Directly above the target, at the target's level, so a buried window's bar is buried with
    /// it. AppKit's cross-application ordering does what the SkyLight transaction does for the
    /// border windows; the transaction itself leaves an AppKit window invisible.
    private func order(_ o: Overlay, above target: CGWindowID) {
        count("order")
        if target == lifted, !o.view.isBarPanel {
            o.panel.level = coverLevel(o.level, of: target)
            o.panel.orderFrontRegardless()
        } else {
            o.panel.level = NSWindow.Level(rawValue: Int(o.level))
            // Above the border window when there is one, so the bar is never under the frame.
            let anchor = WindowBorderController.shared.borderWindowID(for: target) ?? target
            o.panel.order(.above, relativeTo: Int(anchor))
        }
        // A rolled-up window's lights are parked in the corner with it: its patch stays out, or
        // every re-order showed it for a moment over the bar left behind.
        if let patch = o.patch, shaded[target] == nil { orderPatch(patch, above: target) }
        if let corner = o.corner, corner.isVisible {
            corner.level = o.panel.level
            corner.order(.below, relativeTo: Int(target))
        }
    }

    // MARK: - The rounded corners under a square bar

    /// Taller than any window corner macOS draws; behind the window, the rest of it never shows.
    static let cornerBandHeight: CGFloat = 28

    static func cornerFrame(for bounds: CGRect) -> NSRect {
        appKitFrame(topLeft: CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: cornerBandHeight),
                    height: cornerBandHeight)
    }

    /// Create or refresh the band behind the window's top. Its colour is the window's own,
    /// photographed from a strip across the middle of its top edge (away from the corners, the
    /// lights and the title), and taken again when the window goes to the front or back.
    private func updateCorner(_ o: Overlay, info: WindowInfo, isFront: Bool) {
        let frame = Self.cornerFrame(for: info.bounds)
        if o.corner == nil {
            let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true          // a click in the corner reaches what is behind
            panel.setAccessibilityElement(false)
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.ignoresCycle, .fullScreenAuxiliary, .transient]
            panel.animationBehavior = .none
            panel.alphaValue = 0                     // nothing shows until it has the window's colour
            o.corner = panel
        } else if o.corner!.frame != frame {
            o.corner!.setFrame(frame, display: false)
        }
        guard let corner = o.corner else { return }
        if !corner.isVisible {
            corner.level = o.panel.level
            corner.order(.below, relativeTo: Int(info.id))   // straight in behind, never over it
        }
        guard o.cornerSampledFront != isFront, Date() >= o.cornerRetryAfter, Self.capturesAllowed(dragging: dragWindow != nil) else { return }
        o.cornerSampledFront = isFront; o.cornerAskedAt = Date()
        count("corner.sample")
        let sample = CGRect(x: info.bounds.width / 2 - 20, y: 2, width: 40, height: 2)   // in the window
        o.cornerGeneration += 1
        let generation = o.cornerGeneration, wid = info.id
        NativeBarSampler.sample(sample, window: wid) { [weak self, weak requester = o] image in
            guard let self, let o = self.overlays[wid], o === requester, o.cornerGeneration == generation else { return }
            guard let image, let colour = Self.averageColour(of: image) else {
                // As the patch: asked again by a later sync, not before five seconds.
                o.cornerSampledFront = nil; o.cornerRetryAfter = Date().addingTimeInterval(5); self.count("corner.sample.failed"); return
            }
            o.corner?.backgroundColor = colour
            if let c = o.corner { self.setAlpha(1, of: c, window: wid) }
        }
    }

    /// The mean colour of a small picture, opaque.
    static func averageColour(of image: NSImage) -> NSColor? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return NSColor(srgbRed: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
    }

    /// Height of the bar above the window: the era's own, since nothing native has to be
    /// covered any more. Windows 95/98/Me: the 22 pt caption the theme's own windows use, and
    /// the 2 pt of face under it.
    static func stripHeight(_ style: Style) -> CGFloat {
        switch style {
        case .system6:  return 20
        case .system7:  return System7Chrome.barHeight
        case .platinum: return 22
        case .win31:    return 28   // the Program Manager's 26-pt caption and 2 pt of face
        case .cde:      return 20   // measured off Solaris 8: a 1 pt edge and a 19 pt bar
        case .photon:   return 21   // measured off QNX 6.2.1: black and #3F3F3F, then a 19 pt bar
        case .kde:      return 28   // kwm, KDE 1.1's 24 px a sixth up to sit with the taller taskbar
        case .os2:      return OS2Bar.rows * OS2Bar.u   // Warp 4's 18-pixel bar at the WarpCenter's scale
        case .gem:      return GEMOverlayBar.units * GEMChrome.scale   // the APPS window's 20-unit gadgets, at the desktop's resolution
        case .beos:     return 22
        case .beTab:    return BeLook.tabHeight
        case .nextstep: return 22
        case .amiga:    return AmigaChrome.barHeight   // measured off the 2008 AmigaOne screenshots
        case .win98:    return 24
        case .luna:     return 30
        case .aero:     return 30
        case .aqua:     return AquaChrome.barHeight
        case .snowLights, .fireLights: return 0   // sized from the real lights instead
        }
    }

    /// Quartz top-left global bounds → AppKit bottom-left frame of the strip along the top edge.
    static func appKitFrame(topLeft b: CGRect, height: CGFloat) -> NSRect {
        NSRect(x: b.minX, y: primaryTop() - b.minY - height, width: b.width, height: height)
    }

    /// The lights panel: the union of the three orbs plus a little air, and each orb's rect
    /// inside it.
    static func lightsFrame(for bounds: CGRect, offsets: [ChromeButtonKind: CGRect]) -> (NSRect, [ChromeButtonKind: NSRect]) {
        let orb = lightDiameter
        let pad: CGFloat = 3
        // A point above the real buttons' centres: on them the gel orbs, whose highlight sits
        // high and shadow low, read as hanging a little below the title (seen by Maik).
        let offsets = offsets.mapValues { $0.offsetBy(dx: 0, dy: -1) }
        let rects = offsets.map { NSRect(x: $0.value.midX - orb / 2, y: $0.value.midY - orb / 2, width: orb, height: orb) }
        let union = rects.reduce(NSRect.null) { $0.union($1) }.insetBy(dx: -pad, dy: -pad)
        let frame = appKitFrame(topLeft: CGRect(x: bounds.minX + union.minX, y: bounds.minY + union.minY,
                                                width: union.width, height: union.height), height: union.height)
        var lights: [ChromeButtonKind: NSRect] = [:]
        for (kind, r) in offsets {
            lights[kind] = NSRect(x: r.midX - orb / 2 - union.minX, y: r.midY - orb / 2 - union.minY, width: orb, height: orb)
        }
        return (frame, lights)
    }

    /// The bar's frame: a strip of the theme's height directly above the window, as wide as
    /// the window. The border, when on, frames window and bar together.
    ///
    /// macOS draws a hairline round every window just outside its bounds (part of the shadow;
    /// a window captured without one has none), so on screen the window is a point wider than
    /// it says. The Platinum bar's own black frame line stands on that hairline — a point out
    /// on each side — or the bar reads as set in from the window under it. Not when the window
    /// border is on: it covers the hairline, and window and bar share the border.
    /// BeOS's tab is only as wide as the title it carries (with the two boxes), never wider than
    /// the window; beside it the desktop shows. The panel is cut to it, so a click beside the
    /// tab reaches whatever is there.
    static let beosFont = NSFont(name: "Helvetica-Bold", size: 12) ?? .boldSystemFont(ofSize: 12)
    static func beosTabWidth(_ title: String, max w: CGFloat) -> CGFloat {
        // Air beside the title as on R5: the tab was never cut tight to its text.
        min(w, max(120, ((title as NSString).size(withAttributes: [.font: beosFont]).width + 84).rounded(.up)))
    }
    static func barFrame(for bounds: CGRect, style: Style, overhang: CGFloat? = nil) -> NSRect {
        let h = stripHeight(style)
        let overhang = overhang ?? platinumOverhang(for: style)
        return appKitFrame(topLeft: CGRect(x: bounds.minX - overhang, y: bounds.minY - h, width: bounds.width + 2 * overhang, height: h), height: h)
    }
    static func platinumOverhang(for style: Style) -> CGFloat {
        style == .platinum && !AppSettings.shared.themeWindowBorders ? 1 : 0
    }

    // MARK: - Events from the WindowServer (forwarded by WindowBorderController)

    // MARK: Diagnostics (RETROMAC_TITLEBAR_STATS=1): event and sync rates, logged every 10 s.
    private static let statsEnabled: Bool = {
        guard ProcessInfo.processInfo.environment["RETROMAC_TITLEBAR_STATS"] != nil else { return false }
        setvbuf(stdout, nil, _IOLBF, 0) // the lines must reach a log file while it runs
        return true
    }()
    private var stats: [String: Int] = [:]
    private var statsSince = Date()
    private var statsTime: [String: Double] = [:]
    private func count(_ key: String, seconds: Double = 0) {
        guard Self.statsEnabled else { return }
        stats[key, default: 0] += 1
        statsTime[key, default: 0] += seconds
        if Date().timeIntervalSince(statsSince) >= 10 {
            let line = stats.sorted { $0.key < $1.key }.map { k, v in
                let t = statsTime[k] ?? 0
                return t > 0 ? String(format: "%@=%d(%.1fms avg)", k, v, t / Double(v) * 1000) : "\(k)=\(v)"
            }.joined(separator: " ")
            print("[TitleBar] stats/10s overlays=\(overlays.count) \(line)")
            stats.removeAll(); statsTime.removeAll(); statsSince = Date()
        }
    }

    // MARK: Moving the bars with their windows

    /// Bars moved through SkyLight while their window moves, and where to: AppKit's idea of
    /// their frame lags until the move comes to rest (`appKitBefore` is what it held then).
    private var movedBehindAppKit: [ObjectIdentifier: (panel: NSPanel, origin: NSPoint, appKitBefore: NSPoint)] = [:]
    private var appKitCatchUp: Timer?

    private func origin(of panel: NSPanel) -> NSPoint {
        movedBehindAppKit[ObjectIdentifier(panel)]?.origin ?? panel.frame.origin
    }

    /// Move a bar and its light patch with their window. Through one SkyLight transaction,
    /// so they reach the screen in the same frame and skip AppKit's bookkeeping on each event
    /// of a drag; AppKit is told where they are once the window has come to rest.
    private func move(_ moves: [(NSPanel, NSPoint)]) {
        guard !moves.isEmpty else { return }
        let top = Self.primaryTop()
        var wids: [UInt32] = [], points: [CGPoint] = []
        for (panel, origin) in moves {
            wids.append(UInt32(panel.windowNumber))
            points.append(CGPoint(x: origin.x, y: top - origin.y - panel.frame.height))
            let key = ObjectIdentifier(panel)
            movedBehindAppKit[key] = (panel, origin, movedBehindAppKit[key]?.appKitBefore ?? panel.frame.origin)
        }
        skb_move_many(wids, points, Int32(wids.count))
        appKitCatchUp?.invalidate()
        appKitCatchUp = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in
            guard let self else { return }
            // A bar AppKit has placed since (a resize, a sync) is already where AppKit put it.
            for m in self.movedBehindAppKit.values where m.panel.frame.origin == m.appKitBefore {
                m.panel.setFrameOrigin(m.origin)
            }
            self.movedBehindAppKit.removeAll()
        }
    }

    func handleServerEvent(event: UInt32, wid: CGWindowID) {
        guard running else { return }
        count("event\(event)")
        switch event {
        case PrivateWindowAPI.EVENT_WINDOW_MOVE, PrivateWindowAPI.EVENT_WINDOW_RESIZE:
            // A rolled-up window is parked out of sight and its bar stays where the window
            // was: the parking move (and any later one) must not carry the bar along.
            guard shaded[wid] == nil else { return }
            guard let o = overlays[wid], let style else { return }
            if outlinesNativeMove { outline(wid, o, style: style); return }
            guard let g = PrivateWindowAPI.bounds(of: wid) else { forget(wid); return }
            let previous = o.bounds
            o.bounds = g
            var f: NSRect
            var moves: [(NSPanel, NSPoint)] = []
            if o.view.isBarPanel {
                f = Self.barFrame(for: g, style: style)
                if let corner = o.corner {
                    let cf = Self.cornerFrame(for: g)
                    if cf.size == corner.frame.size { if cf.origin != origin(of: corner) { moves.append((corner, cf.origin)) } }
                    else { corner.setFrame(cf, display: false) }   // same window, same colour: no new sample, no gap
                }
                if style == .beos { f.size.width = Self.beosTabWidth(o.view.currentTitle, max: f.width) }
                if let patch = o.patch {
                    let d = CGPoint(x: g.minX - previous.minX, y: g.minY - previous.minY)
                    let at = origin(of: patch)
                    if d != .zero { moves.append((patch, NSPoint(x: at.x + d.x, y: at.y - d.y))) }
                    // The bar behind the lights may look different where the window now sits
                    // (another display, a different backdrop through a translucent bar): take
                    // the photograph again once the window has come to rest.
                    o.patchSampledFront = nil
                    resampleTimer?.invalidate()
                    resampleTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in self?.sync() }
                }
            } else if let offsets = lightOffsets[wid] {
                f = Self.lightsFrame(for: g, offsets: offsets).0   // the lights do not move inside the window
            } else { return }
            if event == PrivateWindowAPI.EVENT_WINDOW_RESIZE, previous.size != g.size {
                // The lights sit where the title bar puts them, and a resize can rebuild that
                // (a toolbar collapsing, Safari's tab bar): measure again once the window has
                // come to rest, not on every frame of the drag.
                remeasurePending.insert(wid)
                remeasureTimer?.invalidate()
                remeasureTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
                    guard let self else { return }
                    for w in self.remeasurePending where self.overlays[w] != nil { self.staleLights.insert(w) }
                    self.remeasurePending.removeAll()
                    self.sync()
                }
            }
            if f.size == o.panel.frame.size {
                if f.origin != origin(of: o.panel) { moves.append((o.panel, f.origin)) }   // a move: no redraw
                move(moves)
            } else {
                // A resize (maximise, restore): the bar's place through SkyLight at once, its new
                // size through AppKit, which can take a moment; it no longer trails the window.
                if f.origin != origin(of: o.panel) { moves.append((o.panel, f.origin)) }
                move(moves)
                if o.panel.frame != f {
                    movedBehindAppKit.removeValue(forKey: ObjectIdentifier(o.panel))
                    o.panel.setFrame(f, display: false)
                    o.view.needsDisplay = true
                }
            }
        case PrivateWindowAPI.EVENT_WINDOW_MINIMIZE:
            forget(wid)
        case PrivateWindowAPI.EVENT_WINDOW_DESTROY:
            // Also sent for a window that only left a Space: that one keeps what is known about it.
            if PrivateWindowAPI.bounds(of: wid) == nil { forget(wid) } else { sync() }
        case PrivateWindowAPI.EVENT_WINDOW_REORDER, PrivateWindowAPI.EVENT_FRONT_CHANGE:
            // Another window comes up, or another app: the lifted cover must not show through it.
            // The lifted window's own raise (a tab switch) changes nothing.
            if lifted != 0, wid != lifted,
               wid != 0 || NSWorkspace.shared.frontmostApplication?.processIdentifier != overlays[lifted]?.pid { lifted = 0 }
            for (target, o) in overlays { order(o, above: target) }
            sync()   // the front window changed, and with it which bar draws active
        case PrivateWindowAPI.EVENT_WINDOW_CREATE, PrivateWindowAPI.EVENT_WINDOW_SHOWN:
            sync()
        default: break
        }
    }

    // MARK: Outline while a window moves by its own title bar

    /// Windows whose bar, patch, corner and border are put away while they move.
    private var outlined: [CGWindowID: [ObjectIdentifier: CGFloat]] = [:]
    private var outlineSettle: Timer?
    private var settlingOutline = false

    /// Outline mode, and the user holding the window: an app's own move (or ours, after an
    /// outline drag is released) happens with the button up and keeps the bars as they are.
    private var outlinesNativeMove: Bool {
        AppSettings.shared.titleBarDragMode == "outline" && !settlingOutline
            && dragWindow == nil && (NSEvent.pressedMouseButtons & 1) == 1
    }

    /// The window moves: its decorations step aside and the era's outline follows it instead —
    /// nothing is left trailing a frame behind. They come back once it has come to rest.
    private func outline(_ wid: CGWindowID, _ o: Overlay, style: Style) {
        guard let g = PrivateWindowAPI.bounds(of: wid) else { return }
        if outlined[wid] == nil {
            var alphas: [ObjectIdentifier: CGFloat] = [:]
            for p in [o.panel, o.patch, o.corner].compactMap({ $0 }) { alphas[ObjectIdentifier(p)] = p.alphaValue; p.alphaValue = 0 }
            outlined[wid] = alphas
            WindowBorderController.shared.setBorderHidden(wid, true)
        }
        let h = style.isBar ? Self.stripHeight(style) : 0, over = Self.platinumOverhang(for: style)
        let quartz = CGRect(x: g.minX - over, y: g.minY - h, width: g.width + 2 * over, height: g.height + h)
        DragOutline.shared.show(Self.appKitFrame(topLeft: quartz, height: quartz.height), windows: style.isWindows)
        outlineSettle?.invalidate()
        outlineSettle = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in self?.settleOutline() }
    }

    /// Every alpha a photograph or a sync would set goes through here: while the window is
    /// outlined the value is kept for when the decorations come back, not shown now.
    private func setAlpha(_ a: CGFloat, of panel: NSPanel, window wid: CGWindowID) {
        if outlined[wid] != nil { outlined[wid]?[ObjectIdentifier(panel)] = a } else { panel.alphaValue = a }
    }

    /// Bars off while windows were outlined: the outline goes, the borders are let back.
    private func endOutlines() {
        outlineSettle?.invalidate(); outlineSettle = nil
        DragOutline.shared.hide()
        for wid in outlined.keys { WindowBorderController.shared.setBorderHidden(wid, false) }
        outlined.removeAll()
    }

    private func settleOutline() {
        // Held still without letting go: the outline waits.
        if (NSEvent.pressedMouseButtons & 1) == 1 {
            outlineSettle = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in self?.settleOutline() }
            return
        }
        DragOutline.shared.hide()
        let done = outlined
        outlined.removeAll()
        settlingOutline = true
        for (wid, alphas) in done {
            handleServerEvent(event: PrivateWindowAPI.EVENT_WINDOW_MOVE, wid: wid)   // everything to where the window is now
            if let o = overlays[wid] {
                // A panel made while outlined (no photograph yet) keeps the alpha it was made with.
                for p in [o.panel, o.patch, o.corner].compactMap({ $0 }) { p.alphaValue = alphas[ObjectIdentifier(p)] ?? p.alphaValue }
            }
            WindowBorderController.shared.setBorderHidden(wid, false)
        }
        settlingOutline = false
    }

    /// Take the overlay away; what was learnt about the window stays. A window that gave no
    /// measurement keeps its retry schedule this way — dropping that with the overlay meant the
    /// next sync asked again at once, every second, for every window without buttons.
    func drop(for wid: CGWindowID) {
        if dragWindow == wid { endDrag() }
        if dragTarget?.wid == wid { dragTarget = nil }   // the window is gone: no late move
        zoomedFrom.removeValue(forKey: wid)
        zoomedTo.removeValue(forKey: wid)
        if lifted == wid { lifted = 0 }
        guard let o = overlays[wid] else { return }
        if let offsets = lightOffsets[wid] {
            handoff = Handoff(pid: o.pid, bounds: o.bounds, offsets: offsets, disabled: disabledLights[wid], image: o.patchView?.image, at: Date())
        }
        // Alpha first: an orderOut on a panel ordered relative to another app's window can take
        // the WindowServer a few hundred milliseconds to honour, and the lights sat over the
        // minimise genie for exactly that long. Alpha is immediate.
        o.panel.alphaValue = 0
        o.patch?.alphaValue = 0
        o.corner?.alphaValue = 0   // the band behind a square bar, the window's colour: it looked like the bar left standing
        o.panel.orderOut(nil)
        o.patch?.orderOut(nil)
        o.corner?.orderOut(nil)
        overlays.removeValue(forKey: wid)
    }

    /// A tab switch swaps one window for another of the same app in the same frame (macOS keeps
    /// every tab a window of its own): the newcomer takes over the lights' measurement and the
    /// patch's picture of the one just gone, so the real lights do not show while it is measured
    /// and photographed again.
    struct Handoff {
        let pid: pid_t, bounds: CGRect, offsets: [ChromeButtonKind: CGRect], disabled: Set<ChromeButtonKind>?, image: NSImage?, at: Date
        func fits(_ info: WindowInfo, now: Date = Date()) -> Bool {
            pid == info.pid && now.timeIntervalSince(at) < 1.5
                && abs(bounds.minX - info.bounds.minX) < 1 && abs(bounds.minY - info.bounds.minY) < 1
                && abs(bounds.width - info.bounds.width) < 1 && abs(bounds.height - info.bounds.height) < 1
        }
    }
    private(set) var handoff: Handoff?

    /// A window on its way out by our hand (close, minimise): the overlay goes now, and the
    /// next second's syncs leave the window alone — its genie is still on screen, and a fresh
    /// measurement would put the lights straight back over the shrinking picture.
    private var leaving: [CGWindowID: Date] = [:]
    private func leave(_ wid: CGWindowID) {
        leaving[wid] = Date().addingTimeInterval(1)
        forget(wid)
        WindowBorderController.shared.windowIsLeaving(wid)   // the frame would trail the genie too
    }

    /// The window is gone (closed, minimised, off the list): overlay and every cache with it.
    func forget(_ wid: CGWindowID) {
        // A rolled-up window that still exists keeps its way back: only its caches go. (Off
        // this Space it drops off the window lists, and closing any other window sent every
        // window not listed through here.)
        if shaded[wid] != nil {
            if PrivateWindowAPI.bounds(of: wid) != nil { drop(for: wid); return }
            forgetShade(wid)
        }
        drop(for: wid)
        // autoGeometry stays: a minimised window still has to go back where it was. It goes
        // only with the window itself (pruneCaches) or once it is put back.
        lightOffsets.removeValue(forKey: wid)
        staleLights.remove(wid)
        disabledLights.removeValue(forKey: wid)
        lightOffsetsRetry.removeValue(forKey: wid)
        titles.removeValue(forKey: wid); staleTitles.remove(wid)
        axWindows.removeValue(forKey: wid)
        pillAsked.removeValue(forKey: wid)
    }

    /// What is known about windows that no longer exist. `forget` runs for windows that had a
    /// bar; a window that never had one (screen-sized, excluded, dropped) but was measured or
    /// asked about kept its entries for the rest of the session, one more set for every such
    /// window ever opened. Every 30 s, every window-keyed cache is checked against the
    /// WindowServer: an id it no longer knows is gone for good. A window merely off this list
    /// (another space, minimised) still exists and keeps what was learnt about it.
    private var nextPrune = Date.distantPast
    private func pruneCaches(present: Set<CGWindowID>) {
        var known = Set(axWindows.keys).union(titles.keys).union(lightOffsets.keys)
            .union(lightOffsetsRetry.keys).union(autoGeometry.keys).union(axWindowRetry.keys)
            .union(leaving.keys).union(zoomedFrom.keys).union(zoomedTo.keys)
        known.subtract(present)
        known.subtract(overlays.keys)
        let now = Date()
        for wid in known where PrivateWindowAPI.bounds(of: wid) == nil {
            forget(wid)
            if autoGeometry.removeValue(forKey: wid) != nil { saveAutoGeometry() }
            axWindowRetry.removeValue(forKey: wid)
            if let until = leaving[wid], until < now { leaving.removeValue(forKey: wid) }
        }
    }

    /// A window came back from the Dock: give it its bar again without waiting for the poll.
    func resync() { sync() }

    /// Drop every bar whose window is not in `onScreen` (a closed window, reported through AX).
    func dropAll(notIn onScreen: Set<CGWindowID>) {
        for wid in overlays.keys where !onScreen.contains(wid) {
            if shaded[wid] != nil, PrivateWindowAPI.bounds(of: wid) != nil { continue }   // parked, not gone
            forget(wid)
        }
    }

    // MARK: - Mouse routing

    // MARK: - Driving the real window (Accessibility)

    /// The window being dragged by its bar and where it stood when the drag began (Quartz,
    /// top-left). Keyed to the window, set afresh on every press: a mouse-up that never
    /// arrived (the bar rebuilt under the pointer) can no longer leave a stale origin that
    /// throws the next drag — of this window or another — somewhere else.
    private var dragOrigin: CGPoint?
    private var dragWindow: CGWindowID?
    /// The latest position asked for while the previous one is still being set: drags are
    /// coalesced, the app gets the newest point and never a queue of old ones.
    /// Keyed to its window: a position set on the queue for one drag never lands on another.
    private var dragTarget: (wid: CGWindowID, point: CGPoint)?
    private var dragSetting = false
    /// Where an outline drag will put its window on release.
    private var outlineDrop: (wid: CGWindowID, point: CGPoint)?

    static let lightDiameter: CGFloat = 15   // a hair over the real 14, so nothing of them shows

    /// Where the three real lights sit, relative to the window's top-left corner — the
    /// corner as Accessibility reports it in the same breath as the buttons, so a window still
    /// sliding into place gives the same answer as one at rest. Measured once per window:
    /// during a drag the app answers Accessibility slowly, and a re-measure then (nine round
    /// trips at up to half a second each) was the four seconds the lights took to catch up.
    private var lightOffsets: [CGWindowID: [ChromeButtonKind: CGRect]] = [:]
    /// The buttons of a window that its app has switched off, as of the last measurement. Only
    /// OS X 10.9 draws them apart, and a click asks again (`perform`): this one may be old.
    private var disabledLights: [CGWindowID: Set<ChromeButtonKind>] = [:]
    /// Measurements to take again. The old one stays in use until the new one is in: thrown away
    /// first, the lights went off the window for that moment after every resize (GitHub #21).
    private var staleLights: Set<CGWindowID> = []
    /// A window that gave no answer is asked again after 1, 2, 4 … 30 s, not every sync: with
    /// a hung app each ask costs the full timeout.
    private var lightOffsetsRetry: [CGWindowID: (next: Date, failures: Int)] = [:]

    /// Accessibility reads run here, one at a time, never on the main thread: an app that
    /// does not answer (Citrix, a process stopped in the debugger) costs its 0.5 s timeout on
    /// this queue, not in the dock's magnification. Results come back to main, where all the
    /// state lives. User actions (close, zoom, drag) stay on main: their wait is the user's.
    /// One serial Accessibility queue per app: an app that hangs holds up only its own
    /// requests (each may wait the half-second timeout), not every other window's bar. Order
    /// within an app stays as sent — a park still queued runs before the unroll after it.
    private static var axQueues: [pid_t: DispatchQueue] = [:]
    private static let axQueuesLock = NSLock()
    static func axQueue(_ pid: pid_t) -> DispatchQueue {
        axQueuesLock.lock(); defer { axQueuesLock.unlock() }
        if let q = axQueues[pid] { return q }
        let q = DispatchQueue(label: "com.retromac.titlebar.ax.\(pid)", qos: .userInitiated)
        axQueues[pid] = q
        return q
    }
    /// The queue of the app a window element belongs to.
    static func axQueue(for w: AXUIElement) -> DispatchQueue {
        var pid: pid_t = 0
        AXUIElementGetPid(w, &pid)
        return axQueue(pid)
    }
    /// For work across many apps at once (Rescue Desktop's sweep, the work-area watch).
    static let sharedAXQueue = DispatchQueue(label: "com.retromac.titlebar.ax", qos: .userInitiated)
    static func dropAXQueue(_ pid: pid_t) {
        axQueuesLock.lock(); axQueues.removeValue(forKey: pid); axQueuesLock.unlock()
    }
    private var measuring: Set<CGWindowID> = []
    private var fetchingTitle: Set<CGWindowID> = []

    /// Whether an answer that comes back from the Accessibility queue still applies: the same
    /// run of the bars (not one stopped and started since) and the window still that app's.
    private func belongs(_ wid: CGWindowID, pid: pid_t, session: Int) -> Bool {
        guard running, session == syncGeneration else { return false }
        if let o = overlays[wid] { return o.pid == pid }
        // No bar (yet): a window measured before its first bar, or one closed meanwhile. Only
        // the first may fill the caches; a closed one would sit in them until the next prune.
        return PrivateWindowAPI.bounds(of: wid) != nil
    }

    private func lightOffsets(for info: WindowInfo) -> [ChromeButtonKind: CGRect]? {
        if lightOffsets[info.id] == nil, let h = handoff, h.fits(info) {
            lightOffsets[info.id] = h.offsets; disabledLights[info.id] = h.disabled
        }
        let cached = lightOffsets[info.id]
        if cached != nil, !staleLights.contains(info.id) { return cached }
        if cached == nil, let r = lightOffsetsRetry[info.id], Date() < r.next { return nil }
        guard !measuring.contains(info.id) else { return cached }   // one request in flight per window
        measuring.insert(info.id)
        staleLights.remove(info.id)   // now, not with the answer: a resize meanwhile asks once more
        let wid = info.id, pid = info.pid, known = axWindows[wid], session = syncGeneration, luna = MacLuna.isOn, mavericks = MavericksLook.isActive || luna
        Self.axQueue(pid).async {
            let w = known ?? Self.findAXWindow(wid, pid: pid)
            let measured = w.flatMap { Self.measureLights(of: $0, fallbackOrigin: info.bounds.origin, enabled: mavericks) }
            let offsets = measured?.offsets
            var off = mavericks && w != nil ? measured?.disabled ?? [] : nil
            // Luna draws all three; one the window does not have is as little use as one switched off.
            if luna, let offsets { off?.formUnion([.close, .minimize, .zoom].filter { offsets[$0] == nil }) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.measuring.remove(wid)
                guard self.belongs(wid, pid: pid, session: session) else { return }
                if let w { self.axWindows[wid] = w }
                if let offsets {
                    self.lightOffsets[wid] = offsets
                    self.disabledLights[wid] = off
                    self.lightOffsetsRetry.removeValue(forKey: wid)
                } else {
                    self.lightOffsets.removeValue(forKey: wid)   // no lights any more, or no answer: as before the first one
                    self.noteOffsetsFailure(wid)
                }
                self.sync()
            }
        }
        return cached
    }

    /// The three lights relative to the window's top-left corner, the corner taken from the
    /// same source as the buttons so a window still sliding into place gives one answer. Four
    /// Accessibility round trips (Lastenheft 81, F04): the window's corner and its three buttons
    /// in one, then each button's place and size, and whether it is enabled when asked, in one each.
    static func measureLights(of w: AXUIElement, fallbackOrigin: CGPoint, enabled: Bool = false)
        -> (offsets: [ChromeButtonKind: CGRect], disabled: Set<ChromeButtonKind>)? {
        let kinds: [ChromeButtonKind] = [.close, .minimize, .zoom]
        guard let top = readAttributes(w, [kAXPositionAttribute, kAXCloseButtonAttribute, kAXMinimizeButtonAttribute, kAXZoomButtonAttribute]) else { return nil }
        var origin = fallbackOrigin
        if let v = top[0], let p = point(v) { origin = p }
        var out: [ChromeButtonKind: CGRect] = [:], disabled = Set<ChromeButtonKind>()
        let asked = enabled ? [kAXPositionAttribute, kAXSizeAttribute, kAXEnabledAttribute] : [kAXPositionAttribute, kAXSizeAttribute]
        for (kind, ref) in zip(kinds, top.dropFirst()) {
            guard let ref, CFGetTypeID(ref) == AXUIElementGetTypeID(),
                  let v = readAttributes(ref as! AXUIElement, asked),
                  let pv = v[0], let p = point(pv), let sv = v[1] else { continue }
            var sz = CGSize.zero
            guard CFGetTypeID(sv) == AXValueGetTypeID(), AXValueGetValue(sv as! AXValue, .cgSize, &sz), sz.width > 0 else { continue }
            out[kind] = CGRect(x: p.x - origin.x, y: p.y - origin.y, width: sz.width, height: sz.height)
            if enabled, (v[2] as? Bool) == false { disabled.insert(kind) }   // no answer counts as enabled
        }
        return out[.close] != nil ? (out, disabled) : nil
    }

    private static func point(_ v: CFTypeRef) -> CGPoint? {
        var p = CGPoint.zero
        guard CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetValue(v as! AXValue, .cgPoint, &p) else { return nil }
        return p
    }

    /// Several attributes of one element in one Accessibility round trip; one the element lacks
    /// comes back nil. Tests put a counting reader here.
    static var readAttributes: (AXUIElement, [String]) -> [CFTypeRef?]? = { element, names in
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, names as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &values) == .success,
              let list = values as [AnyObject]?, list.count == names.count else { return nil }
        return list.map { v -> CFTypeRef? in
            if CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetType(v as! AXValue) == .axError { return nil }
            return v
        }
    }

    /// Whether the app lets this button of its window be pressed; no answer counts as yes.
    private static func isEnabled(_ kind: ChromeButtonKind, of w: AXUIElement) -> Bool {
        let attr = kind == .close ? kAXCloseButtonAttribute : kind == .minimize ? kAXMinimizeButtonAttribute : kAXZoomButtonAttribute
        var button: CFTypeRef?, on: CFTypeRef?
        guard AXUIElementCopyAttributeValue(w, attr as CFString, &button) == .success, let button,
              AXUIElementCopyAttributeValue(button as! AXUIElement, kAXEnabledAttribute as CFString, &on) == .success else { return true }
        return (on as? Bool) != false
    }

    private func noteOffsetsFailure(_ wid: CGWindowID) {
        let failures = lightOffsetsRetry[wid]?.failures ?? 0
        lightOffsetsRetry[wid] = (Date().addingTimeInterval(min(30, pow(2, Double(failures)))), failures + 1)
    }

    /// The app's window element for a window number. Pure Accessibility, safe on any thread.
    static func findAXWindow(_ wid: CGWindowID, pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &ref) == .success,
              let wins = ref as? [AXUIElement] else { return nil }
        for w in wins {
            var id: CGWindowID = 0
            if axUIElementGetWindow?(w, &id) == .success, id == wid { return w }
        }
        return nil
    }

    private var axWindowRetry: [CGWindowID: Date] = [:]

    /// For the user's actions on the main thread: the cached element, or one lookup with a
    /// 2 s pause after a miss.
    private func axWindow(_ wid: CGWindowID, pid: pid_t) -> AXUIElement? {
        if let cached = axWindows[wid] { return cached }
        if let next = axWindowRetry[wid], Date() < next { return nil }
        axWindowRetry[wid] = Date().addingTimeInterval(2)   // a miss is not asked about again for 2 s
        guard let w = Self.findAXWindow(wid, pid: pid) else { return nil }
        axWindows[wid] = w
        axWindowRetry.removeValue(forKey: wid)
        return w
    }

    /// Whether a cached title (nil = none cached, or a failure entry) is worth asking for again.
    static func refreshesTitle(_ cached: String?) -> Bool { cached != nil }

    /// Titles the window list did not carry, fetched through Accessibility once and kept. A
    /// window that yields none is asked again after 1, 2, 4 … 30 seconds, not twice a second.
    private struct TitleEntry { var title: String?; var nextTry: Date; var failures: Int }
    private var titles: [CGWindowID: TitleEntry] = [:]
    /// Titles that may have changed (the app said so, or the window came forward): the last one
    /// stays on the bar until the new answer is in, so the bar never flashes the app's name.
    private var staleTitles = Set<CGWindowID>()

    /// The app renamed a window (a tab or a document changed): its title is asked for again,
    /// and one sync a moment later puts it up, however many renames came meanwhile.
    func titleChanged(_ wid: CGWindowID) {
        guard running, overlays[wid] != nil else { return }
        if titles[wid]?.title != nil { staleTitles.insert(wid) }
        guard !titleSyncDue else { return }
        titleSyncDue = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.titleSyncDue = false; self?.sync() }
    }
    private var titleSyncDue = false

    private func title(for info: WindowInfo) -> String {
        if !info.title.isEmpty { titles.removeValue(forKey: info.id); staleTitles.remove(info.id); return info.title }
        let last = titles[info.id]?.title
        if let e = titles[info.id] {
            if let t = e.title, !staleTitles.contains(info.id) { return t }
            if e.title == nil, Date() < e.nextTry { return info.ownerName }
        }
        // One request at a time per window; the app's queue answers in order, so a rename that
        // comes meanwhile is asked for after it and the last answer is the newest title.
        guard !fetchingTitle.contains(info.id) else { return last ?? info.ownerName }
        fetchingTitle.insert(info.id)
        staleTitles.remove(info.id)
        let wid = info.id, pid = info.pid, known = axWindows[wid], session = syncGeneration
        Self.axQueue(pid).async {
            let w = known ?? Self.findAXWindow(wid, pid: pid)
            var title: String?
            if let w {
                var ref: CFTypeRef?
                if AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &ref) == .success {
                    title = (ref as? String).flatMap { $0.isEmpty ? nil : $0 }
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.fetchingTitle.remove(wid)
                guard self.belongs(wid, pid: pid, session: session) else { return }
                if let w { self.axWindows[wid] = w }
                if let title {
                    self.titles[wid] = TitleEntry(title: title, nextTry: .distantFuture, failures: 0)
                } else if self.titles[wid]?.title != nil {
                    // A fresh ask that got nothing keeps the title it had; the next rename asks again.
                } else {
                    let failures = self.titles[wid]?.failures ?? 0
                    let wait = min(30, pow(2, Double(failures)))
                    self.titles[wid] = TitleEntry(title: nil, nextTry: Date().addingTimeInterval(wait), failures: failures + 1)
                }
                self.sync()
            }
        }
        return last ?? info.ownerName
    }

    private static var icons: [pid_t: NSImage] = [:]
    private static var classicIcons: [pid_t: NSImage] = [:]
    private static func classicIcon(for pid: pid_t) -> NSImage? {
        if let i = classicIcons[pid] { return i }
        let bid = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        guard let i = ThemeManager.shared.classicAppIcon(for: bid) ?? icon(for: pid) else { return nil }
        classicIcons[pid] = i
        return i
    }

    private static func icon(for pid: pid_t) -> NSImage? {
        if let i = icons[pid] { return i }
        guard let app = NSRunningApplication(processIdentifier: pid),
              let i = app.bundleIdentifier.map({ ThemeManager.shared.icon(for: $0, size: 32) }) ?? app.icon else { return nil }
        icons[pid] = i
        return i
    }

    /// Bring a window's app to the front and the window with it, the way a click on a real
    /// title bar does; the bar intercepts that click, so it has to do it itself. The window is
    /// raised first and the app activated after, so the app brings this window forward and
    /// not whichever of its windows was frontmost; and all of it runs off the main thread —
    /// an app slow to answer Accessibility (a browser with many windows) used to hold the
    /// main thread long enough for the spinning cursor.
    /// AmigaOS's depth gadget: the front window goes to the back, any other comes forward.
    /// Accessibility has no "lower", so every window the front one covers is raised instead,
    /// the lowest first: they keep their order among themselves and end up above it (asked by
    /// Maik; raising only the next one left the window a single step back).
    private func depth(_ wid: CGWindowID, pid: pid_t) {
        let list = Self.onScreenWindows().0
        guard let i = list.firstIndex(where: { $0.id == wid }) else { activate(wid, pid: pid); return }
        guard AmigaChrome.depthSendsBack(isFrontmost: i == 0) else { activate(wid, pid: pid); return }
        let covered = AmigaChrome.windowsToRaise(behind: list[i].bounds, below: list.dropFirst(i + 1).map { ($0.id, $0.bounds) })
        let pids = Dictionary(list.map { ($0.id, $0.pid) }, uniquingKeysWith: { a, _ in a })
        // Raising alone does not reorder another app's window; each one is activated, a little
        // apart so the WindowServer takes them in this order.
        for (n, id) in covered.reversed().enumerated() {
            guard let p = pids[id] else { continue }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12 * Double(n)) { [weak self] in self?.activate(id, pid: p) }
        }
    }

    private func activate(_ wid: CGWindowID, pid: pid_t) {
        let known = axWindows[wid]
        Self.axQueue(pid).async(qos: .userInteractive) {
            func raise(_ w: AXUIElement) -> Bool {
                AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
                return AXUIElementPerformAction(w, kAXRaiseAction as CFString) == .success
            }
            var w = known
            // A cached element can outlive its window's identity; look it up again if it fails.
            if w == nil || !raise(w!) {
                w = Self.findAXWindow(wid, pid: pid)
                if let w { _ = raise(w) }
            }
            // The app to the front through Accessibility: RetroMac is rarely the active app when
            // a bar is clicked (the bar's panel does not activate it), and since macOS 14 an
            // app in the background may not activate another one through NSRunningApplication.
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            DispatchQueue.main.async { [weak self] in
                if let w { self?.axWindows[wid] = w } else { self?.axWindows.removeValue(forKey: wid) }
                guard let app = NSRunningApplication(processIdentifier: pid) else { return }
                if #available(macOS 14.0, *) { NSApp.yieldActivation(to: app) }
                app.activate(options: [])
            }
        }
    }

    /// A press on a bar: whatever drag comes next starts from this window as it stands now,
    /// and its Accessibility element is fetched in the background if it is not known yet.
    private func press(_ wid: CGWindowID, pid: pid_t) {
        endDrag()
        dragWindow = wid
        dragOrigin = overlays[wid]?.bounds.origin
        guard axWindows[wid] == nil else { return }
        Self.axQueue(pid).async(qos: .userInteractive) {
            let w = Self.findAXWindow(wid, pid: pid)
            DispatchQueue.main.async { [weak self] in
                guard let self, let w else { return }
                self.axWindows[wid] = w
                // A short first drag may be over before the element arrived: it moves now.
                self.applyDrag()
            }
        }
    }

    /// The drag is over. A position still waiting for its window's element stays: it belongs to
    /// that window, and is the drag's last one.
    private func endDrag() {
        if let wid = dragWindow, shaded[wid] != nil { saveShadeRecovery() }   // a rolled-up bar moved: its way back moved with it
        dragOrigin = nil
        dragWindow = nil
        outlineDrop = nil
        DragOutline.shared.hide()
    }

    // MARK: - The toolbar pill

    /// The pill of Mac OS X 10.0 to 10.4: the window comes to the front and its app's own
    /// Show/Hide Toolbar command runs, found by its title in any of the languages AppKit names
    /// it in (the key differs: ⌥⌘T in the Finder, a new tab in Safari). An app without the
    /// command leaves the pill without effect.
    private func toggleToolbar(_ w: AXUIElement, wid: CGWindowID, pid: pid_t) {
        Self.axQueue(pid).async(qos: .userInteractive) {
            AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            // The menu speaks for the focused window: up to a third of a second for this one to be it.
            var found = Self.pillState(of: w, wid: wid, pid: pid)
            for _ in 0..<6 where found.0 == nil { usleep(50_000); found = Self.pillState(of: w, wid: wid, pid: pid) }
            if let target = found.1, let state = found.0, state != .locked {
                // Pressed once; whatever it answers, no second press (a toggle pressed twice is undone).
                AXUIElementPerformAction(target, kAXPressAction as CFString)
                // The real lights move with the toolbar (a unified bar is taller): measured and
                // photographed again once the window has settled, so the patch covers them.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                    guard let self else { return }
                    self.lightOffsets.removeValue(forKey: wid)
                    self.overlays[wid]?.patchSampledFront = nil
                    self.askPill(wid, pid: pid, force: true)
                    self.sync()
                }
            } else {
                print("[TitleBar] pill: no Show/Hide Toolbar for this window in \(NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "?")")
            }
        }
    }

    /// "Show Toolbar" and "Hide Toolbar" in every language of AppKit's own table.
    static let toolbarTitles: (show: Set<String>, hide: Set<String>) = {
        let url = Bundle(for: NSToolbar.self).url(forResource: "Toolbar", withExtension: "loctable")
        let table = url.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: [String: Any]] } ?? [:]
        var show: Set<String> = ["Show Toolbar"], hide: Set<String> = ["Hide Toolbar"]
        for strings in table.values {
            if let t = strings["Show Toolbar"] as? String { show.insert(t) }
            if let t = strings["Hide Toolbar"] as? String { hide.insert(t) }
        }
        return (show, hide)
    }()

    /// What the pill would do to `w`: the window's own toolbar button first (a toolbar child
    /// says whether the bar shows), else the app's Show/Hide Toolbar item, which speaks for its
    /// focused window only. Nil: no toolbar, or no way to tell for this window. On the app's queue.
    nonisolated static func pillState(of w: AXUIElement, wid: CGWindowID, pid: pid_t) -> (TitleBarOverlayView.Pill?, AXUIElement?) {
        func value(_ e: AXUIElement, _ a: String) -> CFTypeRef? {
            var ref: CFTypeRef?
            return AXUIElementCopyAttributeValue(e, a as CFString, &ref) == .success ? ref : nil
        }
        func enabled(_ e: AXUIElement) -> Bool { (value(e, kAXEnabledAttribute) as? Bool) != false }
        if let b = value(w, kAXToolbarButtonAttribute), CFGetTypeID(b) == AXUIElementGetTypeID() {
            let button = b as! AXUIElement
            let shows = (value(w, kAXChildrenAttribute) as? [AXUIElement] ?? []).contains { value($0, kAXRoleAttribute) as? String == kAXToolbarRole }
            return (enabled(button) ? (shows ? .hide : .show) : .locked, button)
        }
        let app = AXUIElementCreateApplication(pid)
        var focused: CGWindowID = 0
        guard let f = value(app, kAXFocusedWindowAttribute), CFGetTypeID(f) == AXUIElementGetTypeID(),
              axUIElementGetWindow?(f as! AXUIElement, &focused) == .success, focused == wid,
              let item = menuItem(of: app, titled: toolbarTitles.show.union(toolbarTitles.hide)),
              let title = value(item, kAXTitleAttribute) as? String else { return (nil, nil) }
        return (enabled(item) ? (toolbarTitles.hide.contains(title) ? .hide : .show) : .locked, item)
    }

    /// When each window's pill was last asked about: the front one is asked again now and then,
    /// as the app may show or hide its toolbar by itself (⌥⌘T).
    private var pillAsked: [CGWindowID: Date] = [:]

    private var hasPill: Bool { style == .aqua || style == .beTab && MacBeOS.isOn }

    private func askPill(_ wid: CGWindowID, pid: pid_t, force: Bool = false) {
        guard hasPill, force || Date().timeIntervalSince(pillAsked[wid] ?? .distantPast) > 1 else { return }
        pillAsked[wid] = Date()
        let cached = axWindows[wid]
        Self.axQueue(pid).async(qos: .utility) {
            guard let w = cached ?? Self.findAXWindow(wid, pid: pid) else { return }
            let (state, _) = Self.pillState(of: w, wid: wid, pid: pid)
            DispatchQueue.main.async { [weak self] in
                guard let o = self?.overlays[wid], o.pid == pid else { return }
                // A window not in front cannot be told from the menu: what it showed before stays.
                if state != nil || o.view.pill == nil || self?.frontWindowID == wid { o.view.configure(pill: state) }
            }
        }
    }

    /// The first menu item of `app` with one of `titles`. Menu bar, its titles, their menus,
    /// their items: three levels.
    static func menuItem(of app: AXUIElement, titled titles: Set<String>) -> AXUIElement? {
        func children(_ e: AXUIElement) -> [AXUIElement] {
            var ref: CFTypeRef?
            return AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &ref) == .success ? (ref as? [AXUIElement]) ?? [] : []
        }
        var bar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXMenuBarAttribute as CFString, &bar) == .success, let bar,
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        for title in children(bar as! AXUIElement) {
            for menu in children(title) {
                for item in children(menu) {
                    var t: CFTypeRef?
                    if AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &t) == .success,
                       let t = t as? String, titles.contains(t) { return item }
                }
            }
        }
        return nil
    }

    // MARK: - WindowShade

    /// Windows rolled up to their title bar, the way Mac OS 8 and 9 collapsed a window: the frame
    /// each had (Quartz, top-left). The real window cannot be made that short, so it is parked
    /// off screen instead — a point of it left in the bottom-right corner of its screen, which
    /// keeps it a window (no minimising, no genie, no Dock) — and its bar stays behind alone.
    /// What rolling a window up changed: its frame, and who it belongs to, for putting it
    /// back — also after a crash, from `windowShadeRecovery`.
    struct ShadeRecord: Codable, Equatable {
        var frame: CGRect
        var pid: pid_t
        var bundleID: String
    }
    /// Written to disk on rolling up, unrolling and at the end of a drag of a rolled-up
    /// bar (`saveShadeRecovery`), not on every step of the drag.
    private var shaded: [CGWindowID: ShadeRecord] = [:]
    func isShaded(_ wid: CGWindowID) -> Bool { shaded[wid] != nil }

    private func toggleShade(_ w: AXUIElement, wid: CGWindowID, pid: pid_t) {
        if let record = shaded[wid] {
            // Unroll: the window back where its bar is.
            let frame = record.frame
            // The way back is forgotten only once the window is back: an app that does not
            // answer leaves it rolled up, its bar in place, to be unrolled again.
            let unroll = { [weak self] in
                guard let self, self.shaded[wid] != nil else { return }
                Self.axQueue(pid).async { [weak self] in
                    let back = Self.move(w, to: frame.origin)
                    DispatchQueue.main.async {
                        guard let self else { return }
                        if back { self.forgetShade(wid) }
                        WindowBorderController.shared.update()
                        self.sync()
                    }
                }
            }
            unroll()
            return
        }
        guard let o = overlays[wid] else { return }
        let frame = o.bounds
        let screens = NSScreen.screens.map { Self.quartz($0.frame) }
        guard !screens.isEmpty else { return }
        // Mac OS 8 and 9 took the window away at once.
        shaded[wid] = ShadeRecord(frame: frame, pid: o.pid, bundleID: Self.bundleID(for: o.pid))
        saveShadeRecovery()
        var park = Self.parkingSpot(for: frame.size, screens: screens)
        Self.axQueue(pid).async { [weak self] in
            let set = AXValueCreate(.cgPoint, &park).map { AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, $0) }
            // Where it really went: an app that keeps its windows on screen would leave it
            // standing in plain view, rolled up in name only.
            var ref: CFTypeRef?
            var reached = CGPoint(x: CGFloat.nan, y: .nan)
            if AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &ref) == .success, let ref {
                AXValueGetValue(ref as! AXValue, .cgPoint, &reached)
            }
            let parked = set == .success && Self.isOutOfSight(CGRect(origin: reached, size: frame.size), screens: screens)
            DispatchQueue.main.async {
                guard let self, !parked, self.shaded[wid] != nil else { return }
                // Not parked: undo the whole thing, the window back where it was.
                self.forgetShade(wid)
                var back = frame.origin
                Self.axQueue(pid).async { if let v = AXValueCreate(.cgPoint, &back) { AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v) } }
                WindowBorderController.shared.update()
                self.sync()
            }
        }
        o.patch?.orderOut(nil)
        o.corner?.orderOut(nil)
        WindowBorderController.shared.update()   // no frame around a window that is not there
    }

    /// Where a window of `size` goes to be out of sight (Quartz, top-left): one point of it
    /// left on a screen, the rest on none. Each screen's bottom corners are tried and the one
    /// whose window lies least on any screen wins — the bottom-right corner of the main display
    /// is no good with a display below or beside it, where the window would simply show.
    static func parkingSpot(for size: CGSize, screens: [CGRect]) -> CGPoint {
        var best = CGPoint(x: (screens.first?.maxX ?? 0) - 1, y: (screens.first?.maxY ?? 0) - 1)
        var bestArea = CGFloat.greatestFiniteMagnitude
        for s in screens {
            for p in [CGPoint(x: s.maxX - 1, y: s.maxY - 1), CGPoint(x: s.minX - size.width + 1, y: s.maxY - 1)] {
                let a = visibleArea(CGRect(origin: p, size: size), screens: screens)
                if a < bestArea { bestArea = a; best = p }
            }
        }
        return best
    }

    /// How much of `rect` lies on the screens (overlaps between screens do not occur).
    static func visibleArea(_ rect: CGRect, screens: [CGRect]) -> CGFloat {
        screens.reduce(0) { sum, s in
            let i = rect.intersection(s)
            return i.isNull ? sum : sum + i.width * i.height
        }
    }

    /// Parked well enough: what is left on any screen is a sliver no more than two points thin.
    /// macOS will not always let a window that far down (on a single laptop display it kept
    /// 52 points of height on screen), but a one-point strip at the edge is out of sight all the
    /// same — an area limit called that a failure and put the window straight back.
    static func isOutOfSight(_ rect: CGRect, screens: [CGRect]) -> Bool {
        guard rect.origin.x.isFinite, rect.origin.y.isFinite else { return false }
        return screens.allSatisfy { s in
            let i = rect.intersection(s)
            return i.isNull || min(i.width, i.height) <= 2
        }
    }

    private func forgetShade(_ wid: CGWindowID) {
        shaded.removeValue(forKey: wid)
        saveShadeRecovery()
    }

    /// Theme off, another title-bar style, or RetroMac quitting: every rolled-up window back
    /// in its place, at once. On the Accessibility queue and waited for: a park still queued
    /// there runs first, so it cannot send a window away again after it was put back. A window
    /// that still exists but could not be moved keeps its record on disk, for the next start.
    private func unshadeAll() {
        guard !shaded.isEmpty else { return }
        let jobs = shaded.map { wid, record in (wid, record, axWindows[wid] ?? Self.findAXWindow(wid, pid: record.pid)) }
        var outcomes: [(CGWindowID, ShadeRecord, ShadeOutcome)] = []
        for (wid, record, w) in jobs {
            let restored = w.map { w in Self.axQueue(record.pid).sync { Self.move(w, to: record.frame.origin) } } ?? false
            outcomes.append((wid, record, restored ? .restored : (PrivateWindowAPI.bounds(of: wid) == nil ? .gone : .failed)))
        }
        shaded.removeAll()
        saveShadeRecovery(Self.remainingShadeRecords(outcomes))
    }

    /// Move a window and say whether it got there (read back, within two points). Accessibility
    /// queue only.
    static func move(_ w: AXUIElement, to point: CGPoint) -> Bool {
        var p = point
        guard let v = AXValueCreate(.cgPoint, &p),
              AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v) == .success else { return false }
        var ref: CFTypeRef?
        var reached = CGPoint(x: CGFloat.nan, y: .nan)
        if AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &ref) == .success, let ref {
            AXValueGetValue(ref as! AXValue, .cgPoint, &reached)
        }
        return abs(reached.x - point.x) <= 2 && abs(reached.y - point.y) <= 2
    }

    enum ShadeOutcome { case restored, gone, failed }

    /// What stays on record after putting windows back: only the ones that still exist and
    /// could not be moved. A restored window needs no record, a closed one cannot use it.
    static func remainingShadeRecords(_ outcomes: [(CGWindowID, ShadeRecord, ShadeOutcome)]) -> [CGWindowID: ShadeRecord] {
        Dictionary(outcomes.compactMap { $0.2 == .failed ? ($0.0, $0.1) : nil }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: WindowShade after a crash

    private static let shadeRecoveryKey = "windowShadeRecovery"

    /// Every rolled-up window, on disk as soon as it is rolled up: a RetroMac that is killed
    /// or crashes leaves windows parked in a corner, and the next launch puts them back.
    private func saveShadeRecovery(_ records: [CGWindowID: ShadeRecord]? = nil) {
        let records = records ?? shaded
        let d = UserDefaults.standard
        if records.isEmpty {
            guard d.object(forKey: Self.shadeRecoveryKey) != nil else { return }
            d.removeObject(forKey: Self.shadeRecoveryKey)
        } else {
            let byID = Dictionary(uniqueKeysWithValues: records.map { (String($0.key), $0.value) })
            guard let data = try? JSONEncoder().encode(byID) else { return }
            d.set(data, forKey: Self.shadeRecoveryKey)
        }
        d.synchronize()   // a kill -9 right after rolling up must not lose the way back
    }

    /// Rolled-up windows still on record — ones that would not move back yet.
    static var shadeRecordsOnFile: Int {
        UserDefaults.standard.data(forKey: shadeRecoveryKey).map { decodeShadeRecovery($0).count } ?? 0
    }

    static func decodeShadeRecovery(_ data: Data) -> [CGWindowID: ShadeRecord] {
        guard let byID = try? JSONDecoder().decode([String: ShadeRecord].self, from: data) else { return [:] }
        return Dictionary(uniqueKeysWithValues: byID.compactMap { k, v in UInt32(k).map { (CGWindowID($0), v) } })
    }

    /// At start: windows a previous run left rolled up go back where they were — if the
    /// window still exists and still belongs to the same application.
    private func restoreShadedAfterCrash() {
        guard shaded.isEmpty, let data = UserDefaults.standard.data(forKey: Self.shadeRecoveryKey) else { return }
        var outcomes: [(CGWindowID, ShadeRecord, ShadeOutcome)] = []
        for (wid, record) in Self.decodeShadeRecovery(data) {
            // Gone, or the id now belongs to another app's window: nothing to bring back.
            guard PrivateWindowAPI.bounds(of: wid) != nil,
                  let app = NSRunningApplication(processIdentifier: record.pid),
                  record.bundleID.isEmpty || app.bundleIdentifier == record.bundleID else {
                outcomes.append((wid, record, .gone)); continue
            }
            let restored = Self.findAXWindow(wid, pid: record.pid).map { w in Self.axQueue(record.pid).sync { Self.move(w, to: record.frame.origin) } } ?? false
            outcomes.append((wid, record, restored ? .restored : .failed))
        }
        saveShadeRecovery(Self.remainingShadeRecords(outcomes))   // a window that would not move is tried at the next start
    }

    /// dtwm's window menu, posted by the box at the left of the bar (CDE-08); a double-click
    /// on the box closes the window, as it did.
    private func showCDEWindowMenu(_ wid: CGWindowID, pid: pid_t) {
        guard let f = overlays[wid]?.panel.frame else { return }
        let box = NSRect(x: f.minX, y: f.maxY - Self.stripHeight(.cde), width: 19, height: Self.stripHeight(.cde))
        let zoomed = zoomedTo[wid] != nil
        let act = { [weak self] (k: ChromeButtonKind) -> () -> Void in { self?.perform(k, on: wid, pid: pid) } }
        CDEMenu.show(CDEDesktop.windowMenu(restore: zoomed ? act(.restore) : nil, minimize: act(.minimize),
                                           maximize: zoomed ? nil : act(.maximize), close: act(.close)),
                     at: NSPoint(x: box.minX, y: box.minY), anchor: box, onAnchorDoubleClick: act(.close))
    }

    /// XP's window menu, under the picture on the yellow tab.
    private func showBeWindowMenu(_ wid: CGWindowID, pid: pid_t) {
        guard let f = overlays[wid]?.panel.frame else { return }
        let zoomed = zoomedTo[wid] != nil
        PlatinumMenuController.shared.show(XPBeOS.windowMenu(zoomed: zoomed) { [weak self] k in self?.perform(k, on: wid, pid: pid) },
                                           below: NSRect(x: f.minX, y: f.minY, width: 24, height: f.height), look: .be)
    }

    /// Presentation Manager's system menu, from the box at the left of the bar, opening under
    /// it; a double-click on the box closes the window, as it did on OS/2.
    private func showPMWindowMenu(_ wid: CGWindowID, pid: pid_t) {
        guard let f = overlays[wid]?.panel.frame else { return }
        let box = NSRect(x: f.minX, y: f.maxY - Self.stripHeight(.os2), width: 22 * OS2Bar.u, height: Self.stripHeight(.os2))
        let zoomed = zoomedTo[wid] != nil
        let act = { [weak self] (k: ChromeButtonKind) -> () -> Void in { self?.perform(k, on: wid, pid: pid) } }
        CDEMenu.show(WarpMenus.windowMenu(restore: zoomed ? act(.restore) : nil, minimize: act(.minimize),
                                          maximize: zoomed ? nil : act(.maximize), close: act(.close)),
                     at: NSPoint(x: box.minX, y: box.minY), look: .warp, anchor: box, onAnchorDoubleClick: act(.close))
    }

    /// A button on the bar. What it needs to know about the real window (the element, full
    /// screen or not, the real button) is asked on that app's Accessibility queue, so a slow app
    /// costs the click a moment but never the main thread; the rest happens back on main.
    private func perform(_ kind: ChromeButtonKind, on wid: CGWindowID, pid: pid_t) {
        count("action.\(kind)")
        if kind == .depth { depth(wid, pid: pid); return }
        let attr: String?
        switch kind {
        case .close:    attr = kAXCloseButtonAttribute
        case .minimize: attr = kAXMinimizeButtonAttribute
        case .collapse, .maximize, .zoom, .restore: attr = nil
        default: return
        }
        let known = axWindows[wid], session = syncGeneration, mavericks = MavericksLook.isActive || MacLuna.isOn
        // Option-click on the zoom box: the native full screen the era's green button did not have.
        let fullScreenAsked = kind == .zoom && NSEvent.modifierFlags.contains(.option)
        Self.axQueue(pid).async(qos: .userInteractive) {
            guard let w = known ?? Self.findAXWindow(wid, pid: pid) else { return }
            // 10.9: a button the app has switched off does nothing, the green one included.
            if mavericks, [.close, .minimize, .zoom].contains(kind), !Self.isEnabled(kind, of: w) { return }
            // A full-screen window's green light takes it out of full screen, as the real one does.
            if kind == .zoom || kind == .maximize || kind == .restore {
                var fs: CFTypeRef?
                if AXUIElementCopyAttributeValue(w, "AXFullScreen" as CFString, &fs) == .success, (fs as? Bool) == true {
                    AXUIElementSetAttributeValue(w, "AXFullScreen" as CFString, kCFBooleanFalse)
                    return
                }
            }
            // A window that cannot go full screen refuses the attribute and zooms instead.
            if fullScreenAsked, AXUIElementSetAttributeValue(w, "AXFullScreen" as CFString, kCFBooleanTrue) == .success { return }
            var button: AXUIElement?
            if let attr {
                var ref: CFTypeRef?
                button = AXUIElementCopyAttributeValue(w, attr as CFString, &ref) == .success ? ref.map { $0 as! AXUIElement } : nil
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.belongs(wid, pid: pid, session: session) else { return }
                self.axWindows[wid] = w
                self.finishPerform(kind, w: w, wid: wid, pid: pid, attr: attr, button: button)
            }
        }
    }

    private func finishPerform(_ kind: ChromeButtonKind, w: AXUIElement, wid: CGWindowID, pid: pid_t,
                               attr: String?, button: AXUIElement?) {
        switch kind {
        // Mac OS X 10.0 to 10.4: the pill showed and hid the toolbar; nothing was rolled up.
        case .collapse where hasPill: toggleToolbar(w, wid: wid, pid: pid); return
        case .collapse: toggleShade(w, wid: wid, pid: pid); return
        case .maximize, .zoom, .restore: zoom(w, wid: wid, pid: pid); return
        default: break
        }
        guard let attr, button != nil || attr == kAXMinimizeButtonAttribute else { return }
        // Under the theme without a dock the window zooms away in picture, a still of the
        // desktop under it hiding the real minimise; photographed while the bar still stands.
        // Under a Windows taskbar it flies into its own button there, not to where the hidden
        // Mac Dock would have taken it; a window without a button yet minimises the Mac's way.
        var zoomed = false
        if attr == kAXMinimizeButtonAttribute, MinimizeZoom.wanted, let o = overlays[wid] {
            if XPAqua.isOn {
                // The genie into the window's own button; without one the window goes the Mac's way.
                if let button = DockController.shared.taskButtonScreenRect(for: w) {
                    zoomed = MinimizeZoom.shared.begin(wid: wid, windowBounds: o.bounds, bar: o.panel, barView: o.view,
                                                       patch: o.patch, corner: o.corner, icon: button)
                }
            } else if MinimizeZoom.intoDockIcon {
                let bundleID = NSRunningApplication(processIdentifier: o.pid)?.bundleIdentifier
                // AmigaOS: to the icon it becomes on the Workbench (DesktopIconsController).
                let icon = (DesktopIconsController.iconifiesToWorkbench ? DesktopIconsController.shared.nextIconifyScreenRect() : nil)
                    ?? bundleID.flatMap { DockController.shared.itemScreenRect(bundleID: $0) }
                    ?? DockController.shared.barScreenFrame.map { NSRect(x: $0.midX - 24, y: $0.minY, width: 48, height: 48) }
                zoomed = MinimizeZoom.shared.begin(wid: wid, windowBounds: o.bounds, bar: o.panel, barView: o.view,
                                                   patch: o.patch, corner: o.corner, icon: icon, tileOf: bundleID)
            } else {
                // KDE: into kwm's taskbar at the top, which is not the dock's.
                // TOS: up into the Desk title, where the running programs are listed.
                let button = DockController.shared.taskButtonScreenRect(for: w)
                    ?? (KDEDesktopController.isActiveTheme ? KDEDesktopController.shared.taskButtonScreenRect(for: w) : nil)
                    ?? (GEMDesktopController.isActiveTheme ? GEMDesktopController.shared.deskTitleScreenRect : nil)
                if button != nil || ThemeManager.shared.activeTheme?.config.hasTaskButtons != true {
                    zoomed = MinimizeZoom.shared.begin(wid: wid, windowBounds: o.bounds, bar: o.panel, barView: o.view,
                                                       patch: o.patch, corner: o.corner, target: button)
                }
            }
        }
        // The bar goes before the window does; a bar over a fading window is the one thing
        // that gives the trick away. Comes back on the next sync if the app asked to save.
        // The same for minimise: the WindowServer's minimise event arrives when the genie
        // has finished, and until then the lights would sit over a shrinking window.
        // The press's answer belongs to this run: a later minimise of the same window has a still
        // of its own, which this answer must not take away.
        let run = zoomed ? MinimizeZoom.shared.run(of: wid) : nil
        leave(wid)
        // The press itself runs off the main thread: most apps answer it only when their
        // minimise or close animation is over (half a second for the genie), and a main thread
        // waiting that long would not have committed the panel's disappearance first.
        Self.axQueue(pid).async(qos: .userInteractive) {
            _ = button.map { AXUIElementPerformAction($0, kAXPressAction as CFString) }
                ?? AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
            // The still goes once the window has left the screen, whatever the press answered:
            // some apps (Claude) report an error and minimise all the same. One that really
            // stays keeps the still only until begin's limit, and its tile goes after three seconds.
            if let run { DispatchQueue.main.async { MinimizeZoom.shared.endWhenGone(wid, run: run) } }
            if attr == kAXMinimizeButtonAttribute { DispatchQueue.main.async { MinimizedWindowTracker.shared.refreshSoon() } }
        }
    }

    /// Frames remembered around a zoom: where the window came from, and where it actually
    /// ended up (an app may refuse part of the size, so the request is no measure of it).
    private var zoomedFrom: [CGWindowID: CGRect] = [:]
    private var zoomedTo: [CGWindowID: CGRect] = [:]

    /// Zoom the way the era did: fill the screen the window is on, and back again. Pressing the
    /// real green button would put the window into native full screen instead, which is
    /// neither Platinum nor Luna and leaves no bar to click.
    private func zoom(_ w: AXUIElement, wid: CGWindowID, pid: pid_t) {
        guard let current = overlays[wid]?.bounds ?? PrivateWindowAPI.bounds(of: wid) else { return }
        func quartz(_ r: NSRect) -> CGRect { Self.quartz(r) }
        guard let screen = Self.screen(for: current) else { return }
        // The screen minus the menu bar and the system Dock, and minus the retro taskbar too:
        // a maximised window stopped at the taskbar, and a window the size of the screen would
        // also lose its bar (screen-sized windows get none, so a native full-screen one is left alone).
        var visible = WorkArea.visible(of: screen)
        // The dock's shelf, not its window: the room Mac OS X's dock keeps for magnified icons left
        // a zoomed window 100 points short of it, and a dock at the side took half the height (#18).
        if let bar = DockController.shared.currentBarFrame(), bar.intersects(screen.frame) {
            visible = WorkArea.usable(visible: visible, bar: bar)
        }
        // The Unix desktops keep their panels in view: CDE's Front Panel at the bottom, Photon's
        // taskbar at the bottom and its shelf on the right. They live on the main display.
        if screen == NSScreen.screens.first {
            if let fp = CDEFrontPanelController.shared.frame, fp.maxY > visible.minY {
                visible = NSRect(x: visible.minX, y: fp.maxY, width: visible.width, height: visible.maxY - fp.maxY)
            }
            if let bar = WarpCenterController.shared.frame {
                let minY = WarpCenterController.atTop ? visible.minY : max(visible.minY, bar.maxY)
                let maxY = WarpCenterController.atTop ? min(visible.maxY, bar.minY) : visible.maxY
                visible = NSRect(x: visible.minX, y: minY, width: visible.width, height: maxY - minY)
            }
            if let r = PhotonDesktopController.shared.reserved {
                visible = NSRect(x: visible.minX, y: visible.minY + r.bottom, width: visible.width - r.right, height: visible.height - r.bottom)
            }
            if let r = KDEDesktopController.shared.reserved {
                let maxY = min(visible.maxY, r.taskbarBottom)
                visible = NSRect(x: visible.minX, y: visible.minY + r.bottom, width: visible.width, height: maxY - visible.minY - r.bottom)
            }
        }
        // The Amiga screen bar holds the top edge: a zoomed window under it was pushed down by the
        // work-area keeper and no longer matched where the zoom took it, so it never came back.
        if let top = AmigaScreenBarController.reservedFrame(on: screen), top.minY < visible.maxY {
            visible = NSRect(x: visible.minX, y: visible.minY, width: visible.width, height: top.minY - visible.minY)
        }
        // The bar above the window is part of it now: a zoomed window starts a bar lower.
        let bar = barAboveHeight
        visible = NSRect(x: visible.minX, y: visible.minY, width: visible.width, height: max(100, visible.height - bar))
        if visible.height + bar >= screen.frame.height - 1 { visible = visible.insetBy(dx: 0, dy: 1) }
        let full = quartz(visible)
        let target: CGRect
        let restoring: Bool
        if let back = zoomedFrom[wid], let reached = zoomedTo[wid], Self.roughlySame(current, reached) {
            target = back
            restoring = true
        } else {
            zoomedFrom[wid] = current
            target = full
            restoring = false
        }
        // The resize itself, and reading back where it went, on the app's own queue: a slow app
        // holds up its window, not the bars of every other one.
        let session = syncGeneration
        Self.axQueue(pid).async(qos: .userInteractive) {
            let reached = Self.setFrame(target, of: w)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.session(session) else { return }
                guard let reached else {
                    // The app refused or could not say where it went: no zoom state to remember,
                    // and no restore glyph promising one.
                    if !restoring { self.zoomedFrom.removeValue(forKey: wid) }
                    return
                }
                if restoring {
                    self.zoomedFrom.removeValue(forKey: wid)
                    self.zoomedTo.removeValue(forKey: wid)
                } else {
                    self.zoomedTo[wid] = reached   // whatever the app allowed is what "zoomed" looks like now
                }
                self.overlays[wid]?.view.configure(zoomed: !restoring)
            }
        }
    }

    static func roughlySame(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 2 && abs(a.minY - b.minY) < 2 && abs(a.width - b.width) < 2 && abs(a.height - b.height) < 2
    }

    /// Position, size, position again (a move first can be clipped to the old size), then read
    /// back what the app actually did. Nil when it answered none of it.
    @discardableResult
    private static func setFrame(_ target: CGRect, of w: AXUIElement) -> CGRect? {
        var p = target.origin, sz = target.size
        var ok = false
        if let pv = AXValueCreate(.cgPoint, &p) { ok = AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, pv) == .success || ok }
        if let sv = AXValueCreate(.cgSize, &sz) { ok = AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, sv) == .success || ok }
        if let pv = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, pv) }
        guard ok else { return nil }
        var pRef: CFTypeRef?, sRef: CFTypeRef?
        var rp = CGPoint.zero, rs = CGSize.zero
        guard AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &pRef) == .success, let pRef,
              AXValueGetValue(pRef as! AXValue, .cgPoint, &rp),
              AXUIElementCopyAttributeValue(w, kAXSizeAttribute as CFString, &sRef) == .success, let sRef,
              AXValueGetValue(sRef as! AXValue, .cgSize, &rs) else { return nil }   // set, but unreadable: no state
        return CGRect(origin: rp, size: rs)
    }

    /// Move the real window by `delta` (AppKit points, y up) from where it was when the drag
    /// began. The position is set on the Accessibility queue, coalesced: while one is being
    /// set, only the newest target waits.
    private func drag(_ wid: CGWindowID, pid: pid_t, by delta: NSPoint) {
        if dragWindow != wid { press(wid, pid: pid) }
        guard let origin = dragOrigin else { return }
        // A rolled-up window is only its bar: the bar moves, and the window unrolls there.
        if var record = shaded[wid] {
            record.frame.origin = CGPoint(x: origin.x + delta.x, y: origin.y - delta.y)
            shaded[wid] = record
            let frame = record.frame
            if let o = overlays[wid], let style {
                o.bounds = frame
                var f = Self.barFrame(for: frame, style: style)
                if style == .beos { f.size.width = Self.beosTabWidth(o.view.currentTitle, max: f.width) }
                o.panel.setFrame(f, display: true)
            }
            return
        }
        let point = CGPoint(x: origin.x + delta.x, y: origin.y - delta.y)   // AX is y-down
        if let o = overlays[wid] { AeroSnap.shared.barDragged(wid: wid, pid: pid, frame: CGRect(origin: point, size: o.bounds.size)) }
        if let style, Self.dragsOutline(style, themeID: ThemeManager.shared.activeTheme?.config.id),
           let o = overlays[wid] {
            // Only the outline moves; the window follows once, on release.
            let h = Self.stripHeight(style), over = Self.platinumOverhang(for: style)
            let quartz = CGRect(x: point.x - over, y: point.y - h, width: o.bounds.width + 2 * over, height: o.bounds.height + h)
            DragOutline.shared.show(Self.appKitFrame(topLeft: quartz, height: quartz.height), windows: style.isWindows)
            outlineDrop = (wid, point)
            return
        }
        dragTarget = (wid, point)
        applyDrag()   // waits for the element if it is still being fetched
    }

    /// Whether the era dragged only an outline of the window. Classic Mac OS did, as did
    /// Windows 3.x, Windows 95 (live dragging came with Plus! and was on by default from 98)
    /// and CDE's dtwm (moveOpaque off by default).
    static func dragsOutline(_ style: Style, themeID: String?, mode: String = AppSettings.shared.titleBarDragMode) -> Bool {
        if mode == "outline" { return true }
        if mode == "live" { return false }
        switch style {
        case .system6, .system7, .platinum, .win31, .cde: return true
        case .win98: return themeID == "com.retromac.microsoft.windows95"
        default: return false
        }
    }

    /// The release of an outline drag: the window moves there now, once.
    private func finishDrag() {
        // Aero Snap takes the window: the drag's last position must not land after it.
        if AeroSnap.shared.barDragEnded() {
            dragTarget = nil
            outlineDrop = nil
        }
        if let drop = outlineDrop {
            dragTarget = drop
            applyDrag()
        }
        endDrag()
    }

    /// Set the newest target on the Accessibility queue — for the window it belongs to, looked
    /// up when it is sent, so a completion from an earlier drag cannot send a later drag's
    /// point to the earlier window.
    private func applyDrag() {
        guard !dragSetting, let target = dragTarget, let w = axWindows[target.wid] else { return }
        dragTarget = nil
        dragSetting = true
        var point = target.point
        let riders = riders(of: target.wid)
        Self.axQueue(overlays[target.wid]?.pid ?? 0).async(qos: .userInteractive) {
            let started = CACurrentMediaTime()
            if let v = AXValueCreate(.cgPoint, &point) {
                AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v)
            }
            let took = CACurrentMediaTime() - started
            // The window is where the app put it the moment the set returns: the bar and the
            // patch over the real lights go there now, not a WindowServer event and a main
            // thread later — a frame behind, the real lights show at the patch's leading edge.
            // Where the app put it, read back: it may have refused or clamped the point.
            var ref: CFTypeRef?
            var at = CGPoint.zero
            if !riders.isEmpty, AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &ref) == .success,
               let ref, AXValueGetValue(ref as! AXValue, .cgPoint, &at) {
                let points = riders.map { CGPoint(x: at.x + $0.offset.x, y: at.y + $0.offset.y) }
                skb_move_many(riders.map(\.wid), points, Int32(riders.count))
            }
            DispatchQueue.main.async { [weak self] in
                self?.count("dragAXSet", seconds: took)
                self?.dragSetting = false
                self?.applyDrag()
            }
        }
    }

    /// The bar and the light patch of a window, each with its top-left corner relative to the
    /// window's (WindowServer coordinates): what moves with the window, and by how much.
    private func riders(of wid: CGWindowID) -> [(wid: UInt32, offset: CGPoint)] {
        guard let o = overlays[wid] else { return [] }
        let top = Self.primaryTop()
        return [o.panel, o.patch].compactMap { $0 }.map { panel in
            let at = origin(of: panel)
            return (UInt32(panel.windowNumber), CGPoint(x: at.x - o.bounds.minX, y: top - at.y - panel.frame.height - o.bounds.minY))
        }
    }

    // MARK: - Window enumeration

    struct WindowInfo {
        let id: CGWindowID
        let pid: pid_t
        let bounds: CGRect
        let title: String
        let ownerName: String
        var bundleID = ""   // filled in on the main thread, see `bundleIDs`
    }

    /// Main thread only: the list runs on `listQueue` without touching it, and the terminate
    /// observer prunes it on main. Both used to share it unsynchronised, and a Swift dictionary
    /// written from two threads at once is a crash, not a stale value.
    private static var bundleIDs: [pid_t: String] = [:]
    private static func bundleID(for pid: pid_t) -> String {
        if let b = bundleIDs[pid] { return b }
        let b = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
        bundleIDs[pid] = b
        return b
    }

    /// The other apps' windows worth a bar, and the z-order of everything on screen (ours too).
    private static func onScreenWindows() -> ([WindowInfo], [CGWindowID]) {
        let raw = WindowInventory.onScreen()
        let myPID = getpid()
        var out: [WindowInfo] = []
        var order: [CGWindowID] = []
        for w in raw {
            guard let num = w[kCGWindowNumber as String] as? CGWindowID else { continue }
            if (w[kCGWindowLayer as String] as? Int) == 0 { order.append(num) }
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != myPID else { continue }
            // Showcase runs (RETROMAC_ONLY_APPS) dress only the apps they show, no stray bars.
            if let only = ShowcaseFilter.only, !only.contains(NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "") { continue }
            guard let bDict = w[kCGWindowBounds as String] as? [String: Any] else { continue }
            var b = CGRect.zero
            guard CGRectMakeWithDictionaryRepresentation(bDict as CFDictionary, &b),
                  b.width > 40, b.height > 60 else { continue }
            // kCGWindowName needs Screen Recording, which the shader already has; empty otherwise.
            out.append(WindowInfo(id: num, pid: pid, bounds: b,
                                  title: (w[kCGWindowName as String] as? String) ?? "",
                                  ownerName: (w[kCGWindowOwnerName as String] as? String) ?? ""))
        }
        return (out, order)
    }
}

// MARK: - The bar itself

/// Draws one title bar and owns its controls. Flipped, so y runs down like the strip does.
final class TitleBarOverlayView: NSView {
    var onAction: ((ChromeButtonKind) -> Void)?
    var onActivate: (() -> Void)?
    var onDrag: ((NSPoint) -> Void)?
    var onDragEnd: (() -> Void)?
    /// The picture on a Be tab under Windows XP.
    var onWindowMenu: (() -> Void)?
    /// A mouse-down that may become a drag (not a button, not a double click): it starts afresh from here.
    var onPress: (() -> Void)?
    /// Where the pointer is, on screen; tests put their own here.
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }

    private var style: TitleBarOverlayController.Style = .platinum
    private var title = ""
    var currentTitle: String { title }
    private var icon: NSImage?
    private(set) var isFront = true
    /// Rolled up (WindowShade): the bar stands alone, so its frame closes at the bottom too.
    var shaded = false { didSet { if shaded != oldValue { needsDisplay = true } } }
    private var disabled: Set<ChromeButtonKind> = []
    private var lights: [ChromeButtonKind: NSRect] = [:]
    private var deadZoneWidth: CGFloat = 0
    private var zoomed = false
    /// The pill of Mac OS X 10.0 to 10.4 (Lastenheft 57, T01): what a click on it does to this
    /// window's toolbar, or locked while the app has its command switched off. Without a toolbar,
    /// or none known for this window, there is no pill and nothing to hit.
    enum Pill { case hide, show, locked }
    private(set) var pill: Pill?
    private var pillTip: (NSRect, Pill)?
    private var tracker = ChromeButtonTracker()
    var currentStyle: TitleBarOverlayController.Style { style }
    var isBarPanel: Bool { style.isBar }
    private(set) var buttonRects: [(ChromeButtonKind, NSRect)] = []
    private var dragStart: NSPoint?
    private var dragging = false
    private(set) var beHead = BeLook.Head()

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// A bar sits above the window with nothing native under it, so all of it is ours: drag
    /// anywhere, double-click anywhere, and the buttons. A lights panel is only its lights.
    private var deadZone: NSRect { style.isBar ? bounds : .zero }

    func configure(style: TitleBarOverlayController.Style, title: String, icon: NSImage?, isFront: Bool,
                   lights: [ChromeButtonKind: NSRect], deadZoneWidth: CGFloat, zoomed: Bool, disabled: Set<ChromeButtonKind> = []) {
        guard style != self.style || title != self.title || isFront != self.isFront
                || lights != self.lights || (icon == nil) != (self.icon == nil)
                || deadZoneWidth != self.deadZoneWidth || zoomed != self.zoomed || disabled != self.disabled else { return }
        self.disabled = disabled
        if self.isFront, !isFront { tracker.cancelPress() }
        self.style = style; self.title = title; self.icon = icon; self.isFront = isFront; self.lights = lights
        self.deadZoneWidth = deadZoneWidth; self.zoomed = zoomed
        if style != .fireLights { fireballs.values.forEach { $0.removeFromSuperlayer() }; fireballs.removeAll() }
        // Layer-backed before the first draw: turned on during it, the balls became part of the
        // window's drawn picture — shown, but still.
        else if !wantsLayer { wantsLayer = true }
        needsDisplay = true
    }

    func configure(pill: Pill?) {
        guard pill != self.pill else { return }
        self.pill = pill
        needsDisplay = true
    }

    func configure(zoomed: Bool) {
        guard zoomed != self.zoomed else { return }
        self.zoomed = zoomed
        needsDisplay = true
    }

    func hover(at p: NSPoint) { if tracker.mouseMoved(to: p) { needsDisplay = true } }
    func hoverEnded() { if tracker.mouseExited() { needsDisplay = true } }

    // MARK: Layout

    private func layoutControls() {
        tracker.reset()
        buttonRects.removeAll()
        let h = bounds.height, w = bounds.width
        switch style {
        case .beTab:
            let xp = XPBeOS.isOn
            beHead = BeLook.head(width: w, title: title, icon: xp && icon != nil, left: xp ? [] : [.close, .minimize, .zoom],
                                 right: xp ? [.minimize, .maximize, .close] : pill == nil ? [] : [.collapse])
            for (k, r) in beHead.buttons {
                tracker.add(k, beHead.zone(k), interactive: !disabled.contains(k) && !(k == .collapse && pill == .locked))
                buttonRects.append((k, r))
            }
        case .aqua:
            // Mac OS X 10.0: the three gems on the left, the pill that shows and hides the toolbar on the right.
            let bar = NSRect(x: 0, y: 0, width: w, height: h)
            for (k, r) in zip([ChromeButtonKind.close, .minimize, .zoom], AquaChrome.lightRects(in: bar, flipped: true)) {
                tracker.add(k, r.insetBy(dx: MacLuna.isOn ? -1 : -2, dy: -2), interactive: !MacLuna.isOn || !disabled.contains(k))
                buttonRects.append((k, r))
            }
            if let pill {
                let r = AquaChrome.pillRect(in: bar, flipped: true)
                tracker.add(.collapse, r.insetBy(dx: -3, dy: -4), interactive: pill != .locked)
                buttonRects.append((.collapse, r))
            }
            // The hint names what a click does now; a locked pill has none.
            let tip = pill.flatMap { p in buttonRects.first { $0.0 == .collapse }.map { ($0.1, p) } }
            if tip?.0 != pillTip?.0 || tip?.1 != pillTip?.1 {
                removeAllToolTips()
                pillTip = tip
                if let (r, p) = tip, p != .locked { addToolTip(r, text: p == .hide ? "Hide Toolbar" : "Show Toolbar") }
            }
        case .snowLights, .fireLights:
            for kind in [ChromeButtonKind.close, .minimize, .zoom] {
                guard let r = lights[kind] else { continue }
                tracker.add(kind, r, interactive: true)
                buttonRects.append((kind, r))
            }
        case .platinum:
            let boxes = PlatinumBar.boxRects(width: w)
            for (k, r) in [(ChromeButtonKind.close, boxes.close), (.collapse, boxes.collapse), (.zoom, boxes.zoom)] {
                tracker.add(k, r.insetBy(dx: -3, dy: -3), interactive: true)
                buttonRects.append((k, r))
            }
        case .nextstep:
            // NeXTSTEP: the miniaturize button at the left end of the bar, close at the right,
            // both 16 pt tiles 3 pt in.
            let s: CGFloat = 16, y = ((h - s) / 2).rounded()
            for (k, r) in [(ChromeButtonKind.minimize, NSRect(x: 3, y: y, width: s, height: s)),
                           (.close, NSRect(x: w - 3 - s, y: y, width: s, height: s))] {
                tracker.add(k, r.insetBy(dx: -2, dy: -2), interactive: true)
                buttonRects.append((k, r))
            }
        case .system6:
            // System 6: the close box on the left, the zoom box on the right, both 15 pt.
            let s = System6Chrome.boxSize
            let y = ((h - s) / 2).rounded()
            for (k, r) in [(ChromeButtonKind.close, NSRect(x: 8, y: y, width: s, height: s)),
                           (.zoom, NSRect(x: w - 8 - s, y: y, width: s, height: s))] {
                tracker.add(k, r.insetBy(dx: -3, dy: -3), interactive: isFront)
                buttonRects.append((k, r))
            }
        case .system7:
            // System 7.1: the close box left and the zoom box right, 11 pt, 9 pt in from the edges.
            let bar = NSRect(x: 0, y: 0, width: w, height: h)
            for (k, r) in [(ChromeButtonKind.close, System7Chrome.closeRect(in: bar, flipped: true)),
                           (.zoom, System7Chrome.zoomRect(in: bar, flipped: true))] {
                tracker.add(k, r.insetBy(dx: -3, dy: -3), interactive: isFront)
                buttonRects.append((k, r))
            }
        case .win31:
            // The system-menu box on the left (a double-click closed the window; here one
            // click does), minimise and maximise on the right.
            // The Program Manager's 20-pt boxes, centred on the caption (the strip's last 2 pt are face).
            let bw: CGFloat = 20, bh: CGFloat = 20
            let y = ((h - 2 - bh) / 2).rounded()
            let sys = NSRect(x: 1, y: y, width: bw, height: bh)
            let max = NSRect(x: w - 1 - bw, y: y, width: bw, height: bh)
            let min = NSRect(x: max.minX - bw, y: y, width: bw, height: bh)
            for (k, r) in [(ChromeButtonKind.close, sys), (.minimize, min), (.maximize, max)] {
                tracker.add(k, r, interactive: true)
                buttonRects.append((k, r))
            }
        case .cde:
            // dtwm, measured off Solaris 8: the window-menu box on the left (here one click
            // closes, as a double-click did), minimise and maximise on the right, all 19 pt square.
            let s: CGFloat = 19
            let menu = NSRect(x: 0, y: 1, width: s, height: s)
            let max = NSRect(x: w - s, y: 1, width: s, height: s)
            let min = NSRect(x: max.minX - s, y: 1, width: s, height: s)
            for (k, r) in [(ChromeButtonKind.close, menu), (.minimize, min), (.maximize, max)] {
                tracker.add(k, r, interactive: true)
                buttonRects.append((k, r))
            }
        case .amiga:
            // Only the gadgets the window has (its real buttons, once measured); depth always.
            var kinds: Set<AmigaChrome.Gadget> = [.depth]
            if lights.isEmpty || lights[.close] != nil { kinds.insert(.close) }
            if lights.isEmpty || lights[.zoom] != nil { kinds.insert(.zoom) }
            if lights.isEmpty || lights[.minimize] != nil { kinds.insert(.iconify) }
            for (g, r) in AmigaChrome.titleGadgets(width: w, height: h, kinds: kinds) {
                let k = AmigaChrome.kind(g)
                tracker.add(k, r.insetBy(dx: -2, dy: -2), interactive: true)
                buttonRects.append((k, r))
            }
        case .beos:
            // The close box at the tab's left, the zoom box at its right, both 13 pt.
            let s: CGFloat = 13, y = ((h - s) / 2).rounded()
            for (k, r) in [(ChromeButtonKind.close, NSRect(x: 5, y: y, width: s, height: s)),
                           (.zoom, NSRect(x: w - 5 - s, y: y, width: s, height: s))] {
                tracker.add(k, r.insetBy(dx: -2, dy: -2), interactive: true)
                buttonRects.append((k, r))
            }
        case .photon:
            // Photon, measured off the File Manager: the menu box on the left (one click closes,
            // as with dtwm here), minimise and maximise together on the right, close apart.
            let menu = NSRect(x: 4, y: 4, width: 13, height: 15)
            let close = NSRect(x: w - 24, y: 4, width: 20, height: 15)
            let max = NSRect(x: close.minX - 24, y: 4, width: 16, height: 15)
            let min = NSRect(x: max.minX - 17, y: 4, width: 17, height: 15)
            for (k, r) in [(ChromeButtonKind.close, menu), (.minimize, min), (.maximize, max), (.close, close)] {
                tracker.add(k, r, interactive: true)
                buttonRects.append((k, r))
            }
        case .kde:
            // kwm 1.0, as its screenshots show: the window's icon and the pin on the left (drawn
            // only: macOS lets no app put another's window on top), then iconify, maximise and
            // close on the right, flat 16 pt squares.
            let s: CGFloat = 18, y: CGFloat = 5
            let close = NSRect(x: w - 4 - s, y: y, width: s, height: s)
            let max = NSRect(x: close.minX - s - 2, y: y, width: s, height: s)
            let min = NSRect(x: max.minX - s - 2, y: y, width: s, height: s)
            for (k, r) in [(ChromeButtonKind.minimize, min), (.maximize, max), (.close, close)] {
                tracker.add(k, r, interactive: true)
                buttonRects.append((k, r))
            }
        case .os2:
            // PM, measured off Warp 4's System Setup window: the system menu at the left, hide,
            // restore and maximise at the right, 14 pixels square. Restore works on a maximised
            // window only and is drawn without its frame otherwise, as Warp drew it.
            let u = OS2Bar.u, wr = w / u
            func r(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat) -> NSRect { NSRect(x: x * u, y: y * u, width: s * u, height: s * u) }
            var parts = [(ChromeButtonKind.close, r(3, 0, 18)), (.minimize, r(wr - 56, 2, 14)), (.maximize, r(wr - 20, 2, 14))]
            if zoomed { parts.append((.restore, r(wr - 38, 2, 14))) }
            for (k, rect) in parts {
                tracker.add(k, rect, interactive: true)
                buttonRects.append((k, rect))
            }
        case .gem:
            // GEM's window: the close box at the left end, the full box at the right; between it
            // and the title MultiTOS's iconify box (AES 4.1, 1993), the one way a window left.
            let g = GEMOverlayBar.units * GEMChrome.scale, s = GEMChrome.scale
            let full = NSRect(x: w - g, y: 0, width: g, height: g)
            let iconify = NSRect(x: full.minX - g + s, y: 0, width: g, height: g)
            for (k, r) in [(ChromeButtonKind.close, NSRect(x: 0, y: 0, width: g, height: g)), (.minimize, iconify), (.maximize, full)] {
                tracker.add(k, r, interactive: true)
                buttonRects.append((k, r))
            }
        case .win98:
            // 20x18 bevel buttons, the theme's own size: [min][max], a 2 pt gap, [close].
            let bw: CGFloat = 20, bh: CGFloat = 18
            let y: CGFloat = 2
            let close = NSRect(x: w - 2 - bw, y: y, width: bw, height: bh)
            let max = NSRect(x: close.minX - 2 - bw, y: y, width: bw, height: bh)
            let min = NSRect(x: max.minX - bw, y: y, width: bw, height: bh)
            for (k, r) in [(ChromeButtonKind.minimize, min), (.maximize, max), (.close, close)] {
                tracker.add(k, r, interactive: true)
                buttonRects.append((k, r))
            }
        case .aero:
            // The glass cluster hangs from the top edge: [min][max][close].
            let bw = AeroLook.buttonSize(.minimize).width, bh = AeroLook.buttonSize(.close).height, y = AeroLook.current?.basic == true ? AeroLook.basicButtonTop : 0
            let cw = AeroLook.buttonSize(.close).width
            let close = NSRect(x: w - 6 - cw, y: y, width: cw, height: bh)
            let max = NSRect(x: close.minX - bw, y: y, width: bw, height: bh)
            let min = NSRect(x: max.minX - bw, y: y, width: bw, height: bh)
            for (k, r) in [(ChromeButtonKind.minimize, min), (.maximize, max), (.close, close)] {
                tracker.add(k, r, interactive: true)
                buttonRects.append((k, r))
            }
        case .luna:
            let cs = ChromeStyleFactory.xp()
            let bw = cs.buttonSize.width, bh = cs.buttonSize.height
            let y = ((h - bh) / 2).rounded()
            let close = NSRect(x: w - cs.buttonInset - bw, y: y, width: bw, height: bh)
            let max = NSRect(x: close.minX - cs.buttonSpacing - bw, y: y, width: bw, height: bh)
            let min = NSRect(x: max.minX - cs.buttonSpacing - bw, y: y, width: bw, height: bh)
            for (k, r) in [(ChromeButtonKind.minimize, min), (.maximize, max), (.close, close)] {
                tracker.add(k, r, interactive: true)
                buttonRects.append((k, r))
            }
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        layoutControls()
        // Square, edge to edge: the bar covers the window's rounded top corners, and when the
        // window border is on it runs out over the frame too (`barFrame`), so the two are one.
        let b = bounds
        switch style {
        case .system6:    drawSystem6(b)
        case .system7:    drawSystem7(b)
        case .platinum:   drawPlatinum(b)
        case .win31:      drawWin31(b)
        case .cde:        drawCDE(b)
        case .photon:     drawPhoton(b)
        case .kde:        drawKDE(b)
        case .os2:        drawOS2(b)
        case .gem:        GEMOverlayBar.draw(b, title: title, front: isFront, buttons: buttonRects, pressed: { [tracker] in tracker.state(for: $0) == .pressed })
        case .beos:       drawBeOS(b)
        case .beTab:
            BeLook.drawHead(beHead, title: title, icon: icon, active: isFront, flipped: true, filled: zoomed,
                            pressed: buttonRects.first { tracker.state(for: $0.0) == .pressed }?.0,
                            hover: tracker.hovered != nil && tracker.hovered != .collapse, zoomed: zoomed, host: XPBeOS.isOn ? .xp : .mac)
        case .amiga:      drawAmiga(b)
        case .nextstep:   drawNextstep(b)
        case .win98:      drawWin98(b)
        case .luna:       Self.topCorners(b, radius: TitleBarOverlayController.barCornerRadius(for: .luna)).addClip(); drawLuna(b)
        case .aero:       Self.topCorners(b, radius: TitleBarOverlayController.barCornerRadius(for: .aero)).addClip(); drawAero(b)
        case .aqua:       drawAqua(b)
        case .snowLights: drawLights()
        case .fireLights: placeFireballs()
        }
    }

    /// The bar's outline with its two top corners rounded, the bottom square where it meets
    /// the window. Built from tangents (`appendArc(from:to:radius:)`), which reads the same in
    /// a flipped view; the angle form once mirrored and cut the right end of the bar off.
    static func topCorners(_ b: NSRect, radius r: CGFloat) -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: b.minX, y: b.maxY))
        p.line(to: NSPoint(x: b.minX, y: b.minY + r))
        p.appendArc(from: NSPoint(x: b.minX, y: b.minY), to: NSPoint(x: b.minX + r, y: b.minY), radius: r)
        p.line(to: NSPoint(x: b.maxX - r, y: b.minY))
        p.appendArc(from: NSPoint(x: b.maxX, y: b.minY), to: NSPoint(x: b.maxX, y: b.minY + r), radius: r)
        p.line(to: NSPoint(x: b.maxX, y: b.maxY))
        p.close()
        return p
    }

    /// A stretchable mask with the bar's rounded top corners, for `NSVisualEffectView.maskImage`
    /// (its coordinates are not flipped: the top is maxY).
    static func topCornersMask(radius r: CGFloat, height: CGFloat) -> NSImage {
        let w = r * 2 + 2
        let img = NSImage(size: NSSize(width: w, height: height), flipped: false) { rect in
            let p = NSBezierPath()
            p.move(to: NSPoint(x: rect.minX, y: rect.minY))
            p.line(to: NSPoint(x: rect.minX, y: rect.maxY - r))
            p.appendArc(from: NSPoint(x: rect.minX, y: rect.maxY), to: NSPoint(x: rect.minX + r, y: rect.maxY), radius: r)
            p.line(to: NSPoint(x: rect.maxX - r, y: rect.maxY))
            p.appendArc(from: NSPoint(x: rect.maxX, y: rect.maxY), to: NSPoint(x: rect.maxX, y: rect.maxY - r), radius: r)
            p.line(to: NSPoint(x: rect.maxX, y: rect.minY))
            p.close()
            NSColor.black.setFill()
            p.fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: r, left: r, bottom: 0, right: r)
        img.resizingMode = .stretch
        return img
    }

    // MARK: System 6

    private func drawSystem6(_ b: NSRect) {
        System6Chrome.titleBar(b, active: isFront)
        System6Chrome.black.setFill()
        NSRect(x: 0, y: b.height - 1, width: b.width, height: 1).fill()   // the frame line under the bar
        if isFront {
            for (k, r) in buttonRects {
                if k == .close { System6Chrome.closeBox(r, state: tracker.state(for: k)) }
                else {
                    // The zoom box: hollow, with the small square in its upper-left (y down here).
                    System6Chrome.white.setFill(); r.fill()
                    System6Chrome.black.setStroke()
                    let o = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)); o.lineWidth = 1.5; o.stroke()
                    let g = NSBezierPath(rect: NSRect(x: r.minX + 2.5, y: r.minY + 2.5, width: 4, height: 4)); g.lineWidth = 1; g.stroke()
                    if tracker.state(for: k) == .pressed { System6Chrome.black.setFill(); r.insetBy(dx: 3, dy: 3).fill() }
                }
            }
        }
        let left = (buttonRects.first { $0.0 == .close }?.1.maxX ?? 0) + 8
        let right = (buttonRects.first { $0.0 == .zoom }?.1.minX ?? b.width) - 8
        let font = System6Chrome.titleFont
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let width = min(title.size(withAttributes: attrs).width, max(0, right - left - 16))
        // The plaque is drawn by the helper at full title width; clip it to the room between the boxes.
        NSGraphicsContext.saveGraphicsState()
        NSRect(x: (b.width - width) / 2 - 8, y: 0, width: width + 16, height: b.height).clip()
        System6Chrome.titlePlaque(title, bar: b, font: font, active: isFront)
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: System 7.1

    private func drawSystem7(_ b: NSRect) {
        System7Chrome.titleBar(b, active: isFront, flipped: true)
        if isFront {
            for (k, r) in buttonRects {
                let pressed = tracker.state(for: k) == .pressed
                if k == .close { System7Chrome.closeBox(r, pressed: pressed, flipped: true) }
                else { System7Chrome.zoomBox(r, pressed: pressed, flipped: true) }
            }
        }
        let left = buttonRects.first { $0.0 == .close }?.1.maxX ?? 0
        let right = buttonRects.first { $0.0 == .zoom }?.1.minX ?? b.width
        System7Chrome.title(title, bar: b, active: isFront, flipped: true, minX: left, maxX: right)
    }

    // MARK: Windows 3.1

    private func drawWin31(_ b: NSRect) {
        Win31Chrome.face.setFill(); b.fill()
        let cap = NSRect(x: 0, y: 0, width: b.width, height: b.height - 2)
        let win30 = Win30.isActive   // 3.0: navy and teal checkered when active, white when not (Lastenheft 65, 2)
        if win30 && isFront { Win30.fill(cap, with: Win30.titlePattern(scale: window?.backingScaleFactor ?? 2), phase: .zero, in: self) }
        else { (win30 ? NSColor.white : isFront ? Win31Chrome.activeTitle : Win31Chrome.inactiveTitle).setFill(); cap.fill() }
        for (k, r) in buttonRects {
            let pressed = tracker.state(for: k) == .pressed
            Win31Chrome.face.setFill(); r.fill()
            bevel(r, raised: !pressed, hi: .white, lo: Win31Chrome.darkGray, edge: .black)
            Win31Chrome.black.setFill()
            switch k {
            case .close:
                // The system-menu glyph: a bar with a white line under it.
                NSRect(x: r.midX - 5, y: r.midY - 1, width: 10, height: 2).fill()
                NSColor.white.setFill(); NSRect(x: r.midX - 5, y: r.midY + 1, width: 10, height: 1).fill()
            case .minimize: triangle(in: r, pointingDown: true)
            default:
                if zoomed {   // restore: an up triangle over a down triangle
                    triangle(in: NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height / 2 + 1), pointingDown: false)
                    triangle(in: NSRect(x: r.minX, y: r.midY - 1, width: r.width, height: r.height / 2 + 1), pointingDown: true)
                } else { triangle(in: r, pointingDown: false) }
            }
        }
        let font = Win31Chrome.font(size: 14)
        let color = isFront ? Win31Chrome.titleText : win30 ? .black : Win31Chrome.inactiveTitleText
        let left = (buttonRects.first { $0.0 == .close }?.1.maxX ?? 0) + 6
        let right = (buttonRects.first { $0.0 == .minimize }?.1.minX ?? b.width) - 6
        drawCentredTitle(in: NSRect(x: left, y: cap.minY, width: max(0, right - left), height: cap.height), font: font, color: color)
    }

    /// Solaris 8's dtwm bar, from the screenshots: mauve when active (#B54A7B, edges #DEADC6
    /// and #522139, white title), the desktop grey when not (#ADB5C6, #DEDEE7, #5A636B, black).
    /// Photon's bar, row by row as the 6.2.1 File Manager shows it: black and #3F3F3F, a light
    /// line, a groove, the gradient, a dark line under it; grey-blue when the window is behind.
    private func drawPhoton(_ b: NSRect) {
        let (light, mid, dark, top, bottom) = isFront
            ? (NSColor.fromHex("#8EBDFF"), NSColor.fromHex("#5C8BDF"), NSColor.fromHex("#2A59AD"), NSColor.fromHex("#6695E9"), NSColor.fromHex("#4776CA"))
            : (NSColor.fromHex("#E3F3FF"), NSColor.fromHex("#B1C1D9"), NSColor.fromHex("#7F8FA7"), NSColor.fromHex("#B7C7DF"), NSColor.fromHex("#A5B5CD"))
        func row(_ y: CGFloat, _ c: NSColor) { c.setFill(); NSRect(x: 0, y: y, width: b.width, height: 1).fill() }
        NSGradient(starting: top, ending: bottom)?.draw(in: NSRect(x: 0, y: 6, width: b.width, height: 14), angle: 90)
        row(0, .black); row(1, NSColor.fromHex("#3F3F3F")); row(2, light); row(3, mid); row(4, dark); row(5, mid); row(20, dark)
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: 1, height: b.height).fill(); NSRect(x: b.width - 1, y: 0, width: 1, height: b.height).fill()
        NSColor.fromHex("#3F3F3F").setFill(); NSRect(x: 1, y: 1, width: 1, height: b.height - 1).fill(); NSRect(x: b.width - 2, y: 1, width: 1, height: b.height - 1).fill()
        light.setFill(); NSRect(x: 2, y: 2, width: 1, height: b.height - 3).fill()
        let face = NSColor.fromHex("#D6D6D6")
        for (k, r) in buttonRects {
            let pressed = tracker.state(for: k) == .pressed
            face.setFill(); r.fill()
            let hi = pressed ? NSColor.fromHex("#3F3F3F") : NSColor.fromHex("#F6F6F6"), lo = pressed ? NSColor.fromHex("#F6F6F6") : NSColor.fromHex("#3F3F3F")
            hi.setFill(); NSRect(x: r.minX, y: r.minY, width: r.width, height: 1).fill(); NSRect(x: r.minX, y: r.minY, width: 1, height: r.height).fill()
            lo.setFill(); NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1).fill(); NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height).fill()
            NSColor.fromHex("#3E3C3E").setFill()
            if r.minX < b.width / 2 {   // the menu box: three bars
                for i in 0..<3 { NSRect(x: r.minX + 3, y: r.minY + 4 + CGFloat(i) * 3, width: r.width - 6, height: 1).fill() }
            } else if k == .minimize {   // a bar with a small arrow down
                NSRect(x: r.minX + 4, y: r.minY + 4, width: r.width - 8, height: 1).fill()
                let a = NSBezierPath(); a.move(to: NSPoint(x: r.midX - 3, y: r.minY + 6)); a.line(to: NSPoint(x: r.midX + 3, y: r.minY + 6)); a.line(to: NSPoint(x: r.midX, y: r.minY + 9)); a.close(); a.fill()
                NSRect(x: r.minX + 4, y: r.maxY - 4, width: r.width - 8, height: 1).fill()
            } else if k == .maximize {   // the full square
                NSRect(x: r.minX + 3, y: r.minY + 3, width: r.width - 6, height: r.height - 6).frame()
            } else {                      // close: a square inside a square
                NSRect(x: r.midX - 5, y: r.midY - 5, width: 10, height: 10).frame()
                NSRect(x: r.midX - 2, y: r.midY - 2, width: 4, height: 4).fill()
            }
        }
        let left = buttonRects.first { $0.1.minX < b.width / 2 }?.1.maxX ?? 0
        let right = buttonRects.filter { $0.1.minX > b.width / 2 }.map(\.1.minX).min() ?? b.width
        let font = NSFont(name: "LucidaGrande", size: 12) ?? .systemFont(ofSize: 12)
        drawCentredTitle(in: NSRect(x: left + 4, y: 5, width: max(0, right - left - 8), height: 15), font: font,
                         color: isFront ? NSColor.fromHex("#000065") : .black)
    }

    /// kwm's bar after KDE 1.0's own screenshots: the grey frame, the window's icon and the pin,
    /// a sunken band shaded from dark blue into black with the title in white when the window is
    /// in front (main.C: activeBackground darkBlue, activeBlend black, shadedHorizontal), grey
    /// with a grey title behind, and the three flat buttons, sunk while pressed.
    private func drawKDE(_ b: NSRect) {
        KDEColors.face.setFill(); b.fill()
        KDEColors.light.setFill(); NSRect(x: 0, y: 1, width: b.width, height: 1).fill(); NSRect(x: 1, y: 1, width: 1, height: b.height - 1).fill()
        KDEColors.shadow.setFill(); NSRect(x: b.width - 1, y: 0, width: 1, height: b.height).fill()
        KDEColors.dark.setFill(); NSRect(x: b.width - 2, y: 1, width: 1, height: b.height - 1).fill()
        // Rows 4 to 24 hold the band; the glyphs are etched, #6E6E6E with white a point below right.
        let band0: CGFloat = 4, bandH = b.height - 7, midY = band0 + (bandH / 2).rounded()
        func etched(_ shape: (CGFloat) -> Void) {
            NSColor.white.setFill(); NSColor.white.setStroke(); shape(1)
            NSColor.fromHex("#6E6E6E").setFill(); NSColor.fromHex("#6E6E6E").setStroke(); shape(0)
        }
        if let icon {
            icon.draw(in: NSRect(x: 4, y: midY - 8, width: 16, height: 16), from: .zero, operation: .sourceOver,
                      fraction: 1, respectFlipped: true, hints: nil)
        }
        // The pin, lying down with its point to the left: needle, head, body, cap.
        let px: CGFloat = 23
        etched { o in
            NSRect(x: px + o, y: midY + o, width: 5, height: 1).fill()
            NSRect(x: px + 5 + o, y: midY - 3 + o, width: 1, height: 7).fill()
            NSRect(x: px + 6 + o, y: midY - 2 + o, width: 6, height: 1).fill(); NSRect(x: px + 6 + o, y: midY + 2 + o, width: 6, height: 1).fill()
            NSRect(x: px + 12 + o, y: midY - 3 + o, width: 1, height: 7).fill()
        }
        let firstButton = buttonRects.map(\.1.minX).min() ?? b.width
        let band = NSRect(x: px + 17, y: band0, width: max(0, firstButton - 4 - (px + 17)), height: bandH)
        KDEColors.panel1(band, sunken: true)
        let inner = band.insetBy(dx: 1, dy: 1)
        if isFront { NSGradient(starting: KDEColors.select, ending: .black)?.draw(in: inner, angle: 0) }
        let font = NSFont(name: "Helvetica-Bold", size: 13) ?? .boldSystemFont(ofSize: 13)
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: para,
                                                    .foregroundColor: isFront ? NSColor.white : KDEColors.dark]
        let th = (title as NSString).size(withAttributes: attrs).height
        (title as NSString).draw(in: NSRect(x: inner.minX + 4, y: inner.midY - th / 2, width: max(0, inner.width - 8), height: th),
                                 withAttributes: attrs)
        for (k, r) in buttonRects {
            let pressed = tracker.state(for: k) == .pressed
            if pressed { KDEColors.winButton(r, sunken: true) }
            let d: CGFloat = pressed ? 1 : 0
            etched { o in
                switch k {
                case .minimize: NSRect(x: r.midX - 1 + o + d, y: r.midY + o + d, width: 2, height: 2).fill()
                case .maximize: NSBezierPath(rect: NSRect(x: r.minX + 4.5 + o + d, y: r.minY + 4.5 + o + d, width: 9, height: 9)).stroke()
                default:
                    let x = NSBezierPath(); x.lineWidth = 1.3
                    x.move(to: NSPoint(x: r.minX + 3.5 + o + d, y: r.minY + 3.5 + o + d)); x.line(to: NSPoint(x: r.maxX - 3.5 + o + d, y: r.maxY - 3.5 + o + d))
                    x.move(to: NSPoint(x: r.maxX - 3.5 + o + d, y: r.minY + 3.5 + o + d)); x.line(to: NSPoint(x: r.minX + 3.5 + o + d, y: r.maxY - 3.5 + o + d))
                    x.stroke()
                }
            }
        }
    }

    /// Presentation Manager's title bar, measured off Warp 4 (32-Assets-OS2-Warp): the frame's
    /// grey face; the app's icon as the system menu; the title in a sunken box, #2800AA with white
    /// bold text in front, PM's halftone grey behind; the buttons raised in white and grey with
    /// their glyphs etched. Reference pixels times `OS2Bar.u`.
    private func drawOS2(_ b: NSRect) {
        let u = OS2Bar.u, wr = b.width / u
        func px(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) { NSRect(x: x * u, y: y * u, width: w * u, height: h * u).fill() }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ tl: NSColor, _ br: NSColor) {
            tl.setFill(); px(x, y, w, 1); px(x, y, 1, h)
            br.setFill(); px(x, y + h - 1, w, 1); px(x + w - 1, y, 1, h)
        }
        let grey = WarpColors.shade, white = NSColor.white
        WarpColors.face.setFill(); b.fill()
        icon?.draw(in: NSRect(x: 4 * u, y: 1 * u, width: 16 * u, height: 16 * u), from: .zero, operation: .sourceOver,
                   fraction: 1, respectFlipped: true, hints: nil)
        let title = NSRect(x: 22 * u, y: 0, width: max(0, wr - 58 - 22) * u, height: 18 * u)
        (isFront ? NSColor.fromHex("#2800AA") : NSColor.fromHex("#808080")).setFill(); title.fill()
        box(22, 0, max(0, wr - 58 - 22), 18, grey, white)
        let font = NSFont(name: "Helvetica-Bold", size: 15) ?? .boldSystemFont(ofSize: 15)
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white, .paragraphStyle: para]
        let th = (self.title as NSString).size(withAttributes: attrs).height
        (self.title as NSString).draw(in: NSRect(x: title.minX + 10 * u, y: title.midY - th / 2, width: max(0, title.width - 14 * u), height: th),
                                      withAttributes: attrs)
        let restore = NSRect(x: (wr - 38) * u, y: 2 * u, width: 14 * u, height: 14 * u)
        var buttons = buttonRects.filter { $0.0 != .close }
        if !buttons.contains(where: { $0.0 == .restore }) { buttons.append((.restore, restore)) }
        for (k, r) in buttons {
            let x = r.minX / u, y = r.minY / u
            let mark = k == .minimize ? OS2Bar.hide : k == .maximize ? OS2Bar.maximize : OS2Bar.restore
            let rows = OS2Bar.button(mark, pressed: tracker.state(for: k) == .pressed, framed: k != .restore || zoomed)
            for (ink, colour) in [(Character("w"), white), ("g", grey)] {   // one path each: no seams at 1x
                let path = NSBezierPath()
                for (j, row) in rows.enumerated() { for (i, c) in row.enumerated() where c == ink {
                    path.appendRect(NSRect(x: (x + CGFloat(i)) * u, y: (y + CGFloat(j)) * u, width: u, height: u))
                } }
                colour.setFill(); path.fill()
            }
        }
    }

    /// BeOS R5's tab: yellow when the window is in front, grey behind, a dark outline on three
    /// sides and none at the bottom, where it sits on the window. The close box is a raised
    /// square; the zoom box a small square over a bigger one.
    private func drawBeOS(_ b: NSRect) {
        let face = isFront ? NSColor.fromHex("#FFCB00") : NSColor.fromHex("#E8E8E8")
        let light = isFront ? NSColor.fromHex("#FFEC9C") : NSColor.fromHex("#FFFFFF")
        let shade = isFront ? NSColor.fromHex("#C89A00") : NSColor.fromHex("#B8B8B8")
        let edge = NSColor.fromHex("#505050")
        face.setFill(); b.fill()
        light.setFill()
        NSRect(x: 1, y: 1, width: b.width - 2, height: 1).fill()
        NSRect(x: 1, y: 1, width: 1, height: b.height - 1).fill()
        shade.setFill(); NSRect(x: b.width - 2, y: 1, width: 1, height: b.height - 1).fill()
        edge.setFill()
        NSRect(x: 0, y: 0, width: b.width, height: 1).fill()
        NSRect(x: 0, y: 0, width: 1, height: b.height).fill()
        NSRect(x: b.width - 1, y: 0, width: 1, height: b.height).fill()
        func box(_ r: NSRect, pressed: Bool) {
            let g = NSGradient(starting: pressed ? shade : light, ending: pressed ? light : face)
            g?.draw(in: r, angle: 45)
            edge.setStroke(); NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
        }
        for (k, r) in buttonRects {
            let pressed = tracker.state(for: k) == .pressed
            if k == .zoom {
                box(r, pressed: pressed)
                box(NSRect(x: r.minX + 2, y: r.minY + 2, width: 6, height: 6), pressed: pressed)
            } else {
                box(r, pressed: pressed)
            }
        }
        let left = (buttonRects.first { $0.0 == .close }?.1.maxX ?? 0) + 7
        let right = (buttonRects.first { $0.0 == .zoom }?.1.minX ?? b.width) - 6
        let attrs: [NSAttributedString.Key: Any] = [.font: TitleBarOverlayController.beosFont, .foregroundColor: NSColor.black]
        let s = (title as NSString).size(withAttributes: attrs)
        let r = NSRect(x: left, y: ((b.height - s.height) / 2).rounded(), width: max(0, right - left), height: s.height)
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        (title as NSString).draw(in: r, withAttributes: attrs.merging([.paragraphStyle: para]) { $1 })
    }

    /// AmigaOS 4.1: the banded bar, blue in front and silver behind, its gadgets and the title
    /// left-aligned, 16 pt past the closer (15 pt in when there is none).
    private func drawAmiga(_ b: NSRect) {
        AmigaChrome.drawTitleBar(in: b, active: isFront)
        for (k, r) in buttonRects {
            let g: AmigaChrome.Gadget = k == .close ? .close : (k == .minimize ? .iconify : (k == .zoom ? .zoom : .depth))
            AmigaChrome.drawGadget(g, in: r, tone: isFront ? .active : .inactive, pressed: tracker.state(for: k) == .pressed)
        }
        let left = buttonRects.first { $0.0 == .close }.map { $0.1.maxX + 16 } ?? 15
        let right = (buttonRects.filter { $0.0 != .close }.map { $0.1.minX }.min() ?? b.width) - 6
        AmigaChrome.drawTitle(title, in: b, left: left, right: right)
    }

    /// NeXTSTEP: black under the key window, #AAA with a black title under the others, and the
    /// two raised tiles (`NeXTChrome`, as RetroMac's own NeXT windows draw them).
    private func drawNextstep(_ b: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        NeXTChrome.titleBar(b, title: title, state: isFront ? .key : .inactive, in: ctx)
        for (k, r) in buttonRects {
            NeXTChrome.button(r, kind: k == .minimize ? .miniaturize : .close,
                              pressed: tracker.state(for: k) == .pressed, flipped: true, in: ctx)
        }
    }

    private func drawCDE(_ b: NSRect) {
        // IRIX's 4Dwm wears the same boxes in the template's greys, its title left in Helvetica
        // oblique; the window in front has the light bar and dark lettering (Lastenheft 34).
        let irix = RetroFrameTheme.key() == "irix"
        let face = NSColor.fromHex(irix ? (isFront ? "#BEBEB9" : "#9E9E9A") : (isFront ? "#B54A7B" : "#ADB5C6"))
        let light = NSColor.fromHex(irix ? (isFront ? "#F5F5EC" : "#C8C8C2") : (isFront ? "#DEADC6" : "#DEDEE7"))
        let dark = NSColor.fromHex(irix ? "#454548" : (isFront ? "#522139" : "#5A636B"))
        face.setFill(); b.fill()
        dark.setFill(); NSRect(x: 0, y: 0, width: b.width, height: 1).fill()   // the frame's inner edge
        func raised(_ r: NSRect, pressed: Bool = false) {
            (pressed ? dark : light).setFill()
            NSRect(x: r.minX, y: r.minY, width: r.width, height: 1).fill(); NSRect(x: r.minX, y: r.minY, width: 1, height: r.height).fill()
            (pressed ? light : dark).setFill()
            NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1).fill(); NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height).fill()
        }
        let bar = NSRect(x: 0, y: 1, width: b.width, height: b.height - 1)
        raised(bar)
        for (k, r) in buttonRects {
            let pressed = tracker.state(for: k) == .pressed
            raised(r, pressed: pressed)
            switch k {
            case .close:      raised(NSRect(x: r.midX - 5, y: r.midY - 1, width: 10, height: 3))   // the menu bar glyph
            case .minimize:   raised(NSRect(x: r.midX - 2, y: r.midY - 2, width: 4, height: 4))
            default:          raised(NSRect(x: r.midX - 6, y: r.midY - 6, width: 12, height: 12))
            }
        }
        let font = NSFont(name: "LucidaGrande", size: 13) ?? .systemFont(ofSize: 13)
        let left = (buttonRects.first { $0.0 == .close }?.1.maxX ?? 0)
        let right = (buttonRects.first { $0.0 == .minimize }?.1.minX ?? b.width)
        let title = NSRect(x: left, y: bar.minY, width: max(0, right - left), height: bar.height)
        raised(title)
        if irix {
            SGIChrome.drawText(self.title, in: title.insetBy(dx: 8, dy: 0), font: SGIChrome.font(14),
                               color: isFront ? SGIChrome.text : NSColor.fromHex("#4E4E4C"))
            return
        }
        drawCentredTitle(in: title, font: font, color: isFront ? .white : .black)
    }

    private func triangle(in r: NSRect, pointingDown: Bool) {
        let s = r.width * 0.22
        let cy = r.midY + (pointingDown ? 0.5 : -0.5)
        let p = NSBezierPath()
        if pointingDown {
            p.move(to: NSPoint(x: r.midX - s, y: cy - s * 0.7)); p.line(to: NSPoint(x: r.midX + s, y: cy - s * 0.7)); p.line(to: NSPoint(x: r.midX, y: cy + s * 0.7))
        } else {
            p.move(to: NSPoint(x: r.midX - s, y: cy + s * 0.7)); p.line(to: NSPoint(x: r.midX + s, y: cy + s * 0.7)); p.line(to: NSPoint(x: r.midX, y: cy - s * 0.7))
        }
        p.close(); p.fill()
    }

    /// A 3D bevel in this flipped view: light along the top and left, dark along the bottom
    /// and right (or the other way round when sunken), an outer edge in `edge`.
    private func bevel(_ r: NSRect, raised: Bool, hi: NSColor, lo: NSColor, edge: NSColor) {
        func line(_ rr: NSRect, _ c: NSColor) { c.setFill(); rr.fill() }
        let a = raised ? hi : lo, z = raised ? lo : hi
        line(NSRect(x: r.minX, y: r.minY, width: r.width, height: 1), a)
        line(NSRect(x: r.minX, y: r.minY, width: 1, height: r.height), a)
        line(NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1), raised ? edge : hi)
        line(NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height), raised ? edge : hi)
        line(NSRect(x: r.minX + 1, y: r.maxY - 2, width: r.width - 2, height: 1), z)
        line(NSRect(x: r.maxX - 2, y: r.minY + 1, width: 1, height: r.height - 2), z)
    }

    private func drawCentredTitle(in box: NSRect, font: NSFont, color: NSColor, shadow: NSShadow? = nil) {
        let para = NSMutableParagraphStyle(); para.alignment = .center; para.lineBreakMode = .byTruncatingTail
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: para]
        if let shadow { attrs[.shadow] = shadow }
        let h = title.size(withAttributes: attrs).height
        (title as NSString).draw(in: NSRect(x: box.minX, y: box.midY - h / 2, width: box.width, height: h), withAttributes: attrs)
    }

    // MARK: Windows 95 / 98 / Me

    private func drawWin98(_ b: NSRect) {
        let cs = ChromeStyleFactory.win98()   // colours follow the theme's scheme (Plus!)
        cs.windowFill.setFill(); b.fill()
        let cap = NSRect(x: 0, y: 0, width: b.width, height: 22)
        if isFront {
            cs.captionGradient?.draw(in: cap)
        } else {
            let a = cs.bevelShadow ?? NSColor(white: 0.5, alpha: 1), z = cs.bevelLight ?? NSColor(white: 0.75, alpha: 1)
            NSGradient(starting: a, ending: z)?.draw(in: cap, angle: 0)
        }
        var x: CGFloat = 3
        if let icon {
            icon.draw(in: NSRect(x: x, y: 3, width: 16, height: 16), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            x += 21
        }
        let hi = cs.bevelHilight ?? .white, lo = cs.bevelDkShadow ?? .black
        let light = cs.bevelLight ?? NSColor(white: 0.86, alpha: 1), shade = cs.bevelShadow ?? NSColor(white: 0.5, alpha: 1)
        for (k, r) in buttonRects {
            let pressed = tracker.state(for: k) == .pressed
            cs.windowFill.setFill(); r.fill()
            if pressed { bevel(r, raised: false, hi: hi, lo: shade, edge: lo) }
            else {
                bevel(r, raised: true, hi: light, lo: shade, edge: lo)
                hi.setFill(); NSRect(x: r.minX + 1, y: r.minY + 1, width: r.width - 2, height: 1).fill(); NSRect(x: r.minX + 1, y: r.minY + 1, width: 1, height: r.height - 2).fill()
            }
            let o: CGFloat = pressed ? 1 : 0
            NSColor.black.setFill(); NSColor.black.setStroke()
            switch k {
            case .minimize:
                NSRect(x: r.minX + 5 + o, y: r.maxY - 6 + o, width: 8, height: 2).fill()
            case .maximize:
                if zoomed {   // restore: two overlapping frames
                    frameGlyph(NSRect(x: r.minX + 7 + o, y: r.minY + 3 + o, width: 8, height: 7))
                    cs.windowFill.setFill(); NSRect(x: r.minX + 4 + o, y: r.minY + 6 + o, width: 8, height: 7).fill(); NSColor.black.setFill()
                    frameGlyph(NSRect(x: r.minX + 4 + o, y: r.minY + 6 + o, width: 8, height: 7))
                } else {
                    frameGlyph(NSRect(x: r.minX + 4 + o, y: r.minY + 3 + o, width: 12, height: 11))
                }
            default:
                let p = NSBezierPath(); p.lineWidth = 1.8
                p.move(to: NSPoint(x: r.minX + 6 + o, y: r.minY + 5 + o)); p.line(to: NSPoint(x: r.maxX - 6 + o, y: r.maxY - 5 + o))
                p.move(to: NSPoint(x: r.maxX - 6 + o, y: r.minY + 5 + o)); p.line(to: NSPoint(x: r.minX + 6 + o, y: r.maxY - 5 + o))
                p.stroke()
            }
        }
        let right = (buttonRects.map { $0.1.minX }.min() ?? b.width) - 4
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: cs.titleFont, .foregroundColor: isFront ? cs.titleColor : NSColor(white: 0.78, alpha: 1), .paragraphStyle: para]
        let h = title.size(withAttributes: attrs).height
        (title as NSString).draw(in: NSRect(x: x, y: cap.midY - h / 2, width: max(0, right - x), height: h), withAttributes: attrs)
    }

    /// The Windows "maximise" glyph: a frame with a thick top edge.
    private func frameGlyph(_ r: NSRect) {
        let p = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)); p.lineWidth = 1; p.stroke()
        NSRect(x: r.minX, y: r.minY, width: r.width, height: 2).fill()
    }

    // MARK: Windows 7 (Aero)

    private func drawAero(_ b: NSRect) {
        let cs = ChromeStyleFactory.win7()
        // The glass view behind this one blurs the desktop; only tints are painted here.
        let look = AeroLook.current   // the chosen glass colour, or Basic
        if let look {
            look.drawCaption(in: b, active: isFront, zoomed: zoomed)
        } else {
            NSColor(srgbRed: 0.271, green: 0.502, blue: 0.769, alpha: isFront ? 0.28 : 0.14).setFill(); b.fill()
            cs.captionGradient?.draw(in: b)
            NSGradient(colorsAndLocations: (NSColor.white.withAlphaComponent(0), 0), (NSColor.white.withAlphaComponent(0.55), 0.5), (NSColor.white.withAlphaComponent(0), 1))?
                .draw(in: NSRect(x: 0, y: b.height * 0.18, width: b.width, height: b.height * 0.24), angle: -90)
        }
        NSColor.white.withAlphaComponent(0.66).setStroke()
        NSBezierPath(rect: b.insetBy(dx: 1.5, dy: 1.5)).stroke()
        (look?.edge ?? NSColor.black.withAlphaComponent(0.55)).setStroke()
        NSBezierPath(rect: b.insetBy(dx: 0.5, dy: 0.5)).stroke()
        guard let close = buttonRects.first(where: { $0.0 == .close })?.1,
              let minR = buttonRects.first(where: { $0.0 == .minimize })?.1,
              let maxR = buttonRects.first(where: { $0.0 == .maximize })?.1 else { return }
        if look?.basic == true {
            for (k, r) in buttonRects { AeroLook.drawBasicButton(k, in: r.insetBy(dx: 1, dy: 0), state: tracker.state(for: k), active: isFront) }
        } else {
        let cluster = NSRect(x: minR.minX, y: 0, width: close.maxX - minR.minX, height: close.height)
        let path = NSBezierPath(roundedRect: cluster, xRadius: 4, yRadius: 4)
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        let W = { (a: CGFloat) in NSColor(srgbRed: 1, green: 1, blue: 1, alpha: a) }
        let K = { (a: CGFloat) in NSColor(srgbRed: 0, green: 0, blue: 0, alpha: a) }
        let glassR = NSRect(x: minR.minX, y: 0, width: maxR.maxX - minR.minX, height: close.height)
        if RetroFrameTheme.isVista { AeroLook.vistaButton?.draw(in: glassR, angle: 90) }
        else { NSGradient(colorsAndLocations: (W(0.5), 0), (W(0.3), 0.45), (K(0.1), 0.5), (K(0.1), 0.75), (W(0.5), 1))?.draw(in: glassR, angle: -90) }
        for k in [ChromeButtonKind.minimize, .maximize] where tracker.state(for: k) == .hovered {
            NSColor(srgbRed: 0.6, green: 0.85, blue: 1, alpha: 0.35).setFill(); (k == .minimize ? minR : maxR).fill()
        }
        let s = tracker.state(for: .close)
        var top = NSColor(srgbRed: 0.878, green: 0.631, blue: 0.592, alpha: 1), mid = NSColor(srgbRed: 0.812, green: 0.475, blue: 0.416, alpha: 1), bot = NSColor(srgbRed: 0.835, green: 0.310, blue: 0.212, alpha: 1)
        if s == .hovered { top = NSColor(srgbRed: 0.98, green: 0.72, blue: 0.66, alpha: 1); mid = NSColor(srgbRed: 0.90, green: 0.42, blue: 0.34, alpha: 1); bot = NSColor(srgbRed: 0.92, green: 0.28, blue: 0.16, alpha: 1) }
        if s == .pressed { top = NSColor(srgbRed: 0.72, green: 0.34, blue: 0.28, alpha: 1); mid = NSColor(srgbRed: 0.64, green: 0.20, blue: 0.14, alpha: 1); bot = NSColor(srgbRed: 0.58, green: 0.12, blue: 0.08, alpha: 1) }
        if !isFront { top = top.blended(withFraction: 0.5, of: .gray) ?? top; mid = mid.blended(withFraction: 0.5, of: .gray) ?? mid; bot = bot.blended(withFraction: 0.5, of: .gray) ?? bot }
        NSGradient(colorsAndLocations: (top, 0), (mid, 0.25), (mid, 0.5), (bot, 0.5), (bot, 1))?.draw(in: close, angle: -90)
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.withAlphaComponent(0.28).setFill()
        NSRect(x: maxR.minX, y: 1, width: 1, height: close.height - 2).fill()
        NSRect(x: close.minX, y: 1, width: 1, height: close.height - 2).fill()
        NSColor.black.withAlphaComponent(0.30).setStroke(); path.lineWidth = 1; path.stroke()
        }
        let ink = NSColor.black.withAlphaComponent(0.72)
        ink.setFill(); NSRect(x: minR.midX - 4, y: minR.midY + 1, width: 8, height: 2).fill()
        ink.setStroke(); ink.setFill()
        if zoomed {
            frameGlyph(NSRect(x: maxR.midX - 3, y: maxR.midY - 5, width: 8, height: 7))
            frameGlyph(NSRect(x: maxR.midX - 6, y: maxR.midY - 2, width: 8, height: 7))
        } else {
            frameGlyph(NSRect(x: maxR.midX - 5, y: maxR.midY - 4, width: 10, height: 8))
        }
        NSColor.white.setStroke()
        let xg = NSBezierPath(); xg.lineWidth = 2
        xg.move(to: NSPoint(x: close.midX - 4, y: close.midY - 4)); xg.line(to: NSPoint(x: close.midX + 4, y: close.midY + 4))
        xg.move(to: NSPoint(x: close.midX + 4, y: close.midY - 4)); xg.line(to: NSPoint(x: close.midX - 4, y: close.midY + 4))
        xg.stroke()
        var x: CGFloat = 8
        if let icon {
            icon.draw(in: NSRect(x: x, y: (b.height - 16) / 2, width: 16, height: 16), from: .zero, operation: .sourceOver, fraction: isFront ? 1 : 0.7, respectFlipped: true, hints: nil)
            x += 20
        }
        let glow = NSShadow(); glow.shadowColor = NSColor.white.withAlphaComponent(0.95); glow.shadowOffset = .zero; glow.shadowBlurRadius = 4
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        var attrs: [NSAttributedString.Key: Any] = look?.titleAttributes(cs.titleFont, active: isFront, zoomed: zoomed)
            ?? [.font: cs.titleFont, .foregroundColor: isFront ? NSColor.black : NSColor(white: 0.35, alpha: 1), .shadow: glow]
        attrs[.paragraphStyle] = para
        let size = title.size(withAttributes: attrs), h = size.height, room = max(0, minR.minX - 8 - x)
        look?.drawHaze(behind: NSRect(x: x, y: (b.height - h) / 2, width: min(size.width, room), height: h), zoomed: zoomed)
        (title as NSString).draw(in: NSRect(x: x, y: (b.height - h) / 2, width: room, height: h), withAttributes: attrs)
    }

    /// The three orbs, and nothing else: the panel is clear around them. 10.6 shows the ×, −
    /// and + on all three as soon as the pointer is over any of them.
    // MARK: Fireballs (Halloween)

    /// The three balls are layers of their own, so they can glow and flicker without the panel
    /// drawing again; a draw only puts them where the lights are and shows their glyphs.
    private var fireballs: [ChromeButtonKind: Fireball] = [:]

    private func placeFireballs() {
        guard let host = layer else { return }
        let hovering = (tracker.hovered != nil || tracker.pressed != nil) && isFront
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (kind, r) in buttonRects {
            let ball = fireballs[kind] ?? {
                let b = Fireball(kind: kind)
                host.addSublayer(b)
                fireballs[kind] = b
                return b
            }()
            ball.frame = r
            ball.show(glyph: hovering, pressed: tracker.state(for: kind) == .pressed, active: isFront)
        }
        CATransaction.commit()
    }

    private func drawLights() {
        if MavericksLook.drawLights(buttonRects.map { ($0.0 == .close ? .close : $0.0 == .minimize ? .minimize : .zoom, $0.0, $0.1) }, tracker: tracker, active: isFront, disabled: disabled) { return }
        let hovering = tracker.hovered != nil || tracker.pressed != nil
        for (kind, r) in buttonRects {
            let light: SnowLeopardChrome.Light = kind == .close ? .close : (kind == .minimize ? .minimize : .zoom)
            let pressed = tracker.state(for: kind) == .pressed
            SnowLeopardChrome.drawLight(r, light, active: isFront, flipped: true)
            if pressed { NSColor.black.withAlphaComponent(0.18).setFill(); NSBezierPath(ovalIn: r).fill() }
            if hovering && isFront { SnowLeopardChrome.drawGlyph(light, in: r) }
        }
    }

    /// Mac OS X 10.0: the white pinstriped bar, the three gems (with ×, − and + while the
    /// pointer is over them), the title centred between them and the pill.
    private func drawAqua(_ b: NSRect) {
        AquaChrome.titleBar(b, active: isFront, flipped: true)
        let overLights = [ChromeButtonKind.close, .minimize, .zoom].contains { tracker.hovered == $0 || tracker.pressed == $0 }
        var left: CGFloat = 0, right = b.width
        for (kind, r) in buttonRects {
            let pressed = tracker.state(for: kind) == .pressed
            if kind == .collapse {
                AquaChrome.pill(r, active: isFront && (MacLuna.isOn || pill != .locked), pressed: pressed, flipped: true, enabled: pill != .locked)
                right = r.minX
                continue
            }
            let light: SnowLeopardChrome.Light = kind == .close ? .close : (kind == .minimize ? .minimize : .zoom)
            AquaGem.draw(r, light, active: isFront, pressed: pressed, flipped: true, enabled: !disabled.contains(kind), zoomed: zoomed)
            if overLights, !MacLuna.isOn { SnowLeopardChrome.drawGlyph(light, in: r) }
            left = max(left, r.maxX)
        }
        AquaChrome.title(title, bar: b, active: isFront, flipped: true, minX: left, maxX: right, icon: icon)
    }

    /// The bar the Applications widget draws (os9.ca's CSS), line for line — see `PlatinumBar`.
    /// The proxy icon before the title is the theme's icon for the app, as the widget shows a
    /// folder before "Applications".
    /// Mac OS 8 and 9: an inactive window lost the pinstripes and the boxes, leaving the grey
    /// title on a flat bar. Copland D11E4 wears the same bar with its own boxes (StandardTheme
    /// `pixs` 3100 – 3121).
    private func drawPlatinum(_ b: NSRect) {
        PlatinumBar.drawBar(b, active: isFront, stripes: isFront, closed: shaded)
        if isFront {
            for (k, r) in buttonRects {
                if PlatinumBar.isCopland {
                    let base = k == .close ? "close" : k == .zoom ? "zoom" : "collapse"
                    let img = ChromeAssets.image(dir: "copland", base: base, state: tracker.state(for: k) == .pressed ? .pressed : .normal)
                    img?.draw(in: r.insetBy(dx: -1, dy: -1), from: .zero, operation: .sourceOver, fraction: 1,
                              respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
                } else {
                    PlatinumBar.drawBox(r, active: true, state: tracker.state(for: k))
                    if k == .zoom { PlatinumBar.zoomGlyph(in: r, active: true) }
                    if k == .collapse { PlatinumBar.collapseGlyph(in: r, active: true) }
                }
            }
        }
        let left = (buttonRects.first { $0.0 == .close }?.1.maxX ?? 0) + 8
        let right = (buttonRects.first { $0.0 == .zoom }?.1.minX ?? b.width) - 8
        PlatinumBar.drawTitle(title, icon: icon, in: b, active: isFront, minX: left, maxX: right)
    }

    private func drawLuna(_ b: NSRect) {
        let cs = ChromeStyleFactory.xp()
        let slate = RetroFrameTheme.isLonghorn
        let luna = LunaPalette.current   // Olive Green or Silver
        if slate {
            // Slate's caption changes brightness across its width (Bild 4: dark at the ends, light
            // a third in), over a gloss that is lighter at the top; paler when behind.
            NSGradient(colors: ["#4B504D", "#8A8C87", "#A6A5A6", "#A6A6A8", "#8B8C86", "#737476", "#555756"].map { NSColor.fromHex($0) },
                       atLocations: [0, 0.30, 0.43, 0.56, 0.68, 0.81, 1], colorSpace: .sRGB)?.draw(in: b, angle: 0)
            NSGradient(starting: NSColor(white: 1, alpha: 0.22), ending: NSColor(white: 0, alpha: 0.18))?.draw(in: b, angle: 90)
            if !isFront { NSColor(white: 0.85, alpha: 0.45).setFill(); b.fill(using: .sourceOver) }
        } else if let luna {
            (isFront ? luna.caption : luna.captionInactive).draw(in: b, flipped: true)
        } else if isFront {
            cs.captionGradient?.draw(in: b)
        } else {
            NSGradient(starting: NSColor(srgbRed: 0.55, green: 0.66, blue: 0.91, alpha: 1),
                       ending: NSColor(srgbRed: 0.47, green: 0.58, blue: 0.86, alpha: 1))?.draw(in: b, angle: -90)
        }
        NSColor.white.withAlphaComponent(0.45).setFill()
        NSRect(x: 1, y: 0, width: b.width - 2, height: 1).fill()
        var x: CGFloat = 8
        if let icon {
            icon.draw(in: NSRect(x: x, y: (b.height - 16) / 2, width: 16, height: 16), from: .zero,
                      operation: .sourceOver, fraction: isFront ? 1 : 0.7, respectFlipped: true, hints: nil)
            x += 20
        }
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.6)
        shadow.shadowOffset = NSSize(width: 1, height: -1)
        var attrs: [NSAttributedString.Key: Any] = [.font: cs.titleFont,
                                                   .foregroundColor: isFront ? NSColor.white : NSColor(white: 0.9, alpha: 1)]
        if isFront { attrs[.shadow] = shadow }   // XP dropped the emboss on an inactive caption
        if let luna { attrs = luna.titleAttributes(cs.titleFont, active: isFront) }
        let avail = (buttonRects.map { $0.1.minX }.min() ?? b.width) - 8 - x
        let s = title.size(withAttributes: attrs)
        (title as NSString).draw(in: NSRect(x: x, y: (b.height - s.height) / 2, width: max(0, avail), height: s.height),
                                 withAttributes: attrs)
        for (k, r) in buttonRects {
            let base: String
            switch k {
            case .close: base = "close"
            case .maximize: base = zoomed ? "restore" : "max"   // a maximised window offers Restore
            default: base = "min"
            }
            if let img = ChromeAssets.image(dir: slate ? "slate" : LunaPalette.buttons, base: base, state: tracker.state(for: k)) {
                // Inactive captions paled their buttons along with the gradient.
                img.draw(in: r, from: .zero, operation: .sourceOver, fraction: isFront ? 1 : 0.75, respectFlipped: true, hints: nil)
            }
        }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        // A click on a window that is not in front brings it there first, as the real bar would.
        if !isFront { onActivate?() }
        // Platinum shows no boxes on an inactive window: the click only brings it forward.
        let boxesHidden = !isFront && style == .platinum
        if !boxesHidden, tracker.mouseDown(at: p) { needsDisplay = true; return }
        if style == .beTab {
            if beHead.icon.insetBy(dx: -4, dy: -4).contains(p) { if event.clickCount == 2 { onAction?(.close) } else { onWindowMenu?() }; return }
            guard zoomed || beHead.holds(p) else { return }
        }
        if deadZone.contains(p) {
            if event.clickCount == 2 { if let action = style.doubleClickAction { onAction?(action) }; return }
            // Only a press that may become a drag prepares one: a button or a double click
            // that did left a drag half begun, which held up the room above and the next drag.
            onPress?()
            dragStart = pointer()
            dragging = false
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if tracker.mouseDragged(to: p) { needsDisplay = true }
        guard let start = dragStart else { return }
        let now = pointer()
        let delta = NSPoint(x: now.x - start.x, y: now.y - start.y)
        if !dragging, abs(delta.x) < 3, abs(delta.y) < 3 { return }
        dragging = true
        onDrag?(delta)
    }

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let (fire, redraw) = tracker.mouseUp(at: p)
        if redraw { needsDisplay = true }
        if let fire { onAction?(fire) }
        if dragStart != nil { dragStart = nil; dragging = false; onDragEnd?() }
    }

    override func mouseMoved(with event: NSEvent) {
        hover(at: convert(event.locationInWindow, from: nil))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseExited(with event: NSEvent) {
        hoverEnded()
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}

/// The patch over the real traffic lights: the real title bar's own colour, photographed just
/// beside the lights and stretched across them. Until the photograph arrives it is clear.
final class LightsPatchView: NSView {
    var image: NSImage? { didSet { needsDisplay = true } }
    var onActivate: (() -> Void)?
    var onDrag: ((NSPoint) -> Void)?
    var onDragEnd: (() -> Void)?
    var onPress: (() -> Void)?
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    private var dragStart: NSPoint?
    private var dragging = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let image else { return }
        image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                   hints: [.interpolation: NSImageInterpolation.high])
    }
    override func mouseDown(with event: NSEvent) { onPress?(); onActivate?(); dragStart = pointer(); dragging = false }
    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        let now = pointer()
        let delta = NSPoint(x: now.x - start.x, y: now.y - start.y)
        if !dragging, abs(delta.x) < 3, abs(delta.y) < 3 { return }   // the bar's own threshold
        dragging = true
        onDrag?(delta)
    }
    override func mouseUp(with event: NSEvent) { if dragStart != nil { dragStart = nil; dragging = false; onDragEnd?() } }
}

/// One of Halloween's fireballs in place of a traffic light: a hot core going red to the edge,
/// a flickering glow round it, and ×, − or + over it while the pointer is near. Three reds tell
/// them apart: fire red to close, orange red to minimise, blood red to zoom. The glow moves by
/// opacity only, at about 15 frames a second, and not at all under Reduce Motion.
final class Fireball: CALayer {
    private let core = CAGradientLayer()
    private let heat = CAGradientLayer()
    private let glow = CALayer()
    private let shade = CALayer()
    private let glyph = CAShapeLayer()
    private let kind: ChromeButtonKind

    init(kind: ChromeButtonKind) {
        self.kind = kind
        super.init()
        let (hot, edge): (NSColor, NSColor) = switch kind {
        case .close:    (NSColor(srgbRed: 1.0, green: 0.78, blue: 0.45, alpha: 1), NSColor(srgbRed: 0.88, green: 0.10, blue: 0.06, alpha: 1))
        case .minimize: (NSColor(srgbRed: 1.0, green: 0.88, blue: 0.50, alpha: 1), NSColor(srgbRed: 0.92, green: 0.34, blue: 0.06, alpha: 1))
        default:        (NSColor(srgbRed: 0.98, green: 0.55, blue: 0.40, alpha: 1), NSColor(srgbRed: 0.52, green: 0.02, blue: 0.10, alpha: 1))
        }
        glow.backgroundColor = edge.withAlphaComponent(0.55).cgColor
        glow.shadowColor = edge.cgColor
        glow.shadowOffset = .zero
        glow.shadowRadius = 4
        glow.shadowOpacity = 1
        addSublayer(glow)
        core.type = .radial
        core.colors = [hot.cgColor, edge.cgColor, edge.blended(withFraction: 0.45, of: .black)!.cgColor]
        core.locations = [0, 0.62, 1]
        core.startPoint = CGPoint(x: 0.42, y: 0.38)   // the light comes from above, a little left
        core.endPoint = CGPoint(x: 1.05, y: 1.05)
        addSublayer(core)
        // The ember inside: a bright spot that flares and dies down.
        heat.type = .radial
        heat.colors = [NSColor(srgbRed: 1, green: 0.95, blue: 0.7, alpha: 0.95).cgColor, NSColor(srgbRed: 1, green: 0.6, blue: 0.2, alpha: 0).cgColor]
        heat.startPoint = CGPoint(x: 0.5, y: 0.5)
        heat.endPoint = CGPoint(x: 1, y: 1)
        addSublayer(heat)
        // Pressed or in a window behind: darker, never see-through — the real light lies under it.
        shade.backgroundColor = NSColor.black.cgColor
        shade.opacity = 0
        addSublayer(shade)
        glyph.fillColor = nil
        glyph.strokeColor = NSColor.black.withAlphaComponent(0.6).cgColor
        glyph.lineCap = .round
        glyph.isHidden = true
        addSublayer(glyph)
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let slow = CAFrameRateRange(minimum: 10, maximum: 20, preferred: 15)
        let beat: [ChromeButtonKind: CFTimeInterval] = [.close: 1.3, .minimize: 1.7, .zoom: 2.1]
        let flicker = CAKeyframeAnimation(keyPath: "opacity")
        flicker.values = [0.55, 1, 0.7, 0.95, 0.6, 0.85, 0.55]
        flicker.duration = beat[kind] ?? 1.5
        flicker.repeatCount = .infinity
        flicker.calculationMode = .cubic
        flicker.preferredFrameRateRange = slow
        glow.add(flicker, forKey: "flicker")
        // Visible at 12 pt: the hot spot wanders inside the ball, and the ember flares.
        let wander = CAKeyframeAnimation(keyPath: "startPoint")
        wander.values = [CGPoint(x: 0.42, y: 0.38), CGPoint(x: 0.6, y: 0.45), CGPoint(x: 0.5, y: 0.62),
                         CGPoint(x: 0.36, y: 0.52), CGPoint(x: 0.42, y: 0.38)].map { NSValue(point: $0) }
        wander.duration = (beat[kind] ?? 1.5) * 2.2
        wander.repeatCount = .infinity
        wander.calculationMode = .cubic
        wander.preferredFrameRateRange = slow
        core.add(wander, forKey: "wander")
        let flare = CAKeyframeAnimation(keyPath: "opacity")
        flare.values = [0.15, 0.85, 0.3, 1, 0.2, 0.7, 0.15]
        flare.duration = (beat[kind] ?? 1.5) * 1.3
        flare.repeatCount = .infinity
        flare.calculationMode = .cubic
        flare.preferredFrameRateRange = slow
        heat.add(flare, forKey: "flare")
    }

    override init(layer: Any) {
        kind = (layer as? Fireball)?.kind ?? .close
        super.init(layer: layer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSublayers() {
        super.layoutSublayers()
        let b = bounds
        for l in [core, glow, shade] as [CALayer] { l.frame = b; l.cornerRadius = b.width / 2 }
        core.masksToBounds = true
        heat.frame = b.insetBy(dx: b.width * 0.12, dy: b.height * 0.12)
        heat.cornerRadius = heat.frame.width / 2
        glow.shadowPath = CGPath(ellipseIn: b, transform: nil)
        glyph.frame = b
        let i = b.width * 0.3, p = CGMutablePath()
        switch kind {
        case .close:
            p.move(to: CGPoint(x: i, y: i)); p.addLine(to: CGPoint(x: b.width - i, y: b.height - i))
            p.move(to: CGPoint(x: b.width - i, y: i)); p.addLine(to: CGPoint(x: i, y: b.height - i))
        case .minimize:
            p.move(to: CGPoint(x: i, y: b.midY)); p.addLine(to: CGPoint(x: b.width - i, y: b.midY))
        default:
            p.move(to: CGPoint(x: i, y: b.midY)); p.addLine(to: CGPoint(x: b.width - i, y: b.midY))
            p.move(to: CGPoint(x: b.midX, y: i)); p.addLine(to: CGPoint(x: b.midX, y: b.height - i))
        }
        glyph.path = p
        glyph.lineWidth = max(1, b.width * 0.1)
    }

    func show(glyph visible: Bool, pressed: Bool, active: Bool) {
        glyph.isHidden = !visible
        shade.opacity = pressed ? 0.3 : (active ? 0 : 0.45)
        // Only the front window's fire burns; the others stand still where they are.
        if active, speed == 0 {
            let paused = timeOffset
            speed = 1; timeOffset = 0; beginTime = 0
            beginTime = convertTime(CACurrentMediaTime(), from: nil) - paused
        } else if !active, speed != 0 {
            let now = convertTime(CACurrentMediaTime(), from: nil)
            speed = 0; timeOffset = now
        }
    }
}
