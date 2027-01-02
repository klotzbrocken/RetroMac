import AppKit
import Carbon.HIToolbox
import Combine
import SkyLightBridge

final class DockController {
    static let shared = DockController()

    /// The retro bar's frame on screen (AppKit coordinates), or nil while it is not up. The
    /// title-bar overlay keeps a zoomed window off it, the way a maximised window stopped at
    /// the taskbar.
    var barScreenFrame: NSRect? {
        guard let w = window, w.isVisible else { return nil }
        return vistaBar ?? w.frame
    }
    /// Vista's bar without the strip its orb stands over: only the bar keeps others out (document 77).
    private var vistaBar: NSRect? {
        guard VistaTaskbar.isOn, let w = window, let v = dockView else { return nil }
        return Self.barFrame(window: w.frame, screen: (w.screen ?? NSScreen.main)?.frame ?? w.frame, mag: v.magnificationOverflow, ends: 0)
    }

    /// The theme is on without its dock or taskbar, and the Mac's own Dock stays (GitHub #20).
    /// Not under "Dock only", which would leave nothing of the theme, nor in the themes whose
    /// panel is the desktop itself.
    static var usesMacDock: Bool {
        usesMacDock(wanted: AppSettings.shared.dockUseMacDock, dockOnly: AppSettings.shared.dockOnly,
                    config: ThemeManager.shared.activeTheme?.config)
    }
    static func usesMacDock(wanted: Bool, dockOnly: Bool, config: DockThemeConfig?) -> Bool {
        wanted && !dockOnly && config?.hidesDock == false
    }

    private var window: DockWindow?
    /// The taskbar's frame, for the free area its menu arranges windows in.
    var dockWindowFrame: NSRect? { vistaBar ?? window?.frame }
    /// Back on top of a full-screen panel at the dock's own level (Launchpad).
    func raiseWindow() { window?.orderFrontRegardless() }
    private var dockView: DockView?

    /// QA (RETROMAC_HOVER_DOCK): the dock as it looks with the pointer resting on item `i`.
    func hoverForScreenshot(item i: Int) { dockView?.hoverForScreenshot(item: i) }
    #if DEBUG
    func p120QAMenu() { dockView?.showDiskMenuForQA() }
    /// QA: the free taskbar's menu (or the clock's), closed again after eight seconds.
    func taskbarQAMenu(clock: Bool) {
        guard let v = dockView else { return }
        let t = Timer(timeInterval: 8, repeats: false) { _ in NSMenu.qaOpen?.cancelTracking(); v.dismissMenuForQA() }
        RunLoop.main.add(t, forMode: .common)
        showDockPositionMenu(at: clock ? v.qaClockPoint : NSPoint(x: v.bounds.midX, y: v.bounds.midY))
    }
    /// QA: the tile menu of `bundleID` as a right-click opens it, closed again after eight seconds.
    func tileQAMenu(_ bundleID: String) {
        guard let tile = dockView?.tileScreenRect(bundleID) else { return P120.qa("no tile " + bundleID) }
        showContextMenu(for: bundleID, at: NSPoint(x: tile.midX, y: tile.midY))
        P120.qa("tile menu open \(PlatinumMenuController.shared.isOpen) \(PlatinumMenuController.shared.openFrames) tile \(tile)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { PlatinumMenuController.shared.dismissAll() }
    }
    #endif
    func taskButtonScreenRect(for window: AXUIElement) -> NSRect? { dockView?.taskButtonScreenRect(for: window) }
    func taskButtonScreenRect(forOwn window: NSWindow) -> NSRect? { dockView?.taskButtonScreenRect(forOwn: window) }
    /// QA (RETROMAC_OPEN_TASK_OVERFLOW): the taskbar's » list, as its button opens it.
    func openTaskOverflow() { dockView?.openTaskOverflow() }
    func offerProgram(_ id: String, at screen: NSPoint) -> Bool { window?.isVisible == true && dockView?.offerProgram(id, at: screen) == true }
    func dropProgram(_ id: String, at screen: NSPoint) -> Bool { window?.isVisible == true && dockView?.dropProgram(id, at: screen) == true }
    func itemScreenRect(bundleID: String) -> NSRect? { dockView?.itemScreenRect(bundleID: bundleID) }

    /// The launcher shortcut on a Windows theme: the Start menu, as the button opens it.
    func openStartMenuFromKeyboard() -> Bool {
        guard let w = window, w.isVisible, let dockView, dockView.hasStartButton else { return false }
        dockView.toggleStartMenu()
        return true
    }
    private var isStarted = false       // guards re-entrancy for dock-less themes (Win 3.1)
    private var screenObserver: NSObjectProtocol?
    private var fullscreenObserver: NSObjectProtocol?
    private var settingsObservers: [AnyCancellable] = []
    private var isVisible = false
    /// A bundled game owns the screen — get out of its way. `isFrontmostAppFullscreen()` can't
    /// see these: it detects fullscreen by the app having its own Mission Control Space, and
    /// engines like Stratagus use a borderless desktop-sized window instead, on our Space.
    /// The dock floats at level 24, so without this it draws straight over the game.
    private var suspendedForGame = false
    /// The taskbar is hidden because a simulated Explorer crash is running.
    private var suspendedForCrash = false
    private var manualToggle: Bool?
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var didHideSystemDock = false
    /// Whether the theme has the Mac's Dock hidden right now (ThemeSpaces shows it on a plain Space).
    var hidesSystemDock: Bool { didHideSystemDock }
    private var hidViaCoreDock = false             // true → hidden live via CoreDock (no killall, no window restack)
    private var lastAppliedHidePosition: String?   // guards against re-running killall Dock per theme switch
    private var systemDockWatch: Timer?            // notices the real Dock being brought back from outside
    private var dockOpGeneration = 0               // supersedes stale async hide/restore completions
    private var originalDockAutoHide: Bool?
    private var originalDockPosition: String?
    private var originalMinimizeToApp: Bool?
    private var originalMinEffect: String?
    private var originalAutohideDelay: String?
    private var originalNoBouncing: String?   // "": the key was not there

    // Auto-hide state
    private var autoHidePoll: Timer?
    private var autoHideLastPointer = NSPoint(x: -1, y: -1)
    private var autoHideVisible = false
    private var autoHideAnimating = false
    private let autoHideTriggerHeight: CGFloat = 5    // px from screen bottom to trigger show
    private let autoHideLeaveMargin: CGFloat = 20     // px above dock to trigger hide

    func start() {
        guard !isStarted else { return }
        isStarted = true
        print("[Dock] Starting")

        ThemeManager.shared.reload()
        AppManager.shared.syncThemeFolders(ThemeManager.shared.activeTheme?.config)
        AppManager.shared.syncThemeApps(ThemeManager.shared.activeTheme?.config.dock.apps ?? [])
        // Everything that puts something on screen waits until the boot screen is up, so turning
        // a theme on shows the boot screen and then the finished desktop, never the desktop being
        // assembled. Dock-only changes nothing but the dock, so it has no boot splash and runs
        // straight away — the same rule as the theme-switch path in the sink.
        let build = { [weak self] in
            guard let self = self else { return }
            // Simulated crashes belong to the themed desktop, so they live and die with it.
            CrashScheduler.shared.start()
            let hidesDock = ThemeManager.shared.activeTheme?.config.hidesDock ?? false
            if !hidesDock {
                self.createWindow()
            } else {
                self.tearDownWindow()
            }
            self.registerHotkey()
            self.applySystemDockPolicy()
            DesktopIconsController.shared.update()
            ProgramManagerController.shared.update()
            SGIDesktopController.shared.update()
            BeOSDeskbarController.shared.update()
            ControlStripController.shared.update()
            ApplicationMenuController.shared.update()
            NextMenuController.shared.update()
            NextDockController.shared.update()
            CDEFrontPanelController.shared.update()
            AmigaScreenBarController.shared.update()
            PhotonDesktopController.shared.update()
            WarpCenterController.shared.update()
            KDEDesktopController.shared.update()
            GEMDesktopController.shared.update()
            RhapsodyMenuBarController.shared.update()
            ClassicMenuBarController.shared.update()
            WindowSwitcher.shared.update()
            AeroSnap.shared.update()
            NextRunningAppsController.shared.update()
            NextMiniwindowsController.shared.update()
            WindowBorderController.shared.update()
            RainbowAppleController.shared.update()
            if AppSettings.shared.hideMenuBar {
                SystemUIHelper.setMenuBarAutoHide(true)
            }
            SystemUIHelper.syncDesktopSource()
        }
        if !AppSettings.shared.dockOnly, let theme = ThemeManager.shared.activeTheme {
            SplashController.shared.cover(for: theme, then: build)
        } else {
            build()
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.repositionWindow()
        }

        fullscreenObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            // Short delay: wallpaper changes and window recreation can trigger
            // transient space-change notifications where isOnActiveSpace is briefly
            // unreliable. Let the window state settle before evaluating.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                self?.evaluateVisibility()
            }
        }

        observeSettings()
        evaluateVisibility()

        // Track minimized windows (AX): clicking an app's dock tile restores them —
        // with the system Dock hidden, the tile click is how windows come back.
        MinimizedWindowTracker.shared.start()
        // (Screensaver idle-watch is started at app launch, not here — it must work even
        //  when the themed dock is off.)

        if autoHideActive {
            installAutoHideMonitors()
        }

        if AppSettings.shared.dockFix {
            WorkAreaKeeper.shared.start()
        }
    }

    /// Stop the dock. Pass `synchronous: true` from the quit path so the system-Dock restore
    /// completes before the process exits.
    func stop(synchronous: Bool = false) {
        print("[Dock] Stopping")
        CrashScheduler.shared.stop()
        CrashDirector.shared.teardown(.themeStopped)
        removeAutoHideMonitors()
        WorkAreaKeeper.shared.stop()
        MinimizedWindowTracker.shared.stop()
        // (Screensaver idle-watch keeps running while the app lives; it is not tied to the dock.)
        // Un-hide any apps the Win98 "Show Desktop" tile hid — the tile is gone now.
        DockView.restoreShowDesktop()

        // Tear down ALL of RetroMac's own screen-edge windows BEFORE restoring the system Dock.
        // restoreSystemDock() does `killall Dock`; if RetroMac's themed dock (or another
        // bottom-edge overlay) still occupies the primary display's bottom edge at that moment,
        // the freshly-relaunched Dock avoids that edge and lands on a *secondary* display — and
        // nothing re-triggers it after we quit, so it stays there. Clearing the edge first lets
        // the Dock reclaim the primary. (Manually running `killall Dock` later fixes it precisely
        // because RetroMac's windows are gone by then.)
        tearDownWindow()
        isVisible = false
        DesktopIconsController.shared.hide()
        ProgramManagerController.shared.hide()
        SGIDesktopController.shared.hide()
        BeOSDeskbarController.shared.hide()
        ControlStripController.shared.hide()
        ApplicationMenuController.shared.hide()
        NextMenuController.shared.hide()
        NextDockController.shared.hide()
        CDEFrontPanelController.shared.hide()
        AmigaScreenBarController.shared.hide()
        PhotonDesktopController.shared.hide()
        WarpCenterController.shared.hide()
        KDEDesktopController.shared.hide()
        GEMDesktopController.shared.hide()
        RhapsodyMenuBarController.shared.hide()
        ClassicMenuBarController.shared.hide()
        WindowSwitcher.shared.stop()
        NextRunningAppsController.shared.hide()
        NextMiniwindowsController.shared.hide()
        WindowBorderController.shared.update()   // dock off → borders off (gated on dockEnabled)
        RainbowAppleController.shared.hide()

        if didHideSystemDock {
            restoreSystemDock(synchronous: synchronous, forceReload: true)
        } else {
            // Flag-desync guard: if an earlier state (theme switch, crash-relaunch that re-hid) left
            // the real Dock hidden WITHOUT the in-memory flag, `restoreSystemDock` would early-return
            // and leave it hidden. The fingerprint recovery restores it regardless — so turning
            // RetroMac's dock off always brings the real macOS Dock (and any app's runtime dock tile,
            // e.g. an Electron app's per-theme `app.dock.setIcon`) back into view.
            restoreSystemDockIfNeeded()
        }

        // Restore menu bar and desktop icons
        if AppSettings.shared.hideMenuBar, !ShaderHiding.menuBar {
            SystemUIHelper.restoreMenuBarAutoHide()
        }
        SystemUIHelper.releaseDesktopSource()
        unregisterHotkey()
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
            screenObserver = nil
        }
        if let obs = fullscreenObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            fullscreenObserver = nil
        }
        settingsObservers.removeAll()
        manualToggle = nil
        isStarted = false
        updatePull()
    }

    func toggle() {
        if let manual = manualToggle {
            manualToggle = !manual
        } else {
            manualToggle = !isVisible
        }
        evaluateVisibility()
    }

    // MARK: - Window

    /// Take the dock off the screen: the window it knows about AND any other dock window still
    /// standing, and a stack or preview left open over it. Two build paths of one switch (the
    /// theme turned on behind its boot screen, the theme picked in Settings) could each create a
    /// window; the second replaced the reference to the first, which then stayed on screen —
    /// unreachable — until RetroMac quit, and showed through as soon as a theme without a dock
    /// (Mac OS 9 (authentic), System 7.1) took over.
    private func tearDownWindow() {
        window?.orderOut(nil)
        // Windows 7's Peek and a window's picture do not outlive their bar (document 77, A10).
        AeroPeek.shared.hover(false)
        SuperbarPreview.shared.hide()
        XPSessionDialog.shared.close()
        for case let w as DockWindow in NSApp.windows where w !== window && w.isVisible { w.orderOut(nil) }
        window = nil
        dockView = nil
        DockStackController.shared.hide()
        DockPreviewController.shared.hide()
    }

    private func createWindow() {
        tearDownWindow()   // never two: a window already there would be orphaned by this one
        updatePull()
        guard !Self.usesMacDock else { return }
        let screen = targetScreen()
        let dockView = DockView(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        dockView.onContextMenu = { [weak self] bundleID, point in
            self?.showContextMenu(for: bundleID, at: point)
        }
        dockView.onDockContextMenu = { [weak self] point in
            self?.showDockPositionMenu(at: point)
        }
        dockView.onRunningAppsChanged = { [weak self] in
            self?.repositionWindow()
        }
        dockView.onControlStripToggle = { [weak self] collapsed in
            self?.animateControlStripToggle(collapsed: collapsed)
        }
        dockView.rebuildItems()

        let (width, height, magOverflow, hMagOverflow, dynScale) = calculateDockSize(dockView: dockView, screen: screen)
        let frame = dockFrame(screen: screen, width: width, height: height)

        let win = DockWindow(contentRect: frame)

        dockView.dynamicScale = dynScale
        dockView.horizontalMagOverflow = hMagOverflow
        dockView.frame = NSRect(origin: .zero, size: frame.size)
        dockView.magnificationOverflow = magOverflow
        if dynScale < 1.0 || hMagOverflow > 0 { dockView.rebuildItems() }
        win.contentView = dockView
        // Windows 7: real Aero glass Superbar — an NSVisualEffectView (.behindWindow) blurs the
        // desktop behind the translucent bar (the bar gradient carries alpha in theme.json). Other
        // themes keep the opaque dockView as the contentView, untouched.
        if RetroFrameTheme.key() == "win7" {
            let container = NSView(frame: NSRect(origin: .zero, size: frame.size))
            container.autoresizesSubviews = true
            let glass = AeroGlassView(frame: container.bounds)
            if RetroFrameTheme.isVista { glass.appearance = NSAppearance(named: .darkAqua) }   // Vista's bar is black glass
            dockView.autoresizingMask = [.width, .height]
            container.addSubview(glass)
            container.addSubview(dockView)
            win.contentView = container
            fitGlass(in: container, overhang: magOverflow)
        }

        // A theme switch rebuilds this window, so the lowered level has to be re-applied here
        // rather than only when the mode is turned on.
        applyDockLevel(to: win)

        self.window = win
        self.dockView = dockView
    }

    /// The glass is the bar's: above it only Vista's orb is drawn, over the windows below.
    private func fitGlass(in container: NSView?, overhang: CGFloat) {
        guard let container, let glass = container.subviews.first(where: { $0 is AeroGlassView }) else { return }
        glass.autoresizingMask = [.width]
        glass.frame = NSRect(x: 0, y: 0, width: container.bounds.width, height: container.bounds.height - (VistaTaskbar.isOn ? overhang : 0))
    }

    private func recreateWindow() {
        let wasVisible = isVisible
        tearDownWindow()

        // Dock-less themes (Windows 3.1 Program Manager): no dock bar, just overlays.
        let hidesDock = ThemeManager.shared.activeTheme?.config.hidesDock ?? false
        if hidesDock {
            isVisible = false
            DesktopIconsController.shared.update()
            ProgramManagerController.shared.update()
            SGIDesktopController.shared.update()
            BeOSDeskbarController.shared.update()
            ControlStripController.shared.update()
            ApplicationMenuController.shared.update()
            NextMenuController.shared.update()
            NextDockController.shared.update()
            CDEFrontPanelController.shared.update()
            AmigaScreenBarController.shared.update()
            PhotonDesktopController.shared.update()
            WarpCenterController.shared.update()
            KDEDesktopController.shared.update()
            GEMDesktopController.shared.update()
            RhapsodyMenuBarController.shared.update()
            ClassicMenuBarController.shared.update()
            WindowSwitcher.shared.update()
            AeroSnap.shared.update()
            NextRunningAppsController.shared.update()
            NextMiniwindowsController.shared.update()
            // These themes replace the dock entirely (Win 3.1 Program Manager, BeOS Deskbar,
            // SGI desktop) — hide the system Dock too, otherwise every running app + minimized
            // window stays piled at the bottom of the screen.
            if AppSettings.shared.dockHideSystemDock { applySystemDockPolicy() }
            return
        }

        // Switching to a dock theme — ensure desktop overlays are gone,
        // refresh desktop icons, and show the dock bar.
        ProgramManagerController.shared.hide()
        SGIDesktopController.shared.hide()
        BeOSDeskbarController.shared.hide()
        ControlStripController.shared.hide()
        ApplicationMenuController.shared.hide()
        NextMenuController.shared.hide()
        NextDockController.shared.hide()
        CDEFrontPanelController.shared.hide()
        AmigaScreenBarController.shared.update()   // the Amiga theme has a dock AND its screen bar
        PhotonDesktopController.shared.hide()
        WarpCenterController.shared.hide()
        KDEDesktopController.shared.hide()
        GEMDesktopController.shared.hide()
        RhapsodyMenuBarController.shared.hide()
        ClassicMenuBarController.shared.update()   // Mac OS X themes have a dock AND their menu bar
        WindowSwitcher.shared.update()   // a dock theme may have a switcher too (Snow Leopard)
        AeroSnap.shared.update()
        NextRunningAppsController.shared.hide()
        NextMiniwindowsController.shared.hide()

        createWindow()
        // Use orderFront(nil) instead of show()'s orderFrontRegardless()
        // so the dock (level 24) stays below the shader overlay (level 25).
        repositionWindow()
        window?.orderFront(nil)
        isVisible = true
        DesktopIconsController.shared.update()   // after the bar is up: the icons keep clear of it
        // Re-apply unconditionally (not gated on !didHideSystemDock): the dock edge
        // may have changed (position override), so the system Dock must be re-placed
        // to a non-conflicting edge. applySystemDockPolicy() preserves the original
        // saved state (guarded by originalDockAutoHide == nil).
        if AppSettings.shared.dockHideSystemDock {
            applySystemDockPolicy()
        }
        _ = wasVisible
        // Re-evaluate after a short delay to avoid false fullscreen detection
        // on the newly created window.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.evaluateVisibility()
        }
    }

    private func repositionWindow() {
        updatePull()
        guard let window = window, let dockView = dockView else { return }
        let screen = targetScreen()

        // Temporarily reset dynamicScale to calculate ideal width
        dockView.dynamicScale = 1.0
        dockView.horizontalMagOverflow = 0
        let (width, height, magOverflow, hMagOverflow, dynScale) = calculateDockSize(dockView: dockView, screen: screen)

        let onScreen = dockFrame(screen: screen, width: width, height: height)
        // Respect auto-hide: if the dock is currently hidden, keep it parked
        // offscreen. Otherwise a background reposition (e.g. running-apps change,
        // screen-params change) would yank the hidden dock back into view.
        let frame = (autoHideActive && !autoHideVisible)
            ? offscreenFrame(onScreen, screen: screen)
            : onScreen
        // dockView is laid out at the on-screen size regardless of park position.
        window.setFrame(frame, display: true)
        dockView.dynamicScale = dynScale
        dockView.horizontalMagOverflow = hMagOverflow
        dockView.frame = NSRect(origin: .zero, size: onScreen.size)
        dockView.magnificationOverflow = magOverflow
        fitGlass(in: window.contentView, overhang: magOverflow)
        dockView.relayoutItems()
    }

    /// Calculate dock dimensions, clamping to screen width and computing dynamic scale if needed
    private func calculateDockSize(dockView: DockView, screen: NSScreen) -> (width: CGFloat, height: CGFloat, magOverflow: CGFloat, hMagOverflow: CGFloat, dynamicScale: CGFloat) {
        let idealWidth = dockView.requiredWidth()
        let theme = ThemeManager.shared.activeTheme?.config
        let scale = CGFloat(AppSettings.shared.dockIconScale)
        let dockBarHeight = (theme?.dock.height ?? 80) * scale
        let iconSize = (theme?.dock.iconSize ?? 64) * scale
        let isVert = theme?.isVertical ?? false
        let hasMag = (theme?.hasMagnification == true) && AppSettings.shared.dockMagnification
        let maxScale = theme?.magnificationMaxScale ?? 2.0

        var dynScale: CGFloat = 1.0

        // ── Vertical dock (left/right edge) ──────────────────────────────
        // The long axis is the screen HEIGHT; clamp the icon stack to fit so
        // icons never run off-screen (fixes Mountain Lion oversize too).
        if isVert {
            let maxLen = screen.visibleFrame.height - 16
            // Headroom (per side) so magnified icons can reflow apart (to avoid
            // overlap) and the end icons don't clip. Covers the worst-case one-sided
            // push when hovering an end icon.
            let vpadU = hasMag ? iconSize * (maxScale - 1.0) * 2.5 : 0
            let needed = idealWidth + 2 * vpadU
            if needed > maxLen { dynScale = maxLen / needed }
            let effectiveIconSize = iconSize * dynScale
            // Perpendicular pop-out room: icons grow toward the interior into this gap.
            // Extra-wide (×1.6) so the magnified icon clearly protrudes OUT of the bar
            // instead of just filling it — like a real Snow Leopard side dock.
            let pop: CGFloat = hasMag ? effectiveIconSize * (maxScale - 1.0) * 1.6 : 0
            let vpad = vpadU * dynScale
            let width = dockBarHeight * dynScale + pop
            let height = idealWidth * dynScale + 2 * vpad
            // magOverflow → perpendicular pop room; hMagOverflow → per-side length pad.
            return (width, height, pop, vpad, dynScale)
        }

        // ── Horizontal dock (bottom edge) ────────────────────────────────
        // Horizontal magnification overflow: extra space on EACH side so the bar can
        // expand without the end icons (or the bar's rounded corners) clipping at the
        // window edge. Hovering an end icon pushes the whole spread to one side, so this
        // needs to cover the worst-case one-sided push — same generous factor (×2.5) the
        // vertical branch uses. Too small (was ×1.2) clipped Mac OS X on magnify.
        // Hover-zoom themes (no magnification) still enlarge the icon under the cursor
        // (icon.hoverScale) — give a small per-side margin so an end icon (e.g. the DOOM logo
        // tile in Maiks Favourite II) doesn't clip at the dock's right/left edge.
        let hoverScale = theme?.icon.hoverScale ?? 1.0
        // Hover-zoom per-side room. A wide end tile (the DOOM logo in Maiks Favourite II is
        // ~1.2× an icon) grows by ~its own width × (hoverScale-1)/2, which the old 0.6 factor
        // only just matched → it still clipped by a pixel. Use a full factor for real headroom.
        let hMagOverflow: CGFloat = hasMag
            ? iconSize * (maxScale - 1.0) * 2.5
            : iconSize * max(0, hoverScale - 1.0) * 1.0   // clip-safe; the DOOM tile also has an in-bar trailing margin

        // Calculate dynamic scale to fit screen
        let maxWidth = screen.visibleFrame.width - 20  // 10px margin each side
        let totalWidth = idealWidth + hMagOverflow * 2

        if theme?.isFullWidth != true && totalWidth > maxWidth {
            dynScale = maxWidth / totalWidth
        }

        let effectiveIconSize = iconSize * dynScale
        // Top overflow above the bar: magnification themes need room for popped icons;
        // hover-zoom themes (no magnification) need room too so the enlarged icon — and a
        // pellet/Pac-Man border — aren't clipped at the dock's top edge.
        // A theme that names the magnified icon (Aqua) needs the name's height on top of that,
        // or the name is pushed down onto the icon: 10.0's outlined 18 pt letters and their
        // gap, or 10.6's plate.
        let labelRoom: CGFloat = (theme?.dock.showLabels == true && theme?.isVertical != true)
            ? (theme?.dock.labelStyle == "outlined" ? 36 : 28) : 0
        let magOverflow: CGFloat = VistaTaskbar.isOn ? (VistaTaskbar.overhangs ? VistaTaskbar.overhang * scale : 0)
            : hasMag ? effectiveIconSize * (maxScale - 1.0) + labelRoom
            : max(0, effectiveIconSize * (hoverScale - 1.0) * 1.5)   // headroom up for the hover pop
        let effectiveHMagOverflow = hMagOverflow * dynScale
        let shortAxis = dockBarHeight * dynScale + magOverflow + (theme?.rimRoom ?? 0)

        let width: CGFloat
        let height: CGFloat
        if theme?.isFullWidth == true {
            width = screen.frame.width - SidebarController.shared.taskbarInset(on: screen)
            height = shortAxis
        } else {
            width = min(idealWidth * dynScale + effectiveHMagOverflow * 2, maxWidth)
            height = shortAxis
        }

        return (width, height, magOverflow, effectiveHMagOverflow, dynScale)
    }

    /// The retro dock's frame on `screen` while it is actually on screen, else nil. Overlays
    /// that draw their own controls near an edge need this so they do not end up underneath it.
    /// Longhorn's Sidebar opened or closed: the taskbar ends at it or runs to the edge again,
    /// and its clock and tray move into the Sidebar or come back.
    func sidebarChanged() {
        dockView?.rebuildItems()   // Quick Launch moves between the taskbar and the Sidebar
        repositionWindow()
        dockView?.needsLayout = true
        dockView?.needsDisplay = true
    }

    func visibleDockFrame(on screen: NSScreen) -> NSRect? {
        guard let win = window, win.isVisible, win.alphaValue > 0.01 else { return nil }
        guard win.frame.intersects(screen.frame) else { return nil }
        return win.frame
    }

    private func dockFrame(screen: NSScreen, width: CGFloat, height: CGFloat) -> NSRect {
        let visible = screen.visibleFrame
        let config = ThemeManager.shared.activeTheme?.config
        let position = config?.effectiveDockPosition ?? "bottom"
        let alignment = config?.dockAlignment ?? "center"

        if config?.isVertical == true {
            // Vertical dock — flush against the left/right screen edge (no gap).
            let x = (position == "right") ? (visible.maxX - width) : visible.minX
            let y: CGFloat
            switch alignment {
            case "bottom": y = visible.minY
            case "top":    y = visible.maxY - height
            default:       y = visible.midY - height / 2
            }
            return NSRect(x: x, y: y, width: width, height: height)
        }

        // Horizontal dock — top or bottom edge
        let offset = config?.dockEdgeOffset ?? 8
        // Anchor the bottom edge to the PHYSICAL screen bottom (screen.frame.minY) so a
        // zero-offset dock sits flush against the edge. In the common case this equals
        // visibleFrame.minY (the menu bar only affects the top), so no regression.
        let yBottom = screen.frame.minY + offset - (config?.rimRoom ?? 0)
        let yTop = visible.maxY - height - offset
        let y = (position == "top") ? yTop : yBottom

        if config?.isFullWidth == true {
            let fullY = (position == "top") ? (screen.frame.maxY - height) : screen.frame.minY
            return NSRect(x: screen.frame.minX, y: fullY, width: screen.frame.width - SidebarController.shared.taskbarInset(on: screen), height: height)
        }
        // The Mac OS Control Strip docks flush to the left or right screen edge (user choice),
        // staying horizontal at the bottom — like the historical strip.
        let effectiveAlignment = (config?.isControlStrip == true) ? AppSettings.shared.controlStripSide : alignment
        let x: CGFloat
        switch effectiveAlignment {
        // Flush to the PHYSICAL screen edge (screen.frame), not visibleFrame — otherwise a
        // system Dock on the left/right pushes our dock inward and leaves a gap.
        case "left":  x = screen.frame.minX + offset
        case "right": x = screen.frame.maxX - width - offset
        // The middle of the screen too: the Mac's Dock on a side is hidden under a theme, but
        // was often still there at the moment of a switch and pushed the dock off-centre.
        default:      x = screen.frame.midX - width / 2
        }
        return NSRect(x: x, y: y, width: width, height: height)
    }

    private func targetScreen() -> NSScreen {
        // Pinned display, resolved by its STABLE uuid. If that monitor is not attached right
        // now, fall through to the primary instead of guessing at a reassigned display ID.
        let uuid = AppSettings.shared.dockTargetDisplayUUID
        if !uuid.isEmpty, let screen = NSScreen.screen(withUUID: uuid) {
            return screen
        }
        if uuid.isEmpty, MavericksLook.spansDisplays, dockEdge() == "bottom",
           let pulled = pulledTo, let screen = NSScreen.screen(withUUID: pulled) { return screen }
        // The stable hardware primary — NOT NSScreen.main, which flips to whichever screen
        // holds the key window (e.g. a TV Tube fullscreen on an external display would otherwise
        // drag the dock off the primary and behind the Tube).
        return NSScreen.primaryDisplay ?? NSScreen.screens.first!
    }

    // MARK: - Mavericks: the dock follows a push at another display's lower edge

    /// The display the dock was last pulled to; gone with a quit, and unused while it is unplugged.
    private var pulledTo: String?
    private var pull = DockPull()
    private var pullPoll: Timer?
    private var pullMonitors: [Any] = []

    /// Runs only under Mavericks, with separate Spaces, two displays and the display left to
    /// "Automatic". A poll for the place, as for auto-hide, and the mouse's own movement only while
    /// the pointer lies on such an edge: a standing monitor made the magnification judder.
    private func updatePull() {
        let on = isStarted && MavericksLook.spansDisplays && dockEdge() == "bottom" && AppSettings.shared.dockTargetDisplayUUID.isEmpty
        guard on else { pullPoll?.invalidate(); pullPoll = nil; watchPush(false); return }
        guard pullPoll == nil else { return }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard self.isStarted, MavericksLook.spansDisplays else { return self.updatePull() }
            self.watchPush(self.pushEdge() != nil)
        }
        RunLoop.main.add(t, forMode: .common)
        pullPoll = t
    }

    /// The display, other than the dock's, at whose outer lower edge the pointer lies.
    private func pushEdge() -> String? {
        let dock = targetScreen().displayUUID
        let displays = NSScreen.screens.compactMap { s in s.displayUUID.map { (id: $0, frame: s.frame) } }
        return DockPull.edge(at: NSEvent.mouseLocation, displays: displays).flatMap { $0 == dock ? nil : $0 }
    }

    private func watchPush(_ on: Bool) {
        guard on != !pullMonitors.isEmpty else { return }
        pullMonitors.forEach(NSEvent.removeMonitor); pullMonitors = []
        pull = DockPull()
        guard on else { return }
        _ = pull.move(down: 0, on: pushEdge(), now: CACurrentMediaTime())
        let moved: (NSEvent) -> Void = { [weak self] event in
            guard let self else { return }
            let edge = self.pushEdge()
            let down = CGFloat(event.cgEvent?.getIntegerValueField(.mouseEventDeltaY) ?? 0)
            guard self.pull.move(down: down, on: edge, now: CACurrentMediaTime()), let edge else { return }
            self.watchPush(false)
            self.pulledTo = edge
            DockStackController.shared.hide()
            DockPreviewController.shared.hide()
            self.repositionWindow()
            self.evaluateVisibility()
        }
        pullMonitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: moved),
            NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { moved($0); return $0 },
        ].compactMap { $0 }
    }

    // MARK: - Visibility

    /// Only with About ▸ Diagnostics ▸ Debug logging on, and into that log. It used to append to
    /// a file on the user's Desktop, always, for everyone.
    private func dockLog(_ msg: @autoclosure () -> String) {
        guard AppSettings.shared.debugLogging else { return }
        print("[Dock] \(msg())")
    }

    private func evaluateVisibility() {
        let settings = AppSettings.shared
        guard settings.dockEnabled else {
            dockLog("evaluateVisibility: dockEnabled=false → hide")
            hide()
            return
        }

        if let manual = manualToggle {
            dockLog("evaluateVisibility: manual=\(manual)")
            if manual { show() } else { hide() }
            return
        }

        if suspendedForGame {
            dockLog("evaluateVisibility: game running → hide")
            hide()
            return
        }

        if suspendedForCrash {
            dockLog("evaluateVisibility: simulated shell crash → hide")
            hide()
            return
        }

        if isFrontmostAppFullscreen() {
            // Out of sight, sliding in at its edge, as the Mac's Dock does in a full-screen app.
            // Hidden outright before, while the Mac's own stays parked: no dock there at all
            // (found missing beside CopyCat).
            dockLog("evaluateVisibility: fullscreen → slides in at the edge")
            if !inFullScreen { inFullScreen = true; installAutoHideMonitors() }
            else if !autoHideVisible { hideOffscreen() }
            return
        }
        if inFullScreen {
            inFullScreen = false
            if !autoHideActive { removeAutoHideMonitors(); autoHideVisible = false }
        }

        // When auto-hide is active, don't force-show — let the mouse monitors handle it
        if autoHideActive {
            dockLog("evaluateVisibility: autoHide active, autoHideVisible=\(autoHideVisible)")
            if !autoHideVisible {
                // Position offscreen so it's ready to animate in
                hideOffscreen()
            }
            return
        }

        show()
    }

    /// Step aside while a bundled game runs, then come back. Used by the game launchers, which
    /// know when their process starts and exits — the fullscreen detection above cannot help
    /// here (see `suspendedForGame`).
    /// Take the taskbar away for a simulated Explorer crash, and put it back. Separate from the
    /// game suspension so the two cannot cancel each other out, and safe to call redundantly:
    /// the crash director calls it on every teardown path.
    func setSuspendedForCrash(_ suspended: Bool) {
        guard suspendedForCrash != suspended else { return }
        suspendedForCrash = suspended
        evaluateVisibility()
    }

    func setSuspendedForGame(_ suspended: Bool) {
        guard suspendedForGame != suspended else { return }
        suspendedForGame = suspended
        dockLog("setSuspendedForGame(\(suspended))")
        evaluateVisibility()
    }

    private func show() {
        guard !isVisible else { return }
        if AppSettings.shared.debugLogging { print("[Spaces] theme dock show") }
        repositionWindow()
        window?.orderFrontRegardless()
        isVisible = true
        FloatingLauncherButton.shared.dockChanged()
        if AppSettings.shared.dockHideSystemDock && !didHideSystemDock {
            applySystemDockPolicy()
        }
    }

    private func hide() {
        guard isVisible else { return }
        if AppSettings.shared.debugLogging { print("[Spaces] theme dock hide") }
        window?.orderOut(nil)
        isVisible = false
        autoHideVisible = false
        // NOTE: do NOT restore the system Dock here. hide() also fires for fullscreen and
        // auto-hide while the theme is still active — the system Dock must stay hidden then
        // (and restoring via defaults+killall on every fullscreen toggle would restack windows).
        // The system Dock is restored only on a real teardown: stop() (disable / quit).
    }

    // MARK: - Control Strip Collapse Animation

    /// Animate the Control Strip "reveal" like a roller blind unrolling left→right.
    /// The window instantly resizes to full, then a clip mask animates the reveal.
    private func animateControlStripToggle(collapsed: Bool) {
        guard let window = window, let dockView = dockView else { return }
        let screen = targetScreen()

        // First: recalculate layout at the target state
        dockView.dynamicScale = 1.0
        dockView.horizontalMagOverflow = 0
        let (width, height, magOverflow, hMagOverflow, dynScale) = calculateDockSize(dockView: dockView, screen: screen)
        let targetFrame = dockFrame(screen: screen, width: width, height: height)

        // Right-docked: the strip is flush-right and collapses toward the right edge (the tab stays
        // at that edge). The left-anchored clip-slide would reveal the wrong side, so snap instantly.
        if dockView.controlStripRight {
            window.setFrame(targetFrame, display: true)
            dockView.dynamicScale = dynScale
            dockView.horizontalMagOverflow = hMagOverflow
            dockView.frame = NSRect(origin: .zero, size: targetFrame.size)
            dockView.magnificationOverflow = magOverflow
            dockView.relayoutItems()
            dockView.needsDisplay = true
            return
        }

        if collapsed {
            // Collapsing: animate clip from full width → left cap only, then resize window
            let startW = window.frame.width
            let endW = targetFrame.width
            dockView.wantsLayer = true
            let mask = CALayer()
            mask.backgroundColor = CGColor.white
            mask.frame = CGRect(x: 0, y: 0, width: startW, height: targetFrame.height)
            dockView.layer?.mask = mask

            CATransaction.begin()
            CATransaction.setAnimationDuration(0.35)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
            CATransaction.setCompletionBlock {
                dockView.layer?.mask = nil
                window.setFrame(targetFrame, display: true)
                dockView.dynamicScale = dynScale
                dockView.horizontalMagOverflow = hMagOverflow
                dockView.frame = NSRect(origin: .zero, size: targetFrame.size)
                dockView.magnificationOverflow = magOverflow
                dockView.relayoutItems()
            }
            mask.frame = CGRect(x: 0, y: 0, width: endW, height: targetFrame.height)
            CATransaction.commit()

        } else {
            // Expanding: set window to full size immediately, then animate clip from left cap → full
            let leftCapW = dockView.controlStripLeftCapWidth
            window.setFrame(targetFrame, display: false)
            dockView.dynamicScale = dynScale
            dockView.horizontalMagOverflow = hMagOverflow
            dockView.frame = NSRect(origin: .zero, size: targetFrame.size)
            dockView.magnificationOverflow = magOverflow
            dockView.relayoutItems()

            // Set up clip mask starting at left cap width
            dockView.wantsLayer = true
            let mask = CALayer()
            mask.backgroundColor = CGColor.white
            mask.frame = CGRect(x: 0, y: 0, width: leftCapW, height: targetFrame.height)
            dockView.layer?.mask = mask

            // Force layout before animation
            CATransaction.flush()

            CATransaction.begin()
            CATransaction.setAnimationDuration(0.4)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
            CATransaction.setCompletionBlock {
                dockView.layer?.mask = nil
            }
            mask.frame = CGRect(x: 0, y: 0, width: targetFrame.width, height: targetFrame.height)
            CATransaction.commit()
        }
    }

    // MARK: - Auto-Hide

    /// Auto-hide is active if the theme opts in (its original had it) or the global toggle is on.
    /// The front app is full screen: the dock hides automatically there whatever the setting.
    private var inFullScreen = false

    private var autoHideActive: Bool {
        if inFullScreen || ThemeManager.shared.activeTheme?.config.dockAutoHideEnabled == true { return true }
        return AppSettings.shared.dockAutoHide
    }

    private func dockEdge() -> String {
        ThemeManager.shared.activeTheme?.config.effectiveDockPosition ?? "bottom"
    }

    /// Frame moved fully offscreen perpendicular to the dock's edge.
    private func offscreenFrame(_ frame: NSRect, screen: NSScreen) -> NSRect {
        var f = frame
        switch dockEdge() {
        case "top":   f.origin.y = screen.frame.maxY + frame.height
        case "left":  f.origin.x = screen.frame.minX - frame.width
        case "right": f.origin.x = screen.frame.maxX + frame.width
        default:      f.origin.y = screen.frame.minY - frame.height   // bottom
        }
        return f
    }

    /// Hot zone along the dock's edge that reveals the dock.
    private func autoHideTriggerZone(screen: NSScreen) -> NSRect {
        let t = autoHideTriggerHeight
        let sf = screen.frame
        switch dockEdge() {
        case "top":   return NSRect(x: sf.minX, y: sf.maxY - t, width: sf.width, height: t)
        case "left":  return NSRect(x: sf.minX, y: sf.minY, width: t, height: sf.height)
        case "right": return NSRect(x: sf.maxX - t, y: sf.minY, width: t, height: sf.height)
        default:      return NSRect(x: sf.minX, y: sf.minY, width: sf.width, height: t)
        }
    }

    /// Install or remove auto-hide based on current theme/global setting, then re-evaluate.
    func refreshAutoHide() {
        if autoHideActive {
            installAutoHideMonitors()
        } else {
            removeAutoHideMonitors()
            autoHideVisible = false
            let hidesDock = ThemeManager.shared.activeTheme?.config.hidesDock ?? false
            if isStarted, !hidesDock { show() }
        }
    }

    private func installAutoHideMonitors() {
        removeAutoHideMonitors()
        print("[Dock] Auto-hide monitors installed")

        // Start with dock hidden offscreen
        autoHideVisible = false
        hideOffscreen()

        // A poll, not a global mouse monitor: with a monitor for moved events installed, the
        // WindowServer delivered this window's own mouse moves in bursts (30 a second with
        // gaps of up to 700 ms instead of a steady stream) from the first change of front
        // application on, and the magnification juddered. 25 checks of the pointer a second
        // reveal the dock just as promptly.
        let t = Timer(timeInterval: 0.04, repeats: true) { [weak self] _ in
            guard let self else { return }
            let p = NSEvent.mouseLocation
            if p != self.autoHideLastPointer { self.autoHideLastPointer = p; self.handleMouseMoved() }
        }
        RunLoop.main.add(t, forMode: .common)
        autoHidePoll = t
    }

    private func removeAutoHideMonitors() {
        autoHidePoll?.invalidate()
        autoHidePoll = nil
    }

    private func handleMouseMoved() {
        guard autoHideActive,
              AppSettings.shared.dockEnabled,
              manualToggle == nil || manualToggle == true,
              !autoHideAnimating else { return }

        let screen = targetScreen()
        let mouseLocation = NSEvent.mouseLocation
        let triggerZone = autoHideTriggerZone(screen: screen)

        if !autoHideVisible && triggerZone.contains(mouseLocation) {
            slideIn()
        } else if autoHideVisible, let dockFrame = window?.frame {
            let expandedFrame = dockFrame.insetBy(dx: -autoHideLeaveMargin, dy: -autoHideLeaveMargin)
            if !expandedFrame.contains(mouseLocation), Date() >= attentionUntil {
                slideOut()
            }
        }
    }

    private var attentionUntil = Date.distantPast

    /// A hidden dock comes out for three seconds when an app asks for attention, as the Mac's icon
    /// came out of the edge and Windows' hidden taskbar did; not over a full-screen app.
    func revealForAttention() {
        guard isStarted, autoHideActive, AppSettings.shared.dockEnabled, manualToggle != false,
              !isFrontmostAppFullscreen() else { return }
        attentionUntil = Date().addingTimeInterval(3)
        slideIn()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.1) { [weak self] in self?.handleMouseMoved() }
    }

    /// Position the dock window offscreen (perpendicular to its edge) without ordering out
    private func hideOffscreen() {
        guard let window = window else { return }
        let screen = targetScreen()
        window.setFrame(offscreenFrame(window.frame, screen: screen), display: false)
        window.orderFrontRegardless()
        isVisible = true  // Window is technically ordered in (for system dock policy) but offscreen
        autoHideVisible = false
    }

    private func slideIn() {
        guard !autoHideVisible, !autoHideAnimating else { return }
        autoHideAnimating = true
        // Mark visible first so repositionWindow() computes the on-screen target
        // (it parks the window offscreen while autoHideVisible is false).
        autoHideVisible = true

        repositionWindow()
        guard let window = window else {
            autoHideAnimating = false
            return
        }

        let targetFrame = window.frame
        let screen = targetScreen()

        // Start offscreen (perpendicular to the dock's edge)
        let startFrame = offscreenFrame(targetFrame, screen: screen)
        window.setFrame(startFrame, display: false)
        window.orderFrontRegardless()

        // Animate to target
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().setFrame(targetFrame, display: true)
        }, completionHandler: { [weak self] in
            self?.autoHideVisible = true
            self?.autoHideAnimating = false
            self?.isVisible = true
            if AppSettings.shared.dockHideSystemDock && !(self?.didHideSystemDock ?? false) {
                self?.applySystemDockPolicy()
            }
        })
    }

    private func slideOut() {
        guard autoHideVisible, !autoHideAnimating else { return }
        autoHideAnimating = true

        guard let window = window else {
            autoHideAnimating = false
            return
        }

        let screen = targetScreen()
        let off = offscreenFrame(window.frame, screen: screen)

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.15
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            window.animator().setFrame(off, display: true)
        }, completionHandler: { [weak self] in
            self?.autoHideVisible = false
            self?.autoHideAnimating = false
        })
    }

    /// Read by CrashScheduler: a simulated crash must not fire behind a full-screen app, where
    /// it would be invisible, nor over one, where it would be an ambush.
    var isFrontmostFullscreen: Bool { isFrontmostAppFullscreen() }

    private func isFrontmostAppFullscreen() -> Bool {
        // When a fullscreen app is active it occupies its own Mission Control Space.
        // Our dock window lives on the desktop Space, so isOnActiveSpace returns false.
        // This replaces CGWindowListCopyWindowInfo which requires Screen Recording
        // permission (TCC) on macOS 15+ and triggered a dialog on every launch.
        //
        // But the dock window joins all Spaces (it has to be on every desktop), and a window
        // that does is on the active Space by definition — so that test never fired, and the
        // dock drew over every full-screen app. The WindowServer is asked instead what kind of
        // Space the dock's display is showing.
        if let uuid = targetScreen().displayUUID, skb_display_shows_fullscreen_space(uuid as CFString) {
            return true
        }
        guard let dockWindow = window else { return false }
        // A newly created window may briefly report isOnActiveSpace = false before
        // it is fully ordered on screen. Only trust the check if the window is visible.
        guard dockWindow.isVisible || isVisible else { return false }
        return !dockWindow.isOnActiveSpace
    }

    // MARK: - Settings

    private func observeSettings() {
        let s = AppSettings.shared

        s.$dockEnabled.dropFirst().sink { [weak self] enabled in
            if enabled { self?.start() } else { self?.stop() }
        }.store(in: &settingsObservers)

        s.$dockTheme.dropFirst().sink { [weak self] newTheme in
            // @Published fires in willSet (before the value is stored) — and this is invoked
            // straight from the SwiftUI theme-picker mutation. Doing the heavy theme switch
            // (reload + window rebuild + splash) synchronously here re-enters the SwiftUI
            // update and drops the tile click (the card "loses focus" / needs several tries).
            // Defer to the next runloop tick so the click completes first, like the handlers below.
            DispatchQueue.main.async {
                // Selecting the theme changes nothing on screen, so it happens in front of the
                // cover — and it has to, because the cover IS this theme's own boot screen.
                // Picked in Settings, the switch arrives here alone; from the menu or Quick Access
                // it came through setActiveTheme, which has already made the new theme active
                // and told everyone. Only in the first case is the news still to be sent.
                let before = ThemeManager.shared.activeTheme?.stableID
                ThemeManager.shared.reload(selectTheme: newTheme)
                ThemeManager.shared.clearCache()
                let switched = ThemeManager.shared.activeTheme?.stableID != before

                // Everything below is visible, so it waits until the boot screen is up. When
                // setActiveTheme already raised one, `cover` runs this straight away behind it.
                let apply = { [weak self] in
                    // "Dock only": restyle the Dock without touching the desktop wallpaper or
                    // showing the theme's boot splash (those are whole-system changes).
                    if AppSettings.shared.dockOnly {
                        ThemeManager.shared.restoreWallpapers()
                    } else {
                        if switched { MinimizedWindowTracker.shared.clearDesktop() }
                        // Before the wallpaper, never after — see syncMenuBarVisibility.
                        ThemeManager.shared.syncMenuBarVisibility()
                        ThemeManager.shared.applyWallpaper()
                    }
                    AppManager.shared.syncThemeFolders(ThemeManager.shared.activeTheme?.config)
                    AppManager.shared.syncThemeApps(ThemeManager.shared.activeTheme?.config.dock.apps ?? [])
                    self?.recreateWindow()
                    SystemUIHelper.syncDesktopSource()
                    // The dock is rebuilt either way; the rest of the app — Quick Access, the
                    // status menu, the theme's shader, the menu-bar apple, the window borders —
                    // learns of a switch made in Settings only through this. Without it they
                    // went on showing the theme before.
                    if switched { NotificationCenter.default.post(name: .dockThemeChanged, object: nil) }
                }
                if !AppSettings.shared.dockOnly, let theme = ThemeManager.shared.activeTheme {
                    SplashController.shared.cover(for: theme, soft: switched, then: apply)
                } else {
                    apply()
                }
            }
        }.store(in: &settingsObservers)

        // NOTE: @Published fires in willSet — BEFORE the new value is stored. These
        // handlers re-read the property (effectiveDockPosition / dockAutoHideEnabled),
        // so they must run on the NEXT runloop tick, once the value is committed.
        // Otherwise every change is applied one step late (stale read).
        s.$themeDockPositionOverride.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.recreateWindow() }
        }.store(in: &settingsObservers)

        s.$controlStripSide.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.recreateWindow() }
        }.store(in: &settingsObservers)

        s.$themeQuickLaunchHidden.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.recreateWindow() }
        }.store(in: &settingsObservers)

        s.$themeDockAutoHide.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.refreshAutoHide()
                self?.evaluateVisibility()
            }
        }.store(in: &settingsObservers)

        s.$dockTransparency.dropFirst().sink { [weak self] _ in
            self?.dockView?.needsDisplay = true
        }.store(in: &settingsObservers)

        s.$trayMessenger.dropFirst().sink { [weak self] _ in
            self?.dockView?.needsDisplay = true
        }.store(in: &settingsObservers)

        // On the next turn: announced before it is stored, the dock went to the display chosen before.
        s.$dockTargetDisplayUUID.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.repositionWindow()
        }.store(in: &settingsObservers)

        // @Published announces the change before storing it: rebuild on the next turn, or the
        // bar is built at the old size (the taskbar steps showed the one picked before).
        s.$dockIconScale.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            ThemeManager.shared.clearCache()
            self?.recreateWindow()
        }.store(in: &settingsObservers)

        s.$dockShowRunningApps.dropFirst().sink { [weak self] _ in
            self?.repositionWindow()
        }.store(in: &settingsObservers)

        s.$dockMinimizeIntoAppIcon.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.recreateWindow() }   // after the value is stored: the tiles read it
        }.store(in: &settingsObservers)
        s.$dockShowDownloads.dropFirst().sink { [weak self] show in
            let active = (ThemeManager.shared.activeTheme?.config.hasFolderStacks == true) && show
            if show { AppManager.unpinnedAutoFolders.remove(NSHomeDirectory() + "/Downloads") }   // asked for again in Settings
            AppManager.shared.syncAutoDownloads(active: active)
            self?.recreateWindow()
        }.store(in: &settingsObservers)

        s.$dockShowApplications.dropFirst().sink { [weak self] show in
            let active = (ThemeManager.shared.activeTheme?.config.hasApplicationsStack == true) && show
            if show { AppManager.unpinnedAutoFolders.remove("/Applications") }   // asked for again in Settings
            AppManager.shared.syncAutoApplications(active: active)
            self?.recreateWindow()
        }.store(in: &settingsObservers)

        // @Published tells before the value changes: built at once, the window kept the old
        // setting's height while the icons followed the new one, and were cut off at its top.
        s.$dockMagnification.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.recreateWindow() }
        }.store(in: &settingsObservers)

        s.$themeOrientationOverrides.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.recreateWindow() }
        }.store(in: &settingsObservers)

        s.$dockFix.dropFirst().sink { enabled in
            if enabled { WorkAreaKeeper.shared.start() } else { WorkAreaKeeper.shared.stop() }
        }.store(in: &settingsObservers)

        s.$dockAutoHide.dropFirst().sink { [weak self] enabled in
            if enabled {
                self?.installAutoHideMonitors()
            } else {
                self?.removeAutoHideMonitors()
                self?.autoHideVisible = false
                // Show dock immediately when auto-hide is disabled
                self?.isVisible = false  // Reset so show() works
                self?.evaluateVisibility()
            }
        }.store(in: &settingsObservers)

        s.$dockHideSystemDock.dropFirst().sink { [weak self] _ in
            self?.applySystemDockPolicy()
        }.store(in: &settingsObservers)

        // "Dock only" outranks it, so turning that on or off brings the theme's dock or takes it away.
        s.$dockUseMacDock.dropFirst().merge(with: s.$dockOnly.dropFirst().filter { _ in AppSettings.shared.dockUseMacDock })
            .receive(on: DispatchQueue.main).sink { [weak self] _ in
                MinimizeZoom.shared.stop()   // windows in the theme dock's tiles come back out
                self?.recreateWindow()
                WindowBorderController.shared.update()   // the title bars take or release ⌘M
            }.store(in: &settingsObservers)
    }

    // MARK: - System Dock

    private func applySystemDockPolicy() {
        let shouldHide = AppSettings.shared.dockHideSystemDock && !Self.usesMacDock
        // Graceful degradation: if dock control isn't available (e.g. a future macOS changed
        // the pref schema — the probe caught it), skin the floating dock but DON'T touch the
        // system Dock. The reason is surfaced in Health Check ▸ System Capabilities.
        guard SystemBridge.shared.isAvailable(.systemDockControl) else {
            if shouldHide { print("[Dock] systemDockControl unavailable — leaving the system Dock as-is (graceful degrade)") }
            return
        }
        if shouldHide {
            if originalDockAutoHide == nil {
                originalDockAutoHide = readSystemDockPref("autohide") == "1"
                originalDockPosition = readSystemDockPref("orientation") ?? "bottom"
                originalMinimizeToApp = readSystemDockPref("minimize-to-application") == "1"
                originalMinEffect = readSystemDockPref("mineffect")   // nil: the key was not there
                originalAutohideDelay = readSystemDockPref("autohide-delay")
                originalNoBouncing = readSystemDockPref("no-bouncing") ?? ""
                print("[Dock] Saved original dock state: autohide=\(originalDockAutoHide ?? false), position=\(originalDockPosition ?? "bottom")")
            }
            // Move the real macOS Dock to a DIFFERENT screen edge than RetroMac's
            // dock so the two never "double up" on the same edge. macOS only
            // supports left/bottom/right for the Dock orientation (no top), so we
            // map RetroMac's effective edge to a non-conflicting system edge.
            // Use effectiveDockPosition so a user position override (context menu)
            // is honored, not just the theme's baked-in default.
            let themePos = ThemeManager.shared.activeTheme?.config.effectiveDockPosition ?? "bottom"

            // NOTE: CoreDock's live auto-hide (no killall, no restack) was tried, but plain
            // auto-hide still REVEALS the real Dock on a screen-edge hover — it would pop up
            // beside RetroMac's dock. To keep it fully hidden we use the `defaults` path with
            // `autohide-delay ≈ ∞` (never reveals). This costs one Dock reload when a theme is
            // first enabled, but theme switches stay reload-free (idempotency guard below) and
            // it never restacks again. Restored cleanly on disable/quit.

            // Move the real macOS Dock to a DIFFERENT screen edge than RetroMac's
            // dock so the two never "double up" on the same edge. macOS only
            // supports left/bottom/right for the Dock orientation (no top), so we
            // map RetroMac's effective edge to a non-conflicting system edge.
            // Use effectiveDockPosition so a user position override (context menu)
            // is honored, not just the theme's baked-in default.
            let hidePosition = systemDockEdge(forThemeEdge: themePos)
            // Idempotent on INTENT: if we already intend the Dock hidden on this same edge,
            // do nothing — recreateWindow() calls this on every theme switch and re-running
            // `killall Dock` would restore all minimized windows. (Intent-based so a
            // restore→hide sequence still re-applies.)
            if didHideSystemDock && lastAppliedHidePosition == hidePosition { return }
            // Set intent immediately; a generation token guards the async commit so a stale
            // in-flight restore can't flip the Dock back on after this hide.
            didHideSystemDock = true
            hidViaCoreDock = false
            lastAppliedHidePosition = hidePosition
            persistDockRecoveryState()
            dockOpGeneration += 1
            let gen = dockOpGeneration
            DockController.dockPrefsQueue.async { [weak self] in
                let ok = self?.setSystemDockPrefs(autohide: true, position: hidePosition,
                                                  minimizeToApp: true, minEffect: "scale",
                                                  autohideDelay: "1000000", noBouncing: "1") ?? false
                DispatchQueue.main.async {
                    guard let self = self, gen == self.dockOpGeneration else { return }  // superseded
                    if ok {
                        self.watchSystemDock()
                    }
                    // On a Space without the theme the Mac's Dock stays: ThemeSpaces may have
                    // decided that before this hide (it does at launch), and the restart just put
                    // the Dock away again. Once the restarted Dock is up, show it here.
                    if ThemeSpaces.shared.heldBack {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                            if ThemeSpaces.shared.heldBack { CoreDockBridge.setAutoHide(false) }
                        }
                    }
                    if !ok {
                        // Partial/failed hide — KEEP the recovery keys + captured original state so a
                        // later restore / quit / relaunch can put the Dock back (the Dock may be left
                        // half-modified). Re-assert intent and reset the idempotency guard so the next
                        // attempt re-applies. Recovery data is only discarded after a CONFIRMED restore.
                        self.didHideSystemDock = true
                        self.lastAppliedHidePosition = nil
                        print("[Dock] ⚠️ System dock hide failed/partial — keeping recovery keys for retry")
                    }
                }
            }
            print("[Dock] System dock moving to \(hidePosition) + auto-hide (theme dock is \(themePos))")
        } else if didHideSystemDock {
            restoreSystemDock()
        }
    }

    /// While the real Dock is hidden, System Settings ("Automatically hide and show the Dock")
    /// or ⌥⌘D can switch its auto-hide off again — and the real Dock then comes back over the
    /// themed one. The hide only holds while auto-hide is on with the endless delay, so this
    /// watches for that to change and takes it as the user's choice for the dock they see:
    /// the themed dock stops hiding (or starts), macOS gets that choice back when RetroMac lets
    /// the real Dock go, and the real Dock is hidden again.
    private func watchSystemDock() {
        systemDockWatch?.invalidate()
        systemDockWatch = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.checkSystemDock()
        }
    }

    private func checkSystemDock() {
        guard didHideSystemDock, !hidViaCoreDock else { systemDockWatch?.invalidate(); systemDockWatch = nil; return }
        // On a Space without the theme (ThemeSpaces) the Dock is shown on purpose.
        guard !ThemeSpaces.shared.heldBack, Date().timeIntervalSince(ThemeSpaces.shared.lastSwitch) > 5 else { return }
        let (autohide, delay) = Self.macDockHidePrefs()
        // Still ours. Its settings unchanged, the Dock can still be out (a new tile size, a tile
        // pressed for another Space), tiny under the theme's dock until the pointer magnifies it.
        guard !autohide || delay < 1000 else { recheckMacDock(); return }
        print("[Dock] The system Dock was changed outside RetroMac (autohide=\(autohide), delay=\(delay)) — hiding it again")
        originalDockAutoHide = autohide
        persistDockRecoveryState()
        if let theme = ThemeManager.shared.activeTheme?.config, theme.supportsAutoHide,
           AppSettings.shared.themeDockAutoHide[theme.settingsKey] ?? false != autohide {
            AppSettings.shared.themeDockAutoHide[theme.settingsKey] = autohide
        }
        systemDockWatch?.invalidate(); systemDockWatch = nil
        lastAppliedHidePosition = nil   // past the idempotency guard: write the hide again
        applySystemDockPolicy()
    }

    /// The Mac Dock's auto-hide and delay in its own file, as System Settings or ⌥⌘D left them.
    private static func macDockHidePrefs() -> (autohide: Bool, delay: Double) {
        let domain = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(domain)
        return ((CFPreferencesCopyAppValue("autohide" as CFString, domain) as? NSNumber)?.boolValue ?? false,
                (CFPreferencesCopyAppValue("autohide-delay" as CFString, domain) as? NSNumber)?.doubleValue ?? 0)
    }

    private static let macDockAXQueue = DispatchQueue(label: "com.retromac.mac-dock-ax")
    private var macDockCheckRunning = false
    private var macDockHideTries = 0

    /// Puts the Mac's Dock away when it came out while a theme hides it (Maik saw it under the
    /// Windows 95 taskbar, 2026-12-14). Accessibility is asked off the main thread, one check at a
    /// time; three tries until it is seen hidden again, so Mission Control, which shows it on
    /// purpose, is not fought. A Dock whose settings someone changed is left to checkSystemDock.
    func recheckMacDock() {
        guard didHideSystemDock, !macDockCheckRunning else { return }
        macDockCheckRunning = true
        let edge = lastAppliedHidePosition ?? "bottom", screens = NSScreen.screens.map(\.frame)
        Self.macDockAXQueue.async {
            let seen = CoreDockBridge.visibility(edge: edge, screens: screens)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.macDockCheckRunning = false
                guard self.didHideSystemDock, !ThemeSpaces.shared.heldBack,
                      Date().timeIntervalSince(ThemeSpaces.shared.lastSpaceChange) > 1.5 else { return }
                switch seen {
                case .hidden: self.macDockHideTries = 0
                case .unknown: break
                case .visible:
                    let (autohide, delay) = Self.macDockHidePrefs()
                    guard autohide, delay >= 1000, self.macDockHideTries < 3 else { return }
                    self.macDockHideTries += 1
                    print("[Dock] The Mac's Dock was out — hiding it again (try \(self.macDockHideTries))")
                    CoreDockBridge.hideAgain()
                }
            }
        }
    }

    /// Serial queue for the `defaults`/`killall Dock` shell-outs so they never block the
    /// main thread during theme/dock switches.
    private static let dockPrefsQueue = DispatchQueue(label: "com.retromac.dock-prefs")
    static func whenPrefsIdle(_ then: @escaping () -> Void) { dockPrefsQueue.async(execute: then) }

    /// Persist the saved original system-Dock state for crash recovery.
    private func persistDockRecoveryState() {
        let d = UserDefaults.standard
        d.set(true, forKey: "sysDockHidden")
        d.set(originalDockAutoHide ?? false, forKey: "sysDockOrigAutohide")
        d.set(originalDockPosition ?? "bottom", forKey: "sysDockOrigPosition")
        d.set(originalMinimizeToApp ?? false, forKey: "sysDockOrigMinToApp")
        d.set(originalMinEffect ?? "", forKey: "sysDockOrigMinEffect")   // "": none, deleted on restore
        if let v = originalAutohideDelay { d.set(v, forKey: "sysDockOrigAutohideDelay") }
        else { d.removeObject(forKey: "sysDockOrigAutohideDelay") }
        d.set(originalNoBouncing ?? "", forKey: "sysDockOrigNoBouncing")   // "": none, deleted on restore
        // Force an immediate flush to disk: UserDefaults batches writes, so a Force Quit
        // (SIGKILL) right after hiding could otherwise lose this recovery state and the
        // system Dock would stay hidden with no way to recover on next launch.
        d.synchronize()
    }

    /// The system Dock stays on the SAME edge as RetroMac's dock (it is auto-hidden
    /// with a huge autohide-delay, so it never reveals): the minimize animation then
    /// points at our dock's location instead of flying off to another screen edge.
    /// macOS Dock orientation only supports "left", "bottom", "right" (no top).
    /// True when a secondary display sits BELOW the primary — the one arrangement where a hidden
    /// "bottom" system Dock re-homes (via killall) onto that lower screen.
    private func hasScreenBelowPrimary() -> Bool {
        guard NSScreen.screens.count > 1,
              let primary = NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.main
        else { return false }
        return NSScreen.screens.contains { $0 !== primary && Self.isBelow($0.frame, primary: primary.frame) }
    }

    /// Below, not beside: a display entirely under the primary's bottom edge. One beside it that
    /// merely sits a little lower (a MacBook next to a monitor, 84 pt down) counted as below,
    /// the hidden Mac Dock went to the left edge, and every window minimised off to the left
    /// instead of down into the theme's dock.
    static func isBelow(_ other: NSRect, primary: NSRect) -> Bool { other.maxY <= primary.minY + 1 }

    private func systemDockEdge(forThemeEdge themeEdge: String) -> String {
        // A hidden "bottom" system Dock only re-homes onto a secondary screen when one sits BELOW
        // the primary (killall then lands it there, and the minimize genie flies to that screen).
        // Side-by-side multi-display keeps it on the primary, so ONLY the below-primary case falls
        // back to "left"; every other bottom/top theme minimizes straight DOWN into the themed dock,
        // single- or multi-display.
        switch themeEdge {
        case "left":  return "left"
        case "right": return "right"
        default:      return hasScreenBelowPrimary() ? "left" : "bottom"   // bottom / top
        }
    }

    /// A "bottom" Dock lands on whichever display sits lowest in the arrangement — with a
    /// secondary screen positioned *below* the primary, `killall Dock` puts the Dock on that
    /// secondary and the user can't get it back. The reliable, cursor-independent fix: momentarily
    /// orient the Dock to "left" (which always resolves to the primary) and reload, so the primary
    /// becomes the Dock's home display; the caller then restores "bottom" and it stays on the
    /// primary. No-op unless a screen really sits below the primary (single-display / side-by-side
    /// setups are unaffected) and the target orientation is "bottom" (left/right already work).
    /// (A below-primary multi-display hides the system Dock on "left" via systemDockEdge, so it
    /// never sets a bottom orientation there and this stays scoped to the below-primary case.)
    private func reanchorBottomDockToPrimaryIfNeeded(orientation: String) {
        guard orientation == "bottom", NSScreen.screens.count > 1,
              let primary = NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.main,
              NSScreen.screens.contains(where: { $0 !== primary && $0.frame.minY < primary.frame.minY })
        else { return }
        _ = SystemBridge.shared.runDefaults(["write", "com.apple.dock", "orientation", "-string", "left"])
        _ = SystemBridge.shared.killall("Dock")
        Thread.sleep(forTimeInterval: 0.6)   // let the Dock relaunch on the primary before we flip to bottom
    }

    /// Restore the system Dock to its saved state. Runs off-main by default (so it never
    /// hangs an interactive theme/dock switch); pass `synchronous: true` from the quit path,
    /// where the process must not exit before the `defaults` writes have completed.
    /// The recovery keys are only cleared on SUCCESS — a failed restore is retried next time.
    /// `forceReload`: guarantee the Dock reappears via `defaults` + `killall Dock` instead of the
    /// CoreDock live toggle. CoreDock's `setAutoHide(false)` reliably *hides* but on recent macOS
    /// (26 / Darwin 25) does not always *reveal* the Dock — leaving it stuck hidden. Used by the
    /// explicit disable / quit paths (a one-time Dock restart there is fine); fullscreen auto-hide
    /// keeps the lightweight CoreDock path (no window restacking).
    private func restoreSystemDock(synchronous: Bool = false, forceReload: Bool = false) {
        guard didHideSystemDock else { return }
        if AppSettings.shared.debugLogging { print("[Spaces] restoreSystemDock") }
        CoreDockBridge.restoreTileSize()
        systemDockWatch?.invalidate(); systemDockWatch = nil
        let restoreHide = originalDockAutoHide ?? false
        let restorePos = originalDockPosition ?? "bottom"
        let minToApp = originalMinimizeToApp ?? false
        let minEffect = originalMinEffect ?? ""
        let delay = originalAutohideDelay
        let deleteDelay = originalAutohideDelay == nil
        let noBouncing = originalNoBouncing

        // CoreDock fast path: live restore (auto-hide + orientation), no killall, no
        // window restacking. Only when we hid via CoreDock AND a reliable reload isn't required.
        if hidViaCoreDock && CoreDockBridge.isAvailable && !forceReload {
            CoreDockBridge.setAutoHide(restoreHide)   // orientation was never changed
            didHideSystemDock = false
            hidViaCoreDock = false
            lastAppliedHidePosition = nil
            originalDockAutoHide = nil; originalDockPosition = nil
            originalMinimizeToApp = nil; originalMinEffect = nil; originalAutohideDelay = nil; originalNoBouncing = nil
            clearPersistedDockState()
            print("[Dock] System dock restored via CoreDock (autohide=\(restoreHide))")
            return
        }

        // Drop the hide INTENT immediately so a fast re-hide that arrives before this
        // completes won't be skipped by the idempotency guard.
        didHideSystemDock = false
        hidViaCoreDock = false
        lastAppliedHidePosition = nil
        dockOpGeneration += 1
        let gen = dockOpGeneration

        let apply: () -> Bool = { [weak self] in
            self?.reanchorBottomDockToPrimaryIfNeeded(orientation: restorePos)
            return self?.setSystemDockPrefs(autohide: restoreHide, position: restorePos,
                                            minimizeToApp: minToApp, minEffect: minEffect,
                                            autohideDelay: delay, deleteAutohideDelay: deleteDelay, noBouncing: noBouncing) ?? false
        }
        let onDone: (Bool) -> Void = { [weak self] ok in
            guard let self = self, gen == self.dockOpGeneration else { return }  // superseded by a newer op
            if ok {
                self.originalDockAutoHide = nil
                self.originalDockPosition = nil
                self.originalMinimizeToApp = nil
                self.originalMinEffect = nil
                self.originalAutohideDelay = nil
                self.originalNoBouncing = nil
                self.clearPersistedDockState()
                print("[Dock] System dock restored (autohide=\(restoreHide), position=\(restorePos))")
            } else {
                // Restore failed → the Dock is still hidden; re-assert intent so a later
                // restore (or quit) retries, and keep the recovery keys.
                self.didHideSystemDock = true
                print("[Dock] ⚠️ System dock restore failed — keeping recovery keys for retry")
            }
        }

        if synchronous {
            // Serialize on the prefs queue so any in-flight hide finishes FIRST — otherwise a
            // pending hide could run after this restore and leave the system Dock hidden after quit.
            let ok = DockController.dockPrefsQueue.sync { apply() }
            onDone(ok)
        } else {
            DockController.dockPrefsQueue.async {
                let ok = apply()
                DispatchQueue.main.async { onDone(ok) }
            }
        }
    }

    private func clearPersistedDockState() {
        let d = UserDefaults.standard
        d.removeObject(forKey: "sysDockHidden")
        d.removeObject(forKey: "sysDockOrigAutohide")
        d.removeObject(forKey: "sysDockOrigPosition")
        d.removeObject(forKey: "sysDockOrigMinToApp")
        d.removeObject(forKey: "sysDockOrigMinEffect")
        d.removeObject(forKey: "sysDockOrigAutohideDelay")
        d.removeObject(forKey: "sysDockOrigNoBouncing")
    }

    /// Crash recovery: if a previous session left the system dock hidden (force-quit /
    /// crash before restore), put it back. Safe to call at launch — the theme dock
    /// always starts disabled, so the system dock should be in its original state.
    /// Until the Mac's Dock runs again (at most two seconds), and a moment for it to settle:
    /// a desktop picture set while it restarts is lost.
    /// ponytail: a fixed settle time; ask the Dock if it ever turns out too short.
    static func waitUntilRunning() {
        let deadline = Date().addingTimeInterval(2)
        while NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").isEmpty, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.1)
        }
        Thread.sleep(forTimeInterval: 0.4)
    }

    func restoreSystemDockIfNeeded() {
        let d = UserDefaults.standard
        let persisted = d.bool(forKey: "sysDockHidden")
        // Fingerprint fallback: our hide writes autohide-delay ≈ 1000000 (no human sets that).
        // If it's still present at launch we hid the Dock last session and never restored it
        // (crash / Force Quit before the recovery key flushed) — recover even WITHOUT the key.
        let delayNow = Double(readSystemDockPref("autohide-delay") ?? "")
        let fingerprint = (delayNow ?? 0) >= 100_000
        CoreDockBridge.restoreTileSize()   // its own size, kept apart from the rest
        guard persisted || fingerprint else { return }

        // Reliable recovery: write the saved prefs + `killall Dock`, and always clear the
        // autohide-delay fingerprint. Without a persisted original, fall back to a visible
        // Dock (the safe default; the user can re-enable auto-hide).
        let restoreHide = persisted ? d.bool(forKey: "sysDockOrigAutohide") : false
        let restorePos = persisted ? (d.string(forKey: "sysDockOrigPosition") ?? "bottom") : "bottom"
        let isNewState = d.object(forKey: "sysDockOrigMinToApp") != nil
        let minToApp = (persisted && isNewState) ? d.bool(forKey: "sysDockOrigMinToApp") : nil
        let minEffect = persisted ? d.string(forKey: "sysDockOrigMinEffect") : nil
        // The user's own delay (e.g. 0 for an instant Dock) comes back; it was saved but never
        // read, so every recovery reset it to macOS's half second. Never our fingerprint value.
        let delay = persisted ? d.string(forKey: "sysDockOrigAutohideDelay").flatMap { v in
            Double(v).map { $0 < 100_000 } == true ? v : nil
        } : nil
        // Saved by a version that did not touch it: nil, left alone. Nothing saved at all: macOS's own.
        let noBouncing = persisted ? d.string(forKey: "sysDockOrigNoBouncing") : ""
        reanchorBottomDockToPrimaryIfNeeded(orientation: restorePos)
        let ok = setSystemDockPrefs(autohide: restoreHide, position: restorePos,
                                    minimizeToApp: minToApp, minEffect: minEffect,
                                    autohideDelay: delay, deleteAutohideDelay: delay == nil, noBouncing: noBouncing)
        guard ok else {
            print("[Dock] ⚠️ System dock recovery failed — keeping recovery keys for next launch")
            return
        }
        print("[Dock] Recovered system dock (persisted=\(persisted), fingerprint=\(fingerprint), autohide=\(restoreHide))")
        didHideSystemDock = false
        lastAppliedHidePosition = nil
        originalDockAutoHide = nil
        originalDockPosition = nil
        clearPersistedDockState()
    }

    private static func isOn(_ v: String) -> Bool { ["1", "true", "yes"].contains(v.lowercased()) }

    /// The user's own `no-bouncing`, from before the hide set it.
    var userTurnedBouncingOff: Bool {
        Self.isOn(didHideSystemDock ? originalNoBouncing ?? "" : readSystemDockPref("no-bouncing") ?? "")
    }

    private func readSystemDockPref(_ key: String) -> String? {
        SystemBridge.shared.readDefault("com.apple.dock", key)
    }

    /// Writes the given system-Dock prefs and restarts the Dock. Returns `true` only if every
    /// `defaults` write succeeded (terminationStatus 0) — callers clear recovery state only on
    /// success. Synchronous: callers wrap it in `dockPrefsQueue` to stay off the main thread.
    @discardableResult
    private func setSystemDockPrefs(autohide: Bool, position: String,
                                    minimizeToApp: Bool? = nil, minEffect: String? = nil,
                                    autohideDelay: String? = nil, deleteAutohideDelay: Bool = false,
                                    noBouncing: String? = nil) -> Bool {
        if AppSettings.shared.debugLogging { print("[Spaces] Dock prefs written: autohide=\(autohide) position=\(position) delay=\(autohideDelay ?? "-")") }
        var ok = true
        /// Run one `defaults` invocation through SystemBridge; track failure unless it's an
        /// ignorable delete (the `autohide-delay` key may legitimately not exist).
        func defaultsWrite(_ args: [String], ignoreFailure: Bool = false) {
            if case .failure = SystemBridge.shared.runDefaults(args), !ignoreFailure { ok = false }
        }

        if let delay = autohideDelay {
            defaultsWrite(["write", "com.apple.dock", "autohide-delay", "-float", delay])
        } else if deleteAutohideDelay {
            // The key may not exist — a non-zero status here is expected, not a failure.
            defaultsWrite(["delete", "com.apple.dock", "autohide-delay"], ignoreFailure: true)
        }
        // Hidden, the Mac's Dock still pushes the icon of an app that wants attention out of the
        // screen's edge, beside the themed dock. "" deletes the key, macOS's default: it bounces.
        if let n = noBouncing {
            defaultsWrite(n.isEmpty ? ["delete", "com.apple.dock", "no-bouncing"]
                                    : ["write", "com.apple.dock", "no-bouncing", "-bool", Self.isOn(n) ? "true" : "false"],
                          ignoreFailure: n.isEmpty)
        }
        if let m = minimizeToApp {
            defaultsWrite(["write", "com.apple.dock", "minimize-to-application", "-bool", m ? "true" : "false"])
        }
        if let e = minEffect {
            // Scale is the hide's: macOS's own minimise, under RetroMac's, kept short. Anything
            // else puts back what the user had ("" for no key at all), but only over that
            // Scale: an effect the user picked meanwhile stays.
            if e == "scale" { defaultsWrite(["write", "com.apple.dock", "mineffect", "-string", e]) }
            else if readSystemDockPref("mineffect") == "scale" {
                defaultsWrite(e.isEmpty ? ["delete", "com.apple.dock", "mineffect"] : ["write", "com.apple.dock", "mineffect", "-string", e],
                              ignoreFailure: e.isEmpty)
            }
        }
        defaultsWrite(["write", "com.apple.dock", "autohide", "-bool", autohide ? "true" : "false"])
        defaultsWrite(["write", "com.apple.dock", "orientation", "-string", position])

        // Restart the Dock so the prefs take effect; a failed restart means the change
        // hasn't been applied yet, so don't report success (callers keep recovery state).
        if case .failure = SystemBridge.shared.killall("Dock") { ok = false }
        return ok
    }

    /// Returns the current dock window frame in screen coordinates (for DockFix)
    /// Live Wallpaper Plus puts the dock into the band BELOW the application windows, where the
    /// desktop-scope overlay already covers the wallpaper and the desktop icons.
    ///
    /// That is what lets one shader pass cover all three at once: the real dock is hidden under
    /// the opaque overlay exactly as the wallpaper is, so there is no second copy to ghost against
    /// and no mask to get wrong. Clicks still reach it, because the overlay ignores mouse events.
    ///
    /// The cost is stated rather than hidden: while this is on, the retro dock is not above
    /// application windows.
    private(set) var loweredForDesktopShader = false

    func setLoweredForDesktopShader(_ lowered: Bool) {
        // A theme whose dock stays clear of the Live Wallpaper is not lowered into its band: it
        // stays over the windows, out of the capture, unfiltered.
        let lowered = lowered && ThemeManager.shared.activeTheme?.config.dock.aboveLiveWallpaper != true
        guard loweredForDesktopShader != lowered else { return }
        loweredForDesktopShader = lowered
        if let window { applyDockLevel(to: window) }
    }

    private func applyDockLevel(to window: NSWindow) {
        let level = loweredForDesktopShader
            ? Int(CGWindowLevelForKey(.normalWindow)) - 3
            : DockWindow.defaultLevel
        window.level = NSWindow.Level(rawValue: level)
    }

    /// The dock window's id, for the desktop-scope capture.
    ///
    /// Not gated on `isVisible`: the window exists for the life of the theme, while that flag
    /// goes false whenever the dock auto-hides. Gating the CAPTURE on it meant one auto-hide
    /// early on left the dock unfiltered until the theme was restarted. Whether anything is
    /// drawn is decided per frame from the dock's current frame instead.
    var captureWindowID: CGWindowID? {
        guard let window else { return nil }
        return CGWindowID(window.windowNumber)
    }

    func currentDockFrame() -> NSRect? {
        guard isVisible else { return nil }
        return vistaBar ?? window?.frame
    }

    /// The bar itself: the dock's window less the room it keeps above the shelf for magnified
    /// icons and their names, and at the ends for the spread (Aqua's window is 161 pt tall round
    /// a shelf of about 60). What a window has to stay clear of.
    func currentBarFrame() -> NSRect? {
        guard let f = currentDockFrame(), let v = dockView else { return nil }
        if vistaBar != nil { return f }
        return Self.barFrame(window: f, screen: (window?.screen ?? NSScreen.main)?.frame ?? f,
                             mag: v.magnificationOverflow, ends: v.horizontalMagOverflow)
    }

    static func barFrame(window f: NSRect, screen: NSRect, mag: CGFloat, ends: CGFloat) -> NSRect {
        var f = f
        let mag = min(mag, max(0, min(f.width, f.height) - 1))
        if f.width >= f.height {
            if f.midY < screen.midY { f.size.height -= mag } else { f.origin.y += mag; f.size.height -= mag }
            f = f.insetBy(dx: min(ends, max(0, f.width / 2 - 1)), dy: 0)
        } else {
            if f.midX < screen.midX { f.size.width -= mag } else { f.origin.x += mag; f.size.width -= mag }
        }
        return f
    }

    // MARK: - Context Menu

    /// Right-click on the dock background → move the dock to any edge + auto-hide toggle.
    private func showDockPositionMenu(at point: NSPoint) {
        guard let dockView = dockView else { return }
        // Windows 95 to 7: Windows' own menu, RetroMac's rows in a submenu at its foot (64a W07).
        if let profile = TrayArt.current {
            let own = NSMenu()
            appendDockPositionItems(to: own)
            if own.items.first?.isSeparatorItem == true { own.removeItem(at: 0) }
            let menu = TaskbarMenu.make(profile: profile, clock: dockView.isClock(at: point), retroMac: own)
            if TrayArt.classic(profile) { dockView.showClassicMenu(menu, at: point); return }
            AquaDark.dress(menu)
            #if DEBUG
            NSMenu.qaOpen = menu
            #endif
            menu.popUp(positioning: nil, at: point, in: dockView)
            return
        }
        let menu = NSMenu()
        // Title row (so the menu isn't empty-looking)
        let header = NSMenuItem(title: "Dock", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        // XP's taskbar menu opened the Task Manager; so does this one under XP.
        if TaskManagerController.wanted {
            let tm = NSMenuItem(title: "Task Manager", action: #selector(menuOpenTaskManager(_:)), keyEquivalent: "")
            tm.target = self
            menu.addItem(tm)
            menu.addItem(.separator())
        }
        appendDockPositionItems(to: menu)
        AquaDark.dress(menu)
        menu.popUp(positioning: nil, at: point, in: dockView)
    }

    @objc private func menuOpenTaskManager(_ sender: NSMenuItem) { TaskManagerController.shared.show() }

    @objc private func menuSetDockPosition(_ sender: NSMenuItem) {
        guard let pos = sender.representedObject as? String,
              let name = ThemeManager.shared.activeTheme?.config.settingsKey else { return }
        AppSettings.shared.themeDockPositionOverride[name] = pos
    }

    @objc private func menuSetControlStripSide(_ sender: NSMenuItem) {
        guard let side = sender.representedObject as? String else { return }
        AppSettings.shared.controlStripSide = side   // observer recreates the dock window
    }

    @objc private func menuToggleAutoHide(_ sender: NSMenuItem) {
        guard let name = ThemeManager.shared.activeTheme?.config.settingsKey else { return }
        let current = AppSettings.shared.themeDockAutoHide[name] ?? false
        AppSettings.shared.themeDockAutoHide[name] = !current
    }

    private func showContextMenu(for bundleID: String, at point: NSPoint) {
        let menu = NSMenu()

        // URL launcher tile: open + edit the target URL
        if bundleID == "__urllauncher__", MacLuna.isOn, dockEdge() == "bottom", let tile = dockView?.tileScreenRect(bundleID) {
            PlatinumMenuController.shared.showDock([.action("Open") { DockView.openURLTile() }], over: tile, look: .luna)
            return
        }
        if bundleID == "__urllauncher__" {
            let open = NSMenuItem(title: L("Open Link"), action: #selector(menuOpenURLLauncher(_:)), keyEquivalent: "")
            open.target = self
            menu.addItem(open)
            menu.addItem(.separator())
            let setURL = NSMenuItem(title: L("Change URL…"), action: #selector(menuSetURLLauncher(_:)), keyEquivalent: "")
            setURL.target = self
            menu.addItem(setURL)
            if let window = window {
                window.makeKeyAndOrderFront(nil)
                let localPoint = window.convertPoint(fromScreen: point)
                AquaDark.dress(menu)
                menu.popUp(positioning: nil, at: localPoint, in: window.contentView)
            }
            return
        }

        // Trash has its own context menu
        if bundleID == "__trash__" {
            let openTrash = NSMenuItem(title: L("Open Trash"), action: #selector(menuOpenTrash(_:)), keyEquivalent: "")
            openTrash.target = self
            menu.addItem(openTrash)

            menu.addItem(.separator())

            let emptyTrash = NSMenuItem(title: L("Empty Trash..."), action: #selector(menuEmptyTrash(_:)), keyEquivalent: "")
            emptyTrash.target = self
            menu.addItem(emptyTrash)

            if let window = window {
                window.makeKeyAndOrderFront(nil)
                let localPoint = window.convertPoint(fromScreen: point)
                AquaDark.dress(menu)
                menu.popUp(positioning: nil, at: localPoint, in: window.contentView)
            }
            return
        }

        // A folder on a dock with stacks: 10.6's Sort by, Display as and View content as first.
        if ThemeManager.shared.activeTheme?.config.hasFolderStacks == true,
           let folder = AppManager.shared.apps.first(where: { $0.bundleID == bundleID && $0.isFolder })?.folderPath,
           StackOptions.isFolder(URL(fileURLWithPath: folder)) {
            StackOptions.menuItems(for: folder).forEach(menu.addItem)
            menu.addItem(.separator())
        }

        // An app on a Mac OS X dock: the menu its generation had (Audit 45, point 3).
        if let generation = MacDockGeneration.current,
           AppManager.shared.apps.first(where: { $0.bundleID == bundleID })?.isFolder != true {
            buildMacDockMenu(menu, for: bundleID, generation: generation)
            // Each Dock's own, pointing down at the tile: 10.0 and 10.4 a pinstriped Aqua menu
            // (XvsXP-572), 10.6 dark (measured), 10.8 and 10.9 Lion's light one. A side dock keeps
            // the Mac's menu, as no picture shows how the pointer turned there.
            if dockEdge() == "bottom", let tile = dockView?.tileScreenRect(bundleID) {
                let look: RetroMenuLook = MacBeOS.isOn ? .be : MacLuna.isOn ? .luna : generation == .snowLeopard ? .dock : generation == .lion ? .lion : .aqua
                var rows = PlatinumMenuItem.rows(of: menu)
                if look == .luna, let end = rows.firstIndex(where: { if case .separator = $0.kind { return true }; return false }) {
                    for i in 0..<end where rows[i].icon != nil { rows[i].indented = true; rows[i].icon = nil }   // the windows: a tick, no glyph
                }
                PlatinumMenuController.shared.showDock(rows, over: tile, look: look)
                return
            }
            if let window = window {
                window.makeKeyAndOrderFront(nil)
                AquaDark.dress(menu)
                menu.popUp(positioning: nil, at: window.convertPoint(fromScreen: point), in: window.contentView)
            }
            return
        }

        let isRunning = AppLauncher.isRunning(bundleID: bundleID)
        let isPinned = AppManager.shared.apps.contains(where: { $0.bundleID == bundleID })

        if isRunning {
            let activate = NSMenuItem(title: L("Bring to Front"), action: #selector(menuActivate(_:)), keyEquivalent: "")
            activate.target = self
            activate.representedObject = bundleID
            menu.addItem(activate)

            menu.addItem(.separator())

            let quit = NSMenuItem(title: L("Quit"), action: #selector(menuQuit(_:)), keyEquivalent: "")
            quit.target = self
            quit.representedObject = bundleID
            menu.addItem(quit)

            let forceQuit = NSMenuItem(title: L("Force Quit"), action: #selector(menuForceQuit(_:)), keyEquivalent: "")
            forceQuit.target = self
            forceQuit.representedObject = bundleID
            menu.addItem(forceQuit)
        } else {
            let open = NSMenuItem(title: L("Open"), action: #selector(menuOpen(_:)), keyEquivalent: "")
            open.target = self
            open.representedObject = bundleID
            menu.addItem(open)
        }

        menu.addItem(.separator())

        let finder = NSMenuItem(title: L("Show in Finder"), action: #selector(menuShowInFinder(_:)), keyEquivalent: "")
        finder.target = self
        finder.representedObject = bundleID
        menu.addItem(finder)

        let changeIcon = NSMenuItem(title: L("Change Icon..."), action: #selector(menuChangeIcon(_:)), keyEquivalent: "")
        changeIcon.target = self
        changeIcon.representedObject = bundleID
        menu.addItem(changeIcon)

        menu.addItem(.separator())

        if isPinned {
            let remove = NSMenuItem(title: L("Remove from Dock"), action: #selector(menuRemove(_:)), keyEquivalent: "")
            remove.target = self
            remove.representedObject = bundleID
            menu.addItem(remove)
        } else {
            let add = NSMenuItem(title: L("Add to Dock"), action: #selector(menuAddToDock(_:)), keyEquivalent: "")
            add.target = self
            add.representedObject = bundleID
            menu.addItem(add)
        }

        appendDockPositionItems(to: menu)

        if let window = window {
            window.makeKeyAndOrderFront(nil)
            let localPoint = window.convertPoint(fromScreen: point)
            AquaDark.dress(menu)
            menu.popUp(positioning: nil, at: localPoint, in: window.contentView)
        }
    }

    /// Adds the "Dock Position ▸" submenu (+ Auto-Hide) to any dock context menu.
    private func appendDockPositionItems(to menu: NSMenu) {
        guard let theme = ThemeManager.shared.activeTheme?.config else { return }
        menu.addItem(.separator())
        if theme.isControlStrip {
            // The Control Strip stays horizontal; it only docks to the left or right edge.
            let csTitle = NSMenuItem(title: "Control Strip", action: nil, keyEquivalent: "")
            let csMenu = NSMenu()
            for (label, value) in [("Left", "left"), ("Right", "right")] {
                let mi = NSMenuItem(title: L(label), action: #selector(menuSetControlStripSide(_:)), keyEquivalent: "")
                mi.target = self; mi.representedObject = value
                if value == AppSettings.shared.controlStripSide { mi.state = .on }
                csMenu.addItem(mi)
            }
            csTitle.submenu = csMenu
            menu.addItem(csTitle)
        } else {
            let current = theme.effectiveDockPosition
            let posTitle = NSMenuItem(title: L("Dock Position"), action: nil, keyEquivalent: "")
            let posMenu = NSMenu()
            // Windows XP taskbar is bottom-only — hide the left/right options for that theme.
            let isXP = theme.name.lowercased().contains("windows xp") || theme.name.lowercased().contains("xp")
            var positions = [("Bottom", "bottom"), ("Left", "left"), ("Right", "right")]
            if isXP { positions = [("Bottom", "bottom")] }
            for (label, value) in positions {
                let mi = NSMenuItem(title: L(label), action: #selector(menuSetDockPosition(_:)), keyEquivalent: "")
                mi.target = self; mi.representedObject = value
                if value == current { mi.state = .on }
                posMenu.addItem(mi)
            }
            posTitle.submenu = posMenu
            menu.addItem(posTitle)
        }
        if theme.supportsAutoHide {
            let ah = NSMenuItem(title: L("Auto-Hide Dock"), action: #selector(menuToggleAutoHide(_:)), keyEquivalent: "")
            ah.target = self
            ah.state = theme.dockAutoHideEnabled ? .on : .off
            menu.addItem(ah)
        }
        // App-level actions on every dock context menu.
        menu.addItem(.separator())
        let settings = NSMenuItem(title: L("RetroMac Settings…"), action: #selector(menuRetroMacSettings), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)
        let quit = NSMenuItem(title: L("Quit RetroMac"), action: #selector(menuQuitRetroMac), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)
    }

    @objc private func menuRetroMacSettings() {
        NSApp.sendAction(Selector(("openSettings")), to: nil, from: nil)
    }
    @objc private func menuQuitRetroMac() {
        // It sits among the dock items' own commands, where a slip is easy: ask first. Quitting
        // takes the whole themed desktop away, not just the dock.
        let alert = NSAlert()
        alert.messageText = L("Quit RetroMac?")
        alert.informativeText = L("The theme, the dock and the shader go away, and the Mac returns to its usual look.")
        alert.addButton(withTitle: L("Quit"))
        alert.addButton(withTitle: L("Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        // Route through AppDelegate.quitApp so cleanup (wallpaper/dock/menu-bar restore) runs.
        if !NSApp.sendAction(Selector(("quitApp")), to: nil, from: nil) {
            NSApp.terminate(nil)
        }
    }

    /// A Mac OS X dock tile's menu: the app's windows first (✓ the front one, ◆ a minimized one,
    /// each brought back on its own), then the rows of that generation, Force Quit as Quit's
    /// Option alternate, and RetroMac's own settings in one submenu at the foot. The rows are the
    /// theme's words, English as the Dock had them.
    private func buildMacDockMenu(_ menu: NSMenu, for bundleID: String, generation: MacDockGeneration) {
        func item(_ title: String, _ action: Selector, _ object: Any) -> NSMenuItem {
            let mi = NSMenuItem(title: title, action: action, keyEquivalent: "")
            mi.target = self
            mi.representedObject = object
            return mi
        }
        let running = AppLauncher.isRunning(bundleID: bundleID)
        let pinned = AppManager.shared.apps.contains { $0.bundleID == bundleID }
        let windows = MinimizedWindowTracker.shared.allWindows.filter { $0.bundleID == bundleID && !$0.isAppLevel }
        let tenZero = generation == .early && MacDockGeneration.isTenZero
        for w in windows {
            let mi = item(w.title, #selector(menuShowWindow(_:)), w)
            if generation == .early { mi.image = Self.windowGlyph }   // 10.0 to 10.4 put a little window before each
            if w.isMinimized {
                mi.state = .on
                mi.onStateImage = NSImage(systemSymbolName: "diamond.fill", accessibilityDescription: "minimized")?
                    .withSymbolConfiguration(.init(pointSize: 7, weight: .regular))
            } else if w.isFocused {
                mi.state = .on
            }
            menu.addItem(mi)
        }
        if !windows.isEmpty { menu.addItem(.separator()) }
        func keepOrRemove() -> NSMenuItem {
            if generation == .lion {   // Lion turned the pair into one row with a tick
                let mi = item("Keep in Dock", pinned ? #selector(menuRemove(_:)) : #selector(menuAddToDock(_:)), bundleID)
                mi.state = pinned ? .on : .off
                return mi
            }
            return pinned ? item("Remove from Dock", #selector(menuRemove(_:)), bundleID)
                          : item("Keep in Dock", #selector(menuAddToDock(_:)), bundleID)
        }
        let showInFinder = tenZero ? "Show In Finder" : "Show in Finder"
        for row in generation.rows(running: running, tenZero: tenZero) {
            switch row {
            case .options:
                let options = NSMenuItem(title: "Options", action: nil, keyEquivalent: "")
                let sub = NSMenu()
                sub.addItem(keepOrRemove())
                // The third row of 10.5 to 10.9's Options (found missing beside CopyCat).
                if Self.pinnedPath(bundleID) == nil, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                    let login = item("Open at Login", #selector(menuOpenAtLogin(_:)), app.path)
                    login.state = LoginItems.items().contains { $0.path == app.path } ? .on : .off
                    sub.addItem(login)
                }
                sub.addItem(item(showInFinder, #selector(menuShowInFinder(_:)), bundleID))
                options.submenu = sub
                menu.addItem(options)
                menu.addItem(.separator())
            case .keepOrRemove:
                menu.addItem(keepOrRemove())
            case .keepIfLoose:
                if !pinned { menu.addItem(item("Keep In Dock", #selector(menuAddToDock(_:)), bundleID)) }
            case .openAtLogin:
                if Self.pinnedPath(bundleID) == nil, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                    let login = item("Open at Login", #selector(menuOpenAtLogin(_:)), app.path)
                    login.state = LoginItems.items().contains { $0.path == app.path } ? .on : .off
                    menu.addItem(login)
                }
            case .showInFinder:
                menu.addItem(item(showInFinder, #selector(menuShowInFinder(_:)), bundleID))
                if !tenZero { menu.addItem(.separator()) }   // 10.0 ran Show In Finder and Quit together
            case .showAllWindows:
                menu.addItem(item("Show All Windows", #selector(menuShowAllWindows(_:)), bundleID))
            case .hide:
                // A hidden app offers "Show"; Option turns the row into "Hide Others", as the
                // Mac's Dock did (found missing beside CopyCat).
                let hidden = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains { $0.isHidden }
                let hide = item(hidden ? "Show" : "Hide", hidden ? #selector(menuUnhide(_:)) : #selector(menuHide(_:)), bundleID)
                hide.keyEquivalentModifierMask = []
                menu.addItem(hide)
                let others = item("Hide Others", #selector(menuHideOthers(_:)), bundleID)
                others.keyEquivalentModifierMask = .option
                others.isAlternate = true
                menu.addItem(others)
            case .quit:
                let quit = item("Quit", #selector(menuQuit(_:)), bundleID)
                quit.keyEquivalentModifierMask = []
                menu.addItem(quit)
                let force = item("Force Quit", #selector(menuForceQuit(_:)), bundleID)
                force.keyEquivalentModifierMask = .option
                force.isAlternate = true
                menu.addItem(force)
            case .open:
                menu.addItem(item("Open", #selector(menuOpen(_:)), bundleID))
            }
        }
        menu.addItem(.separator())
        let retro = NSMenuItem(title: "RetroMac", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        sub.addItem(item(L("Change Icon..."), #selector(menuChangeIcon(_:)), bundleID))
        appendDockPositionItems(to: sub)
        retro.submenu = sub
        menu.addItem(retro)
    }

    /// 10.0's little document window before each title in the Dock menu (XvsXP-572): a white
    /// page under a grey title strip in a dark line.
    static let windowGlyph: NSImage = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { _ in
        let r = NSRect(x: 1.5, y: 2.5, width: 13, height: 11)
        NSColor.white.setFill(); r.fill()
        NSColor(white: 0.78, alpha: 1).setFill(); NSRect(x: 2, y: 3, width: 12, height: 3).fill()
        NSColor(white: 0.35, alpha: 1).setStroke()
        let p = NSBezierPath(rect: r); p.lineWidth = 1; p.stroke()
        return true
    }

    @objc private func menuShowWindow(_ sender: NSMenuItem) {
        guard let e = sender.representedObject as? MinimizedWindowTracker.Entry else { return }
        MinimizedWindowTracker.shared.activate(e)
    }

    @objc private func menuShowAllWindows(_ sender: NSMenuItem) {
        guard let bid = sender.representedObject as? String,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bid).first else { return }
        ExposeController.shared.show(.application(app.processIdentifier))
    }

    @objc private func menuHide(_ sender: NSMenuItem) {
        guard let bid = sender.representedObject as? String else { return }
        NSRunningApplication.runningApplications(withBundleIdentifier: bid).forEach { $0.hide() }
    }

    @objc private func menuOpenAtLogin(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        LoginItems.set(path, on: sender.state != .on)
    }

    @objc private func menuUnhide(_ sender: NSMenuItem) {
        guard let bid = sender.representedObject as? String else { return }
        NSRunningApplication.runningApplications(withBundleIdentifier: bid).forEach { $0.unhide() }
    }

    @objc private func menuHideOthers(_ sender: NSMenuItem) {
        guard let bid = sender.representedObject as? String else { return }
        AppLauncher.launchOrActivate(bundleID: bid)
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != bid && $0.processIdentifier != getpid() }
            .forEach { $0.hide() }
    }

    @objc private func menuActivate(_ sender: NSMenuItem) {
        guard let bid = sender.representedObject as? String else { return }
        AppLauncher.launchOrActivate(bundleID: bid)
    }

    @objc private func menuOpen(_ sender: NSMenuItem) {
        guard let bid = sender.representedObject as? String else { return }
        // A folder or document kept in the dock opens as Finder would open it.
        if let path = Self.pinnedPath(bid) { NSWorkspace.shared.open(URL(fileURLWithPath: path)); return }
        AppLauncher.launchOrActivate(bundleID: bid)
    }

    /// The folder or document behind a dock item, nil for an app.
    private static func pinnedPath(_ bid: String) -> String? {
        AppManager.shared.apps.first { $0.bundleID == bid }?.folderPath
    }

    @objc private func menuQuit(_ sender: NSMenuItem) {
        guard let bid = sender.representedObject as? String else { return }
        AppLauncher.terminate(bundleID: bid)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.dockView?.updateRunningIndicators()
        }
    }

    @objc private func menuForceQuit(_ sender: NSMenuItem) {
        guard let bid = sender.representedObject as? String else { return }

        let appName: String
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
            appName = FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
        } else {
            appName = bid
        }

        let alert = NSAlert()
        alert.messageText = String(format: L("Force Quit \"%@\"?"), appName)
        alert.informativeText = L("Unsaved changes may be lost.")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("Force Quit"))
        alert.addButton(withTitle: L("Cancel"))

        guard alert.runModal() == .alertFirstButtonReturn else { return }

        AppLauncher.forceTerminate(bundleID: bid)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.dockView?.updateRunningIndicators()
        }
    }

    @objc private func menuShowInFinder(_ sender: NSMenuItem) {
        guard let bid = sender.representedObject as? String else { return }
        if let path = Self.pinnedPath(bid) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]); return }
        AppLauncher.showInFinder(bundleID: bid)
    }

    @objc private func menuChangeIcon(_ sender: NSMenuItem) {
        guard let bid = sender.representedObject as? String else { return }
        showIconPicker(for: bid)
    }

    private func showIconPicker(for bundleID: String) {
        guard let theme = ThemeManager.shared.activeTheme else {
            browseCustomIcon(for: bundleID)
            return
        }
        let themeIcons = theme.availableIcons()
        if themeIcons.isEmpty {
            browseCustomIcon(for: bundleID)
            return
        }

        // Build a menu-based icon picker showing theme icons + browse option
        let menu = NSMenu(title: L("Choose Icon"))

        // Header
        let header = NSMenuItem(title: String(format: L("Theme Icons (%@)"), theme.name), action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        // Theme icons in a grid-like list
        for iconInfo in themeIcons {
            let item = NSMenuItem(title: iconInfo.name, action: #selector(menuPickThemeIcon(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = [bundleID, iconInfo.url.path]

            // Load thumbnail
            if let img = NSImage(contentsOf: iconInfo.url) {
                img.size = NSSize(width: 20, height: 20)
                item.image = img
            }
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let browseItem = NSMenuItem(title: L("Browse..."), action: #selector(menuBrowseIcon(_:)), keyEquivalent: "")
        browseItem.target = self
        browseItem.representedObject = bundleID
        browseItem.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
        menu.addItem(browseItem)

        // Reset option if there's a custom override
        if ThemeManager.shared.customIconPath(for: bundleID) != nil {
            let resetItem = NSMenuItem(title: L("Reset to Default"), action: #selector(menuResetIcon(_:)), keyEquivalent: "")
            resetItem.target = self
            resetItem.representedObject = bundleID
            resetItem.image = NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: nil)
            menu.addItem(resetItem)
        }

        if let window = window {
            window.makeKeyAndOrderFront(nil)
            let mousePos = window.mouseLocationOutsideOfEventStream
            AquaDark.dress(menu)
            menu.popUp(positioning: nil, at: mousePos, in: window.contentView)
        }
    }

    @objc private func menuPickThemeIcon(_ sender: NSMenuItem) {
        guard let info = sender.representedObject as? [String],
              info.count == 2 else { return }
        let bundleID = info[0]
        let iconPath = info[1]
        ThemeManager.shared.setCustomIcon(for: bundleID, path: iconPath)
        dockView?.rebuildItems()
    }

    @objc private func menuBrowseIcon(_ sender: NSMenuItem) {
        guard let bid = sender.representedObject as? String else { return }
        browseCustomIcon(for: bid)
    }

    @objc private func menuResetIcon(_ sender: NSMenuItem) {
        guard let bid = sender.representedObject as? String else { return }
        ThemeManager.shared.setCustomIcon(for: bid, path: nil)
        dockView?.rebuildItems()
    }

    private func browseCustomIcon(for bundleID: String) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .icns, .tiff, .jpeg]
        panel.message = L("Choose a custom icon for current theme")
        panel.prompt = L("Set Icon")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        ThemeManager.shared.setCustomIcon(for: bundleID, path: url.path)
        dockView?.rebuildItems()
    }

    @objc private func menuRemove(_ sender: NSMenuItem) {
        guard let bid = sender.representedObject as? String else { return }
        AppManager.shared.removeApp(bundleID: bid)
        repositionWindow()
    }

    @objc private func menuAddToDock(_ sender: NSMenuItem) {
        guard let bid = sender.representedObject as? String else { return }
        AppManager.shared.addApp(bundleID: bid)
        repositionWindow()
    }

    @objc private func menuOpenTrash(_ sender: NSMenuItem) {
        if let trashURL = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false) {
            NSWorkspace.shared.open(trashURL)
        }
    }

    @objc private func menuEmptyTrash(_ sender: NSMenuItem) {
        if Self.emptyTrashAfterAsking() { dockView?.rebuildItems() }
    }

    /// Asks first, then empties the Trash through the Finder. True when it was emptied.
    @discardableResult
    static func emptyTrashAfterAsking() -> Bool {
        let alert = NSAlert()
        alert.messageText = L("Empty Trash?")
        alert.informativeText = L("All items in the Trash will be permanently deleted. This action cannot be undone.")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("Empty Trash"))
        alert.addButton(withTitle: L("Cancel"))

        guard alert.runModal() == .alertFirstButtonReturn else { return false }

        // Use NSAppleScript to empty trash (same as Finder)
        let script = NSAppleScript(source: "tell application \"Finder\" to empty trash")
        var error: NSDictionary?
        script?.executeAndReturnError(&error)
        if let error = error {
            print("[Dock] Empty trash failed: \(error)")
            return false
        }
        print("[Dock] Trash emptied")
        TrashState.invalidate()
        WindowsSounds.shared.emptied()
        return true
    }

    @objc private func menuOpenURLLauncher(_ sender: NSMenuItem) {
        DockView.openURLTile()
    }

    @objc private func menuSetURLLauncher(_ sender: NSMenuItem) {
        let alert = NSAlert()
        alert.messageText = L("Change Link URL")
        alert.informativeText = L("Enter the URL to open when the dock tile is clicked:")
        alert.addButton(withTitle: L("Save"))
        alert.addButton(withTitle: L("Cancel"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.stringValue = DockView.urlLauncherURL
        field.placeholderString = DockView.urlLauncherDefault
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        var s = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { s = DockView.urlLauncherDefault }
        if !s.contains("://") { s = "https://" + s }
        UserDefaults.standard.set(s, forKey: "urlLauncherURL")
    }

    // MARK: - Hotkey

    private func registerHotkey() {
        unregisterHotkey()
        let settings = AppSettings.shared
        // Only register if a valid hotkey is configured: must have at least one
        // system modifier (Cmd/Ctrl/Opt/Shift). A bare key without modifier would
        // hijack normal typing (e.g. code=0 mods=0 = the "a" key).
        guard settings.dockHotkeyModifiers != 0 else {
            print("[Dock] No valid hotkey configured — skipping registration")
            return
        }
        let hotKeyID = EventHotKeyID(signature: OSType(0x524D444B), id: 2) // "RMDK"
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            settings.dockHotkeyCode, settings.dockHotkeyModifiers,
            hotKeyID, GetApplicationEventTarget(), 0, &ref
        )
        if status == noErr {
            hotKeyRef = ref
            print("[Dock] Hotkey registered")
        }

        if eventHandlerRef == nil {
            var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let selfPtr = Unmanaged.passUnretained(self).toOpaque()
            InstallEventHandler(
                GetApplicationEventTarget(),
                { (_, event, userData) -> OSStatus in
                    guard let userData = userData, let event = event else { return OSStatus(eventNotHandledErr) }
                    var hotKeyID = EventHotKeyID()
                    GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                      EventParamType(typeEventHotKeyID),
                                      nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
                    if hotKeyID.id == 2 {
                        let ctrl = Unmanaged<DockController>.fromOpaque(userData).takeUnretainedValue()
                        DispatchQueue.main.async { ctrl.toggle() }
                        return noErr
                    }
                    return OSStatus(eventNotHandledErr)
                },
                1, &eventSpec, selfPtr, &eventHandlerRef
            )
        }
    }

    private func unregisterHotkey() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }
}
